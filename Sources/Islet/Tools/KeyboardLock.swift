import AppKit
import Carbon.HIToolbox
import Observation
import os
import SwiftUI

/// "Klavye kilidi": swallows every key press (letters, modifiers, media and brightness keys) so the
/// keyboard can be wiped clean or a cat can walk across it. Optionally clicks and scrolling too.
/// The unlock shortcut and the HUD's button always get through.
@MainActor
@Observable
final class KeyboardLock {
    private(set) var isLocked = false
    private(set) var blocked = 0
    /// The last swallowed key, for the HUD ("A", "⌘", "🔊").
    private(set) var lastKey = ""
    private(set) var lastKeyAt = Date.distantPast
    private(set) var unlockAt: Date?
    private(set) var permissionMissing = false

    @ObservationIgnored var onChange: ((Bool) -> Void)?
    @ObservationIgnored let settings: AppSettings
    @ObservationIgnored private var tap: CFMachPort?
    @ObservationIgnored private var tapSource: CFRunLoopSource?
    @ObservationIgnored private var panels: [NSPanel] = []
    @ObservationIgnored private var hud: NSPanel?
    @ObservationIgnored private var autoUnlock: DispatchWorkItem?
    @ObservationIgnored private var lastChange = Date.distantPast
    @ObservationIgnored private var observing = false

    static let hotKeyID: UInt32 = 3
    nonisolated static let log = Logger(subsystem: "app.islet.Islet", category: "keylock")

    init(settings: AppSettings) {
        self.settings = settings
    }

    func start() {
        registerHotKey()
        guard !observing else { return }
        observing = true
        observeSettings()
    }

    func toggle() {
        isLocked ? unlock() : lock()
    }

    // MARK: Locking

    func lock() {
        guard !isLocked, Date().timeIntervalSince(lastChange) > 0.4 else { return }
        guard AXIsProcessTrusted() else {
            permissionMissing = true
            MediaKeyTap.requestPermission()
            Self.log.error("no accessibility permission, cannot lock")
            return
        }
        permissionMissing = false
        guard installTap() else { return }
        lastChange = Date()
        isLocked = true
        blocked = 0
        lastKey = ""
        showOverlay()
        let seconds = settings.keyLockAutoUnlock
        if seconds > 0 {
            unlockAt = Date().addingTimeInterval(TimeInterval(seconds))
            let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.unlock() } }
            autoUnlock = work
            DispatchQueue.main.asyncAfter(deadline: .now() + TimeInterval(seconds), execute: work)
        } else {
            unlockAt = nil
        }
        Self.log.notice("keyboard locked")
        onChange?(true)
    }

    func unlock() {
        guard isLocked else { return }
        lastChange = Date()
        isLocked = false
        unlockAt = nil
        autoUnlock?.cancel()
        autoUnlock = nil
        removeTap()
        hideOverlay()
        Self.log.notice("keyboard unlocked after \(self.blocked) blocked events")
        onChange?(false)
    }

    // MARK: Event tap

    private func installTap() -> Bool {
        var mask: CGEventMask = (1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.keyUp.rawValue)
            | (1 << CGEventType.flagsChanged.rawValue) | (1 << 14)   // 14 = NSSystemDefined: media, brightness, eject
        if settings.keyLockPointer {
            for type: CGEventType in [.leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp, .otherMouseDown,
                                      .otherMouseUp, .leftMouseDragged, .rightMouseDragged, .scrollWheel] {
                mask |= 1 << type.rawValue
            }
        }
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                          eventsOfInterest: mask, callback: keyLockCallback, userInfo: refcon) else {
            permissionMissing = true
            Self.log.error("event tap could not be created")
            return false
        }
        let source = CFMachPortCreateRunLoopSource(nil, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        self.tap = tap
        tapSource = source
        return true
    }

    private func removeTap() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let tapSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), tapSource, .commonModes) }
        if let tap { CFMachPortInvalidate(tap) }
        tap = nil
        tapSource = nil
    }

    /// Decides one event; returns false to let it through.
    fileprivate func shouldSwallow(_ type: CGEventType, _ event: CGEvent) -> Bool {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return false
        case .keyDown:
            let code = Int(event.getIntegerValueField(.keyboardEventKeycode))
            if code == settings.keyLockHotKeyCode, Self.carbon(event.flags) == settings.keyLockHotKeyMods {
                DispatchQueue.main.async { [weak self] in MainActor.assumeIsolated { self?.unlock() } }
                return true
            }
            if event.getIntegerValueField(.keyboardEventAutorepeat) == 0 { count(HotKeyCenter.keyName(code)) }
            return true
        case .keyUp:
            return true
        case .flagsChanged:
            let flags = event.flags
            if flags.contains(.maskCommand) { count("⌘") } else if flags.contains(.maskAlternate) { count("⌥") }
            else if flags.contains(.maskControl) { count("⌃") } else if flags.contains(.maskShift) { count("⇧") }
            else if flags.contains(.maskSecondaryFn) { count("fn") }
            return true
        case .leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp, .otherMouseDown, .otherMouseUp,
             .leftMouseDragged, .rightMouseDragged, .scrollWheel:
            // The HUD stays usable so there is always a way out.
            if let hud, hud.isVisible {
                let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
                let p = event.location
                if NSMouseInRect(NSPoint(x: p.x, y: primaryHeight - p.y), hud.frame, false) { return false }
            }
            if type == .leftMouseDown || type == .rightMouseDown { count("🖱") }
            return true
        default:
            // NSSystemDefined subtype 8: volume, brightness, play/pause, keyboard light, eject.
            if type.rawValue == 14, let ns = NSEvent(cgEvent: event), ns.subtype.rawValue == 8 {
                let data = ns.data1
                // They arrive twice (down and up); count only the press.
                if (data & 0xFF00) >> 8 == 0x0A { count(Self.mediaName((data & 0xFFFF0000) >> 16)) }
                return true
            }
            return false
        }
    }

    private func count(_ key: String) {
        blocked += 1
        lastKey = key
        lastKeyAt = Date()
    }

    private static func mediaName(_ code: Int) -> String {
        switch code {
        case 0, 1, 7: "🔊"
        case 2, 3, 21, 22: "☀︎"
        case 16, 17, 18, 19, 20: "⏯"
        default: "●"
        }
    }

    private static func carbon(_ flags: CGEventFlags) -> Int {
        var mods = 0
        if flags.contains(.maskControl) { mods |= controlKey }
        if flags.contains(.maskAlternate) { mods |= optionKey }
        if flags.contains(.maskShift) { mods |= shiftKey }
        if flags.contains(.maskCommand) { mods |= cmdKey }
        return mods
    }

    // MARK: Overlay

    private func showOverlay() {
        hideOverlay()
        if settings.keyLockDim {
            for screen in NSScreen.screens {
                let panel = Self.panel(frame: screen.frame, level: NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 2))
                panel.ignoresMouseEvents = true
                let host = NSHostingView(rootView: Color.black.opacity(0.32).ignoresSafeArea())
                panel.contentView = host
                panel.alphaValue = 0
                panel.orderFrontRegardless()
                NSAnimationContext.runAnimationGroup { $0.duration = 0.25; panel.animator().alphaValue = 1 }
                panels.append(panel)
            }
        }
        let screen = NSScreen.main ?? NSScreen.screens.first!
        let size = NSSize(width: 340, height: 250)
        let frame = NSRect(x: screen.frame.midX - size.width / 2, y: screen.frame.midY - size.height / 2,
                           width: size.width, height: size.height)
        let hud = Self.panel(frame: frame, level: NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 3))
        let host = NSHostingView(rootView: KeyLockHUD(lock: self))
        host.layer?.backgroundColor = .clear
        hud.contentView = host
        hud.orderFrontRegardless()
        self.hud = hud
    }

    private func hideOverlay() {
        let leaving = panels + [hud].compactMap { $0 }
        panels.removeAll()
        hud = nil
        for panel in leaving {
            NSAnimationContext.runAnimationGroup({ $0.duration = 0.2; panel.animator().alphaValue = 0 },
                                                 completionHandler: { panel.orderOut(nil) })
        }
    }

    private static func panel(frame: NSRect, level: NSWindow.Level) -> NSPanel {
        let panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = level
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        return panel
    }

    // MARK: Shortcut

    func registerHotKey() {
        HotKeyCenter.shared.register(id: Self.hotKeyID, keyCode: settings.keyLockHotKeyCode,
                                     modifiers: settings.keyLockHotKeyMods) { [weak self] in self?.toggle() }
    }

    func pauseHotKey(_ paused: Bool) {
        if paused { HotKeyCenter.shared.unregister(id: Self.hotKeyID) } else { registerHotKey() }
    }

    private func observeSettings() {
        withObservationTracking {
            _ = settings.keyLockHotKeyCode
            _ = settings.keyLockHotKeyMods
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                self?.registerHotKey()
                self?.observeSettings()
            }
        }
    }
}

private func keyLockCallback(_: CGEventTapProxy, _ type: CGEventType, _ event: CGEvent,
                             _ refcon: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    guard let refcon else { return Unmanaged.passUnretained(event) }
    let lock = Unmanaged<KeyboardLock>.fromOpaque(refcon).takeUnretainedValue()
    let swallow = MainActor.assumeIsolated { lock.shouldSwallow(type, event) }
    return swallow ? nil : Unmanaged.passUnretained(event)
}

/// The card in the middle of the screen while the keyboard is locked.
struct KeyLockHUD: View {
    let lock: KeyboardLock

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            card(now: context.date)
        }
    }

    private func card(now: Date) -> some View {
        let fresh = now.timeIntervalSince(lock.lastKeyAt) < 0.6
        return VStack(spacing: 12) {
            ZStack {
                Image(systemName: "keyboard")
                    .font(.system(size: 44, weight: .regular))
                    .foregroundStyle(.white.opacity(0.9))
                Image(systemName: "lock.fill")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(Color.isletOrange)
                    .offset(x: 30, y: -22)
            }
            .frame(height: 56)
            Text("Klavye kilitli")
                .font(.system(size: 19, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
            HStack(spacing: 8) {
                Text(lock.lastKey.isEmpty ? "—" : lock.lastKey)
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .frame(minWidth: 34, minHeight: 30)
                    .padding(.horizontal, 6)
                    .background(RoundedRectangle(cornerRadius: 7).fill(Color.white.opacity(fresh ? 0.28 : 0.12)))
                    .scaleEffect(fresh ? 1.08 : 1)
                    .animation(.spring(response: 0.25, dampingFraction: 0.6), value: lock.blocked)
                Text("\(lock.blocked) tuş engellendi")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.7))
                    .monospacedDigit()
            }
            Button {
                lock.unlock()
            } label: {
                Text("Kilidi aç").font(.system(size: 13, weight: .semibold)).frame(width: 130, height: 28)
            }
            .buttonStyle(.borderedProminent)
            .tint(Color.isletOrange)
            Text(hint(now: now))
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.55))
                .monospacedDigit()
        }
        .padding(20)
        .frame(width: 340, height: 250)
        .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Color.black.opacity(0.82)))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(Color.white.opacity(0.12), lineWidth: 0.6))
    }

    private func hint(now: Date) -> String {
        let shortcut = HotKeyCenter.describe(keyCode: lock.settings.keyLockHotKeyCode, modifiers: lock.settings.keyLockHotKeyMods)
        var text = lock.settings.keyLockHotKeyCode >= 0 ? "\(shortcut) ile de açılır" : "Düğmeyle açılır"
        if let at = lock.unlockAt {
            text += " · \(max(0, Int(at.timeIntervalSince(now).rounded(.up)))) sn sonra kendiliğinden"
        }
        return text
    }
}
