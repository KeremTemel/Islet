import AppKit
import SwiftUI

/// One frame of a standby background. `t` is seconds already scaled by the speed setting.
struct StandbyBackgroundView: View {
    let kind: StandbyBackground
    let t: Double
    var wallpaper: NSImage?

    var body: some View {
        switch kind {
        case .mesh: mesh
        case .wallpaper: wallpaperView
        case .black: Color.black
        default:
            Canvas(rendersAsynchronously: false) { context, size in
                draw(&context, size)
            }
        }
    }

    private func draw(_ c: inout GraphicsContext, _ size: CGSize) {
        switch kind {
        case .aurora: aurora(&c, size)
        case .sunset: sunset(&c, size)
        case .ocean: ocean(&c, size)
        case .stars: stars(&c, size)
        case .lava: lava(&c, size)
        case .grid: grid(&c, size)
        case .rain: rain(&c, size)
        case .snow: snow(&c, size)
        case .bokeh: bokeh(&c, size)
        default: c.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.black))
        }
    }

    private func fill(_ c: inout GraphicsContext, _ size: CGSize, _ colors: [Color]) {
        c.fill(Path(CGRect(origin: .zero, size: size)),
               with: .linearGradient(Gradient(colors: colors), startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
    }

    private func glow(_ c: inout GraphicsContext, at p: CGPoint, radius r: CGFloat, _ color: Color) {
        let rect = CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)
        c.fill(Path(ellipseIn: rect), with: .radialGradient(Gradient(colors: [color, color.opacity(0)]),
                                                             center: p, startRadius: 0, endRadius: r))
    }

    // MARK: Kinds

    private func aurora(_ c: inout GraphicsContext, _ s: CGSize) {
        fill(&c, s, [Color(red: 0.02, green: 0.03, blue: 0.09), Color(red: 0.03, green: 0.07, blue: 0.14)])
        c.blendMode = .plusLighter
        let ribbons: [(Color, Double, Double)] = [
            (Color(red: 0.1, green: 0.95, blue: 0.6), 0.0, 0.07), (Color(red: 0.2, green: 0.6, blue: 1), 2.1, 0.05),
            (Color(red: 0.65, green: 0.3, blue: 1), 4.2, 0.06), (Color(red: 0.1, green: 0.85, blue: 0.85), 5.3, 0.045),
        ]
        for (color, phase, speed) in ribbons {
            for k in 0..<9 {
                let u = Double(k) / 8
                let x = s.width * (u * 1.2 - 0.1)
                let y = s.height * (0.32 + 0.14 * sin(u * 5 + t * speed * 6 + phase) + 0.06 * sin(t * speed * 3 + u * 11))
                glow(&c, at: CGPoint(x: x, y: y), radius: s.height * (0.2 + 0.06 * sin(t * 0.4 + u * 7 + phase)), color.opacity(0.16))
            }
        }
        c.blendMode = .normal
        stars(&c, s, count: 80, base: false)
    }

    private func sunset(_ c: inout GraphicsContext, _ s: CGSize) {
        let k = (sin(t * 0.05) + 1) / 2
        let top = Color(red: 0.16 + 0.1 * k, green: 0.08, blue: 0.32 - 0.08 * k)
        let mid = Color(red: 0.95, green: 0.38 + 0.12 * k, blue: 0.32)
        let low = Color(red: 1, green: 0.72 + 0.1 * k, blue: 0.42)
        fill(&c, s, [top, mid, low])
        let sun = CGPoint(x: s.width * (0.5 + 0.06 * sin(t * 0.03)), y: s.height * (0.78 - 0.08 * k))
        glow(&c, at: sun, radius: s.height * 0.55, Color(red: 1, green: 0.85, blue: 0.55).opacity(0.55))
        c.fill(Path(ellipseIn: CGRect(x: sun.x - s.height * 0.12, y: sun.y - s.height * 0.12, width: s.height * 0.24, height: s.height * 0.24)),
               with: .color(Color(red: 1, green: 0.93, blue: 0.75).opacity(0.85)))
        // Low drifting clouds.
        for i in 0..<6 {
            let speed = 6 + StandbyNoise.value(i, 3) * 10
            let w = s.width * (0.3 + StandbyNoise.value(i, 4) * 0.3)
            let x = (StandbyNoise.value(i, 5) * (s.width + w) + t * speed).truncatingRemainder(dividingBy: s.width + w) - w
            let y = s.height * (0.55 + StandbyNoise.value(i, 6) * 0.3)
            c.fill(Path(ellipseIn: CGRect(x: x, y: y, width: w, height: s.height * 0.05)),
                   with: .color(Color(red: 0.55, green: 0.2, blue: 0.35).opacity(0.28)))
        }
    }

    private func ocean(_ c: inout GraphicsContext, _ s: CGSize) {
        fill(&c, s, [Color(red: 0.02, green: 0.1, blue: 0.22), Color(red: 0.0, green: 0.25, blue: 0.42), Color(red: 0.0, green: 0.12, blue: 0.24)])
        glow(&c, at: CGPoint(x: s.width * 0.7, y: s.height * 0.12), radius: s.height * 0.6, Color(red: 0.4, green: 0.8, blue: 1).opacity(0.18))
        for layer in 0..<6 {
            let l = Double(layer)
            let base = s.height * (0.45 + l * 0.1)
            let amp = s.height * (0.018 + l * 0.006)
            var path = Path()
            path.move(to: CGPoint(x: 0, y: s.height))
            var x: CGFloat = 0
            while x <= s.width + 8 {
                let u = Double(x / s.width)
                let y = base + amp * sin(u * (6 + l) * .pi + t * (0.5 + l * 0.15) + l * 1.7) + amp * 0.5 * sin(u * 17 + t * 0.9 + l)
                path.addLine(to: CGPoint(x: x, y: y))
                x += 8
            }
            path.addLine(to: CGPoint(x: s.width, y: s.height))
            path.closeSubpath()
            c.fill(path, with: .color(Color(red: 0.05 + l * 0.02, green: 0.35 + l * 0.05, blue: 0.55 + l * 0.04).opacity(0.22 + l * 0.08)))
        }
    }

    private func stars(_ c: inout GraphicsContext, _ s: CGSize) {
        stars(&c, s, count: 260, base: true)
    }

    private func stars(_ c: inout GraphicsContext, _ s: CGSize, count: Int, base: Bool) {
        if base { fill(&c, s, [Color(red: 0.0, green: 0.0, blue: 0.03), Color(red: 0.05, green: 0.04, blue: 0.16)]) }
        for i in 0..<count {
            let x = StandbyNoise.value(i, 11) * s.width
            let y = StandbyNoise.value(i, 12) * s.height * (base ? 1 : 0.7)
            let r = 0.5 + StandbyNoise.value(i, 13) * 1.6
            let twinkle = 0.45 + 0.55 * (0.5 + 0.5 * sin(t * (0.6 + StandbyNoise.value(i, 14) * 2.2) + StandbyNoise.value(i, 15) * 6.28))
            c.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)), with: .color(.white.opacity(twinkle * (base ? 0.9 : 0.5))))
        }
        guard base else { return }
        // A shooting star every few seconds.
        let period = 7.0
        let n = Int(t / period)
        let p = (t - Double(n) * period) / 1.1
        if p < 1 {
            let start = CGPoint(x: s.width * (0.2 + StandbyNoise.value(n, 21) * 0.6), y: s.height * StandbyNoise.value(n, 22) * 0.35)
            let head = CGPoint(x: start.x + s.width * 0.25 * p, y: start.y + s.height * 0.12 * p)
            let tail = CGPoint(x: head.x - s.width * 0.06, y: head.y - s.height * 0.03)
            var line = Path()
            line.move(to: tail)
            line.addLine(to: head)
            c.stroke(line, with: .linearGradient(Gradient(colors: [.white.opacity(0), .white.opacity(0.9 * (1 - p))]), startPoint: tail, endPoint: head),
                     lineWidth: 1.6)
        }
    }

    private func lava(_ c: inout GraphicsContext, _ s: CGSize) {
        fill(&c, s, [Color(red: 0.12, green: 0.02, blue: 0.14), Color(red: 0.22, green: 0.03, blue: 0.12)])
        c.blendMode = .plusLighter
        for i in 0..<9 {
            let speed = 0.03 + StandbyNoise.value(i, 31) * 0.05
            let phase = StandbyNoise.value(i, 32) * 6.28
            let x = s.width * (0.15 + 0.7 * StandbyNoise.value(i, 33) + 0.05 * sin(t * speed * 3 + phase))
            let y = s.height * (0.5 + 0.42 * sin(t * speed * 2 + phase))
            let r = s.height * (0.16 + 0.12 * StandbyNoise.value(i, 34))
            let color = i % 3 == 0 ? Color(red: 1, green: 0.45, blue: 0.1) : (i % 3 == 1 ? Color(red: 1, green: 0.2, blue: 0.45) : Color(red: 1, green: 0.7, blue: 0.2))
            glow(&c, at: CGPoint(x: x, y: y), radius: r, color.opacity(0.5))
            glow(&c, at: CGPoint(x: x, y: y), radius: r * 0.45, color.opacity(0.45))
        }
        c.blendMode = .normal
    }

    private func grid(_ c: inout GraphicsContext, _ s: CGSize) {
        let horizon = s.height * 0.58
        c.fill(Path(CGRect(x: 0, y: 0, width: s.width, height: horizon)), with: .linearGradient(
            Gradient(colors: [Color(red: 0.05, green: 0.0, blue: 0.12), Color(red: 0.35, green: 0.04, blue: 0.4)]),
            startPoint: .zero, endPoint: CGPoint(x: 0, y: horizon)))
        c.fill(Path(CGRect(x: 0, y: horizon, width: s.width, height: s.height - horizon)), with: .color(Color(red: 0.03, green: 0.0, blue: 0.07)))
        // Striped sun.
        let r = s.height * 0.2
        let sun = CGRect(x: s.width / 2 - r, y: horizon - r * 1.3, width: r * 2, height: r * 2)
        var stripes = Path(CGRect(x: sun.minX, y: sun.minY, width: sun.width, height: sun.height * 0.55))
        var band = sun.minY + sun.height * 0.55
        var gap: CGFloat = 3
        while band < horizon {
            stripes.addRect(CGRect(x: sun.minX, y: band + gap, width: sun.width, height: 10))
            band += 10 + gap
            gap += 2
        }
        c.drawLayer { layer in
            layer.clip(to: Path(ellipseIn: sun))
            layer.fill(stripes, with: .linearGradient(Gradient(colors: [Color(red: 1, green: 0.85, blue: 0.3), Color(red: 1, green: 0.2, blue: 0.55)]),
                                                     startPoint: CGPoint(x: 0, y: sun.minY), endPoint: CGPoint(x: 0, y: horizon)))
        }
        // Floor grid rushing towards the viewer.
        let lineColor = Color(red: 1, green: 0.25, blue: 0.85)
        let depth = s.height - horizon
        let scroll = (t * 0.35).truncatingRemainder(dividingBy: 1)
        for i in 0..<14 {
            let z = (Double(i) + scroll) / 14
            let y = horizon + depth * CGFloat(z * z)
            var line = Path()
            line.move(to: CGPoint(x: 0, y: y))
            line.addLine(to: CGPoint(x: s.width, y: y))
            c.stroke(line, with: .color(lineColor.opacity(0.25 + 0.6 * z)), lineWidth: 1 + CGFloat(z) * 1.5)
        }
        for i in -12...12 {
            var line = Path()
            line.move(to: CGPoint(x: s.width / 2 + CGFloat(i) * s.width * 0.012, y: horizon))
            line.addLine(to: CGPoint(x: s.width / 2 + CGFloat(i) * s.width * 0.16, y: s.height))
            c.stroke(line, with: .color(lineColor.opacity(0.55)), lineWidth: 1.2)
        }
        glow(&c, at: CGPoint(x: s.width / 2, y: horizon), radius: s.width * 0.5, Color(red: 1, green: 0.3, blue: 0.8).opacity(0.18))
    }

    private func rain(_ c: inout GraphicsContext, _ s: CGSize) {
        fill(&c, s, [Color(red: 0.06, green: 0.09, blue: 0.13), Color(red: 0.1, green: 0.14, blue: 0.2)])
        glow(&c, at: CGPoint(x: s.width * 0.25, y: s.height * 0.8), radius: s.height * 0.5, Color(red: 1, green: 0.7, blue: 0.4).opacity(0.1))
        for i in 0..<320 {
            let speed = 0.55 + StandbyNoise.value(i, 41) * 0.6
            let x0 = StandbyNoise.value(i, 42) * (s.width + 200)
            let p = (StandbyNoise.value(i, 43) + t * speed).truncatingRemainder(dividingBy: 1)
            let y = CGFloat(p) * (s.height + 60) - 30
            let x = x0 - CGFloat(p) * 120
            let len = 14 + StandbyNoise.value(i, 44) * 22
            var line = Path()
            line.move(to: CGPoint(x: x, y: y))
            line.addLine(to: CGPoint(x: x - len * 0.18, y: y + len))
            c.stroke(line, with: .color(Color(red: 0.7, green: 0.8, blue: 0.95).opacity(0.18 + StandbyNoise.value(i, 45) * 0.25)), lineWidth: 1)
        }
    }

    private func snow(_ c: inout GraphicsContext, _ s: CGSize) {
        fill(&c, s, [Color(red: 0.04, green: 0.07, blue: 0.16), Color(red: 0.14, green: 0.2, blue: 0.32)])
        for i in 0..<260 {
            let depth = StandbyNoise.value(i, 51)
            let speed = 0.04 + depth * 0.08
            let p = (StandbyNoise.value(i, 52) + t * speed).truncatingRemainder(dividingBy: 1)
            let y = CGFloat(p) * (s.height + 20) - 10
            let x = StandbyNoise.value(i, 53) * s.width + 18 * sin(t * (0.4 + depth) + Double(i))
            let r = 1 + depth * 3
            c.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)), with: .color(.white.opacity(0.35 + depth * 0.55)))
        }
    }

    private func bokeh(_ c: inout GraphicsContext, _ s: CGSize) {
        fill(&c, s, [Color(red: 0.08, green: 0.04, blue: 0.06), Color(red: 0.14, green: 0.07, blue: 0.1)])
        c.blendMode = .plusLighter
        let palette = [Color(red: 1, green: 0.7, blue: 0.3), Color(red: 1, green: 0.4, blue: 0.5), Color(red: 0.4, green: 0.8, blue: 0.9), Color(red: 1, green: 0.85, blue: 0.6)]
        for i in 0..<46 {
            let r = s.height * (0.03 + StandbyNoise.value(i, 61) * 0.09)
            let x = (StandbyNoise.value(i, 62) * s.width + t * (4 + StandbyNoise.value(i, 63) * 10)).truncatingRemainder(dividingBy: s.width + r * 2) - r
            let y = StandbyNoise.value(i, 64) * s.height + 20 * sin(t * 0.2 + Double(i))
            let color = palette[i % palette.count]
            let alpha = 0.1 + 0.12 * (0.5 + 0.5 * sin(t * 0.5 + Double(i)))
            c.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)),
                   with: .radialGradient(Gradient(colors: [color.opacity(alpha), color.opacity(alpha * 0.8), color.opacity(0)]),
                                         center: CGPoint(x: x, y: y), startRadius: 0, endRadius: r))
        }
        c.blendMode = .normal
    }

    // MARK: Views

    private var mesh: some View {
        let a = Float(sin(t * 0.21)) * 0.18, b = Float(cos(t * 0.17)) * 0.18
        let hue = t * 0.01
        func color(_ offset: Double, _ brightness: Double = 0.85) -> Color {
            Color(hue: (hue + offset).truncatingRemainder(dividingBy: 1), saturation: 0.75, brightness: brightness)
        }
        return MeshGradient(width: 3, height: 3, points: [
            [0, 0], [0.5, 0], [1, 0],
            [0, 0.5], [0.5 + a, 0.5 + b], [1, 0.5],
            [0, 1], [0.5, 1], [1, 1],
        ], colors: [
            color(0, 0.45), color(0.08, 0.6), color(0.16, 0.45),
            color(0.5, 0.7), color(0.62), color(0.7, 0.7),
            color(0.3, 0.4), color(0.38, 0.55), color(0.45, 0.4),
        ])
    }

    @ViewBuilder
    private var wallpaperView: some View {
        if let wallpaper {
            GeometryReader { geo in
                Image(nsImage: wallpaper)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: geo.size.width, height: geo.size.height)
                    .scaleEffect(1.08 + 0.04 * sin(t * 0.05))
                    .blur(radius: 26)
                    .overlay(Color.black.opacity(0.35))
                    .clipped()
            }
        } else {
            Color.black
        }
    }
}
