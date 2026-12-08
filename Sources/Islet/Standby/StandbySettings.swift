import AppKit
import SwiftUI

struct StandbySettings: View {
    @Bindable var settings: AppSettings
    let standby: StandbyController

    var body: some View {
        Form {
            Section {
                VStack(spacing: 10) {
                    preview
                    HStack {
                        Text("Mac'i masa ya da başucu saatine çevirir. Herhangi bir tuş ya da tıklama kapatır.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Şimdi aç") { standby.show() }
                            .buttonStyle(.borderedProminent)
                    }
                }
                .padding(.vertical, 4)
            }

            Section("Saat") {
                gallery(StandbyFace.allCases, selection: $settings.standbyFace) { face in
                    ZStack {
                        Color.black
                        StandbyFaceView(face: face, date: Self.sampleDate, style: style, unit: 13)
                            .scaleEffect(0.95)
                    }
                }
            }

            Section("Arka plan") {
                gallery(StandbyBackground.allCases, selection: $settings.standbyBackground) { bg in
                    StandbyBackgroundView(kind: bg, t: 40, wallpaper: bg == .wallpaper ? Self.wallpaper : nil)
                }
                LabeledContent("Hareket hızı") {
                    HStack {
                        Slider(value: $settings.standbySpeed, in: 0.2...3)
                        Text(String(format: "%.1f×", settings.standbySpeed)).monospacedDigit().frame(width: 40)
                    }
                }
            }

            Section("Yazı") {
                Picker("Renk", selection: $settings.standbyInk) {
                    ForEach(StandbyInk.allCases) { Text($0.title).tag($0) }
                }
                if settings.standbyInk == .custom {
                    ColorPicker("Özel renk", selection: Binding(
                        get: { Color(hex: settings.standbyCustomInk) ?? .white },
                        set: { settings.standbyCustomInk = $0.hexString }), supportsOpacity: false)
                }
                if settings.standbyFace.usesWeight {
                    Picker("Kalınlık", selection: $settings.standbyWeight) {
                        ForEach(StandbyWeight.allCases) { Text($0.title).tag($0) }
                    }
                }
                LabeledContent("Boyut") {
                    HStack {
                        Slider(value: $settings.standbyScale, in: 0.6...1.4)
                        Text("%\(Int(settings.standbyScale * 100))").monospacedDigit().frame(width: 44)
                    }
                }
                Toggle("Cam kart", isOn: $settings.standbyGlass)
                Toggle("24 saat", isOn: $settings.standby24h)
                Toggle("Saniyeler", isOn: $settings.standbySeconds)
                Toggle("Tarih", isOn: $settings.standbyDate)
                Toggle("Hava durumu", isOn: $settings.standbyWeather)
                Toggle("Pil", isOn: $settings.standbyBattery)
            }

            Section {
                Picker("Ekran", selection: $settings.standbyScreen) {
                    ForEach(StandbyScreen.allCases) { Text($0.title).tag($0) }
                }
                Toggle("Şarja takılınca aç", isOn: $settings.standbyOnCharge)
                Picker("Boşta kalınca aç", selection: $settings.standbyIdleMinutes) {
                    Text("Hiçbir zaman").tag(0)
                    ForEach([2, 5, 10, 15, 30], id: \.self) { Text("\($0) dakika sonra").tag($0) }
                }
                Toggle("Gece karart (22.00–07.00, kırmızı yazı)", isOn: $settings.standbyNightDim)
                Toggle("Ekran izini önlemek için saati yavaşça kaydır", isOn: $settings.standbyShift)
                Toggle("Fareyi oynatınca kapat", isOn: $settings.standbyExitOnMouse)
                LabeledContent("Kısayol") {
                    ShortcutRecorder(keyCode: $settings.standbyHotKeyCode, modifiers: $settings.standbyHotKeyMods) { standby.pauseHotKey($0) }
                }
            } header: {
                Text("Ne zaman")
            } footer: {
                Text("Boşta kalınca açılma, ekranı açık tutan bir video ya da sunum oynarken beklemeye geçer, ekran koruyucu gibi.")
            }
        }
        .formStyle(.grouped)
    }

    private var preview: some View {
        GeometryReader { geo in
            let full = CGSize(width: 1440, height: 900)
            let scale = geo.size.width / full.width
            StandbyRootView(controller: standby, settings: settings, weather: standby.model.weather, battery: standby.model.battery,
                            wallpaper: settings.standbyBackground == .wallpaper ? Self.wallpaper : nil, preview: true)
                .frame(width: full.width, height: full.height)
                .scaleEffect(scale, anchor: .topLeading)
                .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
        }
        .aspectRatio(1440 / 900, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.primary.opacity(0.12)))
    }

    private var style: StandbyStyle {
        StandbyStyle(ink: .white, weight: settings.standbyWeight, use24h: settings.standby24h, seconds: false,
                     accent: Color(nsColor: .controlAccentColor))
    }

    private func gallery<Item: Identifiable & Hashable, Thumb: View>(
        _ items: [Item], selection: Binding<Item>, @ViewBuilder thumb: @escaping (Item) -> Thumb
    ) -> some View where Item: RawRepresentable, Item.RawValue == String {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 112), spacing: 10)], spacing: 10) {
            ForEach(items) { item in
                Button {
                    selection.wrappedValue = item
                } label: {
                    VStack(spacing: 5) {
                        thumb(item)
                            .frame(width: 112, height: 70)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(selection.wrappedValue == item ? Color.accentColor : Color.primary.opacity(0.1),
                                              lineWidth: selection.wrappedValue == item ? 2.5 : 1))
                        Text(title(item)).font(.caption).lineLimit(1)
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 4)
    }

    private func title<Item>(_ item: Item) -> String {
        if let face = item as? StandbyFace { return face.title }
        if let bg = item as? StandbyBackground { return bg.title }
        return ""
    }

    private static let sampleDate: Date = {
        var c = DateComponents()
        c.year = 2026; c.month = 11; c.day = 30; c.hour = 10; c.minute = 9; c.second = 30
        return Calendar.current.date(from: c) ?? Date()
    }()

    @MainActor private static var wallpaper: NSImage? = {
        guard let screen = NSScreen.main, let url = NSWorkspace.shared.desktopImageURL(for: screen) else { return nil }
        return NSImage(contentsOf: url)
    }()
}
