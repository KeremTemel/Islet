import AppKit
import Observation

enum WidgetCategory: String, CaseIterable, Identifiable {
    case time, music, nature, system, productivity, personal
    var id: String { rawValue }
    var title: String {
        switch self {
        case .time: "Saat ve takvim"
        case .music: "Müzik"
        case .nature: "Hava ve gökyüzü"
        case .system: "Mac"
        case .productivity: "Üretkenlik"
        case .personal: "Kişisel"
        }
    }
    var symbol: String {
        switch self {
        case .time: "clock.fill"
        case .music: "music.note"
        case .nature: "cloud.sun.fill"
        case .system: "laptopcomputer"
        case .productivity: "checklist"
        case .personal: "heart.fill"
        }
    }
}

enum WidgetKind: String, Codable, CaseIterable, Identifiable {
    // Listed in gallery order.
    case clock, worldClock, month, agenda, countdown, progress
    case music, vinyl, lyrics
    case weather, sun, moon
    case system, network, battery, shortcuts
    case timer, stopwatch, note, apps
    case photo, proverb
    var id: String { rawValue }

    var category: WidgetCategory {
        switch self {
        case .clock, .worldClock, .month, .agenda, .countdown, .progress: .time
        case .music, .vinyl, .lyrics: .music
        case .weather, .sun, .moon: .nature
        case .system, .network, .battery, .shortcuts: .system
        case .timer, .stopwatch, .note, .apps: .productivity
        case .photo, .proverb: .personal
        }
    }

    var title: String {
        switch self {
        case .clock: "Saat"
        case .worldClock: "Dünya Saati"
        case .month: "Ay Takvimi"
        case .agenda: "Yaklaşanlar"
        case .countdown: "Geri Sayım"
        case .progress: "Zaman Akışı"
        case .music: "Şarkı"
        case .vinyl: "Plak"
        case .lyrics: "Şarkı Sözleri"
        case .weather: "Hava Durumu"
        case .sun: "Gün Işığı"
        case .moon: "Ay Evresi"
        case .system: "Sistem"
        case .network: "Ağ Hızı"
        case .battery: "Pil"
        case .shortcuts: "Kısayollar"
        case .timer: "Zamanlayıcı"
        case .stopwatch: "Kronometre"
        case .note: "Yapışkan Not"
        case .apps: "Uygulamalar"
        case .photo: "Fotoğraf"
        case .proverb: "Günün Sözü"
        }
    }

    var symbol: String {
        switch self {
        case .clock: "clock.fill"
        case .worldClock: "globe.europe.africa.fill"
        case .month: "calendar"
        case .agenda: "list.bullet.rectangle.fill"
        case .countdown: "hourglass"
        case .progress: "chart.bar.fill"
        case .music: "music.note"
        case .vinyl: "record.circle"
        case .lyrics: "quote.bubble.fill"
        case .weather: "cloud.sun.fill"
        case .sun: "sunrise.fill"
        case .moon: "moon.stars.fill"
        case .system: "cpu.fill"
        case .network: "arrow.up.arrow.down"
        case .battery: "battery.75percent"
        case .shortcuts: "switch.2"
        case .timer: "timer"
        case .stopwatch: "stopwatch.fill"
        case .note: "note.text"
        case .apps: "square.grid.2x2.fill"
        case .photo: "photo.fill"
        case .proverb: "text.quote"
        }
    }

    var tint: NSColor {
        switch self {
        case .clock: .systemOrange
        case .worldClock: .systemTeal
        case .month: .systemRed
        case .agenda: .systemRed
        case .countdown: .systemPurple
        case .progress: .systemMint
        case .music: .systemPink
        case .vinyl: .systemBrown
        case .lyrics: .systemPink
        case .weather: .systemBlue
        case .sun: .systemYellow
        case .moon: .systemIndigo
        case .system: .systemGreen
        case .network: .systemCyan
        case .battery: .systemGreen
        case .shortcuts: .systemGray
        case .timer: .systemOrange
        case .stopwatch: .systemOrange
        case .note: .systemYellow
        case .apps: .systemIndigo
        case .photo: .systemPink
        case .proverb: .systemPurple
        }
    }

    var blurb: String {
        switch self {
        case .clock: "Analog saat ve tarih"
        case .worldClock: "Başka şehirlerde saat kaç"
        case .month: "Bu ay, etkinlikli günler"
        case .agenda: "Sıradaki etkinliklerin"
        case .countdown: "Önemli bir güne kalan"
        case .progress: "Gün, hafta, ay, yıl ne kadar geçti"
        case .music: "Çalan şarkı ve kontroller"
        case .vinyl: "Çalarken dönen bir plak"
        case .lyrics: "Çalan şarkının sözleri akar"
        case .weather: "Sıcaklık ve tahmin"
        case .sun: "Gün doğumu ve batımı"
        case .moon: "Bu geceki ay"
        case .system: "İşlemci, bellek, disk"
        case .network: "İndirme ve yükleme hızı"
        case .battery: "Şarj ve kalan süre"
        case .shortcuts: "Kafein, klavye kilidi, bekleme"
        case .timer: "Tek tıkla 5/15/25 dk"
        case .stopwatch: "Başlat, durdur, sıfırla"
        case .note: "Hızlı bir not"
        case .apps: "Sık açtığın uygulamalar"
        case .photo: "Sevdiğin fotoğraflar"
        case .proverb: "Her gün bir atasözü"
        }
    }

    var canBeLarge: Bool {
        switch self {
        case .month, .agenda, .music, .vinyl, .lyrics, .weather, .note, .apps, .photo: true
        default: false
        }
    }

    var defaultSize: WidgetSize {
        switch self {
        case .worldClock, .network, .lyrics, .progress: .wide
        default: .small
        }
    }

    var sizes: [WidgetSize] { canBeLarge ? WidgetSize.allCases : [.small, .wide] }
}

enum WidgetSize: String, Codable, CaseIterable, Identifiable {
    case small, wide, large
    var id: String { rawValue }
    var title: String {
        switch self {
        case .small: "Küçük"
        case .wide: "Geniş"
        case .large: "Büyük"
        }
    }
}

/// Where a widget lives. Only the desktop now; `notch` is still read so widgets saved by the island's
/// old "Widget'lar" tab can be recognised and dropped.
enum WidgetPlace: String, Codable, CaseIterable, Identifiable {
    case desktop, notch
    var id: String { rawValue }
    var title: String { self == .desktop ? "Masaüstü" : "Çentik" }
}

/// One widget, with whatever it needs to remember.
struct WidgetItem: Codable, Identifiable, Equatable {
    var id = UUID()
    var kind: WidgetKind
    var size: WidgetSize = .small
    var place: WidgetPlace = .desktop
    var title = ""
    var date: Date?
    var zones: [String] = []
    var paths: [String] = []
    var text = ""
    /// Free number a widget may keep (the stopwatch's banked seconds).
    var value: Double = 0
    /// Desktop position: the window's left edge and top edge in screen coordinates.
    var x: Double?
    var y: Double?

    var wide: Bool {
        get { size != .small }
        set { size = newValue ? (size == .large ? .large : .wide) : .small }
    }

    init(kind: WidgetKind, place: WidgetPlace = .desktop, size: WidgetSize? = nil) {
        self.kind = kind
        self.place = place
        self.size = size.flatMap { kind.sizes.contains($0) ? $0 : nil } ?? kind.defaultSize
        switch kind {
        case .worldClock:
            zones = ["Europe/London", "America/New_York", "Asia/Tokyo"]
        case .countdown:
            title = "Yılbaşı"
            let cal = Calendar.current
            date = cal.date(from: DateComponents(year: cal.component(.year, from: Date()) + 1, month: 1, day: 1))
        case .apps:
            paths = WidgetItem.defaultApps
        default:
            break
        }
    }

    static let defaultApps = [
        "/System/Library/CoreServices/Finder.app", "/Applications/Safari.app", "/System/Applications/Notes.app",
        "/System/Applications/Calendar.app", "/System/Applications/Music.app", "/System/Applications/Photos.app",
        "/System/Applications/Messages.app", "/System/Applications/System Settings.app",
        "/System/Applications/Mail.app", "/System/Applications/Maps.app", "/System/Applications/Reminders.app",
        "/System/Applications/FaceTime.app", "/System/Applications/App Store.app", "/System/Applications/Podcasts.app",
        "/System/Applications/Utilities/Terminal.app", "/System/Applications/Preview.app",
    ].filter { FileManager.default.fileExists(atPath: $0) }

    private enum CodingKeys: String, CodingKey {
        case id, kind, size, place, title, date, zones, paths, text, value, x, y
        case wide // older boards
    }

    // Tolerant decoding, so an older saved board still loads after fields are added.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        kind = try c.decode(WidgetKind.self, forKey: .kind)
        if let saved = try? c.decodeIfPresent(WidgetSize.self, forKey: .size) {
            size = kind.sizes.contains(saved) ? saved : .wide
        } else {
            size = (try c.decodeIfPresent(Bool.self, forKey: .wide) ?? false) ? .wide : .small
        }
        place = (try? c.decodeIfPresent(WidgetPlace.self, forKey: .place)) ?? .desktop
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        date = try c.decodeIfPresent(Date.self, forKey: .date)
        zones = try c.decodeIfPresent([String].self, forKey: .zones) ?? []
        paths = try c.decodeIfPresent([String].self, forKey: .paths) ?? []
        text = try c.decodeIfPresent(String.self, forKey: .text) ?? ""
        value = try c.decodeIfPresent(Double.self, forKey: .value) ?? 0
        x = try c.decodeIfPresent(Double.self, forKey: .x)
        y = try c.decodeIfPresent(Double.self, forKey: .y)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(kind, forKey: .kind)
        try c.encode(size, forKey: .size)
        try c.encode(place, forKey: .place)
        if !title.isEmpty { try c.encode(title, forKey: .title) }
        try c.encodeIfPresent(date, forKey: .date)
        if !zones.isEmpty { try c.encode(zones, forKey: .zones) }
        if !paths.isEmpty { try c.encode(paths, forKey: .paths) }
        if !text.isEmpty { try c.encode(text, forKey: .text) }
        if value != 0 { try c.encode(value, forKey: .value) }
        try c.encodeIfPresent(x, forKey: .x)
        try c.encodeIfPresent(y, forKey: .y)
    }
}

/// Every widget the user added, on the desktop and in the island, in order.
@MainActor
@Observable
final class WidgetBoard {
    private(set) var items: [WidgetItem] = []
    @ObservationIgnored private let settings: AppSettings

    init(settings: AppSettings) {
        self.settings = settings
        if let data = settings.widgetsJSON.data(using: .utf8), !settings.widgetsJSON.isEmpty,
           let saved = try? JSONDecoder().decode([WidgetItem].self, from: data) {
            // The island no longer has a widget tab: whatever was kept there goes.
            items = saved.filter { $0.place == .desktop }
            if items.count != saved.count { save() }
        }
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(items), let text = String(data: data, encoding: .utf8) else { return }
        settings.widgetsJSON = text
    }

    func items(on place: WidgetPlace) -> [WidgetItem] { items.filter { $0.place == place } }

    func item(_ id: UUID) -> WidgetItem? { items.first { $0.id == id } }

    @discardableResult
    func add(_ kind: WidgetKind, to place: WidgetPlace = .desktop, size: WidgetSize? = nil) -> WidgetItem {
        let item = WidgetItem(kind: kind, place: place, size: size)
        items.append(item)
        save()
        return item
    }

    func remove(_ id: UUID) {
        items.removeAll { $0.id == id }
        save()
    }

    func update(_ item: WidgetItem) {
        guard let index = items.firstIndex(where: { $0.id == item.id }), items[index] != item else { return }
        items[index] = item
        save()
    }

    func setOrigin(_ id: UUID, x: Double, y: Double) {
        guard var item = item(id) else { return }
        item.x = x
        item.y = y
        update(item)
    }

    /// Reorders within one place (Settings list drag).
    func move(on place: WidgetPlace, fromOffsets source: IndexSet, toOffset destination: Int) {
        var row = items(on: place)
        row.move(fromOffsets: source, toOffset: destination)
        items = items.filter { $0.place != place } + row
        save()
    }
}
