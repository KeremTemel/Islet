import Foundation

/// Thin, optional bridge to Apple's private MediaRemote framework.
/// Since macOS 15.4 reading now-playing info is restricted for most third-party apps, so every
/// call here is best-effort: if a symbol is missing or returns nothing, callers fall back to
/// AppleScript-based sources (Music / Spotify).
final class MediaRemoteBridge: @unchecked Sendable {
    static let shared = MediaRemoteBridge()

    enum Command: Int32 {
        case play = 0, pause = 1, togglePlayPause = 2, nextTrack = 4, previousTrack = 5
    }

    struct Info: Sendable {
        var title: String
        var artist: String
        var album: String
        var duration: Double
        var elapsed: Double
        var timestamp: Date
        var rate: Double
        var artwork: Data?
        var identifier: String
    }

    private typealias GetInfoFn = @convention(c) (DispatchQueue, @escaping @convention(block) (CFDictionary?) -> Void) -> Void
    private typealias SendCommandFn = @convention(c) (Int32, CFDictionary?) -> Bool
    private typealias SetElapsedFn = @convention(c) (Double) -> Void

    private let getInfoFn: GetInfoFn?
    private let sendCommandFn: SendCommandFn?
    private let setElapsedFn: SetElapsedFn?

    var isAvailable: Bool { getInfoFn != nil }

    private init() {
        let path = "/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote"
        guard let handle = dlopen(path, RTLD_NOW) else {
            getInfoFn = nil; sendCommandFn = nil; setElapsedFn = nil
            return
        }
        getInfoFn = dlsym(handle, "MRMediaRemoteGetNowPlayingInfo").map { unsafeBitCast($0, to: GetInfoFn.self) }
        sendCommandFn = dlsym(handle, "MRMediaRemoteSendCommand").map { unsafeBitCast($0, to: SendCommandFn.self) }
        setElapsedFn = dlsym(handle, "MRMediaRemoteSetElapsedTime").map { unsafeBitCast($0, to: SetElapsedFn.self) }
    }

    /// Calls back exactly once (on the main queue) with the info, or nil after a short timeout.
    func fetchInfo(_ completion: @escaping @Sendable (Info?) -> Void) {
        guard let getInfoFn else { completion(nil); return }
        let once = OnceFlag()
        let finish: @Sendable (Info?) -> Void = { info in
            if once.claim() { DispatchQueue.main.async { completion(info) } }
        }
        getInfoFn(DispatchQueue.global(qos: .utility)) { dict in
            guard let dict = dict as? [String: Any],
                  let title = dict["kMRMediaRemoteNowPlayingInfoTitle"] as? String, !title.isEmpty else {
                finish(nil)
                return
            }
            let info = Info(
                title: title,
                artist: dict["kMRMediaRemoteNowPlayingInfoArtist"] as? String ?? "",
                album: dict["kMRMediaRemoteNowPlayingInfoAlbum"] as? String ?? "",
                duration: dict["kMRMediaRemoteNowPlayingInfoDuration"] as? Double ?? 0,
                elapsed: dict["kMRMediaRemoteNowPlayingInfoElapsedTime"] as? Double ?? 0,
                timestamp: dict["kMRMediaRemoteNowPlayingInfoTimestamp"] as? Date ?? Date(),
                rate: dict["kMRMediaRemoteNowPlayingInfoPlaybackRate"] as? Double ?? 0,
                artwork: dict["kMRMediaRemoteNowPlayingInfoArtworkData"] as? Data,
                identifier: (dict["kMRMediaRemoteNowPlayingInfoContentItemIdentifier"] as? String)
                    ?? (dict["kMRMediaRemoteNowPlayingInfoUniqueIdentifier"].map { "\($0)" })
                    ?? title
            )
            finish(info)
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + 1.0) { finish(nil) }
    }

    @discardableResult
    func send(_ command: Command) -> Bool {
        sendCommandFn?(command.rawValue, nil) ?? false
    }

    func setElapsed(_ seconds: Double) {
        setElapsedFn?(seconds)
    }
}

/// Thread-safe "first caller wins" flag.
private final class OnceFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var claimed = false

    func claim() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if claimed { return false }
        claimed = true
        return true
    }
}
