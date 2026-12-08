import SwiftUI

/// Your script scrolls out of the notch — right under the camera — at your pace.
struct TeleprompterView: View {
    let vm: NotchViewModel

    @State private var running = false
    /// Scroll position when the current stretch started, and when it started (nil while paused).
    @State private var baseOffset: CGFloat = 0
    @State private var stretchStart: Date?
    @State private var textHeight: CGFloat = 0
    @FocusState private var focused: Bool

    private var settings: AppSettings { vm.settings }

    var body: some View {
        if running { prompter } else { editor }
    }

    // MARK: Editing

    private var editor: some View {
        @Bindable var settings = settings
        return HStack(alignment: .top, spacing: 12) {
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.06))
                TextEditor(text: $settings.prompterText)
                    .font(.system(size: 13))
                    .foregroundStyle(.white)
                    .scrollContentBackground(.hidden)
                    .padding(8)
                    .focused($focused)
                if settings.prompterText.isEmpty {
                    Text("Okuyacağın metni buraya yapıştır. Başlat'a basınca kameranın hemen altından akar.")
                        .font(.system(size: 13))
                        .foregroundStyle(Color.notchSecondary)
                        .padding(.horizontal, 13).padding(.vertical, 8)
                        .allowsHitTesting(false)
                }
            }
            VStack(alignment: .leading, spacing: 10) {
                Button {
                    start()
                } label: {
                    Label("Başlat", systemImage: "play.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.black)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .background(Capsule().fill(Color.white))
                }
                .buttonStyle(.plain)
                .disabled(settings.prompterText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                labeled("Hız", value: "\(Int(settings.prompterSpeed))") {
                    Slider(value: $settings.prompterSpeed, in: 10...120)
                }
                labeled("Yazı", value: "\(Int(settings.prompterFontSize)) pt") {
                    Slider(value: $settings.prompterFontSize, in: 14...40)
                }
                Toggle("Ayna", isOn: $settings.prompterMirror)
                    .toggleStyle(.switch).controlSize(.mini)
                    .font(.system(size: 11)).foregroundStyle(Color.notchSecondary)
                Text("\(wordCount) kelime · ~\(minutes) dk")
                    .font(.system(size: 10.5)).foregroundStyle(Color.notchSecondary)
            }
            .frame(width: 150)
            .tint(.white)
        }
        .onAppear { DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { focused = true } }
    }

    private func labeled<Content: View>(_ title: String, value: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title)
                Spacer()
                Text(value).monospacedDigit()
            }
            .font(.system(size: 10.5, weight: .medium))
            .foregroundStyle(Color.notchSecondary)
            content().controlSize(.mini)
        }
    }

    private var wordCount: Int { settings.prompterText.split { $0.isWhitespace || $0.isNewline }.count }
    /// At this scroll speed and size, roughly how long the read takes.
    private var minutes: Int {
        let lines = Double(max(1, settings.prompterText.count)) / 34 * (settings.prompterFontSize / 22)
        let height = lines * settings.prompterFontSize * 1.45
        return max(1, Int((height / settings.prompterSpeed / 60).rounded(.up)))
    }

    // MARK: Prompting

    private var prompter: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: stretchStart == nil)) { context in
            let offset = currentOffset(at: context.date)
            GeometryReader { geo in
                let lead = geo.size.height * 0.32
                ZStack(alignment: .top) {
                    Text(settings.prompterText)
                        .font(.system(size: settings.prompterFontSize, weight: .semibold, design: .rounded))
                        .lineSpacing(settings.prompterFontSize * 0.3)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.white)
                        .frame(width: geo.size.width - 70)
                        .fixedSize(horizontal: false, vertical: true)
                        .background(GeometryReader { text in
                            Color.clear.onAppear { textHeight = text.size.height }
                                .onChange(of: text.size.height) { _, h in textHeight = h }
                        })
                        .offset(y: lead - offset)
                        .scaleEffect(x: settings.prompterMirror ? -1 : 1, y: 1)
                }
                .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
                .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.18),
                                             .init(color: .black, location: 0.8), .init(color: .clear, location: 1)],
                                     startPoint: .top, endPoint: .bottom))
                .overlay(alignment: .topLeading) {
                    // Reading line markers.
                    HStack {
                        Image(systemName: "arrowtriangle.right.fill")
                        Spacer()
                        Image(systemName: "arrowtriangle.left.fill")
                    }
                    .font(.system(size: 8))
                    .foregroundStyle(Color.isletOrange.opacity(0.8))
                    .padding(.horizontal, 6)
                    .offset(y: lead + settings.prompterFontSize * 0.45)
                }
                .overlay(alignment: .topTrailing) { controls(finished: offset > textHeight + 10) }
                .contentShape(Rectangle())
                .onTapGesture { togglePause() }
            }
        }
    }

    private func controls(finished: Bool) -> some View {
        VStack(spacing: 2) {
            IslandIconButton(symbol: finished ? "arrow.counterclockwise" : (stretchStart == nil ? "play.fill" : "pause.fill"), size: 11,
                             help: stretchStart == nil ? "Devam" : "Duraklat") {
                if finished { restart() } else { togglePause() }
            }
            IslandIconButton(symbol: "hare.fill", size: 10, help: "Hızlandır") { changeSpeed(by: 8) }
            IslandIconButton(symbol: "tortoise.fill", size: 10, help: "Yavaşlat") { changeSpeed(by: -8) }
            IslandIconButton(symbol: "gobackward.5", size: 10, help: "Biraz geri") { jump(by: -settings.prompterFontSize * 3) }
            IslandIconButton(symbol: "pencil", size: 10, help: "Metni düzenle") { stop() }
        }
        .padding(4)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.black.opacity(0.6)))
    }

    private func currentOffset(at date: Date) -> CGFloat {
        guard let start = stretchStart else { return baseOffset }
        return baseOffset + CGFloat(max(0, date.timeIntervalSince(start))) * CGFloat(settings.prompterSpeed)
    }

    private func start() {
        focused = false
        baseOffset = 0
        stretchStart = Date().addingTimeInterval(1)   // a beat before it moves
        running = true
        vm.isPinned = true
    }

    private func stop() {
        running = false
        stretchStart = nil
    }

    private func restart() {
        baseOffset = 0
        stretchStart = Date().addingTimeInterval(0.6)
    }

    private func togglePause() {
        if stretchStart != nil {
            baseOffset = max(0, currentOffset(at: Date()))
            stretchStart = nil
        } else {
            stretchStart = Date()
        }
    }

    /// Rebases so a speed change doesn't make the text jump.
    private func changeSpeed(by delta: Double) {
        if stretchStart != nil {
            baseOffset = max(0, currentOffset(at: Date()))
            stretchStart = Date()
        }
        settings.prompterSpeed = min(120, max(10, settings.prompterSpeed + delta))
    }

    private func jump(by delta: CGFloat) {
        baseOffset = max(0, currentOffset(at: Date()) + delta)
        if stretchStart != nil { stretchStart = Date() }
    }
}
