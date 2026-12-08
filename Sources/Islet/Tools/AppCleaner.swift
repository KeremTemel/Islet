import AppKit
import Observation
import os

/// An app found in one of the Applications folders.
struct InstalledApp: Identifiable, Hashable, Sendable {
    let url: URL
    let name: String
    /// CFBundleName, when it differs from the file name (support folders often use it).
    var bundleName: String? = nil
    let bundleID: String?
    let version: String?

    var id: String { url.path }
    var isApple: Bool { bundleID?.hasPrefix("com.apple.") ?? false }
    var isProtected: Bool { url.path.hasPrefix("/System/") || bundleID == Bundle.main.bundleIdentifier }
}

/// One file or folder that belongs to an app.
struct CleanerFile: Identifiable, Hashable, Sendable {
    enum Kind: Int, CaseIterable, Sendable {
        case app, support, caches, preferences, containers, savedState, logs, web, launch, other

        var title: String {
            switch self {
            case .app: "Uygulama"
            case .support: "Uygulama desteği"
            case .caches: "Önbellekler"
            case .preferences: "Tercihler"
            case .containers: "Kapsayıcılar"
            case .savedState: "Kaydedilmiş durum"
            case .logs: "Günlükler ve çökme raporları"
            case .web: "Çerezler ve web verisi"
            case .launch: "Başlatma ajanları"
            case .other: "Diğer"
            }
        }

        var symbol: String {
            switch self {
            case .app: "app.dashed"
            case .support: "folder.fill"
            case .caches: "internaldrive"
            case .preferences: "slider.horizontal.3"
            case .containers: "shippingbox.fill"
            case .savedState: "rectangle.stack"
            case .logs: "doc.text"
            case .web: "globe"
            case .launch: "gearshape.2"
            case .other: "doc"
            }
        }
    }

    let url: URL
    let kind: Kind
    var size: Int64
    var selected: Bool
    /// Lives under /Library: the Trash may ask for an administrator password.
    var system: Bool { !url.path.hasPrefix(FileManager.default.homeDirectoryForCurrentUser.path) }
    var id: String { url.path }
}

/// "Uygulama temizleyici": removes an app together with the support files, caches, preferences
/// and containers it left around the Library folders. Everything goes to the Trash, never deleted
/// outright, so a mistake can be put back.
@MainActor
@Observable
final class AppCleaner {
    private(set) var apps: [InstalledApp] = []
    private(set) var loadingApps = false
    private(set) var selected: InstalledApp?
    var files: [CleanerFile] = []
    private(set) var scanning = false
    var orphans: [CleanerFile] = []
    private(set) var scanningOrphans = false
    private(set) var orphansScanned = false
    private(set) var working = false
    /// The last outcome, shown under the list ("3 öge Çöp Kutusu'na taşındı").
    private(set) var message: String?

    nonisolated static let log = Logger(subsystem: "app.islet.Islet", category: "cleaner")

    // MARK: Apps

    func loadApps() {
        guard !loadingApps else { return }
        loadingApps = true
        Task.detached(priority: .userInitiated) {
            let found = Self.findApps()
            await MainActor.run {
                self.apps = found
                self.loadingApps = false
            }
        }
    }

    nonisolated static func findApps() -> [InstalledApp] {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser
        let roots = [URL(fileURLWithPath: "/Applications"), URL(fileURLWithPath: "/Applications/Utilities"),
                     home.appendingPathComponent("Applications")]
        var urls: [URL] = []
        for root in roots {
            guard let entries = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey],
                                                             options: [.skipsHiddenFiles]) else { continue }
            for entry in entries {
                if entry.pathExtension == "app" {
                    urls.append(entry)
                } else if (try? entry.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true,
                          entry.lastPathComponent != "Utilities",
                          let inner = try? fm.contentsOfDirectory(at: entry, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) {
                    // Vendor folders such as "/Applications/Adobe Photoshop 2025/".
                    urls.append(contentsOf: inner.filter { $0.pathExtension == "app" })
                }
            }
        }
        var seen = Set<String>()
        return urls.compactMap { url -> InstalledApp? in
            guard seen.insert(url.resolvingSymlinksInPath().path).inserted else { return nil }
            let bundle = Bundle(url: url)
            let info = bundle?.infoDictionary ?? [:]
            return InstalledApp(url: url, name: url.deletingPathExtension().lastPathComponent,
                                bundleName: info["CFBundleName"] as? String,
                                bundleID: bundle?.bundleIdentifier,
                                version: info["CFBundleShortVersionString"] as? String)
        }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// Picks an app (from the list or dropped onto the window) and looks for its files.
    func select(_ app: InstalledApp?) {
        selected = app
        files = []
        message = nil
        guard let app else { return }
        scanning = true
        Task.detached(priority: .userInitiated) {
            let found = Self.files(for: app).map { file -> CleanerFile in
                var f = file
                f.size = Self.size(of: f.url)
                return f
            }
            await MainActor.run {
                guard self.selected == app else { return }
                self.files = found
                self.scanning = false
            }
        }
    }

    func select(url: URL) {
        guard url.pathExtension == "app" else { return }
        if let app = apps.first(where: { $0.url.standardizedFileURL == url.standardizedFileURL }) { return select(app) }
        let bundle = Bundle(url: url)
        let app = InstalledApp(url: url, name: url.deletingPathExtension().lastPathComponent,
                               bundleName: bundle?.infoDictionary?["CFBundleName"] as? String, bundleID: bundle?.bundleIdentifier,
                               version: bundle?.infoDictionary?["CFBundleShortVersionString"] as? String)
        select(app)
    }

    var selectedSize: Int64 { files.filter(\.selected).reduce(0) { $0 + $1.size } }
    var selectedOrphanSize: Int64 { orphans.filter(\.selected).reduce(0) { $0 + $1.size } }

    var isSelectedAppRunning: Bool {
        guard let id = selected?.bundleID else { return false }
        return !NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty
    }

    // MARK: Finding files

    private nonisolated static let userPlaces: [(String, CleanerFile.Kind)] = [
        ("Application Support", .support), ("Caches", .caches), ("Preferences", .preferences),
        ("Preferences/ByHost", .preferences), ("Containers", .containers), ("Group Containers", .containers),
        ("Application Scripts", .containers), ("Saved Application State", .savedState), ("Logs", .logs),
        ("Logs/DiagnosticReports", .logs), ("HTTPStorages", .web), ("WebKit", .web), ("Cookies", .web),
        ("LaunchAgents", .launch), ("Internet Plug-Ins", .other), ("Services", .other),
    ]

    private nonisolated static let systemPlaces: [(String, CleanerFile.Kind)] = [
        ("/Library/Application Support", .support), ("/Library/Caches", .caches), ("/Library/Preferences", .preferences),
        ("/Library/Logs", .logs), ("/Library/LaunchAgents", .launch), ("/Library/LaunchDaemons", .launch),
        ("/Library/PrivilegedHelperTools", .launch), ("/Library/Internet Plug-Ins", .other),
    ]

    nonisolated static func files(for app: InstalledApp) -> [CleanerFile] {
        let fm = FileManager.default
        let library = fm.homeDirectoryForCurrentUser.appendingPathComponent("Library")
        var result = [CleanerFile(url: app.url, kind: .app, size: 0, selected: true)]
        let bid = app.bundleID?.lowercased()
        let name = app.name.lowercased()
        let squashed = name.replacingOccurrences(of: " ", with: "")
        let alias = app.bundleName?.lowercased() ?? name

        func matches(_ entry: String, kind: CleanerFile.Kind, place: String) -> Bool {
            let n = entry.lowercased()
            if let bid, !bid.isEmpty {
                if n == bid || n.hasPrefix(bid + ".") { return true }
                // Group containers: "TEAMID.com.vendor.app", "group.com.vendor.app".
                if place.hasSuffix("Group Containers"), n.hasSuffix("." + bid) { return true }
                if kind == .launch, n.contains(bid) { return true }
            }
            guard name.count >= 3 else { return false }
            if n == name || n == squashed || (alias.count >= 3 && n == alias) { return true }
            if place.hasSuffix("DiagnosticReports"), n.hasPrefix(name + "-") || n.hasPrefix(name + "_") || n.hasPrefix(squashed + "-") { return true }
            if place.hasSuffix("Logs"), n == name + ".log" { return true }
            return false
        }

        let places = userPlaces.map { (library.appendingPathComponent($0.0), $0.1) }
            + systemPlaces.map { (URL(fileURLWithPath: $0.0), $0.1) }
        for (folder, kind) in places {
            guard let entries = try? fm.contentsOfDirectory(atPath: folder.path) else { continue }
            for entry in entries where !entry.hasPrefix(".") && matches(entry, kind: kind, place: folder.path) {
                let url = folder.appendingPathComponent(entry)
                guard !result.contains(where: { $0.url == url }) else { continue }
                result.append(CleanerFile(url: url, kind: kind, size: 0, selected: true))
            }
        }

        // Vendor folders shared by several apps ("Application Support/Google/Chrome"): only the
        // app's own subfolder, never the vendor folder itself.
        let words = app.name.split(separator: " ").map { $0.lowercased() }
        var vendors = Set<String>()
        if let bid, bid.split(separator: ".").count >= 3 { vendors.insert(String(bid.split(separator: ".")[1])) }
        if words.count >= 2 { vendors.insert(words[0]) }
        let product = words.count >= 2 ? words.dropFirst().joined(separator: " ") : name
        let nested: [(URL, CleanerFile.Kind)] = [
            (library.appendingPathComponent("Application Support"), .support), (library.appendingPathComponent("Caches"), .caches),
            (library.appendingPathComponent("Logs"), .logs), (URL(fileURLWithPath: "/Library/Application Support"), .support),
        ]
        for (folder, kind) in nested {
            guard let entries = try? fm.contentsOfDirectory(atPath: folder.path) else { continue }
            for vendorEntry in entries where vendors.contains(vendorEntry.lowercased()) {
                let vendorFolder = folder.appendingPathComponent(vendorEntry)
                guard let inner = try? fm.contentsOfDirectory(atPath: vendorFolder.path) else { continue }
                for entry in inner {
                    let n = entry.lowercased()
                    guard n == product || n == name || n == squashed || (bid.map { n == $0 } ?? false) else { continue }
                    let url = vendorFolder.appendingPathComponent(entry)
                    guard !result.contains(where: { $0.url == url }) else { continue }
                    result.append(CleanerFile(url: url, kind: kind, size: 0, selected: true))
                }
            }
        }
        return result
    }

    nonisolated static func size(of url: URL) -> Int64 {
        let keys: Set<URLResourceKey> = [.totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .isDirectoryKey]
        guard let values = try? url.resourceValues(forKeys: keys) else { return 0 }
        guard values.isDirectory == true else { return Int64(values.totalFileAllocatedSize ?? values.fileAllocatedSize ?? 0) }
        var total: Int64 = 0
        let enumerator = FileManager.default.enumerator(at: url, includingPropertiesForKeys: Array(keys), options: [], errorHandler: { _, _ in true })
        while let file = enumerator?.nextObject() as? URL {
            if let v = try? file.resourceValues(forKeys: keys), v.isDirectory != true {
                total += Int64(v.totalFileAllocatedSize ?? v.fileAllocatedSize ?? 0)
            }
        }
        return total
    }

    // MARK: Leftovers of apps that are already gone

    func scanOrphans() {
        guard !scanningOrphans else { return }
        scanningOrphans = true
        message = nil
        let installed = apps
        Task.detached(priority: .userInitiated) {
            let found = Self.findOrphans(installed: installed).map { var f = $0; f.size = Self.size(of: f.url); return f }
            await MainActor.run {
                self.orphans = found.sorted { $0.size > $1.size }
                self.scanningOrphans = false
                self.orphansScanned = true
            }
        }
    }

    /// Only names shaped like a bundle identifier, from a vendor with no app left on this Mac.
    /// Nothing here is selected until the user ticks it.
    nonisolated static func findOrphans(installed: [InstalledApp]) -> [CleanerFile] {
        let fm = FileManager.default
        let library = fm.homeDirectoryForCurrentUser.appendingPathComponent("Library")
        let vendors = Set(installed.compactMap { $0.bundleID.map(vendor) })
        // "Android Studio" also owns "com.android.Emulator": any longer word of an installed app's name.
        let nameWords = Set(installed.flatMap { app in
            app.name.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init).filter { $0.count >= 4 }
        })
        let places: [(String, CleanerFile.Kind)] = [
            ("Containers", .containers), ("Application Support", .support), ("Caches", .caches), ("Preferences", .preferences),
            ("Saved Application State", .savedState), ("HTTPStorages", .web), ("WebKit", .web), ("Application Scripts", .containers),
        ]
        var result: [CleanerFile] = []
        for (place, kind) in places {
            let folder = library.appendingPathComponent(place)
            guard let entries = try? fm.contentsOfDirectory(atPath: folder.path) else { continue }
            for entry in entries where !entry.hasPrefix(".") {
                var id = entry
                for ext in [".plist", ".savedState", ".binarycookies"] where id.hasSuffix(ext) { id = String(id.dropLast(ext.count)) }
                guard looksLikeBundleID(id) else { continue }
                let lower = id.lowercased()
                if lower.hasPrefix("com.apple.") || lower.hasPrefix("app.islet") || lower.hasPrefix("group.com.apple") { continue }
                if vendors.contains(vendor(lower)) { continue }
                if lower.split(separator: ".").dropFirst().contains(where: { nameWords.contains(String($0)) }) { continue }
                if lower.hasPrefix("org.swift.") || lower.hasPrefix("com.github.") && lower.contains("xcode") { continue }
                if NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) != nil { continue }
                result.append(CleanerFile(url: folder.appendingPathComponent(entry), kind: kind, size: 0, selected: false))
            }
        }
        return result
    }

    private nonisolated static func vendor(_ bundleID: String) -> String {
        bundleID.lowercased().split(separator: ".").prefix(2).joined(separator: ".")
    }

    private nonisolated static func looksLikeBundleID(_ text: String) -> Bool {
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count >= 3, parts.allSatisfy({ !$0.isEmpty }) else { return false }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        guard text.unicodeScalars.allSatisfy({ allowed.contains($0) || $0 == "." }) else { return false }
        return ["com", "org", "net", "io", "de", "co", "me", "app", "dev", "tv", "us", "ru", "jp", "uk", "fr", "tr", "ai", "so", "info"]
            .contains(parts[0].lowercased())
    }

    // MARK: Removing

    /// Quits the app if it runs, then moves the ticked files to the Trash.
    func removeSelected() {
        guard let app = selected, !app.isProtected else { return }
        let targets = files.filter(\.selected).map(\.url)
        guard !targets.isEmpty else { return }
        working = true
        Task {
            if let id = app.bundleID {
                for running in NSRunningApplication.runningApplications(withBundleIdentifier: id) { running.terminate() }
                for _ in 0..<20 where !NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty {
                    try? await Task.sleep(for: .milliseconds(150))
                }
            }
            let (moved, failed) = await Self.recycle(targets)
            Self.log.notice("removed \(app.name, privacy: .public): \(moved.count) moved, \(failed.count) failed")
            working = false
            if moved.contains(app.url) || !FileManager.default.fileExists(atPath: app.url.path) {
                apps.removeAll { $0 == app }
                selected = nil
                files = []
            } else {
                files.removeAll { moved.contains($0.url) }
            }
            message = Self.outcome(moved: moved.count, failed: failed.count)
        }
    }

    func removeSelectedOrphans() {
        let targets = orphans.filter(\.selected).map(\.url)
        guard !targets.isEmpty else { return }
        working = true
        Task {
            let (moved, failed) = await Self.recycle(targets)
            working = false
            orphans.removeAll { moved.contains($0.url) }
            message = Self.outcome(moved: moved.count, failed: failed.count)
        }
    }

    private static func outcome(moved: Int, failed: Int) -> String {
        var text = moved > 0 ? "\(moved) öge Çöp Kutusu'na taşındı." : ""
        if failed > 0 { text += (text.isEmpty ? "" : " ") + "\(failed) öge taşınamadı (izin gerekebilir)." }
        return text.isEmpty ? "Hiçbir şey taşınmadı." : text
    }

    /// NSWorkspace first; whatever it can't move (root-owned files) goes through Finder, which asks
    /// for the administrator password itself.
    private static func recycle(_ urls: [URL]) async -> (moved: [URL], failed: [URL]) {
        var moved: [URL] = []
        var failed: [URL] = []
        for url in urls {
            let ok = await withCheckedContinuation { (done: CheckedContinuation<Bool, Never>) in
                NSWorkspace.shared.recycle([url]) { result, error in done.resume(returning: error == nil && !result.isEmpty) }
            }
            if ok { moved.append(url) } else { failed.append(url) }
        }
        if !failed.isEmpty {
            let list = failed.map { "POSIX file \"\($0.path.replacingOccurrences(of: "\"", with: "\\\""))\"" }.joined(separator: ", ")
            var error: NSDictionary?
            NSAppleScript(source: "tell application \"Finder\" to delete {\(list)}")?.executeAndReturnError(&error)
            let stillThere = failed.filter { FileManager.default.fileExists(atPath: $0.path) }
            moved += failed.filter { !stillThere.contains($0) }
            failed = stillThere
        }
        return (moved, failed)
    }
}
