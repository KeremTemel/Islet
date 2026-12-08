import AppKit
import SwiftUI

/// Owns the notch panel: positions it, decides when it takes mouse events, handles hover,
/// clicks outside, file drags, trackpad swipes and fullscreen hiding.
@MainActor
final class NotchWindowController {
    let vm: NotchViewModel
    private let settings = AppSettings.shared
    private let panel: NotchPanel
    private let hostingView: NotchHostingView
    private var screen: NSScreen?
    private var monitors: [Any] = []
    private var observers: [NSObjectProtocol] = []
    private var hoverWork: DispatchWorkItem?
    private var collapseWork: DispatchWorkItem?
    private var dragChangeCountAtMouseDown = NSPasteboard(name: .drag).changeCount
    private var scrollAccumulator = CGSize.zero
    private var scrollHandled = false

    static let panelSize = CGSize(width: 820, height: 340)

    init(vm: NotchViewModel) {
        self.vm = vm
        panel = NotchPanel(contentRect: NSRect(origin: .zero, size: Self.panelSize))
        hostingView = NotchHostingView(rootView: NotchRootView(vm: vm))
        hostingView.frame = NSRect(origin: .zero, size: Self.panelSize)
        hostingView.autoresizingMask = [.width, .height]
        panel.contentView = hostingView

        hostingView.onScroll = { [weak self] event in self?.handleScroll(event) }
        vm.onTabChange = { [weak self] tab in self?.tabChanged(tab) }
        vm.onExpandChange = { [weak self] expanded in self?.expandChanged(expanded) }
        vm.requestKeyboard = { [weak self] in self?.panel.makeKey() }

        reposition()
        panel.orderFrontRegardless()
        installMonitors()
        installObservers()
    }

    // MARK: Positioning

    func reposition() {
        guard let screen = targetScreen() else { return }
        self.screen = screen
        vm.geometry = NotchGeometry.compute(for: screen, settings: settings)
        let size = Self.panelSize
        let frame = NSRect(
            x: screen.frame.midX - size.width / 2,
            y: screen.frame.maxY - size.height,
            width: size.width, height: size.height)
        panel.setFrame(frame, display: true)
        panel.sharingType = settings.hideFromScreenCapture ? .none : .readOnly
        updateFullscreenState()
    }

    private func targetScreen() -> NSScreen? {
        switch settings.displayChoice {
        case .builtIn: NSScreen.screens.first(where: \.isBuiltIn) ?? NSScreen.screens.first
        case .main: NSScreen.screens.first
        }
    }

    /// Frame of the island for a given state, in global screen coordinates.
    private func islandRect(for state: NotchDisplayState) -> NSRect {
        guard let screen else { return .zero }
        let size = vm.metrics(for: state).size
        return NSRect(x: screen.frame.midX - size.width / 2, y: screen.frame.maxY - size.height,
                      width: size.width, height: size.height)
    }

    // MARK: Mouse

    private func installMonitors() {
        let moveMask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged]
        if let m = NSEvent.addGlobalMonitorForEvents(matching: moveMask, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.handleMouseMove(event) }
        }) { monitors.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: moveMask, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.handleMouseMove(event) }
            return event
        }) { monitors.append(m) }
        if let m = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] _ in
            MainActor.assumeIsolated {
                self?.dragChangeCountAtMouseDown = NSPasteboard(name: .drag).changeCount
                self?.handleOutsideClick()
            }
        }) { monitors.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown], handler: { [weak self] event in
            MainActor.assumeIsolated {
                self?.dragChangeCountAtMouseDown = NSPasteboard(name: .drag).changeCount
            }
            return event
        }) { monitors.append(m) }
    }

    private func hoverZone() -> NSRect {
        let state = vm.displayState
        if vm.isExpanded {
            return islandRect(for: .expanded).insetBy(dx: -12, dy: -12)
        }
        // Collapsed: the current island plus a little slack (and the very top screen edge).
        let rect = islandRect(for: state == .closed ? .closed : state)
        return rect.insetBy(dx: -10, dy: -6)
    }

    private func setIgnoresMouse(_ ignore: Bool) {
        // Each assignment is a WindowServer round-trip, so only write real changes.
        if panel.ignoresMouseEvents != ignore { panel.ignoresMouseEvents = ignore }
    }

    private func handleMouseMove(_ event: NSEvent) {
        guard let screen, !vm.isHidden else { return }
        let point = NSEvent.mouseLocation
        // Fast path: pointer far below the island and nothing pending.
        if event.type == .mouseMoved, !vm.isExpanded, !vm.isHovering, hoverWork == nil,
           panel.ignoresMouseEvents, point.y < screen.frame.maxY - 90 {
            return
        }
        let zone = hoverZone()
        let inside = zone.contains(point)

        if event.type == .leftMouseDragged {
            handleDrag(at: point, inside: inside)
        }

        setIgnoresMouse(!inside)
        if vm.isHovering != (inside && !vm.isExpanded) {
            vm.isHovering = inside && !vm.isExpanded
        }

        if vm.isExpanded {
            if inside || vm.isPinned || vm.isDropTargeted {
                cancelCollapse()
            } else {
                scheduleCollapse()
            }
        } else if inside && settings.expandOnHover && event.type == .mouseMoved {
            scheduleHoverExpand()
        } else if !inside {
            cancelHover()
        }
    }

    private func handleDrag(at point: NSPoint, inside: Bool) {
        guard settings.trayEnabled else { return }
        let pb = NSPasteboard(name: .drag)
        let isFileDrag = pb.changeCount != dragChangeCountAtMouseDown
            && (pb.types?.contains(.fileURL) ?? false)
        guard isFileDrag else { return }
        // Generous zone so dragging "towards" the notch opens the tray.
        let zone = islandRect(for: vm.isExpanded ? .expanded : .closed).insetBy(dx: -40, dy: -30)
        if zone.contains(point) {
            setIgnoresMouse(false)
            if !vm.isExpanded || vm.tab != .tray {
                vm.expand(tab: .tray)
            }
        }
    }

    private func handleOutsideClick() {
        guard vm.isExpanded else { return }
        let point = NSEvent.mouseLocation
        if !islandRect(for: .expanded).contains(point) {
            vm.collapse()
        }
    }

    private func scheduleHoverExpand() {
        guard hoverWork == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.hoverWork = nil
                if self.hoverZone().contains(NSEvent.mouseLocation) && !self.vm.isExpanded {
                    self.vm.expand()
                }
            }
        }
        hoverWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0.05, settings.hoverDelay), execute: work)
    }

    private func cancelHover() {
        hoverWork?.cancel()
        hoverWork = nil
    }

    private func scheduleCollapse() {
        guard collapseWork == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.collapseWork = nil
                if !self.hoverZone().contains(NSEvent.mouseLocation) && !self.vm.isPinned {
                    self.vm.collapse()
                }
            }
        }
        collapseWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
    }

    private func cancelCollapse() {
        collapseWork?.cancel()
        collapseWork = nil
    }

    private func tabChanged(_ tab: NotchTab) {
        vm.showWeather = false
        if tab == .notes || tab == .prompter {
            vm.isPinned = true
            panel.makeKey()
        } else {
            vm.isPinned = false
        }
    }

    private func expandChanged(_ expanded: Bool) {
        cancelHover()
        cancelCollapse()
        if expanded {
            setIgnoresMouse(false)
            if vm.tab == .notes || vm.tab == .prompter { tabChanged(vm.tab) }
            vm.app.tray.pruneMissing()
        } else {
            vm.isHovering = false
            if panel.isKeyWindow {
                // Hand keyboard focus back to whatever app was in front.
                NSWorkspace.shared.frontmostApplication?.activate()
            }
            setIgnoresMouse(!hoverZone().contains(NSEvent.mouseLocation))
        }
    }

    /// PNG of the panel's current content (used by the debug `islet://snapshot` command).
    func snapshotPNG() -> Data? {
        let bounds = hostingView.bounds
        guard let rep = hostingView.bitmapImageRepForCachingDisplay(in: bounds) else { return nil }
        hostingView.cacheDisplay(in: bounds, to: rep)
        return rep.representation(using: .png, properties: [:])
    }

    // MARK: Trackpad gestures

    private func handleScroll(_ event: NSEvent) {
        guard event.hasPreciseScrollingDeltas else { return }
        switch event.phase {
        case .began:
            scrollAccumulator = .zero
            scrollHandled = false
            fallthrough
        case .changed:
            let inverted = event.isDirectionInvertedFromDevice
            // Convert to "finger movement": +x = right, +y = down.
            scrollAccumulator.width += inverted ? event.scrollingDeltaX : -event.scrollingDeltaX
            scrollAccumulator.height += inverted ? event.scrollingDeltaY : -event.scrollingDeltaY
            evaluateSwipe()
        case .ended, .cancelled:
            scrollAccumulator = .zero
            scrollHandled = false
        default:
            break
        }
    }

    private func evaluateSwipe() {
        guard !scrollHandled else { return }
        let dx = scrollAccumulator.width, dy = scrollAccumulator.height
        let state = vm.displayState
        if abs(dx) > abs(dy) * 1.4 && abs(dx) > 45 {
            let mediaVisible = state == .compactMusic || (state == .expanded && vm.tab == .home)
            guard settings.swipeToSkip, mediaVisible, vm.app.media.nowPlaying != nil else { return }
            scrollHandled = true
            dx < 0 ? vm.app.media.next() : vm.app.media.previous()
            if settings.hapticsEnabled {
                NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
            }
        } else if abs(dy) > abs(dx) * 1.4 && abs(dy) > 30 {
            guard settings.swipeToToggle else { return }
            if dy > 0 && !vm.isExpanded {
                scrollHandled = true
                vm.expand()
            } else if dy < 0 && vm.isExpanded && vm.tab == .home {
                scrollHandled = true
                vm.collapse()
            }
        }
    }

    // MARK: Screens & fullscreen

    private func installObservers() {
        observers.append(NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.reposition() }
        })
        let ws = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didActivateApplicationNotification] {
            observers.append(ws.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.updateFullscreenState()
                    // Fullscreen transitions animate; check again once they settle.
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) {
                        MainActor.assumeIsolated { self?.updateFullscreenState() }
                    }
                }
            })
        }
    }

    func updateFullscreenState() {
        let hide = settings.hideInFullscreen && frontAppIsFullscreen()
        guard hide != vm.isHidden else { return }
        vm.isHidden = hide
        if hide {
            vm.collapse()
            setIgnoresMouse(true)
            panel.orderOut(nil)
        } else {
            panel.orderFrontRegardless()
        }
    }

    private func frontAppIsFullscreen() -> Bool {
        guard let screen, let primary = NSScreen.screens.first,
              let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier,
              pid != ProcessInfo.processInfo.processIdentifier,
              let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]] else { return false }
        // Convert the screen frame to CoreGraphics (top-left origin) coordinates.
        let cgFrame = CGRect(x: screen.frame.minX, y: primary.frame.maxY - screen.frame.maxY,
                             width: screen.frame.width, height: screen.frame.height)
        return windows.contains { info in
            guard (info[kCGWindowOwnerPID as String] as? pid_t) == pid,
                  (info[kCGWindowLayer as String] as? Int) == 0,
                  let boundsDict = info[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsDict) else { return false }
            return abs(bounds.minX - cgFrame.minX) < 1 && abs(bounds.minY - cgFrame.minY) < 1
                && abs(bounds.width - cgFrame.width) < 1 && abs(bounds.height - cgFrame.height) < 1
        }
    }
}
