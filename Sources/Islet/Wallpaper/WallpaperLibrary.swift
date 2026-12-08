import AppKit
import AVFoundation
import ImageIO
import Observation
import UniformTypeIdentifiers

/// The user's own wallpapers: pictures and videos copied into Islet's folder, so they keep working when the
/// originals move or get deleted. Pictures in a format macOS can't put on the desktop (WebP, GIF, AVIF…, as
/// often saved from the web) are turned into JPEG on the way in.
@MainActor
@Observable
final class WallpaperLibrary {
    struct Item: Identifiable, Hashable {
        let url: URL
        let isVideo: Bool
        var id: String { url.path }
        var title: String { url.deletingPathExtension().lastPathComponent }
    }

    private(set) var items: [Item] = []
    private(set) var importing = 0
    private(set) var thumbnails: [String: NSImage] = [:]
    /// What went wrong with the last import, if anything (shown under the grid).
    var problem: String?
    @ObservationIgnored private var making: Set<String> = []

    nonisolated static let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Islet/Wallpapers", isDirectory: true)
    /// Rendered built-in pictures (kept apart from the user's own).
    nonisolated static let builtInFolder = folder.appendingPathComponent(".builtin", isDirectory: true)

    nonisolated static let stillExtensions: Set<String> = ["jpg", "jpeg", "png", "heic", "heif", "tif", "tiff"]
    nonisolated static let videoExtensions: Set<String> = ["mp4", "mov", "m4v"]
    /// What the open panel offers.
    static let types: [UTType] = [.image, .movie, .mpeg4Movie, .quickTimeMovie]

    init() {
        reload()
    }

    func reload() {
        let manager = FileManager.default
        let urls = (try? manager.contentsOfDirectory(at: Self.folder, includingPropertiesForKeys: [.creationDateKey],
                                                    options: [.skipsHiddenFiles])) ?? []
        let dated = urls.compactMap { url -> (URL, Date)? in
            let ext = url.pathExtension.lowercased()
            guard Self.stillExtensions.contains(ext) || Self.videoExtensions.contains(ext) else { return nil }
            return (url, (try? url.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast)
        }
        items = dated.sorted { $0.1 > $1.1 }.map { Item(url: $0.0, isVideo: Self.videoExtensions.contains($0.0.pathExtension.lowercased())) }
        thumbnails = thumbnails.filter { key, _ in items.contains { $0.id == key } }
    }

    /// Copies the files in; returns the ones that made it, newest first.
    func add(_ urls: [URL]) async -> [Item] {
        guard !urls.isEmpty else { return [] }
        importing += 1
        problem = nil
        let folder = Self.folder
        let result = await Task.detached(priority: .userInitiated) { Self.copy(urls, into: folder) }.value
        importing -= 1
        if !result.rejected.isEmpty {
            problem = "Eklenemedi: " + result.rejected.joined(separator: ", ")
                + " (resim ya da MP4/MOV video olmalı)"
        }
        reload()
        let added = Set(result.added.map(\.path))
        return items.filter { added.contains($0.url.path) }
    }

    /// To the Trash (it can be put back from there).
    func remove(_ item: Item) {
        try? FileManager.default.trashItem(at: item.url, resultingItemURL: nil)
        thumbnails[item.id] = nil
        reload()
    }

    /// A small picture of the item; made in the background the first time it's asked for.
    func thumbnail(_ item: Item) -> NSImage? {
        if let image = thumbnails[item.id] { return image }
        guard !making.contains(item.id) else { return nil }
        making.insert(item.id)
        let url = item.url, isVideo = item.isVideo, id = item.id
        Task.detached(priority: .utility) {
            let image = isVideo ? await Self.videoFrame(url) : Self.pictureThumbnail(url)
            let box = ImageBox(image: image)
            await MainActor.run {
                self.making.remove(id)
                if let cg = box.image { self.thumbnails[id] = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height)) }
            }
        }
        return nil
    }

    // MARK: Off the main thread

    private struct ImageBox: @unchecked Sendable { let image: CGImage? }

    nonisolated private static func copy(_ urls: [URL], into folder: URL) -> (added: [URL], rejected: [String]) {
        let manager = FileManager.default
        try? manager.createDirectory(at: folder, withIntermediateDirectories: true)
        var added: [URL] = [], rejected: [String] = []
        for url in urls {
            let ext = url.pathExtension.lowercased()
            let base = url.deletingPathExtension().lastPathComponent
            if stillExtensions.contains(ext) || videoExtensions.contains(ext) {
                let target = unique(base, ext, in: folder)
                if (try? manager.copyItem(at: url, to: target)) != nil { added.append(target) } else { rejected.append(url.lastPathComponent) }
            } else if let picture = firstImage(url) {
                // Something ImageIO can read but the desktop can't show: keep it as JPEG.
                let target = unique(base, "jpg", in: folder)
                if let out = CGImageDestinationCreateWithURL(target as CFURL, UTType.jpeg.identifier as CFString, 1, nil) {
                    CGImageDestinationAddImage(out, picture, [kCGImageDestinationLossyCompressionQuality: 0.92] as CFDictionary)
                    if CGImageDestinationFinalize(out) { added.append(target); continue }
                }
                rejected.append(url.lastPathComponent)
            } else {
                rejected.append(url.lastPathComponent)
            }
        }
        return (added, rejected)
    }

    nonisolated private static func unique(_ base: String, _ ext: String, in folder: URL) -> URL {
        var candidate = folder.appendingPathComponent(base).appendingPathExtension(ext)
        var n = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = folder.appendingPathComponent("\(base) \(n)").appendingPathExtension(ext)
            n += 1
        }
        return candidate
    }

    nonisolated private static func firstImage(_ url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
    }

    nonisolated private static func pictureThumbnail(_ url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 720,
            kCGImageSourceCreateThumbnailWithTransform: true,
        ] as CFDictionary)
    }

    nonisolated private static func videoFrame(_ url: URL) async -> CGImage? {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 720, height: 720)
        return try? await generator.image(at: CMTime(seconds: 1, preferredTimescale: 600)).image
    }
}
