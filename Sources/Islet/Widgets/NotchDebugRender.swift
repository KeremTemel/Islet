import AppKit
import SwiftUI

/// Development only (`islet://debug/render-notch` with IsletDebug set): draws every widget (small and
/// wide, large), the widget settings page and both calendar views to PNGs in $TMPDIR/islet-render, off screen.
@MainActor
enum NotchDebugRender {
    static func write(vm: NotchViewModel) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("islet-render", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        let kinds = WidgetKind.allCases
        let small = kinds.map { WidgetItem(kind: $0, place: .desktop, size: .small) }
        let wide = kinds.map { WidgetItem(kind: $0, place: .desktop, size: .wide) }
        let large = kinds.filter(\.canBeLarge).map { WidgetItem(kind: $0, place: .desktop, size: .large) }
        let context = WidgetContext(app: vm.app, surface: .desktop)
        let grid = VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(stride(from: 0, to: small.count, by: 4)), id: \.self) { start in
                HStack(alignment: .top, spacing: 10) {
                    ForEach(small[start..<min(small.count, start + 4)]) { WidgetTile(item: $0, context: context) }
                }
            }
            ForEach(Array(stride(from: 0, to: wide.count, by: 2)), id: \.self) { start in
                HStack(alignment: .top, spacing: 10) {
                    ForEach(wide[start..<min(wide.count, start + 2)]) { WidgetTile(item: $0, context: context) }
                }
            }
            ForEach(Array(stride(from: 0, to: large.count, by: 2)), id: \.self) { start in
                HStack(alignment: .top, spacing: 10) {
                    ForEach(large[start..<min(large.count, start + 2)]) { WidgetTile(item: $0, context: context) }
                }
            }
        }
        save(grid.padding(14).background(LinearGradient(colors: [Color(red: 0.2, green: 0.3, blue: 0.5), Color(red: 0.5, green: 0.3, blue: 0.4)], startPoint: .top, endPoint: .bottom)).environment(\.colorScheme, .dark), folder.appendingPathComponent("widgets.png"))

        // The Settings page, laid out in a window that's never shown.
        let page = NSHostingView(rootView: WidgetSettings(settings: vm.settings, app: vm.app).frame(width: 600, height: 1500))
        page.frame = CGRect(x: 0, y: 0, width: 600, height: 1500)
        let window = NSWindow(contentRect: page.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = page
        window.appearance = NSAppearance(named: .darkAqua)
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
            page.layoutSubtreeIfNeeded()
            if let rep = page.bitmapImageRepForCachingDisplay(in: page.bounds) {
                page.cacheDisplay(in: page.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent("widget-settings.png"))
            }
            window.close()
        }

        let weather = vm.settings.weatherEnabled ? vm.app.weather : nil
        let calendar = HStack(alignment: .top, spacing: 20) {
            CalendarCard(calendar: vm.app.calendar, weather: weather)
                .frame(width: 210, height: 172, alignment: .top)
            CalendarFullView(calendar: vm.app.calendar, weather: weather)
                .frame(width: 662, height: 172, alignment: .top)
        }
        .padding(14)
        .background(Color.black)
        .environment(\.colorScheme, .dark)
        save(calendar, folder.appendingPathComponent("calendar.png"))
    }

    private static func save(_ view: some View, _ url: URL) {
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        guard let image = renderer.nsImage, let tiff = image.tiffRepresentation,
              let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { return }
        try? png.write(to: url)
    }
}
