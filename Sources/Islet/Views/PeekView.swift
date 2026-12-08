import SwiftUI

/// A short-lived notification that drops down from the notch.
struct PeekView: View {
    let peek: NotchPeek
    let notchHeight: CGFloat
    var onDismiss: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: notchHeight)
            HStack(spacing: 12) {
                leading
                VStack(alignment: .leading, spacing: 2) {
                    Text(peek.title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    if let subtitle = peek.subtitle {
                        Text(subtitle)
                            .font(.system(size: 12))
                            .foregroundStyle(Color.notchSecondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                trailing
            }
            .padding(.horizontal, 18)
            .frame(maxHeight: .infinity)
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: onDismiss)
    }

    @ViewBuilder private var leading: some View {
        if let image = peek.image {
            Image(nsImage: image)
                .resizable()
                .aspectRatio(contentMode: .fill)
                .frame(width: 34, height: 34)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        } else {
            Image(systemName: peek.symbol)
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(peek.tint)
                .symbolRenderingMode(.hierarchical)
                .frame(width: 34, height: 34)
        }
    }

    @ViewBuilder private var trailing: some View {
        switch peek.trailing {
        case .none:
            EmptyView()
        case let .battery(level, charging):
            HStack(spacing: 6) {
                Text("%\(level)")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(charging ? Color.isletGreen : (level <= 20 ? Color.isletRed : .white))
                BatteryGlyph(level: level, charging: charging)
            }
        case let .text(text):
            Text(text)
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .foregroundStyle(peek.tint)
        case let .join(url):
            CapsuleButton(title: "Katıl", symbol: "video.fill", tint: .isletGreen, filled: true) {
                NSWorkspace.shared.open(url)
                onDismiss()
            }
        }
    }
}
