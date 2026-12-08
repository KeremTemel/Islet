import AppKit
import CoreImage.CIFilterBuiltins
import Observation
import QuickLookThumbnailing
import SystemConfiguration
import UniformTypeIdentifiers

/// The Portal: things sent from the iPhone with AirDrop burst out of an opening on the right edge
/// of the screen and land on a small shelf; files dragged to that edge (or dropped on the notch's
/// Portal tab) are sucked in and sent with AirDrop. An optional Wi-Fi web app (opened from a QR
/// code) is kept as a fallback for devices without AirDrop.
@MainActor
@Observable
final class PortalService {
    enum Kind: String, Sendable {
        case image, video, file, text, link

        static func of(url: URL) -> Kind {
            guard let type = UTType(filenameExtension: url.pathExtension) else { return .file }
            if type.conforms(to: .image) { return .image }
            if type.conforms(to: .movie) || type.conforms(to: .video) { return .video }
            return .file
        }
    }

    struct Item: Identifiable, Equatable {
        let id = UUID()
        var name: String
        var kind: Kind
        var url: URL?
        var text: String?
        var thumbnail: NSImage?
        var viaAirDrop = false
        let date = Date()

        static func == (a: Item, b: Item) -> Bool { a.id == b.id && a.thumbnail === b.thumbnail }
    }

    enum Transfer: Equatable {
        case receiving(name: String, kind: Kind, progress: Double)
        case arrived(Item)
        case sending(name: String, kind: Kind, airDrop: Bool)
    }

    struct OutboxItem: Sendable {
        let id: String
        let name: String
        let kind: Kind
        let url: URL?
        let text: String?
        let size: Int
        let date: Date
    }

    private(set) var isRunning = false
    private(set) var port: UInt16 = 0
    private(set) var errorMessage: String?
    /// Drives the notch's portal state.
    private(set) var transfer: Transfer?
    private(set) var recent: [Item] = []
    private(set) var lastPhoneSeen: Date?
    private(set) var phoneName: String?
    /// AirDrop arrivals are being watched for.
    private(set) var watchingAirDrop = false
    private(set) var airDropError: String?

    @ObservationIgnored var onArrived: ((Item) -> Void)?
    @ObservationIgnored var addToTrayHandler: (([URL]) -> Void)?
    @ObservationIgnored private let settings = AppSettings.shared
    @ObservationIgnored private let server = PortalHTTPServer()
    @ObservationIgnored private let store = PortalStore()
    @ObservationIgnored private var clearWork: DispatchWorkItem?
    @ObservationIgnored let edge: EdgePortalController
    @ObservationIgnored let shelf: PortalShelfController
    @ObservationIgnored private let watcher = AirDropWatcher()
    @ObservationIgnored private var observing = false
    @ObservationIgnored private var watcherWanted = false

    /// For views that are not handed the model (e.g. tray item context menus).
    static weak var shared: PortalService?

    init() {
        edge = EdgePortalController(settings: AppSettings.shared)
        shelf = PortalShelfController(settings: AppSettings.shared)
        Self.shared = self
        watcher.onArrive = { [weak self] urls in self?.receivedAirDrop(urls) }
        watcher.onStatus = { [weak self] status in
            guard let self else { return }
            self.watchingAirDrop = status == .watching
            self.airDropError = status == .denied ? "İndirilenler klasörüne erişim izni yok" : nil
        }
        edge.onDrop = { [weak self] urls, point in self?.airDrop(urls, from: point, viaEdge: true) }
    }

    var isPhoneConnected: Bool {
        guard let lastPhoneSeen else { return false }
        return Date().timeIntervalSince(lastPhoneSeen) < 15
    }

    // MARK: Lifecycle

    func apply() {
        let on = settings.portalEnabled
        if on && settings.portalWebEnabled { start() } else { stop() }
        if on && settings.portalWatchAirDrop {
            if !watcherWanted {
                watcherWanted = true
                watcher.start()
            }
        } else if watcherWanted {
            watcherWanted = false
            watcher.stop()
        }
        edge.setSendZone(on ? settings.portalSendZone : 0)
        shelf.setEnabled(on && settings.portalShowOnMac)
        if !observing { observeSettings() }
    }

    /// The portal's own switches; kept apart from the app-wide observer so dragging the
    /// send-zone slider does not reload everything else.
    private func observeSettings() {
        observing = true
        withObservationTracking {
            _ = settings.portalWebEnabled
            _ = settings.portalWatchAirDrop
            _ = settings.portalSendZone
            _ = settings.portalShowOnMac
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.apply()
                self.observeSettings()
            }
        }
    }

    /// Tries the Downloads folder again (after the user granted access).
    func retryAirDropWatch() {
        watcher.stop()
        if watcherWanted { watcher.start() }
    }

    private func start() {
        guard !isRunning else { return }
        if settings.portalToken.isEmpty { regenerateToken() }
        store.token = settings.portalToken
        store.folder = saveFolder
        store.macName = Host.current().localizedName ?? "Mac"
        let ref = WeakRef(self)
        server.router = { [store] request, connection in
            store.route(request, connection, service: ref)
        }
        do {
            port = try server.start()
            isRunning = true
            errorMessage = nil
        } catch {
            isRunning = false
            errorMessage = "Sunucu başlatılamadı: \(error.localizedDescription)"
        }
    }

    func stop() {
        server.stop()
        isRunning = false
        port = 0
    }

    func regenerateToken() {
        var bytes = [UInt8](repeating: 0, count: 16)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        settings.portalToken = bytes.map { String(format: "%02x", $0) }.joined()
        store.token = settings.portalToken
    }

    func folderChanged() {
        store.folder = saveFolder
    }

    var saveFolder: URL {
        if !settings.portalFolderPath.isEmpty { return URL(fileURLWithPath: settings.portalFolderPath, isDirectory: true) }
        return FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Islet Portal", isDirectory: true)
    }

    // MARK: Pairing

    /// `http://<name>.local:<port>/?k=<token>` — what the QR code opens.
    var pairingURL: URL? {
        guard isRunning, let host = SCDynamicStoreCopyLocalHostName(nil) as String? else { return nil }
        return URL(string: "http://\(host).local:\(port)/?k=\(settings.portalToken)")
    }

    /// Same link with the Wi-Fi IP address, for networks where `.local` names do not resolve.
    var ipURL: URL? {
        guard isRunning, let ip = Self.localIPv4() else { return nil }
        return URL(string: "http://\(ip):\(port)/?k=\(settings.portalToken)")
    }

    func qrImage(for url: URL, size: CGFloat = 220) -> NSImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(url.absoluteString.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        let scale = size / output.extent.width
        let scaled = output.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let rep = NSCIImageRep(ciImage: scaled)
        let image = NSImage(size: rep.size)
        image.addRepresentation(rep)
        return image
    }

    private static func localIPv4() -> String? {
        var addresses: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&addresses) == 0, let first = addresses else { return nil }
        defer { freeifaddrs(addresses) }
        var fallback: String?
        for ptr in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let ifa = ptr.pointee
            guard let addr = ifa.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET),
                  (ifa.ifa_flags & UInt32(IFF_UP)) != 0, (ifa.ifa_flags & UInt32(IFF_LOOPBACK)) == 0 else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            getnameinfo(addr, socklen_t(addr.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST)
            let ip = String(cString: host)
            let name = String(cString: ifa.ifa_name)
            if name == "en0" { return ip }
            if fallback == nil, name.hasPrefix("en") { fallback = ip }
        }
        return fallback
    }

    // MARK: Events from the server (main actor)

    func phoneSaidHello(name: String) {
        let firstTime = !isPhoneConnected
        lastPhoneSeen = Date()
        phoneName = name
        if firstTime { NSSound(named: "Pop")?.play() }
    }

    func phonePolled() {
        lastPhoneSeen = Date()
    }

    func receiving(name: String, kind: Kind, progress: Double) {
        clearWork?.cancel()
        let new = Transfer.receiving(name: name, kind: kind, progress: progress)
        if case let .receiving(_, _, old)? = transfer, abs(old - progress) < 0.02, progress < 1 { return }
        transfer = new
    }

    func receiveFailed() {
        transfer = nil
    }

    func received(file url: URL) {
        let kind = Kind.of(url: url)
        var item = Item(name: url.lastPathComponent, kind: kind, url: url)
        finishArrival(&item)
        let request = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: 160, height: 160),
                                                   scale: NSScreen.main?.backingScaleFactor ?? 2, representationTypes: .thumbnail)
        let id = item.id
        QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { [weak self] rep, _ in
            let image = rep?.nsImage
            Task { @MainActor in self?.attachThumbnail(image, to: id) }
        }
        if kind == .image, settings.portalCopyImages, let image = NSImage(contentsOf: url) {
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.writeObjects([image, url as NSURL])
        }
    }

    func received(text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let link = Self.linkURL(in: trimmed)
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(trimmed, forType: .string)
        var item = Item(name: link?.host() ?? "Metin", kind: link == nil ? .text : .link, url: link, text: trimmed)
        finishArrival(&item)
        if let link, settings.portalOpenLinks {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { NSWorkspace.shared.open(link) }
        }
    }

    private static func linkURL(in text: String) -> URL? {
        guard !text.contains(" "), !text.contains("\n") else { return nil }
        let candidate = text.hasPrefix("www.") ? "https://" + text : text
        guard let url = URL(string: candidate), let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https", url.host() != nil else { return nil }
        return url
    }

    private func finishArrival(_ item: inout Item) {
        lastPhoneSeen = Date()
        recent.insert(item, at: 0)
        if recent.count > 12 { recent.removeLast() }
        showTransfer(.arrived(item), for: 4.5)
        if settings.portalSound { NSSound(named: "Submarine")?.play() }
        onArrived?(item)
    }

    private func attachThumbnail(_ image: NSImage?, to id: UUID) {
        guard let image, let index = recent.firstIndex(where: { $0.id == id }) else { return }
        recent[index].thumbnail = image
        if case let .arrived(current)? = transfer, current.id == id {
            transfer = .arrived(recent[index])
        }
    }

    private func showTransfer(_ value: Transfer, for seconds: TimeInterval) {
        transfer = value
        clearWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.transfer = nil }
        }
        clearWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    // MARK: Mac → iPhone

    /// Puts files in the outbox; the phone's page picks them up within a couple of seconds.
    func send(files urls: [URL]) {
        guard !urls.isEmpty else { return }
        for url in urls {
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            store.enqueue(OutboxItem(id: UUID().uuidString, name: url.lastPathComponent, kind: Kind.of(url: url),
                                     url: url, text: nil, size: size, date: Date()))
        }
        let first = urls[0]
        let name = urls.count == 1 ? first.lastPathComponent : "\(urls.count) öğe"
        showTransfer(.sending(name: name, kind: urls.count == 1 ? Kind.of(url: first) : .file, airDrop: false), for: 2.6)
        if settings.portalSound { NSSound(named: "Bottle")?.play() }
    }

    func send(text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        store.enqueue(OutboxItem(id: UUID().uuidString, name: "Metin", kind: Self.linkURL(in: trimmed) == nil ? .text : .link,
                                 url: nil, text: trimmed, size: trimmed.utf8.count, date: Date()))
        showTransfer(.sending(name: String(trimmed.prefix(40)), kind: .text, airDrop: false), for: 2.6)
        if settings.portalSound { NSSound(named: "Bottle")?.play() }
    }

    /// Sends whatever is on the Mac clipboard: files, an image, or text.
    func sendClipboard() {
        let pb = NSPasteboard.general
        if let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty {
            send(files: urls)
        } else if let image = NSImage(pasteboard: pb), let tiff = image.tiffRepresentation,
                  let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("Pano-\(Int(Date().timeIntervalSince1970)).png")
            if (try? png.write(to: url)) != nil { send(files: [url]) }
        } else if let text = pb.string(forType: .string) {
            send(text: text)
        }
    }

    // MARK: AirDrop in

    /// Files that just arrived over AirDrop: out of the edge portal and onto the shelf.
    func receivedAirDrop(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        Task { @MainActor in
            var items: [Item] = []
            for url in urls {
                var item = Item(name: url.lastPathComponent, kind: Kind.of(url: url), url: url)
                item.viaAirDrop = true
                item.thumbnail = await Self.thumbnail(for: url, size: 240)
                items.append(item)
            }
            arrive(items)
        }
    }

    private func arrive(_ items: [Item]) {
        for item in items.reversed() { recent.insert(item, at: 0) }
        if recent.count > 12 { recent.removeLast(recent.count - 12) }
        if settings.portalSound { NSSound(named: "Submarine")?.play() }

        if settings.portalShowOnMac {
            let screen = edge.mouseScreen
            let urls = items.compactMap(\.url)
            let targets = shelf.reserve(urls, on: screen)
            edge.arrive(images: items.map { $0.thumbnail ?? EdgePortalController.sampleImage() }, on: screen,
                        targets: targets, targetSize: PortalShelfController.thumb) { [weak self] index in
                guard index < urls.count else { return }
                self?.shelf.land(urls[index])
            }
        } else if let first = items.first {
            showTransfer(.arrived(first), for: 4.5)
        }

        for item in items { onArrived?(item) }
        if settings.portalCopyImages, let image = items.first(where: { $0.kind == .image })?.url.flatMap({ NSImage(contentsOf: $0) }) {
            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()
            pasteboard.writeObjects([image])
        }
    }

    /// Plays the chosen effect once (Settings › Dene).
    func previewEffect(_ effect: PortalEffect? = nil) {
        edge.preview(effect)
    }

    func addToTray(_ urls: [URL]) {
        addToTrayHandler?(urls)
    }

    // MARK: AirDrop out

    /// Sends files (or a web link) with AirDrop, through the edge portal when effects are on.
    /// `point` is where the item starts its flight (screen coordinates); the notch by default.
    func airDrop(_ urls: [URL], from point: NSPoint? = nil, viaEdge: Bool = false) {
        guard !urls.isEmpty else { return }
        if settings.portalSound { NSSound(named: "Bottle")?.play() }
        let first = urls[0]
        guard settings.portalEnabled, settings.portalShowOnMac else {
            if viaEdge { edge.dropHandledWithoutAnimation() }
            let name = urls.count == 1 ? Self.displayName(first) : "\(urls.count) öğe"
            showTransfer(.sending(name: name, kind: first.isFileURL ? Kind.of(url: first) : .link, airDrop: true), for: 2.2)
            performAirDrop(urls)
            return
        }
        let start = point ?? Self.notchPoint(on: edge.mouseScreen)
        Task { @MainActor [weak self] in
            let image: NSImage
            if first.isFileURL {
                image = await Self.thumbnail(for: first, size: 240)
            } else {
                image = Self.linkCard(first)
            }
            guard let self else { return }
            self.edge.send(image: image, from: start) { [weak self] in self?.performAirDrop(urls) }
        }
    }

    /// Sends whatever is on the clipboard with AirDrop: files, an image, a link or text.
    func airDropClipboard() {
        let pasteboard = NSPasteboard.general
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty {
            airDrop(urls)
        } else if let image = NSImage(pasteboard: pasteboard), let tiff = image.tiffRepresentation,
                  let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
            let url = Self.outFolder().appendingPathComponent("Pano-\(Int(Date().timeIntervalSince1970)).png")
            if (try? png.write(to: url)) != nil { airDrop([url]) }
        } else if let text = pasteboard.string(forType: .string) {
            airDrop(text: text)
        }
    }

    /// A link goes as a link; other text travels as a small note file.
    func airDrop(text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if let link = Self.linkURL(in: trimmed) {
            airDrop([link])
        } else {
            let url = Self.outFolder().appendingPathComponent("Not-\(Int(Date().timeIntervalSince1970)).txt")
            if (try? trimmed.write(to: url, atomically: true, encoding: .utf8)) != nil { airDrop([url]) }
        }
    }

    private func performAirDrop(_ urls: [URL]) {
        NSApp.activate(ignoringOtherApps: true)
        if let service = NSSharingService(named: .sendViaAirDrop), service.canPerform(withItems: urls) {
            service.perform(withItems: urls)
        } else {
            NSSound.beep()
            if urls.allSatisfy(\.isFileURL) { NSWorkspace.shared.activateFileViewerSelecting(urls) }
        }
    }

    // MARK: Helpers

    private static func displayName(_ url: URL) -> String {
        url.isFileURL ? url.lastPathComponent : (url.host() ?? url.absoluteString)
    }

    /// Just under the notch on `screen`, where drops on the Portal tab start their flight.
    private static func notchPoint(on screen: NSScreen) -> NSPoint {
        NSPoint(x: screen.frame.midX, y: screen.frame.maxY - 70)
    }

    private static func outFolder() -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Islet Portal Out", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    static func thumbnail(for url: URL, size: CGFloat) async -> NSImage {
        let box: SendableBox<NSImage?> = await withCheckedContinuation { continuation in
            let request = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: size, height: size), scale: 2,
                                                       representationTypes: .thumbnail)
            QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { rep, _ in
                continuation.resume(returning: SendableBox(rep?.nsImage))
            }
        }
        return box.value ?? NSWorkspace.shared.icon(forFile: url.path)
    }

    /// A little card for a web link travelling through the portal.
    private static func linkCard(_ url: URL) -> NSImage {
        NSImage(size: NSSize(width: 240, height: 240), flipped: false) { rect in
            NSColor(white: 0.12, alpha: 1).setFill()
            rect.fill()
            let symbol = NSImage(systemSymbolName: "link", accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: 90, weight: .semibold))
            symbol?.isTemplate = true
            if let symbol {
                let tinted = NSImage(size: symbol.size, flipped: false) { r in
                    symbol.draw(in: r)
                    NSColor.white.set()
                    r.fill(using: .sourceAtop)
                    return true
                }
                tinted.draw(in: NSRect(x: (rect.width - symbol.size.width) / 2, y: 90, width: symbol.size.width, height: symbol.size.height))
            }
            let host = (url.host() ?? url.absoluteString) as NSString
            let style = NSMutableParagraphStyle()
            style.alignment = .center
            host.draw(in: NSRect(x: 12, y: 36, width: rect.width - 24, height: 34),
                      withAttributes: [.font: NSFont.systemFont(ofSize: 22, weight: .semibold),
                                       .foregroundColor: NSColor.white, .paragraphStyle: style])
            return true
        }
    }
}

// MARK: - Request handling (runs on the server queue)

/// Thread-safe state the HTTP router needs: the token, where to save, and the outbox.
final class PortalStore: @unchecked Sendable {
    private let lock = NSLock()
    private var _token = ""
    private var _folder = URL(fileURLWithPath: NSTemporaryDirectory())
    private var _macName = "Mac"
    private var outbox: [PortalService.OutboxItem] = []

    var token: String {
        get { lock.withLock { _token } }
        set { lock.withLock { _token = newValue } }
    }
    var folder: URL {
        get { lock.withLock { _folder } }
        set { lock.withLock { _folder = newValue } }
    }
    var macName: String {
        get { lock.withLock { _macName } }
        set { lock.withLock { _macName = newValue } }
    }

    func enqueue(_ item: PortalService.OutboxItem) {
        lock.withLock {
            outbox.append(item)
            // Keep the last 30 items from the past 6 hours.
            outbox.removeAll { Date().timeIntervalSince($0.date) > 6 * 3600 }
            if outbox.count > 30 { outbox.removeFirst(outbox.count - 30) }
        }
    }

    private func outboxItem(id: String) -> PortalService.OutboxItem? {
        lock.withLock { outbox.first { $0.id == id } }
    }

    private var outboxSnapshot: [PortalService.OutboxItem] { lock.withLock { outbox } }

    private func authorized(_ request: PortalRequest) -> Bool {
        let given = request.query["k"] ?? request.headers["x-islet-key"] ?? ""
        let expected = token
        guard !expected.isEmpty, given.utf8.count == expected.utf8.count else { return false }
        // Constant-time comparison.
        return zip(given.utf8, expected.utf8).reduce(0) { $0 | ($1.0 ^ $1.1) } == 0
    }

    private func onMain(_ body: @escaping @MainActor () -> Void) {
        DispatchQueue.main.async { MainActor.assumeIsolated(body) }
    }

    func route(_ request: PortalRequest, _ conn: PortalConnection, service ref: WeakRef<PortalService>) {
        guard request.fromLocalNetwork else { conn.respond(status: 403); return }

        switch (request.method, request.path) {
        case ("GET", "/"), ("GET", "/index.html"):
            guard authorized(request) else {
                conn.respond(status: 403, contentType: "text/html; charset=utf-8", body: Data(PortalWebApp.forbidden.utf8))
                return
            }
            conn.respond(status: 200, contentType: "text/html; charset=utf-8",
                         body: Data(PortalWebApp.page(token: token, macName: macName).utf8))

        case ("GET", "/manifest.json"):
            guard authorized(request) else { conn.respond(status: 403); return }
            conn.respond(status: 200, contentType: "application/manifest+json", body: Data(PortalWebApp.manifest(token: token).utf8))

        case ("GET", "/icon.png"), ("GET", "/apple-touch-icon.png"), ("GET", "/favicon.ico"):
            conn.respond(status: 200, contentType: "image/png", headers: ["Cache-Control": "max-age=86400"], body: Self.iconPNG)

        case ("POST", "/api/hello"):
            guard authorized(request) else { conn.respond(status: 403); return }
            let length = min(request.contentLength ?? 0, 4096)
            conn.readBody(length: length) { [weak self] data in
                let name = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }?["name"] as? String ?? "iPhone"
                self?.onMain { ref.value?.phoneSaidHello(name: name) }
                conn.respondJSON(["mac": self?.macName ?? "Mac"])
            }

        case ("POST", "/api/text"):
            guard authorized(request) else { conn.respond(status: 403); return }
            guard let length = request.contentLength, length <= 1_000_000 else { conn.respond(status: 413); return }
            conn.readBody(length: length) { [weak self] data in
                guard let data, let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let text = object["text"] as? String else { conn.respond(status: 400); return }
                self?.onMain { ref.value?.received(text: text) }
                conn.respondJSON(["ok": true])
            }

        case ("POST", "/api/upload"):
            guard authorized(request) else { conn.respond(status: 403); return }
            guard let length = request.contentLength else { conn.respond(status: 411); return }
            receiveUpload(request, conn, length: length, service: ref)

        case ("GET", "/api/outbox"):
            guard authorized(request) else { conn.respond(status: 403); return }
            onMain { ref.value?.phonePolled() }
            let items: [[String: Any]] = outboxSnapshot.map { item in
                var d: [String: Any] = ["id": item.id, "name": item.name, "kind": item.kind.rawValue,
                                        "size": item.size, "date": item.date.timeIntervalSince1970]
                if let text = item.text { d["text"] = text }
                return d
            }
            conn.respondJSON(["items": items])

        case ("GET", "/api/outbox/file"):
            guard authorized(request) else { conn.respond(status: 403); return }
            guard let id = request.query["id"], let item = outboxItem(id: id), let url = item.url else {
                conn.respond(status: 404)
                return
            }
            let type = UTType(filenameExtension: url.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
            conn.respondFile(url, contentType: type, filename: item.name)

        default:
            conn.respond(status: 404)
        }
    }

    private func receiveUpload(_ request: PortalRequest, _ conn: PortalConnection, length: Int, service ref: WeakRef<PortalService>) {
        let rawName = request.headers["x-filename"].flatMap { $0.removingPercentEncoding } ?? "Portal"
        let name = Self.sanitize(rawName, contentType: request.headers["content-type"])
        let folder = self.folder
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let destination = Self.uniqueURL(in: folder, name: name)
        let partial = destination.appendingPathExtension("isletpart")
        guard FileManager.default.createFile(atPath: partial.path, contents: nil),
              let handle = try? FileHandle(forWritingTo: partial) else {
            conn.respond(status: 500)
            return
        }
        let kind = PortalService.Kind.of(url: destination)
        let displayName = destination.lastPathComponent
        onMain { ref.value?.receiving(name: displayName, kind: kind, progress: 0) }
        let reported = LockedCounter()
        conn.streamBody(total: length, into: handle, progress: { [weak self] bytes in
            let fraction = length > 0 ? Double(bytes) / Double(length) : 1
            guard reported.advance(to: Int(fraction * 50)) else { return } // ~2% steps
            self?.onMain { ref.value?.receiving(name: displayName, kind: kind, progress: fraction) }
        }, completion: { [weak self] ok in
            try? handle.close()
            if ok, (try? FileManager.default.moveItem(at: partial, to: destination)) != nil {
                self?.onMain { ref.value?.received(file: destination) }
                conn.respondJSON(["ok": true])
            } else {
                try? FileManager.default.removeItem(at: partial)
                self?.onMain { ref.value?.receiveFailed() }
                conn.respond(status: 400)
            }
        })
    }

    private static func sanitize(_ name: String, contentType: String?) -> String {
        var clean = name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if clean.isEmpty || clean.hasPrefix(".") { clean = "Portal-\(Int(Date().timeIntervalSince1970))" + clean }
        if (clean as NSString).pathExtension.isEmpty, let type = contentType.flatMap({ UTType(mimeType: $0) }),
           let ext = type.preferredFilenameExtension {
            clean += ".\(ext)"
        }
        return String(clean.prefix(180))
    }

    private static func uniqueURL(in folder: URL, name: String) -> URL {
        var url = folder.appendingPathComponent(name)
        let base = (name as NSString).deletingPathExtension
        let ext = (name as NSString).pathExtension
        var n = 2
        while FileManager.default.fileExists(atPath: url.path) || FileManager.default.fileExists(atPath: url.path + ".isletpart") {
            url = folder.appendingPathComponent(ext.isEmpty ? "\(base) (\(n))" : "\(base) (\(n)).\(ext)")
            n += 1
        }
        return url
    }

    static let iconPNG: Data = {
        let size = NSSize(width: 180, height: 180)
        let image = NSImage(size: size)
        image.lockFocus()
        NSColor(red: 0.02, green: 0.02, blue: 0.04, alpha: 1).setFill()
        NSRect(origin: .zero, size: size).fill()
        NSApp.applicationIconImage?.draw(in: NSRect(x: 10, y: 10, width: 160, height: 160))
        image.unlockFocus()
        guard let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]) else { return Data() }
        return png
    }()
}

/// Hands a main-actor object to background closures without retaining it.
final class WeakRef<T: AnyObject>: @unchecked Sendable {
    weak var value: T?
    init(_ value: T) { self.value = value }
}

final class LockedCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var value = -1
    /// Returns true when `step` is a new, higher step.
    func advance(to step: Int) -> Bool {
        lock.withLock {
            guard step > value else { return false }
            value = step
            return true
        }
    }
}
