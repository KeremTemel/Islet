import AppKit
import Observation
import SwiftUI

enum MediaSource: String, Sendable {
    case music, spotify, browser, system

    var bundleID: String? {
        switch self {
        case .music: "com.apple.Music"
        case .spotify: "com.spotify.client"
        case .browser, .system: nil
        }
    }

    var displayName: String {
        switch self {
        case .music: "Music"
        case .spotify: "Spotify"
        case .browser: "Tarayıcı"
        case .system: "Sistem"
        }
    }
}

struct NowPlaying: Equatable, Sendable {
    var title: String
    var artist: String
    var album: String
    var duration: Double
    var elapsed: Double
    var elapsedAt: Date
    var isPlaying: Bool
    var source: MediaSource
    var trackID: String
    var artworkURL: String?
    /// The app actually playing (e.g. the browser for YouTube Music).
    var appBundleID: String?
    /// For browser media: the tab's URL, used to send commands back to that tab.
    var pageURL: String?

    var appIdentifier: String? { appBundleID ?? source.bundleID }

    func currentElapsed(at date: Date = Date()) -> Double {
        guard isPlaying else { return min(elapsed, duration > 0 ? duration : elapsed) }
        let value = elapsed + date.timeIntervalSince(elapsedAt)
        return duration > 0 ? min(value, duration) : value
    }

    static func == (a: NowPlaying, b: NowPlaying) -> Bool {
        a.trackID == b.trackID && a.isPlaying == b.isPlaying && a.title == b.title
            && abs(a.currentElapsed() - b.currentElapsed()) < 1.5
    }
}

/// Tracks what is playing in Music / Spotify (AppleScript), browser tabs (YouTube Music, YouTube,
/// Spotify Web… via each browser's AppleScript JavaScript support) or, when allowed, any app (MediaRemote).
@MainActor
@Observable
final class MediaController {
    private(set) var nowPlaying: NowPlaying?
    private(set) var artwork: NSImage?
    private(set) var accentColor: Color = .white
    private(set) var lastPlayingDate: Date = .distantPast
    /// Running browsers that refuse "JavaScript from Apple Events" (shown as a hint in Settings).
    private(set) var browsersBlockingJS: [String] = []

    /// Fired after a new track started and its artwork was loaded (or failed to load).
    @ObservationIgnored var onTrackChange: ((NowPlaying, NSImage?) -> Void)?

    @ObservationIgnored private let settings = AppSettings.shared
    @ObservationIgnored private let worker = AppleScriptWorker()
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var artworkTrackID: String?
    @ObservationIgnored private var pollInFlight = false

    var isPlaying: Bool { nowPlaying?.isPlaying ?? false }

    func start() {
        let center = DistributedNotificationCenter.default()
        for name in ["com.apple.Music.playerInfo", "com.spotify.client.PlaybackStateChanged"] {
            observers.append(center.addObserver(forName: Notification.Name(name), object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.poll() }
            })
        }
        timer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
        poll()
    }

    // MARK: Polling

    @ObservationIgnored private var demoUntil = Date.distantPast

    /// Debug-only: show a fake track for a few seconds (used for UI screenshots).
    func injectDemo(artwork image: NSImage?) {
        demoUntil = Date().addingTimeInterval(15)
        nowPlaying = NowPlaying(
            title: "Gece Yarısı Sürüşü", artist: "Islet Demo Orkestrası", album: "Demo",
            duration: 214, elapsed: 63, elapsedAt: Date(), isPlaying: true, source: .music, trackID: "demo")
        artworkTrackID = "demo"
        artwork = image
        if let image, let color = ColorUtils.vibrantAverage(of: image) { accentColor = Color(nsColor: color) }
    }

    func poll() {
        guard Date() > demoUntil else { return }
        guard settings.nowPlayingEnabled else {
            if nowPlaying != nil { nowPlaying = nil }
            if artwork != nil { artwork = nil }
            return
        }
        guard !pollInFlight else { return }
        pollInFlight = true

        func isRunning(_ id: String) -> Bool {
            !NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty
        }
        let pref = settings.mediaSource
        let checkMusic = (pref == .automatic || pref == .music) && isRunning("com.apple.Music")
        let checkSpotify = (pref == .automatic || pref == .spotify) && isRunning("com.spotify.client")
        let browsers = (pref == .automatic || pref == .browser)
            ? BrowserMedia.supported.filter { isRunning($0.bundleID) } : []

        worker.queue.async { [weak self, worker] in
            var results: [NowPlaying] = []
            var blocked: [String] = []
            if checkSpotify, let np = worker.querySpotify() { results.append(np) }
            if checkMusic, let np = worker.queryMusic() { results.append(np) }
            for browser in browsers {
                guard let output = worker.run(BrowserMedia.probeScript(for: browser))?.stringValue else { continue }
                let parsed = BrowserMedia.parse(output, browser: browser)
                results += parsed.items
                if parsed.blocked { blocked.append(browser.name) }
            }
            Task { @MainActor in
                guard let self else { return }
                if self.browsersBlockingJS != blocked { self.browsersBlockingJS = blocked }
                self.handle(results: results, allowSystem: pref == .automatic)
            }
        }
    }

    private func handle(results: [NowPlaying], allowSystem: Bool) {
        // Prefer whatever is playing; otherwise keep showing the current source (paused).
        if let playing = results.first(where: \.isPlaying) {
            pollInFlight = false
            apply(playing, artworkData: nil)
            return
        }
        let fallback = results.first(where: { $0.source == nowPlaying?.source }) ?? results.first
        guard allowSystem, MediaRemoteBridge.shared.isAvailable else {
            pollInFlight = false
            apply(fallback, artworkData: nil)
            return
        }
        MediaRemoteBridge.shared.fetchInfo { [weak self] info in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.pollInFlight = false
                guard let info, info.rate > 0 || fallback == nil else {
                    self.apply(fallback, artworkData: nil)
                    return
                }
                let np = NowPlaying(
                    title: info.title, artist: info.artist, album: info.album,
                    duration: info.duration, elapsed: info.elapsed, elapsedAt: info.timestamp,
                    isPlaying: info.rate > 0, source: .system, trackID: info.identifier)
                self.apply(np, artworkData: info.artwork)
            }
        }
    }

    private func apply(_ np: NowPlaying?, artworkData: Data?) {
        let previous = nowPlaying
        if np != previous { nowPlaying = np }
        if np?.isPlaying == true && previous?.isPlaying != true { lastPlayingDate = Date() }

        guard let np else {
            // Only write when something changes: every write to an @Observable property
            // invalidates the island view, even if the value is the same.
            if artwork != nil { artwork = nil }
            artworkTrackID = nil
            return
        }
        guard np.trackID != artworkTrackID else { return }
        artworkTrackID = np.trackID
        let isNewTrack = previous?.trackID != np.trackID && previous != nil
        loadArtwork(for: np, data: artworkData) { [weak self] image in
            guard let self, self.artworkTrackID == np.trackID else { return }
            self.artwork = image
            if let image, let color = ColorUtils.vibrantAverage(of: image) {
                self.accentColor = Color(nsColor: color)
            } else {
                self.accentColor = .white
            }
            if isNewTrack && np.isPlaying { self.onTrackChange?(np, image) }
        }
    }

    private func loadArtwork(for np: NowPlaying, data: Data?, completion: @escaping @MainActor (NSImage?) -> Void) {
        if let data, let image = NSImage(data: data) {
            completion(image.resized(maxDimension: 300))
            return
        }
        switch np.source {
        case .music:
            worker.queue.async { [worker] in
                let data = worker.musicArtwork()
                Task { @MainActor in
                    completion(data.flatMap { NSImage(data: $0)?.resized(maxDimension: 300) })
                }
            }
        case .spotify, .browser:
            guard let urlString = np.artworkURL, let url = URL(string: urlString) else { completion(nil); return }
            if url.scheme == "data" {
                completion((try? Data(contentsOf: url)).flatMap { NSImage(data: $0)?.resized(maxDimension: 300) })
                return
            }
            URLSession.shared.dataTask(with: url) { data, _, _ in
                Task { @MainActor in
                    completion(data.flatMap { NSImage(data: $0)?.resized(maxDimension: 300) })
                }
            }.resume()
        case .system:
            completion(nil)
        }
    }

    // MARK: Controls

    func togglePlayPause() {
        guard let np = nowPlaying else { return }
        // Optimistic update so the UI feels instant.
        var updated = np
        updated.elapsed = np.currentElapsed()
        updated.elapsedAt = Date()
        updated.isPlaying.toggle()
        nowPlaying = updated
        send(np, appleScript: "playpause", js: BrowserMedia.toggleJS, remote: .togglePlayPause)
    }

    func next() {
        guard let np = nowPlaying else { return }
        send(np, appleScript: "next track", js: BrowserMedia.nextJS, remote: .nextTrack)
    }

    func previous() {
        guard let np = nowPlaying else { return }
        send(np, appleScript: "previous track", js: BrowserMedia.previousJS, remote: .previousTrack)
    }

    func seek(to seconds: Double) {
        guard var np = nowPlaying else { return }
        np.elapsed = seconds
        np.elapsedAt = Date()
        nowPlaying = np
        switch np.source {
        case .music, .spotify:
            let id = np.source.bundleID!
            worker.queue.async { [worker] in
                worker.run("tell application id \"\(id)\" to set player position to \(seconds)")
            }
            refreshSoon()
        case .browser:
            runInTab(np, js: BrowserMedia.seekJS(seconds))
        case .system:
            MediaRemoteBridge.shared.setElapsed(seconds)
        }
    }

    func openSourceApp() {
        let id = nowPlaying?.appIdentifier ?? settings.preferredPlayerBundleID
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    func open(bundleID: String) {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    private func send(_ np: NowPlaying, appleScript command: String, js: String, remote: MediaRemoteBridge.Command) {
        switch np.source {
        case .music, .spotify:
            let id = np.source.bundleID!
            worker.queue.async { [worker] in
                worker.run("tell application id \"\(id)\" to \(command)")
            }
        case .browser:
            runInTab(np, js: js)
        case .system:
            MediaRemoteBridge.shared.send(remote)
        }
        refreshSoon()
    }

    private func runInTab(_ np: NowPlaying, js: String) {
        guard let id = np.appBundleID, let browser = BrowserMedia.browser(for: id), let page = np.pageURL else { return }
        worker.queue.async { [worker] in
            worker.run(BrowserMedia.commandScript(for: browser, pageURL: page, js: js))
        }
        refreshSoon()
    }

    /// Debug report of what Islet currently sees, plus a fresh probe of each player's AppleScript.
    func diagnose(completion: @escaping @MainActor (String) -> Void) {
        let header = [
            "nowPlaying: \(nowPlaying.map { "\($0.title) – \($0.artist) [\($0.source)] playing=\($0.isPlaying)" } ?? "nil")",
            "artwork: \(artwork == nil ? "nil" : "yes")",
            "mediaRemote: \(MediaRemoteBridge.shared.isAvailable)",
            "browsersBlockingJS: \(browsersBlockingJS)",
        ]
        let browsers = BrowserMedia.supported.filter {
            !NSRunningApplication.runningApplications(withBundleIdentifier: $0.bundleID).isEmpty
        }
        worker.queue.async { [worker] in
            var lines = header
            for (name, id) in [("spotify", "com.spotify.client"), ("music", "com.apple.Music")] {
                let result = worker.run("tell application id \"\(id)\" to get player state as string")
                lines.append("\(name): \(result?.stringValue ?? "error \(worker.lastErrorNumber)")")
            }
            for browser in browsers {
                let output = worker.run(BrowserMedia.probeScript(for: browser))?.stringValue
                lines.append("\(browser.name): \(output.map { String($0.prefix(400)) } ?? "error \(worker.lastErrorNumber)")")
            }
            let report = lines.joined(separator: "\n")
            Task { @MainActor in completion(report) }
        }
    }

    private func refreshSoon() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            MainActor.assumeIsolated { self?.poll() }
        }
    }
}

private extension AppSettings {
    var preferredPlayerBundleID: String {
        mediaSource == .spotify ? "com.spotify.client" : "com.apple.Music"
    }
}

// MARK: - AppleScript worker

/// Runs AppleScript on a private serial queue (NSAppleScript is not thread-safe).
final class AppleScriptWorker: @unchecked Sendable {
    let queue = DispatchQueue(label: "app.islet.applescript", qos: .userInitiated)
    private var cache: [String: NSAppleScript] = [:]

    private static let musicScript = """
    tell application id "com.apple.Music"
        set pstate to player state as string
        if pstate is "stopped" then return {"stopped"}
        set t to current track
        return {pstate, name of t, artist of t, album of t, duration of t, player position, (persistent ID of t) as string}
    end tell
    """

    private static let spotifyScript = """
    tell application id "com.spotify.client"
        set pstate to player state as string
        if pstate is "stopped" then return {"stopped"}
        set t to current track
        return {pstate, name of t, artist of t, album of t, (duration of t) / 1000, player position, id of t, artwork url of t}
    end tell
    """

    @discardableResult
    func run(_ source: String) -> NSAppleEventDescriptor? {
        dispatchPrecondition(condition: .onQueue(queue))
        let script: NSAppleScript
        if let cached = cache[source] {
            script = cached
        } else {
            // A hung player app would otherwise block this queue for the default 2 minutes.
            let wrapped = "with timeout of 3 seconds\n\(source)\nend timeout"
            guard let created = NSAppleScript(source: wrapped) else { return nil }
            var compileError: NSDictionary?
            guard created.compileAndReturnError(&compileError) else { return nil }
            if cache.count > 32 { cache.removeAll() }
            cache[source] = created
            script = created
        }
        var error: NSDictionary?
        let result = script.executeAndReturnError(&error)
        lastErrorNumber = (error?[NSAppleScript.errorNumber] as? Int) ?? 0
        return error == nil ? result : nil
    }

    /// AppleScript error number of the last `run` (0 = success; -1743 = Automation not allowed).
    private(set) var lastErrorNumber = 0

    func queryMusic() -> NowPlaying? {
        guard let d = run(Self.musicScript), d.numberOfItems >= 7 else { return nil }
        return NowPlaying(
            title: d.atIndex(2)?.stringValue ?? "",
            artist: d.atIndex(3)?.stringValue ?? "",
            album: d.atIndex(4)?.stringValue ?? "",
            duration: d.atIndex(5)?.doubleValue ?? 0,
            elapsed: d.atIndex(6)?.doubleValue ?? 0,
            elapsedAt: Date(),
            isPlaying: d.atIndex(1)?.stringValue == "playing",
            source: .music,
            trackID: d.atIndex(7)?.stringValue ?? UUID().uuidString)
    }

    func querySpotify() -> NowPlaying? {
        guard let d = run(Self.spotifyScript), d.numberOfItems >= 8 else { return nil }
        return NowPlaying(
            title: d.atIndex(2)?.stringValue ?? "",
            artist: d.atIndex(3)?.stringValue ?? "",
            album: d.atIndex(4)?.stringValue ?? "",
            duration: d.atIndex(5)?.doubleValue ?? 0,
            elapsed: d.atIndex(6)?.doubleValue ?? 0,
            elapsedAt: Date(),
            isPlaying: d.atIndex(1)?.stringValue == "playing",
            source: .spotify,
            trackID: d.atIndex(7)?.stringValue ?? UUID().uuidString,
            artworkURL: d.atIndex(8)?.stringValue)
    }

    func musicArtwork() -> Data? {
        if let d = run("tell application id \"com.apple.Music\" to get raw data of artwork 1 of current track") {
            let data = d.data
            if !data.isEmpty { return data }
        }
        if let d = run("tell application id \"com.apple.Music\" to get data of artwork 1 of current track") {
            let data = d.data
            if !data.isEmpty { return data }
        }
        return nil
    }
}
