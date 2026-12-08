import AppKit
import Observation
import OSLog
import ScreenCaptureKit
import SwiftUI

/// The Face ID panel that grows out of the notch, the way Face ID looks on an iPhone:
/// - locked: the notch sits closed (with a small lock and face beside it, if asked for);
/// - looking: it drops open into a black panel with the Face ID face, gently breathing;
/// - recognised: the face's corners close into a ring, a check mark draws in, and the panel folds back
///   into the notch — about a second in all, while the Mac opens underneath;
/// - not recognised: the face shakes its head; pointing at the notch (or any key) looks again.
/// Unlocking with Touch ID, the password or a Watch plays the same open-and-check on its way out.
enum FaceIDTint: String, CaseIterable, Identifiable {
    case green, accent, white
    var id: String { rawValue }
    var title: String {
        switch self {
        case .green: "Yeşil"
        case .accent: "Vurgu rengi"
        case .white: "Beyaz"
        }
    }
    var color: Color {
        switch self {
        case .green: Color(red: 0.2, green: 0.85, blue: 0.4)
        case .accent: Color(nsColor: .controlAccentColor)
        case .white: .white
        }
    }
}

@MainActor
@Observable
final class FaceIDModel {
    enum Phase: Equatable { case hidden, closed, scanning, success, failed }
    var phase: Phase = .hidden
    /// A word under the face while face unlock is at work.
    var caption: String?
    var tint: FaceIDTint = .green
    var notch = CGSize(width: 190, height: 32)
    /// The small lock and face beside the closed notch.
    var showsFlanks = false
    /// Pointing at the notch / tapping it asks for another look.
    @ObservationIgnored var onActivate: (() -> Void)?

    var isOpen: Bool { phase == .scanning || phase == .success || phase == .failed }
}

/// Sizes and timings (the open panel's proportions follow the notch, like Face ID's on a phone).
enum FaceIDLayout {
    static let openSize = CGSize(width: 224, height: 196)
    static let glyphSize: CGFloat = 78
    static let closedTopRadius: CGFloat = 7
    static let closedBottomRadius: CGFloat = 11
    static let openTopRadius: CGFloat = 15
    static let openBottomRadius: CGFloat = 58
    static let flankWidth: CGFloat = 34
    static let shadowPadding: CGFloat = 26

    static let open = Animation.spring(response: 0.42, dampingFraction: 0.74)
    static let close = Animation.spring(response: 0.36, dampingFraction: 1)
    /// Recognised → panel starts folding back.
    static let successHold: TimeInterval = 0.56
    /// Folding back takes about this long.
    static let collapse: TimeInterval = 0.38
    static let failureHold: TimeInterval = 1.6

    static func windowSize(notch: CGSize) -> CGSize {
        let width = max(openSize.width, notch.width + flankWidth * 2) + openTopRadius * 2 + shadowPadding * 2
        return CGSize(width: width, height: openSize.height + shadowPadding)
    }
}

@MainActor
final class FaceIDController {
    private let settings: AppSettings
    private let model = FaceIDModel()
    private var panel: LockScreenPanel?
    private var attached = false
    private var observers: [NSObjectProtocol] = []
    private var work: [DispatchWorkItem] = []
    private(set) var isLocked = false
    /// When the face last opened the Mac — its own check mark is already playing.
    private var faceSucceededAt = Date.distantPast

    /// Face unlock wants another look (the notch was pointed at or tapped on the lock screen).
    var onActivate: (() -> Void)? {
        get { model.onActivate }
        set { model.onActivate = newValue }
    }

    nonisolated static let log = Logger(subsystem: "app.islet.Islet", category: "faceid")

    init(settings: AppSettings) {
        self.settings = settings
    }

    func start() {
        let center = DistributedNotificationCenter.default()
        observers.append(center.addObserver(forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.locked() }
        })
        observers.append(center.addObserver(forName: .init("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.unlocked() }
        })
        if SessionState.isScreenLocked { locked() }
    }

    /// The notch shows on the lock screen when the animation asks for it, and always while face unlock is on.
    private var showsOnLockScreen: Bool {
        (settings.faceIDEnabled && settings.faceIDOnLockScreen) || settings.faceUnlockEnabled
    }

    // MARK: Events

    private func locked() {
        isLocked = true
        cancelWork()
        guard showsOnLockScreen else { hide(); return }
        show(onLockScreen: true)
        model.caption = nil
        model.phase = .closed
    }

    /// Follows face unlock on the lock screen.
    func faceUnlockStatus(_ status: FaceUnlock.Status) {
        guard isLocked else { return }
        if panel == nil || !attached {
            guard status == .scanning || status == .waitingBlink else { return }
            show(onLockScreen: true)
            model.phase = .closed
        }
        switch status {
        case .scanning, .waitingBlink:
            cancelWork()
            withAnimation(FaceIDLayout.open) {
                model.phase = .scanning
                model.caption = status == .waitingBlink ? "Açmak için göz kırp" : nil
            }
        case .recognised:
            cancelWork()
            faceSucceededAt = Date()
            succeed()
        case .notRecognised:
            cancelWork()
            withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                model.phase = .failed
                model.caption = "Tanınmadı"
            }
            after(FaceIDLayout.failureHold) { [weak self] in
                guard let self, self.model.phase == .failed else { return }
                withAnimation(FaceIDLayout.close) {
                    self.model.phase = .closed
                    self.model.caption = nil
                }
            }
        case .idle, .watching:
            guard model.phase == .scanning else { return }
            withAnimation(FaceIDLayout.close) {
                model.phase = .closed
                model.caption = nil
            }
        }
    }

    private func unlocked() {
        let wasLocked = isLocked
        isLocked = false
        panel?.ignoresMouseEvents = true
        model.showsFlanks = false
        // The face opened it: its check mark is already playing; let it fold away on its own.
        if Date().timeIntervalSince(faceSucceededAt) < 4 {
            if model.phase == .closed || model.phase == .hidden { hide() }
            return
        }
        guard settings.faceIDEnabled, wasLocked, panel != nil || Self.notchScreen != nil else { hide(); return }
        playUnlock()
    }

    /// The open-and-check (after Touch ID or the password; also Settings' "Önizle" button).
    func playUnlock() {
        cancelWork()
        if panel == nil || model.phase == .hidden {
            show(onLockScreen: false)
            model.phase = .closed
        }
        model.caption = nil
        Self.log.notice("unlock animation")
        after(0.02) { [weak self] in
            withAnimation(FaceIDLayout.open) { self?.model.phase = .scanning }
        }
        after(0.24) { [weak self] in self?.succeed() }
    }

    /// Ring and check mark, then folds back into the notch — about a second from start to finish.
    private func succeed() {
        withAnimation(.spring(response: 0.3, dampingFraction: 0.75)) {
            model.phase = .success
            model.caption = nil
            model.showsFlanks = false
        }
        NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
        if settings.faceIDSound { NSSound(named: "Pop")?.play() }
        after(FaceIDLayout.successHold) { [weak self] in
            guard let self, self.model.phase == .success else { return }
            withAnimation(FaceIDLayout.close) { self.model.phase = .closed }
            self.after(FaceIDLayout.collapse) { [weak self] in
                guard let self else { return }
                // Still locked (the password didn't go through yet): stay closed in the notch.
                if !self.isLocked { self.hide() }
            }
        }
    }

    // MARK: Panel

    private func show(onLockScreen: Bool) {
        guard let screen = Self.notchScreen else { return }
        model.tint = settings.faceIDTint
        model.notch = NotchGeometry.compute(for: screen, settings: settings).notchSize
        model.showsFlanks = onLockScreen && settings.faceIDEnabled && settings.faceIDOnLockScreen
        let size = FaceIDLayout.windowSize(notch: model.notch)
        let frame = NSRect(x: screen.frame.midX - size.width / 2, y: screen.frame.maxY - size.height,
                           width: size.width, height: size.height)
        let panel = self.panel ?? LockScreenPanel(frame: frame, interactive: false)
        panel.setFrame(frame, display: false)
        if !(panel.contentView is FirstClickHostingView<FaceIDPanelView>) {
            // Sized before it goes in: a hosting view that starts out at zero size and has its own sizing
            // turned off never draws anything (the panel stayed empty on the lock screen).
            let host = FirstClickHostingView(rootView: FaceIDPanelView(model: model))
            host.frame = NSRect(origin: .zero, size: frame.size)
            host.autoresizingMask = [.width, .height]
            panel.contentView = host
        }
        // Only on the lock screen does it answer the pointer (to look again); on the desktop it lets clicks through.
        panel.ignoresMouseEvents = !onLockScreen
        if onLockScreen, !attached {
            LockScreenSpace.shared.attach(panel)
            attached = true
        }
        panel.alphaValue = 1
        panel.orderFrontRegardless()
        self.panel = panel
    }

    private func hide() {
        cancelWork()
        model.phase = .hidden
        model.caption = nil
        guard let panel else { return }
        if attached {
            LockScreenSpace.shared.detach(panel)
            attached = false
        }
        panel.orderOut(nil)
    }

    private static var notchScreen: NSScreen? {
        NSScreen.screens.first(where: \.hasHardwareNotch) ?? NSScreen.screens.first
    }

    // MARK: Timing

    private func after(_ seconds: TimeInterval, _ body: @escaping @MainActor () -> Void) {
        let item = DispatchWorkItem { MainActor.assumeIsolated { body() } }
        work.append(item)
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: item)
    }

    private func cancelWork() {
        work.forEach { $0.cancel() }
        work.removeAll()
    }

    // MARK: Debug

    /// Films the unlock animation frame by frame (islet://debug/faceid-film, IsletDebug only): plays it at the
    /// notch like Settings' "Önizle" and takes only the panel's own window; writes faceid-film-NN.png and the
    /// times they were taken. (Below the wallpaper the window counts as covered and isn't drawn at all.)
    static func debugFilm(settings: AppSettings, folder: URL) async {
        let film = FaceIDController(settings: settings)
        film.show(onLockScreen: false)
        film.model.phase = .closed
        guard let panel = film.panel else { return }
        try? await Task.sleep(for: .milliseconds(400))
        guard let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false),
              let window = content.windows.first(where: { $0.windowID == CGWindowID(panel.windowNumber) }) else { return }
        let config = SCStreamConfiguration()
        config.width = Int(panel.frame.width * 2)
        config.height = Int(panel.frame.height * 2)
        config.showsCursor = false
        // Only this window, as composited on its display (a lock-screen-capable window can't be taken on its own).
        guard let display = content.displays.first(where: { $0.frame.intersects(window.frame) }) else { return }
        let filter = SCContentFilter(display: display, including: [window])
        config.sourceRect = CGRect(x: window.frame.minX - display.frame.minX, y: window.frame.minY - display.frame.minY,
                                   width: window.frame.width, height: window.frame.height)
        panel.contentView?.layoutSubtreeIfNeeded()
        panel.display()
        var times: [String] = [String(format: "visible %@ occlusion-visible %@ level %d content %@ window %@ onscreen %@",
                                      panel.isVisible ? "yes" : "no", panel.occlusionState.contains(.visible) ? "yes" : "no",
                                      panel.level.rawValue, NSStringFromRect(panel.contentView?.frame ?? .zero),
                                      NSStringFromRect(window.frame), window.isOnScreen ? "yes" : "no")]
        let start = Date()
        film.playUnlock()
        var index = 0
        while Date().timeIntervalSince(start) < 1.7 {
            let at = Date().timeIntervalSince(start)
            if let image = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config) {
                try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?
                    .write(to: folder.appendingPathComponent(String(format: "faceid-film-%02d.png", index)))
                times.append(String(format: "%02d %.2f %@", index, at, "\(film.model.phase)"))
                index += 1
            }
            try? await Task.sleep(for: .milliseconds(60))
        }
        times.append(String(format: "hidden at end: %@", film.panel?.isVisible == false ? "yes" : "no"))
        try? times.joined(separator: "\n").write(to: folder.appendingPathComponent("faceid-film.txt"), atomically: true, encoding: .utf8)
        film.hide()
        panel.close()
    }

    /// Pictures of the panel's states, drawn off screen (islet://debug/faceid-shots).
    func debugShots(folder: URL) {
        let shots: [(String, FaceIDModel.Phase, Bool)] = [
            ("faceid-closed", .closed, true), ("faceid-scanning", .scanning, false),
            ("faceid-success", .success, false), ("faceid-failed", .failed, false),
        ]
        let notch = Self.notchScreen.map { NotchGeometry.compute(for: $0, settings: settings).notchSize } ?? model.notch
        for (name, phase, flanks) in shots {
            let shot = FaceIDModel()
            shot.notch = notch
            shot.tint = settings.faceIDTint
            shot.showsFlanks = flanks
            shot.phase = phase
            shot.caption = phase == .failed ? "Tanınmadı" : nil
            let size = FaceIDLayout.windowSize(notch: notch)
            let view = FaceIDPanelView(model: shot, settled: true)
                .frame(width: size.width, height: size.height)
                .background(Color(white: 0.45))
            let renderer = ImageRenderer(content: view)
            renderer.scale = 2
            if let image = renderer.cgImage {
                try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?
                    .write(to: folder.appendingPathComponent("\(name).png"))
            }
        }
    }
}

// MARK: - Drawing

struct FaceIDPanelView: View {
    var model: FaceIDModel
    /// Draw the end state of each phase at once (for still pictures).
    var settled = false

    @State private var hovering = false
    @State private var breatheDim = false
    @State private var breathing: Task<Void, Never>?

    private var open: Bool { model.isOpen }

    private var bodySize: CGSize {
        let notch = model.notch
        switch model.phase {
        case .hidden:
            return notch
        case .closed:
            return model.showsFlanks ? CGSize(width: notch.width + FaceIDLayout.flankWidth * 2, height: notch.height) : notch
        case .scanning, .success, .failed:
            return CGSize(width: max(FaceIDLayout.openSize.width, notch.width + 24), height: FaceIDLayout.openSize.height)
        }
    }

    private var topRadius: CGFloat { open ? FaceIDLayout.openTopRadius : FaceIDLayout.closedTopRadius }
    private var bottomRadius: CGFloat { open ? FaceIDLayout.openBottomRadius : FaceIDLayout.closedBottomRadius }

    var body: some View {
        let size = bodySize
        let bump: CGFloat = hovering && !open && model.phase == .closed ? 4 : 0
        ZStack(alignment: .top) {
            NotchIsland(topRadius: topRadius, bottomRadius: bottomRadius)
                .fill(Color.black)
                .frame(width: size.width + topRadius * 2 + bump, height: size.height + bump)
                .shadow(color: .black.opacity(open ? 0.35 : 0), radius: 10, y: 4)

            if model.phase == .closed, model.showsFlanks {
                flanks
                    .frame(width: size.width, height: model.notch.height)
                    .transition(.opacity)
            }

            VStack(spacing: 10) {
                FaceIDGlyph(phase: model.phase, tint: model.tint.color, settled: settled)
                    .frame(width: FaceIDLayout.glyphSize, height: FaceIDLayout.glyphSize)
                    .scaleEffect(breatheDim ? 0.96 : 1)
                    .opacity(breatheDim ? 0.62 : 1)
                Text(model.caption ?? " ")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(model.phase == .failed ? Color(red: 1, green: 0.42, blue: 0.38) : .white.opacity(0.75))
                    .opacity(model.caption == nil ? 0 : 1)
            }
            .padding(.top, model.notch.height + 22)
            // The face melts into the notch as it closes, instead of being cut off by the shrinking shape.
            .blur(radius: open ? 0 : 30)
            .opacity(open ? 1 : 0)
            .scaleEffect(open ? 1 : 0.3, anchor: .top)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .opacity(model.phase == .hidden ? 0 : 1)
        .contentShape(NotchHitShape(width: size.width + topRadius * 2, height: size.height))
        .onHover { inside in
            withAnimation(.easeOut(duration: 0.18)) { hovering = inside }
            if inside { activate() }
        }
        .onTapGesture { activate() }
        .onChange(of: model.phase) { _, phase in breathe(phase == .scanning) }
        .onAppear { breathe(model.phase == .scanning && !settled) }
        .onDisappear { breathing?.cancel() }
    }

    private var flanks: some View {
        HStack {
            Image(systemName: "lock.fill")
                .font(.system(size: 12, weight: .semibold))
                .frame(width: FaceIDLayout.flankWidth)
            Spacer(minLength: 0)
            Image(systemName: "faceid")
                .font(.system(size: 14, weight: .medium))
                .frame(width: FaceIDLayout.flankWidth)
        }
        .foregroundStyle(.white.opacity(0.9))
    }

    private func activate() {
        guard model.phase == .closed || model.phase == .failed else { return }
        model.onActivate?()
    }

    /// Breathes while looking, like it's waiting for you.
    private func breathe(_ on: Bool) {
        breathing?.cancel()
        breathing = nil
        guard on else {
            if breatheDim { withAnimation(.easeOut(duration: 0.18)) { breatheDim = false } }
            return
        }
        breathing = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(450))
            while !Task.isCancelled {
                withAnimation(.easeInOut(duration: 0.42)) { breatheDim = true }
                try? await Task.sleep(for: .milliseconds(470))
                guard !Task.isCancelled else { break }
                withAnimation(.easeInOut(duration: 0.42)) { breatheDim = false }
                try? await Task.sleep(for: .milliseconds(470))
            }
        }
    }
}

/// The Face ID face: four corner brackets around two eyes, a nose and a smile. On success the corners
/// round off and close into a ring while the face gives way to a check mark; on failure it shakes its head.
private struct FaceIDGlyph: View {
    let phase: FaceIDModel.Phase
    let tint: Color
    let settled: Bool

    @State private var ring: CGFloat
    @State private var check: CGFloat
    @State private var shake: CGFloat = 0

    init(phase: FaceIDModel.Phase, tint: Color, settled: Bool) {
        self.phase = phase
        self.tint = tint
        self.settled = settled
        let done: CGFloat = settled && phase == .success ? 1 : 0
        _ring = State(initialValue: done)
        _check = State(initialValue: done)
    }

    var body: some View {
        let failed = phase == .failed
        let color: Color = failed ? Color(red: 1, green: 0.42, blue: 0.38) : .white
        ZStack {
            FaceFrame(ring: ring)
                .stroke(ring > 0.5 ? tint : color, style: StrokeStyle(lineWidth: 4.5, lineCap: .round))
            FaceFeatures()
                .stroke(color, style: StrokeStyle(lineWidth: 4.5, lineCap: .round, lineJoin: .round))
                .scaleEffect(1 - ring * 0.5)
                .opacity(Double(1 - ring))
            CheckMark()
                .trim(from: 0, to: check)
                .stroke(tint, style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round))
                .padding(FaceIDLayout.glyphSize * 0.25)
        }
        .modifier(HeadShake(progress: shake))
        .onChange(of: phase) { _, new in play(new) }
        .onAppear { if !settled { play(phase) } }
    }

    private func play(_ phase: FaceIDModel.Phase) {
        switch phase {
        case .success:
            withAnimation(.easeInOut(duration: 0.3)) { ring = 1 }
            withAnimation(.easeOut(duration: 0.26).delay(0.2)) { check = 1 }
        case .failed:
            withAnimation(.linear(duration: 0.5)) { shake = 1 }
        case .scanning:
            // Back to the face: the panel opens from nothing, so this doesn't show.
            var reset = Transaction()
            reset.disablesAnimations = true
            withTransaction(reset) {
                ring = 0
                check = 0
                shake = 0
            }
        case .closed, .hidden:
            // Keep whatever it shows while it folds away.
            break
        }
    }
}

/// The four corners of the Face ID frame, which close into a ring as `ring` goes from 0 to 1.
private struct FaceFrame: Shape {
    var ring: CGFloat

    var animatableData: CGFloat {
        get { ring }
        set { ring = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let side = min(rect.width, rect.height)
        let box = CGRect(x: rect.midX - side / 2, y: rect.midY - side / 2, width: side, height: side).insetBy(dx: 2.5, dy: 2.5)
        let s = box.width
        let radius = s * (0.17 + 0.33 * ring)
        let straight = s - 2 * radius
        let arc = CGFloat.pi * radius / 2
        let quarter = straight + arc
        // Each corner: its arc plus a bit of the two sides next to it; the bits grow until they meet.
        let reach = straight * (0.3 + 0.7 * ring) / 2
        let piece = min(quarter, arc + 2 * reach)
        var path = Path()
        let corners: [(CGPoint, Double)] = [
            (CGPoint(x: box.maxX - radius, y: box.minY + radius), -90),
            (CGPoint(x: box.maxX - radius, y: box.maxY - radius), 0),
            (CGPoint(x: box.minX + radius, y: box.maxY - radius), 90),
            (CGPoint(x: box.minX + radius, y: box.minY + radius), 180),
        ]
        // Draw each corner on its own: from `reach` before the arc to `reach` after it.
        for (center, start) in corners {
            var corner = Path()
            let from = Angle.degrees(start)
            let to = Angle.degrees(start + 90)
            let a0 = CGPoint(x: center.x + radius * cos(from.radians), y: center.y + radius * sin(from.radians))
            let a1 = CGPoint(x: center.x + radius * cos(to.radians), y: center.y + radius * sin(to.radians))
            // Tangent directions at the arc's ends (clockwise in screen space).
            let inDir = CGPoint(x: -sin(from.radians), y: cos(from.radians))
            let outDir = CGPoint(x: -sin(to.radians), y: cos(to.radians))
            let extra = (piece - arc) / 2
            corner.move(to: CGPoint(x: a0.x - inDir.x * extra, y: a0.y - inDir.y * extra))
            corner.addLine(to: a0)
            corner.addArc(center: center, radius: radius, startAngle: from, endAngle: to, clockwise: false)
            corner.addLine(to: CGPoint(x: a1.x + outDir.x * extra, y: a1.y + outDir.y * extra))
            path.addPath(corner)
        }
        return path
    }
}

/// Eyes, nose and smile inside the frame.
private struct FaceFeatures: Shape {
    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height)
        let o = CGPoint(x: rect.midX - s / 2, y: rect.midY - s / 2)
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: o.x + x * s, y: o.y + y * s) }
        var path = Path()
        // Eyes
        path.move(to: p(0.33, 0.33)); path.addLine(to: p(0.33, 0.42))
        path.move(to: p(0.67, 0.33)); path.addLine(to: p(0.67, 0.42))
        // Nose
        path.move(to: p(0.51, 0.33)); path.addLine(to: p(0.51, 0.56)); path.addLine(to: p(0.45, 0.56))
        // Smile
        path.move(to: p(0.34, 0.67))
        path.addQuadCurve(to: p(0.66, 0.67), control: p(0.5, 0.79))
        return path
    }
}

private struct CheckMark: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY + rect.height * 0.55))
        path.addLine(to: CGPoint(x: rect.minX + rect.width * 0.38, y: rect.maxY - rect.height * 0.08))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + rect.height * 0.1))
        return path
    }
}

/// Side-to-side "no", played as `progress` goes from 0 to 1.
private struct HeadShake: GeometryEffect {
    var progress: CGFloat
    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func effectValue(size: CGSize) -> ProjectionTransform {
        let x = sin(progress * .pi * 6) * 10 * (1 - progress * 0.6)
        return ProjectionTransform(CGAffineTransform(translationX: x, y: 0))
    }
}

/// The notch grown downwards: flush with the top of the screen, with small inward curves where it meets
/// the menu bar (like the hardware notch) and rounded lower corners.
struct NotchIsland: Shape {
    var topRadius: CGFloat
    var bottomRadius: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(topRadius, bottomRadius) }
        set {
            topRadius = newValue.first
            bottomRadius = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
        let top = max(0, min(topRadius, rect.width / 4))
        let body = CGRect(x: rect.minX + top, y: rect.minY, width: rect.width - top * 2, height: rect.height)
        let bottom = max(0, min(bottomRadius, body.width / 2, body.height))
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addQuadCurve(to: CGPoint(x: body.minX, y: rect.minY + top), control: CGPoint(x: body.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: body.minX, y: body.maxY - bottom))
        path.addCurve(to: CGPoint(x: body.minX + bottom, y: body.maxY),
                      control1: CGPoint(x: body.minX, y: body.maxY - bottom * 0.45),
                      control2: CGPoint(x: body.minX + bottom * 0.45, y: body.maxY))
        path.addLine(to: CGPoint(x: body.maxX - bottom, y: body.maxY))
        path.addCurve(to: CGPoint(x: body.maxX, y: body.maxY - bottom),
                      control1: CGPoint(x: body.maxX - bottom * 0.45, y: body.maxY),
                      control2: CGPoint(x: body.maxX, y: body.maxY - bottom * 0.45))
        path.addLine(to: CGPoint(x: body.maxX, y: rect.minY + top))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY), control: CGPoint(x: body.maxX, y: rect.minY))
        path.closeSubpath()
        return path
    }
}

/// Only the panel itself (centred at the top) takes the pointer, not the empty window around it.
private struct NotchHitShape: Shape {
    let width: CGFloat
    let height: CGFloat

    func path(in rect: CGRect) -> Path {
        Path(CGRect(x: rect.midX - width / 2, y: rect.minY, width: width, height: height))
    }
}
