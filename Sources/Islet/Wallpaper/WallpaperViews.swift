import AppKit
import AVFoundation
import Observation
import SwiftUI

/// Hosts an `AVPlayerLayer`; several of these can share one player (desktop + lock screen).
final class PlayerHostView: NSView {
    let playerLayer = AVPlayerLayer()

    init(player: AVPlayer) {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        playerLayer.player = player
        playerLayer.videoGravity = .resizeAspectFill
        playerLayer.frame = bounds
        playerLayer.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        layer?.addSublayer(playerLayer)
    }

    required init?(coder: NSCoder) { fatalError() }
}

struct PlayerLayerView: NSViewRepresentable {
    let player: AVPlayer
    func makeNSView(context: Context) -> PlayerHostView { PlayerHostView(player: player) }
    func updateNSView(_ view: PlayerHostView, context: Context) {
        if view.playerLayer.player !== player { view.playerLayer.player = player }
    }
}

/// Shared play/pause flag for the animated gradients on the desktop.
@MainActor
@Observable
final class WallpaperPlayback {
    var isPaused = false
}

/// Islet's built-in live wallpapers (no video file needed): slowly drifting mesh gradients and three drawn
/// scenes. All of it is drawn here, so it can be shared freely with the app.
struct GradientWallpaperView: View {
    let style: WallpaperSource
    var isPaused: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: style.isScene ? 1 / 24 : 1 / 30, paused: isPaused)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            switch style {
            case .waves: WavesScene(t: t).drawingGroup()
            case .stars: StarsScene(t: t).drawingGroup()
            case .orbs: OrbsScene(t: t).drawingGroup()
            default:
                MeshGradient(width: 3, height: 3, points: Self.points(t * 0.12), colors: Self.colors(style))
                    .ignoresSafeArea()
            }
        }
        .background(Color.black)
    }

    private static func points(_ t: Double) -> [SIMD2<Float>] {
        func f(_ v: Double) -> Float { Float(v) }
        return [
            [0, 0], [f(0.5 + 0.22 * sin(t * 1.1)), 0], [1, 0],
            [0, f(0.5 + 0.2 * cos(t * 0.9))],
            [f(0.5 + 0.18 * sin(t * 1.3 + 1)), f(0.5 + 0.18 * cos(t * 1.7))],
            [1, f(0.5 + 0.2 * sin(t * 0.8 + 2))],
            [0, 1], [f(0.5 + 0.22 * cos(t * 1.2 + 3)), 1], [1, 1],
        ]
    }

    static func colors(_ style: WallpaperSource) -> [Color] {
        let hexes: [UInt32] = switch style {
        case .aurora, .video, .waves, .stars, .orbs:
            [0x04111F, 0x0B3B4F, 0x06192B, 0x0E6B5C, 0x34D399, 0x4C1D95, 0x020617, 0x1E3A8A, 0x0F172A]
        case .ocean:
            [0x021B3A, 0x0A4D8C, 0x03254C, 0x0E7490, 0x22D3EE, 0x1D4ED8, 0x011627, 0x0369A1, 0x082F49]
        case .sunset:
            [0x3B0764, 0xBE185D, 0x7C2D12, 0xDB2777, 0xFB923C, 0xF43F5E, 0x1E1B4B, 0x9D174D, 0xEA580C]
        case .nebula:
            [0x0B0420, 0x3B0764, 0x111827, 0x6D28D9, 0xC026D3, 0x1E40AF, 0x030712, 0x4C1D95, 0x0F172A]
        case .forest:
            [0x04140C, 0x0B3D2E, 0x052016, 0x14532D, 0x4ADE80, 0x065F46, 0x020D08, 0x166534, 0x0A2A1C]
        case .lava:
            [0x1A0505, 0x7F1D1D, 0x2A0A04, 0xB91C1C, 0xF97316, 0x9A3412, 0x0F0303, 0xDC2626, 0x431407]
        case .candy:
            [0xFBCFE8, 0xF0ABFC, 0xC4B5FD, 0xF9A8D4, 0xFDE68A, 0xA5B4FC, 0xE9D5FF, 0xFBCFE8, 0x93C5FD]
        case .midnight:
            [0x01030A, 0x0B1437, 0x020617, 0x1E1B4B, 0x3730A3, 0x0F172A, 0x000000, 0x172554, 0x020617]
        case .mint:
            [0xCCFBF1, 0x99F6E4, 0xD9F99D, 0x5EEAD4, 0xF0FDF4, 0x86EFAC, 0xA7F3D0, 0x67E8F9, 0xBBF7D0]
        case .peach:
            [0xFFE4E6, 0xFECACA, 0xFED7AA, 0xFDA4AF, 0xFFF7ED, 0xFDBA74, 0xFBCFE8, 0xFCA5A5, 0xFDE68A]
        }
        return hexes.map { RGB($0).color }
    }
}

extension WallpaperSource {
    /// Drawn scenes rather than a mesh gradient (they run a little slower: the motion is slow anyway).
    var isScene: Bool { self == .waves || self == .stars || self == .orbs }
}

/// A colour as three numbers, so two can be mixed.
struct RGB {
    var r, g, b: Double
    init(_ hex: UInt32) {
        r = Double((hex >> 16) & 0xFF) / 255
        g = Double((hex >> 8) & 0xFF) / 255
        b = Double(hex & 0xFF) / 255
    }
    init(r: Double, g: Double, b: Double) { self.r = r; self.g = g; self.b = b }
    var color: Color { Color(red: r, green: g, blue: b) }
    func mixed(with other: RGB, _ k: Double) -> RGB {
        RGB(r: r + (other.r - r) * k, g: g + (other.g - g) * k, b: b + (other.b - b) * k)
    }
}

/// The same "random" numbers every time for the same seed (SplitMix64), so drawings don't jump around.
struct WallpaperRandom {
    private var state: UInt64
    init(_ seed: UInt64) { state = seed }
    mutating func next() -> Double {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        z ^= z >> 31
        return Double(z >> 11) / Double(1 << 53)
    }
    mutating func next(_ range: ClosedRange<Double>) -> Double { range.lowerBound + next() * (range.upperBound - range.lowerBound) }
}

/// Layers of sea rolling past each other under a night-blue sky.
private struct WavesScene: View {
    let t: Double
    var body: some View {
        Canvas { ctx, size in
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .linearGradient(
                Gradient(colors: [RGB(0x020B1F).color, RGB(0x0B2A4A).color, RGB(0x0F4C5C).color]),
                startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            let layers = 7
            let step = max(4, size.width / 180)
            for i in 0..<layers {
                let k = Double(i) / Double(layers - 1)
                let base = size.height * (0.40 + 0.085 * Double(i))
                let amp = size.height * (0.022 + 0.02 * k)
                let freq = (1.4 + 0.45 * Double(i % 3)) * 2 * .pi / size.width
                let speed = (0.12 + 0.06 * k) * (i % 2 == 0 ? 1 : -1)
                var path = Path()
                path.move(to: CGPoint(x: 0, y: size.height))
                var x = 0.0
                while x <= size.width + step {
                    let y = base + amp * sin(x * freq + t * speed + Double(i) * 1.7)
                        + amp * 0.4 * sin(x * freq * 2.3 - t * speed * 1.6 + Double(i))
                    path.addLine(to: CGPoint(x: x, y: y))
                    x += step
                }
                path.addLine(to: CGPoint(x: size.width, y: size.height))
                path.closeSubpath()
                let top = RGB(0x1E6FA8).mixed(with: RGB(0x5EEAD4), k)
                let bottom = RGB(0x0A1F3D).mixed(with: RGB(0x0E7490), k)
                ctx.fill(path, with: .linearGradient(
                    Gradient(colors: [top.color.opacity(0.55 + 0.4 * k), bottom.color.opacity(0.92)]),
                    startPoint: CGPoint(x: 0, y: base - amp), endPoint: CGPoint(x: 0, y: size.height)))
            }
        }
    }
}

/// A slowly drifting, twinkling starfield with a faint band of the galaxy and the odd shooting star.
private struct StarsScene: View {
    let t: Double
    var body: some View {
        Canvas { ctx, size in
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .linearGradient(
                Gradient(colors: [RGB(0x02030A).color, RGB(0x0B1026).color, RGB(0x1B1442).color]),
                startPoint: .zero, endPoint: CGPoint(x: size.width * 0.3, y: size.height)))
            var random = WallpaperRandom(7)
            // The galaxy's band: soft clouds along a diagonal.
            for _ in 0..<9 {
                let k = random.next()
                let center = CGPoint(x: size.width * k, y: size.height * (0.75 - 0.5 * k) + random.next(-60...60))
                let radius = min(size.width, size.height) * random.next(0.12...0.24)
                ctx.fill(Path(ellipseIn: CGRect(x: center.x - radius * 1.6, y: center.y - radius, width: radius * 3.2, height: radius * 2)),
                         with: .radialGradient(Gradient(colors: [RGB(0x7C6CF0).color.opacity(0.10), .clear]),
                                               center: center, startRadius: 0, endRadius: radius * 1.6))
            }
            let count = 320
            for i in 0..<count {
                let depth = random.next(0.2...1)
                let x0 = random.next() * size.width
                let y = random.next() * size.height
                let x = (x0 + t * 3 * depth).truncatingRemainder(dividingBy: size.width)
                let twinkle = 0.55 + 0.45 * sin(t * random.next(0.6...2.2) + Double(i))
                let radius = (0.5 + 1.4 * depth * depth) * (size.width / 1440)
                let tint = random.next() < 0.15 ? RGB(0xBFDBFE) : random.next() < 0.1 ? RGB(0xFDE68A) : RGB(0xFFFFFF)
                ctx.fill(Path(ellipseIn: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)),
                         with: .color(tint.color.opacity(twinkle * (0.35 + 0.65 * depth))))
            }
            // A shooting star for about a second every eleven.
            let cycle = t.truncatingRemainder(dividingBy: 11)
            if cycle < 0.9 {
                var shot = WallpaperRandom(UInt64(t / 11))
                let start = CGPoint(x: size.width * shot.next(0.2...0.8), y: size.height * shot.next(0.05...0.35))
                let travel = cycle / 0.9
                let head = CGPoint(x: start.x + size.width * 0.25 * travel, y: start.y + size.height * 0.12 * travel)
                let tail = CGPoint(x: head.x - size.width * 0.06, y: head.y - size.height * 0.03)
                var line = Path()
                line.move(to: tail)
                line.addLine(to: head)
                ctx.stroke(line, with: .linearGradient(Gradient(colors: [.clear, .white.opacity(0.9 * (1 - travel))]),
                                                       startPoint: tail, endPoint: head),
                           lineWidth: max(1.2, size.width / 900))
            }
        }
    }
}

/// Big soft lights drifting and mixing in the dark.
private struct OrbsScene: View {
    let t: Double
    var body: some View {
        Canvas { ctx, size in
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(RGB(0x07070C).color))
            ctx.blendMode = .screen
            let lights: [UInt32] = [0x7C3AED, 0xDB2777, 0x2563EB, 0x0D9488, 0xF59E0B, 0x9333EA, 0x0EA5E9]
            let side = min(size.width, size.height)
            // Each light its own unrelated speeds and starting points, so they never line up.
            var random = WallpaperRandom(11)
            let now = t.truncatingRemainder(dividingBy: 86_400)
            for hex in lights {
                let center = CGPoint(x: size.width * (0.5 + 0.4 * sin(now * random.next(0.02...0.06) + random.next(0...6.3))),
                                     y: size.height * (0.5 + 0.38 * sin(now * random.next(0.02...0.06) + random.next(0...6.3))))
                let radius = side * (0.32 + 0.12 * sin(now * random.next(0.03...0.08) + random.next(0...6.3)))
                ctx.fill(Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)),
                         with: .radialGradient(Gradient(colors: [RGB(hex).color.opacity(0.55), RGB(hex).color.opacity(0.18), .clear]),
                                               center: center, startRadius: 0, endRadius: radius))
            }
        }
    }
}

struct DesktopGradientView: View {
    let style: WallpaperSource
    let playback: WallpaperPlayback
    var body: some View {
        GradientWallpaperView(style: style, isPaused: playback.isPaused)
    }
}
