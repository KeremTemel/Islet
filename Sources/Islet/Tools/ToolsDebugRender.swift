import AppKit
import SwiftUI

/// Development only (`islet://debug/render-tools` with IsletDebug set): renders the standby faces,
/// backgrounds and the keyboard-lock card to PNGs in $TMPDIR, without showing anything on screen.
@MainActor
enum ToolsDebugRender {
    static func write(model: AppModel) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("islet-render", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var c = DateComponents()
        c.year = 2026; c.month = 11; c.day = 30; c.hour = 10; c.minute = 9; c.second = 30; c.nanosecond = 300_000_000
        let date = Calendar.current.date(from: c) ?? Date()
        let style = StandbyStyle(ink: .white, weight: .automatic, use24h: true, seconds: true, accent: .orange)
        let size = CGSize(width: 480, height: 300)
        let unit = min(size.width / 16, size.height / 9)

        let faces = VStack(spacing: 4) {
            ForEach(0..<4, id: \.self) { row in
                HStack(spacing: 4) {
                    ForEach(0..<3, id: \.self) { col in
                        let face = StandbyFace.allCases[row * 3 + col]
                        ZStack {
                            StandbyBackgroundView(kind: StandbyBackground.allCases[(row * 3 + col) % 12], t: 40)
                            StandbyFaceView(face: face, date: face == .flip ? date.addingTimeInterval(-9.8) : date, style: style, unit: unit,
                                            info: StandbyInfo(weather: "12°", weatherSymbol: "cloud.sun.fill", battery: "%84", charging: true))
                            Text(face.title).font(.caption).foregroundStyle(.white).padding(4)
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                        }
                        .frame(width: size.width, height: size.height)
                        .clipped()
                    }
                }
            }
        }
        .background(Color.gray)
        save(faces, folder.appendingPathComponent("faces.png"))

        // App cleaner: read-only listing of what it would offer for a few apps, plus orphans.
        let apps = AppCleaner.findApps()
        var report = "apps=\(apps.count)\n"
        for name in (UserDefaults.standard.string(forKey: "IsletDebugCleanerApps") ?? "Google Chrome,Spotify,Loop").split(separator: ",") {
            guard let app = apps.first(where: { $0.name == String(name) }) else { report += "\n[\(name)] not installed\n"; continue }
            report += "\n[\(app.name)] \(app.bundleID ?? "-")\n"
            for f in AppCleaner.files(for: app) { report += "  \(f.kind.title): \(f.url.path)\n" }
        }
        report += "\nORPHANS\n"
        for f in AppCleaner.findOrphans(installed: apps) { report += "  \(f.kind.title): \(f.url.lastPathComponent)\n" }
        try? report.write(to: folder.appendingPathComponent("cleaner.txt"), atomically: true, encoding: .utf8)

        let lock = KeyLockHUD(lock: model.keyLock).frame(width: 340, height: 250).background(Color.gray)
        save(lock, folder.appendingPathComponent("keylock.png"))

        // Window placement: the ring for every direction and a preview, over a busy light and dark backdrop.
        let accent = Color(nsColor: .controlAccentColor)
        let actions: [SnapAction?] = [nil, .maximize] + SnapAction.radial.map { Optional($0) }
        let snap = VStack(spacing: 0) {
            ForEach([Color.white, Color(white: 0.12)], id: \.self) { backdrop in
                ZStack {
                    LinearGradient(colors: [backdrop, .orange.opacity(0.5), backdrop], startPoint: .leading, endPoint: .trailing)
                    VStack(spacing: 14) {
                        HStack(spacing: 8) {
                            ForEach(Array(actions.enumerated()), id: \.offset) { _, action in
                                SnapRadialMenu(action: action, accent: accent)
                            }
                        }
                        SnapPreview(corner: 9.66, border: 3.89, accent: accent).frame(width: 520, height: 150)
                    }
                    .padding(24)
                }
            }
        }
        save(snap, folder.appendingPathComponent("snap.png"))

        // Face ID badge in each phase.
        let phases: [FaceIDModel.Phase] = [.closed, .scanning, .success, .failed]
        let faceID = HStack(alignment: .top, spacing: 20) {
            ForEach(Array(phases.enumerated()), id: \.offset) { _, phase in
                let m = FaceIDModel()
                let _ = { m.phase = phase; m.notch = CGSize(width: 190, height: 32); m.showsFlanks = phase == .closed }()
                let size = FaceIDLayout.windowSize(notch: m.notch)
                FaceIDPanelView(model: m, settled: true).frame(width: size.width, height: size.height, alignment: .top)
            }
        }
        .padding(20)
        .background(LinearGradient(colors: [.blue.opacity(0.6), .purple.opacity(0.6)], startPoint: .top, endPoint: .bottom))
        save(faceID, folder.appendingPathComponent("faceid.png"))

        // Rug patterns, and the rug on the desktop: lying flat and halfway unrolled.
        let rugs = HStack(spacing: 16) {
            ForEach(RugPattern.allCases) { pattern in
                if let cg = RugArt.image(pattern, size: CGSize(width: 220, height: 142), scale: 2) {
                    Image(decorative: cg, scale: 2)
                }
            }
        }
        .padding(20)
        .background(Color(white: 0.85))
        save(rugs, folder.appendingPathComponent("rugs.png"), scale: 2)
        if let art = RugArt.image(.persian, size: CGSize(width: 420, height: 271), scale: 2) {
            for (name, ago) in [("rug-view", 5.0), ("rug-unroll", RugView.unrollLength * 0.3)] {
                let state = RugState()
                state.art = art
                state.rugSize = CGSize(width: 420, height: 271)
                if ago < 2 { state.unrollStart = Date().addingTimeInterval(-ago) }
                let view = RugView(state: state)
                    .frame(width: 420 + DesktopRug.margin * 2, height: 271 + DesktopRug.margin * 2)
                    .background(LinearGradient(colors: [Color(red: 0.32, green: 0.45, blue: 0.62), Color(red: 0.55, green: 0.42, blue: 0.55)],
                                               startPoint: .topLeading, endPoint: .bottomTrailing))
                save(view, folder.appendingPathComponent("\(name).png"), scale: 2)
            }
        }
    }

    private static func save(_ view: some View, _ url: URL, scale: CGFloat = 1) {
        let renderer = ImageRenderer(content: view)
        renderer.scale = scale
        guard let image = renderer.nsImage, let tiff = image.tiffRepresentation,
              let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { return }
        try? png.write(to: url)
    }
}
