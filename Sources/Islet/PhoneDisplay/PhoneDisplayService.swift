import AppKit
import CoreImage
import IsletPrivate
import Observation
import OSLog
import ScreenCaptureKit
import SystemConfiguration

enum PhoneDisplayQuality: String, CaseIterable, Identifiable {
    case smooth, balanced, sharp
    var id: String { rawValue }
    var title: String {
        switch self {
        case .smooth: "Akıcı"
        case .balanced: "Dengeli"
        case .sharp: "Keskin"
        }
    }
    /// Pixels streamed per point of the extra screen.
    var factor: Double {
        switch self {
        case .smooth: 1
        case .balanced: 1.5
        case .sharp: 2
        }
    }
    /// Pixels streamed per point when showing the Mac's own (bigger) screen.
    var mirrorFactor: Double {
        switch self {
        case .smooth: 0.8
        case .balanced: 1.2
        case .sharp: 1.6
        }
    }
    var jpeg: Double {
        switch self {
        case .smooth: 0.5
        case .balanced: 0.62
        case .sharp: 0.74
        }
    }
}

/// What the phone is showing.
enum PhoneTarget: Equatable {
    /// A real screen of the Mac (the main one by default).
    case display(CGDirectDisplayID)
    /// An extra screen Islet adds for the phone.
    case virtual
}

/// Lets an iPhone see and use the Mac: by default it shows the Mac's own screen with everything already
/// open on it (or, if chosen, an extra screen Islet adds), streamed to a page in the phone's Safari over
/// Wi‑Fi — or over Tailscale from anywhere — and turns touches into pointer moves, clicks, scrolls and keys.
@MainActor
@Observable
final class PhoneDisplayService {
    enum Phase: Equatable {
        case off
        case waiting
        case starting
        case live
        case failed(String)
    }

    private(set) var phase: Phase = .off
    private(set) var port: UInt16 = 0
    private(set) var clients = 0
    private(set) var displaySize: CGSize?
    private(set) var fps = 0
    private(set) var needsScreenRecording = false
    private(set) var needsAccessibility = false
    private(set) var target: PhoneTarget?
    private(set) var curtainOn = false
    private(set) var screenLocked = false

    @ObservationIgnored var onConnected: ((Bool) -> Void)?
    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private let server = PortalHTTPServer()
    @ObservationIgnored private let hub = PhoneHub()
    @ObservationIgnored private let tokenBox = LockedString()
    @ObservationIgnored private let remoteBox = LockedString()
    @ObservationIgnored private let power = PhonePower()
    @ObservationIgnored private let curtain = PhoneCurtain()
    @ObservationIgnored private var display: CGVirtualDisplay?
    @ObservationIgnored private var stream: SCStream?
    @ObservationIgnored private var output: PhoneFrameOutput?
    @ObservationIgnored private var viewport = CGSize(width: 852, height: 393)
    @ObservationIgnored private var devicePixelRatio = 3.0
    @ObservationIgnored private var teardown: DispatchWorkItem?
    @ObservationIgnored private var statsTimer: Timer?
    @ObservationIgnored private var observing = false
    @ObservationIgnored private var capturing = false
    @ObservationIgnored private var permissionRetry: Timer?
    @ObservationIgnored private var applied: (quality: PhoneDisplayQuality, scale: Double, mode: PhoneScreenMode)?
    nonisolated static let log = Logger(subsystem: "app.islet.Islet", category: "phone")

    init(settings: AppSettings) {
        self.settings = settings
    }

    /// Whether an extra screen can be added (the Mac's own screen can always be shown).
    var isAvailable: Bool { IsletVirtualDisplayAvailable() }

    // MARK: Settings

    func apply() {
        if settings.phoneDisplayEnabled { startServer() } else { stopAll() }
        remoteBox.value = settings.phoneRemoteEnabled ? "1" : ""
        power.keepAwake(settings.phoneDisplayEnabled && settings.phoneRemoteEnabled && settings.phoneKeepAwake)
        applied = (settings.phoneDisplayQuality, settings.phoneDisplayScale, settings.phoneDisplayMode)
        if !observing {
            observing = true
            observe()
        }
    }

    private func observe() {
        withObservationTracking {
            _ = settings.phoneDisplayEnabled
            _ = settings.phoneDisplayScale
            _ = settings.phoneDisplayQuality
            _ = settings.phoneDisplayMode
            _ = settings.phoneRemoteEnabled
            _ = settings.phoneKeepAwake
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.settingsChanged()
                self.observe()
            }
        }
    }

    private func settingsChanged() {
        let before = applied
        if settings.phoneDisplayEnabled != (phase != .off) {
            apply()
            return
        }
        apply()
        guard let before, target != nil else { return }
        if before.mode != settings.phoneDisplayMode {
            select(defaultTarget)
        } else if before.scale != settings.phoneDisplayScale, target == .virtual {
            configureDisplay()
        } else if before.quality != settings.phoneDisplayQuality {
            restartCapture()
            hub.broadcast(["t": "quality", "q": settings.phoneDisplayQuality.rawValue])
        }
    }

    // MARK: Server

    private func startServer() {
        guard phase == .off || { if case .failed = phase { return true } else { return false } }() else { return }
        if settings.phoneDisplayToken.isEmpty { regenerateToken() }
        tokenBox.value = settings.phoneDisplayToken
        let hub = self.hub, tokenBox = self.tokenBox, remoteBox = self.remoteBox
        hub.onHello = { [weak self] _, size, ratio in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.phoneArrived(viewport: size, ratio: ratio) } }
        }
        hub.onSize = { [weak self] _, size, ratio in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.phoneTurned(viewport: size, ratio: ratio) } }
        }
        hub.onDisconnect = { [weak self] _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.phoneLeft() } }
        }
        hub.onCommand = { [weak self] id, message in
            let type = message["t"] as? String ?? ""
            let value = message["v"] as? Bool ?? false
            let text = (message["id"] as? String) ?? (message["q"] as? String) ?? ""
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.command(type, text: text, flag: value, from: id) } }
        }
        server.router = { request, connection in
            Self.route(request, connection, hub: hub, token: tokenBox.value, remote: !remoteBox.value.isEmpty)
        }
        do {
            port = try server.start(preferredPorts: 7798...7806)
            phase = .waiting
            Self.log.notice("phone display server on port \(self.port)")
        } catch {
            phase = .failed("Sunucu başlatılamadı: \(error.localizedDescription)")
        }
    }

    private func stopAll() {
        hub.disconnectAll()
        server.stop()
        port = 0
        stopShowing()
        power.keepScreenOn(false)
        power.keepAwake(false)
        phase = .off
        clients = 0
    }

    func regenerateToken() {
        var bytes = [UInt8](repeating: 0, count: 16)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        settings.phoneDisplayToken = bytes.map { String(format: "%02x", $0) }.joined()
        tokenBox.value = settings.phoneDisplayToken
        hub.disconnectAll()
    }

    nonisolated private static func route(_ request: PortalRequest, _ conn: PortalConnection, hub: PhoneHub, token: String, remote: Bool) {
        // The home network always; other devices of the user's tailnet only when remote access is on.
        let allowed = request.fromTailnet ? remote : request.fromLocalNetwork
        guard allowed else { conn.respond(status: 403); return }
        func authorized() -> Bool {
            let given = request.query["k"] ?? ""
            guard !token.isEmpty, given.utf8.count == token.utf8.count else { return false }
            return zip(given.utf8, token.utf8).reduce(0) { $0 | ($1.0 ^ $1.1) } == 0
        }
        switch (request.method, request.path) {
        case ("GET", "/"), ("GET", "/index.html"):
            // The home-screen app may open without the key and read it from its own storage.
            if request.query["k"] == nil || authorized() {
                conn.respond(status: 200, contentType: "text/html; charset=utf-8",
                             headers: ["Cache-Control": "no-store"], body: Data(PhoneDisplayPage.page(token: authorized() ? token : "").utf8))
            } else {
                conn.respond(status: 403, contentType: "text/html; charset=utf-8", body: Data(PhoneDisplayPage.forbidden.utf8))
            }
        case ("GET", "/manifest.json"):
            guard authorized() else { conn.respond(status: 403); return }
            conn.respond(status: 200, contentType: "application/manifest+json", body: Data(PhoneDisplayPage.manifest(token: token).utf8))
        case ("GET", "/icon.png"), ("GET", "/apple-touch-icon.png"), ("GET", "/favicon.ico"):
            conn.respond(status: 200, contentType: "image/png", headers: ["Cache-Control": "max-age=86400"], body: PortalStore.iconPNG)
        case ("GET", "/ws"):
            guard authorized() else { conn.respond(status: 403); return }
            guard let socket = conn.upgradeToWebSocket(request) else { return }
            let id = hub.add(socket)
            socket.onText = { [weak hub] text in hub?.handle(id, text) }
            socket.onClose = { [weak hub] in hub?.remove(id) }
            socket.start()
        default:
            conn.respond(status: 404)
        }
    }

    // MARK: Phones coming and going

    private var defaultTarget: PhoneTarget {
        settings.phoneDisplayMode == .extend && isAvailable ? .virtual : .display(CGMainDisplayID())
    }

    private func phoneArrived(viewport: CGSize, ratio: Double) {
        teardown?.cancel()
        teardown = nil
        clients = hub.count
        guard viewport.width > 50, viewport.height > 50 else { return }
        self.viewport = viewport
        devicePixelRatio = ratio
        hub.setKeyCodes(KeyboardLayoutMap.current())
        power.wakeScreen()
        power.keepScreenOn(true)
        needsAccessibility = !AXIsProcessTrusted()
        if needsAccessibility {
            hub.broadcast(["t": "toast", "text": "Dokunmaların çalışması için Mac'te Islet'e Erişilebilirlik izni ver"])
        }
        if target == nil {
            select(defaultTarget)
            onConnected?(true)
        } else {
            if target == .virtual { configureDisplay() }
            sendInfo()
        }
        hub.broadcast(screensMessage())
        hub.broadcast(["t": "quality", "q": settings.phoneDisplayQuality.rawValue])
        hub.broadcast(["t": "curtain", "v": curtainOn, "can": canCurtain])
        screenLocked = PhonePower.screenLocked
        hub.broadcast(["t": "locked", "v": screenLocked])
        startStatsTimer()
    }

    private func phoneTurned(viewport: CGSize, ratio: Double) {
        guard viewport.width > 50, viewport.height > 50 else { return }
        self.viewport = viewport
        devicePixelRatio = ratio
        if target == .virtual { configureDisplay() }
    }

    private func phoneLeft() {
        clients = hub.count
        guard clients == 0, target != nil else { return }
        setCurtain(false)
        power.keepScreenOn(false)
        // A moment's grace: a phone that's just reconnecting (or turned) finds everything as it was.
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.hub.count == 0 else { return }
                self.stopShowing()
                self.onConnected?(false)
                if self.settings.phoneDisplayEnabled { self.phase = .waiting }
            }
        }
        teardown = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 20, execute: work)
    }

    private func command(_ type: String, text: String, flag: Bool, from id: UUID) {
        switch type {
        case "screen":
            if text == "virtual" {
                guard isAvailable else { hub.send(["t": "toast", "text": "Bu Mac ikinci ekran ekleyemiyor"], to: id); return }
                select(.virtual)
            } else if let number = UInt32(text), activeDisplays.contains(number) {
                select(.display(number))
            }
        case "quality":
            if let quality = PhoneDisplayQuality(rawValue: text) { settings.phoneDisplayQuality = quality }
        case "curtain":
            setCurtain(flag)
            if flag, !curtainOn { hub.send(["t": "toast", "text": "Perde yalnızca Mac'in kendi ekranında açılır"], to: id) }
        case "wake":
            power.wakeScreen()
        default:
            break
        }
    }

    // MARK: Choosing the screen

    private var activeDisplays: [CGDirectDisplayID] {
        var count: UInt32 = 0
        CGGetActiveDisplayList(0, nil, &count)
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        CGGetActiveDisplayList(count, &ids, &count)
        return Array(ids.prefix(Int(count)))
    }

    /// The display being streamed.
    private var streamedDisplay: CGDirectDisplayID? {
        switch target {
        case .display(let id): id
        case .virtual: display?.displayID
        case nil: nil
        }
    }

    private func select(_ newTarget: PhoneTarget) {
        var newTarget = newTarget
        if case .display(let id) = newTarget, !activeDisplays.contains(id) { newTarget = .display(CGMainDisplayID()) }
        if newTarget == target, capturing { return }
        let leavingVirtual = target == .virtual && newTarget != .virtual
        if newTarget != .display(streamedDisplay ?? 0) { setCurtain(false) }
        target = newTarget
        switch newTarget {
        case .virtual:
            if display == nil { createDisplay() } else { configureDisplay() }
        case .display(let id):
            if leavingVirtual { removeVirtualDisplay() }
            let bounds = CGDisplayBounds(id)
            hub.setBounds(bounds)
            displaySize = bounds.size
            sendInfo()
            restartCapture()
            Self.log.notice("showing display \(id) \(Int(bounds.width))x\(Int(bounds.height)) pts")
        }
        hub.broadcast(screensMessage())
        hub.broadcast(["t": "curtain", "v": curtainOn, "can": canCurtain])
    }

    private func screensMessage() -> [String: Any] {
        var list: [[String: Any]] = []
        for screen in NSScreen.screens {
            guard let id = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value,
                  id != display?.displayID else { continue }
            list.append(["id": String(id), "name": CGDisplayIsBuiltin(id) != 0 ? "Mac ekranı" : screen.localizedName])
        }
        if isAvailable { list.append(["id": "virtual", "name": "İkinci ekran"]) }
        let current: String = switch target {
        case .display(let id): String(id)
        case .virtual: "virtual"
        case nil: ""
        }
        return ["t": "screens", "list": list, "cur": current]
    }

    private func sendInfo() {
        guard let size = displaySize else { return }
        var info: [String: Any] = ["t": "info", "w": size.width, "h": size.height, "mirror": target != .virtual]
        if let cursor = hub.cursorPosition() {
            info["cx"] = cursor.x
            info["cy"] = cursor.y
        }
        hub.broadcast(info)
    }

    /// Stops streaming and takes away the extra screen, if there is one.
    private func stopShowing() {
        permissionRetry?.invalidate()
        permissionRetry = nil
        statsTimer?.invalidate()
        statsTimer = nil
        setCurtain(false)
        stopCapture()
        removeVirtualDisplay()
        target = nil
        hub.setBounds(.zero)
        hub.resetFrames()
        displaySize = nil
        fps = 0
    }

    // MARK: Curtain

    private var canCurtain: Bool {
        if case .display = target { return true }
        return false
    }

    private func setCurtain(_ on: Bool) {
        if on, canCurtain, let id = streamedDisplay {
            curtain.onLiftedLocally = { [weak self] in
                guard let self else { return }
                self.curtainOn = false
                self.hub.broadcast(["t": "curtain", "v": false, "can": self.canCurtain])
                self.hub.broadcast(["t": "toast", "text": "Mac'in başındaki biri perdeyi kaldırdı"])
                self.restartCapture()
            }
            curtain.show(on: id)
            curtainOn = curtain.isOn
            // Start again so the curtain's window is left out of the picture.
            if curtainOn { restartCapture() }
        } else if curtain.isOn {
            curtain.hide()
            curtainOn = false
            restartCapture()
        }
        hub.broadcast(["t": "curtain", "v": curtainOn, "can": canCurtain])
    }

    // MARK: Virtual display

    /// The extra screen's size in points for the phone's current shape.
    private var targetSize: CGSize {
        let scale = settings.phoneDisplayScale
        var w = Int((viewport.width * scale).rounded())
        var h = Int((viewport.height * scale).rounded())
        w -= w % 2
        h -= h % 2
        return CGSize(width: max(320, w), height: max(240, h))
    }

    private func createDisplay() {
        guard IsletVirtualDisplayAvailable() else {
            hub.broadcast(["t": "toast", "text": "Bu macOS sürümü ikinci ekran eklemeyi desteklemiyor"])
            select(.display(CGMainDisplayID()))
            return
        }
        phase = .starting
        hub.broadcast(["t": "status", "text": "Mac'te ekran hazırlanıyor…", "spinning": true])
        let size = targetSize
        let side = UInt32(max(size.width, size.height) * 2 * 1.5)
        let descriptor = CGVirtualDisplayDescriptor()
        descriptor.queue = DispatchQueue.main
        descriptor.name = "iPhone (Islet)"
        descriptor.maxPixelsWide = side
        descriptor.maxPixelsHigh = side
        // About an iPhone's size, so macOS treats it as a small, dense screen.
        descriptor.sizeInMillimeters = CGSize(width: viewport.width / 153 * 25.4, height: viewport.height / 153 * 25.4)
        descriptor.productID = 0x1A11
        descriptor.vendorID = 0x15E7
        descriptor.serialNum = 0x0001
        guard let display = CGVirtualDisplay(descriptor: descriptor) else {
            hub.broadcast(["t": "toast", "text": "Mac ikinci ekran açamadı; Mac ekranı gösteriliyor"])
            select(.display(CGMainDisplayID()))
            return
        }
        self.display = display
        Self.log.notice("virtual display \(display.displayID) created")
        configureDisplay()
    }

    private func configureDisplay() {
        guard let display else { return }
        let size = targetSize
        let w = UInt32(size.width), h = UInt32(size.height)
        let settings = CGVirtualDisplaySettings()
        settings.hiDPI = 1
        settings.modes = [
            CGVirtualDisplayMode(width: w * 2, height: h * 2, refreshRate: 60),
            CGVirtualDisplayMode(width: w, height: h, refreshRate: 60),
        ]
        guard display.apply(settings) else {
            phase = .failed("Ekran boyutu ayarlanamadı.")
            return
        }
        // Pick the Retina mode that looks like `size`.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, let display = self.display, self.target == .virtual else { return }
                let id = display.displayID
                let options = [kCGDisplayShowDuplicateLowResolutionModes: kCFBooleanTrue] as CFDictionary
                let modes = (CGDisplayCopyAllDisplayModes(id, options) as? [CGDisplayMode]) ?? []
                let best = modes.first { $0.width == Int(w) && $0.height == Int(h) && $0.pixelWidth == Int(w) * 2 }
                    ?? modes.first { $0.width == Int(w) && $0.height == Int(h) }
                if let best, CGDisplayCopyDisplayMode(id).map({ $0.width != best.width || $0.pixelWidth != best.pixelWidth }) ?? true {
                    var config: CGDisplayConfigRef?
                    CGBeginDisplayConfiguration(&config)
                    CGConfigureDisplayWithDisplayMode(config, id, best, nil)
                    CGCompleteDisplayConfiguration(config, .forSession)
                }
                let bounds = CGDisplayBounds(id)
                self.hub.setBounds(bounds)
                self.displaySize = bounds.size
                self.sendInfo()
                Self.log.notice("virtual display mode \(Int(bounds.width))x\(Int(bounds.height)) pts")
                self.restartCapture()
            }
        }
    }

    private func removeVirtualDisplay() {
        guard display != nil else { return }
        if streamedDisplay == display?.displayID { stopCapture() }
        Self.log.notice("virtual display removed")
        display = nil
    }

    // MARK: Capture

    private func restartCapture() {
        stopCapture()
        startCapture()
    }

    private func stopCapture() {
        capturing = false
        if let stream {
            Task { try? await stream.stopCapture() }
        }
        stream = nil
        output = nil
    }

    private func startCapture() {
        guard let id = streamedDisplay, !capturing else { return }
        guard CGPreflightScreenCaptureAccess() else {
            needsScreenRecording = true
            CGRequestScreenCaptureAccess()
            hub.broadcast(["t": "status", "text": "Mac'te ekran kaydı izni gerekli",
                           "detail": "Sistem Ayarları › Gizlilik ve Güvenlik › Ekran ve Sistem Ses Kaydı'nda Islet'i aç. İzin verince görüntü kendiliğinden gelir."])
            permissionRetry?.invalidate()
            permissionRetry = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] timer in
                MainActor.assumeIsolated {
                    guard let self, self.target != nil else { timer.invalidate(); return }
                    if CGPreflightScreenCaptureAccess() {
                        timer.invalidate()
                        self.needsScreenRecording = false
                        self.startCapture()
                    }
                }
            }
            return
        }
        needsScreenRecording = false
        capturing = true
        let quality = settings.phoneDisplayQuality
        let points = CGDisplayBounds(id).size
        let k: Double
        if target == .virtual {
            k = min(quality.factor, max(1, viewport.width * devicePixelRatio / max(1, points.width)))
        } else {
            // The whole Mac screen: enough to read when zoomed in a little, without flooding Wi‑Fi.
            k = min(quality.mirrorFactor, 3000 / max(1, points.width), 2000 / max(1, points.height))
        }
        let pixelWidth = Int(points.width * k) & ~1, pixelHeight = Int(points.height * k) & ~1
        let hub = self.hub
        let hidden = Set(curtain.windowIDs)
        Task { [weak self] in
            var found: SCDisplay?
            var excluded: [SCWindow] = []
            for _ in 0..<15 {
                if let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true),
                   let match = content.displays.first(where: { $0.displayID == id }) {
                    found = match
                    excluded = content.windows.filter { hidden.contains($0.windowID) }
                    break
                }
                try? await Task.sleep(for: .milliseconds(300))
            }
            guard let self, self.capturing, self.streamedDisplay == id else { return }
            guard let found else {
                self.capturing = false
                self.phase = .failed("Ekran görüntüsü alınamadı.")
                hub.broadcast(["t": "status", "text": "Mac ekranın görüntüsünü alamadı", "detail": "Islet'i yeniden başlatmayı dene."])
                return
            }
            let filter = SCContentFilter(display: found, excludingWindows: excluded)
            let config = SCStreamConfiguration()
            config.width = pixelWidth
            config.height = pixelHeight
            config.minimumFrameInterval = CMTime(value: 1, timescale: 30)
            config.pixelFormat = kCVPixelFormatType_32BGRA
            config.showsCursor = true
            config.queueDepth = 4
            config.colorSpaceName = CGColorSpace.sRGB
            let output = PhoneFrameOutput(hub: hub, quality: quality.jpeg)
            output.onStop = { [weak self] error in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        Self.log.error("capture stopped: \(error.localizedDescription, privacy: .public)")
                        guard let self, self.target != nil else { return }
                        self.capturing = false
                        self.stream = nil
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { MainActor.assumeIsolated { self.startCapture() } }
                    }
                }
            }
            let stream = SCStream(filter: filter, configuration: config, delegate: output)
            do {
                try stream.addStreamOutput(output, type: .screen, sampleHandlerQueue: output.queue)
                try await stream.startCapture()
                guard self.capturing, self.streamedDisplay == id else {
                    try? await stream.stopCapture()
                    return
                }
                self.stream = stream
                self.output = output
                self.phase = .live
                hub.broadcast(["t": "status", "text": ""])
                Self.log.notice("streaming \(pixelWidth)x\(pixelHeight)")
            } catch {
                self.capturing = false
                self.phase = .failed("Yayın başlamadı: \(error.localizedDescription)")
                hub.broadcast(["t": "status", "text": "Yayın başlamadı", "detail": error.localizedDescription])
            }
        }
    }

    private func startStatsTimer() {
        guard statsTimer == nil else { return }
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let count = max(1, self.hub.count)
                self.fps = self.hub.takeSentCount() / count
                self.clients = self.hub.count
                // The user may have moved or rearranged screens in System Settings › Displays.
                if let id = self.streamedDisplay {
                    let bounds = CGDisplayBounds(id)
                    self.hub.setBounds(bounds)
                    if bounds.size != self.displaySize {
                        self.displaySize = bounds.size
                        self.sendInfo()
                    }
                }
                let locked = PhonePower.screenLocked
                if locked != self.screenLocked {
                    self.screenLocked = locked
                    self.hub.broadcast(["t": "locked", "v": locked])
                }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        statsTimer = timer
    }

    // MARK: Pairing

    var pairingURL: URL? {
        guard port != 0, let host = SCDynamicStoreCopyLocalHostName(nil) as String? else { return nil }
        return URL(string: "http://\(host).local:\(port)/?k=\(settings.phoneDisplayToken)")
    }

    var ipURL: URL? {
        guard port != 0, let ip = SystemStats.localIPv4() else { return nil }
        return URL(string: "http://\(ip):\(port)/?k=\(settings.phoneDisplayToken)")
    }

    /// Through Tailscale, from anywhere the phone has internet.
    var remoteURL: URL? {
        guard port != 0, let ip = TailscaleInfo.ipv4() else { return nil }
        return URL(string: "http://\(ip):\(port)/?k=\(settings.phoneDisplayToken)")
    }

    var keepingAwake: Bool { power.keepingAwake }

    static func qrImage(for url: URL, size: CGFloat = 200) -> NSImage? {
        let filter = CIFilter(name: "CIQRCodeGenerator")
        filter?.setValue(Data(url.absoluteString.utf8), forKey: "inputMessage")
        filter?.setValue("M", forKey: "inputCorrectionLevel")
        guard let output = filter?.outputImage else { return nil }
        let scale = size / output.extent.width
        let rep = NSCIImageRep(ciImage: output.transformed(by: CGAffineTransform(scaleX: scale, y: scale)))
        let image = NSImage(size: rep.size)
        image.addRepresentation(rep)
        return image
    }

    var debugState: String {
        let shown: String = switch target {
        case .display(let id): "display:\(id)"
        case .virtual: "virtual:\(display.map { String($0.displayID) } ?? "-")"
        case nil: "-"
        }
        return "phase=\(phase) port=\(port) clients=\(hub.count) mode=\(settings.phoneDisplayMode.rawValue) target=\(shown) size=\(displaySize.map { "\(Int($0.width))x\(Int($0.height))" } ?? "-") fps=\(fps) curtain=\(curtainOn) remote=\(settings.phoneRemoteEnabled) tailscale=\(TailscaleInfo.ipv4() != nil) awake=\(power.keepingAwake) locked=\(PhonePower.screenLocked) screenRec=\(CGPreflightScreenCaptureAccess()) ax=\(AXIsProcessTrusted())"
    }
}

/// Receives frames from ScreenCaptureKit and hands JPEGs to the hub.
final class PhoneFrameOutput: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    let queue = DispatchQueue(label: "app.islet.phone.frames", qos: .userInteractive)
    private let hub: PhoneHub
    private let quality: Double
    private let context = CIContext(options: [.cacheIntermediates: false])
    private let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    var onStop: (@Sendable (Error) -> Void)?

    init(hub: PhoneHub, quality: Double) {
        self.hub = hub
        self.quality = quality
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, sampleBuffer.isValid,
              let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
              let raw = attachments.first?[.status] as? Int, SCFrameStatus(rawValue: raw) == .complete,
              let pixels = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let image = CIImage(cvPixelBuffer: pixels)
        let key = CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String)
        guard let jpeg = context.jpegRepresentation(of: image, colorSpace: colorSpace, options: [key: quality]) else { return }
        hub.publish(jpeg)
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        onStop?(error)
    }
}

final class LockedString: @unchecked Sendable {
    private let lock = NSLock()
    private var _value = ""
    var value: String {
        get { lock.withLock { _value } }
        set { lock.withLock { _value = newValue } }
    }
}
