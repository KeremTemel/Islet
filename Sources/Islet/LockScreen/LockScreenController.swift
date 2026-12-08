import AppKit
import AVFoundation
import Observation
import SwiftUI

/// What the lock screen scene draws behind its clock (provided by the wallpaper controller).
enum LockBackground {
    case video(AVPlayer)
    case gradient(WallpaperSource)
}

/// Shows Islet's lock-screen layer: a now-playing widget and, if enabled, the live wallpaper
/// with a large clock — drawn above the macOS lock screen via `LockScreenSpace`.
@MainActor
final class LockScreenController {
    private let model: AppModel
    private let volume: VolumeService
    var background: () -> LockBackground? = { nil }

    private var sceneWindows: [LockScreenPanel] = []
    private var musicWindow: LockScreenPanel?
    private var observers: [NSObjectProtocol] = []
    private var previewWork: DispatchWorkItem?
    private(set) var isLocked = false
    private(set) var isPreviewing = false

    private var settings: AppSettings { model.settings }
    private static let musicSize = CGSize(width: 360, height: 470)

    init(model: AppModel, volume: VolumeService) {
        self.model = model
        self.volume = volume
    }

    func start() {
        let center = DistributedNotificationCenter.default()
        observers.append(center.addObserver(forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.setLocked(true) }
        })
        observers.append(center.addObserver(forName: .init("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.setLocked(false) }
        })
        observeMedia()
        // Launched (or relaunched) while the screen is already locked.
        if SessionState.isScreenLocked { setLocked(true) }
    }

    private func setLocked(_ locked: Bool) {
        isLocked = locked
        if locked {
            endPreview()
            present(preview: false)
        } else {
            dismiss()
        }
    }

    /// Shows the lock-screen layer over the normal desktop for a few seconds (click to close).
    func preview(seconds: TimeInterval = 8) {
        guard !isLocked else { return }
        isPreviewing = true
        present(preview: true)
        previewWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.endPreview() }
        }
        previewWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    private func endPreview() {
        guard isPreviewing else { return }
        isPreviewing = false
        previewWork?.cancel()
        dismiss()
    }

    // MARK: Windows

    private func present(preview: Bool) {
        dismiss()
        guard settings.lockScreenEnabled || preview else { return }
        let screens = NSScreen.screens
        guard let primary = screens.first else { return }

        if let background = background() {
            for screen in settings.wallpaperAllScreens ? screens : [primary] {
                let panel = LockScreenPanel(frame: screen.frame, interactive: preview)
                let view = LockSceneView(
                    background: background, settings: settings,
                    showsClock: settings.lockShowClock, onTap: preview ? { [weak self] in self?.endPreview() } : nil)
                let host = NSHostingView(rootView: view)
                host.sizingOptions = []
                panel.contentView = host
                panel.setFrame(screen.frame, display: false)
                place(panel, preview: preview)
                sceneWindows.append(panel)
            }
        }

        if settings.lockMusicEnabled {
            let size = Self.musicSize
            let origin = CGPoint(
                x: primary.frame.midX - size.width / 2,
                y: primary.frame.midY - size.height / 2 - 30 + settings.lockMusicOffset)
            let panel = LockScreenPanel(frame: NSRect(origin: origin, size: size), interactive: true)
            let view = LockMusicWidget(media: model.media, settings: settings, volume: volume)
            panel.contentView = FirstClickHostingView(rootView: view)
            place(panel, preview: preview)
            musicWindow = panel
            updateMusicInteractivity()
        }
    }

    private func place(_ panel: LockScreenPanel, preview: Bool) {
        if preview {
            // Not locked: show it above everything as a normal overlay instead of using the lock space.
            panel.level = .screenSaver
        } else {
            LockScreenSpace.shared.attach(panel)
        }
        panel.orderFrontRegardless()
        panel.fadeIn(duration: 0.35)
    }

    private func dismiss() {
        for panel in sceneWindows + [musicWindow].compactMap({ $0 }) {
            LockScreenSpace.shared.detach(panel)
            panel.orderOut(nil)
            panel.contentView = nil
        }
        sceneWindows.removeAll()
        musicWindow = nil
    }

    /// The music window only takes clicks while it actually shows a player.
    private func updateMusicInteractivity() {
        musicWindow?.ignoresMouseEvents = model.media.nowPlaying == nil
    }

    private func observeMedia() {
        withObservationTracking {
            _ = model.media.nowPlaying?.trackID
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.updateMusicInteractivity()
                self?.observeMedia()
            }
        }
    }

    // MARK: Debug

    func snapshotPNG() -> Data? {
        guard let view = (musicWindow?.contentView ?? sceneWindows.first?.contentView) else { return nil }
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
        view.cacheDisplay(in: view.bounds, to: rep)
        return rep.representation(using: .png, properties: [:])
    }
}
