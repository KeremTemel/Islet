import AVFoundation
import AppKit
import ApplicationServices
import Observation
import SwiftUI

// MARK: - Enrolling and trying

/// Drives the camera window: enrolling the face (turn the head round the circle, like on an iPhone) or
/// trying the saved face to see how well it's recognised.
@MainActor
@Observable
final class FaceSessionModel {
    enum Mode { case enroll, test }

    let mode: Mode
    static let segmentCount = 36
    private(set) var segments = [Bool](repeating: false, count: FaceSessionModel.segmentCount)
    private(set) var frontalCount = 0
    private(set) var message = "Yüzünü dairenin içine getir"
    private(set) var faceVisible = false
    private(set) var finished = false
    private(set) var problem: String?
    private(set) var cameraDenied = false
    // Trying
    private(set) var score: Float = .infinity
    private(set) var shapeOK = false
    private(set) var blinked = false
    private(set) var recognised = false

    @ObservationIgnored let camera = FaceCamera()
    @ObservationIgnored let preview = CameraPreviewSink()
    @ObservationIgnored private let analysis = DispatchQueue(label: "app.islet.face.enroll", qos: .userInitiated)
    @ObservationIgnored private let analysing = NSLock()
    @ObservationIgnored private var samples: [FaceSample] = []
    @ObservationIgnored private var baselineDrops: [Double] = []
    @ObservationIgnored private var lastFrontal = Date.distantPast
    @ObservationIgnored let settings: AppSettings
    @ObservationIgnored let unlock: FaceUnlock
    @ObservationIgnored private var matcher: FaceMatcher?

    init(mode: Mode, settings: AppSettings, unlock: FaceUnlock) {
        self.mode = mode
        self.settings = settings
        self.unlock = unlock
    }

    /// Face saved, password saved, switched on: the lock screen will open with the face.
    var ready: Bool { unlock.hasTemplate && unlock.hasPassword && settings.faceUnlockEnabled }

    /// The last step after the face: the password is in, so switch face unlock on.
    func passwordSaved() {
        settings.faceUnlockEnabled = true
        message = "Hazır"
    }

    var progress: Double { Double(segments.filter { $0 }.count) / Double(segments.count) }
    var canFinish: Bool { frontalCount >= 4 && samples.count >= 8 }

    func start() {
        guard FaceIdentity.available else {
            problem = "Bu macOS sürümünde yüzleri birbirinden ayıran tanıma bulunamadı, bu yüzden yüzle kilit açma kullanılamıyor."
            return
        }
        if mode == .test {
            guard let template = FaceVault.template()?.loaded() else {
                problem = "Kayıtlı yüz yok."
                return
            }
            matcher = FaceMatcher(template: template, leniency: settings.faceUnlockLeniency, needsBlink: settings.faceUnlockBlink)
            message = "Kameraya bak ve bir kez göz kırp"
        }
        if FaceCamera.authorized {
            run()
        } else {
            FaceCamera.requestAccess { granted in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        if granted { self.run() } else { self.cameraDenied = true }
                    }
                }
            }
        }
    }

    func stop() {
        camera.stop()
    }

    private func run() {
        let enrolling = mode == .enroll
        let matcher = self.matcher
        let preview = self.preview, analysis = self.analysis, analysing = self.analysing
        camera.start { [weak self] pixels in
            // Every frame to the picture; to the face check only when it's free, so the picture stays smooth.
            preview.show(pixels)
            guard analysing.try() else { return }
            let frame = PixelBox(pixels: pixels)
            analysis.async {
                defer { analysing.unlock() }
                let sample = FaceAnalyzer.analyze(frame.pixels, withPrint: enrolling || (matcher?.wantsPrint ?? false))
                let update = matcher?.feed(sample)
                let box = SampleBox(sample: sample, update: update)
                DispatchQueue.main.async {
                    MainActor.assumeIsolated { self?.handle(box) }
                }
            }
        }
    }

    private func handle(_ box: SampleBox) {
        if mode == .test {
            faceVisible = box.sample != nil
            if let update = box.update {
                score = update.score
                shapeOK = update.shapeOK
                blinked = update.blinked
                if update.done { recognised = true }
            }
            if recognised { camera.stop() }
            message = recognised ? "Tanındı" : (faceVisible ? (blinked || !settings.faceUnlockBlink ? "Bakıyor…" : "Bir kez göz kırp") : "Yüz görünmüyor")
            return
        }
        guard !finished else { return }
        guard let sample = box.sample else {
            faceVisible = false
            message = "Yüzünü dairenin içine getir"
            return
        }
        faceVisible = true
        if sample.faceWidth < 0.17 { message = "Biraz yaklaş"; return }
        if sample.faceWidth > 0.62 { message = "Biraz uzaklaş"; return }

        if sample.frontal, baselineDrops.count < 5 { baselineDrops.append(sample.noseDrop) }
        guard !baselineDrops.isEmpty else { message = "Kameraya düz bak"; return }
        let baseline = baselineDrops.reduce(0, +) / Double(baselineDrops.count)
        // As seen in the (mirrored) preview: turning to your left fills the left of the ring.
        let dx = -sample.yaw / 0.28
        let dy = -(sample.noseDrop - baseline) / 0.14
        let reach = hypot(dx, dy)

        if sample.frontal, reach < 0.5, frontalCount < 12, sample.identity != nil, Date().timeIntervalSince(lastFrontal) > 0.3 {
            samples.append(sample)
            frontalCount += 1
            lastFrontal = Date()
        }
        if reach >= 0.55, reach < 3, sample.identity != nil {
            var angle = atan2(dy, dx)
            if angle < 0 { angle += 2 * .pi }
            let index = min(Self.segmentCount - 1, Int(angle / (2 * .pi) * Double(Self.segmentCount)))
            if !segments[index] {
                withAnimation(.easeOut(duration: 0.2)) { segments[index] = true }
                samples.append(sample)
            }
        }
        if frontalCount < 4 {
            message = "Kameraya düz bak"
        } else if progress < 0.5 {
            message = "Başını yavaşça çevirerek daireyi tamamla"
        } else {
            finish()
        }
    }

    func finish() {
        guard !finished, canFinish else { return }
        camera.stop()
        guard let template = FaceTemplate.make(from: samples) else {
            problem = "Yüz yeterince net görülemedi. Işığı arttırıp yeniden dene."
            return
        }
        if unlock.saveTemplate(template) {
            finished = true
            if unlock.hasPassword {
                settings.faceUnlockEnabled = true
                message = "Hazır"
            } else {
                message = "Yüzün kaydedildi"
            }
        } else {
            problem = "Yüz kaydı Anahtar Zinciri'ne yazılamadı."
        }
    }
}

private struct SampleBox: @unchecked Sendable {
    let sample: FaceSample?
    let update: FaceMatcher.Update?
}

private struct PixelBox: @unchecked Sendable {
    let pixels: CVPixelBuffer
}

/// Hands camera frames to the preview layer (on the main thread), straight from their IOSurface.
final class CameraPreviewSink: @unchecked Sendable {
    private let lock = NSLock()
    private weak var layer: CALayer?

    func attach(_ layer: CALayer) { lock.withLock { self.layer = layer } }

    func show(_ pixels: CVPixelBuffer) {
        guard let surface = CVPixelBufferGetIOSurface(pixels)?.takeUnretainedValue() else { return }
        let box = SurfaceBox(surface: surface)
        DispatchQueue.main.async { [weak self] in
            guard let layer = self?.lock.withLock({ self?.layer }) else { return }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer.contents = box.surface
            CATransaction.commit()
        }
    }
}

private struct SurfaceBox: @unchecked Sendable {
    let surface: IOSurface
}

/// The live camera picture, mirrored like a mirror.
struct FaceCameraPreview: NSViewRepresentable {
    let sink: CameraPreviewSink

    func makeNSView(context: Context) -> MirrorView {
        let view = MirrorView()
        sink.attach(view.picture)
        return view
    }

    func updateNSView(_ nsView: MirrorView, context: Context) {}

    final class MirrorView: NSView {
        let picture = CALayer()

        override init(frame: NSRect) {
            super.init(frame: frame)
            layer = CALayer()
            wantsLayer = true
            layer?.backgroundColor = NSColor.black.cgColor
            picture.contentsGravity = .resizeAspectFill
            layer?.addSublayer(picture)
        }

        required init?(coder: NSCoder) { fatalError() }

        override func layout() {
            super.layout()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            picture.bounds = bounds
            picture.position = CGPoint(x: bounds.midX, y: bounds.midY)
            picture.setAffineTransform(CGAffineTransform(scaleX: -1, y: 1))
            CATransaction.commit()
        }
    }
}

struct FaceSessionView: View {
    let model: FaceSessionModel
    let close: () -> Void

    var body: some View {
        VStack(spacing: 18) {
            Text(model.mode == .enroll ? "Yüzünü tanıt" : "Yüz tanımayı dene")
                .font(.title2.weight(.semibold))
            ZStack {
                FaceCameraPreview(sink: model.preview)
                    .frame(width: 230, height: 230)
                    .clipShape(Circle())
                    .overlay(Circle().strokeBorder(.white.opacity(0.15), lineWidth: 1))
                    .opacity(model.cameraDenied ? 0.2 : 1)
                ring
                if model.finished || model.recognised {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 64))
                        .foregroundStyle(.white, .green)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            .frame(width: 300, height: 300)
            .animation(.spring(response: 0.35, dampingFraction: 0.7), value: model.finished || model.recognised)

            Text(model.cameraDenied ? "Kamera izni yok. Sistem Ayarları › Gizlilik ve Güvenlik › Kamera'da Islet'i aç." : (model.problem ?? model.message))
                .font(.headline)
                .multilineTextAlignment(.center)
                .foregroundStyle(model.problem != nil || model.cameraDenied ? .orange : .primary)
                .frame(minHeight: 24)

            if model.mode == .test { testDetails }

            if model.finished || (model.mode == .test && model.recognised) {
                FaceNextStep(model: model)
            }

            HStack {
                Button(model.finished || model.recognised ? "Kapat" : "Vazgeç") { close() }
                    .keyboardShortcut(.cancelAction)
                if model.mode == .enroll, !model.finished {
                    Button("Bitir") { model.finish() }
                        .disabled(!model.canFinish)
                        .keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(28)
        .frame(width: 420)
        .onAppear { model.start() }
        .onDisappear { model.stop() }
    }

    private var ring: some View {
        RingView(model: model)
    }

    private var testDetails: some View {
        VStack(alignment: .leading, spacing: 6) {
            let closeness = model.score.isFinite ? max(0, min(1, Double(2 - model.score))) : 0
            HStack {
                Text("Benzerlik")
                Spacer()
                Text(model.score.isFinite ? (model.score <= 1 ? "yeterli" : "yetersiz") : "—")
                    .foregroundStyle(model.score <= 1 ? .green : .secondary)
            }
            ProgressView(value: closeness)
                .tint(model.score <= 1 ? .green : .orange)
            HStack(spacing: 14) {
                Label("Yüz şekli", systemImage: model.shapeOK ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(model.shapeOK ? .green : .secondary)
                Label("Göz kırpma", systemImage: model.blinked ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(model.blinked ? .green : .secondary)
            }
            .font(.callout)
        }
        .frame(width: 280)
    }
}

/// After the face: the password (if it isn't saved yet), then how to use it.
struct FaceNextStep: View {
    let model: FaceSessionModel

    var body: some View {
        if !model.unlock.hasPassword {
            VStack(alignment: .leading, spacing: 8) {
                Text("Son adım: Mac parolan")
                    .font(.headline)
                Text("Kilit ekranında parolanı senin yerine Islet yazacak. Parola yalnızca bu Mac'in Anahtar Zinciri'nde saklanır.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                FacePasswordField(unlock: model.unlock) { model.passwordSaved() }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 12))
        } else if !model.settings.faceUnlockEnabled {
            Button("Kilit ekranını yüzümle açmayı etkinleştir") { model.passwordSaved() }
                .controlSize(.large)
        } else {
            Label {
                Text("Hazır. Kilit ekranına bak ve göz kırp: seni tanıyınca çentikte onay çıkar ve Mac açılır. Bir tuşa basarsan ya da kapağı açarsan göz kırpmanı da beklemez.")
                    .fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: "lock.open.fill").foregroundStyle(.green)
            }
            .font(.callout)
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.green.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
        }
    }
}

private struct RingView: View {
    let model: FaceSessionModel

    var body: some View {
        ZStack {
            ForEach(0..<FaceSessionModel.segmentCount, id: \.self) { i in
                let angle = (Double(i) + 0.5) / Double(FaceSessionModel.segmentCount) * 360
                let on = model.mode == .enroll ? (model.finished || model.segments[i]) : model.recognised
                Capsule()
                    .fill(on ? Color.green : Color.secondary.opacity(model.faceVisible ? 0.55 : 0.25))
                    .frame(width: 3.5, height: on ? 17 : 12)
                    .offset(y: -135)
                    .rotationEffect(.degrees(90 - angle))
            }
        }
    }
}

/// The small window the camera runs in.
@MainActor
enum FaceSessionWindow {
    private static var window: NSWindow?
    private static var model: FaceSessionModel?
    private static var closeObserver: NSObjectProtocol?

    static func show(_ mode: FaceSessionModel.Mode, settings: AppSettings, unlock: FaceUnlock) {
        close()
        let model = FaceSessionModel(mode: mode, settings: settings, unlock: unlock)
        let view = FaceSessionView(model: model) { close() }
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 420, height: 600), styleMask: [.titled, .closable],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.title = mode == .enroll ? "Yüzünü tanıt" : "Yüz tanımayı dene"
        window.contentView = NSHostingView(rootView: view)
        window.center()
        window.level = .floating
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        if let closeObserver { NotificationCenter.default.removeObserver(closeObserver) }
        // Closing the window always turns the camera off, whichever window it was.
        closeObserver = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { [weak model] _ in
            MainActor.assumeIsolated {
                model?.stop()
                guard Self.model === model else { return }
                Self.model = nil
                Self.window = nil
            }
        }
        self.window = window
        self.model = model
    }

    static func close() {
        model?.stop()
        window?.close()
        window = nil
        model = nil
    }
}

// MARK: - Settings

/// The login password, typed once: checked against this Mac's account, then kept in the keychain.
struct FacePasswordField: View {
    let unlock: FaceUnlock
    var onSaved: () -> Void = {}
    @State private var password = ""
    @State private var checking = false
    @State private var problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                SecureField("Mac parolası", text: $password, prompt: Text("Mac giriş parolan"))
                    .textFieldStyle(.roundedBorder)
                    .labelsHidden()
                    .frame(width: 220)
                    .onSubmit(save)
                Button(checking ? "Bakılıyor…" : "Kaydet", action: save)
                    .disabled(password.isEmpty || checking)
            }
            if let problem {
                Text(problem).font(.caption).foregroundStyle(.orange)
            }
        }
    }

    private func save() {
        let candidate = password
        guard !candidate.isEmpty, !checking else { return }
        checking = true
        problem = nil
        Task.detached {
            let ok = FaceUnlock.verify(candidate)
            await MainActor.run {
                checking = false
                if ok, unlock.savePassword(candidate) {
                    password = ""
                    onSaved()
                } else {
                    problem = ok ? "Anahtar Zinciri'ne kaydedilemedi." : "Bu, bu Mac'teki hesabının parolası değil."
                }
            }
        }
    }
}

struct FaceUnlockSection: View {
    @Bindable var settings: AppSettings
    let unlock: FaceUnlock
    @State private var confirmDelete = false
    @State private var canType = AXIsProcessTrusted()

    private var missing: String? {
        if !unlock.hasTemplate { return "1. adım: yüzünü tanıt" }
        if !unlock.hasPassword { return "2. adım: Mac parolanı kaydet" }
        if !canType { return "Erişilebilirlik izni gerekli" }
        if !FaceCamera.authorized { return "Kamera izni gerekli" }
        if !settings.faceUnlockEnabled { return "Kapalı" }
        return nil
    }

    var body: some View {
        Section {
            LabeledContent("Durum") {
                if let missing {
                    Text(missing).foregroundStyle(.orange)
                } else {
                    Label("Hazır: kilit ekranı yüzünle açılır", systemImage: "checkmark.seal.fill").foregroundStyle(.green)
                }
            }
            if let notice = unlock.notice {
                Label(notice, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
            }
            if !canType {
                LabeledContent {
                    Button("Aç…") {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
                    }
                } label: {
                    Label("Parolayı yazabilmesi için Islet'e Erişilebilirlik izni ver", systemImage: "hand.raised.fill")
                        .foregroundStyle(.orange)
                }
            }
            if !unlock.identityAvailable {
                Label("Bu macOS sürümünde yüzleri birbirinden ayıran tanıma yok: yüzle kilit açma kapalı kalır.", systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
            } else if unlock.hasOldTemplate {
                Label("Yüz kaydın eski, daha zayıf yöntemle yapılmıştı ve artık kilidi açmıyor: yüzünü yeniden tanıt.", systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
            }
            if unlock.hasTemplate, !FaceCamera.authorized {
                Label("Kamera izni yok: Sistem Ayarları › Gizlilik ve Güvenlik › Kamera", systemImage: "video.slash.fill")
                    .foregroundStyle(.orange)
            }
            LabeledContent("Yüz") {
                HStack {
                    if unlock.hasTemplate {
                        Label("Kayıtlı", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                        Button("Dene…") { FaceSessionWindow.show(.test, settings: settings, unlock: unlock) }
                        Button("Yeniden tanıt…") { FaceSessionWindow.show(.enroll, settings: settings, unlock: unlock) }
                        Button("Sil", role: .destructive) { confirmDelete = true }
                    } else {
                        Button("Yüzümü tanıt…") { FaceSessionWindow.show(.enroll, settings: settings, unlock: unlock) }
                    }
                }
            }
            if unlock.hasPassword {
                LabeledContent("Mac parolası") {
                    HStack {
                        Label("Kayıtlı", systemImage: "key.fill").foregroundStyle(.green)
                        Button("Kaldır") {
                            unlock.deletePassword()
                            settings.faceUnlockEnabled = false
                        }
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Mac parolası")
                    Text("Kilit ekranında senin yerine yazılır; yalnızca bu Mac'in Anahtar Zinciri'nde saklanır.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    FacePasswordField(unlock: unlock) {
                        if unlock.hasTemplate { settings.faceUnlockEnabled = true }
                    }
                }
                .padding(.vertical, 2)
            }
            Toggle("Kilit ekranını yüzümle aç", isOn: $settings.faceUnlockEnabled)
                .disabled(!unlock.hasTemplate || !unlock.hasPassword)
            Toggle("Tuşa bassam da göz kırpmamı bekle (fotoğrafla hiç açılmasın)", isOn: $settings.faceUnlockBlink)
            Picker("Tanıma", selection: $settings.faceUnlockLeniency) {
                Text("Sıkı").tag(0.85)
                Text("Normal").tag(1.0)
                Text("Rahat").tag(1.15)
            }
            .pickerStyle(.segmented)
        } header: {
            Text("Yüzle Kilit Açma")
        } footer: {
            Text("Mac kilitliyken ekran kararmaz ve kamera kilit açılana kadar bakar (kamera ışığı o sırada yanar); seni görünce çentik açılır ve göz kırptığın anda Islet parolanı kilit ekranına yazıp açar. Hiçbir tuşa basman gerekmez. Ekran yine de kararırsa kamera seyrek bakar, sen gelince ekranı yakar. Mac'i uyandırırsan (kapak, tuş, trackpad) ya da imleci çentiğe götürürsen birkaç saniye boyunca göz kırpmanı da beklemez. Kilitledikten sonraki ilk 3 saniye kendiliğinden bakmaz (kilitleyip kalkarken arkandan açılmasın). Yüzü, Apple'ın Fotoğraflar'da kişileri ayırmak için kullandığı yüz kimliğiyle karşılaştırır ve yalnızca tanıtırken kaydedilen yüzü kabul eder: açılışlardan yeni yüz öğrenmez, böylece bir kez yanlışlıkla açan biri kendini kalıcı olarak ekleyemez. Gözlük ya da sakal gibi büyük bir değişiklikten sonra açmazsa yüzünü yeniden tanıt. Bu, iPhone'daki gibi derinlik ölçen bir Face ID değildir: normal kamerayla yüzünü karşılaştırır, bu yüzden tek yumurta ikizin ya da bir videon kilidi açabilir; tuşla istenen bakışlarda fotoğrafın da açabilir (yukarıdaki seçenek bunu engeller). Touch ID ve parola her zaman daha güvenlidir. Yüz kaydın ve parolan yalnızca bu Mac'te, Anahtar Zinciri'nde durur.")
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .confirmationDialog("Yüz kaydı silinsin mi?", isPresented: $confirmDelete) {
            Button("Sil", role: .destructive) {
                unlock.deleteTemplate()
                settings.faceUnlockEnabled = false
            }
        }
        .onAppear {
            unlock.refresh()
            canType = AXIsProcessTrusted()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            canType = AXIsProcessTrusted()
            unlock.refresh()
        }
    }
}
