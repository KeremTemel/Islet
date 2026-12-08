import AppKit
import CoreGraphics
import ImageIO

/// What the desktop picture looks like right now on a screen, rendered at the screen's size — so an
/// "invisible" rug can show exactly the wallpaper that would be behind it.
///
/// Dynamic wallpapers (a HEIC with several pictures) are resolved the way macOS does it: by the sun's
/// position for solar ones, by the clock for time-based ones, by light/dark mode for appearance ones.
enum WallpaperSnapshot {
    struct Key: Equatable {
        let path: String
        let frame: Int
        let size: CGSize
        /// More than one picture in the file (it changes during the day).
        var dynamic = false
    }

    /// Which wallpaper (and which of its pictures) a screen shows now — cheap, nothing is drawn.
    static func key(for screen: NSScreen, latitude: Double?, longitude: Double?, date: Date = Date()) -> Key? {
        guard let url = NSWorkspace.shared.desktopImageURL(for: screen) else { return nil }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
            return Key(path: url.path, frame: 0, size: screen.frame.size)
        }
        return Key(path: url.path, frame: frameIndex(source, latitude: latitude, longitude: longitude, date: date),
                   size: screen.frame.size, dynamic: CGImageSourceGetCount(source) > 1)
    }

    /// Where the desktop picture comes from and how the system lays it out on a screen.
    struct Placement: @unchecked Sendable {
        let url: URL
        let fill: CGColor
        let scaling: NSImageScaling
        let clipping: Bool
        /// The screen in pixels.
        let pixels: CGSize
    }

    static func placement(for screen: NSScreen) -> Placement? {
        guard let url = NSWorkspace.shared.desktopImageURL(for: screen) else { return nil }
        let opts = NSWorkspace.shared.desktopImageOptions(for: screen) ?? [:]
        let fill = (opts[.fillColor] as? NSColor)?.usingColorSpace(.sRGB) ?? .black
        let scaling = (opts[.imageScaling] as? NSNumber).flatMap { NSImageScaling(rawValue: $0.uintValue) } ?? .scaleProportionallyUpOrDown
        let clipping = (opts[.allowClipping] as? NSNumber)?.boolValue ?? true
        let scale = screen.backingScaleFactor
        return Placement(url: url, fill: fill.cgColor, scaling: scaling, clipping: clipping,
                         pixels: CGSize(width: screen.frame.width * scale, height: screen.frame.height * scale))
    }

    /// The wallpaper as drawn by the system on that screen. `frame` picks one picture of a dynamic
    /// wallpaper (else the one the sun or the clock points at).
    static func render(for screen: NSScreen, latitude: Double?, longitude: Double?, date: Date = Date(), frame: Int? = nil) -> (CGImage, Key)? {
        guard let placement = placement(for: screen),
              let source = CGImageSourceCreateWithURL(placement.url as CFURL, nil) else { return nil }
        let count = CGImageSourceGetCount(source)
        let index = frame.map { min(max(0, $0), count - 1) } ?? frameIndex(source, latitude: latitude, longitude: longitude, date: date)
        let key = Key(path: placement.url.path, frame: index, size: screen.frame.size, dynamic: count > 1)
        guard let image = draw(source, index: index, placement: placement, size: placement.pixels) else { return nil }
        return (image, key)
    }

    /// Every picture of a dynamic wallpaper, small, laid out like the screen — to tell which one is showing.
    nonisolated static func thumbnails(_ placement: Placement, size: CGSize) -> [CGImage] {
        guard let source = CGImageSourceCreateWithURL(placement.url as CFURL, nil) else { return [] }
        return (0..<CGImageSourceGetCount(source)).compactMap { draw(source, index: $0, placement: placement, size: size) }
    }

    /// One picture of the file, scaled, placed and clipped the way the system does it, at `size` pixels.
    nonisolated static func draw(_ source: CGImageSource, index: Int, placement: Placement, size: CGSize) -> CGImage? {
        let maxPixels = Int(max(size.width, size.height))
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels * 2,
            kCGImageSourceCreateThumbnailWithTransform: true,
        ]
        guard let picture = CGImageSourceCreateThumbnailAtIndex(source, index, options as CFDictionary)
            ?? CGImageSourceCreateImageAtIndex(source, index, nil) else { return nil }

        let pw = Int(size.width), ph = Int(size.height)
        guard let ctx = CGContext(data: nil, width: pw, height: ph, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.setFillColor(placement.fill)
        ctx.fill(CGRect(x: 0, y: 0, width: pw, height: ph))
        let iw = CGFloat(picture.width), ih = CGFloat(picture.height)
        let scaling = placement.scaling
        let clipping = placement.clipping
        var draw: CGRect
        switch scaling {
        case .scaleAxesIndependently:
            draw = CGRect(x: 0, y: 0, width: pw, height: ph)
        case .scaleNone:
            draw = CGRect(x: (CGFloat(pw) - iw) / 2, y: (CGFloat(ph) - ih) / 2, width: iw, height: ih)
        default:
            let k = clipping ? max(CGFloat(pw) / iw, CGFloat(ph) / ih) : min(CGFloat(pw) / iw, CGFloat(ph) / ih)
            draw = CGRect(x: (CGFloat(pw) - iw * k) / 2, y: (CGFloat(ph) - ih * k) / 2, width: iw * k, height: ih * k)
        }
        ctx.interpolationQuality = .high
        ctx.draw(picture, in: draw)
        return ctx.makeImage()
    }

    /// How a multi-picture HEIC picks its picture, read from its metadata.
    enum Rule {
        /// By the sun: (picture, altitude, azimuth) for each entry.
        case solar([(index: Int, altitude: Double, azimuth: Double)])
        /// By the clock: (start as a fraction of the day, picture).
        case clock([(start: Double, index: Int)])
        /// By light or dark mode.
        case appearance(light: Int, dark: Int)
        case single
    }

    static func rule(_ source: CGImageSource) -> Rule {
        guard CGImageSourceGetCount(source) > 1, let metadata = CGImageSourceCopyMetadataAtIndex(source, 0, nil) else { return .single }
        func plist(_ name: String) -> [String: Any]? {
            guard let tag = CGImageMetadataCopyTagWithPath(metadata, nil, "apple_desktop:\(name)" as CFString),
                  let text = CGImageMetadataTagCopyValue(tag) as? String,
                  let data = Data(base64Encoded: text) else { return nil }
            return (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any]
        }
        func number(_ value: Any?) -> Double? { (value as? NSNumber)?.doubleValue }
        if let solar = plist("solar"), let raw = solar["si"] as? [[String: Any]] {
            let entries = raw.compactMap { e -> (index: Int, altitude: Double, azimuth: Double)? in
                guard let i = number(e["i"]), let a = number(e["a"]), let z = number(e["z"]) else { return nil }
                return (Int(i), a, z)
            }
            if !entries.isEmpty { return .solar(entries) }
        }
        if let h24 = plist("h24"), let raw = h24["ti"] as? [[String: Any]] {
            let entries = raw.compactMap { e -> (start: Double, index: Int)? in
                guard let t = number(e["t"]), let i = number(e["i"]) else { return nil }
                return (t, Int(i))
            }.sorted { $0.start < $1.start }
            if !entries.isEmpty { return .clock(entries) }
        }
        if let apr = plist("apr") ?? plist("solar").flatMap({ $0["ap"] as? [String: Any] }) {
            return .appearance(light: Int(number(apr["l"]) ?? 0), dark: Int(number(apr["d"]) ?? 0))
        }
        return .single
    }

    /// Which picture of a multi-picture HEIC macOS is showing now.
    static func frameIndex(_ source: CGImageSource, latitude: Double?, longitude: Double?, date: Date) -> Int {
        let count = CGImageSourceGetCount(source)
        guard count > 1 else { return 0 }
        return min(max(0, index(rule(source), latitude: latitude, longitude: longitude, date: date)), count - 1)
    }

    static func index(_ rule: Rule, latitude: Double?, longitude: Double?, date: Date) -> Int {
        switch rule {
        case .solar(let entries):
            // macOS goes by the sun's height alone, among the pictures for its half of the day (rising or
            // setting): its own log shows it switching where the heights of two pictures meet, whatever
            // the compass says.
            let (lat, lon) = location(latitude, longitude)
            let sun = sunPosition(at: date, latitude: lat, longitude: lon)
            let rising = sunPosition(at: date.addingTimeInterval(120), latitude: lat, longitude: lon).altitude > sun.altitude
            let side = entries.filter { ($0.azimuth < 180) == rising }
            let best = (side.isEmpty ? entries : side).min { a, b in
                let da = abs(a.altitude - sun.altitude), db = abs(b.altitude - sun.altitude)
                if abs(da - db) > 0.0001 { return da < db }
                return angle(a.azimuth, sun.azimuth) < angle(b.azimuth, sun.azimuth)
            }
            return best?.index ?? 0
        case .clock(let entries):
            let comps = Calendar.current.dateComponents([.hour, .minute, .second], from: date)
            let now = (Double(comps.hour ?? 0) * 3600 + Double(comps.minute ?? 0) * 60 + Double(comps.second ?? 0)) / 86400
            // The last entry whose start time has passed (wrapping round midnight).
            return (entries.last { $0.start <= now } ?? entries.last)?.index ?? 0
        case .appearance(let light, let dark):
            return NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
        case .single:
            return 0
        }
    }

    /// The picture macOS should show `window` seconds before now, now, and `window` seconds from now — when
    /// they differ, a change is due and the screen is worth watching closely.
    static func framesAround(for screen: NSScreen, latitude: Double?, longitude: Double?, date: Date = Date(),
                             window: TimeInterval) -> (before: Int, now: Int, after: Int)? {
        guard let url = NSWorkspace.shared.desktopImageURL(for: screen),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil), CGImageSourceGetCount(source) > 1 else { return nil }
        let rule = rule(source)
        func at(_ offset: TimeInterval) -> Int { index(rule, latitude: latitude, longitude: longitude, date: date.addingTimeInterval(offset)) }
        return (at(-window), at(0), at(window))
    }

    private static func angle(_ a: Double, _ b: Double) -> Double {
        var d = abs(a - b).truncatingRemainder(dividingBy: 360)
        if d > 180 { d = 360 - d }
        return d
    }

    /// The weather location if one is set; otherwise the time zone's own city (from the system's time zone
    /// table, the place macOS falls back on too), and only then a rough guess from the clock offset.
    private static func location(_ latitude: Double?, _ longitude: Double?) -> (Double, Double) {
        if let latitude, let longitude, latitude != 0 || longitude != 0 { return (latitude, longitude) }
        if let city = timeZoneCity { return city }
        let hours = Double(TimeZone.current.secondsFromGMT()) / 3600
        return (40, hours * 15)
    }

    /// "Europe/Istanbul" → its coordinates in /usr/share/zoneinfo/zone.tab ("+4101+02858").
    private static let timeZoneCity: (Double, Double)? = {
        guard let table = try? String(contentsOfFile: "/usr/share/zoneinfo/zone.tab", encoding: .utf8) else { return nil }
        let name = TimeZone.current.identifier
        for line in table.split(separator: "\n") where !line.hasPrefix("#") {
            let fields = line.split(separator: "\t")
            guard fields.count >= 3, fields[2] == name else { continue }
            return parseCoordinates(String(fields[1]))
        }
        return nil
    }()

    /// ±DDMM±DDDMM or ±DDMMSS±DDDMMSS.
    static func parseCoordinates(_ text: String) -> (Double, Double)? {
        guard let split = text.dropFirst().firstIndex(where: { $0 == "+" || $0 == "-" }) else { return nil }
        func degrees(_ part: Substring, degreeDigits: Int) -> Double? {
            guard let sign = part.first, sign == "+" || sign == "-" else { return nil }
            let digits = Array(part.dropFirst())
            guard digits.count >= degreeDigits + 2, digits.allSatisfy(\.isNumber) else { return nil }
            func value(_ from: Int, _ length: Int) -> Double { Double(String(digits[from..<min(digits.count, from + length)])) ?? 0 }
            var result = value(0, degreeDigits) + value(degreeDigits, 2) / 60
            if digits.count >= degreeDigits + 4 { result += value(degreeDigits + 2, 2) / 3600 }
            return sign == "-" ? -result : result
        }
        guard let lat = degrees(text[text.startIndex..<split], degreeDigits: 2),
              let lon = degrees(text[split...], degreeDigits: 3) else { return nil }
        return (lat, lon)
    }

    /// The sun's altitude and azimuth (degrees, azimuth clockwise from north) — a compact form of the
    /// usual almanac formulas, good to a degree or so.
    static func sunPosition(at date: Date, latitude: Double, longitude: Double) -> (altitude: Double, azimuth: Double) {
        let rad = Double.pi / 180
        let n = date.timeIntervalSince1970 / 86400 + 2_440_587.5 - 2_451_545.0
        let meanLongitude = (280.460 + 0.985_647_4 * n).truncatingRemainder(dividingBy: 360)
        let anomaly = (357.528 + 0.985_600_3 * n).truncatingRemainder(dividingBy: 360) * rad
        let eclipticLongitude = (meanLongitude + 1.915 * sin(anomaly) + 0.020 * sin(2 * anomaly)) * rad
        let obliquity = (23.439 - 0.000_000_4 * n) * rad
        let rightAscension = atan2(cos(obliquity) * sin(eclipticLongitude), cos(eclipticLongitude))
        let declination = asin(sin(obliquity) * sin(eclipticLongitude))
        var gmst = (18.697_374_558 + 24.065_709_824_419_08 * n).truncatingRemainder(dividingBy: 24)
        if gmst < 0 { gmst += 24 }
        let hourAngle = (gmst * 15 + longitude) * rad - rightAscension
        let lat = latitude * rad
        let altitude = asin(sin(lat) * sin(declination) + cos(lat) * cos(declination) * cos(hourAngle))
        var azimuth = atan2(-sin(hourAngle), tan(declination) * cos(lat) - sin(lat) * cos(hourAngle)) / rad
        if azimuth < 0 { azimuth += 360 }
        return (altitude / rad, azimuth)
    }
}
