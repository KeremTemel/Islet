import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - File tray

struct TrayView: View {
    let vm: NotchViewModel
    @State private var targeted = false

    private var store: FileTrayStore { vm.app.tray }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if store.items.isEmpty {
                dropZone
            } else {
                HStack {
                    Text("\(store.items.count) öğe")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color.notchSecondary)
                    Spacer()
                    if vm.settings.portalEnabled, vm.settings.portalWebEnabled, vm.app.portal.isRunning {
                        CapsuleButton(title: "Wi-Fi", symbol: "wifi", tint: .portalCyan) {
                            vm.app.portal.send(files: store.items)
                        }
                    }
                    CapsuleButton(title: "AirDrop", symbol: "hurricane", tint: .portalCyan) {
                        vm.collapse()
                        store.airDrop(store.items)
                    }
                    CapsuleButton(title: "Temizle", symbol: "trash") { store.clear() }
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(store.items, id: \.self) { url in
                            TrayItemView(url: url, store: store)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        .overlay {
            if targeted && !store.items.isEmpty {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(Color.white.opacity(0.6), style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
            }
        }
        .onDrop(of: [.fileURL], isTargeted: $targeted) { providers in
            handleDrop(providers)
            return true
        }
        .onChange(of: targeted) { _, value in vm.isDropTargeted = value }
    }

    private var dropZone: some View {
        RoundedRectangle(cornerRadius: 16, style: .continuous)
            .strokeBorder(Color.white.opacity(targeted ? 0.7 : 0.22), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color.white.opacity(targeted ? 0.08 : 0.03)))
            .overlay {
                VStack(spacing: 6) {
                    Image(systemName: targeted ? "tray.and.arrow.down.fill" : "tray.and.arrow.down")
                        .font(.system(size: 26, weight: .medium))
                        .foregroundStyle(.white.opacity(0.8))
                        .symbolEffect(.bounce, value: targeted)
                    Text("Dosyaları buraya sürükle")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                    Text("Daha sonra başka bir yere sürükleyip bırakabilir veya AirDrop ile gönderebilirsin.")
                        .font(.system(size: 11))
                        .foregroundStyle(Color.notchSecondary)
                }
            }
            .animation(.easeOut(duration: 0.15), value: targeted)
    }

    private func handleDrop(_ providers: [NSItemProvider]) {
        for provider in providers {
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                guard let url else { return }
                Task { @MainActor in store.add([url]) }
            }
        }
    }
}

private struct TrayItemView: View {
    let url: URL
    let store: FileTrayStore
    @State private var hovering = false

    var body: some View {
        VStack(spacing: 5) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                .resizable()
                .frame(width: 48, height: 48)
            Text(url.lastPathComponent)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.white)
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .frame(width: 76)
        }
        .padding(6)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white.opacity(hovering ? 0.1 : 0)))
        .overlay(alignment: .topTrailing) {
            if hovering {
                Button { store.remove(url) } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(.white, .gray.opacity(0.6))
                }
                .buttonStyle(.plain)
                .offset(x: 2, y: -2)
            }
        }
        .onHover { hovering = $0 }
        .onTapGesture(count: 2) { store.open(url) }
        .onDrag { NSItemProvider(contentsOf: url) ?? NSItemProvider() }
        .contextMenu {
            Button("Aç") { store.open(url) }
            Button("Finder'da Göster") { store.reveal(url) }
            Button("AirDrop ile Gönder") { store.airDrop([url]) }
            if AppSettings.shared.portalEnabled, AppSettings.shared.portalWebEnabled {
                Button("Wi-Fi Portalı ile iPhone'a Gönder") { PortalService.shared?.send(files: [url]) }
            }
            Divider()
            Button("Tepsiden Kaldır") { store.remove(url) }
        }
    }
}

// MARK: - Timer

struct TimerTabView: View {
    let timer: TimerService
    let settings: AppSettings
    @State private var customMinutes = 25

    private let presets: [(Int, String)] = [(1, "1 dk"), (5, "5 dk"), (10, "10 dk"), (15, "15 dk"), (25, "Pomodoro"), (45, "45 dk"), (60, "1 sa")]

    var body: some View {
        if timer.isActive {
            running
        } else {
            picker
        }
    }

    private var running: some View {
        TimelineView(.periodic(from: .now, by: 0.25)) { context in
            HStack(spacing: 24) {
                ZStack {
                    Circle().stroke(Color.isletOrange.opacity(0.2), lineWidth: 8)
                    Circle()
                        .trim(from: 0, to: 1 - timer.progress(at: context.date))
                        .stroke(Color.isletOrange, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.linear(duration: 0.25), value: timer.progress(at: context.date))
                    Image(systemName: timer.isRunning ? "timer" : "pause.fill")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(Color.isletOrange)
                }
                .frame(width: 100, height: 100)

                VStack(alignment: .leading, spacing: 10) {
                    Text(timer.label)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.notchSecondary)
                    Text(formatTime(timer.remaining(at: context.date)))
                        .font(.system(size: 44, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .contentTransition(.numericText(countsDown: true))
                    HStack(spacing: 8) {
                        if timer.isRunning {
                            CapsuleButton(title: "Duraklat", symbol: "pause.fill") { timer.pause() }
                        } else {
                            CapsuleButton(title: "Devam", symbol: "play.fill", tint: .isletOrange, filled: true) { timer.resume() }
                        }
                        CapsuleButton(title: "+1 dk", symbol: "plus") { timer.addMinute() }
                        CapsuleButton(title: "Bitir", symbol: "stop.fill", tint: .isletRed) { timer.stop() }
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
        }
    }

    private var picker: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Zamanlayıcı başlat")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 7), spacing: 8) {
                ForEach(presets, id: \.0) { minutes, title in
                    Button {
                        settings.lastTimerMinutes = minutes
                        timer.start(minutes: minutes, label: minutes == 25 ? "Pomodoro" : "Zamanlayıcı")
                    } label: {
                        VStack(spacing: 2) {
                            Text("\(minutes >= 60 ? minutes / 60 : minutes)")
                                .font(.system(size: 20, weight: .semibold, design: .rounded))
                            Text(title)
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(Color.notchSecondary)
                        }
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.notchFill))
                    }
                    .buttonStyle(PressableButtonStyle())
                }
            }
            HStack(spacing: 10) {
                Text("Özel:")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Color.notchSecondary)
                Stepper(value: $customMinutes, in: 1...240) {
                    Text("\(customMinutes) dk")
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                }
                .fixedSize()
                CapsuleButton(title: "Başlat", symbol: "play.fill", tint: .isletOrange, filled: true) {
                    settings.lastTimerMinutes = customMinutes
                    timer.start(minutes: customMinutes)
                }
                Spacer()
            }
        }
        .onAppear { customMinutes = settings.lastTimerMinutes }
    }
}

// MARK: - Notes

struct NotesView: View {
    @Bindable var settings: AppSettings
    @FocusState private var focused: Bool

    var body: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.white.opacity(0.06))
            TextEditor(text: $settings.notesText)
                .font(.system(size: 13))
                .foregroundStyle(.white)
                .scrollContentBackground(.hidden)
                .padding(8)
                .focused($focused)
            if settings.notesText.isEmpty {
                Text("Hızlı bir not yaz… (otomatik kaydedilir)")
                    .font(.system(size: 13))
                    .foregroundStyle(Color.notchSecondary)
                    .padding(.horizontal, 13)
                    .padding(.vertical, 8)
                    .allowsHitTesting(false)
            }
        }
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { focused = true }
        }
    }
}

// MARK: - Clipboard

struct ClipboardView: View {
    let store: ClipboardStore
    @State private var copiedID: UUID?

    var body: some View {
        if store.items.isEmpty {
            VStack(spacing: 6) {
                Image(systemName: "doc.on.clipboard")
                    .font(.system(size: 24))
                    .foregroundStyle(.white.opacity(0.7))
                Text("Pano geçmişi boş")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                Text("Kopyaladığın metinler burada görünür (sadece bellekte tutulur).")
                    .font(.system(size: 11))
                    .foregroundStyle(Color.notchSecondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            VStack(spacing: 6) {
                HStack {
                    Text("Son kopyalananlar · tıkla ve tekrar kopyala")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color.notchSecondary)
                    Spacer()
                    CapsuleButton(title: "Temizle", symbol: "trash") { store.clear() }
                }
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 4) {
                        ForEach(store.items) { item in
                            row(item)
                        }
                    }
                }
            }
        }
    }

    private func row(_ item: ClipItem) -> some View {
        Button {
            store.copy(item)
            copiedID = item.id
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { if copiedID == item.id { copiedID = nil } }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: copiedID == item.id ? "checkmark.circle.fill" : "text.alignleft")
                    .font(.system(size: 12))
                    .foregroundStyle(copiedID == item.id ? Color.isletGreen : Color.notchSecondary)
                    .frame(width: 16)
                Text(item.text.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces))
                    .font(.system(size: 12))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Spacer(minLength: 6)
                Text(item.date, style: .relative)
                    .font(.system(size: 10))
                    .foregroundStyle(Color.notchSecondary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.notchFill))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("Kopyala") { store.copy(item) }
            Button("Sil") { store.remove(item) }
        }
    }
}
