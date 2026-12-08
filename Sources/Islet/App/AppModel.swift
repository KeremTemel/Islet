import AppKit
import Observation

/// Shared services, created once and handed to every view.
@MainActor
final class AppModel {
    let settings = AppSettings.shared
    let media = MediaController()
    let battery = BatteryService()
    let calendar = CalendarService()
    let tray = FileTrayStore()
    let timer = TimerService()
    let clipboard = ClipboardStore()
    let keepAwake = KeepAwakeService()
    let portal = PortalService()
    lazy var effects = ScreenEffectsController(settings: settings)
    lazy var wallpaper = WallpaperController(model: self)
    lazy var agents = AgentHub(settings: settings)
    lazy var line = LineController(settings: settings)
    lazy var snap = SnapController(settings: settings)
    lazy var keyLock = KeyboardLock(settings: settings)
    lazy var cleaner = AppCleaner()
    lazy var standby = StandbyController(model: self)
    lazy var menuBar = MenuBarHider(settings: settings)
    lazy var faceID = FaceIDController(settings: settings)
    lazy var faceUnlock = FaceUnlock(settings: settings)
    lazy var rug = DesktopRug(settings: settings)
    lazy var terminal = TerminalStyler(settings: settings)
    lazy var widgets = WidgetBoard(settings: settings)
    lazy var desktopWidgets = DesktopWidgetHost(model: self)
    lazy var systemStats = SystemStats()
    lazy var phoneDisplay = PhoneDisplayService(settings: settings)
    let weather = WeatherService()
    let lyrics = LyricsService()
    let outputs = AudioOutputs()

    var openSettings: (SettingsSection?) -> Void = { _ in }
    var previewLockScreen: () -> Void = {}
}

enum SettingsSection: String, CaseIterable, Identifiable, Hashable {
    case general, nowPlaying, hud, battery, calendar, weather, connectivity, extras, widgets, menuBar, line, snap, tools, cleaner, standby, agents, lockScreen, wallpaper, rug, terminal, phoneDisplay, effects, portal, permissions, about
    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: "Genel"
        case .nowPlaying: "Şu An Çalan"
        case .hud: "Ses & Parlaklık"
        case .battery: "Pil"
        case .calendar: "Takvim"
        case .weather: "Hava Durumu"
        case .agents: "Yapay Zekâ Ajanları"
        case .connectivity: "Bağlantı"
        case .extras: "Tepsi & Ekstralar"
        case .widgets: "Widget'lar"
        case .menuBar: "Menü Çubuğu"
        case .line: "Çamaşır İpi"
        case .snap: "Pencere Yerleştirme"
        case .tools: "Kahve & Klavye Kilidi"
        case .cleaner: "Uygulama Temizleyici"
        case .standby: "Bekleme Modu"
        case .lockScreen: "Kilit Ekranı"
        case .wallpaper: "Duvar Kâğıdı"
        case .rug: "Masaüstü Halısı"
        case .terminal: "Terminal Görünümü"
        case .phoneDisplay: "iPhone'dan Mac'e"
        case .effects: "Ekran Efektleri"
        case .portal: "Portal"
        case .permissions: "İzinler"
        case .about: "Hakkında"
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape.fill"
        case .nowPlaying: "music.note"
        case .hud: "speaker.wave.2.fill"
        case .battery: "battery.75percent"
        case .calendar: "calendar"
        case .weather: "cloud.sun.fill"
        case .agents: "sparkles"
        case .connectivity: "airpods"
        case .extras: "tray.full.fill"
        case .widgets: "square.grid.2x2.fill"
        case .menuBar: "menubar.rectangle"
        case .line: "tshirt.fill"
        case .snap: "rectangle.split.2x2.fill"
        case .tools: "cup.and.saucer.fill"
        case .cleaner: "trash.fill"
        case .standby: "clock.fill"
        case .lockScreen: "lock.fill"
        case .wallpaper: "photo.on.rectangle.angled"
        case .rug: "square.grid.3x3.square"
        case .terminal: "apple.terminal.fill"
        case .phoneDisplay: "iphone.gen3"
        case .effects: "snowflake"
        case .portal: "hurricane"
        case .permissions: "lock.shield.fill"
        case .about: "info.circle.fill"
        }
    }

    var tint: NSColor {
        switch self {
        case .general: .systemGray
        case .nowPlaying: .systemPink
        case .hud: .systemBlue
        case .battery: .systemGreen
        case .calendar: .systemRed
        case .weather: .systemBlue
        case .agents: .systemOrange
        case .connectivity: .systemIndigo
        case .extras: .systemOrange
        case .widgets: .systemIndigo
        case .menuBar: .systemGray
        case .line: .systemTeal
        case .snap: .systemIndigo
        case .tools: .systemBrown
        case .cleaner: .systemRed
        case .standby: .systemYellow
        case .lockScreen: .systemBlue
        case .wallpaper: .systemMint
        case .rug: .systemRed
        case .terminal: .darkGray
        case .phoneDisplay: .systemBlue
        case .effects: .systemCyan
        case .portal: .systemPurple
        case .permissions: .systemTeal
        case .about: .systemPurple
        }
    }
}
