import AppKit
import Darwin
import Foundation

/// A new file that finished writing in a watched folder.
struct FoundFile: Sendable {
    let url: URL
    let isScreenCapture: Bool
    let isMovie: Bool
    /// Where on screen the capture was taken (global, top-left origin), when the system recorded it.
    let captureRect: CGRect?
}

/// Watches one folder and reports files that appear in it once they stop growing.
///
/// Every file-system call runs on a private queue: the first look at Desktop or Documents can
/// wait on the macOS privacy prompt and must never freeze the app.
final class FolderWatcher: @unchecked Sendable {
    enum Status: Equatable { case off, starting, watching, denied }

    let folder: URL
    private let accept: @Sendable (URL) -> FoundFile?
    var onFile: (@MainActor (FoundFile) -> Void)?
    var onStatus: (@MainActor (Status) -> Void)?

    private let queue: DispatchQueue
    // Touched only on `queue`.
    private var generation = 0
    private var source: DispatchSourceFileSystemObject?
    private var known: Set<String> = []
    private var pending: [String: (size: Int64, stable: Int, seen: Date)] = [:]
    private var pollTimer: DispatchSourceTimer?
    private var scanWork: DispatchWorkItem?

    init(folder: URL, accept: @escaping @Sendable (URL) -> FoundFile?) {
        self.folder = folder
        self.accept = accept
        queue = DispatchQueue(label: "app.islet.folder-watcher.\(folder.lastPathComponent)", qos: .utility)
    }

    func start() {
        queue.async { [self] in
            guard source == nil else { return }
            generation += 1
            let current = generation
            report(.starting)
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            guard let listing = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else {
                report(.denied)
                return
            }
            guard current == generation else { return }
            let fd = open(folder.path, O_EVTONLY)
            guard fd >= 0 else {
                report(.denied)
                return
            }
            known = Set(listing)
            let src = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .rename, .link], queue: queue)
            src.setEventHandler { [weak self] in self?.scheduleScan() }
            src.setCancelHandler { close(fd) }
            src.resume()
            source = src
            report(.watching)
        }
    }

    func stop() {
        queue.async { [self] in
            generation += 1
            source?.cancel()
            source = nil
            pollTimer?.cancel()
            pollTimer = nil
            scanWork?.cancel()
            pending.removeAll()
            report(.off)
        }
    }

    private func report(_ status: Status) {
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated { self?.onStatus?(status) }
        }
    }

    private func scheduleScan() {
        scanWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.scan() }
        scanWork = work
        queue.asyncAfter(deadline: .now() + 0.08, execute: work)
    }

    private func scan() {
        guard source != nil, let listing = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { return }
        let current = Set(listing)
        for name in current.subtracting(known) where !name.hasPrefix(".") {
            pending[name] = (-1, 0, Date())
        }
        known = current
        pending = pending.filter { current.contains($0.key) }
        if !pending.isEmpty, pollTimer == nil {
            let timer = DispatchSource.makeTimerSource(queue: queue)
            timer.schedule(deadline: .now() + 0.12, repeating: 0.25)
            timer.setEventHandler { [weak self] in self?.poll() }
            timer.resume()
            pollTimer = timer
        }
    }

    private func poll() {
        for (name, var state) in pending {
            let url = folder.appendingPathComponent(name)
            guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path) else {
                pending[name] = nil
                continue
            }
            let size = (attributes[.size] as? NSNumber)?.int64Value ?? 0
            if size == state.size, size > 0 { state.stable += 1 } else { state.size = size; state.stable = 0 }
            if state.stable >= 1 {
                pending[name] = nil
                if let found = accept(url) {
                    DispatchQueue.main.async { [weak self] in
                        MainActor.assumeIsolated { self?.onFile?(found) }
                    }
                }
            } else if Date().timeIntervalSince(state.seen) > 600 {
                pending[name] = nil
            } else {
                pending[name] = state
            }
        }
        if pending.isEmpty {
            pollTimer?.cancel()
            pollTimer = nil
        }
    }
}

// MARK: - Screenshot metadata

enum CaptureMetadata {
    static let imageExtensions: Set<String> = ["png", "jpg", "jpeg", "heic", "tif", "tiff", "gif", "webp", "bmp"]
    static let movieExtensions: Set<String> = ["mov", "mp4", "m4v"]

    static func xattr(_ url: URL, _ name: String) -> Data? {
        let length = getxattr(url.path, name, nil, 0, 0, 0)
        guard length > 0, length < 65536 else { return nil }
        var buffer = [UInt8](repeating: 0, count: length)
        guard getxattr(url.path, name, &buffer, length, 0, 0) == length else { return nil }
        return Data(buffer)
    }

    /// True when macOS tagged the file as a screenshot or screen recording.
    static func isScreenCapture(_ url: URL) -> Bool {
        guard let data = xattr(url, "com.apple.metadata:kMDItemIsScreenCapture") else { return false }
        let value = try? PropertyListSerialization.propertyList(from: data, format: nil)
        if let flag = value as? Bool { return flag }
        if let number = value as? NSNumber { return number.boolValue }
        return true
    }

    /// The captured area in the system's global top-left coordinates.
    static func captureRect(_ url: URL) -> CGRect? {
        guard let data = xattr(url, "com.apple.metadata:kMDItemScreenCaptureGlobalRect"),
              let values = (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [NSNumber],
              values.count == 4 else { return nil }
        let rect = CGRect(x: values[0].doubleValue, y: values[1].doubleValue,
                          width: values[2].doubleValue, height: values[3].doubleValue)
        guard rect.width > 4, rect.height > 4 else { return nil }
        return rect
    }
}

// MARK: - System screenshot settings

/// Reads and (when the user lets Islet manage screenshots) changes where macOS saves screenshots.
enum ScreencapturePrefs {
    static let domain = "com.apple.screencapture" as CFString
    static let managedKeys = ["location", "location-screenshot", "location-screenrecording", "show-thumbnail"]

    static var managedFolder: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("Islet/Ekran Görüntüleri", isDirectory: true)
    }

    static var clipsFolder: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("Islet/Kopyalar", isDirectory: true)
    }

    static func value(_ key: String) -> CFPropertyList? {
        CFPreferencesAppSynchronize(domain)
        return CFPreferencesCopyAppValue(key as CFString, domain)
    }

    /// Where new screenshots end up right now.
    static var location: URL {
        if let path = value("location") as? String, !path.isEmpty {
            return URL(fileURLWithPath: (path as NSString).expandingTildeInPath, isDirectory: true)
        }
        return FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask)[0]
    }

    /// Points screenshots at Islet's folder without the floating thumbnail, keeping the old values.
    static func takeOver(backup: inout String) {
        if backup.isEmpty {
            var saved: [String: Any] = [:]
            for key in managedKeys { saved[key] = value(key) ?? NSNull() }
            if let data = try? JSONSerialization.data(withJSONObject: saved), let json = String(data: data, encoding: .utf8) {
                backup = json
            }
        }
        try? FileManager.default.createDirectory(at: managedFolder, withIntermediateDirectories: true)
        let path = managedFolder.path as CFString
        CFPreferencesSetAppValue("location" as CFString, path, domain)
        CFPreferencesSetAppValue("location-screenshot" as CFString, path, domain)
        CFPreferencesSetAppValue("location-screenrecording" as CFString, path, domain)
        CFPreferencesSetAppValue("show-thumbnail" as CFString, kCFBooleanFalse, domain)
        CFPreferencesAppSynchronize(domain)
    }

    /// Puts back whatever was there before Islet took over.
    static func restore(backup: inout String) {
        guard !backup.isEmpty else { return }
        defer { backup = "" }
        guard let data = backup.data(using: .utf8),
              let saved = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return }
        for key in managedKeys {
            let old = saved[key]
            if old == nil || old is NSNull {
                CFPreferencesSetAppValue(key as CFString, nil, domain)
            } else {
                CFPreferencesSetAppValue(key as CFString, old as CFPropertyList, domain)
            }
        }
        CFPreferencesAppSynchronize(domain)
    }
}

// MARK: - Clipboard

/// Notices what the user copies: pictures, words and links. Password fields and other
/// apps' private clipboard entries are never read.
@MainActor
final class LineClipboardWatcher {
    var onImageData: ((Data) -> Void)?
    var onImageFiles: (([URL]) -> Void)?
    var onText: ((String) -> Void)?
    var onLink: ((URL) -> Void)?

    private var timer: Timer?
    private var lastChange = NSPasteboard.general.changeCount
    private static let privateTypes: Set<String> = [
        "org.nspasteboard.ConcealedType", "org.nspasteboard.TransientType", "org.nspasteboard.AutoGeneratedType",
        "com.agilebits.onepassword", "de.petermaurer.TransientPasteboardType", "Pasteboard generator type",
        "com.typeit4me.clipping", "net.antelle.keeweb",
    ]

    var isRunning: Bool { timer != nil }

    func start() {
        guard timer == nil else { return }
        lastChange = NSPasteboard.general.changeCount
        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.check() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    /// Call after Islet itself writes to the clipboard so it doesn't hang its own copy.
    func ignoreCurrent() { lastChange = NSPasteboard.general.changeCount }

    private func check() {
        let pb = NSPasteboard.general
        guard pb.changeCount != lastChange else { return }
        lastChange = pb.changeCount
        let settings = AppSettings.shared
        let types = Set((pb.types ?? []).map(\.rawValue))
        guard types.isDisjoint(with: Self.privateTypes) else { return }

        if let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty {
            let images = urls.filter { CaptureMetadata.imageExtensions.contains($0.pathExtension.lowercased()) }
            if settings.lineClipImages, !images.isEmpty { onImageFiles?(Array(images.prefix(6))) }
            return
        }
        if let string = pb.string(forType: .string) {
            let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return }
            if let url = Self.link(in: trimmed) {
                if settings.lineClipLinks { onLink?(url) }
            } else if settings.lineClipText {
                onText?(String(trimmed.prefix(4000)))
            }
            return
        }
        guard settings.lineClipImages else { return }
        if let png = pb.data(forType: .png) {
            onImageData?(png)
        } else if let tiff = pb.data(forType: .tiff), let rep = NSBitmapImageRep(data: tiff),
                  let png = rep.representation(using: .png, properties: [:]) {
            onImageData?(png)
        }
    }

    /// A single web address, nothing else around it.
    static func link(in text: String) -> URL? {
        guard text.count < 2048, !text.contains(where: \.isWhitespace),
              let url = URL(string: text), let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https", url.host?.isEmpty == false else { return nil }
        return url
    }
}
