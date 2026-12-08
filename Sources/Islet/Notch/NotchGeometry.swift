import AppKit

extension NSScreen {
    var displayID: CGDirectDisplayID? {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }

    var isBuiltIn: Bool {
        guard let id = displayID else { return false }
        return CGDisplayIsBuiltin(id) != 0
    }

    var hasHardwareNotch: Bool {
        safeAreaInsets.top > 0 && auxiliaryTopLeftArea != nil && auxiliaryTopRightArea != nil
    }
}

/// Size of the physical (or simulated) notch on a screen.
struct NotchGeometry: Equatable {
    var notchSize: CGSize
    var hasHardwareNotch: Bool

    @MainActor
    static func compute(for screen: NSScreen, settings: AppSettings) -> NotchGeometry {
        var width: CGFloat = 190
        var height: CGFloat = 32
        var hardware = false

        if !settings.forceSimulatedNotch, screen.hasHardwareNotch,
           let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
            width = screen.frame.width - left.width - right.width
            height = screen.safeAreaInsets.top
            hardware = true
        } else {
            let menuBar = screen.frame.maxY - screen.visibleFrame.maxY
            height = menuBar > 10 ? menuBar : 24
        }

        width = max(80, width + settings.notchWidthAdjust)
        height = max(18, height + settings.notchHeightAdjust)
        return NotchGeometry(notchSize: CGSize(width: width, height: height), hasHardwareNotch: hardware)
    }
}
