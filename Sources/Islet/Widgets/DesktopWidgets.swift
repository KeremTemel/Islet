import AppKit
import Observation
import SwiftUI

enum DesktopWidgetStyle: String, CaseIterable, Identifiable {
    case glass, solid
    var id: String { rawValue }
    var title: String { self == .glass ? "Cam" : "Koyu" }
}

/// Puts each desktop widget in its own little window just above the desktop icons (and the rug),
/// below every app window, on every Space. Drag one by its background to move it; it snaps to a grid.
@MainActor
final class DesktopWidgetHost {
    private let model: AppModel
    private var panels: [UUID: DesktopWidgetPanel] = [:]
    private var observing = false
    private var dragStart: (mouse: NSPoint, origin: NSPoint)?
    private static let grid: CGFloat = 10
    private static let margin: CGFloat = 20

    init(model: AppModel) {
        self.model = model
    }

    private var settings: AppSettings { model.settings }
    private var board: WidgetBoard { model.widgets }

    func apply() {
        sync()
        guard !observing else { return }
        observing = true
        observe()
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.sync() }
        }
    }

    private func observe() {
        withObservationTracking {
            _ = board.items
            _ = settings.desktopWidgetsEnabled
            _ = settings.desktopWidgetStyle
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                self?.sync()
                self?.observe()
            }
        }
    }

    private func sync() {
        let items = settings.desktopWidgetsEnabled ? board.items(on: .desktop) : []
        let ids = Set(items.map(\.id))
        for (id, panel) in panels where !ids.contains(id) {
            panel.orderOut(nil)
            panels[id] = nil
        }
        var placed: [CGRect] = []
        for item in items {
            let size = WidgetMetrics.size(item.size, on: .desktop)
            let panel = panels[item.id] ?? makePanel(for: item)
            panel.setStyle(settings.desktopWidgetStyle)
            var frame: CGRect
            if let x = item.x, let top = item.y, isVisible(CGRect(x: x, y: top - size.height, width: size.width, height: size.height)) {
                frame = CGRect(x: x, y: top - size.height, width: size.width, height: size.height)
            } else {
                frame = freeSpot(for: size, avoiding: placed + panels.compactMap { id, p in ids.contains(id) && id != item.id && p.isVisible ? p.frame : nil })
                board.setOrigin(item.id, x: frame.minX, y: frame.maxY)
            }
            frame = frame.integral
            if panel.frame != frame { panel.setFrame(frame, display: true) }
            placed.append(frame)
            if !panel.isVisible { panel.orderFront(nil) }
        }
    }

    private func makePanel(for item: WidgetItem) -> DesktopWidgetPanel {
        let panel = DesktopWidgetPanel()
        let id = item.id
        let root = DesktopWidgetView(id: id, board: board, context: context(for: panel), host: self)
        panel.install(DesktopWidgetHostingView(rootView: root))
        panels[id] = panel
        return panel
    }

    private func context(for panel: DesktopWidgetPanel) -> WidgetContext {
        WidgetContext(app: model, surface: .desktop, onEditing: { [weak panel] editing in
            if editing { panel?.makeKey() }
        })
    }

    // MARK: Placement

    private func isVisible(_ frame: CGRect) -> Bool {
        NSScreen.screens.contains { screen in
            let overlap = screen.visibleFrame.intersection(frame)
            return !overlap.isNull && overlap.width >= frame.width * 0.5 && overlap.height >= frame.height * 0.5
        }
    }

    /// The first free place on the main screen, in columns from the top left (Finder keeps icons on the right).
    private func freeSpot(for size: CGSize, avoiding taken: [CGRect]) -> CGRect {
        let area = (NSScreen.screens.first ?? NSScreen.main)?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        let step = WidgetMetrics.spacing + 6
        var x = area.minX + Self.margin
        while x + size.width <= area.maxX - Self.margin {
            var top = area.maxY - Self.margin
            while top - size.height >= area.minY + Self.margin {
                let candidate = CGRect(x: x, y: top - size.height, width: size.width, height: size.height)
                if !taken.contains(where: { $0.insetBy(dx: -4, dy: -4).intersects(candidate) }) { return candidate }
                top -= Self.grid * 2
            }
            x += WidgetMetrics.small / 2 + step
        }
        return CGRect(x: area.minX + Self.margin, y: area.maxY - Self.margin - size.height, width: size.width, height: size.height)
    }

    // MARK: Dragging

    func dragChanged(_ id: UUID) {
        guard !settings.desktopWidgetsLocked, let panel = panels[id] else { return }
        let mouse = NSEvent.mouseLocation
        if dragStart == nil { dragStart = (mouse, panel.frame.origin) }
        guard let start = dragStart else { return }
        panel.setFrameOrigin(NSPoint(x: start.origin.x + mouse.x - start.mouse.x, y: start.origin.y + mouse.y - start.mouse.y))
    }

    func dragEnded(_ id: UUID) {
        defer { dragStart = nil }
        guard dragStart != nil, let panel = panels[id] else { return }
        var frame = panel.frame
        // Snap the top-left corner to the grid and keep it on a screen.
        frame.origin.x = (frame.minX / Self.grid).rounded() * Self.grid
        let top = (frame.maxY / Self.grid).rounded() * Self.grid
        frame.origin.y = top - frame.height
        if let screen = NSScreen.screens.first(where: { $0.frame.contains(NSPoint(x: frame.midX, y: frame.midY)) }) ?? NSScreen.main {
            let area = screen.visibleFrame
            frame.origin.x = min(max(frame.minX, area.minX + 4), area.maxX - frame.width - 4)
            frame.origin.y = min(max(frame.minY, area.minY + 4), area.maxY - frame.height - 4)
        }
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.15
            panel.animator().setFrame(frame, display: true)
        }
        board.setOrigin(id, x: frame.minX, y: frame.maxY)
    }

    var debugState: String {
        panels.map { id, panel in "\(board.item(id)?.kind.rawValue ?? "?") \(Int(panel.frame.minX)),\(Int(panel.frame.minY)) \(Int(panel.frame.width))x\(Int(panel.frame.height)) visible=\(panel.isVisible)" }
            .sorted().joined(separator: "\n")
    }

    /// Development only: draws every desktop widget window's content to PNGs.
    func snapshots() -> [(String, NSImage)] {
        panels.compactMap { id, panel in
            guard let view = panel.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
            view.cacheDisplay(in: view.bounds, to: rep)
            let image = NSImage(size: view.bounds.size)
            image.addRepresentation(rep)
            return (board.item(id)?.kind.rawValue ?? id.uuidString, image)
        }
    }
}

/// The SwiftUI side of one desktop widget: finds its item on the board and lets the background drag it.
struct DesktopWidgetView: View {
    let id: UUID
    let board: WidgetBoard
    let context: WidgetContext
    let host: DesktopWidgetHost

    var body: some View {
        if let item = board.item(id) {
            WidgetTile(item: item, context: context)
                .gesture(
                    DragGesture(minimumDistance: 3, coordinateSpace: .global)
                        .onChanged { _ in host.dragChanged(id) }
                        .onEnded { _ in host.dragEnded(id) })
                .environment(\.colorScheme, .dark)
        }
    }
}

final class DesktopWidgetHostingView: NSHostingView<DesktopWidgetView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Just above the desktop icons and the rug, below every app window, on every Space.
final class DesktopWidgetPanel: NSPanel {
    private let glass = NSVisualEffectView()

    init() {
        super.init(contentRect: CGRect(x: 0, y: 0, width: 150, height: 156), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 2)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isMovable = false
        becomesKeyOnlyIfNeeded = true
        animationBehavior = .none
        appearance = NSAppearance(named: .darkAqua)

        glass.material = .hudWindow
        glass.blendingMode = .behindWindow
        glass.state = .active
        glass.maskImage = Self.mask(radius: WidgetMetrics.corner)
        glass.autoresizingMask = [.width, .height]
        contentView = glass
    }

    func install(_ hosting: NSView) {
        hosting.frame = glass.bounds
        hosting.autoresizingMask = [.width, .height]
        glass.addSubview(hosting)
    }

    func setStyle(_ style: DesktopWidgetStyle) {
        glass.state = style == .glass ? .active : .inactive
        glass.material = style == .glass ? .hudWindow : .windowBackground
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    private static func mask(radius: CGFloat) -> NSImage {
        let edge = radius * 2 + 1
        let image = NSImage(size: NSSize(width: edge, height: edge), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        image.resizingMode = .stretch
        return image
    }
}
