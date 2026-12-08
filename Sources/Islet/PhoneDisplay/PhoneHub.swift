import AppKit
import CoreGraphics
import Foundation

/// Everything the iPhone screen does off the main thread: the connected phones, handing each the
/// newest frame as soon as it has drawn the last one, and turning touches into mouse and key events.
///
/// Two ways of pointing, chosen on the phone: "touch", where a message carries the spot touched
/// (0…1 across the streamed screen), and "pad", where the finger moves the Mac's own pointer like
/// a trackpad and taps click wherever the pointer is.
final class PhoneHub: @unchecked Sendable {
    private struct Client {
        let socket: PortalWebSocket
        var unacked = 0
        var lastSent = 0
    }

    private let lock = NSLock()
    private var clients: [UUID: Client] = [:]
    private var latest: Data?
    private var sequence = 0
    private var bounds: CGRect = .zero
    private var sent = 0
    private var leftDown = false
    private var keyCodes: [String: CGKeyCode] = [:]
    private let source = CGEventSource(stateID: .hidSystemState)
    /// How many frames a phone may have in flight before it must say it drew one.
    private static let window = 2
    /// Stamped on every event Islet posts for the phone, so real input at the Mac can be told apart.
    static let eventMarker: Int64 = 0x15E7_0001

    var onHello: (@Sendable (UUID, CGSize, Double) -> Void)?
    var onSize: (@Sendable (UUID, CGSize, Double) -> Void)?
    var onDisconnect: (@Sendable (UUID) -> Void)?
    /// Something only the main thread can do: switch screens, change quality, the curtain.
    var onCommand: (@Sendable (UUID, [String: Any]) -> Void)?

    var count: Int { lock.withLock { clients.count } }

    func add(_ socket: PortalWebSocket) -> UUID {
        let id = UUID()
        lock.withLock { clients[id] = Client(socket: socket) }
        return id
    }

    func remove(_ id: UUID) {
        let removed = lock.withLock { clients.removeValue(forKey: id) != nil }
        if removed { onDisconnect?(id) }
    }

    func disconnectAll() {
        let sockets = lock.withLock { () -> [PortalWebSocket] in
            let all = clients.values.map(\.socket)
            clients.removeAll()
            latest = nil
            return all
        }
        sockets.forEach { $0.close() }
    }

    func setBounds(_ rect: CGRect) {
        lock.withLock { bounds = rect }
    }

    /// Characters to key codes for the current keyboard layout (built on the main thread).
    func setKeyCodes(_ codes: [String: CGKeyCode]) {
        lock.withLock { keyCodes = codes }
    }

    /// Frames sent since the last call.
    func takeSentCount() -> Int {
        lock.withLock {
            defer { sent = 0 }
            return sent
        }
    }

    func resetFrames() {
        lock.withLock { latest = nil }
    }

    /// The pointer, 0…1 across the streamed screen, or nil when it's on another screen.
    func cursorPosition() -> CGPoint? {
        let b = lock.withLock { bounds }
        guard b.width > 0, let location = CGEvent(source: nil)?.location, b.insetBy(dx: -1, dy: -1).contains(location) else { return nil }
        return CGPoint(x: (location.x - b.minX) / b.width, y: (location.y - b.minY) / b.height)
    }

    // MARK: Frames

    func publish(_ jpeg: Data) {
        let ready = lock.withLock { () -> [PortalWebSocket] in
            sequence += 1
            latest = jpeg
            return takeReady()
        }
        for socket in ready { socket.send(binary: jpeg) }
    }

    /// Must be called with the lock held.
    private func takeReady() -> [PortalWebSocket] {
        var out: [PortalWebSocket] = []
        for (id, client) in clients where client.unacked < Self.window && client.lastSent < sequence {
            clients[id]?.unacked += 1
            clients[id]?.lastSent = sequence
            sent += 1
            out.append(client.socket)
        }
        return out
    }

    private func acknowledged(_ id: UUID) {
        let next = lock.withLock { () -> (PortalWebSocket, Data)? in
            guard var client = clients[id] else { return nil }
            client.unacked = max(0, client.unacked - 1)
            clients[id] = client
            guard let latest, client.lastSent < sequence, client.unacked < Self.window else { return nil }
            clients[id]?.unacked += 1
            clients[id]?.lastSent = sequence
            sent += 1
            return (client.socket, latest)
        }
        if let (socket, data) = next { socket.send(binary: data) }
    }

    func broadcast(_ object: [String: Any]) {
        guard let text = Self.json(object) else { return }
        let sockets = lock.withLock { clients.values.map(\.socket) }
        sockets.forEach { $0.send(text: text) }
    }

    func send(_ object: [String: Any], to id: UUID) {
        guard let text = Self.json(object), let socket = lock.withLock({ clients[id]?.socket }) else { return }
        socket.send(text: text)
    }

    private static func json(_ object: [String: Any]) -> String? {
        guard let data = try? JSONSerialization.data(withJSONObject: object) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    // MARK: Messages from the phone

    func handle(_ id: UUID, _ text: String) {
        guard let data = text.data(using: .utf8),
              let m = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let type = m["t"] as? String else { return }
        func number(_ key: String) -> Double { (m[key] as? NSNumber)?.doubleValue ?? 0 }
        let flags = Self.flags(m["mods"] as? [String] ?? [])
        let clicks = max(1, Int64(number("n")))
        switch type {
        case "a":
            acknowledged(id)
        case "hello":
            onHello?(id, CGSize(width: number("w"), height: number("h")), max(1, number("dpr")))
            // A newcomer gets the current picture right away.
            let first = lock.withLock { () -> Data? in
                guard let latest else { return nil }
                clients[id]?.unacked += 1
                clients[id]?.lastSent = sequence
                return latest
            }
            if let first, let socket = lock.withLock({ clients[id]?.socket }) { socket.send(binary: first) }
        case "size":
            onSize?(id, CGSize(width: number("w"), height: number("h")), max(1, number("dpr")))

        // Touch: at the spot touched.
        case "h":
            mouse(.mouseMoved, at: point(number("x"), number("y")))
        case "d":
            let p = point(number("x"), number("y"))
            mouse(.mouseMoved, at: p)
            mouse(.leftMouseDown, at: p, flags: flags)
            leftDown = true
        case "m":
            mouse(leftDown ? .leftMouseDragged : .mouseMoved, at: point(number("x"), number("y")))
        case "u":
            mouse(.leftMouseUp, at: point(number("x"), number("y")))
            leftDown = false
        case "c":
            let p = point(number("x"), number("y"))
            mouse(.mouseMoved, at: p)
            click(at: p, button: .left, clicks: clicks, flags: flags)
        case "r":
            let p = point(number("x"), number("y"))
            mouse(.mouseMoved, at: p)
            click(at: p, button: .right, clicks: 1, flags: flags)

        // Pad: the Mac's pointer moves by the finger's travel.
        case "rel":
            let p = moveBy(dx: number("dx"), dy: number("dy"))
            if let p { send(["t": "cur", "x": p.x, "y": p.y], to: id) }
        case "tc":
            guard let p = currentPoint() else { return }
            click(at: p, button: m["b"] as? String == "r" ? .right : .left, clicks: clicks, flags: flags)
        case "td":
            guard let p = currentPoint() else { return }
            mouse(.leftMouseDown, at: p, flags: flags)
            leftDown = true
        case "tu":
            guard let p = currentPoint() else { return }
            mouse(.leftMouseUp, at: p)
            leftDown = false

        case "s":
            // Touch mode scrolls where the fingers are; pad mode wherever the pointer is.
            if number("rel") == 0 { mouse(.mouseMoved, at: point(number("x"), number("y"))) }
            if let event = CGEvent(scrollWheelEvent2Source: source, units: .pixel, wheelCount: 2,
                                   wheel1: Int32(number("dy").rounded()), wheel2: Int32(number("dx").rounded()), wheel3: 0) {
                post(event)
            }
        case "k":
            if let string = m["s"] as? String { typeText(string) }
        case "key":
            if let name = m["c"] as? String { key(name, mods: m["mods"] as? [String] ?? []) }
        default:
            onCommand?(id, m)
        }
    }

    private func point(_ x: Double, _ y: Double) -> CGPoint {
        let b = lock.withLock { bounds }
        return CGPoint(x: b.minX + min(1, max(0, x)) * b.width, y: b.minY + min(1, max(0, y)) * b.height)
    }

    /// Where the pointer is, pulled onto the streamed screen if it has wandered off it.
    private func currentPoint() -> CGPoint? {
        let b = lock.withLock { bounds }
        guard b.width > 0, let location = CGEvent(source: nil)?.location else { return nil }
        return CGPoint(x: min(b.maxX - 1, max(b.minX, location.x)), y: min(b.maxY - 1, max(b.minY, location.y)))
    }

    /// Moves the pointer by a distance in Mac points; returns where it ended, 0…1.
    private func moveBy(dx: Double, dy: Double) -> CGPoint? {
        let b = lock.withLock { bounds }
        guard b.width > 0, let from = currentPoint() else { return nil }
        let to = CGPoint(x: min(b.maxX - 1, max(b.minX, from.x + dx)), y: min(b.maxY - 1, max(b.minY, from.y + dy)))
        guard let event = CGEvent(mouseEventSource: source, mouseType: leftDown ? .leftMouseDragged : .mouseMoved,
                                  mouseCursorPosition: to, mouseButton: .left) else { return nil }
        event.setIntegerValueField(.mouseEventDeltaX, value: Int64((to.x - from.x).rounded()))
        event.setIntegerValueField(.mouseEventDeltaY, value: Int64((to.y - from.y).rounded()))
        post(event)
        return CGPoint(x: (to.x - b.minX) / b.width, y: (to.y - b.minY) / b.height)
    }

    private func click(at point: CGPoint, button: CGMouseButton, clicks: Int64, flags: CGEventFlags) {
        let (down, up): (CGEventType, CGEventType) = button == .right ? (.rightMouseDown, .rightMouseUp) : (.leftMouseDown, .leftMouseUp)
        mouse(down, at: point, button: button, clicks: clicks, flags: flags)
        mouse(up, at: point, button: button, clicks: clicks, flags: flags)
    }

    private func mouse(_ type: CGEventType, at point: CGPoint, button: CGMouseButton = .left, clicks: Int64 = 1, flags: CGEventFlags = []) {
        guard lock.withLock({ bounds.width > 0 }),
              let event = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: point, mouseButton: button) else { return }
        event.setIntegerValueField(.mouseEventClickState, value: clicks)
        if !flags.isEmpty { event.flags = flags }
        post(event)
    }

    private func post(_ event: CGEvent) {
        event.setIntegerValueField(.eventSourceUserData, value: Self.eventMarker)
        event.post(tap: .cghidEventTap)
    }

    // MARK: Keyboard

    private func typeText(_ string: String) {
        let units = Array(string.utf16)
        var index = 0
        while index < units.count {
            let chunk = Array(units[index..<min(units.count, index + 20)])
            index += chunk.count
            for down in [true, false] {
                guard let event = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: down) else { continue }
                chunk.withUnsafeBufferPointer { event.keyboardSetUnicodeString(stringLength: chunk.count, unicodeString: $0.baseAddress) }
                post(event)
            }
        }
    }

    private static let namedKeys: [String: CGKeyCode] = [
        "backspace": 51, "enter": 36, "tab": 48, "esc": 53, "space": 49, "delete": 117,
        "left": 123, "right": 124, "down": 125, "up": 126, "home": 115, "end": 119, "pageup": 116, "pagedown": 121,
        "f1": 122, "f2": 120, "f3": 99, "f4": 118, "f5": 96, "f6": 97, "f7": 98, "f8": 100, "f9": 101, "f10": 109, "f11": 103, "f12": 111,
    ]

    /// US positions, for when the layout lookup has nothing (e.g. before the first phone said hello).
    private static let usKeys: [String: CGKeyCode] = [
        "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9, "b": 11, "q": 12, "w": 13, "e": 14, "r": 15,
        "y": 16, "t": 17, "1": 18, "2": 19, "3": 20, "4": 21, "6": 22, "5": 23, "=": 24, "9": 25, "7": 26, "-": 27, "8": 28, "0": 29,
        "]": 30, "o": 31, "u": 32, "[": 33, "i": 34, "p": 35, "l": 37, "j": 38, "'": 39, "k": 40, ";": 41, "\\": 42, ",": 43, "/": 44,
        "n": 45, "m": 46, ".": 47, "`": 50,
    ]

    private static let modifierKeys: [(name: String, code: CGKeyCode, flag: CGEventFlags)] = [
        ("ctrl", 59, .maskControl), ("alt", 58, .maskAlternate), ("shift", 56, .maskShift), ("cmd", 55, .maskCommand),
    ]

    private static func flags(_ mods: [String]) -> CGEventFlags {
        var flags: CGEventFlags = []
        for m in modifierKeys where mods.contains(m.name) { flags.insert(m.flag) }
        return flags
    }

    /// A key, with modifiers held down around it the way fingers would.
    private func key(_ name: String, mods: [String]) {
        let lower = name.lowercased()
        let layout = lock.withLock { keyCodes }
        guard let code = Self.namedKeys[lower] ?? layout[lower] ?? Self.usKeys[lower] else {
            if mods.isEmpty { typeText(name) }
            return
        }
        let held = Self.modifierKeys.filter { mods.contains($0.name) }
        var flags: CGEventFlags = []
        for m in held {
            flags.insert(m.flag)
            keyEvent(m.code, down: true, flags: flags)
        }
        keyEvent(code, down: true, flags: flags)
        keyEvent(code, down: false, flags: flags)
        for m in held.reversed() {
            flags.remove(m.flag)
            keyEvent(m.code, down: false, flags: flags)
        }
    }

    private func keyEvent(_ code: CGKeyCode, down: Bool, flags: CGEventFlags) {
        guard let event = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down) else { return }
        event.flags = flags
        post(event)
    }
}
