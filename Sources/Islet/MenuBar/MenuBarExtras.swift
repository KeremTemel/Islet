import AppKit
import ApplicationServices

/// Other apps' menu bar icons, read through Accessibility. On macOS 27 these are drawn by MenuBarAgent,
/// which also owns the "«" button that holds whatever doesn't fit.
struct MenuBarExtra: Identifiable {
    let id: String
    let pid: pid_t
    let appName: String
    let detail: String
    let icon: NSImage?
    let x: CGFloat
    fileprivate let element: AXUIElement
}

@MainActor
enum MenuBarExtras {
    private static let agentID = "com.apple.MenuBarAgent"

    /// Every app's menu bar icon that can be clicked, left to right. Islet's own are left out.
    static func list() -> [MenuBarExtra] {
        guard AXIsProcessTrusted() else { return [] }
        let own = ProcessInfo.processInfo.processIdentifier
        var result: [MenuBarExtra] = []
        for app in NSWorkspace.shared.runningApplications where app.processIdentifier != own && app.bundleIdentifier != agentID {
            for (index, element) in children(of: app.processIdentifier).enumerated()
            where string(element, kAXRoleAttribute) == (kAXMenuBarItemRole as String) {
                let detail = [string(element, kAXDescriptionAttribute), string(element, kAXTitleAttribute)]
                    .first { !$0.isEmpty && $0 != app.localizedName } ?? ""
                result.append(MenuBarExtra(id: "\(app.processIdentifier)-\(index)", pid: app.processIdentifier,
                                           appName: app.localizedName ?? app.bundleIdentifier ?? "?", detail: detail,
                                           icon: app.icon, x: frame(element)?.minX ?? 0, element: element))
            }
        }
        return result.sorted { $0.x < $1.x }
    }

    /// Opens the icon's menu, as if it had been clicked, even when it is tucked away behind "«".
    @discardableResult
    static func press(_ extra: MenuBarExtra) -> Bool {
        AXUIElementPerformAction(extra.element, kAXPressAction as CFString) == .success
    }

    /// macOS 27's own "«" button that reveals the icons that didn't fit, in screen coordinates (top left origin).
    static func overflowButtonFrame() -> CGRect? {
        guard AXIsProcessTrusted(),
              let agent = NSRunningApplication.runningApplications(withBundleIdentifier: agentID).first else { return nil }
        return children(of: agent.processIdentifier)
            .first { string($0, kAXRoleAttribute) == (kAXButtonRole as String) }
            .flatMap(frame)
    }

    /// Whether macOS draws the menu bar icons itself and collects the extra ones behind "«" (macOS 27 and later).
    static var macOSManagesOverflow: Bool {
        if !NSRunningApplication.runningApplications(withBundleIdentifier: agentID).isEmpty { return true }
        return ProcessInfo.processInfo.isOperatingSystemAtLeast(OperatingSystemVersion(majorVersion: 27, minorVersion: 0, patchVersion: 0))
    }

    /// The widest of Islet's own menu bar icons as macOS actually lays them out (not as Islet asked).
    static func ownWidestWidth() -> CGFloat? {
        guard AXIsProcessTrusted() else { return nil }
        let widths = children(of: ProcessInfo.processInfo.processIdentifier).compactMap { frame($0)?.width }
        return widths.max()
    }

    /// Clicks the "«" button, then puts the pointer back where it was.
    @discardableResult
    static func revealOverflow() -> Bool {
        guard let button = overflowButtonFrame(), button.width > 0 else { return false }
        let target = CGPoint(x: button.midX, y: button.midY)
        let back = CGEvent(source: nil)?.location
        let source = CGEventSource(stateID: .hidSystemState)
        for type in [CGEventType.leftMouseDown, .leftMouseUp] {
            CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: target, mouseButton: .left)?.post(tap: .cghidEventTap)
        }
        if let back {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { CGWarpMouseCursorPosition(back) }
        }
        return true
    }

    // MARK: Accessibility

    private static func children(of pid: pid_t) -> [AXUIElement] {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.25)
        var bar: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, "AXExtrasMenuBar" as CFString, &bar) == .success, let bar,
              CFGetTypeID(bar) == AXUIElementGetTypeID() else { return [] }
        var kids: CFTypeRef?
        AXUIElementCopyAttributeValue(bar as! AXUIElement, kAXChildrenAttribute as CFString, &kids)
        return (kids as? [AXUIElement]) ?? []
    }

    private static func string(_ element: AXUIElement, _ attribute: String) -> String {
        var value: CFTypeRef?
        AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        return (value as? String) ?? ""
    }

    private static func frame(_ element: AXUIElement) -> CGRect? {
        var position: CFTypeRef?
        var size: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &position) == .success,
              AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &size) == .success,
              let position, let size else { return nil }
        var point = CGPoint.zero
        var extent = CGSize.zero
        AXValueGetValue(position as! AXValue, .cgPoint, &point)
        AXValueGetValue(size as! AXValue, .cgSize, &extent)
        return CGRect(origin: point, size: extent)
    }
}
