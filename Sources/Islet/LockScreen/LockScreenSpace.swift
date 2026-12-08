import AppKit
import SwiftUI

/// A private window-server "space" that sits above the macOS lock screen.
///
/// The window server orders spaces by an absolute level; the lock screen lives below level 400
/// (the level macOS uses for notifications shown while locked). Windows added to a space at that
/// level are drawn on top of the lock screen. These are private CoreGraphics/SkyLight calls,
/// resolved with dlsym so a future macOS that drops them only disables the feature.
@MainActor
final class LockScreenSpace {
    static let shared = LockScreenSpace()

    private typealias MainConnectionFn = @convention(c) () -> Int32
    private typealias SpaceCreateFn = @convention(c) (Int32, Int32, CFDictionary?) -> UInt64
    private typealias SpaceSetLevelFn = @convention(c) (Int32, UInt64, Int32) -> Int32
    private typealias SpacesFn = @convention(c) (Int32, CFArray) -> Void
    private typealias WindowsSpacesFn = @convention(c) (Int32, CFArray, CFArray) -> Void

    private let mainConnection: MainConnectionFn?
    private let addWindows: WindowsSpacesFn?
    private let removeWindows: WindowsSpacesFn?
    private var space: UInt64 = 0
    private var attached = Set<Int>()

    /// Above the lock screen UI, same as macOS' own "notifications while locked" level.
    static let absoluteLevel: Int32 = 400

    var isAvailable: Bool { space != 0 }

    private init() {
        let handle = UnsafeMutableRawPointer(bitPattern: -2) // RTLD_DEFAULT
        func sym<T>(_ name: String, as: T.Type) -> T? {
            guard let p = dlsym(handle, name) else { return nil }
            return unsafeBitCast(p, to: T.self)
        }
        mainConnection = sym("CGSMainConnectionID", as: MainConnectionFn.self)
        addWindows = sym("CGSAddWindowsToSpaces", as: WindowsSpacesFn.self)
        removeWindows = sym("CGSRemoveWindowsFromSpaces", as: WindowsSpacesFn.self)
        guard let mainConnection,
              let create = sym("CGSSpaceCreate", as: SpaceCreateFn.self),
              let setLevel = sym("CGSSpaceSetAbsoluteLevel", as: SpaceSetLevelFn.self),
              let show = sym("CGSShowSpaces", as: SpacesFn.self) else { return }
        let cid = mainConnection()
        let created = create(cid, 1, nil)
        guard created != 0 else { return }
        _ = setLevel(cid, created, Self.absoluteLevel)
        show(cid, [NSNumber(value: created)] as CFArray)
        space = created
    }

    /// Moves a window into the lock-screen space. The window must already have a window number.
    func attach(_ window: NSWindow) {
        guard let mainConnection, let addWindows, space != 0, window.windowNumber > 0,
              !attached.contains(window.windowNumber) else { return }
        addWindows(mainConnection(), [NSNumber(value: window.windowNumber)] as CFArray,
                   [NSNumber(value: space)] as CFArray)
        attached.insert(window.windowNumber)
    }

    func detach(_ window: NSWindow) {
        guard let mainConnection, let removeWindows, space != 0,
              attached.contains(window.windowNumber) else { return }
        removeWindows(mainConnection(), [NSNumber(value: window.windowNumber)] as CFArray,
                      [NSNumber(value: space)] as CFArray)
        attached.remove(window.windowNumber)
    }
}

enum SessionState {
    /// True while the login session's screen is locked (also right after launch, before any
    /// lock/unlock notification has arrived).
    static var isScreenLocked: Bool {
        let info = CGSessionCopyCurrentDictionary() as? [String: Any]
        return (info?["CGSSessionScreenIsLocked"] as? NSNumber)?.boolValue ?? false
    }

    /// False while another user has the screen (fast user switching).
    static var isOnConsole: Bool {
        let info = CGSessionCopyCurrentDictionary() as? [String: Any]
        return (info?[kCGSessionOnConsoleKey] as? NSNumber)?.boolValue ?? true
    }
}

extension NSWindow {
    /// Fades the window in. AppKit drops window animations while the screen is locked (and for
    /// windows in other spaces), which would leave the window invisible at alpha 0, so the final
    /// value is always applied as well.
    @MainActor
    func fadeIn(duration: TimeInterval) {
        guard !SessionState.isScreenLocked else {
            alphaValue = 1
            return
        }
        alphaValue = 0
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = duration
            animator().alphaValue = 1
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + duration + 0.15) { [weak self] in
            MainActor.assumeIsolated { self?.alphaValue = 1 }
        }
    }
}

/// Borderless panel configured the way lock-screen overlays need to be.
final class LockScreenPanel: NSPanel {
    init(frame: NSRect, interactive: Bool) {
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = NSWindow.Level(rawValue: Int(CGShieldingWindowLevel()))
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        canBecomeVisibleWithoutLogin = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        ignoresMouseEvents = !interactive
        isMovable = false
        animationBehavior = .none
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Hosting view that reacts to the first click (needed on the lock screen and in panels).
final class FirstClickHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
