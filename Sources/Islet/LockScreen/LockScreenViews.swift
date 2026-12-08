import CoreImage
import AppKit
import AVFoundation
import SwiftUI

/// Full-screen lock layer: live wallpaper (video or animated gradient) plus a large clock.
struct LockSceneView: View {
    let background: LockBackground
    let settings: AppSettings
    let showsClock: Bool
    var onTap: (() -> Void)?

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .top) {
                backgroundView
                    .mask(loginAreaMask(height: geo.size.height))
                if showsClock {
                    LockClockView()
                        .padding(.top, max(60, geo.size.height * 0.08))
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .contentShape(Rectangle())
            .onTapGesture { onTap?() }
        }
        .ignoresSafeArea()
        .environment(\.colorScheme, .dark)
    }

    @ViewBuilder
    private var backgroundView: some View {
        switch background {
        case .video(let player): PlayerLayerView(player: player)
        case .gradient(let style): GradientWallpaperView(style: style, isPaused: false)
        }
    }

    /// Fades the wallpaper out at the bottom so the macOS login area (avatar, password) stays visible.
    private func loginAreaMask(height: CGFloat) -> LinearGradient {
        guard settings.lockKeepLoginArea, height > 0 else {
            return LinearGradient(colors: [.black], startPoint: .top, endPoint: .bottom)
        }
        let fadeStart = max(0, 1 - 300 / height)
        let fadeEnd = max(fadeStart, 1 - 150 / height)
        return LinearGradient(stops: [
            .init(color: .black, location: 0),
            .init(color: .black, location: fadeStart),
            .init(color: .clear, location: fadeEnd),
        ], startPoint: .top, endPoint: .bottom)
    }
}

struct LockClockView: View {
    var body: some View {
        TimelineView(.everyMinute) { context in
            VStack(spacing: 0) {
                Text(context.date.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(Locale(identifier: "tr_TR"))))
                    .font(.system(size: 22, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.85))
                Text(context.date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).locale(Locale(identifier: "tr_TR"))))
                    .font(.system(size: 112, weight: .bold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.92))
                    .monospacedDigit()
            }
            .shadow(color: .black.opacity(0.35), radius: 18, y: 4)
        }
    }
}

/// Large now-playing card for the lock screen.
struct LockMusicWidget: View {
    let media: MediaController
    let settings: AppSettings
    let volume: VolumeService

    @State private var volumeLevel: Double = 0.5

    var body: some View {
        ZStack {
            if let np = media.nowPlaying {
                card(np)
                    .transition(.scale(scale: 0.9).combined(with: .opacity))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(.spring(response: 0.45, dampingFraction: 0.8), value: media.nowPlaying?.trackID)
        .environment(\.colorScheme, .dark)
        .onAppear { volumeLevel = Double(volume.volume ?? 0.5) }
    }

    private func card(_ np: NowPlaying) -> some View {
        let tint = settings.useArtworkColor ? media.accentColor : .white
        return VStack(spacing: 14) {
            ArtworkView(image: media.artwork, size: 230, cornerRadius: 22)
                .shadow(color: .black.opacity(0.45), radius: 22, y: 10)
                .scaleEffect(np.isPlaying ? 1 : 0.9)
                .animation(.spring(response: 0.45, dampingFraction: 0.7), value: np.isPlaying)

            VStack(spacing: 3) {
                Text(np.title.isEmpty ? "Başlıksız" : np.title)
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(np.artist.isEmpty ? np.album : np.artist)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.white.opacity(0.7))
                    .lineLimit(1)
            }
            .padding(.horizontal, 8)

            TimelineView(.periodic(from: .now, by: 1)) { context in
                ProgressScrubber(elapsed: np.currentElapsed(at: context.date), duration: np.duration, tint: tint) {
                    media.seek(to: $0)
                }
            }
            .padding(.horizontal, 4)

            HStack(spacing: 34) {
                lockButton("backward.fill", size: 22) { media.previous() }
                lockButton(np.isPlaying ? "pause.fill" : "play.fill", size: 32) { media.togglePlayPause() }
                lockButton("forward.fill", size: 22) { media.next() }
            }

            if settings.lockShowVolume, volume.canSetVolume {
                HStack(spacing: 8) {
                    Image(systemName: "speaker.fill").font(.system(size: 10))
                    Slider(value: $volumeLevel, in: 0...1) { editing in
                        if !editing { volume.setVolume(Float(volumeLevel)) }
                    }
                    .controlSize(.mini)
                    .tint(.white)
                    .onChange(of: volumeLevel) { _, v in volume.setVolume(Float(v)) }
                    Image(systemName: "speaker.wave.3.fill").font(.system(size: 10))
                }
                .foregroundStyle(.white.opacity(0.7))
                .padding(.horizontal, 6)
            }
        }
        .padding(22)
        .frame(width: 320)
        .background { cardBackground }
        .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
        .overlay {
            if settings.lockMusicStyle != .clear {
                RoundedRectangle(cornerRadius: 30, style: .continuous).stroke(.white.opacity(0.12), lineWidth: 1)
            }
        }
        .shadow(color: .black.opacity(settings.lockMusicStyle == .clear ? 0 : 0.35), radius: 24, y: 12)
    }

    @ViewBuilder
    private var cardBackground: some View {
        switch settings.lockMusicStyle {
        case .glass:
            ZStack {
                Color.black
                if let art = media.artwork, let blurred = ArtworkBlur.image(for: art) {
                    Image(nsImage: blurred)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fill)
                        .scaleEffect(1.35)
                }
                Color.black.opacity(0.3)
            }
        case .dark:
            Color.black.opacity(0.62)
        case .clear:
            Color.clear
        }
    }

    private func lockButton(_ symbol: String, size: CGFloat, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(.white)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: size + 22, height: size + 16)
                .contentShape(Rectangle())
                .shadow(color: .black.opacity(0.3), radius: 6)
        }
        .buttonStyle(PressableButtonStyle())
    }
}

/// A soft, saturated, pre-blurred copy of the artwork (blurred once on the CPU instead of every
/// frame on the GPU, and it also shows up in window snapshots).
@MainActor
enum ArtworkBlur {
    private static var cache: (source: NSImage, blurred: NSImage)?
    private static let context = CIContext(options: [.cacheIntermediates: false])

    static func image(for art: NSImage) -> NSImage? {
        if let cache, cache.source === art { return cache.blurred }
        guard let cg = art.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let input = CIImage(cgImage: cg)
        let scale = 120 / max(input.extent.width, input.extent.height)
        let small = input.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let blurred = small.clampedToExtent()
            .applyingGaussianBlur(sigma: 11)
            .applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 1.35, kCIInputBrightnessKey: -0.04])
            .cropped(to: small.extent)
        guard let output = context.createCGImage(blurred, from: small.extent) else { return nil }
        let image = NSImage(cgImage: output, size: NSSize(width: output.width, height: output.height))
        cache = (art, image)
        return image
    }
}
