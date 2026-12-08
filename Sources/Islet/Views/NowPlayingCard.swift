import AppKit
import SwiftUI

struct NowPlayingCard: View {
    let media: MediaController
    let settings: AppSettings
    var large = false
    var lyrics: LyricsService?
    var outputs: AudioOutputs?

    var body: some View {
        if let np = media.nowPlaying {
            player(np)
        } else {
            emptyState
        }
    }

    private func player(_ np: NowPlaying) -> some View {
        let tint = settings.useArtworkColor ? media.accentColor : .white
        let artSize: CGFloat = large ? 112 : 96
        return HStack(spacing: 14) {
            ZStack(alignment: .bottomTrailing) {
                ArtworkView(image: media.artwork, size: artSize, cornerRadius: 14)
                    .shadow(color: tint.opacity(media.artwork == nil ? 0 : 0.35), radius: 14, y: 4)
                    .scaleEffect(np.isPlaying ? 1 : 0.92)
                    .animation(.spring(response: 0.4, dampingFraction: 0.7), value: np.isPlaying)
                    .onTapGesture { media.openSourceApp() }
                if let icon = appIcon(for: np) {
                    Image(nsImage: icon)
                        .resizable()
                        .frame(width: 24, height: 24)
                        .shadow(radius: 2)
                        .offset(x: 6, y: 6)
                }
            }

            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(np.title.isEmpty ? "Başlıksız" : np.title)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Text(np.artist.isEmpty ? np.album : np.artist)
                            .font(.system(size: 13))
                            .foregroundStyle(Color.notchSecondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    if settings.showWaveform {
                        WaveformView(isPlaying: np.isPlaying, color: tint, barCount: 5, maxHeight: 16)
                            .padding(.top, 3)
                    }
                    if let lyrics, settings.lyricsEnabled {
                        Button {
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { lyrics.isShown.toggle() }
                            if lyrics.isShown { lyrics.load(for: np) }
                        } label: {
                            Image(systemName: lyrics.isShown ? "quote.bubble.fill" : "quote.bubble")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(lyrics.isShown ? tint : .white.opacity(0.7))
                                .frame(width: 22, height: 22)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(lyrics.isShown ? "Sözleri gizle" : "Şarkı sözleri")
                    }
                }

                Spacer(minLength: 6)

                if let lyrics, lyrics.isShown, settings.lyricsEnabled {
                    LyricsLinesView(lyrics: lyrics, np: np, tint: tint)
                        .frame(height: 38, alignment: .top)
                        .onChange(of: np.trackID) { _, _ in lyrics.load(for: np) }
                        .onAppear { lyrics.load(for: np) }
                } else {
                    TimelineView(.periodic(from: .now, by: 0.5)) { context in
                        ProgressScrubber(
                            elapsed: np.currentElapsed(at: context.date),
                            duration: np.duration,
                            tint: tint
                        ) { media.seek(to: $0) }
                    }
                }

                Spacer(minLength: 6)

                HStack(spacing: 26) {
                    Spacer(minLength: 0)
                    controlButton("backward.fill", size: 18) { media.previous() }
                    controlButton(np.isPlaying ? "pause.fill" : "play.fill", size: 26) { media.togglePlayPause() }
                    controlButton("forward.fill", size: 18) { media.next() }
                    Spacer(minLength: 0)
                }
                .overlay(alignment: .trailing) {
                    if let outputs, settings.showOutputPicker {
                        OutputPickerButton(outputs: outputs)
                    }
                }
            }
            .frame(height: artSize + 6)
        }
        .padding(.top, 2)
    }

    private func controlButton(_ symbol: String, size: CGFloat, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(.white)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: size + 16, height: size + 10)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableButtonStyle())
    }

    private var emptyState: some View {
        HStack(spacing: 14) {
            ArtworkView(image: nil, size: large ? 112 : 96, cornerRadius: 14)
            VStack(alignment: .leading, spacing: 8) {
                Text("Şu an çalan bir şey yok")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                Text("Music, Spotify ya da tarayıcıda (YouTube Music vb.) bir şey çal, burada görünsün.")
                    .font(.system(size: 12))
                    .foregroundStyle(Color.notchSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    CapsuleButton(title: "Music", symbol: "music.note") { media.open(bundleID: "com.apple.Music") }
                    if NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.spotify.client") != nil {
                        CapsuleButton(title: "Spotify", symbol: "dot.radiowaves.left.and.right") {
                            media.open(bundleID: "com.spotify.client")
                        }
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.top, 2)
    }

    private func appIcon(for np: NowPlaying) -> NSImage? {
        guard let id = np.appIdentifier,
              let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return nil }
        return NSWorkspace.shared.icon(forFile: url.path)
    }
}

struct ProgressScrubber: View {
    let elapsed: Double
    let duration: Double
    let tint: Color
    var onSeek: (Double) -> Void

    @State private var dragFraction: Double?
    @State private var hovering = false

    var body: some View {
        let fraction = dragFraction ?? (duration > 0 ? min(1, max(0, elapsed / duration)) : 0)
        VStack(spacing: 4) {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.15))
                    Capsule()
                        .fill(tint)
                        .frame(width: geo.size.width * fraction)
                }
                .frame(height: hovering || dragFraction != nil ? 7 : 5)
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            guard duration > 0 else { return }
                            dragFraction = min(1, max(0, value.location.x / geo.size.width))
                        }
                        .onEnded { _ in
                            if let f = dragFraction, duration > 0 { onSeek(f * duration) }
                            dragFraction = nil
                        })
            }
            .frame(height: 12)
            .onHover { hovering = $0 }
            .animation(.easeOut(duration: 0.15), value: hovering)

            HStack {
                Text(formatTime(dragFraction.map { $0 * duration } ?? elapsed))
                Spacer()
                Text(duration > 0 ? "-" + formatTime(max(0, duration - (dragFraction.map { $0 * duration } ?? elapsed))) : "CANLI")
            }
            .font(.system(size: 10, weight: .medium, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(Color.notchSecondary)
        }
    }
}
