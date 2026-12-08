import AppKit
import Observation
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Model

/// What the edge portal shows right now. The view derives every frame from these values and
/// the clock, so the controller only sets keyframes.
@MainActor
@Observable
final class EdgePortalModel {
    struct Flight: Identifiable {
        enum Direction { case out, inward }
        let id = UUID()
        let image: NSImage
        let direction: Direction
        let start: Date
        let from: CGPoint
        let to: CGPoint
        var toSize: CGFloat = 58
        var toRotation: Double = 0

        static let outDuration: TimeInterval = 1.8
        static let inDuration: TimeInterval = 1.0
    }

    struct FlightFrame {
        var point: CGPoint
        var size: CGFloat
        var rotation: Double
        var opacity: Double
    }

    var effect: PortalEffect = .rainbow
    var active = false
    var centerY: CGFloat = 400
    var radius: CGFloat = 150
    var label: String?
    var flights: [Flight] = []
    /// When the portal last opened (drives one-off parts of an effect, like the planet).
    var openedAt = Date()

    private var levelFrom: Double = 0
    private var levelTo: Double = 0
    private var levelChanged = Date()
    private var levelDuration: TimeInterval = 0.4

    func open(at time: Date) -> Double {
        let u = min(1, max(0, time.timeIntervalSince(levelChanged) / levelDuration))
        let eased = u < 0.5 ? 2 * u * u : 1 - pow(-2 * u + 2, 2) / 2
        return levelFrom + (levelTo - levelFrom) * eased
    }

    func setLevel(_ target: Double, duration: TimeInterval) {
        let now = Date()
        levelFrom = open(at: now)
        if levelFrom < 0.02, target > 0 { openedAt = now }
        levelTo = target
        levelChanged = now
        levelDuration = max(0.05, duration)
    }

    var targetLevel: Double { levelTo }

    func frame(of flight: Flight, at time: Date) -> FlightFrame? {
        let age = time.timeIntervalSince(flight.start)
        guard age >= 0 else { return nil }
        switch flight.direction {
        case .out:
            // Bursts out of the portal, floats for a beat, then flies up to its shelf slot.
            let pop = CGPoint(x: flight.from.x - 230, y: flight.from.y - 30)
            if age < 0.6 {
                let u = age / 0.6
                let e = Self.easeOutBack(u)
                return FlightFrame(point: Self.lerp(flight.from, pop, e), size: 16 + (120 - 16) * Self.easeOut(u),
                                   rotation: -200 + 194 * Self.easeOut(u), opacity: min(1, u * 3))
            } else if age < 1.05 {
                let bob = sin((age - 0.6) * 9) * 3
                return FlightFrame(point: CGPoint(x: pop.x, y: pop.y + bob), size: 120,
                                   rotation: -6 + 6 * ((age - 0.6) / 0.45), opacity: 1)
            } else if age < Flight.outDuration {
                let u = Self.easeInOut((age - 1.05) / (Flight.outDuration - 1.05))
                let control = CGPoint(x: pop.x + 10, y: min(pop.y, flight.to.y) - 40)
                return FlightFrame(point: Self.bezier(pop, control, flight.to, u),
                                   size: 120 + (flight.toSize - 120) * u, rotation: flight.toRotation * u, opacity: 1)
            }
            return nil
        case .inward:
            // Lifts off where it was dropped, then spins and shrinks into the portal.
            if age < 0.2 {
                let u = age / 0.2
                return FlightFrame(point: flight.from, size: 70 + 20 * Self.easeOut(u), rotation: 0, opacity: u)
            } else if age < Flight.inDuration {
                let u = Self.easeIn((age - 0.2) / (Flight.inDuration - 0.2))
                let control = CGPoint(x: flight.from.x + (flight.to.x - flight.from.x) * 0.55, y: min(flight.from.y, flight.to.y) - 110)
                return FlightFrame(point: Self.bezier(flight.from, control, flight.to, u), size: 90 - 84 * u,
                                   rotation: 540 * u, opacity: u > 0.8 ? (1 - u) / 0.2 : 1)
            }
            return nil
        }
    }

    // MARK: Easing

    nonisolated static func lerp(_ a: CGPoint, _ b: CGPoint, _ t: Double) -> CGPoint {
        CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
    }
    nonisolated static func bezier(_ a: CGPoint, _ c: CGPoint, _ b: CGPoint, _ t: Double) -> CGPoint {
        let m = 1 - t
        return CGPoint(x: m * m * a.x + 2 * m * t * c.x + t * t * b.x, y: m * m * a.y + 2 * m * t * c.y + t * t * b.y)
    }
    nonisolated static func easeOut(_ t: Double) -> Double { 1 - pow(1 - t, 3) }
    nonisolated static func easeIn(_ t: Double) -> Double { t * t * t }
    nonisolated static func easeInOut(_ t: Double) -> Double { t < 0.5 ? 4 * t * t * t : 1 - pow(-2 * t + 2, 3) / 2 }
    nonisolated static func easeOutBack(_ t: Double) -> Double {
        let c1 = 1.70158, c3 = c1 + 1
        return 1 + c3 * pow(t - 1, 3) + c1 * pow(t - 1, 2)
    }
}

// MARK: - Painter

/// Draws one frame of a portal opening on the right edge of a canvas. Shared by the screen
/// edge and the previews in Settings.
enum PortalEffectPainter {
    static func draw(_ effect: PortalEffect, in context: GraphicsContext, center: CGPoint, radius: CGFloat,
                     open: Double, time t: Double, sinceOpen: Double) {
        let r = radius * CGFloat(max(0, open)) * CGFloat(1 + 0.025 * sin(t * 2.2))
        guard r > 1 else { return }
        var ctx = context
        ctx.opacity = min(1, open * 1.6)
        switch effect {
        case .rainbow: rainbow(ctx, center, r, t)
        case .galaxy: galaxy(ctx, center, r, t, sinceOpen)
        case .volcano: volcano(ctx, center, r, t)
        case .aurora: aurora(ctx, center, r, t)
        }
    }

    private static func circle(_ c: CGPoint, _ r: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
    }

    private static func rgb(_ r: Double, _ g: Double, _ b: Double) -> Color { Color(red: r, green: g, blue: b) }

    /// Cheap stable pseudo-random numbers in 0..<1.
    private static func rand(_ i: Int, _ salt: Int) -> Double {
        var x = UInt64(truncatingIfNeeded: i &* 73_856_093 ^ salt &* 19_349_663)
        x = (x ^ (x >> 13)) &* 0x5bd1e995
        x ^= x >> 15
        return Double(x % 10_000) / 10_000
    }

    // A soft trail of light: prism bands breathing at the edge, red outside, violet inside.
    private static func rainbow(_ ctx: GraphicsContext, _ c: CGPoint, _ r: CGFloat, _ t: Double) {
        var halo = ctx
        halo.addFilter(.blur(radius: r * 0.4))
        halo.fill(Path(ellipseIn: CGRect(x: c.x - r * 1.2, y: c.y - r * 2.1, width: r * 2.4, height: r * 4.2)),
                  with: .color(rgb(1, 0.85, 0.95).opacity(0.16)))

        var bandsCtx = ctx
        bandsCtx.addFilter(.blur(radius: r * 0.1))
        let bands: [Color] = [rgb(1, 0.3, 0.42), rgb(1, 0.58, 0.25), rgb(1, 0.9, 0.35), rgb(0.4, 0.95, 0.55),
                              rgb(0.3, 0.8, 1), rgb(0.42, 0.48, 1), rgb(0.78, 0.42, 1)]
        for (i, color) in bands.enumerated() {
            let k = CGFloat(i)
            let w = r * (1.0 - 0.095 * k)
            let h = r * (1.95 - 0.15 * k)
            let dy = CGFloat(sin(t * 1.3 + Double(i) * 0.6)) * r * 0.06
            bandsCtx.stroke(Path(ellipseIn: CGRect(x: c.x - w, y: c.y - h + dy, width: w * 2, height: h * 2)),
                            with: .color(color.opacity(0.8)), lineWidth: r * 0.12)
        }
        var core = ctx
        core.addFilter(.blur(radius: r * 0.14))
        core.blendMode = .plusLighter
        let flicker = 0.4 + 0.12 * sin(t * 3.1)
        core.fill(Path(ellipseIn: CGRect(x: c.x - r * 0.22, y: c.y - r * 1.15, width: r * 0.44, height: r * 2.3)),
                  with: .color(.white.opacity(flicker)))
        // Sparkles drifting away from the light.
        for i in 0..<18 {
            let speed = 0.25 + rand(i, 1) * 0.35
            let phase = (t * speed + rand(i, 2)).truncatingRemainder(dividingBy: 1)
            let x = c.x - r * 0.2 - CGFloat(phase) * r * 1.6
            let y = c.y + CGFloat(rand(i, 3) - 0.5) * r * 2.6
            let a = sin(phase * .pi) * 0.9
            ctx.fill(circle(CGPoint(x: x, y: y), 1 + CGFloat(rand(i, 4)) * 1.6), with: .color(.white.opacity(a)))
        }
    }

    // Planets and stars: crisp rainbow rings around a deep violet core.
    private static func galaxy(_ ctx: GraphicsContext, _ c: CGPoint, _ r: CGFloat, _ t: Double, _ since: Double) {
        var halo = ctx
        halo.addFilter(.blur(radius: r * 0.35))
        halo.fill(circle(c, r * 1.3), with: .color(rgb(0.5, 0.2, 0.95).opacity(0.55)))

        // Stars around the opening.
        for i in 0..<42 {
            let angle = Double.pi / 2 + rand(i, 5) * Double.pi
            let dist = r * (1.05 + CGFloat(rand(i, 6)) * 1.3)
            let p = CGPoint(x: c.x + cos(angle) * dist, y: c.y - sin(angle) * dist)
            let twinkle = 0.25 + 0.75 * abs(sin(t * (1.5 + rand(i, 7) * 2) + Double(i)))
            let size = 0.8 + CGFloat(rand(i, 8)) * 1.8
            ctx.fill(circle(p, size), with: .color(.white.opacity(twinkle)))
        }

        let rings: [Color] = [rgb(0.55, 0.3, 1), rgb(0.95, 0.3, 0.75), rgb(1, 0.38, 0.32), rgb(1, 0.6, 0.2),
                              rgb(1, 0.85, 0.35), rgb(1, 0.97, 0.85)]
        var ringCtx = ctx
        ringCtx.addFilter(.blur(radius: max(0.8, r * 0.02)))
        for (i, color) in rings.enumerated() {
            let rr = r * (1 - 0.1 * CGFloat(i))
            ringCtx.stroke(circle(c, rr - r * 0.05), with: .color(color), lineWidth: r * 0.105)
        }
        ringCtx.fill(circle(c, r * 0.42), with: .radialGradient(
            Gradient(colors: [rgb(0.08, 0.02, 0.2), rgb(0.22, 0.08, 0.45)]), center: c, startRadius: 0, endRadius: r * 0.42))

        var swirl = ctx
        swirl.blendMode = .plusLighter
        swirl.addFilter(.blur(radius: r * 0.04))
        for k in 0..<2 {
            let a = t * (1.4 + Double(k) * 0.5) + Double(k) * 2
            var arc = Path()
            arc.addArc(center: c, radius: r * (0.7 + 0.15 * CGFloat(k)), startAngle: .radians(a), endAngle: .radians(a + 1.1), clockwise: false)
            swirl.stroke(arc, with: .color(.white.opacity(0.45)), lineWidth: r * 0.04)
        }

        // A ringed planet tumbles out shortly after the portal opens.
        if since < 2.6 {
            let u = max(0, (since - 0.15) / 2.4)
            if u > 0 {
                let p = CGPoint(x: c.x - r * 0.3 - CGFloat(u) * r * 2.4, y: c.y + r * 0.1 - CGFloat(sin(u * .pi)) * r * 0.9)
                let pr = r * 0.16 * CGFloat(min(1, u * 4))
                var planet = ctx
                planet.opacity = u > 0.8 ? (1 - u) / 0.2 : 1
                planet.fill(circle(p, pr), with: .radialGradient(
                    Gradient(colors: [rgb(1, 0.75, 0.45), rgb(0.95, 0.35, 0.55)]),
                    center: CGPoint(x: p.x - pr * 0.4, y: p.y - pr * 0.4), startRadius: 0, endRadius: pr * 1.6))
                var ring = planet
                ring.translateBy(x: p.x, y: p.y)
                ring.rotate(by: .degrees(-20 + u * 60))
                ring.stroke(Path(ellipseIn: CGRect(x: -pr * 1.9, y: -pr * 0.45, width: pr * 3.8, height: pr * 0.9)),
                            with: .color(rgb(0.55, 0.85, 1)), lineWidth: max(1, pr * 0.18))
            }
        }
    }

    // Into the fire: molten core, dark crust and embers flying out.
    private static func volcano(_ ctx: GraphicsContext, _ c: CGPoint, _ r: CGFloat, _ t: Double) {
        var heat = ctx
        heat.addFilter(.blur(radius: r * 0.4))
        heat.fill(circle(c, r * 1.35), with: .color(rgb(1, 0.38, 0.05).opacity(0.6)))

        var crust = Path()
        let steps = 48
        for s in 0...steps {
            let a = Double.pi / 2 + Double(s) / Double(steps) * Double.pi
            let bump = 1 + 0.06 * sin(a * 7 + t * 0.8) + 0.035 * sin(a * 17 - t * 1.3)
            let p = CGPoint(x: c.x + cos(a) * r * 1.04 * bump, y: c.y - sin(a) * r * 1.04 * bump)
            s == 0 ? crust.move(to: p) : crust.addLine(to: p)
        }
        crust.closeSubpath()
        ctx.fill(crust, with: .color(rgb(0.22, 0.06, 0.03)))

        ctx.fill(circle(c, r * 0.94), with: .radialGradient(
            Gradient(stops: [.init(color: rgb(1, 0.97, 0.75), location: 0), .init(color: rgb(1, 0.72, 0.18), location: 0.3),
                             .init(color: rgb(0.98, 0.32, 0.06), location: 0.68), .init(color: rgb(0.55, 0.08, 0.03), location: 1)]),
            center: c, startRadius: 0, endRadius: r * 0.94))

        var flow = ctx
        flow.blendMode = .plusLighter
        flow.addFilter(.blur(radius: r * 0.05))
        for k in 0..<3 {
            let a = -t * (0.7 + Double(k) * 0.35) + Double(k) * 2.1
            var arc = Path()
            arc.addArc(center: c, radius: r * (0.35 + 0.2 * CGFloat(k)), startAngle: .radians(a), endAngle: .radians(a + 0.9), clockwise: false)
            flow.stroke(arc, with: .color(rgb(1, 0.9, 0.5).opacity(0.5)), lineWidth: r * 0.06)
        }

        // Embers: each on its own looping arc, thrown left and up, pulled back by gravity.
        var embers = ctx
        embers.blendMode = .plusLighter
        for i in 0..<46 {
            let period = 1.2 + rand(i, 11) * 1.1
            let phase = (t / period + rand(i, 12)).truncatingRemainder(dividingBy: 1)
            let age = phase * period
            let angle = Double.pi * (0.55 + rand(i, 13) * 0.9)
            let start = CGPoint(x: c.x + cos(angle) * r * 0.85, y: c.y - sin(angle) * r * 0.85)
            let vx = -(50 + rand(i, 14) * 150), vy = -(90 + rand(i, 15) * 190)
            let p = CGPoint(x: start.x + vx * age, y: start.y + vy * age + 140 * age * age)
            let hot = 1 - phase
            embers.fill(circle(p, 1.2 + CGFloat(rand(i, 16)) * 2.2),
                        with: .color(rgb(1, 0.45 + 0.5 * hot, 0.15 * hot).opacity(hot)))
        }
    }

    // Northern lights: curtains of green, teal and violet rippling along the edge.
    private static func aurora(_ ctx: GraphicsContext, _ c: CGPoint, _ r: CGFloat, _ t: Double) {
        let span = r * 2.1
        var night = ctx
        night.addFilter(.blur(radius: r * 0.3))
        night.fill(Path(ellipseIn: CGRect(x: c.x - r * 1.3, y: c.y - span, width: r * 2.6, height: span * 2)),
                   with: .color(rgb(0.02, 0.06, 0.16).opacity(0.55)))

        var g = ctx
        g.addFilter(.blur(radius: r * 0.05))
        let colors: [Color] = [rgb(0.65, 0.35, 1), rgb(0.15, 0.8, 0.95), rgb(0.25, 1, 0.55)]
        for (k, color) in colors.enumerated() {
            var path = Path()
            path.move(to: CGPoint(x: c.x + 2, y: c.y - span))
            var y = c.y - span
            while y <= c.y + span {
                let f = 1 - pow(abs(y - c.y) / span, 2)
                let wave = sin(Double(y) / Double(r * 0.32) + t * (1.1 + Double(k) * 0.35) + Double(k) * 1.7)
                let depth = r * (1.05 - 0.25 * CGFloat(k)) + r * 0.2 * CGFloat(wave)
                path.addLine(to: CGPoint(x: c.x - depth * f, y: y))
                y += 6
            }
            path.addLine(to: CGPoint(x: c.x + 2, y: c.y + span))
            path.closeSubpath()
            g.fill(path, with: .linearGradient(Gradient(colors: [color.opacity(0), color.opacity(0.45), color.opacity(0.7)]),
                                               startPoint: CGPoint(x: c.x - r * 1.2, y: c.y), endPoint: CGPoint(x: c.x, y: c.y)))
        }
        g.blendMode = .plusLighter
        // Thin bright rays drifting through the curtains.
        for i in 0..<14 {
            let x = c.x - CGFloat(rand(i, 21)) * r * 1.1
            let h = r * (0.6 + CGFloat(rand(i, 22)) * 1.2)
            let drift = CGFloat(sin(t * 0.8 + Double(i))) * r * 0.25
            let a = 0.08 + 0.16 * abs(sin(t * 1.7 + Double(i) * 1.3))
            g.fill(Path(CGRect(x: x, y: c.y - h / 2 + drift, width: 2, height: h)), with: .color(.white.opacity(a)))
        }
    }
}

// MARK: - Views

/// The full-screen, click-through layer: the opening on the right edge and things flying
/// through it.
struct EdgePortalView: View {
    let model: EdgePortalModel
    static let canvasWidth: CGFloat = 560

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: !model.active)) { timeline in
            let now = timeline.date
            let open = model.open(at: now)
            GeometryReader { geo in
                ZStack(alignment: .topLeading) {
                    Canvas { context, size in
                        PortalEffectPainter.draw(model.effect, in: context, center: CGPoint(x: size.width, y: model.centerY),
                                                 radius: model.radius, open: open,
                                                 time: now.timeIntervalSinceReferenceDate,
                                                 sinceOpen: now.timeIntervalSince(model.openedAt))
                    }
                    .frame(width: Self.canvasWidth, height: geo.size.height)
                    .offset(x: geo.size.width - Self.canvasWidth)

                    if let label = model.label {
                        Text(label)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12).padding(.vertical, 7)
                            .background(Capsule().fill(.black.opacity(0.55)))
                            .overlay(Capsule().strokeBorder(.white.opacity(0.25)))
                            .fixedSize()
                            .opacity(min(1, open))
                            .position(x: geo.size.width - model.radius * CGFloat(min(1, open)) - 90, y: model.centerY)
                    }

                    ForEach(model.flights) { flight in
                        if let f = model.frame(of: flight, at: now) {
                            Image(nsImage: flight.image)
                                .resizable()
                                .aspectRatio(contentMode: .fill)
                                .frame(width: f.size, height: f.size)
                                .clipShape(RoundedRectangle(cornerRadius: f.size * 0.16, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: f.size * 0.16, style: .continuous)
                                    .strokeBorder(.white.opacity(0.9), lineWidth: max(1, f.size * 0.03)))
                                .shadow(color: .black.opacity(0.35), radius: f.size * 0.1, y: f.size * 0.04)
                                .rotationEffect(.degrees(f.rotation))
                                .opacity(f.opacity)
                                .position(f.point)
                        }
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
            }
        }
        .allowsHitTesting(false)
    }
}

/// A small looping preview of an effect, for the settings cards.
struct PortalEffectPreview: View {
    let effect: PortalEffect
    var radius: CGFloat = 46

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            Canvas { context, size in
                PortalEffectPainter.draw(effect, in: context, center: CGPoint(x: size.width, y: size.height / 2),
                                         radius: radius, open: 1, time: t, sinceOpen: t.truncatingRemainder(dividingBy: 3.2))
            }
        }
    }
}

// MARK: - Drop catcher

/// A nearly invisible strip on the right edge that exists only while a file is being dragged
/// towards it; dropping there sends the file through the portal.
final class PortalCatcherView: NSView {
    var onHover: ((Bool) -> Void)?
    var onDrop: (([URL], NSPoint) -> Void)?

    override init(frame: NSRect) {
        super.init(frame: frame)
        var types: [NSPasteboard.PasteboardType] = [.fileURL, .URL]
        types += NSFilePromiseReceiver.readableDraggedTypes.map { NSPasteboard.PasteboardType($0) }
        registerForDraggedTypes(types)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        // A trace of alpha so the window server delivers the drag here.
        NSColor(white: 1, alpha: 0.012).setFill()
        dirtyRect.fill()
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        onHover?(true)
        return .copy
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { .copy }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        onHover?(false)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let point = window?.convertPoint(toScreen: sender.draggingLocation) ?? NSEvent.mouseLocation
        let pasteboard = sender.draggingPasteboard
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
           !urls.isEmpty {
            onDrop?(urls, point)
            return true
        }
        if let receivers = pasteboard.readObjects(forClasses: [NSFilePromiseReceiver.self]) as? [NSFilePromiseReceiver],
           !receivers.isEmpty {
            receivePromises(receivers, point: point)
            return true
        }
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self]) as? [URL],
           let web = urls.first(where: { ["http", "https"].contains($0.scheme?.lowercased() ?? "") }) {
            onDrop?([web], point)
            return true
        }
        return false
    }

    /// Photos and other apps hand over "promised" files that are written out on request.
    private func receivePromises(_ receivers: [NSFilePromiseReceiver], point: NSPoint) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Islet Portal Out/\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let queue = OperationQueue()
        let group = DispatchGroup()
        let collected = PromiseCollector()
        for receiver in receivers {
            for _ in receiver.fileNames.isEmpty ? [""] : receiver.fileNames { group.enter() }
            receiver.receivePromisedFiles(atDestination: folder, options: [:], operationQueue: queue) { url, error in
                if error == nil { collected.add(url) }
                group.leave()
            }
        }
        group.notify(queue: .main) { [weak self] in
            let urls = collected.urls
            guard !urls.isEmpty else { return }
            self?.onDrop?(urls, point)
        }
    }
}

private final class PromiseCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var _urls: [URL] = []
    func add(_ url: URL) { lock.withLock { _urls.append(url) } }
    var urls: [URL] { lock.withLock { _urls } }
}

// MARK: - Controller

/// The opening on the right edge of the screen: AirDrop arrivals fly out of it and land on the
/// shelf; files dragged into it (or dropped on the notch's Portal tab) are sent with AirDrop.
@MainActor
final class EdgePortalController {
    private let settings: AppSettings
    let model = EdgePortalModel()
    private var panel: NSPanel?
    private var panelScreen: NSScreen?
    private var hideWork: DispatchWorkItem?
    private var closeWork: DispatchWorkItem?

    // Send zone.
    var onDrop: (([URL], NSPoint) -> Void)?
    private var zoneWidth: CGFloat = 0
    private var catcher: NSPanel?
    private var globalDown: Any?
    private var localDown: Any?
    private var dragTimer: Timer?
    private var dragChangeCount = 0
    private var dragIsSendable: Bool?
    private var approaching = false
    private var insideZone = false
    private var sending = false

    init(settings: AppSettings) {
        self.settings = settings
    }

    // MARK: Showing

    private func screen(for point: NSPoint) -> NSScreen {
        NSScreen.screens.first { NSMouseInRect(point, $0.frame, false) } ?? NSScreen.main ?? NSScreen.screens[0]
    }

    var mouseScreen: NSScreen { screen(for: NSEvent.mouseLocation) }

    private func show(on screen: NSScreen) {
        hideWork?.cancel()
        let panel = self.panel ?? makePanel()
        if panelScreen !== screen || panel.frame != screen.frame {
            panel.setFrame(screen.frame, display: false)
            panelScreen = screen
        }
        model.effect = settings.portalEffect
        model.radius = min(170, max(110, screen.frame.height * 0.16))
        model.active = true
        panel.sharingType = settings.hideFromScreenCapture ? .none : .readOnly
        panel.orderFrontRegardless()
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.level = .statusBar
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        let host = NSHostingView(rootView: EdgePortalView(model: model))
        host.layer?.backgroundColor = .clear
        panel.contentView = host
        self.panel = panel
        return panel
    }

    /// Closes the opening and takes the window away once it has faded.
    private func close(after delay: TimeInterval = 0, duration: TimeInterval = 0.55) {
        closeWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.model.setLevel(0, duration: duration)
                self.model.label = nil
                self.scheduleHide(after: duration + 0.1)
            }
        }
        closeWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func scheduleHide(after delay: TimeInterval) {
        hideWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.model.targetLevel == 0, self.model.flights.isEmpty else { return }
                self.model.active = false
                self.panel?.orderOut(nil)
            }
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    /// Converts a screen point to the top-left based coordinates of the portal view.
    private func viewPoint(_ point: NSPoint, on screen: NSScreen) -> CGPoint {
        CGPoint(x: point.x - screen.frame.minX, y: screen.frame.maxY - point.y)
    }

    // MARK: Arrivals

    /// Opens the portal, throws each image out and flies it to `targets` (screen points).
    /// `landed(i)` runs as image i reaches its target.
    func arrive(images: [NSImage], on screen: NSScreen, targets: [NSPoint], targetSize: CGFloat,
                landed: @escaping (Int) -> Void) {
        show(on: screen)
        closeWork?.cancel()
        model.centerY = screen.frame.height * 0.42
        model.label = nil
        model.setLevel(1, duration: 0.5)
        let center = CGPoint(x: screen.frame.width, y: model.centerY)
        let count = min(images.count, 4)
        let firstDelay = 0.35, stagger = 0.22
        for i in 0..<count {
            let target = i < targets.count ? viewPoint(targets[i], on: screen) : CGPoint(x: screen.frame.width - 50, y: 80)
            let flight = EdgePortalModel.Flight(image: images[i], direction: .out,
                                                start: Date().addingTimeInterval(firstDelay + stagger * Double(i)),
                                                from: center, to: target, toSize: targetSize,
                                                toRotation: i % 2 == 0 ? -3 : 3)
            model.flights.append(flight)
            let end = firstDelay + stagger * Double(i) + EdgePortalModel.Flight.outDuration
            DispatchQueue.main.asyncAfter(deadline: .now() + end) { [weak self] in
                self?.model.flights.removeAll { $0.id == flight.id }
                landed(i)
            }
        }
        // More than four: the rest arrive without their own flight.
        if images.count > count {
            DispatchQueue.main.asyncAfter(deadline: .now() + firstDelay + stagger * Double(count) + 1.8) {
                for i in count..<images.count { landed(i) }
            }
        }
        let total = firstDelay + stagger * Double(max(0, count - 1)) + EdgePortalModel.Flight.outDuration
        close(after: total - 0.15)
    }

    /// Just the effect, for "Dene" in Settings (optionally a different one than the chosen).
    func preview(_ effect: PortalEffect? = nil) {
        let screen = mouseScreen
        let image = Self.sampleImage()
        let target = NSPoint(x: screen.frame.maxX - 52, y: screen.visibleFrame.maxY - 46)
        arrive(images: [image], on: screen, targets: [target], targetSize: 58) { _ in }
        if let effect { model.effect = effect }
    }

    // MARK: Sending

    /// Sucks `image` from `point` into the portal, then calls `completion` (which opens AirDrop).
    func send(image: NSImage, from point: NSPoint, completion: @escaping () -> Void) {
        let screen = self.screen(for: point)
        show(on: screen)
        closeWork?.cancel()
        sending = true
        if !approaching { model.centerY = screen.frame.height * 0.42 }
        model.label = nil
        model.setLevel(1.12, duration: 0.3)
        let center = CGPoint(x: screen.frame.width - 6, y: model.centerY)
        let flight = EdgePortalModel.Flight(image: image, direction: .inward, start: Date(),
                                            from: viewPoint(point, on: screen), to: center)
        model.flights.append(flight)
        DispatchQueue.main.asyncAfter(deadline: .now() + EdgePortalModel.Flight.inDuration) { [weak self] in
            guard let self else { return }
            self.model.flights.removeAll { $0.id == flight.id }
            self.model.setLevel(1.3, duration: 0.15)
            self.sending = false
            self.approaching = false
            self.close(after: 0.18, duration: 0.5)
            completion()
        }
    }

    /// A drop was taken but will not be animated (effects are off): just close.
    func dropHandledWithoutAnimation() {
        sending = false
        approaching = false
        insideZone = false
        close(duration: 0.3)
    }

    // MARK: Send zone (drag a file to the right edge)

    /// 0 turns the zone off; 1 is the widest.
    func setSendZone(_ value: Double) {
        zoneWidth = value < 0.02 ? 0 : CGFloat(4 + 56 * value)
        if zoneWidth > 0 {
            if globalDown == nil {
                globalDown = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { [weak self] _ in
                    MainActor.assumeIsolated { self?.mouseWentDown() }
                }
            }
            if localDown == nil {
                localDown = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
                    MainActor.assumeIsolated { self?.mouseWentDown() }
                    return event
                }
            }
        } else {
            if let globalDown { NSEvent.removeMonitor(globalDown) }
            if let localDown { NSEvent.removeMonitor(localDown) }
            globalDown = nil
            localDown = nil
            endDrag()
        }
    }

    private func mouseWentDown() {
        dragChangeCount = NSPasteboard(name: .drag).changeCount
        dragIsSendable = nil
        guard dragTimer == nil else { return }
        let timer = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.dragTick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        dragTimer = timer
    }

    private func dragTick() {
        guard NSEvent.pressedMouseButtons & 1 != 0 else {
            endDrag()
            return
        }
        let pasteboard = NSPasteboard(name: .drag)
        if dragIsSendable == nil {
            guard pasteboard.changeCount != dragChangeCount else { return }
            dragIsSendable = Self.isSendable(pasteboard)
        }
        guard dragIsSendable == true, !sending else { return }
        let location = NSEvent.mouseLocation
        let screen = self.screen(for: location)
        let distance = screen.frame.maxX - location.x
        if distance <= zoneWidth * 3 + 70 {
            showCatcher(on: screen)
            if !approaching {
                approaching = true
                show(on: screen)
                closeWork?.cancel()
            }
            let inside = distance <= zoneWidth + 2
            model.centerY = min(max(screen.frame.maxY - location.y, model.radius), screen.frame.height - model.radius)
            if inside != insideZone || model.targetLevel == 0 {
                insideZone = inside
                model.setLevel(inside ? 1 : 0.45, duration: 0.3)
                model.label = inside ? "Bırak · AirDrop ile gönder" : nil
            }
        } else if approaching {
            retreat()
        }
    }

    private func retreat() {
        approaching = false
        insideZone = false
        guard !sending else { return }
        close(duration: 0.35)
    }

    private func endDrag() {
        dragTimer?.invalidate()
        dragTimer = nil
        dragIsSendable = nil
        // Give the drop a moment to arrive before taking the catcher away.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            guard let self, self.dragTimer == nil else { return }
            self.catcher?.orderOut(nil)
            if self.approaching, !self.sending { self.retreat() }
            self.approaching = false
            self.insideZone = false
        }
    }

    private func showCatcher(on screen: NSScreen) {
        let frame = NSRect(x: screen.frame.maxX - zoneWidth, y: screen.frame.minY, width: zoneWidth, height: screen.frame.height)
        let catcher = self.catcher ?? makeCatcher()
        if catcher.frame != frame { catcher.setFrame(frame, display: true) }
        if !catcher.isVisible { catcher.orderFrontRegardless() }
    }

    private func makeCatcher() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = false
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        let view = PortalCatcherView(frame: .zero)
        view.onHover = { [weak self] inside in
            guard let self, !self.sending else { return }
            self.insideZone = inside
            self.model.setLevel(inside ? 1 : 0.45, duration: 0.25)
            self.model.label = inside ? "Bırak · AirDrop ile gönder" : nil
        }
        view.onDrop = { [weak self] urls, point in
            guard let self else { return }
            self.catcher?.orderOut(nil)
            self.sending = true          // keeps the portal open until the send animation starts
            self.onDrop?(urls, point)
        }
        panel.contentView = view
        catcher = panel
        return panel
    }

    private static func isSendable(_ pasteboard: NSPasteboard) -> Bool {
        let types = Set((pasteboard.types ?? []).map(\.rawValue))
        if types.contains(NSPasteboard.PasteboardType.fileURL.rawValue) { return true }
        if !types.isDisjoint(with: NSFilePromiseReceiver.readableDraggedTypes) { return true }
        if types.contains(NSPasteboard.PasteboardType.URL.rawValue),
           let url = (pasteboard.readObjects(forClasses: [NSURL.self]) as? [URL])?.first,
           ["http", "https"].contains(url.scheme?.lowercased() ?? "") {
            return true
        }
        return false
    }

    // MARK: Sample

    /// A colourful card used when previewing effects.
    static func sampleImage() -> NSImage {
        let size = NSSize(width: 240, height: 240)
        return NSImage(size: size, flipped: false) { rect in
            let gradient = NSGradient(colors: [NSColor(red: 0.25, green: 0.55, blue: 1, alpha: 1),
                                               NSColor(red: 0.95, green: 0.4, blue: 0.75, alpha: 1),
                                               NSColor(red: 1, green: 0.75, blue: 0.3, alpha: 1)])
            gradient?.draw(in: rect, angle: -50)
            if let icon = NSApp.applicationIconImage {
                icon.draw(in: rect.insetBy(dx: 50, dy: 50))
            }
            return true
        }
    }
}
