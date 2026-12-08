import AppKit
import Carbon.HIToolbox
import IOKit.pwr_mgt

enum PhoneScreenMode: String, CaseIterable, Identifiable {
    /// The Mac's own screen, with everything already open on it.
    case mirror
    /// A new, empty screen next to the Mac's, sized for the phone.
    case extend
    var id: String { rawValue }
    var title: String { self == .mirror ? "Mac ekranını göster" : "İkinci ekran ekle" }
}

/// Characters to key codes for the keyboard layout in use, so ⌘C from the phone is ⌘C on a Turkish Q too.
enum KeyboardLayoutMap {
    @MainActor
    static func current() -> [String: CGKeyCode] {
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let raw = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return [:] }
        let data = Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue() as Data
        var map: [String: CGKeyCode] = [:]
        data.withUnsafeBytes { buffer in
            guard let layout = buffer.baseAddress?.assumingMemoryBound(to: UCKeyboardLayout.self) else { return }
            for code in 0..<128 {
                var dead: UInt32 = 0
                var length = 0
                var chars = [UniChar](repeating: 0, count: 4)
                let status = UCKeyTranslate(layout, UInt16(code), UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                                            OptionBits(kUCKeyTranslateNoDeadKeysBit), &dead, chars.count, &length, &chars)
                guard status == noErr, length > 0 else { continue }
                let key = String(utf16CodeUnits: chars, count: length).lowercased()
                // Main keys come before the keypad, so digits map to the number row.
                if map[key] == nil { map[key] = CGKeyCode(code) }
            }
        }
        return map
    }
}

/// Power assertions: wake the screen when a phone connects, keep it on while one is connected, and
/// (with remote access on) keep the Mac from sleeping on its own so it can still be reached.
@MainActor
final class PhonePower {
    private var displayAssertion: IOPMAssertionID = 0
    private var systemAssertion: IOPMAssertionID = 0

    func wakeScreen() {
        var id: IOPMAssertionID = 0
        IOPMAssertionDeclareUserActivity("Islet: iPhone bağlandı" as CFString, kIOPMUserActiveLocal, &id)
    }

    func keepScreenOn(_ on: Bool) {
        set(&displayAssertion, on, type: kIOPMAssertionTypePreventUserIdleDisplaySleep, reason: "Islet: iPhone Mac ekranını kullanıyor")
    }

    func keepAwake(_ on: Bool) {
        set(&systemAssertion, on, type: kIOPMAssertionTypePreventUserIdleSystemSleep, reason: "Islet: iPhone'dan uzaktan erişim açık")
    }

    var keepingAwake: Bool { systemAssertion != 0 }

    private func set(_ assertion: inout IOPMAssertionID, _ on: Bool, type: String, reason: String) {
        if on, assertion == 0 {
            IOPMAssertionCreateWithName(type as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn), reason as CFString, &assertion)
        } else if !on, assertion != 0 {
            IOPMAssertionRelease(assertion)
            assertion = 0
        }
    }

    /// Whether the Mac shows its lock screen (Islet can't get past it).
    static var screenLocked: Bool {
        guard let session = CGSessionCopyCurrentDictionary() as? [String: Any] else { return false }
        return (session["CGSSessionScreenIsLocked"] as? Bool) == true || (session["CGSSessionScreenIsLocked"] as? Int) == 1
    }
}

/// A black cover over the Mac's screen while it's used from the phone, so people near the Mac don't
/// see what's on it. It's left out of what the phone sees. Any real key press or click at the Mac lifts it.
@MainActor
final class PhoneCurtain {
    private var windows: [NSWindow] = []
    private var monitor: Any?
    var onLiftedLocally: (() -> Void)?

    var isOn: Bool { !windows.isEmpty }
    var windowIDs: [CGWindowID] { windows.map { CGWindowID($0.windowNumber) } }

    func show(on displayID: CGDirectDisplayID) {
        hide()
        guard let screen = NSScreen.screens.first(where: { ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == displayID }) else { return }
        let window = NSWindow(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.backgroundColor = .black
        window.isOpaque = true
        window.level = .screenSaver
        window.ignoresMouseEvents = true
        window.sharingType = .none
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        window.animationBehavior = .none
        window.contentView = NSHostingCurtainLabel.make(frame: CGRect(origin: .zero, size: screen.frame.size))
        window.setFrame(screen.frame, display: true)
        window.orderFrontRegardless()
        windows = [window]
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown]) { [weak self] event in
            // The phone's own clicks and keys carry Islet's mark; anything else is someone at the Mac.
            guard event.cgEvent?.getIntegerValueField(.eventSourceUserData) != PhoneHub.eventMarker else { return }
            MainActor.assumeIsolated {
                guard let self, self.isOn else { return }
                self.hide()
                self.onLiftedLocally?()
            }
        }
    }

    func hide() {
        windows.forEach { $0.orderOut(nil) }
        windows = []
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}

/// The few words in the middle of the curtain.
private enum NSHostingCurtainLabel {
    static func make(frame: CGRect) -> NSView {
        let view = NSView(frame: frame)
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor.black.cgColor
        let label = NSTextField(labelWithString: "Bu Mac şu an iPhone'dan kullanılıyor\nKaldırmak için bir tuşa bas")
        label.alignment = .center
        label.maximumNumberOfLines = 2
        label.textColor = NSColor(white: 0.45, alpha: 1)
        label.font = .systemFont(ofSize: 15, weight: .medium)
        label.sizeToFit()
        label.frame.origin = CGPoint(x: (frame.width - label.frame.width) / 2, y: (frame.height - label.frame.height) / 2)
        label.autoresizingMask = [.minXMargin, .maxXMargin, .minYMargin, .maxYMargin]
        view.addSubview(label)
        return view
    }
}

enum TailscaleInfo {
    /// This Mac's Tailscale address (100.64.0.0/10), if Tailscale is running.
    static func ipv4() -> String? {
        var addresses: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&addresses) == 0, let first = addresses else { return nil }
        defer { freeifaddrs(addresses) }
        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let entry = cursor {
            defer { cursor = entry.pointee.ifa_next }
            guard let addr = entry.pointee.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET) else { continue }
            let bytes = addr.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { pointer -> [UInt8] in
                withUnsafeBytes(of: pointer.pointee.sin_addr.s_addr) { Array($0) }
            }
            guard PortalConnection.isTailnetV4(bytes) else { continue }
            return bytes.map(String.init).joined(separator: ".")
        }
        return nil
    }

    static var appInstalled: Bool {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: "io.tailscale.ipn.macos") != nil
            || NSWorkspace.shared.urlForApplication(withBundleIdentifier: "io.tailscale.ipn.macsys") != nil
    }
}
