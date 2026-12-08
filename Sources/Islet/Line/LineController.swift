import AppKit
import ImageIO
import Observation
import os
import QuickLookThumbnailing
import QuickLookUI
import SwiftUI

/// What the line's view draws besides the items themselves.
@MainActor
@Observable
final class LineState {
    /// The line is lowered into view.
    var down = false
    var width: CGFloat = 1440
    var height: CGFloat = 200
    var photoHeight: CGFloat = 84
    var hovered: UUID?
    /// The hovered item takes clicks (the pointer has rested on it, or the line was opened on purpose).
    var clickable = false
    /// The little "Tümünü sil / Geri as" buttons at the right end of the rope.
    var controls = false
    var controlsHot = false
    /// Which of those buttons the pointer is on.
    var controlHover: Int?
    var images: [UUID: NSImage] = [:]
    var ghosts: [LineGhost] = []
    var zoomOnHover = true
    var screenshotStatus: FolderWatcher.Status = .off
    var hotKeyTaken = false
    var clearHotKeyTaken = false
}

/// An item falling off the line.
struct LineGhost: Identifiable {
    let id = UUID()
    let item: LineItem
    let slot: LineLayout.Slot
    let image: NSImage?
    let start: Date
    let spin: Double
}

/// The clothesline under the menu bar: recent screenshots and copies hang on it, the newest on
/// the right, and the oldest drops off once there are more than the chosen number.
@MainActor
final class LineController: NSObject {
    let settings: AppSettings
    let store: LineStore
    let state = LineState()

    private var panel: NSPanel?
    private var flightPanel: NSPanel?
    private var screen: NSScreen?
    private let clipboard = LineClipboardWatcher()
    private var screenshotWatcher: FolderWatcher?
    private var folderWatchers: [String: FolderWatcher] = [:]
    private var timer: Timer?
    private var timerInterval: TimeInterval = 0
    private var observing = false
    private var evictionLayout: LineLayout?
    private let quickLook = LineQuickLook()

    // Reveal state
    private(set) var held = false
    private var peekUntil: Date?
    private var hotZoneSince: Date?
    private var hotZonePoint: NSPoint = .zero
    private var revealedByHotZone = false
    private var menuBarSuppressed = false
    private var lastInside = Date.distantPast
    private var lastMouse: NSPoint = .zero
    private var lastTick = Date()
    private var lastKick: [UUID: Date] = [:]
    private var menuOpen = false
    private var hideWork: DispatchWorkItem?

    static let hotKeyID: UInt32 = 1
    static let clearHotKeyID: UInt32 = 5
    private var offSpaceSince: Date?
    /// Last time the pointer was on the line itself (not merely in the menu bar above it).
    private var lastOnLine = Date()
    /// Last time the pointer moved on the line, clicked it or had its menu open.
    private var lastTouch = Date()
    private var arrivingSince: Date?
    private var menuOpenSince: Date?
    nonisolated static let log = Logger(subsystem: "app.islet.Islet", category: "line")
    private var hoverSince = Date()
    /// Where the pointer was when the line came down; until it moves, the line lets clicks through.
    private var dropMouse: NSPoint = .zero
    private var movedSinceDrop = false

    init(settings: AppSettings) {
        self.settings = settings
        store = LineStore(settings: settings)
        super.init()
        store.capacityThatFits = { [weak self] in
            guard let self else { return 12 }
            return LineLayout.capacity(width: self.targetScreen.frame.width, photoHeight: self.settings.lineSize.photoHeight)
        }
        store.onEvicted = { [weak self] item in self?.evicted(item) }
        for item in store.items { loadImage(item) }
        wireClipboard()
        let center = NotificationCenter.default
        center.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.menuOpen = true }
        }
        center.addObserver(forName: NSMenu.didEndTrackingNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.menuOpen = false
                self?.lastInside = Date()
            }
        }
        center.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.layoutPanel() }
        }
    }

    // MARK: Settings

    func apply() {
        let on = settings.lineEnabled

        var backup = settings.lineScreencaptureBackup
        if on && settings.lineHandleScreenshots {
            ScreencapturePrefs.takeOver(backup: &backup)
        } else {
            ScreencapturePrefs.restore(backup: &backup)
        }
        if backup != settings.lineScreencaptureBackup { settings.lineScreencaptureBackup = backup }

        let wantShots = on && (settings.lineScreenshots || settings.lineRecordings)
        let folder = ScreencapturePrefs.location.standardizedFileURL
        if let watcher = screenshotWatcher, !wantShots || watcher.folder.standardizedFileURL != folder {
            watcher.stop()
            screenshotWatcher = nil
            state.screenshotStatus = .off
        }
        if wantShots, screenshotWatcher == nil { startScreenshotWatcher(folder) }

        let folders = on ? Set(settings.lineFolders) : []
        for (path, watcher) in folderWatchers where !folders.contains(path) {
            watcher.stop()
            folderWatchers[path] = nil
        }
        for path in folders where folderWatchers[path] == nil { startFolderWatcher(path) }

        if on && (settings.lineClipImages || settings.lineClipText || settings.lineClipLinks) {
            clipboard.start()
        } else {
            clipboard.stop()
        }

        registerHotKey()
        state.photoHeight = settings.lineSize.photoHeight
        state.zoomOnHover = settings.lineZoomOnHover
        layoutPanel()
        withEvictionLayout { store.enforceLimit() }
        if !on { hide(animated: false) }
        updateTimer()
        if !observing {
            observing = true
            observeSettings()
        }
    }

    /// Hands the shortcut back to the system while the recorder listens for a new one.
    func pauseHotKey(_ paused: Bool) {
        if paused {
            HotKeyCenter.shared.unregister(id: Self.hotKeyID)
            HotKeyCenter.shared.unregister(id: Self.clearHotKeyID)
        } else {
            registerHotKey()
        }
    }

    private func registerHotKey() {
        guard settings.lineEnabled else {
            HotKeyCenter.shared.unregister(id: Self.hotKeyID)
            HotKeyCenter.shared.unregister(id: Self.clearHotKeyID)
            return
        }
        let ok = HotKeyCenter.shared.register(id: Self.hotKeyID, keyCode: settings.lineHotKeyCode,
                                              modifiers: settings.lineHotKeyMods) { [weak self] in self?.toggle() }
        state.hotKeyTaken = !ok
        let clearOK = HotKeyCenter.shared.register(id: Self.clearHotKeyID, keyCode: settings.lineClearHotKeyCode,
                                                   modifiers: settings.lineClearHotKeyMods) { [weak self] in self?.deleteAll() }
        state.clearHotKeyTaken = !clearOK
    }

    private func observeSettings() {
        withObservationTracking {
            _ = settings.lineEnabled
            _ = settings.lineScreenshots
            _ = settings.lineRecordings
            _ = settings.lineHandleScreenshots
            _ = settings.lineClipImages
            _ = settings.lineClipText
            _ = settings.lineClipLinks
            _ = settings.lineFolders
            _ = settings.lineRevealOnMenuBar
            _ = settings.lineSize
            _ = settings.lineZoomOnHover
            _ = settings.lineOverFullScreen
            _ = settings.lineMaxItems
            _ = settings.lineHotKeyCode
            _ = settings.lineHotKeyMods
            _ = settings.lineClearHotKeyCode
            _ = settings.lineClearHotKeyMods
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.apply()
                self.observeSettings()
            }
        }
    }

    /// Called when Islet quits: macOS gets its own screenshot settings back.
    func stop() {
        var backup = settings.lineScreencaptureBackup
        ScreencapturePrefs.restore(backup: &backup)
        settings.lineScreencaptureBackup = backup
        store.persist()
        screenshotWatcher?.stop()
        folderWatchers.values.forEach { $0.stop() }
        clipboard.stop()
    }

    // MARK: Sources

    private func startScreenshotWatcher(_ folder: URL) {
        let managed = ScreencapturePrefs.managedFolder.standardizedFileURL.path
        let watcher = FolderWatcher(folder: folder) { url in
            let ext = url.pathExtension.lowercased()
            let isMovie = CaptureMetadata.movieExtensions.contains(ext)
            guard isMovie || CaptureMetadata.imageExtensions.contains(ext) else { return nil }
            let inManaged = url.deletingLastPathComponent().standardizedFileURL.path == managed
            guard inManaged || CaptureMetadata.isScreenCapture(url) else { return nil }
            return FoundFile(url: url, isScreenCapture: true, isMovie: isMovie, captureRect: CaptureMetadata.captureRect(url))
        }
        watcher.onStatus = { [weak self] status in self?.state.screenshotStatus = status }
        watcher.onFile = { [weak self] found in self?.screenshotArrived(found) }
        watcher.start()
        screenshotWatcher = watcher
    }

    private func startFolderWatcher(_ path: String) {
        let watcher = FolderWatcher(folder: URL(fileURLWithPath: path, isDirectory: true)) { url in
            let ext = url.pathExtension.lowercased()
            guard CaptureMetadata.imageExtensions.contains(ext) else { return nil }
            return FoundFile(url: url, isScreenCapture: false, isMovie: false, captureRect: nil)
        }
        watcher.onFile = { [weak self] found in
            guard let self, self.settings.lineEnabled else { return }
            self.hang(file: found.url, kind: .image, owned: false)
        }
        watcher.start()
        folderWatchers[path] = watcher
    }

    private func screenshotArrived(_ found: FoundFile) {
        guard settings.lineEnabled else { return }
        if found.isMovie ? !settings.lineRecordings : !settings.lineScreenshots { return }
        let owned = found.url.deletingLastPathComponent().standardizedFileURL.path
            == ScreencapturePrefs.managedFolder.standardizedFileURL.path
        hang(file: found.url, kind: found.isMovie ? .recording : .screenshot, owned: owned, captureRect: found.captureRect)
    }

    private func wireClipboard() {
        clipboard.onImageData = { [weak self] png in self?.hangCopiedImage(png) }
        clipboard.onImageFiles = { [weak self] urls in
            for url in urls { self?.hang(file: url, kind: .image, owned: false) }
        }
        clipboard.onText = { [weak self] text in
            self?.insert(LineItem(kind: .text, text: text), from: nil)
        }
        clipboard.onLink = { [weak self] url in
            self?.insert(LineItem(kind: .link, text: url.absoluteString), from: nil)
        }
    }

    private func hangCopiedImage(_ png: Data) {
        let folder = ScreencapturePrefs.clipsFolder
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd 'saat' HH.mm.ss"
        var url = folder.appendingPathComponent("Kopya \(formatter.string(from: Date())).png")
        var n = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = folder.appendingPathComponent("Kopya \(formatter.string(from: Date())) (\(n)).png")
            n += 1
        }
        guard (try? png.write(to: url)) != nil else { return }
        hang(file: url, kind: .image, owned: true)
    }

    // MARK: Hanging

    /// Hangs a file. `captureRect` (global, top-left origin) makes it fly in from where it was taken.
    func hang(file url: URL, kind: LineItem.Kind, owned: Bool, captureRect: CGRect? = nil) {
        guard settings.lineEnabled else { return }
        var item = LineItem(kind: kind, path: url.path, owned: owned)
        if kind != .recording, let aspect = Self.aspect(of: url) { item.aspect = aspect }
        if kind == .recording { item.aspect = 1.6 }
        insert(item, from: captureRect)
        if kind == .screenshot, settings.lineCopyScreenshots { copy(item, flash: false) }
    }

    func debugInsert(_ item: LineItem) { insert(item, from: nil) }

    private func insert(_ item: LineItem, from captureRect: CGRect?) {
        guard settings.lineEnabled else { return }
        if let captureRect { screen = Self.screen(containingTopLeft: captureRect) ?? screen }
        let flying = captureRect != nil && settings.lineRevealOnNew
        if flying { store.arriving.insert(item.id) }
        withEvictionLayout { store.hang(item) }
        guard store.item(item.id) != nil else {
            store.arriving.remove(item.id)
            if settings.lineRevealOnNew { peek(for: 2.5) }
            return
        }
        loadImage(item)
        if settings.lineRevealOnNew { peek(for: flying ? 3.6 : 3) }
        if flying, let captureRect {
            fly(item, from: captureRect)
        } else if settings.lineSounds {
            Self.play(.hang)
        }
    }

    private func withEvictionLayout(_ body: () -> Void) {
        evictionLayout = currentLayout()
        body()
        evictionLayout = nil
    }

    private func evicted(_ item: LineItem) {
        Self.log.notice("evicted \(item.kind.rawValue, privacy: .public) owned=\(item.owned) limit=\(self.store.limit)")
        if state.down, let slot = evictionLayout?.slot(item.id) {
            state.ghosts.append(LineGhost(item: item, slot: slot, image: state.images[item.id], start: Date(), spin: -1))
            scheduleGhostCleanup()
            if settings.lineSounds { Self.play(.drop) }
        }
        state.images[item.id] = nil
        if item.owned, let url = item.url { Self.trash(url) }
    }

    private func loadImage(_ item: LineItem) {
        guard let url = item.url, state.images[item.id] == nil else { return }
        let id = item.id
        let ref = WeakRef(self)
        if item.kind == .recording {
            let request = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: 320, height: 220), scale: 2,
                                                       representationTypes: .thumbnail)
            QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { rep, _ in
                let box = SendableBox(rep?.nsImage)
                Task { @MainActor in
                    guard let self = ref.value, let image = box.value else { return }
                    self.state.images[id] = image
                    if image.size.height > 0 { self.store.update(id, aspect: image.size.width / image.size.height) }
                }
            }
            return
        }
        DispatchQueue.global(qos: .userInitiated).async {
            let image = Self.thumbnail(of: url, maxPixels: 720)
            let box = SendableBox(image)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self = ref.value, let image = box.value else { return }
                    self.state.images[id] = image
                }
            }
        }
    }

    nonisolated static func thumbnail(of url: URL, maxPixels: Int) -> NSImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
            kCGImageSourceCreateThumbnailWithTransform: true,
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
    }

    static func aspect(of url: URL) -> Double? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let w = props[kCGImagePropertyPixelWidth] as? Double, let h = props[kCGImagePropertyPixelHeight] as? Double,
              w > 0, h > 0 else { return nil }
        let orientation = props[kCGImagePropertyOrientation] as? Int ?? 1
        return orientation >= 5 ? h / w : w / h
    }

    // MARK: Showing and hiding

    func toggle() {
        if state.down, panel?.isVisible == true, panel?.isOnActiveSpace == true { hide() } else { show(held: true) }
    }

    /// Lowers the line for a few seconds (a new item arrived).
    func peek(for seconds: TimeInterval) {
        let until = Date().addingTimeInterval(seconds)
        peekUntil = max(peekUntil ?? until, until)
        show(held: false)
    }

    func show(held: Bool, on chosen: NSScreen? = nil) {
        guard settings.lineEnabled else { return }
        if held {
            self.held = true
            revealedByHotZone = false
        }
        lastInside = Date()
        lastOnLine = Date()
        lastTouch = Date()
        hideWork?.cancel()
        if !state.down && !pendingDown {
            if let chosen { screen = chosen } else if peekUntil == nil || held { screen = Self.mouseScreen }
            dropMouse = NSEvent.mouseLocation
            movedSinceDrop = false
            store.prune()
            layoutPanel()
            let panel = self.panel ?? makePanel()
            panel.ignoresMouseEvents = true
            panel.orderFrontRegardless()
            // The flag flips on the next pass so the drop animates from the top.
            pendingDown = true
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated {
                    guard let self, self.pendingDown else { return }
                    self.pendingDown = false
                    self.state.down = true
                    self.checkOnScreen()
                }
            }
        } else if self.held, let panel, !panel.isVisible || !panel.isOnActiveSpace {
            // Down but not on this Space (a full-screen app): asked for by hand, so it joins this Space.
            Self.log.notice("line asked for on a Space it wasn't on; joining it")
            layoutPanel()
            panel.orderFrontRegardless()
            checkOnScreen()
        }
        updateTimer()
    }

    /// A line nobody can see (a full-screen Space while "Tam ekran uygulamaların üzerinde" is off)
    /// must not stay "down": it would sit there, held, until the user came back to the desktop.
    private func checkOnScreen(retried: Bool = false) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.state.down, let panel = self.panel else { return }
                guard !panel.isVisible || !panel.isOnActiveSpace else { return }
                let detail = "visible=\(panel.isVisible) onSpace=\(panel.isOnActiveSpace) appHidden=\(NSApp.isHidden) held=\(self.held)"
                if !retried {
                    // The window itself can get stuck off screen (it happened after Space changes, and only a
                    // restart brought it back): a new window comes up fine, so make one and try again.
                    Self.log.notice("line didn't come up (\(detail, privacy: .public)); making its window again")
                    self.rebuildPanel()
                    self.checkOnScreen(retried: true)
                    return
                }
                Self.log.notice("line can't be seen on this Space; folding it up (\(detail, privacy: .public))")
                self.hide(animated: false)
            }
        }
    }

    /// Throws the line's window away and puts a new one in its place, showing.
    private func rebuildPanel() {
        let old = panel
        panel = nil
        let fresh = makePanel()
        fresh.ignoresMouseEvents = old?.ignoresMouseEvents ?? true
        fresh.orderFrontRegardless()
        old?.orderOut(nil)
        old?.contentView = nil
    }

    private var pendingDown = false
    private var isDownOrComing: Bool { state.down || pendingDown }

    func hide(animated: Bool = true) {
        held = false
        peekUntil = nil
        revealedByHotZone = false
        pendingDown = false
        guard state.down || panel?.isVisible == true else { return }
        state.down = false
        state.hovered = nil
        state.clickable = false
        state.controls = false
        state.controlsHot = false
        state.controlHover = nil
        offSpaceSince = nil
        panel?.ignoresMouseEvents = true
        hideWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self, !self.state.down, !self.pendingDown else { return }
                self.panel?.orderOut(nil)
                self.state.ghosts.removeAll()
            }
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + (animated ? 0.4 : 0), execute: work)
        updateTimer()
    }

    var isShown: Bool { state.down }

    // MARK: Panel

    private var targetScreen: NSScreen {
        if let screen, NSScreen.screens.contains(where: { $0 === screen }) { return screen }
        return NSScreen.screens.first ?? NSScreen.main!
    }

    private static var mouseScreen: NSScreen? {
        let mouse = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) }
    }

    private static func screen(containingTopLeft rect: CGRect) -> NSScreen? {
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        let center = NSPoint(x: rect.midX, y: primaryHeight - rect.midY)
        return NSScreen.screens.first { NSMouseInRect(center, $0.frame, false) }
    }

    private func panelFrame() -> NSRect {
        let screen = targetScreen
        let height = LineLayout.panelHeight(photoHeight: settings.lineSize.photoHeight)
        let top = screen.visibleFrame.maxY < screen.frame.maxY - 1 ? screen.visibleFrame.maxY : screen.frame.maxY - 24
        return NSRect(x: screen.frame.minX, y: top - height, width: screen.frame.width, height: height)
    }

    private func layoutPanel() {
        let frame = panelFrame()
        state.width = frame.width
        state.height = frame.height
        guard let panel else { return }
        panel.setFrame(frame, display: true)
        // Over full-screen apps when the setting says so, or when the user asked for the line by hand.
        panel.collectionBehavior = settings.lineOverFullScreen || held
            ? [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            : [.canJoinAllSpaces, .stationary, .ignoresCycle]
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: panelFrame(), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .statusBar
        panel.hidesOnDeactivate = false
        // Hiding Islet (⌥⌘H in another app) must not take the line away.
        panel.canHide = false
        panel.isReleasedWhenClosed = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.ignoresMouseEvents = true
        panel.animationBehavior = .none
        let host = NSHostingView(rootView: LineRootView(controller: self, state: state, store: store))
        host.layer?.backgroundColor = .clear
        panel.contentView = host
        self.panel = panel
        layoutPanel()
        return panel
    }

    func currentLayout() -> LineLayout {
        LineLayout(items: store.items, width: state.width, photoHeight: state.photoHeight)
    }

    // MARK: Pointer

    private func updateTimer() {
        let wanted: TimeInterval
        if isDownOrComing || panel?.isVisible == true {
            wanted = 1 / 40
        } else if settings.lineEnabled && settings.lineRevealOnMenuBar {
            wanted = 1 / 10
        } else {
            wanted = 0
        }
        guard wanted != timerInterval else { return }
        timer?.invalidate()
        timer = nil
        timerInterval = wanted
        guard wanted > 0 else { return }
        let timer = Timer(timeInterval: wanted, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func tick() {
        let now = Date()
        let mouse = NSEvent.mouseLocation
        let dt = max(0.001, now.timeIntervalSince(lastTick))
        lastTick = now
        defer { lastMouse = mouse }
        let pressed = NSEvent.pressedMouseButtons != 0

        // Resting in the menu bar (away from the island) lowers the line.
        var inMenuBar = false
        if let s = Self.mouseScreen {
            let barBottom = s.visibleFrame.maxY < s.frame.maxY - 1 ? s.visibleFrame.maxY : s.frame.maxY - 24
            inMenuBar = mouse.y >= barBottom - 0.5
            if inMenuBar, abs(mouse.x - s.frame.midX) < 150 { inMenuBar = false }
        }
        if inMenuBar && pressed { menuBarSuppressed = true }
        if !inMenuBar { menuBarSuppressed = false }

        if !isDownOrComing {
            guard settings.lineEnabled, settings.lineRevealOnMenuBar, inMenuBar, !pressed, !menuBarSuppressed else {
                hotZoneSince = nil
                return
            }
            if hotZoneSince == nil || hypot(mouse.x - hotZonePoint.x, mouse.y - hotZonePoint.y) > 6 {
                hotZoneSince = now
                hotZonePoint = mouse
            } else if let since = hotZoneSince, now.timeIntervalSince(since) > 0.7 {
                hotZoneSince = nil
                // Resting on a menu title or a status icon means "about to click it", not "show the line".
                guard !Self.isOverMenuBarItem(mouse) else {
                    hotZoneSince = now
                    return
                }
                revealedByHotZone = true
                show(held: false, on: Self.mouseScreen)
            }
            return
        }
        guard let panel, state.down else { return }

        // Down, but on a Space where it can't be seen (the user swiped to a full-screen app): fold it up
        // rather than leave it "open" out of sight.
        if !panel.isVisible || !panel.isOnActiveSpace {
            if offSpaceSince == nil { offSpaceSince = now }
            if let since = offSpaceSince, now.timeIntervalSince(since) > 0.6 {
                Self.log.notice("line left behind on another Space; hiding")
                hide(animated: false)
            }
            return
        }
        offSpaceSince = nil

        let frame = panel.frame
        let inPanel = NSMouseInRect(mouse, frame, false)
        let local = CGPoint(x: mouse.x - frame.minX, y: frame.maxY - mouse.y)
        let layout = currentLayout()
        var hovered = inPanel ? hitTest(local, layout) : nil
        // A little slack around the photo already under the pointer, so reaching for its ✕ (which sticks
        // out past the corner, and swings with the photo) doesn't lose it on the way.
        if hovered == nil, inPanel, let current = state.hovered, let slot = layout.slot(current),
           hitRect(slot).insetBy(dx: -14, dy: -14).contains(local) {
            hovered = current
        }
        if hovered != state.hovered {
            if let hovered, settings.lineZoomOnHover == false { store.kick(hovered, amplitude: 0.05) }
            state.hovered = hovered
            hoverSince = now
        }
        let moved = hypot(mouse.x - lastMouse.x, mouse.y - lastMouse.y) > 0.5
        if !movedSinceDrop, hypot(mouse.x - dropMouse.x, mouse.y - dropMouse.y) > 4 {
            movedSinceDrop = true
            hoverSince = now
        }
        let bandBottom = (layout.slots.map(\.frame.maxY).max() ?? layout.ropeTop + 40) + 8
        let overLine = inPanel && local.y < bandBottom

        // "Tümünü sil / Geri as" at the right end of the rope: shown while the pointer is on the line,
        // and right after everything was cleared (so it can be undone).
        let controlsRect = LineControlsMetrics.frame(layout: layout)
        let wantControls = (!store.isEmpty && (overLine || state.controls && controlsRect.insetBy(dx: -10, dy: -10).contains(local)))
            || (store.isEmpty && store.canHangBack)
        if wantControls != state.controls { state.controls = wantControls }
        let buttons = LineControlsMetrics.buttons(canClear: store.items.contains { !$0.pinned }, canHangBack: store.canHangBack)
        let controlIndex = state.controls && inPanel
            ? buttons.indices.first { LineControlsMetrics.rect($0, layout: layout).insetBy(dx: -3, dy: -3).contains(local) }
            : nil
        let onControls = controlIndex != nil
        let controlsHot = onControls && movedSinceDrop
        if controlsHot != state.controlsHot { state.controlsHot = controlsHot }
        let shownHover = controlsHot ? controlIndex : nil
        if shownHover != state.controlHover { state.controlHover = shownHover }

        // The line comes down over the top of other windows (tab bars full of their own ✕ buttons).
        // A click only lands on it once the pointer has moved onto a photo since the line came down
        // and rested there a moment; a parked pointer's clicks go through to the window below.
        let deliberate = held || revealedByHotZone
        let clickable = hovered != nil && movedSinceDrop && now.timeIntervalSince(hoverSince) > (deliberate ? 0.12 : 0.35)
        if clickable != state.clickable { state.clickable = clickable }
        if !pressed { panel.ignoresMouseEvents = !(clickable || controlsHot) }

        // A quick sweep of the pointer across the line sets the photos swinging.
        let vx = (mouse.x - lastMouse.x) / dt
        if inPanel, abs(vx) > 700, local.y > layout.ropeTop - 14, local.y < bandBottom {
            for slot in layout.slots where abs(slot.pin.x - local.x) < slot.frame.width / 2 + 24 {
                if let last = lastKick[slot.id], now.timeIntervalSince(last) < 0.45 { continue }
                lastKick[slot.id] = now
                store.kick(slot.id, amplitude: max(-0.26, min(0.26, -Double(vx) / 5200)))
            }
        }

        // Old swings and ghosts are finished; dropping them lets the view stop animating.
        if store.swings.contains(where: { now.timeIntervalSince($0.value.start) > 4.5 }) {
            store.swings = store.swings.filter { now.timeIntervalSince($0.value.start) <= 4.5 }
        }

        // Safety valves: a flight that never landed, or a menu whose "ended" note never came,
        // must not keep the line down for good.
        if store.arriving.isEmpty {
            arrivingSince = nil
        } else if let since = arrivingSince {
            if now.timeIntervalSince(since) > 3 { store.arriving.removeAll() }
        } else {
            arrivingSince = now
        }
        if !menuOpen {
            menuOpenSince = nil
        } else if let since = menuOpenSince {
            if now.timeIntervalSince(since) > 90 { menuOpen = false }
        } else {
            menuOpenSince = now
        }

        let onLine = overLine || hovered != nil || onControls || (pressed && inPanel)
        if onLine { lastOnLine = now }
        if (onLine && (moved || pressed)) || menuOpen { lastTouch = now }
        // Resting in the menu bar keeps a hot-zone line down, but only for a while after it was last used.
        let barKeeps = revealedByHotZone && inMenuBar && now.timeIntervalSince(lastOnLine) < 6
        if onLine || menuOpen || barKeeps { lastInside = now }

        if held {
            // Opened by hand: stays until closed, or until it has sat untouched for the chosen time.
            let limit = settings.lineHoldSeconds
            if limit > 0, now.timeIntervalSince(lastTouch) > Double(limit) {
                Self.log.notice("held line untouched for \(limit)s; hiding")
                if inMenuBar { menuBarSuppressed = true }
                hide()
            }
            return
        }
        if !store.arriving.isEmpty { return }
        if let until = peekUntil, until > now { return }
        peekUntil = nil
        if now.timeIntervalSince(lastInside) > (revealedByHotZone ? 0.6 : 0.9) {
            // Don't come straight back down while the pointer still rests in the menu bar.
            if inMenuBar { menuBarSuppressed = true }
            hide()
        }
    }

    private static func isOverMenuBarItem(_ p: NSPoint) -> Bool {
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        var element: AXUIElement?
        guard AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(p.x), Float(primaryHeight - p.y), &element) == .success,
              let element else { return false }
        var role: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &role)
        let name = role as? String ?? ""
        return name == (kAXMenuBarItemRole as String) || name == "AXMenuExtra" || name == (kAXMenuItemRole as String)
            || name == (kAXButtonRole as String) || name == (kAXImageRole as String)
    }

    private func hitTest(_ point: CGPoint, _ layout: LineLayout) -> UUID? {
        // The zoomed (front-most) photo wins, then newer photos over older ones.
        let ordered = layout.slots.filter { $0.id == state.hovered } + layout.slots.reversed().filter { $0.id != state.hovered }
        for slot in ordered where !store.arriving.contains(slot.id) {
            if hitRect(slot).insetBy(dx: -8, dy: -8).contains(point) { return slot.id }
        }
        return nil
    }

    /// The photo, its pin and its ✕ (which pokes out past the top-right corner), zoomed if it's the hovered one.
    private func hitRect(_ slot: LineLayout.Slot) -> CGRect {
        let s = slot.frame.height / 84
        let corner = LinePhotoMetrics.closeButtonFrame(photo: slot.frame, scale: s)
        var rect = slot.frame
            .union(CGRect(x: slot.pin.x - 8, y: slot.pin.y - 12, width: 16, height: 14))
            .union(corner)
        if state.hovered == slot.id, settings.lineZoomOnHover {
            let z = LinePhotoMetrics.hoverZoom
            rect = CGRect(x: slot.pin.x + (rect.minX - slot.pin.x) * z, y: slot.pin.y + (rect.minY - slot.pin.y) * z,
                          width: rect.width * z, height: rect.height * z)
        }
        // The photo leans and swings a little around its pin; a few points of slack cover that.
        return rect.insetBy(dx: -4, dy: -4)
    }

    // MARK: Flight from the capture spot

    private func fly(_ item: LineItem, from topLeft: CGRect) {
        let screen = targetScreen
        guard let url = item.url else {
            landed(item.id)
            return
        }
        let primaryHeight = NSScreen.screens.first?.frame.height ?? screen.frame.height
        let fromGlobal = CGRect(x: topLeft.minX, y: primaryHeight - topLeft.maxY, width: topLeft.width, height: topLeft.height)
        let layout = currentLayout()
        guard let slot = layout.slot(item.id) else {
            landed(item.id)
            return
        }
        let line = panelFrame()
        // Both rectangles in the flight panel's own top-left coordinates.
        let from = CGRect(x: fromGlobal.minX - screen.frame.minX, y: screen.frame.maxY - fromGlobal.maxY,
                          width: fromGlobal.width, height: fromGlobal.height)
        let to = CGRect(x: line.minX - screen.frame.minX + slot.frame.minX, y: screen.frame.maxY - line.maxY + slot.frame.minY,
                        width: slot.frame.width, height: slot.frame.height)
        let image = Self.thumbnail(of: url, maxPixels: 1400) ?? NSImage(contentsOf: url)
        guard let image else {
            landed(item.id)
            return
        }

        let panel = flightPanel ?? NSPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        if flightPanel == nil {
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = false
            panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
            panel.ignoresMouseEvents = true
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            panel.hidesOnDeactivate = false
            panel.isReleasedWhenClosed = false
            panel.animationBehavior = .none
            flightPanel = panel
        }
        panel.setFrame(screen.frame, display: false)
        let duration = 0.62
        let start = Date().addingTimeInterval(0.06)
        let host = NSHostingView(rootView: LineFlightView(image: image, from: from, to: to, start: start, duration: duration,
                                                          photoHeight: state.photoHeight))
        host.layer?.backgroundColor = .clear
        panel.contentView = host
        panel.orderFrontRegardless()
        if settings.lineSounds { Self.play(.whoosh) }
        DispatchQueue.main.asyncAfter(deadline: .now() + duration + 0.06) { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.landed(item.id)
                if self.flightPanel?.contentView === host { self.flightPanel?.orderOut(nil) }
            }
        }
    }

    private func landed(_ id: UUID) {
        store.arriving.remove(id)
        store.kick(id, amplitude: 0.24)
        if settings.lineSounds { Self.play(.hang) }
        lastInside = Date()
    }

    // MARK: Item actions

    func open(_ item: LineItem) {
        if let link = item.link { NSWorkspace.shared.open(link) } else if let url = fileURL(for: item) { NSWorkspace.shared.open(url) }
    }

    func quickLook(_ item: LineItem) {
        guard let url = fileURL(for: item) else { return open(item) }
        quickLook.show(url)
    }

    func markup(_ item: LineItem) {
        guard let url = item.url else { return }
        let preview = URL(fileURLWithPath: "/System/Applications/Preview.app")
        NSWorkspace.shared.open([url], withApplicationAt: preview, configuration: NSWorkspace.OpenConfiguration())
    }

    func copy(_ item: LineItem, flash: Bool = true) {
        let pb = NSPasteboard.general
        pb.clearContents()
        switch item.kind {
        case .text:
            pb.setString(item.text ?? "", forType: .string)
        case .link:
            if let link = item.link { pb.writeObjects([link as NSURL]) }
            pb.setString(item.text ?? "", forType: .string)
        default:
            guard let url = item.url else { return }
            var objects: [NSPasteboardWriting] = [url as NSURL]
            if item.kind != .recording, let image = NSImage(contentsOf: url) { objects.insert(image, at: 0) }
            pb.writeObjects(objects)
        }
        clipboard.ignoreCurrent()
        if flash { flashNote(item.id, "Kopyalandı") }
    }

    func copyPath(_ item: LineItem) {
        guard let path = item.path else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(path, forType: .string)
        clipboard.ignoreCurrent()
        flashNote(item.id, "Kopyalandı")
    }

    func share(_ item: LineItem) {
        guard let view = panel?.contentView, let slot = currentLayout().slot(item.id) else { return }
        var objects: [Any] = []
        if let link = item.link { objects = [link] } else if let url = fileURL(for: item) { objects = [url] }
        guard !objects.isEmpty else { return }
        let f = slot.frame
        let rect = view.isFlipped ? f : NSRect(x: f.minX, y: view.bounds.height - f.maxY, width: f.width, height: f.height)
        NSSharingServicePicker(items: objects).show(relativeTo: rect, of: view, preferredEdge: .minY)
    }

    func reveal(_ item: LineItem) {
        if let url = item.url { NSWorkspace.shared.activateFileViewerSelecting([url]) }
    }

    func saveToDesktop(_ item: LineItem) {
        let desktop = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask)[0]
        do {
            switch item.kind {
            case .text:
                let target = Self.unique(desktop.appendingPathComponent(Self.noteName(item) + ".txt"))
                try (item.text ?? "").write(to: target, atomically: true, encoding: .utf8)
            case .link:
                let host = item.link?.host ?? "Bağlantı"
                let target = Self.unique(desktop.appendingPathComponent(host + ".webloc"))
                let plist = try PropertyListSerialization.data(fromPropertyList: ["URL": item.text ?? ""], format: .xml, options: 0)
                try plist.write(to: target)
            default:
                guard let url = item.url else { return }
                try FileManager.default.copyItem(at: url, to: Self.unique(desktop.appendingPathComponent(url.lastPathComponent)))
            }
            flashNote(item.id, "Masaüstüne kaydedildi")
        } catch {
            flashNote(item.id, "Kaydedilemedi")
        }
    }

    func setPinned(_ item: LineItem, _ pinned: Bool) {
        store.setPinned(item.id, pinned)
    }

    /// The little ✕: Islet's own files go to the Trash, anything else just comes off the line.
    func dismiss(_ item: LineItem) {
        Self.log.notice("✕ on \(item.kind.rawValue, privacy: .public) owned=\(item.owned)")
        takeDown([item.id], trash: item.owned)
    }

    func takeDown(_ ids: [UUID], trash: Bool = false, ownedOnly: Bool = false) {
        guard !ids.isEmpty else { return }
        Self.log.notice("taking down \(ids.count) item(s), trash=\(trash) ownedOnly=\(ownedOnly)")
        let layout = currentLayout()
        let items = ids.compactMap(store.item)
        if state.down {
            for (n, item) in items.enumerated() {
                guard let slot = layout.slot(item.id) else { continue }
                state.ghosts.append(LineGhost(item: item, slot: slot, image: state.images[item.id],
                                              start: Date().addingTimeInterval(Double(n) * 0.035),
                                              spin: n.isMultiple(of: 2) ? 1 : -1))
            }
            scheduleGhostCleanup()
        }
        var trashed: [UUID: String] = [:]
        if trash {
            for item in items where !ownedOnly || item.owned {
                if item.isFile, let url = item.url, FileManager.default.fileExists(atPath: url.path) {
                    var result: NSURL?
                    if (try? FileManager.default.trashItem(at: url, resultingItemURL: &result)) != nil, let path = result?.path {
                        trashed[item.id] = path
                    }
                }
            }
        }
        // Remembered either way: "Geri as" also brings a trashed file back out of the Trash.
        store.takeDown(ids, remember: true, trashed: trashed)
        if settings.lineSounds { Self.play(.drop) }
        lastInside = Date()
    }

    func takeDownLeft(of item: LineItem) {
        guard let index = store.index(of: item.id) else { return }
        takeDown(store.items[..<index].filter { !$0.pinned }.map(\.id))
    }

    func takeDownRight(of item: LineItem) {
        guard let index = store.index(of: item.id) else { return }
        takeDown(store.items[(index + 1)...].filter { !$0.pinned }.map(\.id))
    }

    func takeDownAll() {
        takeDown(store.items.filter { !$0.pinned }.map(\.id))
    }

    /// "Tümünü sil" (⌃⌥⌫ by default): every unpinned item comes off the line and Islet's own files go
    /// to the Trash; anything else's file is left alone. "Geri as" brings the whole lot back.
    func deleteAll() {
        guard settings.lineEnabled else { return }
        let ids = store.items.filter { !$0.pinned }.map(\.id)
        guard !ids.isEmpty else {
            if !state.down { peek(for: 1.5) }
            return
        }
        Self.log.notice("delete all: \(ids.count) item(s)")
        takeDown(ids, trash: true, ownedOnly: true)
        // Show the emptied line for a moment, with its "Geri as" button.
        if !state.down { peek(for: 3) } else { peekUntil = max(peekUntil ?? .distantPast, Date().addingTimeInterval(3)) }
    }

    func hangBack(all: Bool = false) {
        Self.log.notice("hang back (all=\(all))")
        store.hangBack(all: all)
        for item in store.items { loadImage(item) }
        if settings.lineSounds { Self.play(.hang) }
        if !state.down { peek(for: 2.5) }
    }

    func trash(_ item: LineItem) {
        takeDown([item.id], trash: true)
    }

    /// What a file-less item looks like as a file, for Quick Look, opening and sharing.
    private func fileURL(for item: LineItem) -> URL? {
        if let url = item.url { return url }
        guard item.kind == .text else { return nil }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Islet Notlar", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent(Self.noteName(item) + ".txt")
        try? (item.text ?? "").write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    private func flashNote(_ id: UUID, _ text: String) {
        store.flash = (id, text)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.3) { [weak self] in
            MainActor.assumeIsolated {
                if self?.store.flash?.id == id { self?.store.flash = nil }
            }
        }
    }

    private func scheduleGhostCleanup() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.state.ghosts.removeAll { Date().timeIntervalSince($0.start) > 0.8 }
            }
        }
    }

    // MARK: Helpers

    private static func noteName(_ item: LineItem) -> String {
        let words = (item.text ?? "Not").split(whereSeparator: \.isWhitespace).prefix(5).joined(separator: " ")
        let clean = words.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        return clean.isEmpty ? "Not" : String(clean.prefix(48))
    }

    private static func unique(_ url: URL) -> URL {
        var candidate = url
        let base = url.deletingPathExtension().lastPathComponent
        let ext = url.pathExtension
        var n = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            let name = ext.isEmpty ? "\(base) \(n)" : "\(base) \(n).\(ext)"
            candidate = url.deletingLastPathComponent().appendingPathComponent(name)
            n += 1
        }
        return candidate
    }

    private static func trash(_ url: URL) {
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        DispatchQueue.global(qos: .utility).async {
            try? FileManager.default.trashItem(at: url, resultingItemURL: nil)
        }
    }

    enum Sound { case hang, drop, whoosh }

    private static let dropSound: NSSound? = NSSound(
        contentsOfFile: "/System/Library/Components/CoreAudio.component/Contents/SharedSupport/SystemSounds/dock/drag to trash.aif",
        byReference: true)

    static func play(_ sound: Sound) {
        switch sound {
        case .drop:
            dropSound?.stop()
            dropSound?.volume = 0.6
            dropSound?.play()
        case .hang:
            let tink = NSSound(named: "Tink")?.copy() as? NSSound
            tink?.volume = 0.35
            tink?.play()
        case .whoosh:
            break
        }
    }

    /// One line of state for the debug URL command.
    var debugState: String {
        let layout = currentLayout()
        return "enabled=\(settings.lineEnabled) down=\(state.down) held=\(held) items=\(store.items.map { "\($0.kind.rawValue):\($0.title)\($0.pinned ? "*" : "")" }) " +
            "limit=\(store.limit) arriving=\(store.arriving.count) ghosts=\(state.ghosts.count) hidden=\(layout.hiddenCount) " +
            "shots=\(state.screenshotStatus) folder=\(ScreencapturePrefs.location.path) clip=\(clipboard.isRunning) " +
            "hotkeyTaken=\(state.hotKeyTaken) clearTaken=\(state.clearHotKeyTaken) controls=\(state.controls) clickable=\(state.clickable) moved=\(movedSinceDrop) panel=\(panel.map { NSStringFromRect($0.frame) } ?? "-") visible=\(panel?.isVisible ?? false)"
    }
}

/// Quick Look for one file at a time.
final class LineQuickLook: NSObject, QLPreviewPanelDataSource, QLPreviewPanelDelegate, @unchecked Sendable {
    private var url: URL?

    @MainActor
    func show(_ url: URL) {
        self.url = url
        NSApp.activate(ignoringOtherApps: true)
        guard let panel = QLPreviewPanel.shared() else { return }
        panel.dataSource = self
        panel.delegate = self
        panel.currentPreviewItemIndex = 0
        panel.reloadData()
        panel.makeKeyAndOrderFront(nil)
    }

    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int { url == nil ? 0 : 1 }

    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> (any QLPreviewItem)! {
        url as NSURL?
    }
}
