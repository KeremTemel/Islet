import AppKit
import ApplicationServices

/// Where a window can go.
enum SnapAction: String, CaseIterable, Identifiable {
    case maximize, almostMaximize, center
    case leftHalf, rightHalf, topHalf, bottomHalf
    case topLeftQuarter, topRightQuarter, bottomLeftQuarter, bottomRightQuarter
    case leftThird, centerThird, rightThird, leftTwoThirds, rightTwoThirds
    case maximizeHeight, maximizeWidth
    case nextScreen, previousScreen
    case initialFrame, minimize, hide

    var id: String { rawValue }

    var title: String {
        switch self {
        case .maximize: "Ekranı kapla"
        case .almostMaximize: "Neredeyse kapla"
        case .center: "Ortala"
        case .leftHalf: "Sol yarı"
        case .rightHalf: "Sağ yarı"
        case .topHalf: "Üst yarı"
        case .bottomHalf: "Alt yarı"
        case .topLeftQuarter: "Sol üst çeyrek"
        case .topRightQuarter: "Sağ üst çeyrek"
        case .bottomLeftQuarter: "Sol alt çeyrek"
        case .bottomRightQuarter: "Sağ alt çeyrek"
        case .leftThird: "Sol üçte bir"
        case .centerThird: "Orta üçte bir"
        case .rightThird: "Sağ üçte bir"
        case .leftTwoThirds: "Sol üçte iki"
        case .rightTwoThirds: "Sağ üçte iki"
        case .maximizeHeight: "Yüksekliği kapla"
        case .maximizeWidth: "Genişliği kapla"
        case .nextScreen: "Sonraki ekran"
        case .previousScreen: "Önceki ekran"
        case .initialFrame: "İlk boyut"
        case .minimize: "Küçült"
        case .hide: "Gizle"
        }
    }

    /// The radial menu: eight directions around the cursor, clockwise from the top.
    static let radial: [SnapAction] = [
        .topHalf, .topRightQuarter, .rightHalf, .bottomRightQuarter,
        .bottomHalf, .bottomLeftQuarter, .leftHalf, .topLeftQuarter,
    ]

    /// Index of this action in the radial menu, if it has a direction.
    var radialIndex: Int? { Self.radial.firstIndex(of: self) }

    /// The target frame in Cocoa coordinates, inside a screen's usable area.
    func frame(in v: CGRect, current: CGRect) -> CGRect? {
        let w = v.width, h = v.height
        switch self {
        case .maximize: return v
        case .almostMaximize: return v.insetBy(dx: w * 0.05, dy: h * 0.05)
        case .center:
            let size = CGSize(width: min(current.width, w), height: min(current.height, h))
            return CGRect(x: v.midX - size.width / 2, y: v.midY - size.height / 2, width: size.width, height: size.height)
        case .leftHalf: return CGRect(x: v.minX, y: v.minY, width: w / 2, height: h)
        case .rightHalf: return CGRect(x: v.midX, y: v.minY, width: w / 2, height: h)
        case .topHalf: return CGRect(x: v.minX, y: v.midY, width: w, height: h / 2)
        case .bottomHalf: return CGRect(x: v.minX, y: v.minY, width: w, height: h / 2)
        case .topLeftQuarter: return CGRect(x: v.minX, y: v.midY, width: w / 2, height: h / 2)
        case .topRightQuarter: return CGRect(x: v.midX, y: v.midY, width: w / 2, height: h / 2)
        case .bottomLeftQuarter: return CGRect(x: v.minX, y: v.minY, width: w / 2, height: h / 2)
        case .bottomRightQuarter: return CGRect(x: v.midX, y: v.minY, width: w / 2, height: h / 2)
        case .leftThird: return CGRect(x: v.minX, y: v.minY, width: w / 3, height: h)
        case .centerThird: return CGRect(x: v.minX + w / 3, y: v.minY, width: w / 3, height: h)
        case .rightThird: return CGRect(x: v.minX + w * 2 / 3, y: v.minY, width: w / 3, height: h)
        case .leftTwoThirds: return CGRect(x: v.minX, y: v.minY, width: w * 2 / 3, height: h)
        case .rightTwoThirds: return CGRect(x: v.minX + w / 3, y: v.minY, width: w * 2 / 3, height: h)
        case .maximizeHeight: return CGRect(x: current.minX, y: v.minY, width: min(current.width, w), height: h)
        case .maximizeWidth: return CGRect(x: v.minX, y: current.minY, width: w, height: min(current.height, h))
        case .nextScreen, .previousScreen, .initialFrame, .minimize, .hide: return nil
        }
    }
}

/// A window of another app, reached through the Accessibility API.
@MainActor
final class AXWindow {
    let element: AXUIElement
    let pid: pid_t

    init(element: AXUIElement, pid: pid_t) {
        self.element = element
        self.pid = pid
    }

    static var isTrusted: Bool { AXIsProcessTrusted() }

    /// The focused window of the frontmost app.
    static func focused() -> AXWindow? {
        guard let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier != getpid() else { return nil }
        let axApp = AXUIElementCreateApplication(app.processIdentifier)
        for attribute in [kAXFocusedWindowAttribute, kAXMainWindowAttribute] {
            var value: CFTypeRef?
            if AXUIElementCopyAttributeValue(axApp, attribute as CFString, &value) == .success,
               let value, CFGetTypeID(value) == AXUIElementGetTypeID() {
                let window = AXWindow(element: value as! AXUIElement, pid: app.processIdentifier)
                if let f = window.axFrame, f.width > 60, f.height > 60 { return window }
            }
        }
        var list: CFTypeRef?
        if AXUIElementCopyAttributeValue(axApp, kAXWindowsAttribute as CFString, &list) == .success,
           let windows = list as? [AXUIElement] {
            for element in windows {
                let window = AXWindow(element: element, pid: app.processIdentifier)
                if let f = window.axFrame, f.width > 60, f.height > 60 { return window }
            }
        }
        lastError = "app=\(app.localizedName ?? "?") focused=\(Self.errorCode(axApp, kAXFocusedWindowAttribute)) windows=\(Self.errorCode(axApp, kAXWindowsAttribute))"
        return nil
    }

    static var lastError = ""

    private static func errorCode(_ element: AXUIElement, _ attribute: String) -> Int32 {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, attribute as CFString, &value).rawValue
    }

    /// The window under a point (Cocoa global coordinates).
    static func under(_ point: NSPoint) -> AXWindow? {
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        let system = AXUIElementCreateSystemWide()
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(system, Float(point.x), Float(primaryHeight - point.y), &hit) == .success,
              var element = hit else { return nil }
        var pid: pid_t = 0
        AXUIElementGetPid(element, &pid)
        guard pid != getpid() else { return nil }
        for _ in 0..<12 {
            if (element.string(kAXRoleAttribute) ?? "") == (kAXWindowRole as String) { return AXWindow(element: element, pid: pid) }
            var window: CFTypeRef?
            if AXUIElementCopyAttributeValue(element, kAXWindowAttribute as CFString, &window) == .success,
               let window, CFGetTypeID(window) == AXUIElementGetTypeID() {
                return AXWindow(element: window as! AXUIElement, pid: pid)
            }
            var parent: CFTypeRef?
            guard AXUIElementCopyAttributeValue(element, kAXParentAttribute as CFString, &parent) == .success,
                  let parent, CFGetTypeID(parent) == AXUIElementGetTypeID() else { return nil }
            element = parent as! AXUIElement
        }
        return nil
    }

    var isFullScreen: Bool {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, "AXFullScreen" as CFString, &value) == .success else { return false }
        return (value as? Bool) ?? false
    }

    var isResizable: Bool {
        var settable = DarwinBoolean(false)
        AXUIElementIsAttributeSettable(element, kAXSizeAttribute as CFString, &settable)
        return settable.boolValue
    }

    /// Frame in Cocoa global coordinates (origin bottom-left).
    var frame: CGRect? {
        guard let topLeft = axFrame else { return nil }
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        return CGRect(x: topLeft.minX, y: primaryHeight - topLeft.maxY, width: topLeft.width, height: topLeft.height)
    }

    /// Frame in the Accessibility API's own top-left coordinates.
    var axFrame: CGRect? {
        var posValue: CFTypeRef?
        var sizeValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &posValue) == .success,
              AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &sizeValue) == .success,
              let posValue, let sizeValue else { return nil }
        var point = CGPoint.zero
        var size = CGSize.zero
        AXValueGetValue(posValue as! AXValue, .cgPoint, &point)
        AXValueGetValue(sizeValue as! AXValue, .cgSize, &size)
        return CGRect(origin: point, size: size)
    }

    /// Moves and resizes; `frame` is in Cocoa coordinates.
    func setFrame(_ frame: CGRect) {
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        var origin = CGPoint(x: frame.minX.rounded(), y: (primaryHeight - frame.maxY).rounded())
        var size = CGSize(width: frame.width.rounded(), height: frame.height.rounded())
        guard let pos = AXValueCreate(.cgPoint, &origin), let sz = AXValueCreate(.cgSize, &size) else { return }
        // Position, size, position again: a window crossing screens may be clamped by its old one.
        AXUIElementSetAttributeValue(element, kAXPositionAttribute as CFString, pos)
        AXUIElementSetAttributeValue(element, kAXSizeAttribute as CFString, sz)
        AXUIElementSetAttributeValue(element, kAXPositionAttribute as CFString, pos)
    }

    func raise() {
        AXUIElementPerformAction(element, kAXRaiseAction as CFString)
        NSRunningApplication(processIdentifier: pid)?.activate()
    }

    func minimize() {
        AXUIElementSetAttributeValue(element, kAXMinimizedAttribute as CFString, kCFBooleanTrue)
    }

    func hideApp() {
        NSRunningApplication(processIdentifier: pid)?.hide()
    }

    func isSame(as other: AXWindow) -> Bool { CFEqual(element, other.element) }
}

private extension AXUIElement {
    func string(_ attribute: String) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(self, attribute as CFString, &value) == .success else { return nil }
        return value as? String
    }
}
