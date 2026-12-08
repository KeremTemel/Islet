import AppKit
import SwiftUI

/// Islet's own still wallpapers, drawn in code (so they belong to the project and can be shared with it).
/// Applying one renders it at the screen's size and sets it as the macOS desktop picture.
enum StillWallpaper: String, CaseIterable, Identifiable {
    case dunes, mountains, nightSky, pastelWaves, bauhaus, glow

    var id: String { rawValue }

    var title: String {
        switch self {
        case .dunes: "Kum tepeleri"
        case .mountains: "Dağlar"
        case .nightSky: "Gece göğü"
        case .pastelWaves: "Pastel dalgalar"
        case .bauhaus: "Bauhaus"
        case .glow: "Işıltı"
        }
    }

    /// Renders the picture at a size in pixels.
    @MainActor
    func render(pixels: CGSize) -> CGImage? {
        let renderer = ImageRenderer(content: StillWallpaperView(style: self).frame(width: pixels.width, height: pixels.height))
        renderer.scale = 1
        return renderer.cgImage
    }
}

struct StillWallpaperView: View {
    let style: StillWallpaper

    var body: some View {
        Canvas { ctx, size in
            switch style {
            case .dunes: StillPainter.dunes(&ctx, size)
            case .mountains: StillPainter.mountains(&ctx, size)
            case .nightSky: StillPainter.nightSky(&ctx, size)
            case .pastelWaves: StillPainter.pastelWaves(&ctx, size)
            case .bauhaus: StillPainter.bauhaus(&ctx, size)
            case .glow: StillPainter.glow(&ctx, size)
            }
        }
    }
}

private enum StillPainter {
    static func fill(_ ctx: inout GraphicsContext, _ size: CGSize, _ colors: [UInt32], end: CGPoint? = nil) {
        ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .linearGradient(
            Gradient(colors: colors.map { RGB($0).color }), startPoint: .zero, endPoint: end ?? CGPoint(x: 0, y: size.height)))
    }

    static func glowDisc(_ ctx: inout GraphicsContext, at center: CGPoint, radius: CGFloat, _ hex: UInt32, _ alpha: Double) {
        ctx.fill(Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)),
                 with: .radialGradient(Gradient(colors: [RGB(hex).color.opacity(alpha), RGB(hex).color.opacity(alpha * 0.3), .clear]),
                                       center: center, startRadius: 0, endRadius: radius))
    }

    /// A smooth ridge through evenly spaced heights, closed down to the bottom edge.
    static func ridge(_ heights: [CGFloat], _ size: CGSize) -> Path {
        var path = Path()
        let step = size.width / CGFloat(heights.count - 1)
        path.move(to: CGPoint(x: 0, y: size.height))
        path.addLine(to: CGPoint(x: 0, y: heights[0]))
        for i in 1..<heights.count {
            let previous = CGPoint(x: CGFloat(i - 1) * step, y: heights[i - 1])
            let point = CGPoint(x: CGFloat(i) * step, y: heights[i])
            path.addCurve(to: point, control1: CGPoint(x: previous.x + step / 2, y: previous.y),
                          control2: CGPoint(x: point.x - step / 2, y: point.y))
        }
        path.addLine(to: CGPoint(x: size.width, y: size.height))
        path.closeSubpath()
        return path
    }

    static func dunes(_ ctx: inout GraphicsContext, _ size: CGSize) {
        fill(&ctx, size, [0x2B1B4F, 0x7A2E6B, 0xC2416B, 0xF59E0B])
        let side = min(size.width, size.height)
        let sun = CGPoint(x: size.width * 0.68, y: size.height * 0.5)
        glowDisc(&ctx, at: sun, radius: side * 0.32, 0xFDBA74, 0.45)
        ctx.fill(Path(ellipseIn: CGRect(x: sun.x - side * 0.07, y: sun.y - side * 0.07, width: side * 0.14, height: side * 0.14)),
                 with: .color(RGB(0xFFEDD5).color))
        var random = WallpaperRandom(21)
        let layers: [(UInt32, UInt32)] = [(0xC2410C, 0x9A3412), (0xB45309, 0x7C2D12), (0x92400E, 0x5C1D0A), (0x6B2A0B, 0x3B1205), (0x3B1205, 0x1C0A04)]
        for (i, colors) in layers.enumerated() {
            let base = size.height * (0.58 + 0.085 * CGFloat(i))
            let heights = (0..<7).map { _ in base + size.height * CGFloat(random.next(-0.06...0.05)) }
            ctx.fill(ridge(heights, size), with: .linearGradient(
                Gradient(colors: [RGB(colors.0).color, RGB(colors.1).color]),
                startPoint: CGPoint(x: 0, y: base - size.height * 0.06), endPoint: CGPoint(x: 0, y: size.height)))
        }
    }

    static func mountains(_ ctx: inout GraphicsContext, _ size: CGSize) {
        fill(&ctx, size, [0x0B1026, 0x1E3A8A, 0x7C3AED, 0xF0ABFC])
        let side = min(size.width, size.height)
        let moon = CGPoint(x: size.width * 0.78, y: size.height * 0.2)
        glowDisc(&ctx, at: moon, radius: side * 0.18, 0xE0E7FF, 0.35)
        ctx.fill(Path(ellipseIn: CGRect(x: moon.x - side * 0.035, y: moon.y - side * 0.035, width: side * 0.07, height: side * 0.07)),
                 with: .color(RGB(0xF8FAFC).color))
        var random = WallpaperRandom(5)
        let layers: [UInt32] = [0x6D5BD0, 0x4C3FA8, 0x33297A, 0x1E1A52, 0x0B1026]
        for (i, hex) in layers.enumerated() {
            // Jagged ridges: midpoint displacement, calmer for the far ones.
            var points: [CGFloat] = [random.next(0.2...0.7), random.next(0.5...1.0), random.next(0.2...0.7)]
            var spread = 0.5 - 0.05 * Double(i)
            for _ in 0..<6 {
                var next: [CGFloat] = []
                for j in 0..<(points.count - 1) {
                    next.append(points[j])
                    next.append((points[j] + points[j + 1]) / 2 + CGFloat(random.next(-spread...spread)))
                }
                next.append(points[points.count - 1])
                points = next
                spread *= 0.55
            }
            let base = size.height * (0.5 + 0.09 * CGFloat(i))
            var path = Path()
            path.move(to: CGPoint(x: 0, y: size.height))
            for (j, value) in points.enumerated() {
                let x = size.width * CGFloat(j) / CGFloat(points.count - 1)
                path.addLine(to: CGPoint(x: x, y: base - size.height * 0.3 * value))
            }
            path.addLine(to: CGPoint(x: size.width, y: size.height))
            path.closeSubpath()
            ctx.fill(path, with: .color(RGB(hex).color))
        }
    }

    static func nightSky(_ ctx: inout GraphicsContext, _ size: CGSize) {
        fill(&ctx, size, [0x020617, 0x0F172A, 0x1E1B4B], end: CGPoint(x: size.width * 0.4, y: size.height))
        var random = WallpaperRandom(42)
        let side = min(size.width, size.height)
        // The galaxy: soft clouds and denser stars along a diagonal.
        for _ in 0..<14 {
            let k = random.next()
            let center = CGPoint(x: size.width * k, y: size.height * (0.85 - 0.7 * k) + CGFloat(random.next(-0.05...0.05)) * size.height)
            glowDisc(&ctx, at: center, radius: side * CGFloat(random.next(0.1...0.22)), random.next() < 0.5 ? 0x818CF8 : 0xC084FC, 0.12)
        }
        let scale = size.width / 1440
        for i in 0..<900 {
            let band = i % 3 == 0
            let k = random.next()
            let x = size.width * k
            let y = band ? size.height * (0.85 - 0.7 * k) + CGFloat(random.next(-0.09...0.09)) * size.height : size.height * random.next()
            let bright = random.next()
            let radius = (0.4 + 1.6 * bright * bright * bright) * scale
            ctx.fill(Path(ellipseIn: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)),
                     with: .color(.white.opacity(0.3 + 0.7 * bright)))
            if bright > 0.97 { glowDisc(&ctx, at: CGPoint(x: x, y: y), radius: radius * 6, 0xBFDBFE, 0.35) }
        }
        // Low hills in front.
        let heights = (0..<6).map { _ in size.height * CGFloat(random.next(0.86...0.93)) }
        ctx.fill(ridge(heights, size), with: .color(RGB(0x010409).color))
    }

    static func pastelWaves(_ ctx: inout GraphicsContext, _ size: CGSize) {
        fill(&ctx, size, [0xFFF7ED, 0xFDF2F8])
        let bands: [UInt32] = [0xFBCFE8, 0xC4B5FD, 0xA5F3FC, 0xBBF7D0, 0xFDE68A, 0xFECACA]
        for (i, hex) in bands.enumerated() {
            let base = size.height * (0.18 + 0.14 * CGFloat(i))
            var path = Path()
            path.move(to: CGPoint(x: 0, y: size.height))
            let step = size.width / 120
            var x: CGFloat = 0
            while x <= size.width + step {
                let phase = Double(x / size.width) * 2 * .pi
                let y = base + size.height * 0.04 * CGFloat(sin(phase * 1.3 + Double(i) * 0.9))
                    + size.height * 0.015 * CGFloat(sin(phase * 3.1 + Double(i) * 2.1))
                path.addLine(to: CGPoint(x: x, y: y))
                x += step
            }
            path.addLine(to: CGPoint(x: size.width, y: size.height))
            path.closeSubpath()
            let color = RGB(hex)
            ctx.fill(path, with: .linearGradient(Gradient(colors: [color.color, color.mixed(with: RGB(0xFFFFFF), 0.35).color]),
                                                 startPoint: CGPoint(x: 0, y: base), endPoint: CGPoint(x: size.width, y: size.height)))
        }
    }

    static func bauhaus(_ ctx: inout GraphicsContext, _ size: CGSize) {
        ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(RGB(0xF4EFE6).color))
        let unit = min(size.width, size.height) / 6
        let origin = CGPoint(x: (size.width - unit * 9) / 2, y: (size.height - unit * 6) / 2)
        func cell(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat = 1, _ h: CGFloat = 1) -> CGRect {
            CGRect(x: origin.x + x * unit, y: origin.y + y * unit, width: w * unit, height: h * unit)
        }
        func quarter(_ rect: CGRect, corner: Int, _ hex: UInt32) {
            let centers = [CGPoint(x: rect.minX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.minY),
                           CGPoint(x: rect.maxX, y: rect.maxY), CGPoint(x: rect.minX, y: rect.maxY)]
            let start = Angle.degrees(Double(corner) * 90)
            var path = Path()
            path.move(to: centers[corner])
            path.addArc(center: centers[corner], radius: rect.width, startAngle: start, endAngle: start + .degrees(90), clockwise: false)
            path.closeSubpath()
            ctx.fill(path, with: .color(RGB(hex).color))
        }
        let red: UInt32 = 0xE4572E, blue: UInt32 = 0x2E86AB, yellow: UInt32 = 0xF2C14E, ink: UInt32 = 0x1B1B1E, sage: UInt32 = 0x9BB29A
        ctx.fill(Path(cell(0, 0, 3, 6)), with: .color(RGB(0xE9E1D3).color))
        ctx.fill(Path(ellipseIn: cell(0.2, 0.6, 2.6, 2.6)), with: .color(RGB(red).color))
        ctx.fill(Path(cell(0, 3.6, 3, 0.25)), with: .color(RGB(ink).color))
        quarter(cell(0, 4, 2, 2), corner: 0, blue)
        ctx.fill(Path(cell(3, 0, 3, 3)), with: .color(RGB(blue).color))
        ctx.fill(Path(ellipseIn: cell(3.75, 0.75, 1.5, 1.5)), with: .color(RGB(0xF4EFE6).color))
        quarter(cell(3, 3, 3, 3), corner: 1, yellow)
        ctx.fill(Path(cell(6, 0, 3, 2)), with: .color(RGB(sage).color))
        ctx.fill(Path(ellipseIn: cell(6.4, 2.6, 1.2, 1.2)), with: .color(RGB(ink).color))
        ctx.fill(Path(ellipseIn: cell(7.6, 2.6, 1.2, 1.2)), with: .color(RGB(red).color))
        quarter(cell(6, 4, 2, 2), corner: 3, red)
        ctx.fill(Path(cell(8, 4, 1, 2)), with: .color(RGB(yellow).color))
    }

    static func glow(_ ctx: inout GraphicsContext, _ size: CGSize) {
        ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(RGB(0x07070C).color))
        ctx.blendMode = .screen
        let side = min(size.width, size.height)
        let lights: [(CGFloat, CGFloat, CGFloat, UInt32)] = [
            (0.25, 0.3, 0.55, 0x7C3AED), (0.72, 0.28, 0.5, 0x2563EB), (0.55, 0.75, 0.6, 0xDB2777), (0.9, 0.85, 0.4, 0xF59E0B),
        ]
        for (x, y, r, hex) in lights {
            glowDisc(&ctx, at: CGPoint(x: size.width * x, y: size.height * y), radius: side * r, hex, 0.7)
        }
    }
}

/// Every built-in wallpaper on one sheet, with English names (islet://debug/wallpaper-previews, IsletDebug
/// only): for the README and for checking the drawings without changing the desktop.
struct WallpaperGallerySheet: View {
    let stills: Bool

    private static let names: [String: String] = [
        "aurora": "Aurora", "ocean": "Ocean", "sunset": "Sunset", "nebula": "Nebula", "forest": "Forest", "lava": "Lava",
        "candy": "Candy", "midnight": "Midnight", "mint": "Mint", "peach": "Peach", "waves": "Waves", "stars": "Stars",
        "orbs": "Orbs", "dunes": "Dunes", "mountains": "Mountains", "nightSky": "Night Sky", "pastelWaves": "Pastel Waves",
        "bauhaus": "Bauhaus", "glow": "Glow",
    ]

    var body: some View {
        let tiles: [(String, AnyView)] = stills
            ? StillWallpaper.allCases.map { ($0.rawValue, AnyView(StillWallpaperView(style: $0))) }
            : WallpaperSource.builtIn.map { ($0.rawValue, AnyView(GradientWallpaperView(style: $0, isPaused: true))) }
        let perRow = stills ? 3 : 5
        let rows = stride(from: 0, to: tiles.count, by: perRow).map { Array(tiles[$0..<min($0 + perRow, tiles.count)]) }
        VStack(alignment: .leading, spacing: 22) {
            ForEach(rows.indices, id: \.self) { r in
                HStack(alignment: .top, spacing: 18) {
                    ForEach(rows[r], id: \.0) { tile in
                        VStack(spacing: 8) {
                            tile.1
                                .frame(width: 288, height: 180)
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            Text(Self.names[tile.0] ?? tile.0)
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(.white.opacity(0.85))
                        }
                    }
                }
            }
        }
        .padding(28)
        .background(Color(red: 0.09, green: 0.09, blue: 0.11))
    }

    @MainActor
    static func write(to folder: URL) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for stills in [true, false] {
            let renderer = ImageRenderer(content: WallpaperGallerySheet(stills: stills))
            renderer.scale = 2
            guard let image = renderer.cgImage,
                  let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { continue }
            try? png.write(to: folder.appendingPathComponent(stills ? "wallpapers-still.png" : "wallpapers-live.png"))
        }
    }
}
