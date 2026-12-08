import AppKit
import ServiceManagement
import SwiftUI

struct SettingsView: View {
    let model: AppModel
    @State var selection: SettingsSection? = .general

    var body: some View {
        NavigationSplitView {
            List(SettingsSection.allCases, selection: $selection) { section in
                Label {
                    Text(section.title)
                } icon: {
                    Image(systemName: section.symbol)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 22, height: 22)
                        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color(nsColor: section.tint)))
                }
                .tag(section)
            }
            .navigationSplitViewColumnWidth(min: 190, ideal: 200, max: 240)
        } detail: {
            detail(for: selection ?? .general)
                .navigationTitle((selection ?? .general).title)
        }
        .frame(minWidth: 720, minHeight: 520)
    }

    @ViewBuilder
    private func detail(for section: SettingsSection) -> some View {
        let s = model.settings
        switch section {
        case .general: GeneralSettings(settings: s)
        case .nowPlaying: NowPlayingSettings(settings: s, media: model.media)
        case .hud: HUDSettings(settings: s)
        case .battery: BatterySettings(settings: s, battery: model.battery)
        case .calendar: CalendarSettings(settings: s, calendar: model.calendar)
        case .weather: WeatherSettings(settings: s, weather: model.weather)
        case .agents: AgentSettings(settings: s, hub: model.agents)
        case .connectivity: ConnectivitySettings(settings: s)
        case .extras: ExtrasSettings(settings: s, tray: model.tray, clipboard: model.clipboard)
        case .widgets: WidgetSettings(settings: s, app: model)
        case .menuBar: MenuBarSettings(settings: s, hider: model.menuBar)
        case .line: LineSettings(settings: s, line: model.line)
        case .snap: SnapSettings(settings: s, snap: model.snap)
        case .tools: ToolsSettings(settings: s, keepAwake: model.keepAwake, keyLock: model.keyLock)
        case .cleaner: AppCleanerView(cleaner: model.cleaner)
        case .standby: StandbySettings(settings: s, standby: model.standby)
        case .lockScreen: LockScreenSettings(settings: s, preview: model.previewLockScreen, previewFaceID: { model.faceID.playUnlock() }, faceUnlock: model.faceUnlock)
        case .wallpaper: WallpaperSettings(settings: s, wallpaper: model.wallpaper)
        case .rug: RugSettings(settings: s, rug: model.rug)
        case .terminal: TerminalSettings(settings: s, styler: model.terminal)
        case .phoneDisplay: PhoneDisplaySettings(settings: s, service: model.phoneDisplay)
        case .effects: EffectsSettings(settings: s, effects: model.effects)
        case .portal: PortalSettings(settings: s, portal: model.portal)
        case .permissions: PermissionsSettings(calendar: model.calendar)
        case .about: AboutSettings()
        }
    }
}

// MARK: - Sections

private struct GeneralSettings: View {
    @Bindable var settings: AppSettings
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        Form {
            Section("Davranış") {
                Toggle("Üzerine gelince genişlet", isOn: $settings.expandOnHover)
                if settings.expandOnHover {
                    LabeledContent("Bekleme süresi") {
                        HStack {
                            Slider(value: $settings.hoverDelay, in: 0.05...1.0)
                            Text(String(format: "%.2f sn", settings.hoverDelay)).monospacedDigit().frame(width: 60)
                        }
                    }
                }
                Toggle("Dokunsal geri bildirim (trackpad)", isOn: $settings.hapticsEnabled)
                Toggle("Kontrast çerçevesi", isOn: $settings.contrastOutline)
                Picker("Genişletilmiş ana görünüm", selection: $settings.homeLayout) {
                    ForEach(HomeLayout.allCases) { Text($0.title).tag($0) }
                }
            }
            Section {
                Toggle("Yana kaydırarak şarkı atla", isOn: $settings.swipeToSkip)
                Toggle("Aşağı/yukarı kaydırarak aç/kapat", isOn: $settings.swipeToToggle)
            } header: {
                Text("Hareketler")
            } footer: {
                Text("İki parmakla notch üzerinde kaydır. Sola: sonraki şarkı, sağa: önceki şarkı.")
            }
            Section("Ekran") {
                Picker("Gösterilecek ekran", selection: $settings.displayChoice) {
                    ForEach(DisplayChoice.allCases) { Text($0.title).tag($0) }
                }
                Toggle("Tam ekran uygulamalarda gizle", isOn: $settings.hideInFullscreen)
                Toggle("Ekran görüntüsü ve kayıtlarda gizle", isOn: $settings.hideFromScreenCapture)
                Toggle("Simüle edilmiş notch kullan", isOn: $settings.forceSimulatedNotch)
            }
            Section {
                LabeledContent("Genişlik") {
                    HStack {
                        Slider(value: $settings.notchWidthAdjust, in: -40...80, step: 1)
                        Text("\(Int(settings.notchWidthAdjust)) pt").monospacedDigit().frame(width: 50)
                    }
                }
                LabeledContent("Yükseklik") {
                    HStack {
                        Slider(value: $settings.notchHeightAdjust, in: -10...20, step: 1)
                        Text("\(Int(settings.notchHeightAdjust)) pt").monospacedDigit().frame(width: 50)
                    }
                }
                Button("Sıfırla") {
                    settings.notchWidthAdjust = 0
                    settings.notchHeightAdjust = 0
                }
            } header: {
                Text("İnce ayar")
            } footer: {
                Text("Adanın fiziksel notch ile tam örtüşmesi için kullan.")
            }
            Section("Uygulama") {
                Toggle("Girişte başlat", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, enabled in
                        do {
                            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                        } catch {
                            launchAtLogin = SMAppService.mainApp.status == .enabled
                        }
                    }
                Toggle("Menü çubuğu simgesini göster", isOn: $settings.showMenuBarIcon)
            }
        }
        .formStyle(.grouped)
    }
}

private struct NowPlayingSettings: View {
    @Bindable var settings: AppSettings
    let media: MediaController

    var body: some View {
        Form {
            Section {
                Toggle("Şu an çalanı göster", isOn: $settings.nowPlayingEnabled)
                Picker("Kaynak", selection: $settings.mediaSource) {
                    ForEach(MediaSourcePreference.allCases) { Text($0.title).tag($0) }
                }
            } footer: {
                Text("Apple Music, Spotify ve tarayıcıdaki medya (YouTube Music, YouTube, Spotify Web, SoundCloud, Deezer…) desteklenir. Chrome, Brave, Edge, Arc, Vivaldi ve Safari çalışır.")
            }
            Section {
                if !media.browsersBlockingJS.isEmpty {
                    Label("\(media.browsersBlockingJS.joined(separator: ", ")) şu an izin vermiyor", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                }
                LabeledContent("Chrome, Brave, Edge, Arc") {
                    Text("Görünüm › Geliştirici › Apple Events'ten JavaScript'e izin ver").foregroundStyle(.secondary)
                }
                LabeledContent("Safari") {
                    Text("Geliştir › Apple Events'ten JavaScript'e izin ver").foregroundStyle(.secondary)
                }
            } header: {
                Text("Tarayıcıdaki müzik")
            } footer: {
                Text("Islet sekmedeki şarkının adını, sanatçısını, kapağını ve süresini sayfanın kendisinden okur; oynat/duraklat, ileri/geri ve sarma da çalışır. Bu ayarı tarayıcıda bir kez açman yeterli. İlk seferde macOS, Islet'in tarayıcıyı kontrol etmesine izin isteyecek.")
            }
            Section("Görünüm") {
                Toggle("Duraklatıldığında da kompakt göster", isOn: $settings.showCompactWhenPaused)
                Toggle("Ses dalgası animasyonu", isOn: $settings.showWaveform)
                Toggle("Albüm kapağı rengini kullan", isOn: $settings.useArtworkColor)
                Toggle("Şarkı değişince kısaca göster", isOn: $settings.peekOnTrackChange)
                Toggle("Ses çıkışı seçiciyi göster", isOn: $settings.showOutputPicker)
            }
            Section {
                Toggle("Şarkı sözleri düğmesi", isOn: $settings.lyricsEnabled)
            } header: {
                Text("Şarkı sözleri")
            } footer: {
                Text("Çalarken ❝ düğmesine basınca o anki satır, müzikle senkron olarak kartta akar. Sözler LRCLIB'den (ücretsiz, açık bir arşiv) yalnızca sen açtığında alınır; şarkı adı, sanatçı, albüm ve süre dışında bir şey gönderilmez.")
            }
        }
        .formStyle(.grouped)
    }
}

private struct HUDSettings: View {
    @Bindable var settings: AppSettings

    var body: some View {
        Form {
            Section {
                Toggle("Ses ve parlaklık göstergesini notch'ta göster", isOn: $settings.hudEnabled)
                Toggle("Sistem göstergesinin yerine geç", isOn: $settings.replaceSystemHUD)
                if settings.replaceSystemHUD && !MediaKeyTap.hasPermission {
                    HStack {
                        Label("Erişilebilirlik izni gerekli", systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                        Spacer()
                        Button("İzin ver") { MediaKeyTap.requestPermission() }
                    }
                }
            } footer: {
                Text("Sistem göstergesinin yerine geçmek ve parlaklık tuşlarını yakalamak için Erişilebilirlik izni gerekir. İzin olmadan da ses değişiklikleri notch'ta gösterilir. İnce ayar için ⌥⇧ tuşlarıyla birlikte bas.")
            }
            Section("Stil") {
                Picker("Renk", selection: $settings.hudStyle) {
                    ForEach(HUDStyle.allCases) { Text($0.title).tag($0) }
                }
                Toggle("Yüzdeyi göster", isOn: $settings.hudShowPercentage)
                LabeledContent("Süre") {
                    HStack {
                        Slider(value: $settings.hudDuration, in: 0.8...4)
                        Text(String(format: "%.1f sn", settings.hudDuration)).monospacedDigit().frame(width: 50)
                    }
                }
            }
            Section {
                Toggle("Kısayollara notch'ta karşılık ver", isOn: $settings.echoEnabled)
                Toggle("Notch'un kenarı kısaca parlasın", isOn: $settings.echoGlow)
                    .disabled(!settings.echoEnabled)
                if settings.echoEnabled && !MediaKeyTap.hasPermission {
                    HStack {
                        Label("Yapıştır, geri al ve ekran görüntüsü için Erişilebilirlik izni gerekli", systemImage: "info.circle")
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("İzin ver") { MediaKeyTap.requestPermission() }
                    }
                }
            } header: {
                Text("Kısayol yankısı")
            } footer: {
                Text("⌘C, ⌘X, ⌘V, ⌘Z, ⌘S ve ekran görüntüsü kısayollarına notch kısa bir onayla karşılık verir; kopyaladığının küçük bir önizlemesi görünür. Yalnızca kısayolun kendisine bakılır, yazdıkların okunmaz; parola yöneticilerinin gizli işaretlediği içerik gösterilmez.")
            }
        }
        .formStyle(.grouped)
    }
}

private struct BatterySettings: View {
    @Bindable var settings: AppSettings
    let battery: BatteryService

    var body: some View {
        Form {
            if battery.hasBattery {
                Section("Durum") {
                    LabeledContent("Şarj seviyesi", value: "%\(battery.level)")
                    LabeledContent("Güç kaynağı", value: battery.isPluggedIn ? (battery.isCharging ? "Şarj oluyor" : "Adaptör") : "Pil")
                    LabeledContent("Düşük güç modu", value: battery.isLowPowerMode ? "Açık" : "Kapalı")
                }
            }
            Section("Bildirimler") {
                Toggle("Şarj takılınca / çıkarılınca göster", isOn: $settings.batteryNotifications)
                LabeledContent("Düşük pil uyarısı") {
                    HStack {
                        Slider(value: $settings.lowBatteryThreshold, in: 5...50, step: 5)
                        Text("%\(Int(settings.lowBatteryThreshold))").monospacedDigit().frame(width: 44)
                    }
                }
                Toggle("Düşük pilde ses çal", isOn: $settings.lowBatterySound)
                Toggle("Düşük güç modu değişince göster", isOn: $settings.notifyLowPowerMode)
                Toggle("Genişletilmiş görünümde pil yüzdesini göster", isOn: $settings.showBatteryInHeader)
            }
        }
        .formStyle(.grouped)
    }
}

private struct CalendarSettings: View {
    @Bindable var settings: AppSettings
    let calendar: CalendarService

    var body: some View {
        Form {
            Section {
                Toggle("Takvimi göster", isOn: $settings.calendarEnabled)
                    .onChange(of: settings.calendarEnabled) { _, on in
                        if on && calendar.authorization == .notDetermined { calendar.requestAccess() }
                        calendar.reload()
                    }
                if !calendar.isAuthorized {
                    HStack {
                        Label("Takvim erişimi yok", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                        Spacer()
                        Button("Erişim ver") { calendar.requestAccess() }
                    }
                }
                Toggle("Tüm gün etkinlikleri göster", isOn: $settings.showAllDayEvents)
                    .onChange(of: settings.showAllDayEvents) { _, _ in calendar.reload() }
            }
            Section("Hatırlatmalar") {
                Picker("Etkinlikten önce", selection: $settings.eventReminderMinutes) {
                    Text("Kapalı").tag(0)
                    ForEach([1, 2, 5, 10, 15, 30], id: \.self) { Text("\($0) dk").tag($0) }
                }
                Toggle("Hatırlatmada ses çal", isOn: $settings.eventReminderSound)
                Toggle("Saat başı çan sesi", isOn: $settings.hourlyChime)
            }
        }
        .formStyle(.grouped)
    }
}

private struct ConnectivitySettings: View {
    @Bindable var settings: AppSettings

    var body: some View {
        Form {
            Section {
                Toggle("Kulaklık bağlanınca / ayrılınca göster", isOn: $settings.bluetoothNotifications)
            } footer: {
                Text("AirPods, Beats ve diğer Bluetooth ses cihazları için, mümkünse pil seviyesiyle birlikte.")
            }
            Section("Bildirim süresi") {
                LabeledContent("Kısa bildirim süresi") {
                    HStack {
                        Slider(value: $settings.peekDuration, in: 1.5...8)
                        Text(String(format: "%.1f sn", settings.peekDuration)).monospacedDigit().frame(width: 50)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }
}

private struct ExtrasSettings: View {
    @Bindable var settings: AppSettings
    let tray: FileTrayStore
    let clipboard: ClipboardStore

    var body: some View {
        Form {
            Section {
                Toggle("Dosya tepsisi", isOn: $settings.trayEnabled)
                LabeledContent("Tepsideki öğeler", value: "\(tray.items.count)")
                Button("Tepsiyi boşalt") { tray.clear() }.disabled(tray.items.isEmpty)
            } header: {
                Text("Dosya Tepsisi")
            } footer: {
                Text("Dosyaları notch'a sürükle; sonra başka yere sürükleyip bırak veya AirDrop ile gönder.")
            }
            Section {
                Toggle("Pano geçmişi", isOn: $settings.clipboardHistoryEnabled)
                Button("Geçmişi temizle") { clipboard.clear() }.disabled(clipboard.items.isEmpty)
            } header: {
                Text("Pano")
            } footer: {
                Text("Son 30 metin yalnızca bellekte tutulur; şifre yöneticilerinden gelen içerik kaydedilmez.")
            }
            Section("Zamanlayıcı & Diğer") {
                Toggle("Zamanlayıcı bitince ses çal", isOn: $settings.timerSound)
                Toggle("Ekran kilitlenince / açılınca ses çal", isOn: $settings.lockSounds)
            }
        }
        .formStyle(.grouped)
    }
}

private struct PermissionsSettings: View {
    let calendar: CalendarService

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1.5)) { _ in
            Form {
                Section {
                    permissionRow(
                        "Erişilebilirlik", detail: "Ses/parlaklık tuşlarını yakalamak için",
                        granted: MediaKeyTap.hasPermission
                    ) {
                        MediaKeyTap.requestPermission()
                        open("x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
                    }
                    permissionRow(
                        "Takvim", detail: "Etkinlikleri göstermek için",
                        granted: calendar.isAuthorized
                    ) {
                        if calendar.authorization == .notDetermined {
                            calendar.requestAccess()
                        } else {
                            open("x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")
                        }
                    }
                    permissionRow(
                        "Otomasyon (Music / Spotify)", detail: "İlk kullanımda macOS sorar",
                        granted: nil
                    ) {
                        open("x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")
                    }
                    permissionRow(
                        "Bluetooth", detail: "Kulaklık bağlantılarını göstermek için",
                        granted: nil
                    ) {
                        open("x-apple.systempreferences:com.apple.preference.security?Privacy_Bluetooth")
                    }
                } footer: {
                    Text("İzinler Sistem Ayarları > Gizlilik ve Güvenlik altından yönetilir.")
                }
            }
            .formStyle(.grouped)
        }
    }

    private func permissionRow(_ title: String, detail: String, granted: Bool?, action: @escaping () -> Void) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if let granted {
                if granted {
                    Label("Verildi", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                } else {
                    Button("İzin ver", action: action)
                }
            } else {
                Button("Ayarları aç", action: action)
            }
        }
    }

    private func open(_ string: String) {
        if let url = URL(string: string) { NSWorkspace.shared.open(url) }
    }
}

private struct AboutSettings: View {
    var body: some View {
        VStack(spacing: 14) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 96, height: 96)
            Text("Islet")
                .font(.system(size: 26, weight: .bold))
            Text("Sürüm \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0")")
                .foregroundStyle(.secondary)
            Text("MacBook notch'unu canlı bir adaya çevirir: şu an çalan, ses/parlaklık göstergesi, pil, takvim, kulaklıklar, dosya tepsisi, zamanlayıcı, notlar ve pano geçmişi.")
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)
                .foregroundStyle(.secondary)
            Text("Alcove'dan esinlenilmiştir; tüm kod ve görseller özgündür.")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
    }
}
