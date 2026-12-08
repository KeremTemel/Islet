import AppKit
import SwiftUI

struct ArtworkView: View {
    var image: NSImage?
    var size: CGFloat
    var cornerRadius: CGFloat
    var placeholderTint: Color = .notchSecondary

    var body: some View {
        ZStack {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .transition(.opacity.combined(with: .scale(scale: 0.85)))
            } else {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(Color.notchFill)
                Image(systemName: "music.note")
                    .font(.system(size: size * 0.42, weight: .semibold))
                    .foregroundStyle(placeholderTint)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .animation(.easeInOut(duration: 0.3), value: image)
    }
}

struct WaveformView: View {
    var isPlaying: Bool
    var color: Color
    var barCount = 4
    var maxHeight: CGFloat = 14

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !isPlaying)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            HStack(alignment: .center, spacing: 2.5) {
                ForEach(0..<barCount, id: \.self) { i in
                    Capsule()
                        .fill(color)
                        .frame(width: 3, height: height(for: i, t: t))
                }
            }
            .frame(height: maxHeight)
        }
    }

    private func height(for i: Int, t: TimeInterval) -> CGFloat {
        guard isPlaying else { return 3 }
        let d = Double(i)
        let a = sin(t * (6.1 + d * 1.9) + d * 1.7)
        let b = sin(t * (3.3 + d * 0.8) + d * 0.6)
        let v = (a * 0.6 + b * 0.4 + 1) / 2 // 0...1
        return 4 + CGFloat(v) * (maxHeight - 4)
    }
}

struct BatteryGlyph: View {
    var level: Int
    var charging: Bool
    var width: CGFloat = 26

    private var fillColor: Color {
        if charging { return .isletGreen }
        if level <= 20 { return .isletRed }
        return .white
    }

    var body: some View {
        let height = width * 0.48
        HStack(spacing: 1.5) {
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: height * 0.3, style: .continuous)
                    .stroke(Color.white.opacity(0.45), lineWidth: 1.2)
                RoundedRectangle(cornerRadius: height * 0.18, style: .continuous)
                    .fill(fillColor)
                    .frame(width: max(2, (width - 4) * CGFloat(min(max(level, 0), 100)) / 100))
                    .padding(2)
                if charging {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: height * 0.72, weight: .bold))
                        .foregroundStyle(.black)
                        .frame(maxWidth: .infinity)
                }
            }
            .frame(width: width, height: height)
            RoundedRectangle(cornerRadius: 1)
                .fill(Color.white.opacity(0.45))
                .frame(width: 1.8, height: height * 0.38)
        }
    }
}

struct IslandIconButton: View {
    var symbol: String
    var size: CGFloat = 15
    var tint: Color = .white
    var isActive = false
    var help: String?
    var action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(isActive ? Color.white : tint.opacity(hovering ? 1 : 0.75))
                .frame(width: size + 14, height: size + 14)
                .background(
                    Circle().fill(Color.white.opacity(isActive ? 0.22 : (hovering ? 0.1 : 0))))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(help ?? "")
    }
}

struct PressableButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.88 : 1)
            .opacity(configuration.isPressed ? 0.7 : 1)
            .animation(.spring(response: 0.2, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

struct CapsuleButton: View {
    var title: String
    var symbol: String?
    var tint: Color = .white
    var filled = false
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let symbol { Image(systemName: symbol) }
                Text(title)
            }
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(filled ? Color.black : tint)
            .padding(.horizontal, 11)
            .padding(.vertical, 6)
            .background(Capsule().fill(filled ? tint : Color.white.opacity(0.1)))
        }
        .buttonStyle(PressableButtonStyle())
    }
}
