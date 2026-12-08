import AppKit
import ScreenCaptureKit

/// The desktop exactly as macOS draws it right now, taken from the screen with every window left out
/// (icons, widgets, apps, the rug itself). Unlike reading the wallpaper file, this matches whatever the
/// system shows: the current frame of a dynamic or moving wallpaper, its scaling, tint and colour.
/// Needs the screen recording permission; without it the caller falls back to the file.
enum WallpaperCapture {
    static var allowed: Bool { CGPreflightScreenCaptureAccess() }

    /// `onlyWallpaper: false` also keeps the desktop icons and the rug (but no widgets or app windows) — for comparing.
    /// `width`: a small copy is enough to tell which picture shows, and quick to take often.
    static func capture(screen: NSScreen, onlyWallpaper: Bool = true, width: Int? = nil) async -> CGImage? {
        guard allowed,
              let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
              let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true),
              let display = content.displays.first(where: { $0.displayID == number.uint32Value }) else { return nil }
        // Everything from the desktop icons up; the wallpaper lives below them.
        let iconLevel = Int(CGWindowLevelForKey(.desktopIconWindow))
        // (The wallpaper itself is drawn by WindowManager's desktop window on recent macOS, so that stays in.)
        let above = content.windows.filter { $0.windowLayer >= (onlyWallpaper ? iconLevel : iconLevel + 2) }
        let filter = SCContentFilter(display: display, excludingWindows: above)
        let config = SCStreamConfiguration()
        let fullWidth = screen.frame.width * screen.backingScaleFactor
        let k = width.map { min(1, CGFloat($0) / fullWidth) } ?? 1
        config.width = Int((fullWidth * k).rounded())
        config.height = Int((screen.frame.height * screen.backingScaleFactor * k).rounded())
        config.showsCursor = false
        config.colorSpaceName = CGColorSpace.sRGB
        config.pixelFormat = kCVPixelFormatType_32BGRA
        return try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
    }

    /// Brightness spread and average of a picture, from a small copy of it (0…255).
    static func stats(_ image: CGImage) -> (mean: Double, spread: Double, opaque: Bool, black: Double) {
        let w = 48, h = 32
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        let drew = pixels.withUnsafeMutableBytes { raw -> Bool in
            guard let ctx = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.interpolationQuality = .medium
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard drew else { return (0, 0, false, 1) }
        var sum = 0.0, sumSq = 0.0, alpha = 0.0, black = 0.0
        for i in stride(from: 0, to: pixels.count, by: 4) {
            let l = 0.2126 * Double(pixels[i]) + 0.7152 * Double(pixels[i + 1]) + 0.0722 * Double(pixels[i + 2])
            sum += l
            sumSq += l * l
            alpha += Double(pixels[i + 3])
            if l < 5 { black += 1 }
        }
        let n = Double(w * h)
        let mean = sum / n
        return (mean, (max(0, sumSq / n - mean * mean)).squareRoot(), alpha / n > 250, black / n)
    }

    /// Which of `frames` a capture looks most like, and how far off it is (average 0…255 per colour).
    nonisolated static func closest(_ capture: CGImage, among frames: [CGImage], size: CGSize) -> (index: Int, difference: Double)? {
        guard let shown = pixels(capture, size: size) else { return nil }
        var best: (index: Int, difference: Double)?
        for (index, frame) in frames.enumerated() {
            guard let picture = pixels(frame, size: size), picture.count == shown.count else { continue }
            var sum = 0
            for i in stride(from: 0, to: shown.count, by: 4) {
                sum += abs(Int(shown[i]) - Int(picture[i])) + abs(Int(shown[i + 1]) - Int(picture[i + 1]))
                    + abs(Int(shown[i + 2]) - Int(picture[i + 2]))
            }
            let difference = Double(sum) / Double(shown.count / 4 * 3)
            if best == nil || difference < best!.difference { best = (index, difference) }
        }
        return best
    }

    nonisolated private static func pixels(_ image: CGImage, size: CGSize) -> [UInt8]? {
        let w = Int(size.width), h = Int(size.height)
        guard w > 0, h > 0 else { return nil }
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        let drew = pixels.withUnsafeMutableBytes { raw -> Bool in
            guard let ctx = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.interpolationQuality = .medium
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        return drew ? pixels : nil
    }

    /// A capture that came back black, empty or partly black (the desktop wasn't all on screen) while the
    /// wallpaper isn't.
    static func looksWrong(_ capture: CGImage, comparedTo file: CGImage?) -> Bool {
        let c = stats(capture)
        guard c.opaque else { return true }
        let flat = c.spread < 3
        guard let file else { return (flat && c.mean < 12) || c.black > 0.5 }
        let f = stats(file)
        if flat && (f.spread > 6 || abs(f.mean - c.mean) > 25) { return true }
        // Black patches the wallpaper doesn't have.
        return c.black > f.black + 0.15
    }
}
