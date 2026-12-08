import SwiftUI

/// Album art on the left ear, live-looking waveform on the right.
struct CompactMusicView: View {
    let media: MediaController
    let settings: AppSettings
    let ear: CGFloat
    let notchWidth: CGFloat
    let height: CGFloat

    var body: some View {
        let tint = settings.useArtworkColor ? media.accentColor : .white
        HStack(spacing: 0) {
            HStack {
                ArtworkView(image: media.artwork, size: height - 10, cornerRadius: 6)
                    .id(media.nowPlaying?.trackID)
                    .transition(.asymmetric(
                        insertion: .scale(scale: 0.6).combined(with: .opacity),
                        removal: .opacity))
                Spacer(minLength: 0)
            }
            .padding(.leading, 6)
            .frame(width: ear)

            Color.clear.frame(width: notchWidth)

            HStack {
                Spacer(minLength: 0)
                if settings.showWaveform {
                    WaveformView(isPlaying: media.isPlaying, color: tint, barCount: 4, maxHeight: height * 0.42)
                } else {
                    Image(systemName: media.isPlaying ? "play.fill" : "pause.fill")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(tint)
                }
            }
            .padding(.trailing, 10)
            .frame(width: ear)
        }
        .frame(height: height)
        .animation(.spring(response: 0.4, dampingFraction: 0.75), value: media.nowPlaying?.trackID)
    }
}

struct CompactTimerView: View {
    let timer: TimerService
    let ear: CGFloat
    let notchWidth: CGFloat
    let height: CGFloat

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            let remaining = timer.remaining(at: context.date)
            HStack(spacing: 0) {
                HStack(spacing: 6) {
                    ZStack {
                        Circle().stroke(Color.isletOrange.opacity(0.25), lineWidth: 2.5)
                        Circle()
                            .trim(from: 0, to: 1 - timer.progress(at: context.date))
                            .stroke(Color.isletOrange, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                    }
                    .frame(width: height * 0.48, height: height * 0.48)
                    Spacer(minLength: 0)
                }
                .padding(.leading, 8)
                .frame(width: ear)

                Color.clear.frame(width: notchWidth)

                HStack {
                    Spacer(minLength: 0)
                    Text(formatTime(remaining))
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(timer.isRunning ? Color.isletOrange : Color.notchSecondary)
                }
                .padding(.trailing, 10)
                .frame(width: ear)
            }
            .frame(height: height)
        }
    }
}

/// Replacement for the system volume / brightness overlay.
struct HUDView: View {
    let kind: HUDKind
    let settings: AppSettings
    let media: MediaController
    let ear: CGFloat
    let notchWidth: CGFloat
    let height: CGFloat

    private var level: Float {
        switch kind {
        case let .volume(level, muted): muted ? 0 : level
        case let .brightness(level): level
        }
    }

    private var symbol: String {
        switch kind {
        case let .volume(level, muted):
            if muted || level <= 0.001 { return "speaker.slash.fill" }
            if level < 0.34 { return "speaker.wave.1.fill" }
            if level < 0.67 { return "speaker.wave.2.fill" }
            return "speaker.wave.3.fill"
        case let .brightness(level):
            return level < 0.5 ? "sun.min.fill" : "sun.max.fill"
        }
    }

    private var tint: Color {
        switch settings.hudStyle {
        case .white: .white
        case .accent: .accentColor
        case .artwork: media.artwork == nil ? .white : media.accentColor
        }
    }

    var body: some View {
        HStack(spacing: 0) {
            HStack {
                Image(systemName: symbol)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 24)
                Spacer(minLength: 0)
            }
            .padding(.leading, 10)
            .frame(width: ear)

            Color.clear.frame(width: notchWidth)

            HStack(spacing: 8) {
                Spacer(minLength: 0)
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.18))
                        Capsule()
                            .fill(tint)
                            .frame(width: max(0, geo.size.width * CGFloat(level)))
                            .shadow(color: tint.opacity(0.5), radius: 4)
                    }
                }
                .frame(width: 52, height: 6)
                if settings.hudShowPercentage {
                    Text("\(Int((level * 100).rounded()))")
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .frame(width: 24, alignment: .trailing)
                        .contentTransition(.numericText())
                }
            }
            .padding(.trailing, 12)
            .frame(width: ear)
        }
        .frame(height: height)
        .animation(.spring(response: 0.25, dampingFraction: 0.8), value: level)
    }
}
