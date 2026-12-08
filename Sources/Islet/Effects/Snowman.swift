import AppKit
import Observation
import SwiftUI

// MARK: - Look

enum SnowHat: String, Codable, CaseIterable, Identifiable {
    case none, topHat, beanie, crown, cowboy, party, earmuffs, viking, santa, elf, antlers, headphones, pirate
    var id: String { rawValue }
    var title: String {
        switch self {
        case .none: "Yok"
        case .topHat: "Silindir"
        case .beanie: "Ponponlu bere"
        case .crown: "Taç"
        case .cowboy: "Kovboy"
        case .party: "Parti"
        case .earmuffs: "Kulak peluşu"
        case .viking: "Viking"
        case .santa: "Noel Baba"
        case .elf: "Elf"
        case .antlers: "Geyik"
        case .headphones: "Kulaklık"
        case .pirate: "Korsan"
        }
    }
}

enum SnowFace: String, Codable, CaseIterable, Identifiable {
    case classic, happy, sunglasses, surprised, wink
    var id: String { rawValue }
    var title: String {
        switch self {
        case .classic: "Klasik"
        case .happy: "Mutlu"
        case .sunglasses: "Havalı"
        case .surprised: "Şaşkın"
        case .wink: "Göz kırpan"
        }
    }
}

enum SnowArms: String, Codable, CaseIterable, Identifiable {
    case sticks, waving, mittens, none
    var id: String { rawValue }
    var title: String {
        switch self {
        case .sticks: "Dal kollar"
        case .waving: "El sallıyor"
        case .mittens: "Eldivenli"
        case .none: "Kolsuz"
        }
    }
}

enum SnowScarf: String, Codable, CaseIterable, Identifiable {
    case none, red, blue, green, yellow, purple, striped
    var id: String { rawValue }
    var title: String {
        switch self {
        case .none: "Yok"
        case .red: "Kırmızı"
        case .blue: "Mavi"
        case .green: "Yeşil"
        case .yellow: "Sarı"
        case .purple: "Mor"
        case .striped: "Çizgili"
        }
    }
    var color: Color {
        switch self {
        case .none: .clear
        case .red, .striped: Color(red: 0.88, green: 0.16, blue: 0.2)
        case .blue: Color(red: 0.18, green: 0.45, blue: 0.92)
        case .green: Color(red: 0.16, green: 0.62, blue: 0.32)
        case .yellow: Color(red: 1, green: 0.78, blue: 0.15)
        case .purple: Color(red: 0.55, green: 0.3, blue: 0.85)
        }
    }
}

struct SnowmanLook: Codable, Equatable, Identifiable {
    var id = UUID()
    var hat: SnowHat = .topHat
    var face: SnowFace = .classic
    var arms: SnowArms = .sticks
    var scarf: SnowScarf = .red
    var buttons = true
    /// Where it stood on the ground last time (fraction of the main screen's width).
    var groundX: Double = 0.5

    static func random() -> SnowmanLook {
        SnowmanLook(hat: SnowHat.allCases.filter { $0 != .none }.randomElement()!,
                    face: SnowFace.allCases.randomElement()!,
                    arms: [.sticks, .waving, .mittens].randomElement()!,
                    scarf: SnowScarf.allCases.filter { $0 != .none }.randomElement()!,
                    buttons: Bool.random() || true,
                    groundX: Double.random(in: 0.15...0.85))
    }
}

// MARK: - Drawing

/// Draws a snowman in a 130×170 design space, mapping `region` of it onto the canvas.
struct SnowmanCanvas: View {
    var look: SnowmanLook
    var region = CGRect(x: 0, y: 0, width: 130, height: 170)
    var shadow = true

    var body: some View {
        Canvas { ctx, size in
            let scale = min(size.width / region.width, size.height / region.height)
            ctx.translateBy(x: (size.width - region.width * scale) / 2, y: (size.height - region.height * scale) / 2)
            ctx.scaleBy(x: scale, y: scale)
            ctx.translateBy(x: -region.minX, y: -region.minY)
            SnowmanPainter(look: look, ctx: ctx, shadow: shadow).draw()
        }
    }
}

private struct SnowmanPainter {
    let look: SnowmanLook
    var ctx: GraphicsContext
    let shadow: Bool

    private let coal = Color(white: 0.12)
    private let wood = Color(red: 0.42, green: 0.27, blue: 0.14)
    private let carrot = Color(red: 1, green: 0.5, blue: 0.1)

    func draw() {
        if shadow {
            ctx.fill(Path(ellipseIn: CGRect(x: 36, y: 160, width: 58, height: 8)), with: .color(.black.opacity(0.16)))
        }
        drawArms()
        ball(CGPoint(x: 65, y: 136), 28)
        ball(CGPoint(x: 65, y: 96), 20.5)
        if look.buttons {
            for y in [90.0, 100, 110] { dot(CGPoint(x: 65, y: y), 2.2) }
            dot(CGPoint(x: 65, y: 128), 2.4)
        }
        drawScarfWrap()
        ball(CGPoint(x: 65, y: 65), 15.5)
        drawScarfTail()
        drawFace()
        drawHat()
    }

    // MARK: Parts

    private func ball(_ c: CGPoint, _ r: CGFloat) {
        let path = Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
        ctx.fill(path, with: .radialGradient(
            Gradient(stops: [
                .init(color: .white, location: 0),
                .init(color: Color(red: 0.95, green: 0.97, blue: 1), location: 0.45),
                .init(color: Color(red: 0.76, green: 0.82, blue: 0.93), location: 1),
            ]),
            center: CGPoint(x: c.x - r * 0.38, y: c.y - r * 0.42), startRadius: 0, endRadius: r * 1.55))
        ctx.stroke(path, with: .color(Color(red: 0.6, green: 0.68, blue: 0.82).opacity(0.5)), lineWidth: 0.8)
    }

    private func dot(_ c: CGPoint, _ r: CGFloat, _ color: Color? = nil) {
        ctx.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)), with: .color(color ?? coal))
    }

    private func line(_ points: [CGPoint], _ color: Color, _ width: CGFloat) {
        var path = Path()
        path.addLines(points)
        ctx.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
    }

    private func mirror(_ p: CGPoint) -> CGPoint { CGPoint(x: 130 - p.x, y: p.y) }

    private func drawArms() {
        let mitten = look.scarf == .none ? SnowScarf.red.color : look.scarf.color
        func stickArm(from: CGPoint, to: CGPoint, twigs: [(CGPoint, CGPoint)], mittens: Bool) {
            line([from, to], wood, 2.8)
            for twig in twigs { line([twig.0, twig.1], wood, 2) }
            if mittens {
                ctx.fill(Path(ellipseIn: CGRect(x: to.x - 5, y: to.y - 4.5, width: 10, height: 9)), with: .color(mitten))
                ctx.fill(Path(ellipseIn: CGRect(x: to.x - (to.x < 65 ? 1 : 4), y: to.y - 8, width: 5, height: 5)), with: .color(mitten))
            }
        }
        switch look.arms {
        case .none:
            break
        case .sticks, .mittens:
            let mittens = look.arms == .mittens
            stickArm(from: CGPoint(x: 50, y: 97), to: CGPoint(x: 21, y: 81),
                     twigs: mittens ? [] : [(CGPoint(x: 30, y: 86), CGPoint(x: 26, y: 75)), (CGPoint(x: 26, y: 84), CGPoint(x: 17, y: 84))],
                     mittens: mittens)
            stickArm(from: mirror(CGPoint(x: 50, y: 97)), to: mirror(CGPoint(x: 21, y: 81)),
                     twigs: mittens ? [] : [(mirror(CGPoint(x: 30, y: 86)), mirror(CGPoint(x: 26, y: 75))), (mirror(CGPoint(x: 26, y: 84)), mirror(CGPoint(x: 17, y: 84)))],
                     mittens: mittens)
        case .waving:
            stickArm(from: CGPoint(x: 50, y: 100), to: CGPoint(x: 25, y: 113),
                     twigs: [(CGPoint(x: 31, y: 110), CGPoint(x: 25, y: 104))], mittens: false)
            stickArm(from: CGPoint(x: 80, y: 94), to: CGPoint(x: 104, y: 63),
                     twigs: [(CGPoint(x: 98, y: 71), CGPoint(x: 109, y: 69)), (CGPoint(x: 101, y: 67), CGPoint(x: 98, y: 58))],
                     mittens: false)
        }
    }

    private func scarfFill(_ path: Path) {
        guard look.scarf != .none else { return }
        ctx.fill(path, with: .color(look.scarf.color))
        if look.scarf == .striped {
            var layer = ctx
            layer.clip(to: path)
            for x in stride(from: 40.0, to: 95, by: 7) {
                layer.fill(Path(CGRect(x: x, y: 70, width: 3.2, height: 45)), with: .color(.white.opacity(0.92)))
            }
        }
        ctx.stroke(path, with: .color(.black.opacity(0.18)), lineWidth: 0.7)
    }

    private func drawScarfWrap() {
        scarfFill(Path(roundedRect: CGRect(x: 48.5, y: 76, width: 33, height: 9), cornerRadius: 4.5))
    }

    private func drawScarfTail() {
        guard look.scarf != .none else { return }
        var tail = Path()
        tail.move(to: CGPoint(x: 70, y: 81))
        tail.addLine(to: CGPoint(x: 78, y: 81))
        tail.addLine(to: CGPoint(x: 81, y: 105))
        tail.addLine(to: CGPoint(x: 73, y: 106))
        tail.closeSubpath()
        scarfFill(tail)
        for i in 0..<4 {
            let x = 73.5 + CGFloat(i) * 2.3
            line([CGPoint(x: x, y: 105.6), CGPoint(x: x + 0.4, y: 109)], look.scarf.color, 1.2)
        }
    }

    private func nose() {
        var path = Path()
        path.move(to: CGPoint(x: 65, y: 65))
        path.addLine(to: CGPoint(x: 79, y: 68.2))
        path.addLine(to: CGPoint(x: 65, y: 69.8))
        path.closeSubpath()
        ctx.fill(path, with: .linearGradient(Gradient(colors: [Color(red: 1, green: 0.6, blue: 0.2), carrot]),
                                             startPoint: CGPoint(x: 65, y: 65), endPoint: CGPoint(x: 65, y: 70)))
        line([CGPoint(x: 69, y: 66.5), CGPoint(x: 69.5, y: 68.4)], Color(red: 0.8, green: 0.35, blue: 0.05), 0.6)
        line([CGPoint(x: 73, y: 67.3), CGPoint(x: 73.3, y: 68.8)], Color(red: 0.8, green: 0.35, blue: 0.05), 0.6)
    }

    private func smile(depth: CGFloat = 4.5, from: CGFloat = 58.5, to: CGFloat = 71.5, y: CGFloat = 71) {
        var path = Path()
        path.move(to: CGPoint(x: from, y: y))
        path.addQuadCurve(to: CGPoint(x: to, y: y), control: CGPoint(x: (from + to) / 2, y: y + depth * 2))
        ctx.stroke(path, with: .color(coal), style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
    }

    private func closedEye(_ x: CGFloat, _ y: CGFloat) {
        var path = Path()
        path.move(to: CGPoint(x: x - 2.4, y: y + 0.8))
        path.addQuadCurve(to: CGPoint(x: x + 2.4, y: y + 0.8), control: CGPoint(x: x, y: y - 2.6))
        ctx.stroke(path, with: .color(coal), style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
    }

    private func drawFace() {
        switch look.face {
        case .classic:
            dot(CGPoint(x: 59.5, y: 61.5), 1.9)
            dot(CGPoint(x: 70.5, y: 61.5), 1.9)
            for (x, y) in [(58.5, 71.0), (61.6, 72.8), (65.0, 73.5), (68.4, 72.8), (71.5, 71.0)] {
                dot(CGPoint(x: x, y: y), 1.05)
            }
            nose()
        case .happy:
            closedEye(59.5, 62)
            closedEye(70.5, 62)
            dot(CGPoint(x: 56, y: 68), 2.3, Color(red: 1, green: 0.45, blue: 0.55).opacity(0.45))
            dot(CGPoint(x: 74, y: 68), 2.3, Color(red: 1, green: 0.45, blue: 0.55).opacity(0.45))
            smile(depth: 3.5)
            nose()
        case .sunglasses:
            for x in [55.0, 66.0] {
                let lens = Path(roundedRect: CGRect(x: x, y: 58.8, width: 9, height: 6), cornerRadius: 2.4)
                ctx.fill(lens, with: .linearGradient(Gradient(colors: [Color(white: 0.28), Color(white: 0.04)]),
                                                     startPoint: CGPoint(x: x, y: 58.8), endPoint: CGPoint(x: x + 9, y: 64.8)))
                line([CGPoint(x: x + 1.8, y: 60.3), CGPoint(x: x + 4, y: 60.3)], .white.opacity(0.55), 0.8)
            }
            line([CGPoint(x: 64, y: 60.5), CGPoint(x: 66, y: 60.5)], Color(white: 0.08), 1.2)
            line([CGPoint(x: 55, y: 60), CGPoint(x: 51, y: 59)], Color(white: 0.08), 1)
            line([CGPoint(x: 75, y: 60), CGPoint(x: 79, y: 59)], Color(white: 0.08), 1)
            smile(depth: 2.5, from: 60, to: 71.5, y: 71.5)
            nose()
        case .surprised:
            for x in [59.5, 70.5] {
                dot(CGPoint(x: x, y: 61.5), 2.5)
                dot(CGPoint(x: x + 0.8, y: 60.7), 0.7, .white)
                line([CGPoint(x: x - 2.6, y: 56.6), CGPoint(x: x + 2.6, y: 56)], coal, 1)
            }
            ctx.fill(Path(ellipseIn: CGRect(x: 62.6, y: 70, width: 5, height: 5.5)), with: .color(coal))
            nose()
        case .wink:
            dot(CGPoint(x: 59.5, y: 61.5), 1.9)
            closedEye(70.5, 62)
            var path = Path()
            path.move(to: CGPoint(x: 59, y: 71.5))
            path.addQuadCurve(to: CGPoint(x: 71.5, y: 70), control: CGPoint(x: 66.5, y: 76))
            ctx.stroke(path, with: .color(coal), style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
            nose()
        }
    }

    // MARK: Hats

    private func drawHat() {
        switch look.hat {
        case .none: break
        case .topHat: topHat()
        case .beanie: beanie()
        case .crown: crown()
        case .cowboy: cowboy()
        case .party: party()
        case .earmuffs: earmuffs()
        case .viking: viking()
        case .santa: santa()
        case .elf: elf()
        case .antlers: antlers()
        case .headphones: headphones()
        case .pirate: pirate()
        }
    }

    private func tilted(_ degrees: Double, around pivot: CGPoint, _ draw: (inout GraphicsContext) -> Void) {
        var layer = ctx
        layer.translateBy(x: pivot.x, y: pivot.y)
        layer.rotate(by: .degrees(degrees))
        layer.translateBy(x: -pivot.x, y: -pivot.y)
        draw(&layer)
    }

    private func topHat() {
        tilted(-7, around: CGPoint(x: 65, y: 52)) { c in
            c.fill(Path(roundedRect: CGRect(x: 52, y: 22, width: 26, height: 29), cornerRadius: 2.5),
                   with: .linearGradient(Gradient(colors: [Color(white: 0.24), Color(white: 0.07)]),
                                         startPoint: CGPoint(x: 52, y: 0), endPoint: CGPoint(x: 78, y: 0)))
            c.fill(Path(CGRect(x: 52, y: 42, width: 26, height: 5)), with: .color(Color(red: 0.85, green: 0.15, blue: 0.2)))
            c.fill(Path(CGRect(x: 55, y: 25, width: 2.5, height: 16)), with: .color(.white.opacity(0.12)))
            c.fill(Path(roundedRect: CGRect(x: 45.5, y: 49, width: 39, height: 5), cornerRadius: 2.5), with: .color(Color(white: 0.1)))
        }
    }

    private func beanie() {
        let blue = Color(red: 0.2, green: 0.46, blue: 0.92)
        var dome = Path()
        dome.move(to: CGPoint(x: 49, y: 55))
        dome.addCurve(to: CGPoint(x: 65, y: 37.5), control1: CGPoint(x: 49, y: 45), control2: CGPoint(x: 55, y: 37.5))
        dome.addCurve(to: CGPoint(x: 81, y: 55), control1: CGPoint(x: 75, y: 37.5), control2: CGPoint(x: 81, y: 45))
        dome.closeSubpath()
        ctx.fill(dome, with: .linearGradient(Gradient(colors: [blue.opacity(0.9), Color(red: 0.12, green: 0.3, blue: 0.7)]),
                                             startPoint: CGPoint(x: 50, y: 40), endPoint: CGPoint(x: 80, y: 55)))
        var band = ctx
        band.clip(to: dome)
        band.fill(Path(CGRect(x: 45, y: 44, width: 40, height: 3.5)), with: .color(.white.opacity(0.85)))
        let cuff = Path(roundedRect: CGRect(x: 47.5, y: 51, width: 35, height: 8), cornerRadius: 4)
        ctx.fill(cuff, with: .color(Color(red: 0.32, green: 0.58, blue: 1)))
        var ribs = ctx
        ribs.clip(to: cuff)
        for x in stride(from: 49.5, to: 82, by: 3.4) {
            ribs.stroke(Path(CGRect(x: x, y: 50, width: 0.01, height: 10)), with: .color(.black.opacity(0.18)), lineWidth: 0.8)
        }
        for (dx, dy) in [(0.0, 0.0), (-3.0, 1.5), (3.0, 1.5), (-2.0, -2.5), (2.5, -2.5), (0.0, 3.0)] {
            ctx.fill(Path(ellipseIn: CGRect(x: 62 + dx, y: 32 + dy, width: 6, height: 6)), with: .color(Color(white: 0.97)))
        }
    }

    private func crown() {
        var shape = Path()
        shape.move(to: CGPoint(x: 51, y: 53))
        shape.addLine(to: CGPoint(x: 50, y: 36))
        shape.addLine(to: CGPoint(x: 57.5, y: 44))
        shape.addLine(to: CGPoint(x: 65, y: 30))
        shape.addLine(to: CGPoint(x: 72.5, y: 44))
        shape.addLine(to: CGPoint(x: 80, y: 36))
        shape.addLine(to: CGPoint(x: 79, y: 53))
        shape.closeSubpath()
        let gold = Gradient(colors: [Color(red: 1, green: 0.9, blue: 0.4), Color(red: 0.9, green: 0.62, blue: 0.08)])
        ctx.fill(shape, with: .linearGradient(gold, startPoint: CGPoint(x: 55, y: 30), endPoint: CGPoint(x: 75, y: 53)))
        ctx.fill(Path(CGRect(x: 51, y: 47.5, width: 28, height: 5.5)), with: .color(Color(red: 0.85, green: 0.58, blue: 0.05)))
        dot(CGPoint(x: 58, y: 50.2), 1.6, Color(red: 0.9, green: 0.1, blue: 0.2))
        dot(CGPoint(x: 65, y: 50.2), 1.9, Color(red: 0.15, green: 0.45, blue: 0.95))
        dot(CGPoint(x: 72, y: 50.2), 1.6, Color(red: 0.1, green: 0.7, blue: 0.35))
        for p in [CGPoint(x: 50, y: 36), CGPoint(x: 65, y: 30), CGPoint(x: 80, y: 36)] {
            dot(p, 2, Color(red: 1, green: 0.93, blue: 0.55))
        }
    }

    private func cowboy() {
        let brown = Color(red: 0.6, green: 0.38, blue: 0.18)
        var top = Path()
        top.move(to: CGPoint(x: 52.5, y: 50))
        top.addLine(to: CGPoint(x: 54, y: 33))
        top.addQuadCurve(to: CGPoint(x: 65, y: 34.5), control: CGPoint(x: 59, y: 28.5))
        top.addQuadCurve(to: CGPoint(x: 76, y: 33), control: CGPoint(x: 71, y: 28.5))
        top.addLine(to: CGPoint(x: 77.5, y: 50))
        top.closeSubpath()
        ctx.fill(top, with: .linearGradient(Gradient(colors: [brown, Color(red: 0.45, green: 0.27, blue: 0.12)]),
                                            startPoint: CGPoint(x: 52, y: 30), endPoint: CGPoint(x: 78, y: 50)))
        ctx.fill(Path(CGRect(x: 53, y: 44.5, width: 24, height: 4)), with: .color(Color(red: 0.28, green: 0.16, blue: 0.07)))
        var brim = Path()
        brim.move(to: CGPoint(x: 33, y: 43))
        brim.addQuadCurve(to: CGPoint(x: 65, y: 54.5), control: CGPoint(x: 42, y: 55))
        brim.addQuadCurve(to: CGPoint(x: 97, y: 43), control: CGPoint(x: 88, y: 55))
        brim.addQuadCurve(to: CGPoint(x: 65, y: 49.5), control: CGPoint(x: 88, y: 50))
        brim.addQuadCurve(to: CGPoint(x: 33, y: 43), control: CGPoint(x: 42, y: 50))
        brim.closeSubpath()
        ctx.fill(brim, with: .color(Color(red: 0.5, green: 0.31, blue: 0.14)))
    }

    private func party() {
        tilted(12, around: CGPoint(x: 65, y: 52)) { c in
            var cone = Path()
            cone.move(to: CGPoint(x: 55, y: 53))
            cone.addLine(to: CGPoint(x: 65, y: 21))
            cone.addLine(to: CGPoint(x: 75, y: 53))
            cone.closeSubpath()
            c.fill(cone, with: .linearGradient(Gradient(colors: [Color(red: 1, green: 0.45, blue: 0.7), Color(red: 0.85, green: 0.2, blue: 0.55)]),
                                               startPoint: CGPoint(x: 55, y: 30), endPoint: CGPoint(x: 75, y: 53)))
            var inner = c
            inner.clip(to: cone)
            for (x, y, color) in [(61.0, 45.0, Color.yellow), (68.0, 38.0, Color.cyan), (64.0, 31.0, Color.yellow),
                                  (70.0, 48.0, Color.cyan), (59.0, 37.0, Color.white)] {
                inner.fill(Path(ellipseIn: CGRect(x: x - 1.6, y: y - 1.6, width: 3.2, height: 3.2)), with: .color(color))
            }
            c.fill(Path(roundedRect: CGRect(x: 54, y: 50.5, width: 22, height: 4), cornerRadius: 2), with: .color(Color(red: 1, green: 0.85, blue: 0.2)))
            for (dx, dy) in [(0.0, 0.0), (-2.0, 1.0), (2.0, 1.0), (0.0, -2.0)] {
                c.fill(Path(ellipseIn: CGRect(x: 62.5 + dx, y: 17.5 + dy, width: 5, height: 5)), with: .color(Color(red: 1, green: 0.85, blue: 0.2)))
            }
        }
    }

    private func earmuffs() {
        var band = Path()
        band.move(to: CGPoint(x: 50.5, y: 62))
        band.addCurve(to: CGPoint(x: 79.5, y: 62), control1: CGPoint(x: 49, y: 42), control2: CGPoint(x: 81, y: 42))
        ctx.stroke(band, with: .color(Color(white: 0.4)), style: StrokeStyle(lineWidth: 2.8, lineCap: .round))
        let pink = Color(red: 1, green: 0.55, blue: 0.72)
        for x in [50.0, 80.0] {
            for i in 0..<10 {
                let angle = Double(i) / 10 * 2 * .pi
                let p = CGPoint(x: x + cos(angle) * 5, y: 64 + sin(angle) * 5)
                ctx.fill(Path(ellipseIn: CGRect(x: p.x - 2.6, y: p.y - 2.6, width: 5.2, height: 5.2)), with: .color(pink))
            }
            ctx.fill(Path(ellipseIn: CGRect(x: x - 5.5, y: 58.5, width: 11, height: 11)), with: .color(pink))
            ctx.fill(Path(ellipseIn: CGRect(x: x - 3, y: 60.5, width: 5, height: 5)), with: .color(.white.opacity(0.35)))
        }
    }

    private func viking() {
        let horn = Color(red: 0.97, green: 0.93, blue: 0.8)
        for flip in [false, true] {
            var path = Path()
            let p = { (x: CGFloat, y: CGFloat) in flip ? CGPoint(x: 130 - x, y: y) : CGPoint(x: x, y: y) }
            path.move(to: p(53, 47))
            path.addQuadCurve(to: p(38, 26), control: p(38, 44))
            path.addQuadCurve(to: p(55, 41), control: p(45, 36))
            path.closeSubpath()
            ctx.fill(path, with: .color(horn))
            ctx.stroke(path, with: .color(Color(red: 0.7, green: 0.62, blue: 0.45)), lineWidth: 0.8)
        }
        var dome = Path()
        dome.move(to: CGPoint(x: 49, y: 55))
        dome.addCurve(to: CGPoint(x: 65, y: 36.5), control1: CGPoint(x: 49, y: 44), control2: CGPoint(x: 56, y: 36.5))
        dome.addCurve(to: CGPoint(x: 81, y: 55), control1: CGPoint(x: 74, y: 36.5), control2: CGPoint(x: 81, y: 44))
        dome.closeSubpath()
        ctx.fill(dome, with: .linearGradient(Gradient(colors: [Color(white: 0.82), Color(white: 0.5)]),
                                             startPoint: CGPoint(x: 52, y: 38), endPoint: CGPoint(x: 78, y: 55)))
        ctx.fill(Path(CGRect(x: 63.8, y: 37, width: 2.4, height: 15)), with: .color(Color(white: 0.45)))
        ctx.fill(Path(roundedRect: CGRect(x: 47.5, y: 50.5, width: 35, height: 6), cornerRadius: 2), with: .color(Color(white: 0.42)))
        for x in stride(from: 51.0, to: 81, by: 5.5) { dot(CGPoint(x: x, y: 53.5), 0.9, Color(white: 0.8)) }
    }

    private func santa() {
        var hat = Path()
        hat.move(to: CGPoint(x: 49.5, y: 53))
        hat.addCurve(to: CGPoint(x: 89, y: 47), control1: CGPoint(x: 51, y: 26), control2: CGPoint(x: 80, y: 24))
        hat.addQuadCurve(to: CGPoint(x: 80.5, y: 53), control: CGPoint(x: 82, y: 44))
        hat.closeSubpath()
        ctx.fill(hat, with: .linearGradient(Gradient(colors: [Color(red: 0.95, green: 0.2, blue: 0.22), Color(red: 0.7, green: 0.05, blue: 0.1)]),
                                            startPoint: CGPoint(x: 52, y: 30), endPoint: CGPoint(x: 82, y: 53)))
        ctx.fill(Path(roundedRect: CGRect(x: 46.5, y: 49, width: 37, height: 8.5), cornerRadius: 4.2), with: .color(Color(white: 0.98)))
        for (dx, dy) in [(0.0, 0.0), (-2.2, 1.2), (2.2, 1.2), (0.0, -2.2)] {
            ctx.fill(Path(ellipseIn: CGRect(x: 86 + dx, y: 44.5 + dy, width: 6.5, height: 6.5)), with: .color(Color(white: 0.98)))
        }
    }

    private func elf() {
        var hat = Path()
        hat.move(to: CGPoint(x: 50.5, y: 53))
        hat.addCurve(to: CGPoint(x: 94, y: 30), control1: CGPoint(x: 52, y: 32), control2: CGPoint(x: 76, y: 28))
        hat.addCurve(to: CGPoint(x: 79.5, y: 53), control1: CGPoint(x: 86, y: 38), control2: CGPoint(x: 80, y: 45))
        hat.closeSubpath()
        ctx.fill(hat, with: .linearGradient(Gradient(colors: [Color(red: 0.25, green: 0.75, blue: 0.38), Color(red: 0.1, green: 0.5, blue: 0.24)]),
                                            startPoint: CGPoint(x: 52, y: 32), endPoint: CGPoint(x: 82, y: 53)))
        var cuff = Path()
        cuff.move(to: CGPoint(x: 48, y: 49))
        cuff.addLine(to: CGPoint(x: 82, y: 49))
        cuff.addLine(to: CGPoint(x: 82, y: 54))
        for i in stride(from: 82.0, to: 48, by: -5.7) {
            cuff.addLine(to: CGPoint(x: i - 2.85, y: 58.5))
            cuff.addLine(to: CGPoint(x: i - 5.7, y: 54))
        }
        cuff.addLine(to: CGPoint(x: 48, y: 54))
        cuff.closeSubpath()
        ctx.fill(cuff, with: .color(Color(red: 0.88, green: 0.16, blue: 0.2)))
        dot(CGPoint(x: 94.5, y: 30.5), 3.6, Color(red: 1, green: 0.82, blue: 0.2))
        dot(CGPoint(x: 93.5, y: 29.5), 1.1, .white.opacity(0.7))
    }

    private func antlers() {
        let brown = Color(red: 0.55, green: 0.36, blue: 0.2)
        var band = Path()
        band.move(to: CGPoint(x: 51, y: 61))
        band.addCurve(to: CGPoint(x: 79, y: 61), control1: CGPoint(x: 50, y: 45), control2: CGPoint(x: 80, y: 45))
        ctx.stroke(band, with: .color(Color(red: 0.4, green: 0.25, blue: 0.13)), style: StrokeStyle(lineWidth: 2.4, lineCap: .round))
        for flip in [false, true] {
            let p = { (x: CGFloat, y: CGFloat) in flip ? CGPoint(x: 130 - x, y: y) : CGPoint(x: x, y: y) }
            var main = Path()
            main.move(to: p(57, 52))
            main.addQuadCurve(to: p(46, 28), control: p(46, 44))
            ctx.stroke(main, with: .color(brown), style: StrokeStyle(lineWidth: 3.2, lineCap: .round))
            line([p(49.5, 41), p(40, 37)], brown, 2.6)
            line([p(47, 33), p(52, 26)], brown, 2.4)
            line([p(40, 37), p(37, 31)], brown, 2)
        }
    }

    private func headphones() {
        var band = Path()
        band.move(to: CGPoint(x: 49.5, y: 62))
        band.addCurve(to: CGPoint(x: 80.5, y: 62), control1: CGPoint(x: 48, y: 41), control2: CGPoint(x: 82, y: 41))
        ctx.stroke(band, with: .color(Color(white: 0.2)), style: StrokeStyle(lineWidth: 3.4, lineCap: .round))
        for x in [44.5, 77.5] {
            ctx.fill(Path(roundedRect: CGRect(x: x, y: 56, width: 8, height: 15), cornerRadius: 3.8), with: .color(Color(white: 0.16)))
            ctx.fill(Path(roundedRect: CGRect(x: x + (x < 65 ? 1.2 : 4.6), y: 59, width: 2.2, height: 9), cornerRadius: 1.1),
                     with: .color(Color(red: 0.3, green: 0.82, blue: 1)))
        }
    }

    private func pirate() {
        // Eye patch first, so the hat's brim covers the strap.
        line([CGPoint(x: 52, y: 57), CGPoint(x: 79.5, y: 64.5)], Color(white: 0.08), 1.1)
        ctx.fill(Path(ellipseIn: CGRect(x: 67, y: 58.5, width: 7.5, height: 6.5)), with: .color(Color(white: 0.08)))
        var hat = Path()
        hat.move(to: CGPoint(x: 41, y: 50))
        hat.addQuadCurve(to: CGPoint(x: 65, y: 44), control: CGPoint(x: 52, y: 51))
        hat.addQuadCurve(to: CGPoint(x: 89, y: 50), control: CGPoint(x: 78, y: 51))
        hat.addQuadCurve(to: CGPoint(x: 78, y: 30), control: CGPoint(x: 90, y: 37))
        hat.addQuadCurve(to: CGPoint(x: 65, y: 33.5), control: CGPoint(x: 72, y: 28))
        hat.addQuadCurve(to: CGPoint(x: 52, y: 30), control: CGPoint(x: 58, y: 28))
        hat.addQuadCurve(to: CGPoint(x: 41, y: 50), control: CGPoint(x: 40, y: 37))
        hat.closeSubpath()
        ctx.fill(hat, with: .color(Color(white: 0.09)))
        var trim = Path()
        trim.move(to: CGPoint(x: 42, y: 49.2))
        trim.addQuadCurve(to: CGPoint(x: 65, y: 43.2), control: CGPoint(x: 52, y: 50.2))
        trim.addQuadCurve(to: CGPoint(x: 88, y: 49.2), control: CGPoint(x: 78, y: 50.2))
        ctx.stroke(trim, with: .color(Color(red: 0.95, green: 0.78, blue: 0.3)), lineWidth: 1.2)
        line([CGPoint(x: 61.5, y: 41.5), CGPoint(x: 68.5, y: 35.5)], .white, 1)
        line([CGPoint(x: 61.5, y: 35.5), CGPoint(x: 68.5, y: 41.5)], .white, 1)
        dot(CGPoint(x: 65, y: 37.5), 2.8, .white)
        dot(CGPoint(x: 63.9, y: 37.3), 0.65, Color(white: 0.09))
        dot(CGPoint(x: 66.1, y: 37.3), 0.65, Color(white: 0.09))
    }
}

// MARK: - Model shared between the figure and the wardrobe

@MainActor @Observable
final class SnowmanModel {
    var look: SnowmanLook { didSet { if look != oldValue { onChange?() } } }
    var tilt: Double = 0
    var squash: CGFloat = 1
    @ObservationIgnored var onChange: (() -> Void)?
    init(look: SnowmanLook) { self.look = look }
}

private struct SnowmanFigure: View {
    let model: SnowmanModel
    var body: some View {
        SnowmanCanvas(look: model.look)
            .scaleEffect(x: 2 - model.squash, y: model.squash, anchor: .bottom)
            .rotationEffect(.degrees(model.tilt), anchor: .bottom)
            .animation(.spring(response: 0.28, dampingFraction: 0.45), value: model.squash)
            .animation(.interactiveSpring(response: 0.25, dampingFraction: 0.6), value: model.tilt)
    }
}

// MARK: - One snowman on screen

@MainActor
private final class SnowmanActor {
    enum State {
        case perched(WinterScene.Perch.Kind, offset: CGFloat)
        case ground(x: CGFloat)
        case dragging
        case falling(velocity: CGFloat)
    }

    static let size = CGSize(width: 104, height: 136)
    static let footInset: CGFloat = 4

    let model: SnowmanModel
    let panel: NSPanel
    var state: State
    var hidden = false
    private let view: SnowmanHostView

    var onClick: (() -> Void)?
    var onMenu: ((NSEvent) -> Void)?
    var onDrop: (() -> Void)?

    init(look: SnowmanLook, at feet: CGPoint) {
        model = SnowmanModel(look: look)
        state = .falling(velocity: 0)
        panel = NSPanel(contentRect: CGRect(origin: .zero, size: Self.size), styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.animationBehavior = .none
        panel.becomesKeyOnlyIfNeeded = true
        view = SnowmanHostView(frame: CGRect(origin: .zero, size: Self.size))
        let hosting = NSHostingView(rootView: SnowmanFigure(model: model))
        hosting.sizingOptions = []
        hosting.frame = view.bounds
        hosting.autoresizingMask = [.width, .height]
        view.addSubview(hosting)
        panel.contentView = view
        place(feet: feet)
        view.actor = self
    }

    var feet: CGPoint {
        CGPoint(x: panel.frame.midX, y: panel.frame.minY + Self.footInset)
    }

    func place(feet: CGPoint) {
        let origin = CGPoint(x: (feet.x - Self.size.width / 2).rounded(), y: (feet.y - Self.footInset).rounded())
        if panel.frame.origin != origin { panel.setFrameOrigin(origin) }
    }

    func show(_ visible: Bool) {
        if visible {
            if !panel.isVisible { panel.orderFrontRegardless() }
            if hidden { panel.alphaValue = 1; panel.ignoresMouseEvents = false; hidden = false }
        } else if !hidden {
            panel.alphaValue = 0
            panel.ignoresMouseEvents = true
            hidden = true
        }
    }

    func close() { panel.orderOut(nil) }

    func landed() {
        model.squash = 0.82
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.09) { [weak self] in self?.model.squash = 1 }
    }

    // Dragging, driven by SnowmanHostView.
    private var grab = CGPoint.zero
    private var downAt = CGPoint.zero
    private var previous: State?
    private var lastX: CGFloat = 0

    fileprivate func mouseDown(_ event: NSEvent) {
        let mouse = NSEvent.mouseLocation
        grab = CGPoint(x: mouse.x - panel.frame.minX, y: mouse.y - panel.frame.minY)
        downAt = mouse
        lastX = mouse.x
        previous = state
        state = .dragging
    }

    fileprivate func mouseDragged(_ event: NSEvent) {
        let mouse = NSEvent.mouseLocation
        panel.setFrameOrigin(CGPoint(x: mouse.x - grab.x, y: mouse.y - grab.y))
        model.tilt = Double(max(-18, min(18, (mouse.x - lastX) * 1.6)))
        lastX = mouse.x
    }

    fileprivate func mouseUp(_ event: NSEvent) {
        model.tilt = 0
        let mouse = NSEvent.mouseLocation
        if hypot(mouse.x - downAt.x, mouse.y - downAt.y) < 4, let previous {
            state = previous
            onClick?()
        } else {
            state = .falling(velocity: 0)
            onDrop?()
        }
        previous = nil
    }

    fileprivate func rightMouseDown(_ event: NSEvent) { onMenu?(event) }
}

private final class SnowmanHostView: NSView {
    weak var actor: SnowmanActor?
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? {
        // Only the body and hat take clicks; the empty corners pass through.
        let p = convert(point, from: superview)
        guard bounds.contains(p) else { return nil }
        let x = p.x / bounds.width, y = p.y / bounds.height
        return abs(x - 0.5) < 0.3 || (y > 0.25 && y < 0.62) ? self : nil
    }
    override func mouseDown(with event: NSEvent) { MainActor.assumeIsolated { actor?.mouseDown(event) } }
    override func mouseDragged(with event: NSEvent) { MainActor.assumeIsolated { actor?.mouseDragged(event) } }
    override func mouseUp(with event: NSEvent) { MainActor.assumeIsolated { actor?.mouseUp(event) } }
    override func rightMouseDown(with event: NSEvent) { MainActor.assumeIsolated { actor?.rightMouseDown(event) } }
}

// MARK: - The crew

/// All snowmen: placement on windows / the Dock / the ground, gravity, persistence and the wardrobe.
@MainActor
final class SnowmanCrew {
    private let settings: AppSettings
    weak var scene: WinterScene?
    private var actors: [UUID: SnowmanActor] = [:]
    private var order: [UUID] = []
    private var visible = false
    private var fallTimer: Timer?
    private var lastPerches: [WinterScene.Perch] = []
    private var wardrobe: WardrobeController?
    /// Called to send a rendered snowman card (AirDrop through the portal when available).
    var share: ([URL]) -> Void = { urls in
        if AppSettings.shared.portalEnabled, let portal = PortalService.shared {
            portal.airDrop(urls)
        } else if let service = NSSharingService(named: .sendViaAirDrop), service.canPerform(withItems: urls) {
            NSApp.activate(ignoringOtherApps: true)
            service.perform(withItems: urls)
        } else {
            NSWorkspace.shared.activateFileViewerSelecting(urls)
        }
    }

    init(settings: AppSettings) {
        self.settings = settings
    }

    var isBusy: Bool {
        actors.values.contains { if case .dragging = $0.state { true } else if case .falling = $0.state { true } else { false } }
    }

    // MARK: Visibility & persistence

    func setVisible(_ show: Bool) {
        guard show != visible else { return }
        visible = show
        if show {
            for look in loadLooks() { spawn(look, dropFromTop: false) }
        } else {
            saveLooks()
            for actor in actors.values { actor.close() }
            actors.removeAll()
            order.removeAll()
            wardrobe?.close()
            fallTimer?.invalidate()
            fallTimer = nil
        }
    }

    private func loadLooks() -> [SnowmanLook] {
        guard let data = settings.snowmenJSON.data(using: .utf8), !settings.snowmenJSON.isEmpty,
              let looks = try? JSONDecoder().decode([SnowmanLook].self, from: data) else { return [] }
        return looks
    }

    private func saveLooks() {
        let looks = order.compactMap { id -> SnowmanLook? in
            guard let actor = actors[id] else { return nil }
            var look = actor.model.look
            if let screen = NSScreen.screens.first {
                look.groundX = Double((actor.feet.x - screen.frame.minX) / screen.frame.width).clamped(0.05, 0.95)
            }
            return look
        }
        guard visible || !looks.isEmpty else { return }
        if let data = try? JSONEncoder().encode(looks), let json = String(data: data, encoding: .utf8) {
            settings.snowmenJSON = json
        }
    }

    // MARK: Spawning

    func addSnowman() {
        if !visible { settings.winterSnowmen = true; setVisible(true) }
        spawn(.random(), dropFromTop: true)
        saveLooks()
    }

    private func spawn(_ look: SnowmanLook, dropFromTop: Bool) {
        guard let screen = NSScreen.screens.first else { return }
        let frame = screen.frame
        let actor: SnowmanActor
        if dropFromTop {
            // Fall onto the front-most window that has snow, or anywhere along the top.
            let target = lastPerches.first { perch in
                if case .window = perch.kind { return perch.segments.contains { $0.b - $0.a > 140 } } else { return false }
            }
            let x = target.flatMap { perch -> CGFloat? in
                guard let seg = perch.segments.max(by: { ($0.b - $0.a) < ($1.b - $1.a) }) else { return nil }
                return CGFloat.random(in: (seg.a + 50)...max(seg.a + 51, seg.b - 50))
            } ?? frame.minX + frame.width * CGFloat.random(in: 0.2...0.8)
            actor = SnowmanActor(look: look, at: CGPoint(x: x, y: screen.visibleFrame.maxY - 10))
            actor.state = .falling(velocity: 0)
        } else {
            let x = frame.minX + frame.width * CGFloat(look.groundX)
            actor = SnowmanActor(look: look, at: CGPoint(x: x, y: frame.minY + 2))
            actor.state = .ground(x: x)
        }
        actor.onClick = { [weak self, weak actor] in
            guard let self, let actor else { return }
            self.openWardrobe(for: actor)
        }
        actor.onDrop = { [weak self] in self?.startFalling() }
        actor.onMenu = { [weak self, weak actor] event in
            guard let self, let actor else { return }
            self.showMenu(for: actor, event: event)
        }
        actor.model.onChange = { [weak self] in self?.saveLooks() }
        actors[look.id] = actor
        order.append(look.id)
        actor.show(true)
        if case .falling = actor.state { startFalling() }
    }

    func remove(_ id: UUID) {
        actors[id]?.close()
        actors[id] = nil
        order.removeAll { $0 == id }
        if actors.isEmpty { settings.snowmenJSON = "[]" } else { saveLooks() }
    }

    // MARK: Tick from the scene

    func update(perches: [WinterScene.Perch], dormant: Set<CGWindowID>, dt: TimeInterval) {
        lastPerches = perches
        guard visible else { return }
        for actor in actors.values {
            switch actor.state {
            case .perched(let kind, let offset):
                guard let perch = perches.first(where: { $0.kind == kind }) else {
                    if case .window(let id) = kind, dormant.contains(id) {
                        actor.show(false)          // its window is on another Space; wait for it
                    } else if case .dock = kind {
                        actor.show(false)          // auto-hidden Dock
                    } else {
                        actor.show(true)
                        actor.state = .falling(velocity: 0)
                        startFalling()
                    }
                    continue
                }
                let x = perch.frame.minX + min(max(offset, 18), perch.frame.width - 18)
                actor.place(feet: CGPoint(x: x, y: perch.frame.maxY + perch.snowHeight * 0.55))
                actor.show(perch.isVisible(atX: x))
            case .ground(let x):
                let screen = NSScreen.screens.first { $0.frame.minX <= x && $0.frame.maxX >= x } ?? NSScreen.screens.first
                actor.place(feet: CGPoint(x: x, y: (screen?.frame.minY ?? 0) + 3))
                actor.show(true)
            case .dragging, .falling:
                actor.show(true)
            }
        }
    }

    // MARK: Gravity

    private func startFalling() {
        guard fallTimer == nil else { return }
        var last = CACurrentMediaTime()
        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                let now = CACurrentMediaTime()
                self?.stepFalling(dt: min(0.05, now - last))
                last = now
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        fallTimer = timer
    }

    private func stepFalling(dt: TimeInterval) {
        var anyFalling = false
        for actor in actors.values {
            guard case .falling(var velocity) = actor.state else { continue }
            anyFalling = true
            let feet = actor.feet
            velocity += 2600 * CGFloat(dt)
            let newY = feet.y - velocity * CGFloat(dt)
            if let landing = landingSpot(x: feet.x, from: feet.y, to: newY) {
                actor.place(feet: CGPoint(x: feet.x, y: landing.y))
                actor.state = landing.state
                actor.landed()
                saveLooks()
            } else {
                actor.place(feet: CGPoint(x: feet.x, y: newY))
                actor.state = .falling(velocity: velocity)
            }
        }
        if !anyFalling {
            fallTimer?.invalidate()
            fallTimer = nil
        }
    }

    private func landingSpot(x: CGFloat, from top: CGFloat, to bottom: CGFloat) -> (y: CGFloat, state: SnowmanActor.State)? {
        var best: (y: CGFloat, state: SnowmanActor.State)?
        for perch in lastPerches where perch.isVisible(atX: x, slack: 0) {
            let y = perch.frame.maxY + perch.snowHeight * 0.55
            guard y <= top + 1, y >= bottom - 1, best.map({ y > $0.y }) ?? true else { continue }
            best = (y, .perched(perch.kind, offset: x - perch.frame.minX))
        }
        if let best { return best }
        let screen = NSScreen.screens.first { $0.frame.minX <= x && $0.frame.maxX > x } ?? NSScreen.screens.first
        let groundY = (screen?.frame.minY ?? 0) + 3
        if bottom <= groundY { return (groundY, .ground(x: x)) }
        return nil
    }

    // MARK: Menu & wardrobe

    private func showMenu(for actor: SnowmanActor, event: NSEvent) {
        let menu = NSMenu()
        let dress = ClosureMenuItem(title: "Giydir…", symbol: "tshirt") { [weak self, weak actor] in
            guard let self, let actor else { return }
            self.openWardrobe(for: actor)
        }
        let add = ClosureMenuItem(title: "Yeni kardan adam", symbol: "plus") { [weak self] in self?.addSnowman() }
        let send = ClosureMenuItem(title: "Arkadaşına gönder", symbol: "paperplane") { [weak self, weak actor] in
            guard let self, let actor else { return }
            self.sendCard(actor.model.look)
        }
        let delete = ClosureMenuItem(title: "Erit", symbol: "drop") { [weak self, weak actor] in
            guard let self, let actor else { return }
            self.remove(actor.model.look.id)
        }
        [dress, send, add, .separator(), delete].forEach(menu.addItem)
        NSMenu.popUpContextMenu(menu, with: event, for: actor.panel.contentView!)
    }

    private func openWardrobe(for actor: SnowmanActor) {
        wardrobe?.close()
        let controller = WardrobeController(model: actor.model, near: actor.panel.frame)
        controller.onSend = { [weak self] look in self?.sendCard(look) }
        controller.onDelete = { [weak self, weak actor] in
            guard let self, let actor else { return }
            self.remove(actor.model.look.id)
        }
        controller.onNew = { [weak self] in self?.addSnowman() }
        wardrobe = controller
        controller.show()
    }

    /// Renders a postcard with the snowman and sends it.
    func sendCard(_ look: SnowmanLook) {
        guard let url = SnowmanPostcard.render(look) else { return }
        share([url])
    }
}

/// A greeting card image of a snowman, for "send to a friend".
@MainActor
enum SnowmanPostcard {
    static func render(_ look: SnowmanLook) -> URL? {
        let card = ZStack(alignment: .bottom) {
            LinearGradient(colors: [Color(red: 0.08, green: 0.13, blue: 0.3), Color(red: 0.3, green: 0.48, blue: 0.78)],
                           startPoint: .top, endPoint: .bottom)
            Canvas { ctx, size in
                var rng = SeededRandom(seed: 4.2)
                for _ in 0..<70 {
                    let x = rng.next(0, size.width), y = rng.next(0, size.height * 0.8), r = rng.next(1, 3.2)
                    ctx.fill(Path(ellipseIn: CGRect(x: x, y: y, width: r, height: r)), with: .color(.white.opacity(rng.next(0.35, 0.9))))
                }
            }
            Ellipse().fill(Color(white: 0.97)).frame(width: 900, height: 220).offset(y: 120)
            VStack(spacing: 0) {
                Text("Senin için bir kardan adam yaptım")
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .padding(.top, 44)
                Spacer()
                SnowmanCanvas(look: look).frame(width: 380, height: 497)
                    .padding(.bottom, 26)
            }
        }
        .frame(width: 600, height: 720)
        .clipShape(RoundedRectangle(cornerRadius: 36, style: .continuous))

        let renderer = ImageRenderer(content: card)
        renderer.scale = 2
        guard let image = renderer.nsImage, let tiff = image.tiffRepresentation,
              let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { return nil }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Islet Snowmen", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("Kardan Adam.png")
        do { try png.write(to: url) } catch { return nil }
        return url
    }
}

// MARK: - Wardrobe

@MainActor
private final class WardrobeController: NSObject, NSWindowDelegate {
    private let model: SnowmanModel
    private let panel: NSPanel
    var onSend: ((SnowmanLook) -> Void)?
    var onDelete: (() -> Void)?
    var onNew: (() -> Void)?

    init(model: SnowmanModel, near frame: CGRect) {
        self.model = model
        panel = NSPanel(contentRect: CGRect(x: 0, y: 0, width: 600, height: 380),
                        styleMask: [.titled, .closable, .fullSizeContentView, .utilityWindow],
                        backing: .buffered, defer: false)
        super.init()
        panel.title = "Kardan Adam Gardırobu"
        panel.titlebarAppearsTransparent = true
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.delegate = self
        panel.contentView = NSHostingView(rootView: WardrobeView(
            model: model,
            onSend: { [weak self] in self.map { $0.onSend?($0.model.look) } },
            onDelete: { [weak self] in self?.onDelete?(); self?.close() },
            onNew: { [weak self] in self?.onNew?() },
            onDone: { [weak self] in self?.close() }))
        // Next to the snowman, kept on screen.
        let screen = NSScreen.screens.first { $0.frame.intersects(frame) } ?? NSScreen.main
        let visible = screen?.visibleFrame ?? .zero
        var origin = CGPoint(x: frame.maxX + 12, y: frame.minY)
        if origin.x + 600 > visible.maxX { origin.x = frame.minX - 612 }
        origin.x = min(max(origin.x, visible.minX + 8), visible.maxX - 608)
        origin.y = min(max(origin.y, visible.minY + 8), visible.maxY - 400)
        panel.setFrameOrigin(origin)
    }

    func show() {
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
    }

    func close() { panel.close() }
}

private struct WardrobeView: View {
    @Bindable var model: SnowmanModel
    let onSend: () -> Void
    let onDelete: () -> Void
    let onNew: () -> Void
    let onDone: () -> Void

    enum Tab: String, CaseIterable, Identifiable {
        case hat = "Şapka", face = "Yüz", body = "Gövde", scarf = "Atkı"
        var id: String { rawValue }
    }
    @State private var tab: Tab = .hat

    private static let night = LinearGradient(colors: [Color(red: 0.1, green: 0.16, blue: 0.34), Color(red: 0.3, green: 0.47, blue: 0.76)],
                                              startPoint: .top, endPoint: .bottom)

    var body: some View {
        HStack(spacing: 0) {
            ZStack(alignment: .bottom) {
                Self.night
                Ellipse().fill(Color(white: 0.97)).frame(width: 340, height: 90).offset(y: 52)
                SnowmanCanvas(look: model.look).frame(width: 170, height: 222).padding(.bottom, 14)
                    .animation(.spring(response: 0.3, dampingFraction: 0.7), value: model.look)
            }
            .frame(width: 220)
            .clipped()

            VStack(alignment: .leading, spacing: 12) {
                Picker("", selection: $tab) {
                    ForEach(Tab.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()

                ScrollView {
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(72), spacing: 10), count: 4), spacing: 10) {
                        options
                    }
                    .padding(2)
                }
                if tab == .body {
                    Toggle("Kömür düğmeler", isOn: $model.look.buttons)
                }

                HStack(spacing: 8) {
                    Button {
                        let id = model.look.id
                        var look = SnowmanLook.random()
                        look.id = id
                        look.groundX = model.look.groundX
                        model.look = look
                    } label: { Label("Rastgele", systemImage: "dice") }
                    Button(action: onNew) { Label("Yeni", systemImage: "plus") }
                    Spacer()
                    Button(role: .destructive, action: onDelete) { Label("Erit", systemImage: "drop") }
                }
                HStack {
                    Button(action: onSend) { Label("Arkadaşına gönder (AirDrop)", systemImage: "paperplane.fill") }
                    Spacer()
                    Button("Bitti", action: onDone).keyboardShortcut(.defaultAction)
                }
            }
            .padding(EdgeInsets(top: 34, leading: 16, bottom: 16, trailing: 16))
        }
        .frame(width: 600, height: 380)
    }

    @ViewBuilder private var options: some View {
        switch tab {
        case .hat:
            ForEach(SnowHat.allCases) { hat in
                tile(hat.title, selected: model.look.hat == hat, region: CGRect(x: 30, y: 14, width: 70, height: 70)) { $0.hat = hat }
            }
        case .face:
            ForEach(SnowFace.allCases) { face in
                tile(face.title, selected: model.look.face == face, region: CGRect(x: 47, y: 48, width: 36, height: 36)) { $0.face = face }
            }
        case .body:
            ForEach(SnowArms.allCases) { arms in
                tile(arms.title, selected: model.look.arms == arms, region: CGRect(x: 10, y: 54, width: 110, height: 110)) { $0.arms = arms }
            }
        case .scarf:
            ForEach(SnowScarf.allCases) { scarf in
                tile(scarf.title, selected: model.look.scarf == scarf, region: CGRect(x: 40, y: 58, width: 50, height: 50)) { $0.scarf = scarf }
            }
        }
    }

    private func tile(_ title: String, selected: Bool, region: CGRect, apply: @escaping (inout SnowmanLook) -> Void) -> some View {
        var preview = model.look
        apply(&preview)
        return Button {
            apply(&model.look)
        } label: {
            VStack(spacing: 4) {
                SnowmanCanvas(look: preview, region: region, shadow: false)
                    .frame(width: 72, height: 60)
                    .background(Self.night, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(selected ? Color.accentColor : .clear, lineWidth: 2.5)
                    }
                Text(title).font(.caption2).lineLimit(1).foregroundStyle(selected ? .primary : .secondary)
            }
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Small helpers

final class ClosureMenuItem: NSMenuItem {
    private let handler: () -> Void
    init(title: String, symbol: String? = nil, key: String = "", handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(fire), keyEquivalent: key)
        target = self
        if let symbol { image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
    }
    required init(coder: NSCoder) { fatalError() }
    @objc private func fire() { handler() }
}

extension Comparable {
    func clamped(_ low: Self, _ high: Self) -> Self { min(max(self, low), high) }
}
