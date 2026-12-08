import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct TerminalSettings: View {
    @Bindable var settings: AppSettings
    let styler: TerminalStyler
    @State private var fonts: [String] = []

    private var theme: TerminalTheme { styler.theme }

    var body: some View {
        Form {
            Section {
                preview
                    .frame(height: 230)
                    .listRowInsets(EdgeInsets())
                HStack {
                    readability
                    Spacer()
                    if styler.working { ProgressView().controlSize(.small) }
                    if styler.previousProfile != nil {
                        Button("Eski görünüme dön") { styler.restorePrevious() }
                    }
                    Button("Terminal'e uygula") { styler.apply() }
                        .keyboardShortcut(.defaultAction)
                        .disabled(styler.working)
                }
                if let status = styler.status {
                    Text(status).font(.callout).foregroundStyle(.secondary)
                }
            } footer: {
                Text("Islet, Terminal'e “Islet” adında bir profil ekler ve onu varsayılan yapar. Diğer profillerine dokunmaz; istediğin an eski görünüme dönebilirsin.")
            }

            Section("Renk teması") {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 10)], spacing: 10) {
                    ForEach(TerminalTheme.all) { item in
                        Button {
                            settings.terminalTheme = item.id
                        } label: {
                            ThemeSwatch(theme: item, selected: item.id == settings.terminalTheme)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 4)
            }

            Section("Yazı") {
                Picker("Yazı tipi", selection: $settings.terminalFont) {
                    ForEach(fonts.isEmpty ? [settings.terminalFont] : fonts, id: \.self) { name in
                        Text(name).font(.custom(name, size: 13)).tag(name)
                    }
                }
                LabeledContent("Boyut") {
                    HStack {
                        Slider(value: $settings.terminalFontSize, in: 9...24, step: 1)
                        Text("\(Int(settings.terminalFontSize)) pt").monospacedDigit().frame(width: 44)
                    }
                }
                LabeledContent("Satır aralığı") {
                    HStack {
                        Slider(value: $settings.terminalLineSpacing, in: 0.8...1.6, step: 0.05)
                        Text(String(format: "%.2f", settings.terminalLineSpacing)).monospacedDigit().frame(width: 44)
                    }
                }
                LabeledContent("Harf aralığı") {
                    HStack {
                        Slider(value: $settings.terminalLetterSpacing, in: 0.8...1.4, step: 0.05)
                        Text(String(format: "%.2f", settings.terminalLetterSpacing)).monospacedDigit().frame(width: 44)
                    }
                }
            }

            Section("İmleç") {
                Picker("Şekil", selection: $settings.terminalCursor) {
                    ForEach(TerminalCursor.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                Toggle("Yanıp sönsün", isOn: $settings.terminalCursorBlink)
            }

            Section {
                Picker("Arka plan", selection: $settings.terminalBackdrop) {
                    ForEach(TerminalBackdrop.allCases) { Text($0.title).tag($0) }
                }
                if settings.terminalBackdrop == .image {
                    LabeledContent("Resim") {
                        HStack {
                            Text(settings.terminalImagePath.isEmpty ? "Seçilmedi" : (settings.terminalImagePath as NSString).lastPathComponent)
                                .lineLimit(1).truncationMode(.middle)
                                .foregroundStyle(.secondary)
                            Button("Seç…") { pickImage() }
                        }
                    }
                }
                if settings.terminalBackdrop != .none {
                    Toggle("Okunabilirliği koru", isOn: $settings.terminalReadabilityGuard)
                    LabeledContent("Karartma") {
                        HStack {
                            Slider(value: $settings.terminalDim, in: 0...0.95)
                            Text("%\(Int(styler.effectiveDim * 100))").monospacedDigit().frame(width: 44)
                        }
                    }
                    LabeledContent("Bulanıklık") {
                        HStack {
                            Slider(value: $settings.terminalBlur, in: 0...30)
                            Text("\(Int(settings.terminalBlur))").monospacedDigit().frame(width: 44)
                        }
                    }
                } else {
                    LabeledContent("Opaklık") {
                        HStack {
                            Slider(value: $settings.terminalOpacity, in: 0.5...1)
                            Text("%\(Int(settings.terminalOpacity * 100))").monospacedDigit().frame(width: 44)
                        }
                    }
                    LabeledContent("Arkayı bulanıklaştır") {
                        Slider(value: $settings.terminalWindowBlur, in: 0...1)
                    }
                }
            } header: {
                Text("Duvar kâğıdı")
            } footer: {
                Text("“Okunabilirliği koru” açıkken resmin üstüne temanın rengi, yazıyla arka plan arasındaki fark en az 7:1 olana kadar koyulaştırılır (WCAG AAA). Resmin en parlak yerleri bile yazıyı bastıramaz.")
            }

            Section {
                Toggle("Açık Terminal pencerelerine de uygula", isOn: $settings.terminalApplyToOpenWindows)
            } footer: {
                Text("Terminal açıkken uygulayınca profil içe aktarılır ve yeni görünümde bir pencere açılır. İlk seferde macOS, Islet'in Terminal'i yönetmesine izin isteyebilir.")
            }
        }
        .formStyle(.grouped)
        .task {
            fonts = TerminalStyler.monospacedFonts
            styler.refreshPreview()
        }
        .onChange(of: previewKey) { styler.refreshPreview() }
    }

    /// Everything that changes the backdrop picture.
    private var previewKey: String {
        "\(settings.terminalTheme)|\(settings.terminalBackdrop.rawValue)|\(settings.terminalImagePath)|\(settings.terminalDim)|\(settings.terminalBlur)|\(settings.terminalReadabilityGuard)"
    }

    private var readability: some View {
        let c = styler.contrast
        let (label, color): (String, Color) = c >= 7 ? ("Çok rahat okunur", .green) : c >= 4.5 ? ("Okunur", .yellow) : ("Okumak zor", .red)
        return HStack(spacing: 6) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text("\(label) · \(String(format: "%.1f", c)):1").font(.callout).monospacedDigit()
        }
        .help("Yazı rengiyle arka planın en zor yeri arasındaki kontrast")
    }

    // MARK: Preview

    private var preview: some View {
        let font = Font.custom(settings.terminalFont, size: settings.terminalFontSize)
        return ZStack(alignment: .topLeading) {
            if settings.terminalBackdrop != .none, let image = styler.preview {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
            } else {
                Color(nsColor: TerminalStyler.nsColor(theme.background, alpha: settings.terminalBackdrop == .none ? settings.terminalOpacity : 1))
            }
            VStack(alignment: .leading, spacing: (settings.terminalLineSpacing - 1) * settings.terminalFontSize + 2) {
                line([(prompt, theme.ansi[2]), (" ~/projeler ", theme.ansi[4]), ("% ", theme.text), ("git status", theme.text)])
                line([("On branch ", theme.text), ("main", theme.ansi[6])])
                line([("  değişti:  ", theme.ansi[1]), ("Sources/App.swift", theme.ansi[1])])
                line([("  yeni:     ", theme.ansi[2]), ("Notlar.md", theme.ansi[2])])
                line([(prompt, theme.ansi[2]), (" ~/projeler ", theme.ansi[4]), ("% ", theme.text), ("swift test", theme.text)])
                line([("✓ ", theme.ansi[10]), ("42 test geçti  ", theme.bold), ("⚠ ", theme.ansi[3]), ("1 uyarı", theme.ansi[11])])
                HStack(spacing: 0) {
                    line([(prompt, theme.ansi[2]), (" ~/projeler ", theme.ansi[4]), ("% ", theme.text)])
                    cursor
                }
            }
            .font(font)
            .tracking((settings.terminalLetterSpacing - 1) * settings.terminalFontSize * 0.6)
            .padding(14)
        }
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.separator))
        .padding(10)
    }

    private var prompt: String { "sen@mac" }

    private func line(_ parts: [(String, UInt32)]) -> some View {
        parts.reduce(Text("")) { text, part in
            text + Text(part.0).foregroundColor(Color(nsColor: TerminalStyler.nsColor(part.1)))
        }
        .lineLimit(1)
    }

    private var cursor: some View {
        let color = Color(nsColor: TerminalStyler.nsColor(theme.cursor))
        let size = settings.terminalFontSize
        return TimelineView(.periodic(from: .now, by: 0.55)) { context in
            let on = !settings.terminalCursorBlink || Int(context.date.timeIntervalSinceReferenceDate / 0.55) % 2 == 0
            Group {
                switch settings.terminalCursor {
                case .block: Rectangle().frame(width: size * 0.6, height: size * 1.2)
                case .underline: Rectangle().frame(width: size * 0.6, height: 2).frame(height: size * 1.2, alignment: .bottom)
                case .bar: Rectangle().frame(width: 2, height: size * 1.2)
                }
            }
            .foregroundStyle(color)
            .opacity(on ? 1 : 0)
        }
    }

    private func pickImage() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.message = "Terminal'in arkasına konacak resmi seç"
        if panel.runModal() == .OK, let url = panel.url {
            settings.terminalImagePath = url.path
        }
    }
}

private struct ThemeSwatch: View {
    let theme: TerminalTheme
    let selected: Bool

    var body: some View {
        VStack(spacing: 5) {
            VStack(alignment: .leading, spacing: 3) {
                Text("~ %").font(.system(size: 10, design: .monospaced))
                    .foregroundColor(Color(nsColor: TerminalStyler.nsColor(theme.text)))
                HStack(spacing: 2) {
                    ForEach(1..<7, id: \.self) { i in
                        RoundedRectangle(cornerRadius: 1.5)
                            .fill(Color(nsColor: TerminalStyler.nsColor(theme.ansi[i])))
                            .frame(width: 10, height: 6)
                    }
                }
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(nsColor: TerminalStyler.nsColor(theme.background)), in: RoundedRectangle(cornerRadius: 7))
            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(selected ? Color.accentColor : Color.secondary.opacity(0.25), lineWidth: selected ? 2 : 1))
            Text(theme.title).font(.caption)
        }
    }
}
