import AppKit
import ApplicationServices
import QuartzCore

/// The "winter" part of the snow effect: snow settles on the top edge of every window and on the
/// Dock, follows the windows around, slides off when a window is shaken, minimized or closed,
/// piles up along the bottom of the screen until a little snowplow clears it — and snowmen
/// (see `SnowmanCrew`) can stand on any of it.
///
/// Windows are read with `CGWindowListCopyWindowInfo`, which gives bounds and stacking order
/// without the screen-recording permission. Everything is drawn in Core Animation layers inside
/// the effect's click-through overlay windows.
@MainActor
final class WinterScene {
    struct Segment: Equatable {
        var a: CGFloat
        var b: CGFloat
        var leftEdge: Bool
        var rightEdge: Bool
    }

    /// A place snow (and snowmen) can sit on, in Cocoa global coordinates.
    struct Perch {
        enum Kind: Hashable { case window(CGWindowID), dock }
        let kind: Kind
        let frame: CGRect
        let segments: [Segment]
        let snowHeight: CGFloat

        func isVisible(atX x: CGFloat, slack: CGFloat = 6) -> Bool {
            segments.contains { x >= $0.a - slack && x <= $0.b + slack }
        }
    }

    private final class Cap {
        let id: CGWindowID
        var frame: CGRect
        var amount: CGFloat
        let seed: Double
        var segments: [Segment] = []
        var cornerRadius: CGFloat
        init(id: CGWindowID, frame: CGRect, amount: CGFloat, cornerRadius: CGFloat = 11) {
            self.id = id
            self.frame = frame
            self.amount = amount
            self.cornerRadius = cornerRadius
            seed = Double.random(in: 0...100)
        }
        var height: CGFloat = 0
    }

    private final class Stage {
        let screenFrame: CGRect
        let root = CALayer()
        let capsLayer = CALayer()
        let ground = CAShapeLayer()
        let groundShade = CAShapeLayer()
        var capLayers: [CGWindowID: CapLayer] = [:]
        var groundKey = ""
        var plow: CALayer?

        init(screenFrame: CGRect, host: CALayer) {
            self.screenFrame = screenFrame
            root.frame = CGRect(origin: .zero, size: screenFrame.size)
            capsLayer.frame = root.bounds
            ground.fillColor = NSColor(calibratedRed: 0.975, green: 0.98, blue: 1, alpha: 1).cgColor
            ground.shadowColor = NSColor(calibratedRed: 0.25, green: 0.35, blue: 0.55, alpha: 1).cgColor
            ground.shadowOpacity = 0.35
            ground.shadowRadius = 5
            ground.shadowOffset = CGSize(width: 0, height: 1)
            groundShade.fillColor = NSColor(calibratedRed: 0.8, green: 0.86, blue: 0.95, alpha: 0.55).cgColor
            ground.frame = root.bounds
            groundShade.frame = root.bounds
            root.addSublayer(capsLayer)
            root.addSublayer(ground)
            root.addSublayer(groundShade)
            host.insertSublayer(root, at: 0)
        }
    }

    private let settings: AppSettings
    private(set) var crew: SnowmanCrew
    private var stages: [Stage] = []
    private var caps: [CGWindowID: Cap] = [:]
    private var dormant: [CGWindowID: (cap: Cap, since: TimeInterval)] = [:]
    private var dockCap: Cap?
    private var timer: Timer?
    private var lastTick: TimeInterval = 0
    private var lastFullTick: TimeInterval = 0
    private var lastDockCheck: TimeInterval = 0
    private var cachedDock: CGRect?
    private var spaceChangedAt: TimeInterval = 0
    private var spaceObserver: NSObjectProtocol?
    private var firstTick = true
    private var groundAmount: CGFloat = 0
    private var plowing = false
    private var lastPlow: TimeInterval = 0
    private(set) var perches: [Perch] = []

    init(settings: AppSettings) {
        self.settings = settings
        crew = SnowmanCrew(settings: settings)
        crew.scene = self
    }

    var isRunning: Bool { timer != nil }

    // MARK: Lifecycle

    /// Attaches to the effect's overlay views (one per screen). Accumulated snow survives re-attaching.
    func attach(hosts: [(screen: NSScreen, layer: CALayer)]) {
        detachStages()
        for host in hosts {
            stages.append(Stage(screenFrame: host.screen.frame, host: host.layer))
        }
        if timer == nil {
            lastTick = CACurrentMediaTime()
            firstTick = caps.isEmpty
            let timer = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.tick() }
            }
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
            spaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.spaceChangedAt = CACurrentMediaTime() }
            }
        }
        lastFullTick = 0
        tick()
        crew.setVisible(settings.winterSnowmen)
    }

    /// Stops the scene; snowmen go away with it (their looks are kept in the settings).
    func stop() {
        timer?.invalidate()
        timer = nil
        if let spaceObserver { NSWorkspace.shared.notificationCenter.removeObserver(spaceObserver) }
        spaceObserver = nil
        detachStages()
        caps.removeAll()
        dormant.removeAll()
        dockCap = nil
        groundAmount = 0
        plowing = false
        perches = []
        crew.setVisible(false)
    }

    private func detachStages() {
        for stage in stages { stage.root.removeFromSuperlayer() }
        stages.removeAll()
        plowing = false
    }

    // MARK: Actions

    func addSnowman() { crew.addSnowman() }

    /// Sends the snowplow along the bottom of every screen.
    func callPlow() {
        guard !plowing, !stages.isEmpty else { return }
        plowing = true
        lastPlow = CACurrentMediaTime()
        var remaining = stages.count
        for stage in stages {
            runPlow(on: stage) { [weak self] in
                remaining -= 1
                guard let self, remaining == 0 else { return }
                self.plowing = false
                self.groundAmount = 0
                for stage in self.stages { stage.ground.mask = nil; stage.groundShade.mask = nil; stage.groundKey = "" }
                self.render()
            }
        }
    }

    /// Shakes the snow off everything at once.
    func clearSnow() {
        for cap in caps.values where cap.amount > 0.05 {
            dropChunks(from: cap.frame, segments: cap.segments, height: cap.height)
            cap.amount = 0
        }
        if let dockCap { dockCap.amount = 0 }
        groundAmount = 0
        render()
    }

    // MARK: Tick

    private var intensity: CGFloat { CGFloat(settings.effectIntensity) }
    private var maxCapHeight: CGFloat { 9 + intensity * 11 }
    private var maxGroundHeight: CGFloat { 16 + intensity * 26 }

    private func tick() {
        let now = CACurrentMediaTime()
        let busy = NSEvent.pressedMouseButtons & 1 != 0 || crew.isBusy
        guard busy || now - lastFullTick >= 0.2 else { return }
        let dt = min(0.5, now - lastTick)
        lastTick = now
        lastFullTick = now

        let snapshot = WindowSnapshot.take()
        let growth = (0.35 + intensity) / 75 * dt

        if settings.winterOnWindows {
            reconcile(snapshot: snapshot, dt: dt, growth: growth, now: now)
            updateDock(snapshot: snapshot, growth: growth, now: now)
        } else if !caps.isEmpty || dockCap != nil {
            caps.removeAll()
            dormant.removeAll()
            dockCap = nil
        }
        if !settings.effectAccumulate {
            groundAmount = 0
        } else if !plowing {
            groundAmount = min(1, groundAmount + growth * 0.8)
            if settings.winterPlow, groundAmount >= 1, now - lastPlow > 150 { callPlow() }
        }
        firstTick = false
        render()

        var list: [Perch] = []
        for window in snapshot.windows {
            guard let cap = caps[window.id] else { continue }
            list.append(Perch(kind: .window(window.id), frame: cap.frame, segments: cap.segments, snowHeight: cap.height))
        }
        if let dockCap {
            list.append(Perch(kind: .dock, frame: dockCap.frame, segments: dockCap.segments, snowHeight: dockCap.height))
        }
        perches = list
        crew.update(perches: perches, dormant: Set(dormant.keys), dt: dt)
    }

    private func reconcile(snapshot: WindowSnapshot, dt: TimeInterval, growth: CGFloat, now: TimeInterval) {
        var seen = Set<CGWindowID>()
        for (index, window) in snapshot.windows.enumerated() {
            seen.insert(window.id)
            let segments = snapshot.visibleTopSegments(index: index, band: maxCapHeight + 14)
            let cap: Cap
            if let existing = caps[window.id] {
                cap = existing
            } else if let sleeping = dormant.removeValue(forKey: window.id) {
                cap = sleeping.cap
            } else {
                cap = Cap(id: window.id, frame: window.frame, amount: firstTick ? 0.3 : 0)
            }
            caps[window.id] = cap

            // A hard shake (fast drag) knocks most of the snow off.
            let moved = hypot(window.frame.minX - cap.frame.minX, window.frame.maxY - cap.frame.maxY)
            let speed = moved / max(dt, 0.001)
            if speed > 2400, cap.amount > 0.15, dt < 0.1 {
                dropChunks(from: cap.frame, segments: cap.segments, height: cap.height)
                cap.amount *= 0.3
            }
            cap.frame = window.frame
            cap.segments = segments
            cap.amount = min(1, cap.amount + growth)
            cap.height = maxCapHeight * (0.18 + 0.82 * cap.amount)
        }

        let gone = caps.keys.filter { !seen.contains($0) }
        guard !gone.isEmpty else { return }
        // Many windows vanishing at once means a Space switch or Mission Control: keep their snow.
        let massive = (gone.count >= 2 && gone.count * 2 >= caps.count) || now - spaceChangedAt < 1.5
        for id in gone {
            guard let cap = caps.removeValue(forKey: id) else { continue }
            if massive {
                dormant[id] = (cap, now)
            } else if cap.amount > 0.08 {
                dropChunks(from: cap.frame, segments: cap.segments, height: cap.height)
            }
        }
        dormant = dormant.filter { now - $0.value.since < 1800 }
    }

    private func updateDock(snapshot: WindowSnapshot, growth: CGFloat, now: TimeInterval) {
        if now - lastDockCheck > 1 {
            lastDockCheck = now
            cachedDock = DockLocator.frame(snapshot: snapshot)
        }
        guard let frame = cachedDock, snapshot.dockVisible else {
            // Auto-hidden Docks keep their snow while away.
            return
        }
        let cap = dockCap ?? Cap(id: 0, frame: frame, amount: firstTick ? 0.3 : 0, cornerRadius: 20)
        cap.frame = frame
        cap.segments = [Segment(a: frame.minX, b: frame.maxX, leftEdge: true, rightEdge: true)]
        cap.amount = min(1, cap.amount + growth)
        cap.height = maxCapHeight * (0.18 + 0.82 * cap.amount)
        dockCap = cap
    }

    // MARK: Rendering

    private func render() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        var visibleDock = false
        for stage in stages {
            var live = Set<CGWindowID>()
            var all = Array(caps.values)
            if let dockCap, cachedDock != nil, WindowSnapshot.lastDockVisible {
                all.append(dockCap)
                visibleDock = true
            }
            for cap in all where !cap.segments.isEmpty {
                let band = CGRect(x: cap.frame.minX - 20, y: cap.frame.maxY - 30, width: cap.frame.width + 40, height: 60)
                guard band.intersects(stage.screenFrame) else { continue }
                live.insert(cap.id)
                let layer = stage.capLayers[cap.id] ?? {
                    let layer = CapLayer()
                    stage.capsLayer.addSublayer(layer)
                    stage.capLayers[cap.id] = layer
                    return layer
                }()
                layer.update(frame: cap.frame, segments: cap.segments, height: cap.height, amount: cap.amount,
                             seed: cap.seed, cornerRadius: cap.cornerRadius, screenOrigin: stage.screenFrame.origin)
            }
            for (id, layer) in stage.capLayers where !live.contains(id) {
                layer.removeFromSuperlayer()
                stage.capLayers[id] = nil
            }
            renderGround(stage, excludingDock: visibleDock ? cachedDock : nil)
        }
        CATransaction.commit()
    }

    private func renderGround(_ stage: Stage, excludingDock dock: CGRect?) {
        let width = stage.screenFrame.width
        let height = settings.effectAccumulate ? maxGroundHeight * (0.08 + 0.92 * groundAmount) : 0
        var ranges: [(CGFloat, CGFloat)] = [(0, width)]
        if let dock, dock.intersects(stage.screenFrame), dock.minY - stage.screenFrame.minY < 30 {
            let a = dock.minX - stage.screenFrame.minX - 4, b = dock.maxX - stage.screenFrame.minX + 4
            ranges = [(0, a), (b, width)].filter { $0.1 - $0.0 > 20 }
        }
        let key = "\(Int(height * 2))-\(ranges.map { "\(Int($0.0)):\(Int($0.1))" }.joined(separator: ","))"
        guard key != stage.groundKey else { return }
        stage.groundKey = key
        let path = CGMutablePath(), shade = CGMutablePath()
        for (a, b) in ranges {
            path.addPath(Self.groundPath(from: a, to: b, height: height, seed: 3.1, open: (a > 0, b < width)))
            shade.addPath(Self.groundPath(from: a, to: b, height: height * 0.42, seed: 7.7, open: (a > 0, b < width)))
        }
        stage.ground.path = path
        stage.ground.shadowPath = path
        stage.groundShade.path = shade
    }

    private static func groundPath(from a: CGFloat, to b: CGFloat, height: CGFloat, seed: Double,
                                   open: (left: Bool, right: Bool)) -> CGPath {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: a, y: -2))
        var points: [CGPoint] = []
        var x = a
        while x <= b + 0.1 {
            let t = Double(x)
            var y = height * (0.78 + 0.13 * CGFloat(sin(t * 0.021 + seed)) + 0.09 * CGFloat(sin(t * 0.067 + seed * 2.3)))
            let fromLeft = x - a, fromRight = b - x
            if open.left, fromLeft < 26 { y *= smoothstep(fromLeft / 26) }
            if open.right, fromRight < 26 { y *= smoothstep(fromRight / 26) }
            points.append(CGPoint(x: x, y: max(0, y)))
            x += 18
        }
        if let last = points.last, last.x < b { points.append(CGPoint(x: b, y: open.right ? 0 : last.y)) }
        guard let first = points.first else { return path }
        path.addLine(to: first)
        for i in 1..<points.count {
            let p0 = points[i - 1], p1 = points[i]
            path.addQuadCurve(to: CGPoint(x: (p0.x + p1.x) / 2, y: (p0.y + p1.y) / 2), control: p0)
        }
        if let last = points.last { path.addLine(to: last) }
        path.addLine(to: CGPoint(x: b, y: -2))
        path.closeSubpath()
        return path
    }

    // MARK: Falling snow chunks

    private func dropChunks(from frame: CGRect, segments: [Segment], height: CGFloat) {
        let ranges = segments.isEmpty ? [Segment(a: frame.minX, b: frame.maxX, leftEdge: true, rightEdge: true)] : segments
        let total = ranges.reduce(0) { $0 + ($1.b - $1.a) }
        guard total > 10 else { return }
        let count = Int(min(22, max(5, total / 45)))
        let now = CACurrentMediaTime()
        for stage in stages {
            let topY = frame.maxY - stage.screenFrame.minY
            guard frame.maxX > stage.screenFrame.minX, frame.minX < stage.screenFrame.maxX,
                  topY > -40, topY < stage.screenFrame.height + 40 else { continue }
            for _ in 0..<count {
                let segment = ranges.randomElement()!
                let gx = CGFloat.random(in: segment.a...max(segment.a + 1, segment.b))
                let x = gx - stage.screenFrame.minX
                let y = topY + CGFloat.random(in: 0...max(2, height))
                let size = CGFloat.random(in: 5...12) * (0.6 + min(1, height / 18) * 0.6)
                let blob = CAShapeLayer()
                blob.path = Self.chunkPath(size: size)
                blob.fillColor = NSColor(white: 0.985, alpha: 1).cgColor
                blob.shadowColor = NSColor(calibratedRed: 0.2, green: 0.3, blue: 0.5, alpha: 1).cgColor
                blob.shadowOpacity = 0.3
                blob.shadowRadius = 1.5
                blob.shadowOffset = .zero
                blob.bounds = CGRect(x: -size, y: -size, width: size * 2, height: size * 2)
                blob.position = CGPoint(x: x, y: y)
                stage.root.addSublayer(blob)

                let groundY = maxGroundHeight * groundAmount * 0.6
                let fall = max(20, y - groundY)
                let duration = min(1.6, max(0.35, sqrt(2 * fall / 1700))) + Double.random(in: 0...0.12)
                let delay = Double.random(in: 0...0.12)
                let drift = CGFloat.random(in: -28...28)

                let fallAnim = CABasicAnimation(keyPath: "position")
                fallAnim.fromValue = NSValue(point: CGPoint(x: x, y: y))
                fallAnim.toValue = NSValue(point: CGPoint(x: x + drift, y: groundY))
                fallAnim.timingFunction = CAMediaTimingFunction(controlPoints: 0.5, 0, 0.95, 0.6)
                let spin = CABasicAnimation(keyPath: "transform.rotation.z")
                spin.toValue = CGFloat.random(in: -3...3)
                let fade = CAKeyframeAnimation(keyPath: "opacity")
                fade.values = [1, 1, 0]
                fade.keyTimes = [0, 0.82, 1]
                let squash = CAKeyframeAnimation(keyPath: "transform.scale.y")
                squash.values = [1, 1, 0.45]
                squash.keyTimes = [0, 0.9, 1]
                let group = CAAnimationGroup()
                group.animations = [fallAnim, spin, fade, squash]
                group.duration = duration
                group.beginTime = now + delay
                group.fillMode = .both
                group.isRemovedOnCompletion = false
                blob.add(group, forKey: "fall")
                DispatchQueue.main.asyncAfter(deadline: .now() + duration + delay + 0.05) { [weak blob] in
                    blob?.removeFromSuperlayer()
                }
            }
        }
        groundAmount = min(1, groundAmount + min(0.06, total / 9000))
    }

    private static func chunkPath(size: CGFloat) -> CGPath {
        let path = CGMutablePath()
        let lobes = Int.random(in: 3...5)
        for _ in 0..<lobes {
            let r = size * CGFloat.random(in: 0.45...0.7)
            let c = CGPoint(x: CGFloat.random(in: -size * 0.35...size * 0.35), y: CGFloat.random(in: -size * 0.25...size * 0.25))
            path.addEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
        }
        return path
    }

    // MARK: Snowplow

    private func runPlow(on stage: Stage, completion: @escaping () -> Void) {
        let width = stage.screenFrame.width
        let size = CGSize(width: 132, height: 62)
        let plow = CALayer()
        plow.contents = Self.plowImage
        plow.contentsGravity = .resize
        plow.bounds = CGRect(origin: .zero, size: size)
        plow.anchorPoint = CGPoint(x: 0.5, y: 0)
        plow.position = CGPoint(x: -size.width, y: -1)
        plow.shadowColor = NSColor.black.cgColor
        plow.shadowOpacity = 0.25
        plow.shadowRadius = 3
        plow.shadowOffset = CGSize(width: 0, height: -1)

        let spray = CAEmitterLayer()
        spray.emitterPosition = CGPoint(x: size.width * 0.97, y: size.height * 0.22)
        spray.emitterShape = .point
        let flake = CAEmitterCell()
        flake.contents = Self.sprayImage
        flake.birthRate = 70
        flake.lifetime = 0.9
        flake.velocity = 120
        flake.velocityRange = 60
        flake.emissionLongitude = .pi / 3
        flake.emissionRange = .pi / 5
        flake.yAcceleration = -320
        flake.scale = 0.5
        flake.scaleRange = 0.3
        flake.alphaSpeed = -0.9
        spray.emitterCells = [flake]
        spray.frame = plow.bounds
        plow.addSublayer(spray)
        stage.root.addSublayer(plow)
        stage.plow = plow

        let speed: CGFloat = 150
        let start = -size.width, end = width + size.width
        let duration = Double((end - start) / speed)

        // The pile disappears right behind the blade.
        func clearMask() -> CALayer {
            let mask = CALayer()
            mask.backgroundColor = NSColor.white.cgColor
            mask.bounds = CGRect(x: 0, y: 0, width: width, height: stage.screenFrame.height)
            mask.anchorPoint = CGPoint(x: 0, y: 0)
            mask.position = CGPoint(x: 0, y: 0)
            let move = CABasicAnimation(keyPath: "position.x")
            let bladeOffset = size.width * 0.42
            move.fromValue = start + bladeOffset
            move.toValue = end + bladeOffset
            move.duration = duration
            move.fillMode = .forwards
            move.isRemovedOnCompletion = false
            mask.add(move, forKey: "clear")
            return mask
        }
        stage.ground.mask = clearMask()
        stage.groundShade.mask = clearMask()

        CATransaction.begin()
        CATransaction.setCompletionBlock {
            MainActor.assumeIsolated {
                plow.removeFromSuperlayer()
                completion()
            }
        }
        let drive = CABasicAnimation(keyPath: "position.x")
        drive.fromValue = start
        drive.toValue = end
        drive.duration = duration
        drive.fillMode = .forwards
        drive.isRemovedOnCompletion = false
        plow.add(drive, forKey: "drive")
        let bounce = CAKeyframeAnimation(keyPath: "position.y")
        bounce.values = [-1, 0.5, -1, 0, -1]
        bounce.duration = 0.6
        bounce.repeatCount = .infinity
        plow.add(bounce, forKey: "bounce")
        CATransaction.commit()
    }

    // MARK: Images

    nonisolated static let plowImage: CGImage? = drawImage(size: CGSize(width: 132, height: 62)) { ctx in
        let yellow = CGColor(red: 1, green: 0.78, blue: 0.12, alpha: 1)
        let yellowDark = CGColor(red: 0.88, green: 0.6, blue: 0.05, alpha: 1)
        let dark = CGColor(gray: 0.13, alpha: 1)

        // Snow heap pushed ahead of the blade.
        ctx.setFillColor(CGColor(red: 0.97, green: 0.98, blue: 1, alpha: 1))
        ctx.fillEllipse(in: CGRect(x: 108, y: 0, width: 26, height: 20))
        ctx.fillEllipse(in: CGRect(x: 118, y: 2, width: 14, height: 22))
        ctx.setFillColor(CGColor(red: 0.8, green: 0.86, blue: 0.95, alpha: 1))
        ctx.fillEllipse(in: CGRect(x: 112, y: 0, width: 20, height: 8))

        // Exhaust.
        ctx.setFillColor(CGColor(gray: 0.35, alpha: 1))
        ctx.fill(CGRect(x: 20, y: 34, width: 4, height: 20))
        ctx.fill(CGRect(x: 19, y: 52, width: 6, height: 3))

        // Body.
        ctx.setFillColor(yellow)
        ctx.addPath(CGPath(roundedRect: CGRect(x: 8, y: 14, width: 92, height: 22), cornerWidth: 5, cornerHeight: 5, transform: nil))
        ctx.fillPath()
        ctx.setFillColor(yellowDark)
        ctx.fill(CGRect(x: 8, y: 14, width: 92, height: 5))

        // Cabin.
        ctx.setFillColor(yellow)
        ctx.addPath(CGPath(roundedRect: CGRect(x: 30, y: 32, width: 42, height: 26), cornerWidth: 6, cornerHeight: 6, transform: nil))
        ctx.fillPath()
        ctx.setFillColor(CGColor(red: 0.62, green: 0.84, blue: 1, alpha: 1))
        ctx.addPath(CGPath(roundedRect: CGRect(x: 36, y: 38, width: 30, height: 15), cornerWidth: 3, cornerHeight: 3, transform: nil))
        ctx.fillPath()
        ctx.setFillColor(CGColor(gray: 1, alpha: 0.55))
        ctx.move(to: CGPoint(x: 40, y: 38)); ctx.addLine(to: CGPoint(x: 47, y: 53)); ctx.addLine(to: CGPoint(x: 51, y: 53)); ctx.addLine(to: CGPoint(x: 44, y: 38))
        ctx.fillPath()

        // Beacon.
        ctx.setFillColor(CGColor(red: 1, green: 0.42, blue: 0.08, alpha: 1))
        ctx.addPath(CGPath(roundedRect: CGRect(x: 46, y: 57, width: 10, height: 5), cornerWidth: 2, cornerHeight: 2, transform: nil))
        ctx.fillPath()

        // Hazard stripes on the body.
        ctx.saveGState()
        ctx.clip(to: CGRect(x: 74, y: 22, width: 24, height: 10))
        ctx.setFillColor(dark)
        for i in stride(from: 66, to: 104, by: 8) {
            ctx.move(to: CGPoint(x: CGFloat(i), y: 22)); ctx.addLine(to: CGPoint(x: CGFloat(i + 4), y: 22))
            ctx.addLine(to: CGPoint(x: CGFloat(i + 14), y: 32)); ctx.addLine(to: CGPoint(x: CGFloat(i + 10), y: 32))
            ctx.fillPath()
        }
        ctx.restoreGState()

        // Arm and blade.
        ctx.setFillColor(CGColor(gray: 0.3, alpha: 1))
        ctx.fill(CGRect(x: 98, y: 18, width: 12, height: 5))
        ctx.setFillColor(CGColor(red: 0.95, green: 0.42, blue: 0.1, alpha: 1))
        ctx.move(to: CGPoint(x: 106, y: 3))
        ctx.addQuadCurve(to: CGPoint(x: 118, y: 36), control: CGPoint(x: 120, y: 14))
        ctx.addLine(to: CGPoint(x: 112, y: 37))
        ctx.addQuadCurve(to: CGPoint(x: 102, y: 4), control: CGPoint(x: 113, y: 16))
        ctx.closePath()
        ctx.fillPath()
        ctx.setFillColor(CGColor(gray: 0.85, alpha: 1))
        ctx.fill(CGRect(x: 101, y: 2, width: 9, height: 3))

        // Wheels.
        for cx in [CGFloat(28), 82] {
            ctx.setFillColor(dark)
            ctx.fillEllipse(in: CGRect(x: cx - 12, y: 0, width: 24, height: 24))
            ctx.setFillColor(CGColor(gray: 0.55, alpha: 1))
            ctx.fillEllipse(in: CGRect(x: cx - 5, y: 7, width: 10, height: 10))
            ctx.setFillColor(CGColor(gray: 0.3, alpha: 1))
            ctx.fillEllipse(in: CGRect(x: cx - 2, y: 10, width: 4, height: 4))
        }
    }

    nonisolated static let sprayImage: CGImage? = drawImage(size: CGSize(width: 12, height: 12)) { ctx in
        ctx.setFillColor(CGColor(gray: 1, alpha: 1))
        ctx.fillEllipse(in: CGRect(x: 1, y: 1, width: 10, height: 10))
    }

    nonisolated static let snowballImage: CGImage? = drawImage(size: CGSize(width: 40, height: 40)) { ctx in
        let colors = [CGColor(gray: 1, alpha: 1), CGColor(red: 0.93, green: 0.95, blue: 0.99, alpha: 1),
                      CGColor(red: 0.74, green: 0.8, blue: 0.92, alpha: 1)] as CFArray
        guard let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 0.55, 1]) else { return }
        ctx.addEllipse(in: CGRect(x: 2, y: 2, width: 36, height: 36))
        ctx.clip()
        ctx.drawRadialGradient(gradient, startCenter: CGPoint(x: 14, y: 27), startRadius: 0,
                               endCenter: CGPoint(x: 18, y: 22), endRadius: 26, options: [.drawsAfterEndLocation])
    }

    nonisolated static func drawImage(size: CGSize, scale: CGFloat = 2, _ draw: (CGContext) -> Void) -> CGImage? {
        let w = Int(size.width * scale), h = Int(size.height * scale)
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.scaleBy(x: scale, y: scale)
        draw(ctx)
        return ctx.makeImage()
    }
}

// MARK: - A snow cap on one window

private final class CapLayer: CALayer {
    private let base = CAShapeLayer()
    private let body = CAGradientLayer()
    private let bodyMask = CAShapeLayer()
    private let rim = CAShapeLayer()
    private var balls: [CALayer] = []
    private var key = ""
    private let pad: CGFloat = 8
    private let below: CGFloat = 26

    override init() {
        super.init()
        base.fillColor = NSColor.white.cgColor
        base.shadowColor = NSColor(calibratedRed: 0.15, green: 0.25, blue: 0.45, alpha: 1).cgColor
        base.shadowOpacity = 0.32
        base.shadowRadius = 2.5
        base.shadowOffset = CGSize(width: 0, height: -1)
        body.colors = [
            NSColor(calibratedRed: 0.8, green: 0.86, blue: 0.95, alpha: 1).cgColor,
            NSColor(calibratedRed: 0.95, green: 0.97, blue: 1, alpha: 1).cgColor,
            NSColor.white.cgColor,
        ]
        body.locations = [0, 0.45, 1]
        body.startPoint = CGPoint(x: 0.5, y: 0)
        body.endPoint = CGPoint(x: 0.5, y: 1)
        body.mask = bodyMask
        rim.fillColor = nil
        rim.strokeColor = NSColor(white: 1, alpha: 0.9).cgColor
        rim.lineWidth = 1
        addSublayer(base)
        addSublayer(body)
        addSublayer(rim)
    }

    override init(layer: Any) { super.init(layer: layer) }
    required init?(coder: NSCoder) { fatalError() }

    func update(frame window: CGRect, segments: [WinterScene.Segment], height: CGFloat, amount: CGFloat,
                seed: Double, cornerRadius: CGFloat, screenOrigin: CGPoint) {
        let size = CGSize(width: window.width + pad * 2, height: below + height + 30)
        frame = CGRect(x: window.minX - pad - screenOrigin.x, y: window.maxY - below - screenOrigin.y,
                       width: size.width, height: size.height)
        // Segments relative to the window's left edge; the path only changes when its shape does.
        let local = segments.map { WinterScene.Segment(a: $0.a - window.minX, b: $0.b - window.minX, leftEdge: $0.leftEdge, rightEdge: $0.rightEdge) }
        let newKey = "\(Int(window.width))|\(Int(height * 2))|" + local.map { "\(Int($0.a)),\(Int($0.b)),\($0.leftEdge),\($0.rightEdge)" }.joined(separator: ";")
        guard newKey != key else { return }
        key = newKey

        let (path, top) = Self.path(segments: local, width: window.width, pad: pad, base: below,
                                    height: height, seed: seed, corner: cornerRadius)
        for layer in [base, body, bodyMask, rim] as [CALayer] { layer.frame = bounds }
        base.path = path
        base.shadowPath = path
        bodyMask.path = path
        rim.path = Self.rimPath(segments: local, pad: pad, top: top)

        // Snowballs on wide windows once enough snow has fallen.
        let wanted = amount < 0.55 ? 0 : (window.width > 900 ? 2 : window.width > 420 ? 1 : 0)
        var rng = SeededRandom(seed: seed)
        var positions: [(CGFloat, CGFloat)] = []
        for _ in 0..<wanted {
            positions.append((window.width * CGFloat(rng.next(0.18, 0.82)), CGFloat(rng.next(6.5, 9.5))))
        }
        while balls.count < positions.count {
            let ball = CALayer()
            ball.contents = WinterScene.snowballImage
            ball.shadowColor = NSColor(calibratedRed: 0.15, green: 0.25, blue: 0.45, alpha: 1).cgColor
            ball.shadowOpacity = 0.3
            ball.shadowRadius = 1.5
            ball.shadowOffset = CGSize(width: 0, height: -1)
            addSublayer(ball)
            balls.append(ball)
            let pop = CABasicAnimation(keyPath: "transform.scale")
            pop.fromValue = 0.1
            pop.toValue = 1
            pop.duration = 0.45
            pop.timingFunction = CAMediaTimingFunction(controlPoints: 0.3, 1.5, 0.6, 1)
            ball.add(pop, forKey: "pop")
        }
        while balls.count > positions.count { balls.removeLast().removeFromSuperlayer() }
        for (ball, (x, r)) in zip(balls, positions) {
            let visible = local.contains { x - r >= $0.a && x + r <= $0.b }
            ball.isHidden = !visible
            let y = (top(x) ?? below) + r * 0.75
            ball.frame = CGRect(x: x + pad - r, y: y - r, width: r * 2, height: r * 2)
        }
    }

    /// The bumpy snow shape, and a function giving its top at a given x (window-local).
    private static func path(segments: [WinterScene.Segment], width: CGFloat, pad: CGFloat, base: CGFloat,
                             height h: CGFloat, seed: Double, corner r: CGFloat) -> (CGPath, (CGFloat) -> CGFloat?) {
        let path = CGMutablePath()
        let sink: CGFloat = 2.5
        func drop(_ x: CGFloat, _ seg: WinterScene.Segment) -> CGFloat {
            var d: CGFloat = 0
            if seg.leftEdge, x < r { let k = r - x; d = r - sqrt(max(0, r * r - k * k)) }
            if seg.rightEdge, width - x < r { let k = r - (width - x); d = max(d, r - sqrt(max(0, r * r - k * k))) }
            return min(d, r)
        }
        func thickness(_ x: CGFloat, _ seg: WinterScene.Segment) -> CGFloat {
            let t = Double(x)
            let bump = 0.8 + 0.1 * sin(t * 0.043 + seed) + 0.07 * sin(t * 0.11 + seed * 1.7) + 0.03 * sin(t * 0.27 + seed * 2.9)
            var taper: CGFloat = 1
            let edge = min(seg.leftEdge ? x : .greatestFiniteMagnitude, seg.rightEdge ? width - x : .greatestFiniteMagnitude)
            if edge < 24 { taper = 0.3 + 0.7 * smoothstep(max(0, edge) / 24) }
            return h * CGFloat(bump) * taper
        }
        func topY(_ x: CGFloat, _ seg: WinterScene.Segment) -> CGFloat { base - drop(x, seg) * 0.8 + thickness(x, seg) }

        for seg in segments {
            let a = seg.leftEdge ? max(seg.a, 0) - 1.5 : seg.a
            let b = seg.rightEdge ? min(seg.b, width) + 1.5 : seg.b
            guard b - a > 3 else { continue }
            var tops: [CGPoint] = [], bottoms: [CGPoint] = []
            var x = a
            while true {
                let xi = min(x, b)
                tops.append(CGPoint(x: xi + pad, y: topY(xi, seg)))
                bottoms.append(CGPoint(x: xi + pad, y: base - drop(xi, seg) - sink))
                if xi >= b { break }
                x += 7
            }
            guard tops.count >= 2 else { continue }
            path.move(to: bottoms[0])
            if seg.leftEdge {
                path.addQuadCurve(to: tops[0], control: CGPoint(x: bottoms[0].x - 3.5, y: (bottoms[0].y + tops[0].y) / 2))
            } else {
                path.addLine(to: tops[0])
            }
            for i in 1..<tops.count {
                let p0 = tops[i - 1], p1 = tops[i]
                path.addQuadCurve(to: CGPoint(x: (p0.x + p1.x) / 2, y: (p0.y + p1.y) / 2), control: p0)
            }
            path.addLine(to: tops[tops.count - 1])
            let lastBottom = bottoms[bottoms.count - 1], lastTop = tops[tops.count - 1]
            if seg.rightEdge {
                path.addQuadCurve(to: lastBottom, control: CGPoint(x: lastBottom.x + 3.5, y: (lastBottom.y + lastTop.y) / 2))
            } else {
                path.addLine(to: lastBottom)
            }
            for p in bottoms.reversed().dropFirst() { path.addLine(to: p) }
            path.closeSubpath()
        }
        let top: (CGFloat) -> CGFloat? = { x in
            guard let seg = segments.first(where: { x >= $0.a && x <= $0.b }) else { return nil }
            return topY(x, seg)
        }
        return (path, top)
    }

    /// A thin bright line along the crest, for a bit of sparkle.
    private static func rimPath(segments: [WinterScene.Segment], pad: CGFloat, top: (CGFloat) -> CGFloat?) -> CGPath {
        let path = CGMutablePath()
        for seg in segments where seg.b - seg.a > 30 {
            var started = false
            var x = seg.a + 12
            while x < seg.b - 12 {
                if let y = top(x) {
                    let p = CGPoint(x: x + pad, y: y - 1.2)
                    if started { path.addLine(to: p) } else { path.move(to: p); started = true }
                }
                x += 7
            }
        }
        return path
    }
}

// MARK: - Window snapshot

struct WindowSnapshot {
    struct Window {
        let id: CGWindowID
        let frame: CGRect      // Cocoa global
        let order: Int         // index in the full front-to-back list
    }

    /// Normal app windows that can hold snow, front to back.
    var windows: [Window] = []
    /// Everything that can hide a cap, with its front-to-back order.
    var occluders: [(frame: CGRect, order: Int)] = []
    var dockWindows: [CGRect] = []
    var dockVisible: Bool { !dockWindows.isEmpty }

    @MainActor static var lastDockVisible = false

    @MainActor
    static func take() -> WindowSnapshot {
        var snapshot = WindowSnapshot()
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        let ownPID = ProcessInfo.processInfo.processIdentifier
        // Windows sitting under the menu bar (zoomed or full screen) don't get caps.
        let menuBarTops = NSScreen.screens.map { ($0.frame, $0.visibleFrame.maxY) }
        guard let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]] else { return snapshot }
        for (order, entry) in info.enumerated() {
            let pid = entry[kCGWindowOwnerPID as String] as? pid_t ?? 0
            let layer = entry[kCGWindowLayer as String] as? Int ?? 0
            let alpha = entry[kCGWindowAlpha as String] as? Double ?? 1
            guard pid != ownPID, alpha > 0.1,
                  let dict = entry[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: dict) else { continue }
            let frame = CGRect(x: bounds.minX, y: primaryHeight - bounds.maxY, width: bounds.width, height: bounds.height)
            let owner = entry[kCGWindowOwnerName as String] as? String ?? ""
            if owner == "Dock" {
                if layer == Int(CGWindowLevelForKey(.dockWindow)), frame.height < 260, frame.width > 60 {
                    snapshot.dockWindows.append(frame)
                }
                continue
            }
            guard layer >= 0, layer < Int(CGWindowLevelForKey(.mainMenuWindow)) else { continue }
            if frame.width >= 20, frame.height >= 20 { snapshot.occluders.append((frame, order)) }
            guard layer == 0, frame.width >= 150, frame.height >= 70 else { continue }
            let underMenuBar = menuBarTops.contains { screen, top in
                screen.contains(CGPoint(x: frame.midX, y: min(frame.maxY, screen.maxY - 1))) && frame.maxY > top - 4
            }
            guard !underMenuBar else { continue }
            snapshot.windows.append(Window(id: entry[kCGWindowNumber as String] as? CGWindowID ?? 0, frame: frame, order: order))
        }
        lastDockVisible = snapshot.dockVisible
        return snapshot
    }

    /// The x-ranges of a window's top edge that aren't covered by anything in front of it.
    func visibleTopSegments(index: Int, band: CGFloat) -> [WinterScene.Segment] {
        let window = windows[index]
        let top = window.frame.maxY
        var ranges: [(CGFloat, CGFloat)] = [(window.frame.minX, window.frame.maxX)]
        for occluder in occluders where occluder.order < window.order {
            let o = occluder.frame
            guard o.minY < top + band, o.maxY > top - 4, o.maxX > window.frame.minX, o.minX < window.frame.maxX else { continue }
            var next: [(CGFloat, CGFloat)] = []
            for (a, b) in ranges {
                if o.maxX <= a || o.minX >= b { next.append((a, b)); continue }
                if o.minX > a { next.append((a, o.minX)) }
                if o.maxX < b { next.append((o.maxX, b)) }
            }
            ranges = next
            if ranges.isEmpty { break }
        }
        return ranges.filter { $0.1 - $0.0 > 6 }.map {
            WinterScene.Segment(a: $0.0, b: $0.1,
                                leftEdge: abs($0.0 - window.frame.minX) < 0.5,
                                rightEdge: abs($0.1 - window.frame.maxX) < 0.5)
        }
    }
}

// MARK: - Dock

@MainActor
enum DockLocator {
    /// The Dock's icon shelf, in Cocoa global coordinates; only for a Dock at the bottom.
    static func frame(snapshot: WindowSnapshot) -> CGRect? {
        guard snapshot.dockVisible else { return nil }
        if AXIsProcessTrusted(), let frame = axFrame() { return frame }
        // Without accessibility access, use the Dock's own window when it hugs the icons.
        guard let window = snapshot.dockWindows.min(by: { $0.width * $0.height < $1.width * $1.height }),
              let screen = NSScreen.screens.first(where: { $0.frame.intersects(window) }),
              window.width < screen.frame.width - 40, window.height < 160, window.minY - screen.frame.minY < 20 else { return nil }
        return window
    }

    private static func axFrame() -> CGRect? {
        guard let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else { return nil }
        let app = AXUIElementCreateApplication(dock.processIdentifier)
        var children: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXChildrenAttribute as CFString, &children) == .success,
              let list = (children as? [AXUIElement])?.first(where: { role(of: $0) == kAXListRole as String }) else { return nil }
        var positionValue: CFTypeRef?, sizeValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(list, kAXPositionAttribute as CFString, &positionValue) == .success,
              AXUIElementCopyAttributeValue(list, kAXSizeAttribute as CFString, &sizeValue) == .success else { return nil }
        var position = CGPoint.zero, size = CGSize.zero
        // swiftlint:disable force_cast
        AXValueGetValue(positionValue as! AXValue, .cgPoint, &position)
        AXValueGetValue(sizeValue as! AXValue, .cgSize, &size)
        // swiftlint:enable force_cast
        guard size.width > size.height else { return nil }   // side Docks don't hold snow
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        return CGRect(x: position.x, y: primaryHeight - position.y - size.height, width: size.width, height: size.height)
    }

    private static func role(of element: AXUIElement) -> String? {
        var value: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &value)
        return value as? String
    }
}

// MARK: - Helpers

func smoothstep(_ t: CGFloat) -> CGFloat {
    let x = min(1, max(0, t))
    return x * x * (3 - 2 * x)
}

struct SeededRandom {
    private var state: UInt64
    init(seed: Double) { state = UInt64(abs(seed) * 1_000_003) &+ 0x9E37_79B9_7F4A_7C15 }
    mutating func next() -> Double {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return Double(state >> 11) / Double(1 << 53)
    }
    mutating func next(_ low: Double, _ high: Double) -> Double { low + (high - low) * next() }
}
