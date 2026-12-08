import AppKit
import Observation
import QuickLookThumbnailing
import SwiftUI

/// What sits on the shelf in the top-right corner: things that came through the portal.
@MainActor
@Observable
final class PortalShelfModel {
    var items: [URL] = []
    /// Reserved for an item still flying in; drawn once it lands.
    var landing: Set<URL> = []
    var thumbnails: [URL: NSImage] = [:]
    var expanded = false
    var tucked = false

    static let collapsedCount = 4
    static let expandedCount = 10

    var visibleItems: [URL] { Array(items.prefix(expanded ? Self.expandedCount : Self.collapsedCount)) }
    var hiddenCount: Int { items.count - visibleItems.count }
}

/// A small stack of thumbnails under the menu bar on the right. It tucks itself against the
/// screen edge when left alone and slides back out under the pointer.
@MainActor
final class PortalShelfController {
    private let settings: AppSettings
    let model = PortalShelfModel()
    private var panel: NSPanel?
    private var enabled = false
    private var screen: NSScreen?
    private var hovering = false
    private var tuckWork: DispatchWorkItem?

    static let thumb: CGFloat = 58
    static let spacing: CGFloat = 10
    static let inset: CGFloat = 12
    static let pill: CGFloat = 30
    static let tuckedVisible: CGFloat = 20
    static var width: CGFloat { thumb + inset * 2 }

    init(settings: AppSettings) {
        self.settings = settings
        model.items = settings.portalShelf.map { URL(fileURLWithPath: $0) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
        for url in model.items { loadThumbnail(url) }
    }

    func setEnabled(_ on: Bool) {
        enabled = on
        refresh(animated: false)
    }

    // MARK: Items

    /// Makes room at the top for `urls` (still invisible) and returns where each will land.
    func reserve(_ urls: [URL], on screen: NSScreen) -> [NSPoint] {
        self.screen = screen
        prune()
        let fresh = urls.filter { !model.items.contains($0) }
        model.items.insert(contentsOf: fresh, at: 0)
        model.landing.formUnion(fresh)
        if model.items.count > 40 { model.items.removeLast(model.items.count - 40) }
        for url in fresh { loadThumbnail(url) }
        persist()
        model.tucked = false
        refresh(animated: true)
        scheduleTuck(after: 7)
        return urls.indices.map { slotCenter($0, on: screen) }
    }

    func land(_ url: URL) {
        withAnimation(.spring(response: 0.35, dampingFraction: 0.55)) {
            _ = model.landing.remove(url)
        }
    }

    func add(_ urls: [URL]) {
        let screen = self.screen ?? NSScreen.main ?? NSScreen.screens[0]
        _ = reserve(urls, on: screen)
        for url in urls { land(url) }
    }

    func remove(_ url: URL) {
        withAnimation(.easeOut(duration: 0.2)) {
            model.items.removeAll { $0 == url }
        }
        model.thumbnails[url] = nil
        persist()
        refresh(animated: true)
    }

    func clear() {
        model.items.removeAll()
        model.thumbnails.removeAll()
        model.landing.removeAll()
        model.expanded = false
        persist()
        refresh(animated: false)
    }

    func toggleExpanded() {
        withAnimation(.easeInOut(duration: 0.2)) { model.expanded.toggle() }
        refresh(animated: true)
    }

    private func prune() {
        let before = model.items.count
        model.items.removeAll { !FileManager.default.fileExists(atPath: $0.path) && !model.landing.contains($0) }
        if model.items.count != before { persist() }
    }

    private func persist() {
        settings.portalShelf = model.items.map(\.path)
    }

    private func loadThumbnail(_ url: URL) {
        guard model.thumbnails[url] == nil else { return }
        model.thumbnails[url] = NSWorkspace.shared.icon(forFile: url.path)
        let request = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: 140, height: 140), scale: 2,
                                                   representationTypes: .thumbnail)
        let ref = WeakRef(self)
        QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { rep, _ in
            let box = SendableBox(rep?.nsImage)
            Task { @MainActor in
                guard let self = ref.value, let image = box.value, self.model.items.contains(url) else { return }
                self.model.thumbnails[url] = image
            }
        }
    }

    // MARK: Geometry

    private var targetScreen: NSScreen {
        if let screen, NSScreen.screens.contains(where: { $0 === screen }) { return screen }
        return NSScreen.screens.first ?? NSScreen.main!
    }

    private func contentHeight() -> CGFloat {
        let count = CGFloat(model.visibleItems.count)
        guard count > 0 else { return 0 }
        let pill = (model.hiddenCount > 0 || model.expanded) ? Self.pill + Self.spacing : 0
        return Self.inset * 2 + count * Self.thumb + (count - 1) * Self.spacing + pill
    }

    private func frame(tucked: Bool) -> NSRect {
        let screen = targetScreen
        let height = contentHeight()
        let x = tucked ? screen.frame.maxX - Self.tuckedVisible : screen.frame.maxX - Self.width - 4
        return NSRect(x: x, y: screen.visibleFrame.maxY - 6 - height, width: Self.width, height: height)
    }

    /// Where slot `index` will be, in screen coordinates (untucked).
    func slotCenter(_ index: Int, on screen: NSScreen) -> NSPoint {
        let top = screen.visibleFrame.maxY - 6
        let x = screen.frame.maxX - Self.width - 4 + Self.width / 2
        let y = top - Self.inset - Self.thumb / 2 - CGFloat(index) * (Self.thumb + Self.spacing)
        return NSPoint(x: x, y: y)
    }

    // MARK: Window

    private func refresh(animated: Bool) {
        guard enabled, !model.items.isEmpty else {
            panel?.orderOut(nil)
            return
        }
        let panel = self.panel ?? makePanel()
        let target = frame(tucked: model.tucked)
        if animated, panel.isVisible {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.28
                context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                panel.animator().setFrame(target, display: true)
            }
        } else {
            panel.setFrame(target, display: true)
        }
        if !panel.isVisible { panel.orderFrontRegardless() }
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        let view = PortalShelfView(model: model, controller: self)
        let host = NSHostingView(rootView: view)
        host.layer?.backgroundColor = .clear
        panel.contentView = host
        self.panel = panel
        return panel
    }

    func hoverChanged(_ inside: Bool) {
        hovering = inside
        if inside {
            tuckWork?.cancel()
            prune()
            if model.tucked {
                model.tucked = false
                refresh(animated: true)
            }
        } else {
            scheduleTuck(after: 2.5)
        }
    }

    private func scheduleTuck(after delay: TimeInterval) {
        tuckWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self, !self.hovering, self.model.landing.isEmpty, !self.model.tucked else { return }
                self.model.tucked = true
                if self.model.expanded { self.model.expanded = false }
                self.refresh(animated: true)
            }
        }
        tuckWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    /// One line of state for the debug URL command.
    var debugDescription: String {
        "enabled=\(enabled) items=\(model.items.map(\.lastPathComponent)) landing=\(model.landing.count) " +
        "tucked=\(model.tucked) visible=\(panel?.isVisible ?? false) frame=\(panel.map { NSStringFromRect($0.frame) } ?? "-")"
    }

    // MARK: Actions

    func open(_ url: URL) { NSWorkspace.shared.open(url) }

    func reveal(_ url: URL) { NSWorkspace.shared.activateFileViewerSelecting([url]) }

    func copy(_ url: URL) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        var objects: [NSPasteboardWriting] = [url as NSURL]
        if let image = NSImage(contentsOf: url), PortalService.Kind.of(url: url) == .image { objects.insert(image, at: 0) }
        pasteboard.writeObjects(objects)
    }
}

// MARK: - View

private struct PortalShelfView: View {
    let model: PortalShelfModel
    let controller: PortalShelfController

    var body: some View {
        VStack(spacing: PortalShelfController.spacing) {
            ForEach(Array(model.visibleItems.enumerated()), id: \.element) { index, url in
                ShelfItemView(url: url, image: model.thumbnails[url], index: index,
                              landing: model.landing.contains(url), controller: controller)
            }
            if model.hiddenCount > 0 || model.expanded {
                Button {
                    controller.toggleExpanded()
                } label: {
                    Text(model.expanded ? "Daralt" : "+\(model.hiddenCount)")
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: PortalShelfController.thumb, height: PortalShelfController.pill)
                        .background(Capsule().fill(.black.opacity(0.6)))
                        .overlay(Capsule().strokeBorder(.white.opacity(0.3)))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(PortalShelfController.inset)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .contentShape(Rectangle())
        .onHover { controller.hoverChanged($0) }
    }
}

private struct ShelfItemView: View {
    let url: URL
    let image: NSImage?
    let index: Int
    let landing: Bool
    let controller: PortalShelfController
    @State private var hovered = false

    private var tilt: Double { [-3, 2.5, -1.5, 3, -2.5, 1.5][index % 6] }

    var body: some View {
        let size = PortalShelfController.thumb
        ZStack(alignment: .topTrailing) {
            Group {
                if let image {
                    Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
                } else {
                    Color.white.opacity(0.15)
                }
            }
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.white, lineWidth: 2))
            .shadow(color: .black.opacity(0.35), radius: 6, y: 3)

            if hovered {
                Button {
                    controller.remove(url)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 18, height: 18)
                        .background(Circle().fill(.black.opacity(0.75)))
                        .overlay(Circle().strokeBorder(.white.opacity(0.5)))
                }
                .buttonStyle(.plain)
                .offset(x: 6, y: -6)
                .help("Raftan kaldır")
            }
        }
        .rotationEffect(.degrees(hovered ? 0 : tilt))
        .scaleEffect(landing ? 0.6 : (hovered ? 1.08 : 1))
        .opacity(landing ? 0 : 1)
        .animation(.spring(response: 0.3, dampingFraction: 0.65), value: hovered)
        .onHover { hovered = $0 }
        .help(url.lastPathComponent)
        .onTapGesture(count: 2) { controller.open(url) }
        .onDrag { NSItemProvider(contentsOf: url) ?? NSItemProvider() }
        .contextMenu {
            Button("Aç") { controller.open(url) }
            Button("Finder'da Göster") { controller.reveal(url) }
            Button("Kopyala") { controller.copy(url) }
            Button("Tepsiye Ekle") { PortalService.shared?.addToTray([url]) }
            Button("AirDrop ile Gönder") { PortalService.shared?.airDrop([url]) }
            Divider()
            Button("Raftan Kaldır") { controller.remove(url) }
            Button("Rafı Temizle") { controller.clear() }
        }
    }
}
