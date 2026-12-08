import AppKit
import ApplicationServices

/// Intercepts the volume / brightness keys so the system HUD can be replaced by the notch HUD.
/// Requires Accessibility permission.
@MainActor
final class MediaKeyTap {
    enum Key {
        case volumeUp, volumeDown, mute, brightnessUp, brightnessDown
    }

    /// Return true to swallow the key (the system will then not show its own HUD).
    /// The handler should only act when `isDown` is true, but must answer consistently for key-up.
    var handler: ((Key, _ fineStep: Bool, _ isDown: Bool) -> Bool)?

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?

    var isRunning: Bool { tap != nil }

    static var hasPermission: Bool { AXIsProcessTrusted() }

    static func requestPermission() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    @discardableResult
    func start() -> Bool {
        guard tap == nil else { return true }
        guard Self.hasPermission else { return false }
        let mask = CGEventMask(1 << 14) // NX_SYSDEFINED
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: mediaKeyTapCallback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return false }
        self.tap = tap
        source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        return true
    }

    func stop() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        tap = nil
        source = nil
    }

    fileprivate func reenable() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
    }

    /// Returns true when the event should be swallowed.
    fileprivate func handle(keyCode: Int, isDown: Bool, flags: NSEvent.ModifierFlags) -> Bool {
        let key: Key
        switch keyCode {
        case 0: key = .volumeUp        // NX_KEYTYPE_SOUND_UP
        case 1: key = .volumeDown      // NX_KEYTYPE_SOUND_DOWN
        case 2: key = .brightnessUp    // NX_KEYTYPE_BRIGHTNESS_UP
        case 3: key = .brightnessDown  // NX_KEYTYPE_BRIGHTNESS_DOWN
        case 7: key = .mute            // NX_KEYTYPE_MUTE
        default: return false
        }
        guard let handler else { return false }
        let fine = flags.contains(.option) && flags.contains(.shift)
        return handler(key, fine, isDown)
    }
}

private func mediaKeyTapCallback(
    proxy: CGEventTapProxy, type: CGEventType, event: CGEvent, refcon: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    guard let refcon else { return Unmanaged.passUnretained(event) }
    let tap = Unmanaged<MediaKeyTap>.fromOpaque(refcon).takeUnretainedValue()

    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        MainActor.assumeIsolated { tap.reenable() }
        return Unmanaged.passUnretained(event)
    }
    guard type.rawValue == 14, let nsEvent = NSEvent(cgEvent: event), nsEvent.subtype.rawValue == 8 else {
        return Unmanaged.passUnretained(event)
    }
    let data1 = nsEvent.data1
    let keyCode = (data1 & 0xFFFF_0000) >> 16
    let keyFlags = data1 & 0x0000_FFFF
    let keyState = (keyFlags & 0xFF00) >> 8
    let isDown = keyState == 0xA
    let isUp = keyState == 0xB
    guard isDown || isUp else { return Unmanaged.passUnretained(event) }

    let swallow = MainActor.assumeIsolated {
        tap.handle(keyCode: keyCode, isDown: isDown, flags: nsEvent.modifierFlags)
    }
    return swallow ? nil : Unmanaged.passUnretained(event)
}
