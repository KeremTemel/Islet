import AppKit
import SwiftUI

/// The clock drawn in the middle of the standby screen.
enum StandbyFace: String, CaseIterable, Identifiable {
    case bold, thin, serif, stacked, flip, segment, matrix, analog, dots, rings, words, dashboard

    var id: String { rawValue }

    var title: String {
        switch self {
        case .bold: "Dev"
        case .thin: "İnce"
        case .serif: "Gazete"
        case .stacked: "Üst üste"
        case .flip: "Çevirmeli"
        case .segment: "LED"
        case .matrix: "Nokta vuruşlu"
        case .analog: "Analog"
        case .dots: "Sade analog"
        case .rings: "Halkalar"
        case .words: "Sözcükler"
        case .dashboard: "Pano"
        }
    }

    /// Faces that use the weight setting.
    var usesWeight: Bool { [.bold, .thin, .serif, .stacked, .flip, .words, .dashboard].contains(self) }
}

/// What moves behind the clock.
enum StandbyBackground: String, CaseIterable, Identifiable {
    case aurora, sunset, ocean, stars, lava, grid, rain, snow, bokeh, mesh, wallpaper, black

    var id: String { rawValue }

    var title: String {
        switch self {
        case .aurora: "Kuzey ışıkları"
        case .sunset: "Gün batımı"
        case .ocean: "Okyanus"
        case .stars: "Yıldızlar"
        case .lava: "Lav lambası"
        case .grid: "Neon ızgara"
        case .rain: "Yağmur"
        case .snow: "Kar"
        case .bokeh: "Bokeh"
        case .mesh: "Renk ağı"
        case .wallpaper: "Duvar kâğıdım"
        case .black: "Siyah"
        }
    }

    var animated: Bool { self != .black }
}

enum StandbyInk: String, CaseIterable, Identifiable {
    case auto, white, warm, accent, black, custom
    var id: String { rawValue }
    var title: String {
        switch self {
        case .auto: "Otomatik"
        case .white: "Beyaz"
        case .warm: "Sıcak sarı"
        case .accent: "Vurgu rengi"
        case .black: "Siyah"
        case .custom: "Özel"
        }
    }
}

enum StandbyWeight: String, CaseIterable, Identifiable {
    case automatic, light, regular, bold, heavy
    var id: String { rawValue }
    var title: String {
        switch self {
        case .automatic: "Yüze göre"
        case .light: "İnce"
        case .regular: "Normal"
        case .bold: "Kalın"
        case .heavy: "Çok kalın"
        }
    }

    func resolve(_ fallback: Font.Weight) -> Font.Weight {
        switch self {
        case .automatic: fallback
        case .light: .ultraLight
        case .regular: .regular
        case .bold: .bold
        case .heavy: .black
        }
    }
}

enum StandbyScreen: String, CaseIterable, Identifiable {
    case main, builtIn, all
    var id: String { rawValue }
    var title: String {
        switch self {
        case .main: "İmlecin olduğu ekran"
        case .builtIn: "Dahili ekran"
        case .all: "Tüm ekranlar"
        }
    }
}

/// Everything a face needs to draw one moment.
struct StandbyStyle {
    var ink: Color
    var weight: StandbyWeight
    var use24h: Bool
    var seconds: Bool
    var accent: Color
}

enum StandbyClock {
    static let calendar = Calendar.current

    /// Hour and minute strings ("09", "41"), 12-hour without the leading zero.
    static func parts(_ date: Date, use24h: Bool) -> (hour: String, minute: String, second: String) {
        let c = calendar.dateComponents([.hour, .minute, .second], from: date)
        var h = c.hour ?? 0
        if !use24h { h = h % 12 == 0 ? 12 : h % 12 }
        let hour = use24h ? String(format: "%02d", h) : String(h)
        return (hour, String(format: "%02d", c.minute ?? 0), String(format: "%02d", c.second ?? 0))
    }

    static func dateLine(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "tr_TR")
        f.setLocalizedDateFormatFromTemplate("EEEEdMMMM")
        return f.string(from: date)
    }

    static func weekday(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "tr_TR")
        f.dateFormat = "EEEE"
        return f.string(from: date)
    }

    static func month(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "tr_TR")
        f.dateFormat = "LLLL"
        return f.string(from: date)
    }

    static func isNight(_ date: Date) -> Bool {
        let h = calendar.component(.hour, from: date)
        return h >= 22 || h < 7
    }

    // MARK: Turkish words ("Saat üçü çeyrek geçiyor")

    private static let nominative = ["on iki", "bir", "iki", "üç", "dört", "beş", "altı", "yedi", "sekiz", "dokuz", "on", "on bir"]
    private static let accusative = ["on ikiyi", "biri", "ikiyi", "üçü", "dördü", "beşi", "altıyı", "yediyi", "sekizi", "dokuzu", "onu", "on biri"]
    private static let dative = ["on ikiye", "bire", "ikiye", "üçe", "dörde", "beşe", "altıya", "yediye", "sekize", "dokuza", "ona", "on bire"]
    private static let minuteWords = [5: "beş", 10: "on", 15: "çeyrek", 20: "yirmi", 25: "yirmi beş"]

    /// The time to the nearest five minutes, as the lines of a sentence.
    static func words(_ date: Date) -> [String] {
        let c = calendar.dateComponents([.hour, .minute], from: date)
        var hour = (c.hour ?? 0) % 12
        var m5 = Int((Double(c.minute ?? 0) / 5).rounded()) * 5
        if m5 == 60 {
            m5 = 0
            hour = (hour + 1) % 12
        }
        switch m5 {
        case 0: return ["saat", "tam", nominative[hour]]
        case 30: return ["saat", nominative[hour], "buçuk"]
        case ..<30: return ["saat", accusative[hour], "\(minuteWords[m5]!) geçiyor"]
        default: return ["saat", dative[(hour + 1) % 12], "\(minuteWords[60 - m5]!) var"]
        }
    }
}

extension Color {
    /// "#RRGGBB" → Color.
    init?(hex: String) {
        var text = hex.trimmingCharacters(in: .whitespaces)
        if text.hasPrefix("#") { text.removeFirst() }
        guard text.count == 6, let value = UInt32(text, radix: 16) else { return nil }
        self.init(red: Double((value >> 16) & 0xFF) / 255, green: Double((value >> 8) & 0xFF) / 255, blue: Double(value & 0xFF) / 255)
    }

    var hexString: String {
        let c = NSColor(self).usingColorSpace(.sRGB) ?? .white
        return String(format: "#%02X%02X%02X", Int(c.redComponent * 255), Int(c.greenComponent * 255), Int(c.blueComponent * 255))
    }
}

/// Repeatable pseudo-random numbers, so the stars stay where they are from frame to frame.
enum StandbyNoise {
    static func value(_ i: Int, _ salt: Int) -> Double {
        var x = UInt64(bitPattern: Int64(i &* 0x9E37_79B9 &+ salt &* 0x85EB_CA6B))
        x = (x ^ (x >> 30)) &* 0xBF58_476D_1CE4_E5B9
        x = (x ^ (x >> 27)) &* 0x94D0_49BB_1331_11EB
        x ^= x >> 31
        return Double(x % 1_000_000) / 1_000_000
    }
}
