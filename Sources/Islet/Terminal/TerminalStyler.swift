import AppKit
import CoreImage
import CoreText
import Observation
import OSLog

/// Terminal.app's look, made in Islet: a color theme, a font, the cursor, and an optional wallpaper
/// that is dimmed and blurred until the text on it stays easy to read (at least 7:1 contrast).
/// It's written as a Terminal profile called "Islet" and made the default.
struct TerminalTheme: Identifiable, Equatable {
    let id: String
    let title: String
    let background: UInt32
    let text: UInt32
    let bold: UInt32
    let cursor: UInt32
    let selection: UInt32
    /// black, red, green, yellow, blue, magenta, cyan, white, then the eight bright ones.
    let ansi: [UInt32]

    var isLight: Bool { TerminalStyler.luminance(background) > 0.5 }

    static let all: [TerminalTheme] = [
        TerminalTheme(id: "midnight", title: "Gece Mavisi", background: 0x0F1424, text: 0xD8DEE9, bold: 0xFFFFFF, cursor: 0x7AA2F7, selection: 0x2E3A5C,
                      ansi: [0x1B2133, 0xF7768E, 0x9ECE6A, 0xE0AF68, 0x7AA2F7, 0xBB9AF7, 0x7DCFFF, 0xC0CAF5,
                             0x414868, 0xFF8FA3, 0xB5E38A, 0xF2C98A, 0x9CB8FF, 0xD0B6FF, 0xA4DEFF, 0xFFFFFF]),
        TerminalTheme(id: "ocean", title: "Okyanus", background: 0x0B2230, text: 0xCFE8EF, bold: 0xFFFFFF, cursor: 0x5FD7D7, selection: 0x1C4152,
                      ansi: [0x0E2A3A, 0xFF7A7A, 0x7FE0A6, 0xF4D58D, 0x6CB6FF, 0xC792EA, 0x5FD7D7, 0xD6E6EC,
                             0x3A5A6A, 0xFF9C9C, 0xA6F0C2, 0xFFE6A8, 0x9CCFFF, 0xDDB3F5, 0x8FF0F0, 0xFFFFFF]),
        TerminalTheme(id: "forest", title: "Orman", background: 0x13201A, text: 0xDCE8D5, bold: 0xFFFFFF, cursor: 0xA6E22E, selection: 0x2C4232,
                      ansi: [0x1A2A21, 0xE5786D, 0xA6E22E, 0xE6C35C, 0x6FB3D2, 0xC397D8, 0x76D7C4, 0xD5E2CE,
                             0x46584C, 0xF29B92, 0xC5F27A, 0xF5DA8A, 0x9ACDE6, 0xDDB9EC, 0xA3EDE0, 0xFFFFFF]),
        TerminalTheme(id: "sunset", title: "Gün Batımı", background: 0x24141C, text: 0xF3DCD4, bold: 0xFFFFFF, cursor: 0xFF9E64, selection: 0x4A2A36,
                      ansi: [0x2E1A23, 0xFF6B6B, 0xB8D86B, 0xFFC56B, 0x8AA9FF, 0xE38BD4, 0x7FD6D0, 0xEBD5CC,
                             0x5C3E4A, 0xFF9090, 0xD1EE93, 0xFFD996, 0xAFC4FF, 0xF2AFE5, 0xA9EDE8, 0xFFFFFF]),
        TerminalTheme(id: "neon", title: "Mor Neon", background: 0x17111F, text: 0xE6DDF5, bold: 0xFFFFFF, cursor: 0xFF79C6, selection: 0x3A2A4F,
                      ansi: [0x211830, 0xFF5C8A, 0x5CFFB0, 0xFFE066, 0x7C9CFF, 0xFF79C6, 0x66E0FF, 0xE6DDF5,
                             0x4F3F66, 0xFF8AAE, 0x8CFFC9, 0xFFEA94, 0xA3B9FF, 0xFFA3DA, 0x99EBFF, 0xFFFFFF]),
        TerminalTheme(id: "retro", title: "Retro Yeşil", background: 0x050A05, text: 0x5CFF7A, bold: 0xB6FFC4, cursor: 0x5CFF7A, selection: 0x123A1A,
                      ansi: [0x0A140A, 0x3DDC5C, 0x5CFF7A, 0x9CFF6A, 0x3FD9A0, 0x7CFFB0, 0x6AFFD0, 0x9CFFB0,
                             0x1E4A26, 0x7CFF96, 0x9CFFB0, 0xC6FF9C, 0x7CFFD0, 0xB0FFD0, 0xA6FFE6, 0xD6FFDF]),
        TerminalTheme(id: "paper", title: "Kâğıt", background: 0xF7F3EA, text: 0x2B2B2B, bold: 0x000000, cursor: 0xC2410C, selection: 0xE4DCC8,
                      ansi: [0x2B2B2B, 0xB3261E, 0x2E7D32, 0x8A6D00, 0x1F5FBF, 0x8E3FA8, 0x00788A, 0x6B6B6B,
                             0x4F4F4F, 0xD0352B, 0x3A9A40, 0xA88400, 0x2F74D6, 0xA855C2, 0x0A90A5, 0x8A8A8A]),
    ]
}

enum TerminalCursor: String, CaseIterable, Identifiable {
    case block, underline, bar
    var id: String { rawValue }
    /// Terminal's CursorType value.
    var code: Int {
        switch self {
        case .block: 0
        case .underline: 1
        case .bar: 2
        }
    }
    var title: String {
        switch self {
        case .block: "Blok"
        case .underline: "Alt çizgi"
        case .bar: "Dikey çizgi"
        }
    }
}

enum TerminalBackdrop: String, CaseIterable, Identifiable {
    case none, wallpaper, image
    var id: String { rawValue }
    var title: String {
        switch self {
        case .none: "Düz renk"
        case .wallpaper: "Masaüstü duvar kâğıdım"
        case .image: "Seçtiğim resim"
        }
    }
}

@MainActor
@Observable
final class TerminalStyler {
    private(set) var preview: NSImage?
    private(set) var contrast: Double = 0
    private(set) var effectiveDim: Double = 0
    private(set) var status: String?
    private(set) var working = false

    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private var renderTask: Task<Void, Never>?
    nonisolated static let log = Logger(subsystem: "app.islet.Islet", category: "terminal")
    static let profileName = "Islet"

    init(settings: AppSettings) {
        self.settings = settings
        _ = Self.terminalFontsRegistered
    }

    /// SF Mono ships inside Terminal.app rather than with the system; making it known to Islet lets it be
    /// picked, previewed and written into the profile by name.
    private static let terminalFontsRegistered: Bool = {
        let folder = URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app/Contents/Resources/Fonts")
        let files = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .filter { ["otf", "ttf"].contains($0.pathExtension.lowercased()) }
        guard !files.isEmpty else { return false }
        CTFontManagerRegisterFontURLs(files as CFArray, .process, true, nil)
        return true
    }()

    var theme: TerminalTheme {
        TerminalTheme.all.first { $0.id == settings.terminalTheme } ?? TerminalTheme.all[0]
    }

    nonisolated static var folder: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("Islet/Terminal", isDirectory: true)
    }

    /// The family's regular face by its PostScript name, so Terminal finds exactly that font.
    static func font(family: String, size: CGFloat) -> NSFont {
        _ = terminalFontsRegistered
        let members = NSFontManager.shared.availableMembers(ofFontFamily: family) ?? []
        let italic = NSFontTraitMask.italicFontMask.rawValue
        let regular = members.first {
            ($0[2] as? NSNumber)?.intValue == 5 && (($0[3] as? NSNumber)?.uintValue ?? 0) & italic == 0
        } ?? members.first
        if let name = regular?.first as? String, let font = NSFont(name: name, size: size) { return font }
        if let font = NSFont(name: "SFMono-Regular", size: size) ?? NSFont(name: "Menlo-Regular", size: size) { return font }
        return .monospacedSystemFont(ofSize: size, weight: .regular)
    }

    static var monospacedFonts: [String] {
        _ = terminalFontsRegistered
        let manager = NSFontManager.shared
        let names = manager.availableFontNames(with: .fixedPitchFontMask) ?? []
        let families = Set(names.compactMap { NSFont(name: $0, size: 12)?.familyName }.filter { !$0.hasPrefix(".") })
        return ["SF Mono", "Menlo", "Monaco"].filter(families.contains) + families.subtracting(["SF Mono", "Menlo", "Monaco"]).sorted()
    }

    // MARK: Background

    /// Re-renders the dimmed backdrop for the preview (and works out the contrast it gives).
    func refreshPreview() {
        renderTask?.cancel()
        let backdrop = settings.terminalBackdrop
        let source = sourceURL(for: backdrop)
        let theme = self.theme
        let dim = settings.terminalDim, blur = settings.terminalBlur, guardOn = settings.terminalReadabilityGuard
        let size = CGSize(width: 900, height: 560)
        renderTask = Task.detached(priority: .userInitiated) {
            let result = Self.renderBackdrop(source: source, theme: theme, dim: dim, blur: blur, guardOn: guardOn, size: size)
            let box = SendableBox(result)
            await MainActor.run { [weak self] in
                guard let self, !Task.isCancelled else { return }
                if let r = box.value {
                    self.preview = NSImage(cgImage: r.image, size: size)
                    self.contrast = r.contrast
                    self.effectiveDim = r.dim
                } else {
                    self.preview = nil
                    self.contrast = Self.contrast(theme.text, against: Self.luminance(theme.background))
                    self.effectiveDim = 0
                }
            }
        }
    }

    struct Source: Sendable {
        let url: URL
        /// Which picture of a multi-picture HEIC (dynamic wallpapers show one at a time).
        let index: Int
    }

    private func sourceURL(for backdrop: TerminalBackdrop) -> Source? {
        switch backdrop {
        case .none: return nil
        case .wallpaper:
            guard let url = NSScreen.main.flatMap({ NSWorkspace.shared.desktopImageURL(for: $0) }) else { return nil }
            var index = 0
            if let source = CGImageSourceCreateWithURL(url as CFURL, nil) {
                index = WallpaperSnapshot.frameIndex(source, latitude: nil, longitude: nil, date: Date())
            }
            return Source(url: url, index: index)
        case .image:
            return settings.terminalImagePath.isEmpty ? nil : Source(url: URL(fileURLWithPath: settings.terminalImagePath), index: 0)
        }
    }

    struct Rendered {
        let image: CGImage
        let contrast: Double
        let dim: Double
    }

    /// Blur, then lay the theme's background color over the picture — as thick as needed for the text
    /// to keep 7:1 contrast against the brightest (or, for light themes, darkest) parts.
    nonisolated static func renderBackdrop(source: Source?, theme: TerminalTheme, dim: Double, blur: Double, guardOn: Bool, size: CGSize) -> Rendered? {
        guard let source, let picture = loadPicture(source, maxPixels: Int(max(size.width, size.height) * 1.4)) else { return nil }
        let ci = CIImage(cgImage: picture)
        let context = CIContext(options: [.useSoftwareRenderer: false])
        // Aspect-fill into the target size.
        let k = max(size.width / ci.extent.width, size.height / ci.extent.height)
        var image = ci.transformed(by: CGAffineTransform(scaleX: k, y: k))
        image = image.transformed(by: CGAffineTransform(translationX: -(image.extent.width - size.width) / 2 - image.extent.minX,
                                                        y: -(image.extent.height - size.height) / 2 - image.extent.minY))
        if blur > 0.5 {
            image = image.clampedToExtent().applyingGaussianBlur(sigma: blur)
        }
        image = image.cropped(to: CGRect(origin: .zero, size: size))
        guard let base = context.createCGImage(image, from: CGRect(origin: .zero, size: size)) else { return nil }

        // How bright are the bright spots (dark theme) or how dark the dark ones (light theme)?
        let samples = luminanceSamples(base)
        guard !samples.isEmpty else { return nil }
        let sorted = samples.sorted()
        let worst = theme.isLight ? sorted[Int(Double(sorted.count - 1) * 0.08)] : sorted[Int(Double(sorted.count - 1) * 0.92)]
        let bg = luminance(theme.background)
        func mixed(_ alpha: Double) -> Double { worst * (1 - alpha) + bg * alpha }
        var alpha = dim
        if guardOn {
            while alpha < 0.97, contrast(theme.text, against: mixed(alpha)) < 7 { alpha += 0.01 }
        }
        let finalContrast = contrast(theme.text, against: mixed(alpha))

        // Bake the overlay into the picture.
        let pw = base.width, ph = base.height
        guard let ctx = CGContext(data: nil, width: pw, height: ph, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.draw(base, in: CGRect(x: 0, y: 0, width: pw, height: ph))
        ctx.setFillColor(cgColor(theme.background, alpha: alpha))
        ctx.fill(CGRect(x: 0, y: 0, width: pw, height: ph))
        guard let out = ctx.makeImage() else { return nil }
        return Rendered(image: out, contrast: finalContrast, dim: alpha)
    }

    nonisolated private static func loadPicture(_ picture: Source, maxPixels: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(picture.url as CFURL, nil) else { return nil }
        let index = min(picture.index, max(0, CGImageSourceGetCount(source) - 1))
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
            kCGImageSourceCreateThumbnailWithTransform: true,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, index, options as CFDictionary)
    }

    nonisolated private static func luminanceSamples(_ image: CGImage) -> [Double] {
        let w = 64, h = 40
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(data: &pixels, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return [] }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return stride(from: 0, to: pixels.count, by: 4).map {
            relative(Double(pixels[$0]) / 255, Double(pixels[$0 + 1]) / 255, Double(pixels[$0 + 2]) / 255)
        }
    }

    // MARK: Color math

    nonisolated static func relative(_ r: Double, _ g: Double, _ b: Double) -> Double {
        func lin(_ c: Double) -> Double { c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        return 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b)
    }

    nonisolated static func luminance(_ hex: UInt32) -> Double {
        relative(Double((hex >> 16) & 0xFF) / 255, Double((hex >> 8) & 0xFF) / 255, Double(hex & 0xFF) / 255)
    }

    nonisolated static func contrast(_ text: UInt32, against background: Double) -> Double {
        let t = luminance(text)
        return (max(t, background) + 0.05) / (min(t, background) + 0.05)
    }

    nonisolated static func cgColor(_ hex: UInt32, alpha: Double = 1) -> CGColor {
        CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
    }

    nonisolated static func nsColor(_ hex: UInt32, alpha: Double = 1) -> NSColor {
        NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
    }

    // MARK: Profile

    /// Terminal's profile dictionary for the current settings. `imagePath` is the baked backdrop, if any.
    func profile(imagePath: String?) -> [String: Any] {
        let theme = self.theme
        func color(_ hex: UInt32, _ alpha: Double = 1) -> Data {
            (try? NSKeyedArchiver.archivedData(withRootObject: Self.nsColor(hex, alpha: alpha), requiringSecureCoding: false)) ?? Data()
        }
        let font = Self.font(family: settings.terminalFont, size: settings.terminalFontSize)
        var p: [String: Any] = [
            "name": Self.profileName,
            "type": "Window Settings",
            "ProfileCurrentVersion": 2.07,
            "TextColor": color(theme.text),
            "TextBoldColor": color(theme.bold),
            "CursorColor": color(theme.cursor),
            "SelectionColor": color(theme.selection),
            "Font": (try? NSKeyedArchiver.archivedData(withRootObject: font, requiringSecureCoding: false)) ?? Data(),
            "FontAntialias": true,
            "FontHeightSpacing": settings.terminalLineSpacing,
            "FontWidthSpacing": settings.terminalLetterSpacing,
            "CursorType": settings.terminalCursor.code,
            "CursorBlink": settings.terminalCursorBlink,
            "UseBrightBold": true,
            "BackgroundBlur": settings.terminalWindowBlur,
            "columnCount": 110,
            "rowCount": 32,
        ]
        let names = ["Black", "Red", "Green", "Yellow", "Blue", "Magenta", "Cyan", "White"]
        for (i, name) in names.enumerated() {
            p["ANSI\(name)Color"] = color(theme.ansi[i])
            p["ANSIBright\(name)Color"] = color(theme.ansi[i + 8])
        }
        if let imagePath {
            // The overlay is already in the picture; the window color only adds a light tint.
            p["BackgroundColor"] = color(theme.background, 0.08)
            p["BackgroundImagePath"] = imagePath
            // Newer Terminal versions find the picture through a bookmark.
            if let bookmark = try? URL(fileURLWithPath: imagePath).bookmarkData() {
                p["BackgroundImageBookmark"] = bookmark
            }
            p["BackgroundSettingsForInactiveWindows"] = false
        } else {
            p["BackgroundColor"] = color(theme.background, settings.terminalOpacity)
        }
        return p
    }

    /// Writes the profile, makes it Terminal's default and applies it to open windows.
    func apply() {
        working = true
        status = nil
        let backdrop = settings.terminalBackdrop
        let source = sourceURL(for: backdrop)
        let theme = self.theme
        let dim = settings.terminalDim, blur = settings.terminalBlur, guardOn = settings.terminalReadabilityGuard
        let screen = NSScreen.main?.frame.size ?? CGSize(width: 1512, height: 982)
        let scale = NSScreen.main?.backingScaleFactor ?? 2
        let applyToOpen = settings.terminalApplyToOpenWindows
        Task.detached(priority: .userInitiated) {
            var imagePath: String?
            if let source {
                let size = CGSize(width: screen.width * scale, height: screen.height * scale)
                if let r = Self.renderBackdrop(source: source, theme: theme, dim: dim, blur: blur * scale, guardOn: guardOn, size: size),
                   let data = NSBitmapImageRep(cgImage: r.image).representation(using: .png, properties: [:]) {
                    try? FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
                    // A fresh name each time so Terminal doesn't keep showing a cached picture.
                    let old = (try? FileManager.default.contentsOfDirectory(at: Self.folder, includingPropertiesForKeys: nil)) ?? []
                    for url in old where url.lastPathComponent.hasPrefix("arka-plan-") { try? FileManager.default.removeItem(at: url) }
                    let url = Self.folder.appendingPathComponent("arka-plan-\(Int(Date().timeIntervalSince1970)).png")
                    if (try? data.write(to: url)) != nil { imagePath = url.path }
                }
            }
            let path = imagePath
            await MainActor.run { [weak self] in
                self?.install(imagePath: path, applyToOpen: applyToOpen)
            }
        }
    }

    private static let terminalDomain = "com.apple.Terminal" as CFString
    private static let previousKey = "terminalPreviousProfile"

    private static var terminalRunning: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Terminal").isEmpty
    }

    /// The profile Terminal used before Islet's, so it can be put back.
    var previousProfile: String? {
        UserDefaults.standard.string(forKey: Self.previousKey)
    }

    private func rememberPrevious() {
        let current = CFPreferencesCopyAppValue("Default Window Settings" as CFString, Self.terminalDomain) as? String
        if let current, current != Self.profileName {
            UserDefaults.standard.set(current, forKey: Self.previousKey)
        }
    }

    private func install(imagePath: String?, applyToOpen: Bool) {
        let profile = profile(imagePath: imagePath)
        rememberPrevious()
        if !Self.terminalRunning {
            // Terminal is closed: put the profile straight into its preferences.
            let domain = Self.terminalDomain
            var all = (CFPreferencesCopyAppValue("Window Settings" as CFString, domain) as? [String: Any]) ?? [:]
            all[Self.profileName] = profile
            CFPreferencesSetAppValue("Window Settings" as CFString, all as CFDictionary, domain)
            CFPreferencesSetAppValue("Default Window Settings" as CFString, Self.profileName as CFString, domain)
            CFPreferencesSetAppValue("Startup Window Settings" as CFString, Self.profileName as CFString, domain)
            CFPreferencesAppSynchronize(domain)
            working = false
            status = "Kaydedildi. Terminal'i açtığında yeni görünümle gelir."
            Self.log.notice("profile written to Terminal's preferences")
            return
        }
        // Terminal is open and keeps its profiles in memory, so its preferences can't be edited under it.
        // Move an older "Islet" out of the way, hand Terminal a .terminal file to import (that opens one
        // window with the new look), make it the default, then drop the old one.
        let old = Self.profileName + " (eski)"
        _ = runScript("""
        tell application "Terminal"
            if (exists settings set "\(Self.profileName)") then set name of settings set "\(Self.profileName)" to "\(old)"
        end tell
        """)
        do {
            try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
            let url = Self.folder.appendingPathComponent("Islet.terminal")
            let data = try PropertyListSerialization.data(fromPropertyList: profile, format: .xml, options: 0)
            try data.write(to: url)
            NSWorkspace.shared.open([url], withApplicationAt: URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app"),
                                    configuration: NSWorkspace.OpenConfiguration())
        } catch {
            working = false
            status = "Profil yazılamadı: \(error.localizedDescription)"
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                defer { self.working = false }
                let name = Self.profileName
                var script = """
                tell application "Terminal"
                    set default settings to settings set "\(name)"
                    set startup settings to settings set "\(name)"

                """
                if applyToOpen {
                    script += """
                        repeat with w in windows
                            repeat with t in tabs of w
                                set current settings of t to settings set "\(name)"
                            end repeat
                        end repeat

                    """
                } else {
                    script += """
                        repeat with w in windows
                            repeat with t in tabs of w
                                if name of current settings of t is "\(old)" then set current settings of t to settings set "\(name)"
                            end repeat
                        end repeat

                    """
                }
                script += """
                    repeat while (exists settings set "\(old)")
                        delete settings set "\(old)"
                    end repeat
                end tell
                """
                if let error = self.runScript(script) {
                    self.status = "Profil Terminal'e eklendi; varsayılan yapmak için Terminal › Ayarlar › Profiller'de “Islet”i seç. (\(error))"
                } else {
                    self.status = applyToOpen ? "Uygulandı: açık Terminal pencereleri de yeni görünümde." : "Uygulandı: yeni Terminal pencereleri bu görünümle açılır."
                }
            }
        }
    }

    /// Terminal's previous default profile back, for new and (if wanted) open windows.
    func restorePrevious() {
        guard let previous = previousProfile else { return }
        if !Self.terminalRunning {
            CFPreferencesSetAppValue("Default Window Settings" as CFString, previous as CFString, Self.terminalDomain)
            CFPreferencesSetAppValue("Startup Window Settings" as CFString, previous as CFString, Self.terminalDomain)
            CFPreferencesAppSynchronize(Self.terminalDomain)
            status = "“\(previous)” yeniden varsayılan."
            return
        }
        let error = runScript("""
        tell application "Terminal"
            set default settings to settings set "\(previous)"
            set startup settings to settings set "\(previous)"
            repeat with w in windows
                repeat with t in tabs of w
                    if name of current settings of t is "\(Self.profileName)" then set current settings of t to settings set "\(previous)"
                end repeat
            end repeat
        end tell
        """)
        status = error.map { "Geri alınamadı: \($0)" } ?? "“\(previous)” yeniden varsayılan."
    }

    /// Runs AppleScript against Terminal; the error text, or nil when it worked.
    @discardableResult
    private func runScript(_ source: String) -> String? {
        var error: NSDictionary?
        NSAppleScript(source: source)?.executeAndReturnError(&error)
        guard let error else { return nil }
        let message = (error[NSAppleScript.errorMessage] as? String) ?? "\(error[NSAppleScript.errorNumber] ?? "?")"
        Self.log.notice("AppleScript failed: \(message, privacy: .public)")
        if (error[NSAppleScript.errorNumber] as? Int) == -1743 {
            return "Islet'in Terminal'i yönetmesine izin ver: Sistem Ayarları › Gizlilik ve Güvenlik › Otomasyon"
        }
        return message
    }

    var debugState: String {
        "theme=\(theme.id) backdrop=\(settings.terminalBackdrop.rawValue) contrast=\(String(format: "%.1f", contrast)) dim=\(String(format: "%.2f", effectiveDim)) status=\(status ?? "-")"
    }
}
