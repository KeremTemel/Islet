import AppKit
import AVFoundation
import Observation
import SwiftUI
import UniformTypeIdentifiers

/// Live desktop wallpaper: a looping video (with optional sound) or an animated gradient, drawn
/// in borderless windows at desktop level on each screen — above the system picture, below icons.
@MainActor
final class WallpaperController {
    private let model: AppModel
    private var settings: AppSettings { model.settings }
    /// The user's own pictures and videos.
    let library = WallpaperLibrary()

    private var windows: [NSWindow] = []
    private(set) var player: AVQueuePlayer?
    private var looper: AVPlayerLooper?
    private var loadedVideoPath: String?
    private let playback = WallpaperPlayback()
    private var observers: [NSObjectProtocol] = []
    private var screensAsleep = false
    private var isLocked = false

    init(model: AppModel) {
        self.model = model
    }

    func start() {
        let nc = NotificationCenter.default
        observers.append(nc.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.rebuild() }
        })
        observers.append(nc.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: nil, queue: .main) { [weak self] note in
            MainActor.assumeIsolated {
                guard let self, let window = note.object as? NSWindow, self.windows.contains(window) else { return }
                self.updatePlayback()
            }
        })
        let ws = NSWorkspace.shared.notificationCenter
        observers.append(ws.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.screensAsleep = true; self?.updatePlayback() }
        })
        observers.append(ws.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.screensAsleep = false; self?.updatePlayback() }
        })
        // macOS keeps a picture per Space and `setDesktopImageURL` only changes the one in front, so a still
        // is carried over to each Space the first time it is shown.
        observers.append(ws.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.carryStillToThisSpace() }
        })
        carryStillToThisSpace()
        isLocked = SessionState.isScreenLocked
        rebuild()
        observeSettings()
    }

    // MARK: Lock screen

    /// What the lock screen should show, if the live wallpaper should continue there.
    var lockBackground: LockBackground? {
        guard settings.wallpaperEnabled, settings.wallpaperOnLockScreen else { return nil }
        if settings.wallpaperSource == .video {
            guard let player else { return nil }
            return .video(player)
        }
        return .gradient(settings.wallpaperSource)
    }

    func setLocked(_ locked: Bool) {
        isLocked = locked
        updatePlayback()
    }

    // MARK: Building

    func rebuild() {
        tearDownWindows()
        guard settings.wallpaperEnabled else {
            unloadVideo()
            return
        }
        if settings.wallpaperSource == .video {
            loadVideoIfNeeded()
            guard player != nil else { return }
        } else {
            unloadVideo()
        }

        let screens = settings.wallpaperAllScreens ? NSScreen.screens : Array(NSScreen.screens.prefix(1))
        for screen in screens {
            let window = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)))
            window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
            window.ignoresMouseEvents = true
            window.isOpaque = true
            window.backgroundColor = .black
            window.hasShadow = false
            window.isReleasedWhenClosed = false
            window.animationBehavior = .none
            if let player {
                window.contentView = PlayerHostView(player: player)
            } else {
                let host = NSHostingView(rootView: DesktopGradientView(style: settings.wallpaperSource, playback: playback))
                host.sizingOptions = []
                window.contentView = host
            }
            window.setFrame(screen.frame, display: false)
            window.orderFront(nil)
            window.fadeIn(duration: 0.6)
            windows.append(window)
        }
        updateAudio()
        updatePlayback()
    }

    private func tearDownWindows() {
        for window in windows {
            window.orderOut(nil)
            window.contentView = nil
        }
        windows.removeAll()
    }

    private func loadVideoIfNeeded() {
        let path = settings.wallpaperVideoPath
        guard !path.isEmpty, FileManager.default.fileExists(atPath: path) else {
            unloadVideo()
            return
        }
        guard path != loadedVideoPath || player == nil else { return }
        unloadVideo()
        let item = AVPlayerItem(asset: AVURLAsset(url: URL(fileURLWithPath: path)))
        let queue = AVQueuePlayer()
        queue.preventsDisplaySleepDuringVideoPlayback = false
        queue.allowsExternalPlayback = false
        looper = AVPlayerLooper(player: queue, templateItem: item)
        player = queue
        loadedVideoPath = path
    }

    private func unloadVideo() {
        player?.pause()
        looper?.disableLooping()
        looper = nil
        player = nil
        loadedVideoPath = nil
    }

    // MARK: Playback & audio

    private var isOnBattery: Bool {
        model.battery.hasBattery && !model.battery.isPluggedIn
    }

    private func updatePlayback() {
        let visible = windows.contains { $0.occlusionState.contains(.visible) }
        let lockShowing = isLocked && settings.wallpaperOnLockScreen
        let audible = settings.wallpaperSound && player != nil && !isLocked
        let shouldPlay = settings.wallpaperEnabled && !screensAsleep
            && (visible || lockShowing || audible)
            && !(settings.wallpaperPauseOnBattery && isOnBattery)
        if let player {
            if shouldPlay && player.rate == 0 { player.play() }
            if !shouldPlay && player.rate != 0 { player.pause() }
        }
        if playback.isPaused != !shouldPlay { playback.isPaused = !shouldPlay }
        updateAudio()
    }

    private func updateAudio() {
        guard let player else { return }
        let otherMusic = model.media.isPlaying
        let muted = !settings.wallpaperSound || isLocked
        let duck = settings.wallpaperDuckForMusic && otherMusic
        player.isMuted = muted
        player.volume = Float(settings.wallpaperVolume) * (duck ? 0.12 : 1)
    }

    private func observeSettings() {
        withObservationTracking {
            _ = settings.wallpaperEnabled
            _ = settings.wallpaperSource
            _ = settings.wallpaperVideoPath
            _ = settings.wallpaperAllScreens
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.rebuild()
                self?.observeSettings()
            }
        }
        observeLight()
    }

    private func observeLight() {
        withObservationTracking {
            _ = settings.wallpaperSound
            _ = settings.wallpaperVolume
            _ = settings.wallpaperDuckForMusic
            _ = settings.wallpaperPauseOnBattery
            _ = settings.wallpaperOnLockScreen
            _ = model.media.isPlaying
            _ = model.battery.isPluggedIn
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.updatePlayback()
                self?.observeLight()
            }
        }
    }

    // MARK: Choosing

    /// One of Islet's own animations as the live wallpaper.
    func applyAnimated(_ source: WallpaperSource) {
        settings.wallpaperSource = source
        settings.wallpaperEnabled = true
        settings.wallpaperStill = ""
    }

    /// One of the user's videos as the live wallpaper.
    func applyVideo(_ url: URL) {
        settings.wallpaperVideoPath = url.path
        settings.wallpaperSource = .video
        settings.wallpaperEnabled = true
        settings.wallpaperStill = ""
    }

    /// Puts a picture on the macOS desktop of every screen and switches the live wallpaper off, so it shows.
    /// `mark` is what settings highlights (a built-in's id or the file's path).
    @discardableResult
    func applyStill(_ url: URL, mark: String) -> Bool {
        let defaults = UserDefaults.standard
        // What this Space showed before: other Spaces still showing it get the new picture when they come up.
        var replaced = Set(defaults.stringArray(forKey: Self.replacedKey) ?? [])
        if defaults.string(forKey: Self.fileKey) == nil { replaced.removeAll() }
        for screen in NSScreen.screens {
            if let old = NSWorkspace.shared.desktopImageURL(for: screen), old.standardizedFileURL != url.standardizedFileURL {
                replaced.insert(old.standardizedFileURL.path)
            }
        }
        var ok = !NSScreen.screens.isEmpty
        for screen in NSScreen.screens where !setPicture(url, on: screen) {
            ok = false
        }
        if ok {
            defaults.set(url.path, forKey: Self.fileKey)
            defaults.set(Array(replaced), forKey: Self.replacedKey)
            settings.wallpaperEnabled = false
            settings.wallpaperStill = mark
        }
        return ok
    }

    private static let fileKey = "wallpaperStillFile"
    private static let replacedKey = "wallpaperStillReplaced"

    private func setPicture(_ url: URL, on screen: NSScreen) -> Bool {
        do {
            try NSWorkspace.shared.setDesktopImageURL(url, for: screen, options: [
                .imageScaling: NSImageScaling.scaleProportionallyUpOrDown.rawValue, .allowClipping: true,
            ])
        } catch {
            return false
        }
        return true
    }

    /// Gives the Space in front the chosen still if it still shows what was there before, one of macOS's own
    /// pictures or an older Islet picture. A photo of the user's own on that Space is left alone.
    private func carryStillToThisSpace() {
        guard !settings.wallpaperEnabled, !settings.wallpaperStill.isEmpty,
              let path = UserDefaults.standard.string(forKey: Self.fileKey),
              FileManager.default.fileExists(atPath: path) else { return }
        let ours = URL(fileURLWithPath: path).standardizedFileURL
        let replaced = Set(UserDefaults.standard.stringArray(forKey: Self.replacedKey) ?? [])
        let isletFolder = WallpaperLibrary.folder.deletingLastPathComponent().standardizedFileURL.path + "/"
        for screen in NSScreen.screens {
            guard let current = NSWorkspace.shared.desktopImageURL(for: screen)?.standardizedFileURL, current != ours else { continue }
            let systemPicture = current.path.hasPrefix("/System/Library/Desktop Pictures/") || current.path.hasPrefix("/Library/Desktop Pictures/")
            if replaced.contains(current.path) || current.path.hasPrefix(isletFolder) || systemPicture {
                _ = setPicture(ours, on: screen)
            }
        }
    }

    /// Renders one of Islet's still pictures at the biggest screen's size (once) and puts it on the desktop.
    @discardableResult
    func applyBuiltIn(_ still: StillWallpaper) -> Bool {
        guard let url = renderBuiltIn(still) else { return false }
        return applyStill(url, mark: still.rawValue)
    }

    func renderBuiltIn(_ still: StillWallpaper) -> URL? {
        let pixels = NSScreen.screens
            .map { CGSize(width: $0.frame.width * $0.backingScaleFactor, height: $0.frame.height * $0.backingScaleFactor) }
            .max { $0.width * $0.height < $1.width * $1.height } ?? CGSize(width: 2880, height: 1800)
        let folder = WallpaperLibrary.builtInFolder
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("\(still.rawValue)-\(Int(pixels.width))x\(Int(pixels.height)).png")
        if FileManager.default.fileExists(atPath: url.path) { return url }
        guard let image = still.render(pixels: pixels),
              let out = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(out, image, nil)
        return CGImageDestinationFinalize(out) ? url : nil
    }

    // MARK: System wallpaper sync

    /// Sets the macOS desktop picture to a still frame of the live wallpaper, so Mission Control,
    /// the login window and the lock screen's edges match it.
    func syncSystemWallpaper() async -> Bool {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Islet", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("wallpaper-\(Int(Date().timeIntervalSince1970)).jpg")
        guard let screen = NSScreen.screens.first else { return false }

        var cgImage: CGImage?
        if settings.wallpaperSource == .video, !settings.wallpaperVideoPath.isEmpty {
            let generator = AVAssetImageGenerator(asset: AVURLAsset(url: URL(fileURLWithPath: settings.wallpaperVideoPath)))
            generator.appliesPreferredTrackTransform = true
            let time = player?.currentTime() ?? .zero
            cgImage = try? await generator.image(at: time).image
        } else {
            let renderer = ImageRenderer(content: GradientWallpaperView(style: settings.wallpaperSource, isPaused: true)
                .frame(width: screen.frame.width, height: screen.frame.height))
            renderer.scale = screen.backingScaleFactor
            cgImage = renderer.cgImage
        }
        guard let cgImage else { return false }
        let rep = NSBitmapImageRep(cgImage: cgImage)
        guard let data = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.9]),
              (try? data.write(to: url)) != nil else { return false }
        for screen in NSScreen.screens {
            try? NSWorkspace.shared.setDesktopImageURL(url, for: screen, options: [:])
        }
        return true
    }
}
