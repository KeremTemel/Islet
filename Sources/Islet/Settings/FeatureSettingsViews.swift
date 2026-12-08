import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Lock screen

struct LockScreenSettings: View {
    @Bindable var settings: AppSettings
    let preview: () -> Void
    var previewFaceID: () -> Void = {}
    var faceUnlock: FaceUnlock?

    var body: some View {
        Form {
            if let faceUnlock {
                FaceUnlockSection(settings: settings, unlock: faceUnlock)
            }

            Section {
                Toggle("Face ID animasyonu", isOn: $settings.faceIDEnabled)
                if settings.faceIDEnabled {
                    Toggle("Kilit ekranında çentikte kilit göster", isOn: $settings.faceIDOnLockScreen)
                    Picker("Onay rengi", selection: $settings.faceIDTint) {
                        ForEach(FaceIDTint.allCases) { Text($0.title).tag($0) }
                    }
                    Toggle("Açılınca ses çal", isOn: $settings.faceIDSound)
                    Button("Önizle") { previewFaceID() }
                }
            } header: {
                Text("Face ID Animasyonu")
            } footer: {
                Text("Mac kilitliyken çentikten bir kilit simgesi iner; ekran uyanınca kıpırdar. Kilidi yüzün, Touch ID, parola ya da Apple Watch açtığı anda çentikte iPhone'daki gibi bir tarama ve onay işareti oynar.")
            }

            Section {
                Toggle("Kilit ekranında Islet'i göster", isOn: $settings.lockScreenEnabled)
                HStack {
                    Button("Önizle (8 sn)") { preview() }
                    Text("Gerçek görünüm için ⌃⌘Q ile ekranı kilitle.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            } header: {
                Text("Kilit Ekranı")
            } footer: {
                Text("Ekran kilitliyken büyük saat, çalan şarkı ve kontroller şifre alanının üstünde gösterilir. Şifre alanı ve kullanıcı seçimi her zaman görünür kalır.")
            }

            Section("Müzik") {
                Toggle("Çalan şarkıyı göster", isOn: $settings.lockMusicEnabled)
                Picker("Görünüm", selection: $settings.lockMusicStyle) {
                    ForEach(LockMusicStyle.allCases) { Text($0.title).tag($0) }
                }
                .disabled(!settings.lockMusicEnabled)
                Toggle("Ses kaydırıcısı", isOn: $settings.lockShowVolume)
                    .disabled(!settings.lockMusicEnabled)
                LabeledContent("Dikey konum") {
                    HStack {
                        Slider(value: $settings.lockMusicOffset, in: -220...220)
                        Button("Sıfırla") { settings.lockMusicOffset = 0 }
                            .disabled(settings.lockMusicOffset == 0)
                    }
                }
                .disabled(!settings.lockMusicEnabled)
            }

            Section {
                Toggle("Büyük saat ve tarih", isOn: $settings.lockShowClock)
                Toggle("Şifre alanının çevresini koru", isOn: $settings.lockKeepLoginArea)
            } header: {
                Text("Arka plan")
            } footer: {
                Text("Arka plan, Duvar Kâğıdı bölümünde \"Kilit ekranında da oynat\" açıksa canlı duvar kâğıdını kullanır.")
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Wallpaper

struct WallpaperSettings: View {
    @Bindable var settings: AppSettings
    let wallpaper: WallpaperController
    @State private var syncing = false
    @State private var syncResult: String?
    @State private var saving = false
    @State private var saveResult: (ok: Bool, text: String)?
    @State private var pending: Choice?
    @State private var dropTargeted = false
    private var library: WallpaperLibrary { wallpaper.library }
    private let columns = [GridItem(.adaptive(minimum: 112, maximum: 150), spacing: 10, alignment: .top)]

    /// A wallpaper picked in the grid, waiting for *Kaydet*.
    private enum Choice: Equatable {
        case animated(WallpaperSource)
        case video(URL)
        case builtIn(StillWallpaper)
        case image(URL)
    }

    var body: some View {
        Form {
            Section {
                previewCard
            } header: {
                Text("Önizleme")
            }

            Section {
                Toggle("Hareketli duvar kâğıdı", isOn: $settings.wallpaperEnabled)
                LazyVGrid(columns: columns, spacing: 12) {
                    ForEach(WallpaperSource.builtIn) { source in
                        tile(.animated(source), title: source.title) {
                            GradientWallpaperView(style: source, isPaused: true)
                        }
                    }
                    ForEach(library.items.filter(\.isVideo)) { item in
                        userTile(item)
                    }
                    if let outside = outsideVideo {
                        tile(.video(URL(fileURLWithPath: outside)), title: (outside as NSString).lastPathComponent, badge: "film") {
                            Color.black.overlay(Image(systemName: "film").foregroundStyle(.white.opacity(0.7)))
                        }
                    }
                    AddTile(title: "Video ekle…") { choose() }
                }
                .padding(.vertical, 4)
            } header: {
                Text("Hareketli")
            } footer: {
                Text("Islet'in kendi çizdiği animasyonlar ya da kendi videoların (MP4, MOV, M4V). Masaüstü görünmediğinde (tam ekran uygulama, kapalı ekran) oynatma kendiliğinden durur.")
            }

            Section {
                LazyVGrid(columns: columns, spacing: 12) {
                    ForEach(StillWallpaper.allCases) { still in
                        tile(.builtIn(still), title: still.title) {
                            StillWallpaperView(style: still)
                        }
                    }
                    ForEach(library.items.filter { !$0.isVideo }) { item in
                        userTile(item)
                    }
                    AddTile(title: "Resim ekle…") { choose() }
                }
                .padding(.vertical, 4)
                if library.importing > 0 {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("Ekleniyor…").foregroundStyle(.secondary)
                    }
                }
                if let problem = library.problem {
                    Text(problem).font(.caption).foregroundStyle(.orange)
                }
            } header: {
                Text("Hareketsiz")
            } footer: {
                Text("Kaydettiğin resim macOS'un masaüstü resmi olur ve bütün masaüstlerine (Space) geçer. Kendi resimlerini ve videolarını ekleyebilir ya da bu sayfaya sürükleyip bırakabilirsin (JPEG, PNG, HEIC, WebP, GIF…; webden indirilenler JPEG'e çevrilir). Dosyalar Islet'in klasörüne kopyalanır, sağ tıkla silinir. İnternetten indirdiğin resimleri yalnızca kendin kullan: çoğu, sahibinin izni olmadan paylaşılamaz.")
            }

            if settings.wallpaperEnabled && settings.wallpaperSource == .video {
                Section("Ses") {
                    Toggle("Videonun sesini çal", isOn: $settings.wallpaperSound)
                    LabeledContent("Ses düzeyi") {
                        Slider(value: $settings.wallpaperVolume, in: 0...1)
                    }
                    .disabled(!settings.wallpaperSound)
                    Toggle("Müzik çalarken sesi kıs", isOn: $settings.wallpaperDuckForMusic)
                        .disabled(!settings.wallpaperSound)
                }
            }

            Section {
                Toggle("Kilit ekranında da oynat", isOn: $settings.wallpaperOnLockScreen)
                Toggle("Tüm ekranlarda", isOn: $settings.wallpaperAllScreens)
                Toggle("Pildeyken duraklat", isOn: $settings.wallpaperPauseOnBattery)
                HStack {
                    Button(syncing ? "Eşleniyor…" : "Sistem duvar kâğıdını eşle") { sync() }
                        .disabled(syncing || !settings.wallpaperEnabled)
                    if let syncResult {
                        Text(syncResult).font(.caption).foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text("Hareketli duvar kâğıdı seçenekleri")
            } footer: {
                Text("Eşleme, hareketli duvar kâğıdının şu anki karesini macOS duvar kâğıdı olarak ayarlar; böylece giriş ekranı ve Mission Control da aynı görünür.")
            }
        }
        .formStyle(.grouped)
        .dropDestination(for: URL.self) { urls, _ in
            add(urls)
            return true
        } isTargeted: { dropTargeted = $0 }
        .overlay {
            if dropTargeted {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 3, dash: [10, 6]))
                    .padding(6)
                    .allowsHitTesting(false)
            }
        }
    }

    // MARK: Preview

    private var screenAspect: CGFloat {
        guard let frame = NSScreen.main?.frame, frame.height > 0 else { return 16 / 10 }
        return frame.width / frame.height
    }

    private var previewCard: some View {
        HStack(alignment: .center, spacing: 18) {
            Group {
                if let pending {
                    picture(pending, live: true)
                } else {
                    ZStack {
                        Color.secondary.opacity(0.12)
                        Image(systemName: "photo.on.rectangle.angled").font(.title).foregroundStyle(.secondary)
                    }
                }
            }
            .frame(width: 260, height: 260 / screenAspect)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.primary.opacity(0.15), lineWidth: 1)
            }
            .overlay { if saving { ProgressView() } }

            VStack(alignment: .leading, spacing: 10) {
                if let pending {
                    Text(title(pending)).font(.headline).lineLimit(2)
                    Text(isCurrent(pending) ? "Şu an bu duvar kâğıdı kullanılıyor." : kindText(pending))
                        .font(.caption).foregroundStyle(.secondary)
                    HStack {
                        Button("Vazgeç") { self.pending = nil; saveResult = nil }
                            .keyboardShortcut(.cancelAction)
                        Button("Duvar kâğıdı olarak kaydet") { save(pending) }
                            .buttonStyle(.borderedProminent)
                            .keyboardShortcut(.defaultAction)
                            .disabled(saving || isCurrent(pending))
                    }
                } else {
                    Text("Bir duvar kâğıdı seç").font(.headline)
                    Text("Aşağıdan birine tıkla; burada önizlenir. Masaüstün, *Duvar kâğıdı olarak kaydet*'e basana kadar değişmez.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if let saveResult {
                    Label(saveResult.text, systemImage: saveResult.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(saveResult.ok ? Color.green : Color.orange)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 6)
    }

    @ViewBuilder
    private func picture(_ choice: Choice, live: Bool) -> some View {
        switch choice {
        case .animated(let source):
            GradientWallpaperView(style: source, isPaused: !live)
        case .builtIn(let still):
            StillWallpaperView(style: still)
        case .video(let url), .image(let url):
            if let item = library.items.first(where: { $0.url == url }), let image = library.thumbnail(item) {
                Image(nsImage: image).resizable().scaledToFill()
            } else {
                Color.black.overlay(Image(systemName: "film").foregroundStyle(.white.opacity(0.7)))
            }
        }
    }

    private func title(_ choice: Choice) -> String {
        switch choice {
        case .animated(let source): source.title
        case .builtIn(let still): still.title
        case .video(let url), .image(let url): url.deletingPathExtension().lastPathComponent
        }
    }

    private func kindText(_ choice: Choice) -> String {
        switch choice {
        case .animated: "Hareketli · Islet çizer, masaüstünde oynar."
        case .video: "Video · masaüstünde döngüyle oynar."
        case .builtIn, .image: "Hareketsiz · macOS masaüstü resmi olur, bütün masaüstlerine geçer."
        }
    }

    private func isCurrent(_ choice: Choice) -> Bool {
        switch choice {
        case .animated(let source):
            settings.wallpaperEnabled && settings.wallpaperSource == source
        case .video(let url):
            settings.wallpaperEnabled && settings.wallpaperSource == .video && settings.wallpaperVideoPath == url.path
        case .builtIn(let still):
            !settings.wallpaperEnabled && settings.wallpaperStill == still.rawValue
        case .image(let url):
            !settings.wallpaperEnabled && settings.wallpaperStill == url.path
        }
    }

    // MARK: Tiles

    private func tile<Content: View>(_ choice: Choice, title: String, badge: String? = nil,
                                     @ViewBuilder content: @escaping () -> Content) -> WallpaperTile<Content> {
        WallpaperTile(title: title, selected: pending == choice, inUse: isCurrent(choice), badge: badge, content: content) {
            pending = choice
            saveResult = nil
        }
    }

    /// The live video, when it's a file outside the library (picked before the library existed).
    private var outsideVideo: String? {
        let path = settings.wallpaperVideoPath
        guard !path.isEmpty, FileManager.default.fileExists(atPath: path),
              !library.items.contains(where: { $0.url.path == path }) else { return nil }
        return path
    }

    private func choice(for item: WallpaperLibrary.Item) -> Choice {
        item.isVideo ? .video(item.url) : .image(item.url)
    }

    private func userTile(_ item: WallpaperLibrary.Item) -> some View {
        tile(choice(for: item), title: item.title, badge: item.isVideo ? "film" : nil) {
            if let image = library.thumbnail(item) {
                Image(nsImage: image).resizable().scaledToFill()
            } else {
                Color.secondary.opacity(0.15)
            }
        }
        .contextMenu {
            Button("Finder'da göster") { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
            Button("Sil", role: .destructive) {
                if pending == choice(for: item) { pending = nil }
                library.remove(item)
            }
        }
    }

    // MARK: Saving

    private func save(_ choice: Choice) {
        saving = true
        saveResult = nil
        Task { @MainActor in
            // Let the spinner show before a built-in picture is drawn at full size.
            try? await Task.sleep(for: .milliseconds(50))
            let ok: Bool
            switch choice {
            case .animated(let source):
                wallpaper.applyAnimated(source)
                ok = true
            case .video(let url):
                wallpaper.applyVideo(url)
                ok = true
            case .builtIn(let still):
                ok = wallpaper.applyBuiltIn(still)
            case .image(let url):
                ok = wallpaper.applyStill(url, mark: url.path)
            }
            saving = false
            saveResult = ok ? (true, "Kaydedildi: \(title(choice))") : (false, "Duvar kâğıdı değiştirilemedi. Sistem Ayarları › Duvar Kâğıdı açıksa kapatıp yeniden dene.")
            if ok { pending = nil }
        }
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = WallpaperLibrary.types
        panel.allowsMultipleSelection = true
        panel.message = "Duvar kâğıdı olarak eklenecek resimleri ya da videoları seç"
        guard panel.runModal() == .OK else { return }
        add(panel.urls)
    }

    /// Copies the files in; a single one is picked for the preview (not put on yet).
    private func add(_ urls: [URL]) {
        Task { @MainActor in
            let added = await library.add(urls)
            if let item = added.last {
                pending = choice(for: item)
                saveResult = nil
            }
        }
    }

    private func sync() {
        syncing = true
        syncResult = nil
        Task {
            let ok = await wallpaper.syncSystemWallpaper()
            syncing = false
            syncResult = ok ? "Eşlendi" : "Eşlenemedi"
        }
    }
}

/// One wallpaper in the settings grid: a small live picture and its name.
private struct WallpaperTile<Content: View>: View {
    let title: String
    let selected: Bool
    var inUse = false
    var busy = false
    var badge: String?
    @ViewBuilder let content: () -> Content
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 5) {
                content()
                    .frame(width: 112, height: 70)
                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .overlay(alignment: .bottomTrailing) {
                        if let badge {
                            Image(systemName: badge)
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(.white)
                                .padding(4)
                                .background(.black.opacity(0.55), in: Circle())
                                .padding(5)
                        }
                    }
                    .overlay(alignment: .topLeading) {
                        if inUse {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 13, weight: .semibold))
                                .symbolRenderingMode(.palette)
                                .foregroundStyle(.white, Color.green)
                                .shadow(radius: 1.5)
                                .padding(5)
                        }
                    }
                    .overlay { if busy { ProgressView().controlSize(.small) } }
                    .overlay {
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .strokeBorder(selected ? Color.accentColor : Color.primary.opacity(0.12), lineWidth: selected ? 2.5 : 1)
                    }
                Text(title)
                    .font(.caption)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(width: 112)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(inUse ? "\(title) · kullanılıyor" : title)
    }
}

/// The "add your own" tile at the end of a grid.
private struct AddTile: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 5) {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(Color.secondary.opacity(0.5), style: StrokeStyle(lineWidth: 1.2, dash: [5, 4]))
                    .frame(width: 112, height: 70)
                    .overlay { Image(systemName: "plus").font(.title3).foregroundStyle(.secondary) }
                Text(title).font(.caption).foregroundStyle(.secondary).frame(width: 112)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Screen effects

struct EffectsSettings: View {
    @Bindable var settings: AppSettings
    let effects: ScreenEffectsController

    var body: some View {
        Form {
            Section {
                Toggle("Efekt açık", isOn: $settings.effectActive)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                    ForEach(ScreenEffectKind.allCases) { kind in
                        Button {
                            settings.effectKind = kind
                            settings.effectActive = true
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: kind.symbol).frame(width: 18)
                                Text(kind.title).lineLimit(1)
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 10).padding(.vertical, 8)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(settings.effectKind == kind ? Color.accentColor.opacity(settings.effectActive ? 0.3 : 0.15) : Color.primary.opacity(0.05)))
                        }
                        .buttonStyle(.plain)
                    }
                }
            } header: {
                Text("Ekran Efektleri")
            } footer: {
                Text("Efektler tıklamaları engellemez; altındaki her şeyi kullanmaya devam edersin. Notch'taki ❄︎ düğmesinden de açıp kapatabilirsin.")
            }

            if settings.effectKind == .snow {
                Section {
                    Toggle("Pencerelerin ve Dock'un üstünde birikir", isOn: $settings.winterOnWindows)
                    Toggle("Ekranın altında birikir", isOn: $settings.effectAccumulate)
                    Toggle("Kar küreme aracı altı temizlesin", isOn: $settings.winterPlow)
                        .disabled(!settings.effectAccumulate)
                    Toggle("Kardan adamlar", isOn: $settings.winterSnowmen)
                    HStack {
                        Button { effects.addSnowman() } label: { Label("Kardan adam yap", systemImage: "plus") }
                        Button { effects.callPlow() } label: { Label("Küreme aracını çağır", systemImage: "truck.box") }
                            .disabled(!effects.snowActive || !settings.effectAccumulate)
                        Button { effects.clearSnow() } label: { Label("Karı silkele", systemImage: "wind.snow") }
                            .disabled(!effects.snowActive)
                    }
                } header: {
                    Text("Kış")
                } footer: {
                    Text("Kar pencerelerin üst kenarına yağar ve pencereyle birlikte gider; pencereyi hızlıca sallarsan, küçültürsen ya da kapatırsan kar aşağı düşer. Kardan adamları sürükleyip istediğin pencerenin üstüne bırak, giydirmek için üstüne tıkla.")
                }
            }

            Section("Ayarlar") {
                LabeledContent("Yoğunluk") {
                    Slider(value: $settings.effectIntensity, in: 0.1...1)
                }
                LabeledContent("Rüzgâr") {
                    HStack {
                        Image(systemName: "arrow.left").foregroundStyle(.secondary)
                        Slider(value: $settings.effectWind, in: -1...1)
                        Image(systemName: "arrow.right").foregroundStyle(.secondary)
                    }
                }
                Toggle("Tüm ekranlarda", isOn: $settings.effectAllScreens)
                Picker("Otomatik kapat", selection: $settings.effectAutoOffMinutes) {
                    Text("Kapatma").tag(0)
                    Text("5 dakika sonra").tag(5)
                    Text("15 dakika sonra").tag(15)
                    Text("30 dakika sonra").tag(30)
                    Text("1 saat sonra").tag(60)
                }
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Portal

struct PortalSettings: View {
    @Bindable var settings: AppSettings
    let portal: PortalService
    @State private var copied: String?

    var body: some View {
        Form {
            Section {
                Toggle("Portal", isOn: $settings.portalEnabled)
            } header: {
                Text("Portal")
            } footer: {
                Text("iPhone'dan AirDrop ile gönderdiklerin ekranın sağ kenarında açılan portaldan çıkıp sağ üstteki rafa iner. Bir dosyayı ekranın sağ kenarına sürükleyip bırakınca da portala girer ve AirDrop ile gönderilir.")
            }

            Section {
                Toggle("AirDrop ile gelenleri yakala", isOn: $settings.portalWatchAirDrop)
                LabeledContent("Durum") {
                    HStack(spacing: 6) {
                        Circle().fill(airDropColor).frame(width: 8, height: 8)
                        Text(airDropText)
                        if portal.airDropError != nil {
                            Button("İzin ver…") { openFilesPrivacy() }
                            Button("Tekrar dene") { portal.retryAirDropWatch() }
                        }
                    }
                }
                Toggle("Efekti ve rafı bu Mac'te göster", isOn: $settings.portalShowOnMac)
                Toggle("Gelen dosyaları tepsiye de ekle", isOn: $settings.portalAddToTray)
                Toggle("Gelen fotoğrafları panoya kopyala", isOn: $settings.portalCopyImages)
                Toggle("Ses çal", isOn: $settings.portalSound)
            } header: {
                Text("iPhone'dan gelenler")
            } footer: {
                Text("Islet yalnızca İndirilenler klasörüne yeni gelen dosyanın AirDrop'tan gelip gelmediğine bakar; tarayıcı indirmelerine dokunmaz. Efekt kapalıyken gelenler notch'ta gösterilir.")
            }
            .disabled(!settings.portalEnabled)

            Section {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                    ForEach(PortalEffect.allCases) { effect in
                        effectCard(effect)
                    }
                }
                .padding(.vertical, 4)
                HStack {
                    Button("Dene") { portal.previewEffect() }
                    Text("Efekt, fare hangi ekrandaysa onun sağ kenarında oynar.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            } header: {
                Text("Efekt")
            }
            .disabled(!settings.portalEnabled)

            Section {
                LabeledContent("Gönderme bölgesi") {
                    HStack {
                        Text("Kapalı").font(.caption).foregroundStyle(.secondary)
                        Slider(value: $settings.portalSendZone, in: 0...1)
                        Text("Geniş").font(.caption).foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text("Mac'ten gönder")
            } footer: {
                Text("Dosyayı, fotoğrafı veya bir bağlantıyı ekranın sağ kenarına sürükle; portal açılınca bırak. AirDrop penceresi gelir, iPhone'unu seç. Notch'taki Portal sekmesine bırakmak da aynı işi yapar.")
            }
            .disabled(!settings.portalEnabled)

            Section {
                Toggle("Wi-Fi portalını da aç (QR kodu)", isOn: $settings.portalWebEnabled)
                if settings.portalWebEnabled {
                    LabeledContent("Durum") {
                        HStack(spacing: 6) {
                            Circle().fill(statusColor).frame(width: 8, height: 8)
                            Text(statusText)
                        }
                    }
                }
            } header: {
                Text("Wi-Fi portalı (isteğe bağlı)")
            } footer: {
                Text("AirDrop'un olmadığı durumlar için: iPhone Safari'de açılan küçük bir sayfa üzerinden aynı Wi-Fi ağında aktarır. Her şey yerel ağda, şifreli anahtarla kalır.")
            }
            .disabled(!settings.portalEnabled)

            if settings.portalEnabled, settings.portalWebEnabled, portal.isRunning, let url = portal.pairingURL {
                Section {
                    HStack(alignment: .top, spacing: 16) {
                        if let qr = portal.qrImage(for: url, size: 300) {
                            Image(nsImage: qr)
                                .interpolation(.none)
                                .resizable()
                                .frame(width: 150, height: 150)
                                .padding(8)
                                .background(RoundedRectangle(cornerRadius: 12).fill(.white))
                        }
                        VStack(alignment: .leading, spacing: 8) {
                            step(1, "iPhone ile Mac aynı Wi-Fi'da olsun.")
                            step(2, "iPhone kamerasıyla QR kodu okut ve Safari'de aç.")
                            step(3, "Paylaş › Ana Ekrana Ekle ile uygulama gibi kullan.")
                            step(4, "Fotoğrafı seç, portala doğru yukarı fırlat.")
                        }
                        .font(.callout)
                    }
                    linkRow("Bağlantı", url)
                    if let ip = portal.ipURL { linkRow("IP ile", ip) }
                    LabeledContent("Kayıt klasörü") {
                        HStack {
                            Text(portal.saveFolder.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                                .lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
                            Button("Değiştir…") { chooseFolder() }
                            Button("Aç") {
                                try? FileManager.default.createDirectory(at: portal.saveFolder, withIntermediateDirectories: true)
                                NSWorkspace.shared.open(portal.saveFolder)
                            }
                        }
                    }
                    Toggle("Gelen bağlantıları tarayıcıda aç", isOn: $settings.portalOpenLinks)
                    Button("Yeni anahtar oluştur") { portal.regenerateToken() }
                } header: {
                    Text("iPhone'u Wi-Fi ile bağla")
                } footer: {
                    Text("QR kodu açılmazsa \"IP ile\" bağlantısını kullan. Yeni anahtar oluşturunca eski bağlantı çalışmaz; QR kodu yeniden okutman gerekir.")
                }
            }
        }
        .formStyle(.grouped)
    }

    private func effectCard(_ effect: PortalEffect) -> some View {
        let selected = settings.portalEffect == effect
        return Button {
            settings.portalEffect = effect
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                ZStack(alignment: .topTrailing) {
                    LinearGradient(colors: [Color(red: 0.05, green: 0.12, blue: 0.28), Color(red: 0.1, green: 0.32, blue: 0.55)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                    PortalEffectPreview(effect: effect, radius: 44)
                    if selected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 16))
                            .foregroundStyle(.white, Color.accentColor)
                            .padding(7)
                    }
                }
                .frame(height: 96)
                .clipped()
                VStack(alignment: .leading, spacing: 1) {
                    Text(effect.title).font(.callout.weight(.semibold))
                    Text(effect.subtitle).font(.caption).foregroundStyle(.secondary)
                }
                .padding(.horizontal, 10).padding(.vertical, 7)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Color.primary.opacity(0.04))
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(selected ? Color.accentColor : Color.primary.opacity(0.1), lineWidth: selected ? 2 : 1))
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var airDropColor: Color {
        if !settings.portalEnabled || !settings.portalWatchAirDrop { return .gray }
        if portal.airDropError != nil { return .orange }
        return portal.watchingAirDrop ? .green : .gray
    }

    private var airDropText: String {
        if !settings.portalEnabled || !settings.portalWatchAirDrop { return "Kapalı" }
        if let error = portal.airDropError { return error }
        return portal.watchingAirDrop ? "İzleniyor · İndirilenler" : "Başlatılıyor…"
    }

    private func openFilesPrivacy() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_FilesAndFolders") {
            NSWorkspace.shared.open(url)
        }
    }

    private var statusColor: Color {
        if !portal.isRunning { return .red }
        return portal.isPhoneConnected ? .green : .orange
    }

    private var statusText: String {
        if !portal.isRunning { return portal.errorMessage ?? "Kapalı" }
        if portal.isPhoneConnected { return "\(portal.phoneName ?? "iPhone") bağlı" }
        return "Hazır · port \(portal.port) · telefon bekleniyor"
    }

    private func step(_ n: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("\(n)")
                .font(.caption.weight(.bold))
                .frame(width: 18, height: 18)
                .background(Circle().fill(Color.accentColor.opacity(0.25)))
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func linkRow(_ title: String, _ url: URL) -> some View {
        LabeledContent(title) {
            HStack {
                Text(url.absoluteString.replacingOccurrences(of: settings.portalToken, with: "•••"))
                    .lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
                    .textSelection(.disabled)
                Button(copied == title ? "Kopyalandı" : "Kopyala") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(url.absoluteString, forType: .string)
                    copied = title
                }
            }
        }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = portal.saveFolder
        panel.message = "Portal'dan gelen dosyaların kaydedileceği klasörü seç"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        settings.portalFolderPath = url.path
        portal.folderChanged()
    }
}

// MARK: - AI agents

struct AgentSettings: View {
    @Bindable var settings: AppSettings
    let hub: AgentHub
    @State private var confirmInstall = false

    var body: some View {
        Form {
            Section {
                Toggle("Ajanları notch'ta göster", isOn: $settings.agentsEnabled)
                LabeledContent("Durum") {
                    if !settings.agentsEnabled {
                        Text("Kapalı").foregroundStyle(.secondary)
                    } else if hub.port > 0 {
                        Label("Dinliyor (yalnızca bu Mac)", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    } else {
                        Label(hub.errorMessage ?? "Başlatılamadı", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    }
                }
            } header: {
                Text("Yapay Zekâ Ajanları")
            } footer: {
                Text("Claude Code bir görev üzerinde çalışırken çentikte küçük bir kıvılcım döner; bitirince haber verir. Bir komut için izin istediğinde çentik turuncu yanar ve İzin ver / Reddet düğmeleri çıkar. Riskli görünen komutlar (rm -rf, sudo, git push --force…) kırmızıyla işaretlenir.")
            }

            Section {
                LabeledContent("Claude Code") {
                    if hub.claudeHooksInstalled {
                        Label("Bağlı", systemImage: "link").foregroundStyle(.green)
                    } else {
                        Text("Bağlı değil").foregroundStyle(.secondary)
                    }
                }
                HStack {
                    if hub.claudeHooksInstalled {
                        Button("Bağlantıyı kaldır", role: .destructive) { hub.uninstallClaudeHooks() }
                    } else {
                        Button("Claude Code'a bağla…") { confirmInstall = true }
                            .disabled(!settings.agentsEnabled)
                    }
                    Spacer()
                    Button("Ayar dosyasını göster") {
                        NSWorkspace.shared.activateFileViewerSelecting([AgentHub.claudeSettingsURL])
                    }
                    .disabled(!FileManager.default.fileExists(atPath: AgentHub.claudeSettingsURL.path))
                }
                if let error = hub.errorMessage, settings.agentsEnabled {
                    Text(error).foregroundStyle(.orange).font(.callout)
                }
            } header: {
                Text("Bağlantı")
            } footer: {
                Text("Bağlamak, ~/.claude/settings.json dosyasına Islet'in kancalarını (hooks) ekler; dosyadaki diğer her şey olduğu gibi kalır ve önce yanına bir yedek (settings.json.islet-backup) alınır. Kancalar yalnızca bu Mac'teki Islet'e, anahtarla korunan bir adresten konuşur. Islet kapalıysa ya da bir isteği cevaplamazsan Claude her zamanki gibi kendi penceresinde sorar. Yeni ayar, Claude Code'un yeni oturumlarında geçerli olur.")
            }
            .confirmationDialog("Claude Code'a bağlansın mı?", isPresented: $confirmInstall) {
                Button("Bağla") { hub.installClaudeHooks() }
            } message: {
                Text("~/.claude/settings.json dosyasına Islet kancaları eklenecek (yedek alınır). İzin isteklerini artık çentikten de cevaplayabileceksin.")
            }

            Section("Davranış") {
                Toggle("İzin isteyince çentiği aç", isOn: $settings.agentsAutoShow)
                Toggle("İzin isteyince ses çal", isOn: $settings.agentsSound)
                Toggle("Çalışırken çentikte göster", isOn: $settings.agentsShowWorking)
                Toggle("Bitince haber ver", isOn: $settings.agentsPeekOnDone)
            }
        }
        .formStyle(.grouped)
        .onAppear { hub.refreshInstallState() }
    }
}

// MARK: - Weather

struct WeatherSettings: View {
    @Bindable var settings: AppSettings
    let weather: WeatherService
    @State private var query = ""
    @State private var results: [WeatherService.Place] = []
    @State private var searching = false

    var body: some View {
        Form {
            Section {
                Toggle("Hava durumunu notch'ta göster", isOn: $settings.weatherEnabled)
                    .onChange(of: settings.weatherEnabled) { _, on in if on { weather.refresh() } }
                Toggle("Fahrenheit kullan", isOn: $settings.weatherFahrenheit)
                    .onChange(of: settings.weatherFahrenheit) { _, _ in weather.refresh() }
            } header: {
                Text("Hava Durumu")
            } footer: {
                Text("Açık olduğunda notch açıkken başlıkta sıcaklık görünür; tıklayınca saatlik ve 3 günlük tahmin açılır. Veriler Open-Meteo'dan (ücretsiz, hesap gerekmez) yarım saatte bir alınır; yalnızca seçtiğin şehrin yaklaşık koordinatları gönderilir.")
            }

            Section("Şehir") {
                LabeledContent("Seçili") {
                    Text(settings.weatherCity.isEmpty ? "Seçilmedi" : settings.weatherCity)
                        .foregroundStyle(settings.weatherCity.isEmpty ? .secondary : .primary)
                }
                HStack {
                    TextField("Şehir ara (ör. İstanbul)", text: $query)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit(search)
                    Button("Ara", action: search).disabled(query.trimmingCharacters(in: .whitespaces).count < 2)
                    if searching { ProgressView().controlSize(.small) }
                }
                ForEach(results) { place in
                    Button {
                        weather.choose(place)
                        settings.weatherEnabled = true
                        results = []
                        query = ""
                    } label: {
                        HStack {
                            Text(place.name)
                            Text(place.detail).foregroundStyle(.secondary)
                            Spacer()
                            if place.name == settings.weatherCity { Image(systemName: "checkmark") }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }

            if let current = weather.current {
                Section("Şu an") {
                    LabeledContent(settings.weatherCity) {
                        Label("\(Int(current.temperature.rounded()))\(weather.unit) · \(WeatherService.title(current.code))",
                              systemImage: WeatherService.symbol(current.code, isDay: current.isDay))
                            .symbolRenderingMode(.multicolor)
                    }
                    if let updated = weather.updatedAt {
                        LabeledContent("Güncellendi", value: updated.formatted(date: .omitted, time: .shortened))
                    }
                }
            } else if let error = weather.errorMessage {
                Section { Text(error).foregroundStyle(.orange) }
            }
        }
        .formStyle(.grouped)
    }

    private func search() {
        searching = true
        Task {
            results = await WeatherService.search(query)
            searching = false
        }
    }
}
