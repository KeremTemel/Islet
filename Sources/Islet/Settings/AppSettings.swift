import Foundation
import Observation

enum DisplayChoice: String, CaseIterable, Identifiable {
    case builtIn, main
    var id: String { rawValue }
    var title: String {
        switch self {
        case .builtIn: "Dahili ekran"
        case .main: "Ana ekran (menü çubuğu olan)"
        }
    }
}

enum HUDStyle: String, CaseIterable, Identifiable {
    case white, accent, artwork
    var id: String { rawValue }
    var title: String {
        switch self {
        case .white: "Beyaz"
        case .accent: "Vurgu rengi"
        case .artwork: "Albüm kapağı rengi"
        }
    }
}

enum MediaSourcePreference: String, CaseIterable, Identifiable {
    case automatic, music, spotify, browser
    var id: String { rawValue }
    var title: String {
        switch self {
        case .automatic: "Otomatik"
        case .music: "Apple Music"
        case .spotify: "Spotify"
        case .browser: "Tarayıcı (YouTube Music vb.)"
        }
    }
}

enum HomeLayout: String, CaseIterable, Identifiable {
    case duo, nowPlaying, calendar
    var id: String { rawValue }
    var title: String {
        switch self {
        case .duo: "Şu an çalan + Takvim"
        case .nowPlaying: "Sadece şu an çalan"
        case .calendar: "Sadece takvim (ay görünümü)"
        }
    }
}

enum LockMusicStyle: String, CaseIterable, Identifiable {
    case glass, dark, clear
    var id: String { rawValue }
    var title: String {
        switch self {
        case .glass: "Kapaktan cam"
        case .dark: "Koyu"
        case .clear: "Saydam"
        }
    }
}

/// What the live (moving) wallpaper shows: a video file or one of Islet's own drawn animations.
enum WallpaperSource: String, CaseIterable, Identifiable {
    case video, aurora, ocean, sunset, nebula, forest, lava, candy, midnight, mint, peach, waves, stars, orbs
    var id: String { rawValue }
    var title: String {
        switch self {
        case .video: "Video dosyası"
        case .aurora: "Kutup ışığı"
        case .ocean: "Okyanus"
        case .sunset: "Gün batımı"
        case .nebula: "Bulutsu"
        case .forest: "Orman"
        case .lava: "Lav"
        case .candy: "Şeker"
        case .midnight: "Gece yarısı"
        case .mint: "Nane"
        case .peach: "Şeftali"
        case .waves: "Dalgalar"
        case .stars: "Yıldızlar"
        case .orbs: "Işık küreleri"
        }
    }
    /// Islet's own animations (everything but a video).
    static var builtIn: [WallpaperSource] { allCases.filter { $0 != .video } }
}

enum ScreenEffectKind: String, CaseIterable, Identifiable {
    case snow, rain, mud, leaves, sakura, confetti, hearts, bubbles, fireflies
    var id: String { rawValue }
    var title: String {
        switch self {
        case .snow: "Kar"
        case .rain: "Yağmur"
        case .mud: "Çamur"
        case .leaves: "Sonbahar yaprakları"
        case .sakura: "Kiraz çiçekleri"
        case .confetti: "Konfeti"
        case .hearts: "Kalpler"
        case .bubbles: "Baloncuklar"
        case .fireflies: "Ateş böcekleri"
        }
    }
    var symbol: String {
        switch self {
        case .snow: "snowflake"
        case .rain: "cloud.rain.fill"
        case .mud: "drop.fill"
        case .leaves: "leaf.fill"
        case .sakura: "camera.macro"
        case .confetti: "party.popper.fill"
        case .hearts: "heart.fill"
        case .bubbles: "bubbles.and.sparkles.fill"
        case .fireflies: "sparkles"
        }
    }
}

enum LineSize: String, CaseIterable, Identifiable {
    case small, medium, large
    var id: String { rawValue }
    var title: String {
        switch self {
        case .small: "Küçük"
        case .medium: "Orta"
        case .large: "Büyük"
        }
    }
    /// Height of a hanging photo.
    var photoHeight: CGFloat {
        switch self {
        case .small: 62
        case .medium: 84
        case .large: 112
        }
    }
}

enum SnapTrigger: String, CaseIterable, Identifiable {
    case function, rightOption, rightCommand, rightControl
    var id: String { rawValue }
    var title: String {
        switch self {
        case .function: "fn (🌐)"
        case .rightOption: "Sağ ⌥ Option"
        case .rightCommand: "Sağ ⌘ Command"
        case .rightControl: "Sağ ⌃ Control"
        }
    }
}

enum SnapAnimation: String, CaseIterable, Identifiable {
    case instant, fluid, brisk, relaxed
    var id: String { rawValue }
    var title: String {
        switch self {
        case .instant: "Anında"
        case .fluid: "Akıcı"
        case .brisk: "Çevik"
        case .relaxed: "Rahat"
        }
    }
    var duration: Double {
        switch self {
        case .instant: 0
        case .fluid: 0.16
        case .brisk: 0.22
        case .relaxed: 0.34
        }
    }
}

enum PortalEffect: String, CaseIterable, Identifiable {
    case rainbow, galaxy, volcano, aurora
    var id: String { rawValue }
    var title: String {
        switch self {
        case .rainbow: "Gökkuşağı"
        case .galaxy: "Galaksi"
        case .volcano: "Volkan"
        case .aurora: "Kutup ışığı"
        }
    }
    var subtitle: String {
        switch self {
        case .rainbow: "Işıktan bir iz"
        case .galaxy: "Gezegenler ve yıldızlar"
        case .volcano: "Sıcak lav ve ateş"
        case .aurora: "Yeşil-mor perdeler"
        }
    }
}

/// All user preferences, persisted to UserDefaults and observable from SwiftUI.
@MainActor
@Observable
final class AppSettings {
    static let shared = AppSettings()

    // MARK: General
    var expandOnHover: Bool = defaultsValue("expandOnHover", true) { didSet { save(expandOnHover, "expandOnHover") } }
    var hoverDelay: Double = defaultsValue("hoverDelay", 0.25) { didSet { save(hoverDelay, "hoverDelay") } }
    var hapticsEnabled: Bool = defaultsValue("hapticsEnabled", true) { didSet { save(hapticsEnabled, "hapticsEnabled") } }
    var swipeToSkip: Bool = defaultsValue("swipeToSkip", true) { didSet { save(swipeToSkip, "swipeToSkip") } }
    var swipeToToggle: Bool = defaultsValue("swipeToToggle", true) { didSet { save(swipeToToggle, "swipeToToggle") } }
    var contrastOutline: Bool = defaultsValue("contrastOutline", false) { didSet { save(contrastOutline, "contrastOutline") } }
    var homeLayout: HomeLayout = defaultsEnum("homeLayout", .duo) { didSet { save(homeLayout.rawValue, "homeLayout") } }

    // MARK: Display
    var displayChoice: DisplayChoice = defaultsEnum("displayChoice", .builtIn) { didSet { save(displayChoice.rawValue, "displayChoice") } }
    var hideInFullscreen: Bool = defaultsValue("hideInFullscreen", true) { didSet { save(hideInFullscreen, "hideInFullscreen") } }
    var hideFromScreenCapture: Bool = defaultsValue("hideFromScreenCapture", false) { didSet { save(hideFromScreenCapture, "hideFromScreenCapture") } }
    var forceSimulatedNotch: Bool = defaultsValue("forceSimulatedNotch", false) { didSet { save(forceSimulatedNotch, "forceSimulatedNotch") } }
    var notchWidthAdjust: Double = defaultsValue("notchWidthAdjust", 0) { didSet { save(notchWidthAdjust, "notchWidthAdjust") } }
    var notchHeightAdjust: Double = defaultsValue("notchHeightAdjust", 0) { didSet { save(notchHeightAdjust, "notchHeightAdjust") } }
    var showMenuBarIcon: Bool = defaultsValue("showMenuBarIcon", true) { didSet { save(showMenuBarIcon, "showMenuBarIcon") } }

    // MARK: Now playing
    var nowPlayingEnabled: Bool = defaultsValue("nowPlayingEnabled", true) { didSet { save(nowPlayingEnabled, "nowPlayingEnabled") } }
    var mediaSource: MediaSourcePreference = defaultsEnum("mediaSource", .automatic) { didSet { save(mediaSource.rawValue, "mediaSource") } }
    var showCompactWhenPaused: Bool = defaultsValue("showCompactWhenPaused", false) { didSet { save(showCompactWhenPaused, "showCompactWhenPaused") } }
    var showWaveform: Bool = defaultsValue("showWaveform", true) { didSet { save(showWaveform, "showWaveform") } }
    var useArtworkColor: Bool = defaultsValue("useArtworkColor", true) { didSet { save(useArtworkColor, "useArtworkColor") } }
    var peekOnTrackChange: Bool = defaultsValue("peekOnTrackChange", true) { didSet { save(peekOnTrackChange, "peekOnTrackChange") } }

    // MARK: HUD
    var hudEnabled: Bool = defaultsValue("hudEnabled", true) { didSet { save(hudEnabled, "hudEnabled") } }
    var replaceSystemHUD: Bool = defaultsValue("replaceSystemHUD", true) { didSet { save(replaceSystemHUD, "replaceSystemHUD") } }
    var hudStyle: HUDStyle = defaultsEnum("hudStyle", .white) { didSet { save(hudStyle.rawValue, "hudStyle") } }
    var hudShowPercentage: Bool = defaultsValue("hudShowPercentage", false) { didSet { save(hudShowPercentage, "hudShowPercentage") } }
    var hudDuration: Double = defaultsValue("hudDuration", 1.6) { didSet { save(hudDuration, "hudDuration") } }

    // MARK: Battery
    var batteryNotifications: Bool = defaultsValue("batteryNotifications", true) { didSet { save(batteryNotifications, "batteryNotifications") } }
    var lowBatteryThreshold: Double = defaultsValue("lowBatteryThreshold", 20) { didSet { save(lowBatteryThreshold, "lowBatteryThreshold") } }
    var lowBatterySound: Bool = defaultsValue("lowBatterySound", true) { didSet { save(lowBatterySound, "lowBatterySound") } }
    var notifyLowPowerMode: Bool = defaultsValue("notifyLowPowerMode", true) { didSet { save(notifyLowPowerMode, "notifyLowPowerMode") } }
    var showBatteryInHeader: Bool = defaultsValue("showBatteryInHeader", true) { didSet { save(showBatteryInHeader, "showBatteryInHeader") } }

    // MARK: Calendar
    var calendarEnabled: Bool = defaultsValue("calendarEnabled", true) { didSet { save(calendarEnabled, "calendarEnabled") } }
    var eventReminderMinutes: Int = defaultsValue("eventReminderMinutes", 5) { didSet { save(eventReminderMinutes, "eventReminderMinutes") } }
    var eventReminderSound: Bool = defaultsValue("eventReminderSound", true) { didSet { save(eventReminderSound, "eventReminderSound") } }
    var showAllDayEvents: Bool = defaultsValue("showAllDayEvents", true) { didSet { save(showAllDayEvents, "showAllDayEvents") } }
    var hourlyChime: Bool = defaultsValue("hourlyChime", false) { didSet { save(hourlyChime, "hourlyChime") } }

    // MARK: Connectivity
    var bluetoothNotifications: Bool = defaultsValue("bluetoothNotifications", true) { didSet { save(bluetoothNotifications, "bluetoothNotifications") } }

    // MARK: Peeks
    var peekDuration: Double = defaultsValue("peekDuration", 3.0) { didSet { save(peekDuration, "peekDuration") } }

    // MARK: Extras
    var trayEnabled: Bool = defaultsValue("trayEnabled", true) { didSet { save(trayEnabled, "trayEnabled") } }
    var clipboardHistoryEnabled: Bool = defaultsValue("clipboardHistoryEnabled", true) { didSet { save(clipboardHistoryEnabled, "clipboardHistoryEnabled") } }
    var timerSound: Bool = defaultsValue("timerSound", true) { didSet { save(timerSound, "timerSound") } }
    var lockSounds: Bool = defaultsValue("lockSounds", false) { didSet { save(lockSounds, "lockSounds") } }
    var notesText: String = defaultsValue("notesText", "") { didSet { save(notesText, "notesText") } }
    var lastTimerMinutes: Int = defaultsValue("lastTimerMinutes", 25) { didSet { save(lastTimerMinutes, "lastTimerMinutes") } }

    // MARK: Lock screen
    var lockScreenEnabled: Bool = defaultsValue("lockScreenEnabled", true) { didSet { save(lockScreenEnabled, "lockScreenEnabled") } }
    var lockMusicEnabled: Bool = defaultsValue("lockMusicEnabled", true) { didSet { save(lockMusicEnabled, "lockMusicEnabled") } }
    var lockMusicStyle: LockMusicStyle = defaultsEnum("lockMusicStyle", .glass) { didSet { save(lockMusicStyle.rawValue, "lockMusicStyle") } }
    var lockMusicOffset: Double = defaultsValue("lockMusicOffset", 0) { didSet { save(lockMusicOffset, "lockMusicOffset") } }
    var lockShowVolume: Bool = defaultsValue("lockShowVolume", true) { didSet { save(lockShowVolume, "lockShowVolume") } }
    /// Face ID–style badge in the notch: a lock on the lock screen, a scan and a check mark on unlock.
    var faceIDEnabled: Bool = defaultsValue("faceIDEnabled", true) { didSet { save(faceIDEnabled, "faceIDEnabled") } }
    var faceIDOnLockScreen: Bool = defaultsValue("faceIDOnLockScreen", true) { didSet { save(faceIDOnLockScreen, "faceIDOnLockScreen") } }
    var faceIDSound: Bool = defaultsValue("faceIDSound", false) { didSet { save(faceIDSound, "faceIDSound") } }
    var faceIDTint: FaceIDTint = defaultsEnum("faceIDTint", .green) { didSet { save(faceIDTint.rawValue, "faceIDTint") } }
    /// Open the lock screen with the owner's face (camera + the login password kept in the keychain).
    var faceUnlockEnabled: Bool = defaultsValue("faceUnlockEnabled", false) { didSet { save(faceUnlockEnabled, "faceUnlockEnabled") } }
    /// Ask for a blink before opening, so a photo can't do it.
    var faceUnlockBlink: Bool = defaultsValue("faceUnlockBlink", false) { didSet { save(faceUnlockBlink, "faceUnlockBlink") } }
    /// Above 1 accepts looks further from the enrolled face; below 1 is stricter.
    var faceUnlockLeniency: Double = defaultsValue("faceUnlockLeniency", 1.0) { didSet { save(faceUnlockLeniency, "faceUnlockLeniency") } }
    var lockShowClock: Bool = defaultsValue("lockShowClock", true) { didSet { save(lockShowClock, "lockShowClock") } }
    var lockKeepLoginArea: Bool = defaultsValue("lockKeepLoginArea", true) { didSet { save(lockKeepLoginArea, "lockKeepLoginArea") } }

    // MARK: Wallpaper
    var wallpaperEnabled: Bool = defaultsValue("wallpaperEnabled", false) { didSet { save(wallpaperEnabled, "wallpaperEnabled") } }
    var wallpaperSource: WallpaperSource = defaultsEnum("wallpaperSource", .aurora) { didSet { save(wallpaperSource.rawValue, "wallpaperSource") } }
    var wallpaperVideoPath: String = defaultsValue("wallpaperVideoPath", "") { didSet { save(wallpaperVideoPath, "wallpaperVideoPath") } }
    /// The still picture Islet last put on the desktop (a built-in's id or a file path), to mark it in settings.
    var wallpaperStill: String = defaultsValue("wallpaperStill", "") { didSet { save(wallpaperStill, "wallpaperStill") } }
    var wallpaperRecentVideos: [String] = defaultsValue("wallpaperRecentVideos", []) { didSet { save(wallpaperRecentVideos, "wallpaperRecentVideos") } }
    var wallpaperSound: Bool = defaultsValue("wallpaperSound", false) { didSet { save(wallpaperSound, "wallpaperSound") } }
    var wallpaperVolume: Double = defaultsValue("wallpaperVolume", 0.4) { didSet { save(wallpaperVolume, "wallpaperVolume") } }
    var wallpaperDuckForMusic: Bool = defaultsValue("wallpaperDuckForMusic", true) { didSet { save(wallpaperDuckForMusic, "wallpaperDuckForMusic") } }
    var wallpaperOnLockScreen: Bool = defaultsValue("wallpaperOnLockScreen", true) { didSet { save(wallpaperOnLockScreen, "wallpaperOnLockScreen") } }
    var wallpaperAllScreens: Bool = defaultsValue("wallpaperAllScreens", true) { didSet { save(wallpaperAllScreens, "wallpaperAllScreens") } }
    var wallpaperPauseOnBattery: Bool = defaultsValue("wallpaperPauseOnBattery", false) { didSet { save(wallpaperPauseOnBattery, "wallpaperPauseOnBattery") } }

    // MARK: Screen effects
    var effectActive: Bool = defaultsValue("effectActive", false) { didSet { save(effectActive, "effectActive") } }
    var effectKind: ScreenEffectKind = defaultsEnum("effectKind", .snow) { didSet { save(effectKind.rawValue, "effectKind") } }
    var effectIntensity: Double = defaultsValue("effectIntensity", 0.5) { didSet { save(effectIntensity, "effectIntensity") } }
    var effectWind: Double = defaultsValue("effectWind", 0.15) { didSet { save(effectWind, "effectWind") } }
    var effectAccumulate: Bool = defaultsValue("effectAccumulate", true) { didSet { save(effectAccumulate, "effectAccumulate") } }
    var effectAllScreens: Bool = defaultsValue("effectAllScreens", true) { didSet { save(effectAllScreens, "effectAllScreens") } }
    var effectAutoOffMinutes: Int = defaultsValue("effectAutoOffMinutes", 0) { didSet { save(effectAutoOffMinutes, "effectAutoOffMinutes") } }

    // MARK: AI agents (Claude Code hooks)
    var agentsEnabled: Bool = defaultsValue("agentsEnabled", true) { didSet { save(agentsEnabled, "agentsEnabled") } }
    var agentsToken: String = defaultsValue("agentsToken", "") { didSet { save(agentsToken, "agentsToken") } }
    var agentsAutoShow: Bool = defaultsValue("agentsAutoShow", true) { didSet { save(agentsAutoShow, "agentsAutoShow") } }
    var agentsSound: Bool = defaultsValue("agentsSound", true) { didSet { save(agentsSound, "agentsSound") } }
    var agentsShowWorking: Bool = defaultsValue("agentsShowWorking", true) { didSet { save(agentsShowWorking, "agentsShowWorking") } }
    var agentsPeekOnDone: Bool = defaultsValue("agentsPeekOnDone", true) { didSet { save(agentsPeekOnDone, "agentsPeekOnDone") } }

    // MARK: Command echo
    var echoEnabled: Bool = defaultsValue("echoEnabled", true) { didSet { save(echoEnabled, "echoEnabled") } }
    var echoGlow: Bool = defaultsValue("echoGlow", true) { didSet { save(echoGlow, "echoGlow") } }

    // MARK: Weather
    var weatherEnabled: Bool = defaultsValue("weatherEnabled", false) { didSet { save(weatherEnabled, "weatherEnabled") } }
    var weatherCity: String = defaultsValue("weatherCity", "") { didSet { save(weatherCity, "weatherCity") } }
    var weatherLatitude: Double = defaultsValue("weatherLatitude", 0) { didSet { save(weatherLatitude, "weatherLatitude") } }
    var weatherLongitude: Double = defaultsValue("weatherLongitude", 0) { didSet { save(weatherLongitude, "weatherLongitude") } }
    var weatherFahrenheit: Bool = defaultsValue("weatherFahrenheit", false) { didSet { save(weatherFahrenheit, "weatherFahrenheit") } }

    // MARK: Lyrics & audio output
    var lyricsEnabled: Bool = defaultsValue("lyricsEnabled", true) { didSet { save(lyricsEnabled, "lyricsEnabled") } }
    var showOutputPicker: Bool = defaultsValue("showOutputPicker", true) { didSet { save(showOutputPicker, "showOutputPicker") } }

    // MARK: Teleprompter
    var prompterText: String = defaultsValue("prompterText", "") { didSet { save(prompterText, "prompterText") } }
    var prompterSpeed: Double = defaultsValue("prompterSpeed", 32) { didSet { save(prompterSpeed, "prompterSpeed") } }
    var prompterFontSize: Double = defaultsValue("prompterFontSize", 22) { didSet { save(prompterFontSize, "prompterFontSize") } }
    var prompterMirror: Bool = defaultsValue("prompterMirror", false) { didSet { save(prompterMirror, "prompterMirror") } }

    // MARK: Winter scene (snow effect)
    var winterOnWindows: Bool = defaultsValue("winterOnWindows", true) { didSet { save(winterOnWindows, "winterOnWindows") } }
    var winterSnowmen: Bool = defaultsValue("winterSnowmen", true) { didSet { save(winterSnowmen, "winterSnowmen") } }
    var winterPlow: Bool = defaultsValue("winterPlow", true) { didSet { save(winterPlow, "winterPlow") } }
    var snowmenJSON: String = defaultsValue("snowmenJSON", "") { didSet { save(snowmenJSON, "snowmenJSON") } }

    // MARK: Clothesline
    var lineEnabled: Bool = defaultsValue("lineEnabled", true) { didSet { save(lineEnabled, "lineEnabled") } }
    var lineScreenshots: Bool = defaultsValue("lineScreenshots", true) { didSet { save(lineScreenshots, "lineScreenshots") } }
    var lineRecordings: Bool = defaultsValue("lineRecordings", true) { didSet { save(lineRecordings, "lineRecordings") } }
    var lineHandleScreenshots: Bool = defaultsValue("lineHandleScreenshots", false) { didSet { save(lineHandleScreenshots, "lineHandleScreenshots") } }
    var lineCopyScreenshots: Bool = defaultsValue("lineCopyScreenshots", false) { didSet { save(lineCopyScreenshots, "lineCopyScreenshots") } }
    var lineClipImages: Bool = defaultsValue("lineClipImages", false) { didSet { save(lineClipImages, "lineClipImages") } }
    var lineClipText: Bool = defaultsValue("lineClipText", false) { didSet { save(lineClipText, "lineClipText") } }
    var lineClipLinks: Bool = defaultsValue("lineClipLinks", false) { didSet { save(lineClipLinks, "lineClipLinks") } }
    var lineFolders: [String] = defaultsValue("lineFolders", []) { didSet { save(lineFolders, "lineFolders") } }
    var lineRevealOnNew: Bool = defaultsValue("lineRevealOnNew", true) { didSet { save(lineRevealOnNew, "lineRevealOnNew") } }
    var lineRevealOnMenuBar: Bool = defaultsValue("lineRevealOnMenuBar", true) { didSet { save(lineRevealOnMenuBar, "lineRevealOnMenuBar") } }
    var lineSize: LineSize = defaultsEnum("lineSize", .medium) { didSet { save(lineSize.rawValue, "lineSize") } }
    var lineZoomOnHover: Bool = defaultsValue("lineZoomOnHover", true) { didSet { save(lineZoomOnHover, "lineZoomOnHover") } }
    var lineOverFullScreen: Bool = defaultsValue("lineOverFullScreen", false) { didSet { save(lineOverFullScreen, "lineOverFullScreen") } }
    var lineSounds: Bool = defaultsValue("lineSounds", true) { didSet { save(lineSounds, "lineSounds") } }
    var lineItemsJSON: String = defaultsValue("lineItemsJSON", "") { didSet { save(lineItemsJSON, "lineItemsJSON") } }
    var lineScreencaptureBackup: String = defaultsValue("lineScreencaptureBackup", "") { didSet { save(lineScreencaptureBackup, "lineScreencaptureBackup") } }
    /// How many things hang at once; the oldest unpinned one falls off first. 0 = as many as fit.
    var lineMaxItems: Int = defaultsValue("lineMaxItems", 10) { didSet { save(lineMaxItems, "lineMaxItems") } }
    /// Carbon key code and modifier mask of the show/hide shortcut (⌃⌥T by default, -1 = none).
    var lineHotKeyCode: Int = defaultsValue("lineHotKeyCode", 17) { didSet { save(lineHotKeyCode, "lineHotKeyCode") } }
    var lineHotKeyMods: Int = defaultsValue("lineHotKeyMods", 6144) { didSet { save(lineHotKeyMods, "lineHotKeyMods") } }
    /// "Tümünü sil" shortcut (⌃⌥⌫ by default, -1 = none).
    var lineClearHotKeyCode: Int = defaultsValue("lineClearHotKeyCode", 51) { didSet { save(lineClearHotKeyCode, "lineClearHotKeyCode") } }
    var lineClearHotKeyMods: Int = defaultsValue("lineClearHotKeyMods", 6144) { didSet { save(lineClearHotKeyMods, "lineClearHotKeyMods") } }
    /// A line opened with the shortcut closes after this many seconds without the pointer on it (0 = stays until closed).
    var lineHoldSeconds: Int = defaultsValue("lineHoldSeconds", 20) { didSet { save(lineHoldSeconds, "lineHoldSeconds") } }
    var lineAskedOnboarding: Bool = defaultsValue("lineAskedOnboarding", false) { didSet { save(lineAskedOnboarding, "lineAskedOnboarding") } }

    // MARK: Desktop rug
    var rugEnabled: Bool = defaultsValue("rugEnabled", false) { didSet { save(rugEnabled, "rugEnabled") } }
    var rugTransparent: Bool = defaultsValue("rugTransparent", false) { didSet { save(rugTransparent, "rugTransparent") } }
    var rugPattern: RugPattern = defaultsEnum("rugPattern", .persian) { didSet { save(rugPattern.rawValue, "rugPattern") } }
    var rugWidth: Double = defaultsValue("rugWidth", 440) { didSet { save(rugWidth, "rugWidth") } }
    /// Where the rug lies (global screen coordinates, NSStringFromRect).
    var rugFrame: String = defaultsValue("rugFrame", "") { didSet { save(rugFrame, "rugFrame") } }

    // MARK: Menu bar hider (Hidden Bar style)
    var menuBarHiderEnabled: Bool = defaultsValue("menuBarHiderEnabled", true) { didSet { save(menuBarHiderEnabled, "menuBarHiderEnabled") } }
    var menuBarCollapseOnLaunch: Bool = defaultsValue("menuBarCollapseOnLaunch", true) { didSet { save(menuBarCollapseOnLaunch, "menuBarCollapseOnLaunch") } }
    /// Seconds after expanding before the hidden icons fold away again (0 = never).
    var menuBarAutoCollapseSeconds: Int = defaultsValue("menuBarAutoCollapseSeconds", 10) { didSet { save(menuBarAutoCollapseSeconds, "menuBarAutoCollapseSeconds") } }
    /// ⌃⌥B by default.
    var menuBarHotKeyCode: Int = defaultsValue("menuBarHotKeyCode", 11) { didSet { save(menuBarHotKeyCode, "menuBarHotKeyCode") } }
    var menuBarHotKeyMods: Int = defaultsValue("menuBarHotKeyMods", 6144) { didSet { save(menuBarHotKeyMods, "menuBarHotKeyMods") } }

    // MARK: Widgets
    var widgetsJSON: String = defaultsValue("widgetsJSON", "") { didSet { save(widgetsJSON, "widgetsJSON") } }
    var desktopWidgetsEnabled: Bool = defaultsValue("desktopWidgetsEnabled", true) { didSet { save(desktopWidgetsEnabled, "desktopWidgetsEnabled") } }
    var desktopWidgetsLocked: Bool = defaultsValue("desktopWidgetsLocked", false) { didSet { save(desktopWidgetsLocked, "desktopWidgetsLocked") } }
    var desktopWidgetStyle: DesktopWidgetStyle = defaultsEnum("desktopWidgetStyle", .glass) { didSet { save(desktopWidgetStyle.rawValue, "desktopWidgetStyle") } }

    // MARK: iPhone as a second screen
    var phoneDisplayEnabled: Bool = defaultsValue("phoneDisplayEnabled", false) { didSet { save(phoneDisplayEnabled, "phoneDisplayEnabled") } }
    var phoneDisplayToken: String = defaultsValue("phoneDisplayToken", "") { didSet { save(phoneDisplayToken, "phoneDisplayToken") } }
    /// Mac points per phone point: bigger fits more on the phone, with smaller text.
    var phoneDisplayScale: Double = defaultsValue("phoneDisplayScale", 1.3) { didSet { save(phoneDisplayScale, "phoneDisplayScale") } }
    var phoneDisplayQuality: PhoneDisplayQuality = defaultsEnum("phoneDisplayQuality", .balanced) { didSet { save(phoneDisplayQuality.rawValue, "phoneDisplayQuality") } }
    /// Show the Mac's own screen (with everything already open) or add an extra screen for the phone.
    var phoneDisplayMode: PhoneScreenMode = defaultsEnum("phoneDisplayMode", .mirror) { didSet { save(phoneDisplayMode.rawValue, "phoneDisplayMode") } }
    /// Also accept phones on the same Tailscale network, from anywhere.
    var phoneRemoteEnabled: Bool = defaultsValue("phoneRemoteEnabled", false) { didSet { save(phoneRemoteEnabled, "phoneRemoteEnabled") } }
    /// While remote access is on, keep the Mac from going to sleep on its own (it can't be reached asleep).
    var phoneKeepAwake: Bool = defaultsValue("phoneKeepAwake", true) { didSet { save(phoneKeepAwake, "phoneKeepAwake") } }

    // MARK: Terminal look
    var terminalTheme: String = defaultsValue("terminalTheme", "midnight") { didSet { save(terminalTheme, "terminalTheme") } }
    var terminalFont: String = defaultsValue("terminalFont", "SF Mono") { didSet { save(terminalFont, "terminalFont") } }
    var terminalFontSize: Double = defaultsValue("terminalFontSize", 13) { didSet { save(terminalFontSize, "terminalFontSize") } }
    var terminalLineSpacing: Double = defaultsValue("terminalLineSpacing", 1.05) { didSet { save(terminalLineSpacing, "terminalLineSpacing") } }
    var terminalLetterSpacing: Double = defaultsValue("terminalLetterSpacing", 1) { didSet { save(terminalLetterSpacing, "terminalLetterSpacing") } }
    var terminalCursor: TerminalCursor = defaultsEnum("terminalCursor", .bar) { didSet { save(terminalCursor.rawValue, "terminalCursor") } }
    var terminalCursorBlink: Bool = defaultsValue("terminalCursorBlink", true) { didSet { save(terminalCursorBlink, "terminalCursorBlink") } }
    var terminalBackdrop: TerminalBackdrop = defaultsEnum("terminalBackdrop", .none) { didSet { save(terminalBackdrop.rawValue, "terminalBackdrop") } }
    var terminalImagePath: String = defaultsValue("terminalImagePath", "") { didSet { save(terminalImagePath, "terminalImagePath") } }
    /// How thick the theme color lies over the picture (the readability guard may make it thicker).
    var terminalDim: Double = defaultsValue("terminalDim", 0.6) { didSet { save(terminalDim, "terminalDim") } }
    var terminalBlur: Double = defaultsValue("terminalBlur", 6) { didSet { save(terminalBlur, "terminalBlur") } }
    var terminalReadabilityGuard: Bool = defaultsValue("terminalReadabilityGuard", true) { didSet { save(terminalReadabilityGuard, "terminalReadabilityGuard") } }
    /// Window opacity without a picture.
    var terminalOpacity: Double = defaultsValue("terminalOpacity", 0.92) { didSet { save(terminalOpacity, "terminalOpacity") } }
    /// Terminal's own blur of what's behind a see-through window (0–1).
    var terminalWindowBlur: Double = defaultsValue("terminalWindowBlur", 0.4) { didSet { save(terminalWindowBlur, "terminalWindowBlur") } }
    var terminalApplyToOpenWindows: Bool = defaultsValue("terminalApplyToOpenWindows", true) { didSet { save(terminalApplyToOpenWindows, "terminalApplyToOpenWindows") } }

    // MARK: Window placement (hold a key, point, release)
    var snapEnabled: Bool = defaultsValue("snapEnabled", true) { didSet { save(snapEnabled, "snapEnabled") } }
    var snapTrigger: SnapTrigger = defaultsEnum("snapTrigger", .function) { didSet { save(snapTrigger.rawValue, "snapTrigger") } }
    var snapTriggerDelay: Double = defaultsValue("snapTriggerDelay", 0) { didSet { save(snapTriggerDelay, "snapTriggerDelay") } }
    var snapPreview: Bool = defaultsValue("snapPreview", true) { didSet { save(snapPreview, "snapPreview") } }
    var snapPreviewPadding: Double = defaultsValue("snapPreviewPadding", 9.36) { didSet { save(snapPreviewPadding, "snapPreviewPadding") } }
    var snapPreviewCornerRadius: Double = defaultsValue("snapPreviewCornerRadius", 9.66) { didSet { save(snapPreviewCornerRadius, "snapPreviewCornerRadius") } }
    var snapPreviewBorder: Double = defaultsValue("snapPreviewBorder", 3.89) { didSet { save(snapPreviewBorder, "snapPreviewBorder") } }
    var snapRadialMenu: Bool = defaultsValue("snapRadialMenu", true) { didSet { save(snapRadialMenu, "snapRadialMenu") } }
    var snapAnimation: SnapAnimation = defaultsEnum("snapAnimation", .brisk) { didSet { save(snapAnimation.rawValue, "snapAnimation") } }
    var snapHaptics: Bool = defaultsValue("snapHaptics", true) { didSet { save(snapHaptics, "snapHaptics") } }
    var snapWindowUnderCursor: Bool = defaultsValue("snapWindowUnderCursor", false) { didSet { save(snapWindowUnderCursor, "snapWindowUnderCursor") } }
    var snapMoveCursor: Bool = defaultsValue("snapMoveCursor", false) { didSet { save(snapMoveCursor, "snapMoveCursor") } }
    var snapIgnoreFullscreen: Bool = defaultsValue("snapIgnoreFullscreen", true) { didSet { save(snapIgnoreFullscreen, "snapIgnoreFullscreen") } }
    var snapAccentFromSystem: Bool = defaultsValue("snapAccentFromSystem", true) { didSet { save(snapAccentFromSystem, "snapAccentFromSystem") } }
    var snapFramesJSON: String = defaultsValue("snapFramesJSON", "") { didSet { save(snapFramesJSON, "snapFramesJSON") } }

    // MARK: Portal
    var portalWebEnabled: Bool = defaultsValue("portalWebEnabled", false) { didSet { save(portalWebEnabled, "portalWebEnabled") } }
    var portalWatchAirDrop: Bool = defaultsValue("portalWatchAirDrop", true) { didSet { save(portalWatchAirDrop, "portalWatchAirDrop") } }
    var portalEffect: PortalEffect = defaultsEnum("portalEffect", .rainbow) { didSet { save(portalEffect.rawValue, "portalEffect") } }
    var portalSendZone: Double = defaultsValue("portalSendZone", 0.5) { didSet { save(portalSendZone, "portalSendZone") } }
    var portalShowOnMac: Bool = defaultsValue("portalShowOnMac", true) { didSet { save(portalShowOnMac, "portalShowOnMac") } }
    var portalShelf: [String] = defaultsValue("portalShelf", []) { didSet { save(portalShelf, "portalShelf") } }
    var portalEnabled: Bool = defaultsValue("portalEnabled", true) { didSet { save(portalEnabled, "portalEnabled") } }
    var portalToken: String = defaultsValue("portalToken", "") { didSet { save(portalToken, "portalToken") } }
    var portalFolderPath: String = defaultsValue("portalFolderPath", "") { didSet { save(portalFolderPath, "portalFolderPath") } }
    var portalOpenLinks: Bool = defaultsValue("portalOpenLinks", true) { didSet { save(portalOpenLinks, "portalOpenLinks") } }
    var portalCopyImages: Bool = defaultsValue("portalCopyImages", false) { didSet { save(portalCopyImages, "portalCopyImages") } }
    var portalAddToTray: Bool = defaultsValue("portalAddToTray", true) { didSet { save(portalAddToTray, "portalAddToTray") } }
    var portalSound: Bool = defaultsValue("portalSound", true) { didSet { save(portalSound, "portalSound") } }

    // MARK: Coffee mode (keep awake)
    /// Minutes a click on the cup keeps the Mac awake; 0 = until turned off.
    var coffeeDefaultMinutes: Int = defaultsValue("coffeeDefaultMinutes", 0) { didSet { save(coffeeDefaultMinutes, "coffeeDefaultMinutes") } }
    var coffeeKeepDisplay: Bool = defaultsValue("coffeeKeepDisplay", true) { didSet { save(coffeeKeepDisplay, "coffeeKeepDisplay") } }
    var coffeePreventLock: Bool = defaultsValue("coffeePreventLock", true) { didSet { save(coffeePreventLock, "coffeePreventLock") } }
    var coffeeResume: Bool = defaultsValue("coffeeResume", true) { didSet { save(coffeeResume, "coffeeResume") } }
    /// 0 = off, -1 = on until turned off, otherwise the end time (seconds since 1970).
    var coffeeUntil: Double = defaultsValue("coffeeUntil", 0) { didSet { save(coffeeUntil, "coffeeUntil") } }
    /// On battery power, coffee mode ends below this charge (0 = never).
    var coffeeBatteryFloor: Int = defaultsValue("coffeeBatteryFloor", 10) { didSet { save(coffeeBatteryFloor, "coffeeBatteryFloor") } }
    var coffeeWhilePluggedIn: Bool = defaultsValue("coffeeWhilePluggedIn", false) { didSet { save(coffeeWhilePluggedIn, "coffeeWhilePluggedIn") } }
    var coffeeShowInNotch: Bool = defaultsValue("coffeeShowInNotch", true) { didSet { save(coffeeShowInNotch, "coffeeShowInNotch") } }
    var coffeeHotKeyCode: Int = defaultsValue("coffeeHotKeyCode", -1) { didSet { save(coffeeHotKeyCode, "coffeeHotKeyCode") } }
    var coffeeHotKeyMods: Int = defaultsValue("coffeeHotKeyMods", 0) { didSet { save(coffeeHotKeyMods, "coffeeHotKeyMods") } }

    // MARK: Keyboard lock
    /// ⌃⌥⌘L locks and unlocks by default.
    var keyLockHotKeyCode: Int = defaultsValue("keyLockHotKeyCode", 37) { didSet { save(keyLockHotKeyCode, "keyLockHotKeyCode") } }
    var keyLockHotKeyMods: Int = defaultsValue("keyLockHotKeyMods", 6400) { didSet { save(keyLockHotKeyMods, "keyLockHotKeyMods") } }
    /// Seconds until the keyboard unlocks by itself (0 = never).
    var keyLockAutoUnlock: Int = defaultsValue("keyLockAutoUnlock", 0) { didSet { save(keyLockAutoUnlock, "keyLockAutoUnlock") } }
    var keyLockPointer: Bool = defaultsValue("keyLockPointer", false) { didSet { save(keyLockPointer, "keyLockPointer") } }
    var keyLockDim: Bool = defaultsValue("keyLockDim", true) { didSet { save(keyLockDim, "keyLockDim") } }

    // MARK: Standby clock
    var standbyFace: StandbyFace = defaultsEnum("standbyFace", .bold) { didSet { save(standbyFace.rawValue, "standbyFace") } }
    var standbyBackground: StandbyBackground = defaultsEnum("standbyBackground", .aurora) { didSet { save(standbyBackground.rawValue, "standbyBackground") } }
    var standbyInk: StandbyInk = defaultsEnum("standbyInk", .auto) { didSet { save(standbyInk.rawValue, "standbyInk") } }
    var standbyCustomInk: String = defaultsValue("standbyCustomInk", "#FFB547") { didSet { save(standbyCustomInk, "standbyCustomInk") } }
    var standbyWeight: StandbyWeight = defaultsEnum("standbyWeight", .automatic) { didSet { save(standbyWeight.rawValue, "standbyWeight") } }
    var standby24h: Bool = defaultsValue("standby24h", true) { didSet { save(standby24h, "standby24h") } }
    var standbySeconds: Bool = defaultsValue("standbySeconds", false) { didSet { save(standbySeconds, "standbySeconds") } }
    var standbyDate: Bool = defaultsValue("standbyDate", true) { didSet { save(standbyDate, "standbyDate") } }
    var standbyWeather: Bool = defaultsValue("standbyWeather", true) { didSet { save(standbyWeather, "standbyWeather") } }
    var standbyBattery: Bool = defaultsValue("standbyBattery", true) { didSet { save(standbyBattery, "standbyBattery") } }
    var standbyGlass: Bool = defaultsValue("standbyGlass", false) { didSet { save(standbyGlass, "standbyGlass") } }
    var standbyScale: Double = defaultsValue("standbyScale", 1) { didSet { save(standbyScale, "standbyScale") } }
    var standbySpeed: Double = defaultsValue("standbySpeed", 1) { didSet { save(standbySpeed, "standbySpeed") } }
    var standbyNightDim: Bool = defaultsValue("standbyNightDim", true) { didSet { save(standbyNightDim, "standbyNightDim") } }
    var standbyShift: Bool = defaultsValue("standbyShift", true) { didSet { save(standbyShift, "standbyShift") } }
    var standbyOnCharge: Bool = defaultsValue("standbyOnCharge", false) { didSet { save(standbyOnCharge, "standbyOnCharge") } }
    /// Opens by itself after this many idle minutes, like a screen saver (0 = never).
    var standbyIdleMinutes: Int = defaultsValue("standbyIdleMinutes", 0) { didSet { save(standbyIdleMinutes, "standbyIdleMinutes") } }
    var standbyScreen: StandbyScreen = defaultsEnum("standbyScreen", .main) { didSet { save(standbyScreen.rawValue, "standbyScreen") } }
    var standbyExitOnMouse: Bool = defaultsValue("standbyExitOnMouse", false) { didSet { save(standbyExitOnMouse, "standbyExitOnMouse") } }
    var standbyHotKeyCode: Int = defaultsValue("standbyHotKeyCode", -1) { didSet { save(standbyHotKeyCode, "standbyHotKeyCode") } }
    var standbyHotKeyMods: Int = defaultsValue("standbyHotKeyMods", 0) { didSet { save(standbyHotKeyMods, "standbyHotKeyMods") } }

    // MARK: Internal
    var didOnboard: Bool = defaultsValue("didOnboard", false) { didSet { save(didOnboard, "didOnboard") } }

    private init() {}

    private func save(_ value: Any, _ key: String) {
        UserDefaults.standard.set(value, forKey: key)
    }
}

// MARK: - Persistence helpers

private func defaultsValue<T>(_ key: String, _ fallback: T) -> T {
    UserDefaults.standard.object(forKey: key) as? T ?? fallback
}

private func defaultsEnum<E: RawRepresentable>(_ key: String, _ fallback: E) -> E where E.RawValue == String {
    guard let raw = UserDefaults.standard.string(forKey: key), let value = E(rawValue: raw) else { return fallback }
    return value
}
