import AppKit
import ApplicationServices
import Observation
import OSLog
import SwiftUI

/// A rug lying on the desktop, just above the icons and below every window: whatever is under it is
/// out of sight. Drag it to move it; click it to shake it out; ⌥ makes it see-through so the icons
/// beneath can be clicked. In transparent mode it shows only the wallpaper that would be behind it —
/// it's still there, hiding the icons — and appears (with a ripple) when touched.
@MainActor
@Observable
final class RugState {
    var art: CGImage?
    var wallpaper: CGImage?
    /// Where the rug's top-left sits on its screen (points, top-left origin), for lining up the wallpaper.
    var screenOffset: CGPoint = .zero
    var rugSize = CGSize(width: 420, height: 270)
    var transparent = false
    /// 0 = invisible (wallpaper only), 1 = the rug.
    var shown: Double = 1
    var lifted = false
    var peeking = false
    var rippleStart: Date?
    var rippleStrength: Double = 1
    /// Set when the rug is laid out: it unrolls across the desktop.
    var unrollStart: Date?
    var wallpaperScale: CGFloat = 2
}

@MainActor
final class DesktopRug {
    let state = RugState()
    private let settings: AppSettings
    private var panel: RugPanel?
    private var timer: Timer?
    private var hideWork: DispatchWorkItem?
    private var observing = false
    private var artKey = ""
    private var wallpaperKey: WallpaperSnapshot.Key?
    private var lastWallpaperCheck = Date.distantPast
    private var lastCapture = Date.distantPast
    private var captureTask: Task<Void, Never>?
    /// The wallpaper drawn from its file — what the rug shows, and the yardstick a screen capture is checked against.
    private var fileWallpaper: CGImage?
    /// Which picture of a dynamic wallpaper the screen really shows (told from a capture). It wins over the
    /// picture worked out from the sun or the clock: macOS may switch a few minutes before or after that.
    private var chosenFrame: (path: String, frame: Int)?
    private var drawnFrame: Int?
    private var lastMatch: (index: Int, difference: Double)?
    private var captureBusy = false
    private var captureGeneration = 0
    private var themeObserver: NSObjectProtocol?
    /// When ⌥ went down on its own (a peek needs it held a moment, with nothing typed).
    private var optionSince: Date?
    /// Small copies of every picture of the current dynamic wallpaper, to tell which one is showing.
    private var frameThumbs: (path: String, size: CGSize, images: [CGImage])?
    private var screenKey = ""
    private var spaceObserver: NSObjectProtocol?
    private var animatingPlacement = false
    private var unrollPending = false

    static let margin: CGFloat = 36
    nonisolated static let log = Logger(subsystem: "app.islet.Islet", category: "rug")

    init(settings: AppSettings) {
        self.settings = settings
    }

    // MARK: Settings

    func apply() {
        if settings.rugEnabled {
            if panel?.isVisible == true { update() } else { show() }
        } else {
            remove()
        }
        if !observing {
            observing = true
            observeSettings()
        }
    }

    private func observeSettings() {
        withObservationTracking {
            _ = settings.rugEnabled
            _ = settings.rugPattern
            _ = settings.rugTransparent
            _ = settings.rugWidth
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.apply()
                self.observeSettings()
            }
        }
    }

    // MARK: Window

    private func show() {
        let rect = rugRect()
        let panel = self.panel ?? makePanel()
        self.panel = panel
        place(rect, animate: false)
        state.transparent = settings.rugTransparent
        if !state.transparent { state.shown = 1 } else if hideWork == nil { state.shown = 0 }
        unrollPending = !state.transparent && panel.isVisible == false
        refreshArt()
        startUnrollIfReady()
        refreshWallpaper(force: false)
        panel.orderFrontRegardless()
        startTimer()
        if spaceObserver == nil {
            spaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main
            ) { [weak self] _ in
                // After the slide between desktops has settled.
                MainActor.assumeIsolated { self?.refreshWallpaper(force: false, delay: 0.8) }
            }
        }
        if themeObserver == nil {
            // Light/dark wallpapers switch with the appearance.
            themeObserver = DistributedNotificationCenter.default().addObserver(
                forName: .init("AppleInterfaceThemeChangedNotification"), object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.refreshWallpaper(force: false, delay: 0.6) }
            }
        }
    }

    /// A setting changed while the rug is out: new look, same spot (a new size keeps its center).
    private func update() {
        state.transparent = settings.rugTransparent
        if !state.transparent {
            withAnimation(.easeOut(duration: 0.3)) { state.shown = 1 }
        } else if hideWork == nil {
            withAnimation(.easeInOut(duration: 0.6)) { state.shown = 0 }
        }
        refreshArt()
        refreshWallpaper(force: false)
        if !animatingPlacement, let rect = currentRugRect, abs(rect.width - CGFloat(settings.rugWidth)) > 1 {
            let w = CGFloat(settings.rugWidth), h = (w / 1.55).rounded()
            place(NSRect(x: rect.midX - w / 2, y: rect.midY - h / 2, width: w, height: h), animate: false)
        }
    }

    private func remove() {
        timer?.invalidate()
        timer = nil
        panel?.orderOut(nil)
        if let spaceObserver { NSWorkspace.shared.notificationCenter.removeObserver(spaceObserver) }
        spaceObserver = nil
        if let themeObserver { DistributedNotificationCenter.default().removeObserver(themeObserver) }
        themeObserver = nil
    }

    private func makePanel() -> RugPanel {
        let panel = RugPanel()
        let host = RugHostingView(rootView: RugView(state: state), rug: self)
        host.sizingOptions = []
        panel.contentView = host
        return panel
    }

    /// The rug itself (without the shadow margin), in global screen coordinates.
    private func rugRect() -> NSRect {
        let width = CGFloat(settings.rugWidth)
        let height = (width / 1.55).rounded()
        if let saved = NSRectFromString(settings.rugFrame) as NSRect?, saved.width > 10,
           NSScreen.screens.contains(where: { $0.frame.intersects(saved) }) {
            return NSRect(x: saved.midX - width / 2, y: saved.midY - height / 2, width: width, height: height)
        }
        let screen = NSScreen.main ?? NSScreen.screens[0]
        let v = screen.visibleFrame
        return NSRect(x: v.maxX - width - 60, y: v.maxY - height - 60, width: width, height: height)
    }

    private var currentRugRect: NSRect? {
        panel.map { $0.frame.insetBy(dx: Self.margin, dy: Self.margin) }
    }

    func place(_ rect: NSRect, animate: Bool) {
        guard let panel else { return }
        let frame = rect.insetBy(dx: -Self.margin, dy: -Self.margin)
        state.rugSize = rect.size
        if animate {
            animatingPlacement = true
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.75
                ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.25, 1)
                panel.animator().setFrame(frame, display: true)
            } completionHandler: { [weak self] in
                MainActor.assumeIsolated {
                    self?.animatingPlacement = false
                    self?.updateOffset()
                    self?.refreshWallpaper(force: false)
                    self?.ripple(strength: 1.2)
                }
            }
        } else {
            panel.setFrame(frame, display: true)
        }
        updateOffset()
    }

    private func updateOffset() {
        guard let rect = currentRugRect else { return }
        let screen = Self.screen(for: rect)
        state.screenOffset = CGPoint(x: rect.minX - screen.frame.minX, y: screen.frame.maxY - rect.maxY)
        let key = settings.rugFrame
        let now = NSStringFromRect(rect)
        if key != now { settings.rugFrame = now }
    }

    private static func screen(for rect: NSRect) -> NSScreen {
        let center = NSPoint(x: rect.midX, y: rect.midY)
        return NSScreen.screens.first { NSMouseInRect(center, $0.frame, false) } ?? NSScreen.main ?? NSScreen.screens[0]
    }

    // MARK: Pictures

    private func refreshArt() {
        let size = CGSize(width: CGFloat(settings.rugWidth), height: (CGFloat(settings.rugWidth) / 1.55).rounded())
        let key = "\(settings.rugPattern.rawValue)-\(Int(size.width))x\(Int(size.height))"
        guard key != artKey else { return }
        artKey = key
        let pattern = settings.rugPattern
        let scale = NSScreen.main?.backingScaleFactor ?? 2
        Task.detached(priority: .userInitiated) {
            let image = RugArt.image(pattern, size: size, scale: scale)
            let box = SendableBox(image)
            await MainActor.run { [weak self] in
                guard let self, self.artKey == key else { return }
                self.state.art = box.value
                self.startUnrollIfReady()
            }
        }
    }

    private func startUnrollIfReady() {
        guard unrollPending, state.art != nil else { return }
        unrollPending = false
        state.unrollStart = Date()
    }

    /// Transparent mode needs the wallpaper behind the rug. It is always drawn from the wallpaper file,
    /// scaled and placed the way the system does it, so it lines up with the desktop to the pixel. A screen
    /// capture is never drawn: it can catch the desktop mid-animation (zoomed in right after unlocking,
    /// sliding between spaces). For a dynamic wallpaper a capture only tells which of its pictures shows.
    ///
    /// macOS changes a dynamic wallpaper's picture on its own schedule (by the sun's height, the clock or the
    /// appearance). The rug works that schedule out too, but the moment can differ by a few minutes, so
    /// around each change it looks at the screen every half minute until the new picture is up there, and
    /// only then draws it. Away from changes it still looks every few minutes, just in case.
    private func refreshWallpaper(force: Bool, delay: TimeInterval = 0) {
        guard state.transparent, let rect = currentRugRect else { return }
        let now = Date()
        lastWallpaperCheck = now
        let screen = Self.screen(for: rect)
        let key = WallpaperSnapshot.key(for: screen, latitude: settings.weatherLatitude, longitude: settings.weatherLongitude)
        let newPicture = key?.path != wallpaperKey?.path || key?.size != wallpaperKey?.size || screenKey != Self.describe(screen)
        // The sun or the clock says the next picture is due (the file is the same).
        let frameDue = !newPicture && key?.frame != wallpaperKey?.frame
        let canLook = key?.dynamic == true && WallpaperCapture.allowed
        // No good look at the screen for a long while (always locked, always a full-screen app): go by the sun.
        let blind = now.timeIntervalSince(lastCapture) > 20 * 60
        wallpaperKey = key
        screenKey = Self.describe(screen)
        if frameDue && canLook && blind { chosenFrame = nil }
        let redraw = force || newPicture || state.wallpaper == nil || (frameDue && (!canLook || blind))
        if redraw { drawWallpaperFromFile(screen) }
        guard canLook, let key else { return }
        if redraw || frameDue {
            // Right after a change the system may still be fading to the new picture: look a few more times.
            matchShownFrame(screen: screen, looks: [delay, 2, 8, 20], replace: true)
            return
        }
        let sinceLook = now.timeIntervalSince(lastCapture)
        guard sinceLook >= 30 else { return }
        if sinceLook < 5 * 60 {
            // Between the regular looks, only when a change is near and the screen hasn't made it yet.
            guard let around = WallpaperSnapshot.framesAround(for: screen, latitude: settings.weatherLatitude,
                                                              longitude: settings.weatherLongitude, date: now, window: 15 * 60),
                  around.before != around.after else { return }
            let shown = chosenFrame.flatMap { $0.path == key.path ? $0.frame : nil } ?? drawnFrame
            guard shown != around.after else { return }
        }
        matchShownFrame(screen: screen, looks: [delay], replace: false)
    }

    private func drawWallpaperFromFile(_ screen: NSScreen) {
        let frame = chosenFrame.flatMap { $0.path == wallpaperKey?.path ? $0.frame : nil }
        guard let (image, key) = WallpaperSnapshot.render(for: screen, latitude: settings.weatherLatitude,
                                                          longitude: settings.weatherLongitude, frame: frame) else {
            Self.log.notice("couldn't read the wallpaper; transparent mode shows a faint rug")
            fileWallpaper = nil
            drawnFrame = nil
            state.wallpaper = nil
            return
        }
        fileWallpaper = image
        drawnFrame = key.frame
        state.wallpaperScale = screen.backingScaleFactor
        state.wallpaper = image
    }

    /// The desktop is really on screen to be taken: unlocked, awake, ours, and not a full-screen app's space.
    private func desktopVisible(on screen: NSScreen) -> Bool {
        guard !SessionState.isScreenLocked, SessionState.isOnConsole,
              let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
              CGDisplayIsAsleep(number.uint32Value) == 0 else { return false }
        // Finder's desktop (icons) window is on screen only where the desktop shows.
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        let iconLevel = Int(CGWindowLevelForKey(.desktopIconWindow))
        return list.contains { ($0[kCGWindowLayer as String] as? Int) == iconLevel }
    }

    /// Tells which picture of a dynamic wallpaper the screen shows by comparing a small capture with small
    /// copies of every picture in the file, then draws that picture from the file.
    /// `looks`: seconds to wait before each look. `replace: false` leaves a run of looks already going alone.
    private func matchShownFrame(screen: NSScreen, looks: [TimeInterval], replace: Bool) {
        if captureBusy && !replace { return }
        captureTask?.cancel()
        guard let placement = WallpaperSnapshot.placement(for: screen), placement.pixels.width > 0 else {
            captureBusy = false
            return
        }
        let size = CGSize(width: 64, height: max(8, (64 * placement.pixels.height / placement.pixels.width).rounded()))
        captureGeneration += 1
        let generation = captureGeneration
        captureBusy = true
        captureTask = Task { [weak self] in
            await self?.look(looks, screen: screen, placement: placement, size: size)
            guard let self, self.captureGeneration == generation else { return }
            self.captureBusy = false
        }
    }

    private func look(_ looks: [TimeInterval], screen: NSScreen, placement: WallpaperSnapshot.Placement, size: CGSize) async {
        for wait in looks {
            if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
            guard !Task.isCancelled, desktopVisible(on: screen) else { return }
            // A small copy is plenty to tell the pictures apart (and cheap to take every half minute).
            let capture = await WallpaperCapture.capture(screen: screen, width: 256)
            guard !Task.isCancelled, state.transparent, let path = wallpaperKey?.path, path == placement.url.path else { return }
            guard let capture, !WallpaperCapture.looksWrong(capture, comparedTo: fileWallpaper) else { continue }
            lastCapture = Date()
            let thumbs: [CGImage]
            if let cached = frameThumbs, cached.path == path, cached.size == size {
                thumbs = cached.images
            } else {
                thumbs = await Task.detached(priority: .utility) { WallpaperSnapshot.thumbnails(placement, size: size) }.value
                frameThumbs = (path, size, thumbs)
            }
            let best = await Task.detached(priority: .utility) { WallpaperCapture.closest(capture, among: thumbs, size: size) }.value
            guard !Task.isCancelled, wallpaperKey?.path == path else { return }
            lastMatch = best
            // Nothing close (the desktop was mid-animation, or something covered it): keep what's drawn.
            guard let best, best.difference < 14 else {
                Self.log.notice("couldn't tell which wallpaper picture shows; keeping the one drawn")
                continue
            }
            chosenFrame = (path, best.index)
            if best.index != drawnFrame {
                Self.log.notice("the wallpaper shows picture \(best.index, privacy: .public) now (drawn: \(self.drawnFrame ?? -1, privacy: .public)); redrawing")
                drawWallpaperFromFile(screen)
            }
        }
    }

    private static func describe(_ screen: NSScreen) -> String {
        "\(NSStringFromRect(screen.frame))@\(screen.backingScaleFactor)"
    }

    // MARK: Touch

    /// Touched: show the rug (if it was hiding) and shake it out.
    func touched(doubleClick: Bool) {
        hideWork?.cancel()
        hideWork = nil
        withAnimation(.easeOut(duration: 0.25)) { state.shown = 1 }
        ripple(strength: doubleClick ? 1.6 : 1)
    }

    func ripple(strength: Double) {
        state.rippleStrength = strength
        state.rippleStart = Date()
    }

    func dragBegan() {
        withAnimation(.spring(response: 0.25, dampingFraction: 0.7)) { state.lifted = true }
    }

    func dragEnded() {
        withAnimation(.spring(response: 0.35, dampingFraction: 0.6)) { state.lifted = false }
        updateOffset()
        ripple(strength: 0.6)
        refreshWallpaper(force: false)
        fadeBackLater()
    }

    func moved(to origin: NSPoint) {
        panel?.setFrameOrigin(origin)
    }

    var panelOrigin: NSPoint { panel?.frame.origin ?? .zero }

    /// In transparent mode the rug goes back to looking like bare wallpaper a moment after it was touched.
    private func fadeBackLater() {
        guard state.transparent else { return }
        hideWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.state.transparent, !self.state.lifted else { return }
                withAnimation(.easeInOut(duration: 0.8)) { self.state.shown = 0 }
                self.hideWork = nil
            }
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: work)
    }

    func mouseReleasedWithoutDrag() {
        fadeBackLater()
    }

    // MARK: Pointer (click-through outside the rug, and ⌥ to peek underneath)

    private func startTimer() {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 0.08, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func tick() {
        guard let panel, let rect = currentRugRect else { return }
        let mouse = NSEvent.mouseLocation
        let over = NSMouseInRect(mouse, rect, false)
        // ⌥ on its own, held a moment with nothing typed: ⌃⌥T (the line) or ⌥ for a character (@ on a
        // Turkish keyboard) must not make the rug show itself.
        let flags = NSEvent.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let optionAlone = flags.contains(.option) && flags.isDisjoint(with: [.control, .command, .shift, .function])
        if !optionAlone { optionSince = nil } else if optionSince == nil { optionSince = Date() }
        var option = false
        if let since = optionSince {
            let held = Date().timeIntervalSince(since)
            let sinceKey = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown)
            option = held > 0.3 && sinceKey > held
        }
        let peeking = over && option && NSEvent.pressedMouseButtons == 0
        if peeking != state.peeking {
            withAnimation(.easeOut(duration: 0.18)) { state.peeking = peeking }
        }
        let wantsMouse = over && !peeking
        if panel.ignoresMouseEvents == wantsMouse, NSEvent.pressedMouseButtons == 0 {
            panel.ignoresMouseEvents = !wantsMouse
        }
        if state.transparent, Date().timeIntervalSince(lastWallpaperCheck) > 15 {
            refreshWallpaper(force: false)
        }
        if let start = state.rippleStart, Date().timeIntervalSince(start) > 2.5 {
            state.rippleStart = nil
        }
        if let start = state.unrollStart, Date().timeIntervalSince(start) > RugView.unrollLength + 0.3 {
            state.unrollStart = nil
        }
    }

    // MARK: Covering the icons

    /// Slides the rug over the desktop icons, the way it's thrown over a messy floor.
    func coverIcons() {
        if panel == nil { panel = makePanel() }
        let icons = Self.desktopIconFrames()
        let screen = NSScreen.main ?? NSScreen.screens[0]
        var target: NSRect
        if let union = icons.reduce(nil as NSRect?, { partial, rect in partial.map { $0.union(rect) } ?? rect }) {
            target = union.insetBy(dx: -24, dy: -24)
            Self.log.notice("covering \(icons.count) desktop icon(s)")
        } else {
            // No icons found (or no permission): the usual spot, top right.
            let v = screen.visibleFrame
            target = NSRect(x: v.maxX - 360, y: v.maxY - 420, width: 340, height: 400)
            Self.log.notice("no desktop icons found; covering the top-right corner")
        }
        // Keep the rug's proportions, big enough to cover the icons.
        var width = max(target.width, target.height * 1.55)
        width = min(max(width, 260), screen.visibleFrame.width - 40)
        let height = (width / 1.55).rounded()
        var rect = NSRect(x: target.midX - width / 2, y: target.midY - height / 2, width: width, height: height)
        let v = screen.visibleFrame
        rect.origin.x = min(max(rect.minX, v.minX + 8), v.maxX - rect.width - 8)
        rect.origin.y = min(max(rect.minY, v.minY + 8), v.maxY - rect.height - 8)
        settings.rugWidth = Double(width.rounded())
        settings.rugEnabled = true
        // Start off the left edge, then sweep in.
        if let panel {
            panel.setFrame(NSRect(x: screen.frame.minX - rect.width - Self.margin * 2, y: rect.minY - Self.margin,
                                  width: rect.width + Self.margin * 2, height: rect.height + Self.margin * 2), display: false)
            panel.orderFrontRegardless()
        }
        state.rugSize = rect.size
        refreshArt()
        withAnimation(.easeOut(duration: 0.2)) { state.shown = 1 }
        place(rect, animate: true)
        fadeBackLater()
    }

    /// Frames of the icons on the desktop (global, bottom-left origin), read from Finder over Accessibility.
    static func desktopIconFrames() -> [NSRect] {
        guard AXIsProcessTrusted(),
              let finder = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first else { return [] }
        let app = AXUIElementCreateApplication(finder.processIdentifier)
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        var frames: [NSRect] = []

        func children(_ e: AXUIElement) -> [AXUIElement] {
            var value: CFTypeRef?
            AXUIElementCopyAttributeValue(e, kAXChildrenAttribute as CFString, &value)
            return value as? [AXUIElement] ?? []
        }
        func string(_ e: AXUIElement, _ attr: String) -> String {
            var value: CFTypeRef?
            AXUIElementCopyAttributeValue(e, attr as CFString, &value)
            return value as? String ?? ""
        }
        func frame(_ e: AXUIElement) -> NSRect? {
            var pos: CFTypeRef?, size: CFTypeRef?
            AXUIElementCopyAttributeValue(e, kAXPositionAttribute as CFString, &pos)
            AXUIElementCopyAttributeValue(e, kAXSizeAttribute as CFString, &size)
            guard let pos, let size, CFGetTypeID(pos) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID() else { return nil }
            var p = CGPoint.zero, s = CGSize.zero
            AXValueGetValue(pos as! AXValue, .cgPoint, &p)
            AXValueGetValue(size as! AXValue, .cgSize, &s)
            return NSRect(x: p.x, y: primaryHeight - p.y - s.height, width: s.width, height: s.height)
        }
        // Finder's desktop is a scroll area (not one of its windows) holding one image per icon.
        for top in children(app) where string(top, kAXRoleAttribute) == (kAXScrollAreaRole as String) {
            var queue = children(top)
            var visited = 0
            while !queue.isEmpty, visited < 600 {
                let e = queue.removeFirst()
                visited += 1
                let role = string(e, kAXRoleAttribute)
                if role == (kAXImageRole as String) || role == "AXDockItem" {
                    if let f = frame(e), f.width > 4, f.width < 400 { frames.append(f) }
                } else {
                    queue.append(contentsOf: children(e))
                }
            }
        }
        return frames
    }

    /// Development: the rug's spot as the screen shows it, as the wallpaper alone, and as the rug draws it.
    func debugCompare(folder: URL) async {
        guard let rect = currentRugRect else { return }
        let screen = Self.screen(for: rect)
        let scale = screen.backingScaleFactor
        let crop = CGRect(x: (rect.minX - screen.frame.minX) * scale, y: (screen.frame.maxY - rect.maxY) * scale,
                          width: rect.width * scale, height: rect.height * scale)
        func save(_ image: CGImage?, _ name: String) {
            guard let image, let part = image.cropping(to: crop) else { return }
            try? NSBitmapImageRep(cgImage: part).representation(using: .png, properties: [:])?
                .write(to: folder.appendingPathComponent(name))
        }
        save(await WallpaperCapture.capture(screen: screen, onlyWallpaper: false), "rug-screen.png")
        save(await WallpaperCapture.capture(screen: screen), "rug-wallpaper-live.png")
        save(state.wallpaper, "rug-wallpaper-drawn.png")
    }

    var debugState: String {
        "enabled=\(settings.rugEnabled) frame=\(panel.map { NSStringFromRect($0.frame) } ?? "-") transparent=\(state.transparent) " +
            "shown=\(state.shown) art=\(state.art != nil) wallpaper=\(state.wallpaper.map { "\($0.width)x\($0.height)" } ?? "-") " +
            "key=\(wallpaperKey.map { "\(($0.path as NSString).lastPathComponent)#\($0.frame)" } ?? "-") " +
            "drawn=#\(drawnFrame.map(String.init) ?? "-") chosen=\(chosenFrame.map { "#\($0.frame)" } ?? "-") " +
            "match=\(lastMatch.map { String(format: "#%d %.1f", $0.index, $0.difference) } ?? "-") icons=\(Self.desktopIconFrames().count)"
    }
}

// MARK: - Window

/// Sits just above the desktop icons and below every app window, on every Space.
final class RugPanel: NSPanel {
    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isMovable = false
        animationBehavior = .none
        ignoresMouseEvents = true
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Mouse handling in AppKit: dragging a borderless panel by hand is steadier than a SwiftUI gesture.
final class RugHostingView: NSHostingView<RugView> {
    private weak var rug: DesktopRug?
    private var startMouse: NSPoint = .zero
    private var startOrigin: NSPoint = .zero
    private var dragging = false

    init(rootView: RugView, rug: DesktopRug) {
        self.rug = rug
        super.init(rootView: rootView)
    }

    @MainActor required init(rootView: RugView) { super.init(rootView: rootView) }
    @MainActor @objc required dynamic init?(coder: NSCoder) { fatalError() }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        guard let rug else { return }
        startMouse = NSEvent.mouseLocation
        startOrigin = rug.panelOrigin
        dragging = false
        rug.touched(doubleClick: event.clickCount >= 2)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let rug else { return }
        let mouse = NSEvent.mouseLocation
        if !dragging, hypot(mouse.x - startMouse.x, mouse.y - startMouse.y) > 3 {
            dragging = true
            rug.dragBegan()
        }
        guard dragging else { return }
        rug.moved(to: NSPoint(x: startOrigin.x + mouse.x - startMouse.x, y: startOrigin.y + mouse.y - startMouse.y))
    }

    override func mouseUp(with event: NSEvent) {
        if dragging { rug?.dragEnded() } else { rug?.mouseReleasedWithoutDrag() }
        dragging = false
    }

    override func rightMouseDown(with event: NSEvent) {
        guard let rug else { return }
        NSMenu.popUpContextMenu(rug.contextMenu(), with: event, for: self)
    }
}

extension DesktopRug {
    func contextMenu() -> NSMenu {
        let menu = NSMenu()
        let transparent = NSMenuItem(title: "Şeffaf mod", action: #selector(RugMenuTarget.toggleTransparent), keyEquivalent: "")
        transparent.state = settings.rugTransparent ? .on : .off
        menu.addItem(transparent)
        menu.addItem(NSMenuItem(title: "Simgelerin üstüne ört", action: #selector(RugMenuTarget.cover), keyEquivalent: ""))
        let patterns = NSMenu()
        for pattern in RugPattern.allCases {
            let item = NSMenuItem(title: pattern.title, action: #selector(RugMenuTarget.pattern(_:)), keyEquivalent: "")
            item.representedObject = pattern.rawValue
            item.state = settings.rugPattern == pattern ? .on : .off
            patterns.addItem(item)
        }
        let patternItem = NSMenuItem(title: "Desen", action: nil, keyEquivalent: "")
        patternItem.submenu = patterns
        menu.addItem(patternItem)
        let sizes = NSMenu()
        for (title, width) in [("Küçük", 300.0), ("Orta", 440.0), ("Büyük", 620.0), ("Çok büyük", 860.0)] {
            let item = NSMenuItem(title: title, action: #selector(RugMenuTarget.size(_:)), keyEquivalent: "")
            item.representedObject = width
            item.state = abs(settings.rugWidth - width) < 1 ? .on : .off
            sizes.addItem(item)
        }
        let sizeItem = NSMenuItem(title: "Boyut", action: nil, keyEquivalent: "")
        sizeItem.submenu = sizes
        menu.addItem(sizeItem)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Halıyı kaldır", action: #selector(RugMenuTarget.remove), keyEquivalent: ""))
        let target = RugMenuTarget.shared
        target.rug = self
        for item in menu.items + patterns.items + sizes.items { item.target = target }
        return menu
    }

    fileprivate var settingsRef: AppSettings { settings }
}

@MainActor
final class RugMenuTarget: NSObject {
    static let shared = RugMenuTarget()
    weak var rug: DesktopRug?

    @objc func toggleTransparent() { rug.map { $0.settingsRef.rugTransparent.toggle() } }
    @objc func cover() { rug?.coverIcons() }
    @objc func remove() { rug.map { $0.settingsRef.rugEnabled = false } }
    @objc func pattern(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let pattern = RugPattern(rawValue: raw) else { return }
        rug?.settingsRef.rugPattern = pattern
    }
    @objc func size(_ sender: NSMenuItem) {
        guard let width = sender.representedObject as? Double else { return }
        rug?.settingsRef.rugWidth = width
    }
}

// MARK: - Drawing

struct RugView: View {
    var state: RugState

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 60, paused: state.rippleStart == nil && state.unrollStart == nil)) { context in
            Canvas { ctx, size in
                draw(&ctx, size: size, now: context.date)
            }
        }
        .ignoresSafeArea()
    }

    static let unrollLength: TimeInterval = 1.15

    /// The part already laid down, and the roll at its end, shaded like a cylinder.
    private func drawUnrolling(_ ctx: inout GraphicsContext, image: Image, rug: CGRect, edge: CGFloat, radius: CGFloat, progress: Double) {
        ctx.drawLayer { layer in
            layer.clip(to: Path(CGRect(x: rug.minX - 1, y: rug.minY - 1, width: edge - rug.minX + 1, height: rug.height + 2)))
            layer.draw(image, in: rug)
        }
        let roll = CGRect(x: edge - radius * 0.3, y: rug.minY - radius * 0.1, width: radius * 2, height: rug.height + radius * 0.2)
        let fade = min(1, (1 - progress) * 10)
        ctx.drawLayer { layer in
            layer.opacity = fade
            layer.addFilter(.blur(radius: radius * 0.5))
            layer.fill(Path(roundedRect: roll.offsetBy(dx: radius * 0.7, dy: 4), cornerRadius: radius),
                       with: .color(.black.opacity(0.35)))
        }
        ctx.drawLayer { layer in
            layer.opacity = fade
            let shape = Path(roundedRect: roll, cornerRadius: radius * 0.6)
            layer.clip(to: shape)
            // The rug wound up: its weave squeezed round the roll.
            layer.draw(image, in: CGRect(x: roll.minX - rug.width * 0.02, y: rug.minY, width: roll.width * 6, height: rug.height))
            layer.fill(shape, with: .linearGradient(
                Gradient(stops: [
                    .init(color: .black.opacity(0.5), location: 0),
                    .init(color: .clear, location: 0.3),
                    .init(color: .white.opacity(0.22), location: 0.42),
                    .init(color: .clear, location: 0.58),
                    .init(color: .black.opacity(0.6), location: 1),
                ]),
                startPoint: CGPoint(x: roll.minX, y: roll.midY), endPoint: CGPoint(x: roll.maxX, y: roll.midY)))
        }
    }

    private func draw(_ ctx: inout GraphicsContext, size: CGSize, now: Date) {
        let m = DesktopRug.margin
        let rug = CGRect(x: m, y: m, width: size.width - m * 2, height: size.height - m * 2)
        let lift: CGFloat = state.lifted ? 1.025 : 1
        let visible = state.peeking ? 0.18 : state.shown

        // Transparent mode: the wallpaper that would be here, drawn over the icons.
        if state.transparent, visible < 1, !state.peeking {
            if let wallpaper = state.wallpaper {
                let screenSize = CGSize(width: CGFloat(wallpaper.width), height: CGFloat(wallpaper.height))
                let scale = state.wallpaperScale
                ctx.drawLayer { layer in
                    layer.clip(to: Path(rug))
                    let origin = CGPoint(x: rug.minX - state.screenOffset.x, y: rug.minY - state.screenOffset.y)
                    layer.draw(Image(decorative: wallpaper, scale: scale),
                               in: CGRect(origin: origin, size: CGSize(width: screenSize.width / scale, height: screenSize.height / scale)))
                }
            }
        }
        guard visible > 0.001, let art = state.art else { return }

        ctx.opacity = visible
        let image = Image(decorative: art, scale: CGFloat(art.width) / max(1, rug.width))

        // Unrolling: the laid part ends at `edge`, the rest is still a roll lying there.
        var unroll: Double = 1
        if let start = state.unrollStart {
            let t = min(1, max(0, now.timeIntervalSince(start) / Self.unrollLength))
            unroll = 1 - pow(1 - t, 3)
        }
        let edge = rug.minX + rug.width * unroll
        let rollRadius = (rug.height * 0.07 * sqrt(1 - unroll) + 2.5)
        let laid = Path(CGRect(x: 0, y: 0, width: unroll < 1 ? edge : size.width, height: size.height))

        // Shadows on the floor: a wide soft one, and a tight one where the rug touches down.
        let body = rug.insetBy(dx: RugArt.fringe(for: rug.size), dy: 0)
        ctx.drawLayer { layer in
            layer.clip(to: laid)
            layer.addFilter(.blur(radius: state.lifted ? 22 : 14))
            layer.fill(Path(roundedRect: body.insetBy(dx: -2, dy: 1).offsetBy(dx: 0, dy: state.lifted ? 14 : 6), cornerRadius: 10),
                       with: .color(.black.opacity(state.lifted ? 0.36 : 0.2)))
        }
        if !state.lifted {
            ctx.drawLayer { layer in
                layer.clip(to: laid)
                layer.addFilter(.blur(radius: 2.2))
                layer.fill(Path(roundedRect: body.insetBy(dx: 0.5, dy: 0).offsetBy(dx: 0, dy: 1.6), cornerRadius: 2),
                           with: .color(.black.opacity(0.42)))
            }
        }

        if unroll < 1 {
            drawUnrolling(&ctx, image: image, rug: rug, edge: edge, radius: rollRadius, progress: unroll)
            return
        }

        var t: Double = 0
        var amplitude: Double = 0
        if let start = state.rippleStart {
            t = now.timeIntervalSince(start)
            amplitude = 9 * state.rippleStrength * exp(-2.4 * t)
        }
        ctx.drawLayer { layer in
            layer.translateBy(x: rug.midX, y: rug.midY)
            layer.scaleBy(x: lift, y: lift)
            layer.translateBy(x: -rug.midX, y: -rug.midY)
            if amplitude < 0.15 {
                layer.draw(image, in: rug)
                return
            }
            // Shaking a rug out: a wave runs along it, each strip lifted and lit a little differently.
            let strip: CGFloat = 8
            var x = rug.minX
            while x < rug.maxX {
                let phase = Double(x - rug.minX) * 0.04 - t * 13
                let dy = CGFloat(amplitude * sin(phase))
                let light = 0.12 * sin(phase + .pi / 2) * min(1, amplitude / 6)
                let column = CGRect(x: x, y: rug.minY - 20, width: strip + 0.6, height: rug.height + 40)
                layer.drawLayer { s in
                    s.clip(to: Path(column))
                    s.draw(image, in: rug.offsetBy(dx: 0, dy: dy))
                    if light > 0 {
                        s.fill(Path(rug.offsetBy(dx: 0, dy: dy)), with: .color(.white.opacity(light)))
                    } else {
                        s.fill(Path(rug.offsetBy(dx: 0, dy: dy)), with: .color(.black.opacity(-light)))
                    }
                }
                x += strip
            }
        }
    }
}
