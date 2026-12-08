import CryptoKit
import Foundation
import Network

/// A parsed HTTP request head.
struct PortalRequest: Sendable {
    let method: String
    let path: String
    let query: [String: String]
    let headers: [String: String] // lowercased names
    let fromLocalNetwork: Bool
    /// From a Tailscale address (100.64.0.0/10 or fd7a:115c:a1e0::/48): another device of the same
    /// tailnet, over WireGuard, wherever it is. Only features that opt in accept these.
    var fromTailnet = false

    var contentLength: Int? { headers["content-length"].flatMap { Int($0) } }
}

/// Minimal HTTP/1.1 server for the Portal (one request per connection, `Connection: close`).
/// Bodies are streamed so large videos never sit in memory.
final class PortalHTTPServer: @unchecked Sendable {
    let queue = DispatchQueue(label: "app.islet.portal.http", qos: .userInitiated)
    private var listener: NWListener?
    private(set) var port: UInt16 = 0

    /// Called on `queue` for every request head.
    var router: (@Sendable (PortalRequest, PortalConnection) -> Void)?

    /// Tries a few fixed ports so the iPhone's saved home-screen link keeps working.
    func start(preferredPorts: ClosedRange<UInt16> = 7788...7796, loopbackOnly: Bool = false) throws -> UInt16 {
        stop()
        var lastError: Error?
        for candidate in preferredPorts {
            do {
                let params = NWParameters.tcp
                params.allowLocalEndpointReuse = true
                if loopbackOnly { params.requiredInterfaceType = .loopback }
                let listener = try NWListener(using: params, on: NWEndpoint.Port(rawValue: candidate)!)
                listener.newConnectionHandler = { [weak self] connection in
                    guard let self else { connection.cancel(); return }
                    PortalConnection(connection: connection, server: self).start()
                }
                let ready = DispatchSemaphore(value: 0)
                let failed = LockedFlag()
                listener.stateUpdateHandler = { state in
                    switch state {
                    case .ready: ready.signal()
                    case .failed, .cancelled: failed.set(); ready.signal()
                    default: break
                    }
                }
                listener.start(queue: queue)
                _ = ready.wait(timeout: .now() + 2)
                if failed.value {
                    listener.cancel()
                    continue
                }
                listener.stateUpdateHandler = nil
                self.listener = listener
                port = candidate
                return candidate
            } catch {
                lastError = error
            }
        }
        throw lastError ?? NWError.posix(.EADDRINUSE)
    }

    func stop() {
        listener?.cancel()
        listener = nil
        port = 0
    }
}

final class LockedFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var flag = false
    var value: Bool { lock.lock(); defer { lock.unlock() }; return flag }
    func set() { lock.lock(); flag = true; lock.unlock() }
}

/// One client connection: reads the request head, then lets the router read the body and respond.
final class PortalConnection: @unchecked Sendable {
    private let connection: NWConnection
    private unowned let server: PortalHTTPServer
    private var buffer = Data()
    private static let headLimit = 64 * 1024
    private static let separator = Data("\r\n\r\n".utf8)

    init(connection: NWConnection, server: PortalHTTPServer) {
        self.connection = connection
        self.server = server
    }

    func start() {
        connection.start(queue: server.queue)
        readHead()
    }

    // MARK: Reading

    private func readHead() {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [self] data, _, isComplete, error in
            if let data { buffer.append(data) }
            if let range = buffer.range(of: Self.separator) {
                let head = buffer.subdata(in: buffer.startIndex..<range.lowerBound)
                buffer.removeSubrange(buffer.startIndex..<range.upperBound)
                guard let request = parseHead(head) else { respond(status: 400); return }
                server.router?(request, self)
            } else if error != nil || isComplete || buffer.count > Self.headLimit {
                connection.cancel()
            } else {
                readHead()
            }
        }
    }

    private func parseHead(_ data: Data) -> PortalRequest? {
        guard let text = String(data: data, encoding: .utf8) else { return nil }
        let lines = text.components(separatedBy: "\r\n")
        let parts = lines.first?.split(separator: " ") ?? []
        guard parts.count >= 2 else { return nil }
        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { continue }
            headers[line[..<colon].lowercased()] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        let target = String(parts[1])
        let components = URLComponents(string: "http://x\(target)")
        var query: [String: String] = [:]
        for item in components?.queryItems ?? [] { query[item.name] = item.value ?? "" }
        return PortalRequest(
            method: String(parts[0]).uppercased(),
            path: components?.path ?? target,
            query: query,
            headers: headers,
            fromLocalNetwork: Self.isLocal(connection.endpoint),
            fromTailnet: Self.isTailnet(connection.endpoint))
    }

    /// Calls `handler` once the client hangs up (used for long-held requests).
    func watchClose(_ handler: @escaping @Sendable () -> Void) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 4096) { [self] _, _, isComplete, error in
            if isComplete || error != nil { handler() } else { watchClose(handler) }
        }
    }

    /// Whether the peer is this Mac (127.0.0.1 / ::1).
    var isLoopback: Bool {
        guard case let .hostPort(host, _) = connection.endpoint else { return false }
        switch host {
        case let .ipv4(address): return address.rawValue.first == 127
        case let .ipv6(address): return address == .loopback || Array(address.rawValue.suffix(4)).first == 127
        default: return false
        }
    }

    /// Reads a small body of `length` bytes completely (for JSON/text requests).
    func readBody(length: Int, completion: @escaping @Sendable (Data?) -> Void) {
        func loop(_ expected: Int) {
            if buffer.count >= expected {
                completion(buffer.prefix(expected))
                return
            }
            connection.receive(minimumIncompleteLength: 1, maximumLength: 256 * 1024) { [self] data, _, isComplete, error in
                if let data { buffer.append(data) }
                if buffer.count >= expected { completion(buffer.prefix(expected)); return }
                if error != nil || isComplete { completion(nil); return }
                loop(expected)
            }
        }
        loop(length)
    }

    /// Streams `total` body bytes into `handle`, reporting progress (bytes so far).
    func streamBody(total: Int, into handle: FileHandle,
                    progress: @escaping @Sendable (Int) -> Void,
                    completion: @escaping @Sendable (Bool) -> Void) {
        var written = 0
        func write(_ data: Data) -> Bool {
            let slice = data.prefix(total - written)
            do { try handle.write(contentsOf: slice) } catch { return false }
            written += slice.count
            progress(written)
            return true
        }
        if !buffer.isEmpty {
            guard write(buffer) else { completion(false); return }
            buffer.removeAll()
        }
        func loop() {
            if written >= total { completion(true); return }
            connection.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { data, _, isComplete, error in
                if let data, !data.isEmpty, !write(data) { completion(false); return }
                if written >= total { completion(true); return }
                if error != nil || isComplete { completion(false); return }
                loop()
            }
        }
        loop()
    }

    // MARK: Responding

    private static func reason(_ status: Int) -> String {
        switch status {
        case 200: "OK"
        case 204: "No Content"
        case 400: "Bad Request"
        case 403: "Forbidden"
        case 404: "Not Found"
        case 411: "Length Required"
        case 413: "Payload Too Large"
        default: "Error"
        }
    }

    private func headData(status: Int, headers: [String: String], length: Int) -> Data {
        var lines = ["HTTP/1.1 \(status) \(Self.reason(status))"]
        var all = headers
        all["Content-Length"] = String(length)
        all["Connection"] = "close"
        all["Cache-Control"] = all["Cache-Control"] ?? "no-store"
        for (k, v) in all { lines.append("\(k): \(v)") }
        return Data((lines.joined(separator: "\r\n") + "\r\n\r\n").utf8)
    }

    func respond(status: Int, contentType: String = "text/plain; charset=utf-8", headers: [String: String] = [:], body: Data = Data()) {
        var h = headers
        h["Content-Type"] = contentType
        var payload = headData(status: status, headers: h, length: body.count)
        payload.append(body)
        connection.send(content: payload, isComplete: true, completion: .contentProcessed { [connection] _ in
            connection.cancel()
        })
    }

    func respondJSON(_ object: Any, status: Int = 200) {
        let data = (try? JSONSerialization.data(withJSONObject: object)) ?? Data("{}".utf8)
        respond(status: status, contentType: "application/json; charset=utf-8", body: data)
    }

    func respondFile(_ url: URL, contentType: String, filename: String) {
        guard let handle = try? FileHandle(forReadingFrom: url),
              let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.intValue else {
            respond(status: 404)
            return
        }
        let encoded = filename.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "file"
        let head = headData(status: 200, headers: [
            "Content-Type": contentType,
            "Content-Disposition": "inline; filename*=UTF-8''\(encoded)",
        ], length: size)
        connection.send(content: head, completion: .contentProcessed { _ in })
        func sendNext() {
            let chunk = (try? handle.read(upToCount: 512 * 1024)) ?? nil
            guard let chunk, !chunk.isEmpty else {
                try? handle.close()
                connection.send(content: nil, isComplete: true, completion: .contentProcessed { [connection] _ in connection.cancel() })
                return
            }
            connection.send(content: chunk, completion: .contentProcessed { [connection] error in
                if error != nil { try? handle.close(); connection.cancel(); return }
                sendNext()
            })
        }
        sendNext()
    }

    // MARK: Local network check

    private static func isLocal(_ endpoint: NWEndpoint) -> Bool {
        guard case let .hostPort(host, _) = endpoint else { return false }
        switch host {
        case let .ipv4(address):
            return isLocalV4(Array(address.rawValue))
        case let .ipv6(address):
            let b = Array(address.rawValue)
            guard b.count == 16 else { return false }
            if b[0..<10].allSatisfy({ $0 == 0 }) && b[10] == 0xFF && b[11] == 0xFF { return isLocalV4(Array(b[12..<16])) }
            if b[0..<15].allSatisfy({ $0 == 0 }) && b[15] == 1 { return true } // ::1
            if b[0] == 0xFE && (b[1] & 0xC0) == 0x80 { return true } // fe80::/10
            if (b[0] & 0xFE) == 0xFC { return true } // fc00::/7
            return false
        default:
            return false
        }
    }

    private static func isTailnet(_ endpoint: NWEndpoint) -> Bool {
        guard case let .hostPort(host, _) = endpoint else { return false }
        switch host {
        case let .ipv4(address):
            return isTailnetV4(Array(address.rawValue))
        case let .ipv6(address):
            let b = Array(address.rawValue)
            guard b.count == 16 else { return false }
            if b[0..<10].allSatisfy({ $0 == 0 }) && b[10] == 0xFF && b[11] == 0xFF { return isTailnetV4(Array(b[12..<16])) }
            return b[0..<6] == [0xFD, 0x7A, 0x11, 0x5C, 0xA1, 0xE0]
        default:
            return false
        }
    }

    /// 100.64.0.0/10, the shared address space Tailscale hands out.
    static func isTailnetV4(_ b: [UInt8]) -> Bool {
        b.count == 4 && b[0] == 100 && (b[1] & 0xC0) == 64
    }

    private static func isLocalV4(_ b: [UInt8]) -> Bool {
        guard b.count == 4 else { return false }
        switch b[0] {
        case 10, 127: return true
        case 172: return (16...31).contains(b[1])
        case 192: return b[1] == 168
        case 169: return b[1] == 254
        default: return false
        }
    }
}

// MARK: - WebSocket


extension PortalConnection {
    /// Answers a WebSocket upgrade and hands the connection over to a `PortalWebSocket`.
    /// Call `start()` on the result once its handlers are set.
    func upgradeToWebSocket(_ request: PortalRequest) -> PortalWebSocket? {
        guard request.headers["upgrade"]?.lowercased() == "websocket",
              let key = request.headers["sec-websocket-key"] else {
            respond(status: 400)
            return nil
        }
        let digest = Insecure.SHA1.hash(data: Data((key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").utf8))
        let accept = Data(digest).base64EncodedString()
        let head = "HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: \(accept)\r\n\r\n"
        connection.send(content: Data(head.utf8), completion: .contentProcessed { _ in })
        let socket = PortalWebSocket(connection: connection, queue: server.queue, initial: buffer)
        buffer.removeAll()
        return socket
    }
}

/// A server-side WebSocket (RFC 6455) over an accepted connection: unmasked frames out, masked in.
final class PortalWebSocket: @unchecked Sendable {
    private let connection: NWConnection
    private let queue: DispatchQueue
    private var buffer: Data
    private var fragments = Data()
    private var fragmentOpcode: UInt8 = 0
    private var closed = false
    private static let maxMessage = 4 << 20

    var onText: (@Sendable (String) -> Void)?
    var onClose: (@Sendable () -> Void)?

    init(connection: NWConnection, queue: DispatchQueue, initial: Data) {
        self.connection = connection
        self.queue = queue
        buffer = initial
    }

    func start() {
        queue.async { [self] in
            parse()
            receive()
        }
    }

    func send(binary: Data, completion: (@Sendable (Bool) -> Void)? = nil) {
        sendFrame(opcode: 0x2, payload: binary, completion: completion)
    }

    func send(text: String) {
        sendFrame(opcode: 0x1, payload: Data(text.utf8), completion: nil)
    }

    func close() {
        queue.async { [self] in
            guard !closed else { return }
            sendFrame(opcode: 0x8, payload: Data([0x03, 0xE8]), completion: nil)
            finish()
        }
    }

    private func sendFrame(opcode: UInt8, payload: Data, completion: (@Sendable (Bool) -> Void)?) {
        var frame = Data([0x80 | opcode])
        let n = payload.count
        if n < 126 {
            frame.append(UInt8(n))
        } else if n <= 0xFFFF {
            frame.append(126)
            frame.append(UInt8(n >> 8))
            frame.append(UInt8(n & 0xFF))
        } else {
            frame.append(127)
            for shift in stride(from: 56, through: 0, by: -8) { frame.append(UInt8((UInt64(n) >> UInt64(shift)) & 0xFF)) }
        }
        frame.append(payload)
        connection.send(content: frame, completion: .contentProcessed { error in completion?(error == nil) })
    }

    private func receive() {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 256 * 1024) { [self] data, _, isComplete, error in
            if let data, !data.isEmpty {
                buffer.append(data)
                parse()
            }
            if isComplete || error != nil {
                finish()
            } else if !closed {
                receive()
            }
        }
    }

    private func byte(_ k: Int) -> UInt8 { buffer[buffer.startIndex + k] }

    private func parse() {
        while !closed, buffer.count >= 2 {
            let b0 = byte(0), b1 = byte(1)
            let fin = b0 & 0x80 != 0
            let opcode = b0 & 0x0F
            let masked = b1 & 0x80 != 0
            var length = Int(b1 & 0x7F)
            var offset = 2
            if length == 126 {
                guard buffer.count >= 4 else { return }
                length = Int(byte(2)) << 8 | Int(byte(3))
                offset = 4
            } else if length == 127 {
                guard buffer.count >= 10 else { return }
                var value: UInt64 = 0
                for k in 2..<10 { value = value << 8 | UInt64(byte(k)) }
                guard value <= UInt64(Self.maxMessage) else { finish(); return }
                length = Int(value)
                offset = 10
            }
            guard length <= Self.maxMessage else { finish(); return }
            var mask: [UInt8] = []
            if masked {
                guard buffer.count >= offset + 4 else { return }
                mask = (0..<4).map { byte(offset + $0) }
                offset += 4
            }
            guard buffer.count >= offset + length else { return }
            var payload = Data(buffer[(buffer.startIndex + offset)..<(buffer.startIndex + offset + length)])
            buffer.removeSubrange(buffer.startIndex..<(buffer.startIndex + offset + length))
            if masked {
                payload.withUnsafeMutableBytes { raw in
                    for i in 0..<raw.count { raw[i] ^= mask[i % 4] }
                }
            }
            handle(opcode: opcode, fin: fin, payload: payload)
        }
    }

    private func handle(opcode: UInt8, fin: Bool, payload: Data) {
        switch opcode {
        case 0x0:
            fragments.append(payload)
            guard fragments.count <= Self.maxMessage else { finish(); return }
            if fin { deliver(fragmentOpcode, fragments); fragments = Data() }
        case 0x1, 0x2:
            if fin { deliver(opcode, payload) } else { fragmentOpcode = opcode; fragments = payload }
        case 0x8:
            sendFrame(opcode: 0x8, payload: Data(), completion: nil)
            finish()
        case 0x9:
            sendFrame(opcode: 0xA, payload: payload, completion: nil)
        default:
            break
        }
    }

    private func deliver(_ opcode: UInt8, _ payload: Data) {
        if opcode == 0x1, let text = String(data: payload, encoding: .utf8) { onText?(text) }
    }

    private func finish() {
        guard !closed else { return }
        closed = true
        connection.cancel()
        let handler = onClose
        onClose = nil
        handler?()
    }
}
