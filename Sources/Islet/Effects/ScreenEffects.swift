import AppKit
import Observation
import QuartzCore

/// Full-screen, click-through overlays that rain snow, mud, leaves, confetti… over the desktop.
/// Particles run in Core Animation's render server, so the CPU cost stays near zero.
@MainActor
final class ScreenEffectsController {
    private let settings: AppSettings
    private var windows: [NSWindow] = []
    private var views: [EffectView] = []
    private var autoOffWork: DispatchWorkItem?
    private var screenObserver: NSObjectProtocol?
    /// Window-top snow, the snowplow and snowmen; only alive while the snow effect runs.
    let winter: WinterScene

    init(settings: AppSettings) {
        self.settings = settings
        winter = WinterScene(settings: settings)
    }

    var snowActive: Bool { settings.effectActive && settings.effectKind == .snow }

    func addSnowman() {
        if !snowActive {
            settings.effectKind = .snow
            settings.effectActive = true
        }
        winter.addSnowman()
    }

    func callPlow() { if snowActive { winter.callPlow() } }
    func clearSnow() { if snowActive { winter.clearSnow() } }

    func start() {
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.apply() }
        }
        apply()
        observe()
    }

    func toggle(_ kind: ScreenEffectKind? = nil) {
        if let kind, kind != settings.effectKind {
            settings.effectKind = kind
            settings.effectActive = true
        } else {
            settings.effectActive.toggle()
        }
    }

    private func apply() {
        for window in windows { window.orderOut(nil) }
        windows.removeAll()
        views.removeAll()
        autoOffWork?.cancel()
        guard settings.effectActive else { winter.stop(); return }

        let screens = settings.effectAllScreens ? NSScreen.screens : Array(NSScreen.screens.prefix(1))
        for screen in screens {
            let window = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.level = .statusBar
            window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
            window.ignoresMouseEvents = true
            window.isOpaque = false
            window.backgroundColor = .clear
            window.hasShadow = false
            window.isReleasedWhenClosed = false
            window.animationBehavior = .none
            let view = EffectView(frame: NSRect(origin: .zero, size: screen.frame.size))
            window.contentView = view
            window.setFrame(screen.frame, display: false)
            window.orderFrontRegardless()
            // For snow the winter scene draws the piles itself (on windows, the Dock and the ground).
            view.run(kind: settings.effectKind, intensity: settings.effectIntensity,
                     wind: settings.effectWind, accumulate: settings.effectAccumulate && settings.effectKind != .snow)
            windows.append(window)
            views.append(view)
        }
        if settings.effectKind == .snow {
            winter.attach(hosts: zip(screens, views).compactMap { screen, view in view.layer.map { (screen, $0) } })
        } else {
            winter.stop()
        }

        if settings.effectAutoOffMinutes > 0 {
            let work = DispatchWorkItem { [weak self] in
                MainActor.assumeIsolated { self?.settings.effectActive = false }
            }
            autoOffWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(settings.effectAutoOffMinutes) * 60, execute: work)
        }
    }

    private func observe() {
        withObservationTracking {
            _ = settings.effectActive
            _ = settings.effectKind
            _ = settings.effectIntensity
            _ = settings.effectWind
            _ = settings.effectAccumulate
            _ = settings.effectAllScreens
            _ = settings.effectAutoOffMinutes
            _ = settings.winterSnowmen
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.apply()
                self?.observe()
            }
        }
    }
}

// MARK: - Effect view

final class EffectView: NSView {
    private let emitter = CAEmitterLayer()
    private var pileLayer: CAShapeLayer?
    private var pileHeight: CGFloat = 0
    private var timers: [Timer] = []
    private var splats: [CALayer] = []

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
    }

    required init?(coder: NSCoder) { fatalError() }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil { timers.forEach { $0.invalidate() }; timers.removeAll() }
    }

    func run(kind: ScreenEffectKind, intensity: Double, wind: Double, accumulate: Bool) {
        guard let root = layer else { return }
        let w = bounds.width, h = bounds.height
        let rate = Float(0.25 + intensity * 1.5)
        let scale = window?.backingScaleFactor ?? 2
        emitter.frame = bounds
        emitter.emitterPosition = CGPoint(x: w / 2, y: h + 30)
        emitter.emitterShape = .line
        emitter.emitterSize = CGSize(width: w * 1.3, height: 1)
        emitter.renderMode = .unordered
        emitter.contentsScale = scale
        root.addSublayer(emitter)

        let windPush = CGFloat(wind) * 40
        switch kind {
        case .snow:
            emitter.emitterCells = [
                snowCell(size: 0.9, speed: 55, rate: 40 * rate, wind: windPush),
                snowCell(size: 0.55, speed: 35, rate: 60 * rate, wind: windPush * 0.7),
                snowCell(size: 1.4, speed: 80, rate: 10 * rate, wind: windPush * 1.2),
            ]
            if accumulate { startSnowPile(maxHeight: 22 + CGFloat(intensity) * 30) }
        case .rain:
            emitter.emitterCells = [rainCell(rate: 260 * rate, wind: windPush), rainCell(rate: 120 * rate, wind: windPush, far: true)]
        case .leaves:
            let colors: [NSColor] = [.systemOrange, .systemRed, .systemYellow, NSColor(red: 0.55, green: 0.27, blue: 0.07, alpha: 1)]
            emitter.emitterCells = colors.map { shapeCell(image: Self.leafImage, color: $0, rate: 3 * rate, speed: 70, size: 0.6, spin: 1.2, wind: windPush) }
        case .sakura:
            let colors: [NSColor] = [NSColor(red: 1, green: 0.75, blue: 0.82, alpha: 1), NSColor(red: 1, green: 0.86, blue: 0.9, alpha: 1)]
            emitter.emitterCells = colors.map { shapeCell(image: Self.petalImage, color: $0, rate: 6 * rate, speed: 50, size: 0.45, spin: 1.6, wind: windPush + 15) }
        case .confetti:
            let hues: [CGFloat] = [0, 0.08, 0.15, 0.33, 0.55, 0.62, 0.78, 0.9]
            emitter.emitterCells = hues.map {
                shapeCell(image: Self.confettiImage, color: NSColor(hue: $0, saturation: 0.85, brightness: 1, alpha: 1),
                          rate: 6 * rate, speed: 160, size: 0.6, spin: 4, wind: windPush)
            }
        case .hearts:
            let colors: [NSColor] = [.systemPink, .systemRed, NSColor(red: 1, green: 0.6, blue: 0.75, alpha: 1)]
            emitter.emitterCells = colors.map { shapeCell(image: Self.heartImage, color: $0, rate: 3 * rate, speed: 60, size: 0.5, spin: 0.3, wind: windPush) }
        case .bubbles:
            emitter.emitterPosition = CGPoint(x: w / 2, y: -30)
            let cell = shapeCell(image: Self.bubbleImage, color: .white, rate: 8 * rate, speed: -60, size: 0.6, spin: 0, wind: windPush)
            cell.yAcceleration = 18
            cell.scaleRange = 0.5
            emitter.emitterCells = [cell]
        case .fireflies:
            emitter.emitterShape = .rectangle
            emitter.emitterPosition = CGPoint(x: w / 2, y: h / 2)
            emitter.emitterSize = CGSize(width: w, height: h)
            emitter.emitterCells = [fireflyCell(rate: 4 * rate)]
        case .mud:
            emitter.emitterCells = []
            startMud(intensity: intensity)
        }
    }

    // MARK: Cells

    private func snowCell(size: CGFloat, speed: CGFloat, rate: Float, wind: CGFloat) -> CAEmitterCell {
        let cell = CAEmitterCell()
        cell.contents = Self.flakeImage
        cell.birthRate = rate
        cell.lifetime = Float(bounds.height / speed) * 1.4 + 4
        cell.velocity = speed
        cell.velocityRange = speed * 0.4
        cell.emissionLongitude = -.pi / 2
        cell.emissionRange = .pi / 10
        cell.xAcceleration = wind
        cell.yAcceleration = -4
        cell.scale = size * 0.35
        cell.scaleRange = size * 0.18
        cell.alphaRange = 0.35
        cell.spin = 0.4
        cell.spinRange = 1.2
        return cell
    }

    private func rainCell(rate: Float, wind: CGFloat, far: Bool = false) -> CAEmitterCell {
        let cell = CAEmitterCell()
        cell.contents = Self.dropImage
        cell.birthRate = rate
        cell.lifetime = 2.2
        cell.velocity = far ? 900 : 1300
        cell.velocityRange = 200
        cell.emissionLongitude = -.pi / 2 + wind / 600
        cell.xAcceleration = wind * 3
        cell.yAcceleration = -400
        cell.scale = far ? 0.35 : 0.55
        cell.scaleRange = 0.15
        cell.alphaSpeed = 0
        cell.color = NSColor(white: 1, alpha: far ? 0.25 : 0.45).cgColor
        return cell
    }

    private func shapeCell(image: CGImage?, color: NSColor, rate: Float, speed: CGFloat, size: CGFloat, spin: CGFloat, wind: CGFloat) -> CAEmitterCell {
        let cell = CAEmitterCell()
        cell.contents = image
        cell.color = color.cgColor
        cell.birthRate = rate
        cell.lifetime = Float(bounds.height / max(abs(speed), 20)) * 1.5 + 4
        cell.velocity = abs(speed)
        cell.velocityRange = abs(speed) * 0.35
        cell.emissionLongitude = speed >= 0 ? -.pi / 2 : .pi / 2
        cell.emissionRange = .pi / 8
        cell.xAcceleration = wind
        cell.yAcceleration = speed >= 0 ? -10 : 0
        cell.scale = size
        cell.scaleRange = size * 0.4
        cell.spin = spin
        cell.spinRange = spin * 2
        cell.redRange = 0.05
        cell.greenRange = 0.05
        return cell
    }

    private func fireflyCell(rate: Float) -> CAEmitterCell {
        let cell = CAEmitterCell()
        cell.contents = Self.glowImage
        cell.color = NSColor(red: 0.85, green: 1, blue: 0.45, alpha: 1).cgColor
        cell.birthRate = rate
        cell.lifetime = 9
        cell.lifetimeRange = 4
        cell.velocity = 14
        cell.velocityRange = 12
        cell.emissionRange = .pi * 2
        cell.scale = 0.35
        cell.scaleRange = 0.2
        cell.alphaSpeed = -0.08
        cell.alphaRange = 0.5
        return cell
    }

    // MARK: Snow pile

    private func startSnowPile(maxHeight: CGFloat) {
        let pile = CAShapeLayer()
        pile.fillColor = NSColor(white: 0.98, alpha: 0.95).cgColor
        pile.shadowColor = NSColor(white: 0.4, alpha: 1).cgColor
        pile.shadowOpacity = 0.35
        pile.shadowRadius = 6
        pile.shadowOffset = CGSize(width: 0, height: 2)
        layer?.addSublayer(pile)
        pileLayer = pile
        let seed = Double.random(in: 0...100)
        let timer = Timer.scheduledTimer(withTimeInterval: 6, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, let pile = self.pileLayer else { return }
                self.pileHeight = min(maxHeight, self.pileHeight + 0.8)
                let path = Self.pilePath(width: self.bounds.width, height: self.pileHeight, seed: seed)
                let anim = CABasicAnimation(keyPath: "path")
                anim.fromValue = pile.path
                anim.toValue = path
                anim.duration = 5
                pile.add(anim, forKey: "grow")
                pile.path = path
            }
        }
        timers.append(timer)
    }

    private static func pilePath(width: CGFloat, height: CGFloat, seed: Double) -> CGPath {
        let path = CGMutablePath()
        path.move(to: .zero)
        let steps = 64
        for i in 0...steps {
            let x = width * CGFloat(i) / CGFloat(steps)
            let t = Double(i) / Double(steps) * .pi * 2
            let wave = sin(t * 3 + seed) * 0.25 + sin(t * 7 + seed * 2) * 0.12
            path.addLine(to: CGPoint(x: x, y: max(0, height * (0.8 + CGFloat(wave)))))
        }
        path.addLine(to: CGPoint(x: width, y: 0))
        path.closeSubpath()
        return path
    }

    // MARK: Mud

    private func startMud(intensity: Double) {
        let interval = 2.6 - intensity * 1.8
        splat()
        let timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.splat() }
        }
        timers.append(timer)
    }

    private func splat() {
        guard let root = layer else { return }
        if splats.count > 24 { splats.removeFirst().removeFromSuperlayer() }
        let radius = CGFloat.random(in: 28...70)
        let center = CGPoint(x: .random(in: radius...(bounds.width - radius)), y: .random(in: radius...(bounds.height - radius)))
        let colors: [NSColor] = [
            NSColor(red: 0.36, green: 0.24, blue: 0.13, alpha: 0.96),
            NSColor(red: 0.29, green: 0.19, blue: 0.1, alpha: 0.96),
            NSColor(red: 0.42, green: 0.3, blue: 0.17, alpha: 0.95),
        ]
        let color = colors.randomElement()!

        let container = CALayer()
        container.frame = bounds
        let blob = CAShapeLayer()
        blob.path = Self.blobPath(center: center, radius: radius)
        blob.fillColor = color.cgColor
        blob.shadowColor = NSColor.black.cgColor
        blob.shadowOpacity = 0.3
        blob.shadowRadius = 3
        blob.shadowOffset = CGSize(width: 0, height: -1.5)
        container.addSublayer(blob)

        // Droplets thrown around the splat.
        for _ in 0..<Int.random(in: 5...11) {
            let angle = CGFloat.random(in: 0...(2 * .pi))
            let dist = radius * CGFloat.random(in: 1.15...2.1)
            let r = CGFloat.random(in: 3...(radius * 0.18))
            let drop = CAShapeLayer()
            let p = CGPoint(x: center.x + cos(angle) * dist, y: center.y + sin(angle) * dist)
            drop.path = CGPath(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2), transform: nil)
            drop.fillColor = color.cgColor
            container.addSublayer(drop)
        }

        // A couple of drips running down.
        for _ in 0..<Int.random(in: 1...3) {
            let x = center.x + CGFloat.random(in: -radius * 0.6...radius * 0.6)
            let width = CGFloat.random(in: 5...10)
            let drip = CAShapeLayer()
            drip.fillColor = color.cgColor
            let startY = center.y - radius * 0.5
            let length = CGFloat.random(in: 40...140)
            drip.path = Self.dripPath(x: x, top: startY, length: 1, width: width)
            let anim = CABasicAnimation(keyPath: "path")
            anim.fromValue = drip.path
            anim.toValue = Self.dripPath(x: x, top: startY, length: length, width: width)
            anim.duration = Double.random(in: 3...6)
            anim.beginTime = CACurrentMediaTime() + 0.4
            anim.fillMode = .forwards
            anim.isRemovedOnCompletion = false
            anim.timingFunction = CAMediaTimingFunction(name: .easeOut)
            drip.add(anim, forKey: "drip")
            container.addSublayer(drip)
        }

        // Splat in, then fade out after a while.
        container.anchorPoint = CGPoint(x: center.x / bounds.width, y: center.y / bounds.height)
        container.position = center
        let pop = CAKeyframeAnimation(keyPath: "transform.scale")
        pop.values = [0.2, 1.12, 0.96, 1]
        pop.keyTimes = [0, 0.45, 0.75, 1]
        pop.duration = 0.28
        container.add(pop, forKey: "pop")

        let life = Double.random(in: 7...12)
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 1
        fade.toValue = 0
        fade.beginTime = CACurrentMediaTime() + life
        fade.duration = 2.5
        fade.fillMode = .forwards
        fade.isRemovedOnCompletion = false
        container.add(fade, forKey: "fade")
        root.addSublayer(container)
        splats.append(container)
        DispatchQueue.main.asyncAfter(deadline: .now() + life + 2.6) { [weak self, weak container] in
            MainActor.assumeIsolated {
                guard let container else { return }
                container.removeFromSuperlayer()
                self?.splats.removeAll { $0 === container }
            }
        }
    }

    private static func blobPath(center: CGPoint, radius: CGFloat) -> CGPath {
        let path = CGMutablePath()
        let points = 18
        var pts: [CGPoint] = []
        for i in 0..<points {
            let a = CGFloat(i) / CGFloat(points) * 2 * .pi
            let r = radius * CGFloat.random(in: 0.72...1.18)
            pts.append(CGPoint(x: center.x + cos(a) * r, y: center.y + sin(a) * r))
        }
        // Smooth closed curve through the jittered points.
        path.move(to: mid(pts[points - 1], pts[0]))
        for i in 0..<points {
            path.addQuadCurve(to: mid(pts[i], pts[(i + 1) % points]), control: pts[i])
        }
        path.closeSubpath()
        return path
    }

    private static func dripPath(x: CGFloat, top: CGFloat, length: CGFloat, width: CGFloat) -> CGPath {
        let path = CGMutablePath()
        let bottom = top - length
        path.addRoundedRect(in: CGRect(x: x - width / 2, y: bottom, width: width, height: length + width), cornerWidth: width / 2, cornerHeight: width / 2)
        path.addEllipse(in: CGRect(x: x - width * 0.75, y: bottom - width * 0.5, width: width * 1.5, height: width * 1.5))
        return path
    }

    private static func mid(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }

    // MARK: Particle images

    private static func image(size: CGSize, draw: (CGContext) -> Void) -> CGImage? {
        let scale: CGFloat = 2
        guard let ctx = CGContext(data: nil, width: Int(size.width * scale), height: Int(size.height * scale),
                                  bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.scaleBy(x: scale, y: scale)
        draw(ctx)
        return ctx.makeImage()
    }

    static let flakeImage: CGImage? = image(size: CGSize(width: 32, height: 32)) { ctx in
        let colors = [NSColor(white: 1, alpha: 1).cgColor, NSColor(white: 1, alpha: 0.7).cgColor, NSColor(white: 1, alpha: 0).cgColor] as CFArray
        let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 0.45, 1])!
        ctx.drawRadialGradient(gradient, startCenter: CGPoint(x: 16, y: 16), startRadius: 0, endCenter: CGPoint(x: 16, y: 16), endRadius: 16, options: [])
    }

    static let dropImage: CGImage? = image(size: CGSize(width: 3, height: 44)) { ctx in
        let colors = [NSColor(white: 1, alpha: 0).cgColor, NSColor(white: 1, alpha: 1).cgColor] as CFArray
        let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1])!
        ctx.addPath(CGPath(roundedRect: CGRect(x: 0, y: 0, width: 3, height: 44), cornerWidth: 1.5, cornerHeight: 1.5, transform: nil))
        ctx.clip()
        ctx.drawLinearGradient(gradient, start: CGPoint(x: 0, y: 44), end: CGPoint(x: 0, y: 0), options: [])
    }

    static let leafImage: CGImage? = image(size: CGSize(width: 40, height: 40)) { ctx in
        let path = CGMutablePath()
        path.move(to: CGPoint(x: 20, y: 2))
        path.addCurve(to: CGPoint(x: 20, y: 38), control1: CGPoint(x: 42, y: 12), control2: CGPoint(x: 34, y: 34))
        path.addCurve(to: CGPoint(x: 20, y: 2), control1: CGPoint(x: 6, y: 34), control2: CGPoint(x: -2, y: 12))
        ctx.addPath(path)
        ctx.setFillColor(NSColor.white.cgColor)
        ctx.fillPath()
        ctx.setStrokeColor(NSColor(white: 0.7, alpha: 1).cgColor)
        ctx.setLineWidth(1.2)
        ctx.move(to: CGPoint(x: 20, y: 2))
        ctx.addLine(to: CGPoint(x: 20, y: 36))
        ctx.strokePath()
    }

    static let petalImage: CGImage? = image(size: CGSize(width: 30, height: 30)) { ctx in
        let path = CGMutablePath()
        path.move(to: CGPoint(x: 15, y: 2))
        path.addCurve(to: CGPoint(x: 11, y: 28), control1: CGPoint(x: 30, y: 8), control2: CGPoint(x: 24, y: 26))
        path.addLine(to: CGPoint(x: 15, y: 24))
        path.addLine(to: CGPoint(x: 19, y: 28))
        path.addCurve(to: CGPoint(x: 15, y: 2), control1: CGPoint(x: 6, y: 26), control2: CGPoint(x: 0, y: 8))
        ctx.addPath(path)
        ctx.setFillColor(NSColor.white.cgColor)
        ctx.fillPath()
    }

    static let confettiImage: CGImage? = image(size: CGSize(width: 10, height: 16)) { ctx in
        ctx.setFillColor(NSColor.white.cgColor)
        ctx.fill(CGRect(x: 0, y: 0, width: 10, height: 16))
    }

    static let heartImage: CGImage? = image(size: CGSize(width: 36, height: 32)) { ctx in
        let path = CGMutablePath()
        path.move(to: CGPoint(x: 18, y: 3))
        path.addCurve(to: CGPoint(x: 2, y: 22), control1: CGPoint(x: 8, y: 10), control2: CGPoint(x: 2, y: 15))
        path.addCurve(to: CGPoint(x: 18, y: 26), control1: CGPoint(x: 2, y: 32), control2: CGPoint(x: 15, y: 33))
        path.addCurve(to: CGPoint(x: 34, y: 22), control1: CGPoint(x: 21, y: 33), control2: CGPoint(x: 34, y: 32))
        path.addCurve(to: CGPoint(x: 18, y: 3), control1: CGPoint(x: 34, y: 15), control2: CGPoint(x: 28, y: 10))
        ctx.addPath(path)
        ctx.setFillColor(NSColor.white.cgColor)
        ctx.fillPath()
    }

    static let bubbleImage: CGImage? = image(size: CGSize(width: 40, height: 40)) { ctx in
        ctx.setStrokeColor(NSColor(white: 1, alpha: 0.75).cgColor)
        ctx.setLineWidth(1.5)
        ctx.strokeEllipse(in: CGRect(x: 2, y: 2, width: 36, height: 36))
        ctx.setFillColor(NSColor(white: 1, alpha: 0.12).cgColor)
        ctx.fillEllipse(in: CGRect(x: 2, y: 2, width: 36, height: 36))
        ctx.setFillColor(NSColor(white: 1, alpha: 0.8).cgColor)
        ctx.fillEllipse(in: CGRect(x: 10, y: 24, width: 8, height: 6))
    }

    static let glowImage: CGImage? = image(size: CGSize(width: 32, height: 32)) { ctx in
        let colors = [NSColor(white: 1, alpha: 1).cgColor, NSColor(white: 1, alpha: 0.35).cgColor, NSColor(white: 1, alpha: 0).cgColor] as CFArray
        let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 0.25, 1])!
        ctx.drawRadialGradient(gradient, startCenter: CGPoint(x: 16, y: 16), startRadius: 0, endCenter: CGPoint(x: 16, y: 16), endRadius: 16, options: [])
    }
}
