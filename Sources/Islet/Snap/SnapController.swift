import AppKit
import ApplicationServices
import Observation
import OSLog
import SwiftUI

/// What the overlay draws while the trigger key is held.
@MainActor
@Observable
final class SnapOverlayState {
    var visible = false
    /// Radial menu center, in the overlay's top-left coordinates.
    var origin: CGPoint = .zero
    var action: SnapAction?
    /// Where the window will go, in the overlay's top-left coordinates (padding already applied).
    var previewFrame: CGRect?
    var showRadial = true
    var showPreview = true
    var corner: CGFloat = 9.66
    var border: CGFloat = 3.89
    var accent: Color = Color(nsColor: .controlAccentColor)
    var permissionMissing = false
    var otherSnapperRunning = false
}

/// Hold a key (fn by default), point in a direction, let go: the window snaps there.
@MainActor
final class SnapController {
    private let settings: AppSettings
    let overlay = SnapOverlayState()

    private var tap: CFMachPort?
    private var tapSource: CFRunLoopSource?
    private var retryTimer: Timer?
    private var observing = false
    private var panel: NSPanel?
    private var hideWork: DispatchWorkItem?

    // One gesture
    private var triggerDown = false
    private var active = false
    private var beginWork: DispatchWorkItem?
    private var origin: NSPoint = .zero
    private var screen: NSScreen?
    private var window: AXWindow?
    private var startFrame: CGRect = .zero
    private var keyAction: SnapAction?
    private var keyActionMouse: NSPoint = .zero
    private var arrows: Set<Int> = []
    private var trackTimer: Timer?
    private var swallowedKeys: Set<Int> = []

    // Afterwards
    private var initialFrames: [(window: AXWindow, frame: CGRect)] = []
    private var animationTimer: Timer?

    private var lastProblem = ""
    /// When the current gesture began, and whether its overlay is on screen yet. A quick tap of the
    /// trigger (fn also switches the input language) shows nothing and moves nothing.
    private var beganAt = Date.distantPast
    private var overlayShown = false
    private static let tapGuard: TimeInterval = 0.12

    static let deadZone: CGFloat = 12
    static let radialSize: CGFloat = 100
    static let radialThickness: CGFloat = 22

    init(settings: AppSettings) {
        self.settings = settings
        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.apple.screenIsLocked"), object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.triggerDown = false
                self?.cancel()
            }
        }
    }

    var isRunning: Bool { tap != nil }

    // MARK: Settings

    func apply() {
        if settings.snapEnabled {
            start()
        } else {
            stop()
        }
        overlay.otherSnapperRunning = NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier == "com.MrKai77.Loop" }
        if !observing {
            observing = true
            observeSettings()
        }
    }

    private func observeSettings() {
        withObservationTracking {
            _ = settings.snapEnabled
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                self?.apply()
                self?.observeSettings()
            }
        }
    }

    private func start() {
        guard tap == nil else { return }
        guard AXWindow.isTrusted else {
            overlay.permissionMissing = true
            scheduleRetry()
            return
        }
        overlay.permissionMissing = false
        let types: [CGEventType] = [.flagsChanged, .keyDown, .keyUp]
        let mask = types.reduce(CGEventMask(0)) { $0 | (1 << CGEventMask($1.rawValue)) }
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                          eventsOfInterest: mask, callback: snapTapCallback,
                                          userInfo: Unmanaged.passUnretained(self).toOpaque()) else {
            scheduleRetry()
            return
        }
        self.tap = tap
        tapSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), tapSource, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        retryTimer?.invalidate()
        retryTimer = nil
        Self.log.notice("key listener started (trigger: \(self.settings.snapTrigger.rawValue, privacy: .public))")
    }

    func stop() {
        retryTimer?.invalidate()
        retryTimer = nil
        cancel()
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let tapSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), tapSource, .commonModes) }
        tap = nil
        tapSource = nil
    }

    private func scheduleRetry() {
        guard retryTimer == nil else { return }
        retryTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.settings.snapEnabled else { return }
                self.start()
            }
        }
    }

    fileprivate func reenableTap() {
        Self.log.notice("key listener was paused by macOS, turning it back on")
        if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
    }

    // MARK: Keys

    /// Whether the trigger key is down after this modifier change, or nil if it is about another key.
    private func triggerState(keyCode: Int, flags: CGEventFlags) -> Bool? {
        switch settings.snapTrigger {
        case .function:
            guard keyCode == 63 || keyCode == 179 else { return nil }
            return flags.contains(.maskSecondaryFn)
        case .rightOption:
            guard keyCode == 61 else { return nil }
            return flags.rawValue & 0x40 != 0
        case .rightCommand:
            guard keyCode == 54 else { return nil }
            return flags.rawValue & 0x10 != 0
        case .rightControl:
            guard keyCode == 62 else { return nil }
            return flags.rawValue & 0x2000 != 0
        }
    }

    /// Returns true to swallow the event.
    fileprivate func handle(type: CGEventType, event: CGEvent) -> Bool {
        let keyCode = Int(event.getIntegerValueField(.keyboardEventKeycode))
        switch type {
        case .flagsChanged:
            guard let down = triggerState(keyCode: keyCode, flags: event.flags) else { return false }
            if down, !triggerDown {
                triggerDown = true
                triggerPressed()
            } else if !down, triggerDown {
                triggerDown = false
                triggerReleased()
            }
            return false
        case .keyDown:
            guard triggerDown else { return false }
            guard active else {
                // A shortcut that uses the trigger key (fn+F, fn+arrows…): not ours.
                beginWork?.cancel()
                beginWork = nil
                return false
            }
            let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
            if handleKey(keyCode, isRepeat: isRepeat) {
                swallowedKeys.insert(keyCode)
                return true
            }
            cancel()
            return false
        case .keyUp:
            arrows.remove(keyCode)
            return swallowedKeys.remove(keyCode) != nil
        default:
            return false
        }
    }

    private func handleKey(_ keyCode: Int, isRepeat: Bool) -> Bool {
        let arrowCodes: [Int: Int] = [123: 123, 115: 123, 124: 124, 119: 124, 126: 126, 116: 126, 125: 125, 121: 125]
        if let arrow = arrowCodes[keyCode] {
            guard !isRepeat else { return true }
            arrows.insert(arrow)
            let left = arrows.contains(123), right = arrows.contains(124), up = arrows.contains(126), down = arrows.contains(125)
            let action: SnapAction? = switch (left, right, up, down) {
            case (true, false, true, false): .topLeftQuarter
            case (false, true, true, false): .topRightQuarter
            case (true, false, false, true): .bottomLeftQuarter
            case (false, true, false, true): .bottomRightQuarter
            case (true, false, false, false): .leftHalf
            case (false, true, false, false): .rightHalf
            case (false, false, true, false): .topHalf
            case (false, false, false, true): .bottomHalf
            default: nil
            }
            if let action { setKeyAction(action) }
            return true
        }
        switch keyCode {
        case 49: setKeyAction(.maximize)                  // space
        case 36, 76: setKeyAction(.center)                // return, enter
        case 6: setKeyAction(.initialFrame)               // Z
        case 53: cancel()                                 // escape
        default: return false
        }
        return true
    }

    private func setKeyAction(_ action: SnapAction) {
        keyAction = action
        keyActionMouse = NSEvent.mouseLocation
        update()
    }

    // MARK: Gesture

    private func triggerPressed() {
        guard settings.snapEnabled else { return }
        beginWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.triggerDown else { return }
                self.begin()
            }
        }
        beginWork = work
        if settings.snapTriggerDelay <= 0 {
            work.perform()
        } else {
            DispatchQueue.main.asyncAfter(deadline: .now() + settings.snapTriggerDelay, execute: work)
        }
    }

    private func triggerReleased() {
        beginWork?.cancel()
        beginWork = nil
        guard active else { return }
        let action = overlay.action
        if !debugGesture, !overlayShown || (Date().timeIntervalSince(beganAt) < 0.2 && keyAction == nil && action == .maximize) {
            Self.log.notice("quick tap of the trigger, ignored")
            end()
            window = nil
            return
        }
        Self.log.notice("released: \(action?.rawValue ?? "none", privacy: .public)")
        end()
        if let action, let window, let screen { perform(action, on: window, screen: screen) }
        window = nil
    }

    /// Starts a gesture at the cursor; for debugging also callable without a key.
    private var debugGesture = false
    private var stateShowedHeld = false
    static let log = Logger(subsystem: "app.islet.Islet", category: "snap")

    func begin(at point: NSPoint? = nil) {
        debugGesture = point != nil
        let mouse = point ?? NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? NSScreen.main else { return }
        let target = settings.snapWindowUnderCursor ? AXWindow.under(mouse) : AXWindow.focused()
        guard let target else {
            lastProblem = "no window: \(AXWindow.lastError)"
            Self.log.notice("no window to move: \(AXWindow.lastError, privacy: .public)")
            return
        }
        guard let frame = target.frame else {
            lastProblem = "no frame"
            Self.log.notice("window has no frame")
            return
        }
        if settings.snapIgnoreFullscreen, target.isFullScreen {
            lastProblem = "fullscreen"
            Self.log.notice("window is full screen, ignored")
            return
        }
        lastProblem = ""
        if debugGesture { triggerDown = true }
        stateShowedHeld = false
        Self.log.notice("gesture began, window of \(NSRunningApplication(processIdentifier: target.pid)?.localizedName ?? "?", privacy: .public)")
        active = true
        origin = mouse
        self.screen = screen
        window = target
        startFrame = frame
        keyAction = nil
        arrows.removeAll()
        beganAt = Date()
        overlayShown = false
        overlay.action = nil
        if debugGesture { showOverlay(windowFrame: frame) }
        trackTimer?.invalidate()
        let timer = Timer(timeInterval: 1 / 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.update() }
        }
        RunLoop.main.add(timer, forMode: .common)
        trackTimer = timer
        update()
    }

    /// Ends a gesture started with `begin(at:)` (debug), as if the key were let go.
    func release() {
        triggerDown = false
        triggerReleased()
    }

    private func cancel() {
        beginWork?.cancel()
        beginWork = nil
        guard active else { return }
        end()
        window = nil
    }

    private func end() {
        active = false
        trackTimer?.invalidate()
        trackTimer = nil
        hideOverlay()
    }

    /// Is the trigger key physically down right now (independent of the events we saw)?
    private var triggerHeldNow: Bool {
        let flags = CGEventSource.flagsState(.combinedSessionState)
        switch settings.snapTrigger {
        case .function: return flags.contains(.maskSecondaryFn)
        case .rightOption: return flags.rawValue & 0x40 != 0
        case .rightCommand: return flags.rawValue & 0x10 != 0
        case .rightControl: return flags.rawValue & 0x2000 != 0
        }
    }

    private func update() {
        guard active, let screen else { return }
        // A release can go unseen (secure input, a lock screen); never leave the overlay hanging.
        // Only trust the system's key state once it has shown the key down: the first update runs
        // inside the key event itself, before macOS has recorded the press.
        if !debugGesture {
            if triggerHeldNow {
                stateShowedHeld = true
            } else if triggerDown, stateShowedHeld {
                Self.log.notice("trigger release missed, ending gesture")
                triggerDown = false
                triggerReleased()
                return
            }
        }
        let mouse = NSEvent.mouseLocation
        if !overlayShown {
            // Shown once the key has clearly been held, or the pointer or an arrow key has said where.
            let moved = hypot(mouse.x - origin.x, mouse.y - origin.y) >= Self.deadZone
            guard moved || keyAction != nil || Date().timeIntervalSince(beganAt) >= Self.tapGuard else { return }
            showOverlay(windowFrame: startFrame)
            // The preview grows out of the window on the next frame.
            return
        }
        var action: SnapAction
        if let keyAction, hypot(mouse.x - keyActionMouse.x, mouse.y - keyActionMouse.y) < 40 {
            action = keyAction
        } else {
            keyAction = nil
            action = radialAction(mouse)
        }
        if action != overlay.action {
            if overlay.action != nil, settings.snapHaptics {
                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            }
            overlay.action = action
            overlay.previewFrame = previewRect(for: action, on: screen)
        }
    }

    private func radialAction(_ mouse: NSPoint) -> SnapAction {
        let dx = mouse.x - origin.x
        let dy = mouse.y - origin.y
        guard hypot(dx, dy) >= Self.deadZone else { return .maximize }
        var angle = atan2(dx, dy)                       // 0 = up, clockwise
        if angle < 0 { angle += 2 * .pi }
        let index = Int((angle + .pi / 8) / (.pi / 4)) % 8
        return SnapAction.radial[index]
    }

    private func target(for action: SnapAction, on screen: NSScreen) -> CGRect? {
        switch action {
        case .initialFrame:
            guard let window else { return nil }
            return initialFrames.first { $0.window.isSame(as: window) }?.frame
        case .nextScreen, .previousScreen:
            guard let other = neighbour(of: screen, forward: action == .nextScreen) else { return nil }
            let from = screen.visibleFrame, to = other.visibleFrame
            let rx = (startFrame.minX - from.minX) / from.width, ry = (startFrame.minY - from.minY) / from.height
            let w = min(startFrame.width, to.width), h = min(startFrame.height, to.height)
            return CGRect(x: to.minX + rx * to.width, y: to.minY + ry * to.height, width: w, height: h)
        default:
            return action.frame(in: screen.visibleFrame, current: startFrame)
        }
    }

    private func neighbour(of screen: NSScreen, forward: Bool) -> NSScreen? {
        let screens = NSScreen.screens
        guard screens.count > 1, let index = screens.firstIndex(where: { $0 === screen }) else { return nil }
        return screens[(index + (forward ? 1 : screens.count - 1)) % screens.count]
    }

    private func previewRect(for action: SnapAction, on screen: NSScreen) -> CGRect? {
        guard let frame = target(for: action, on: screen) else { return nil }
        let pad = CGFloat(settings.snapPreviewPadding)
        let local = CGRect(x: frame.minX - screen.frame.minX, y: screen.frame.maxY - frame.maxY, width: frame.width, height: frame.height)
        return local.insetBy(dx: min(pad, local.width / 4), dy: min(pad, local.height / 4))
    }

    // MARK: Moving the window

    private func perform(_ action: SnapAction, on window: AXWindow, screen: NSScreen) {
        switch action {
        case .minimize:
            window.minimize()
            return
        case .hide:
            window.hideApp()
            return
        default:
            break
        }
        guard let target = target(for: action, on: screen), let current = window.frame else { return }
        if action != .initialFrame, !initialFrames.contains(where: { $0.window.isSame(as: window) }) {
            initialFrames.append((window, current))
            if initialFrames.count > 40 { initialFrames.removeFirst() }
        } else if action == .initialFrame {
            initialFrames.removeAll { $0.window.isSame(as: window) }
        }
        animate(window, from: current, to: target)
        if settings.snapWindowUnderCursor { window.raise() }
        if settings.snapMoveCursor {
            let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
            CGWarpMouseCursorPosition(CGPoint(x: target.midX, y: primaryHeight - target.midY))
        }
    }

    private func animate(_ window: AXWindow, from: CGRect, to: CGRect) {
        animationTimer?.invalidate()
        let duration = settings.snapAnimation.duration
        guard duration > 0 else {
            window.setFrame(to)
            return
        }
        let start = Date()
        let timer = Timer(timeInterval: 1 / 60, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                let t = min(1, Date().timeIntervalSince(start) / duration)
                let e = 1 - pow(1 - t, 3)
                let frame = CGRect(x: from.minX + (to.minX - from.minX) * e, y: from.minY + (to.minY - from.minY) * e,
                                   width: from.width + (to.width - from.width) * e, height: from.height + (to.height - from.height) * e)
                window.setFrame(frame)
                if t >= 1 {
                    timer.invalidate()
                    window.setFrame(to)
                    if self?.animationTimer === timer { self?.animationTimer = nil }
                }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        animationTimer = timer
    }

    // MARK: Overlay

    private func showOverlay(windowFrame: CGRect) {
        guard let screen else { return }
        hideWork?.cancel()
        let panel = self.panel ?? makePanel()
        panel.setFrame(screen.frame, display: false)
        overlay.origin = CGPoint(x: origin.x - screen.frame.minX, y: screen.frame.maxY - origin.y)
        overlay.showRadial = settings.snapRadialMenu
        overlay.showPreview = settings.snapPreview
        overlay.corner = CGFloat(settings.snapPreviewCornerRadius)
        overlay.border = CGFloat(settings.snapPreviewBorder)
        overlay.accent = Color(nsColor: .controlAccentColor)
        overlay.action = nil
        // The preview grows out of the window's current frame.
        overlay.previewFrame = CGRect(x: windowFrame.minX - screen.frame.minX, y: screen.frame.maxY - windowFrame.maxY,
                                      width: windowFrame.width, height: windowFrame.height)
        overlay.visible = true
        overlayShown = true
        panel.orderFrontRegardless()
    }

    private func hideOverlay() {
        overlay.visible = false
        overlayShown = false
        hideWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self, !self.overlay.visible else { return }
                self.panel?.orderOut(nil)
            }
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .popUpMenu
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        let host = NSHostingView(rootView: SnapOverlayView(state: overlay))
        host.layer?.backgroundColor = .clear
        panel.contentView = host
        self.panel = panel
        return panel
    }

    /// Debug: runs an action on an app's first window without the key gesture.
    private var debugWindow: AXWindow?

    func debugApply(bundleID: String, action: SnapAction) {
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first else {
            lastProblem = "no app \(bundleID)"
            return
        }
        let axApp = AXUIElementCreateApplication(app.processIdentifier)
        var list: CFTypeRef?
        AXUIElementCopyAttributeValue(axApp, kAXWindowsAttribute as CFString, &list)
        guard let windows = list as? [AXUIElement],
              let target = windows.map({ AXWindow(element: $0, pid: app.processIdentifier) }).first(where: { ($0.frame?.width ?? 0) > 60 && ($0.frame?.height ?? 0) > 60 }),
              let frame = target.frame else {
            lastProblem = "no window for \(bundleID)"
            return
        }
        let center = NSPoint(x: frame.midX, y: frame.midY)
        let screen = NSScreen.screens.first { NSMouseInRect(center, $0.frame, false) } ?? NSScreen.screens[0]
        startFrame = frame
        window = target
        debugWindow = target
        lastProblem = "before=\(NSStringFromRect(frame)) visible=\(NSStringFromRect(screen.visibleFrame))"
        perform(action, on: target, screen: screen)
        window = nil
    }

    var debugState: String {
        "enabled=\(settings.snapEnabled) tap=\(tap != nil) trusted=\(AXWindow.isTrusted) trigger=\(settings.snapTrigger.rawValue) " +
        "active=\(active) action=\(overlay.action?.rawValue ?? "-") preview=\(overlay.previewFrame.map { NSStringFromRect($0) } ?? "-") " +
        "loopRunning=\(overlay.otherSnapperRunning) remembered=\(initialFrames.count) problem=\(lastProblem) debugWindow=\(debugWindow?.frame.map { NSStringFromRect($0) } ?? "-")"
    }
}

private func snapTapCallback(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent, refcon: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    guard let refcon else { return Unmanaged.passUnretained(event) }
    let controller = Unmanaged<SnapController>.fromOpaque(refcon).takeUnretainedValue()
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        MainActor.assumeIsolated { controller.reenableTap() }
        return Unmanaged.passUnretained(event)
    }
    let swallow = MainActor.assumeIsolated { controller.handle(type: type, event: event) }
    return swallow ? nil : Unmanaged.passUnretained(event)
}
