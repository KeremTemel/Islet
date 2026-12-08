import AppKit
import SwiftUI

extension Color {
    static let agentOrange = Color(red: 1, green: 0.55, blue: 0.2)
}

/// Claude's little "spark", which pulses while an agent works.
struct AgentSpark: View {
    var active: Bool
    var tint: Color = .agentOrange
    var size: CGFloat = 13

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !active)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            Image(systemName: "sparkle")
                .font(.system(size: size, weight: .bold))
                .foregroundStyle(tint)
                .rotationEffect(.degrees(active ? t.truncatingRemainder(dividingBy: 4) / 4 * 360 : 0))
                .scaleEffect(active ? 0.85 + 0.15 * sin(t * 4) : 1)
                .shadow(color: tint.opacity(0.7), radius: active ? 5 : 0)
        }
    }
}

// MARK: - Permission request card (in the notch)

struct AgentRequestView: View {
    let hub: AgentHub
    let notchHeight: CGFloat

    var body: some View {
        if let request = hub.pending {
            let danger = request.risk == .danger
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    AgentSpark(active: true, tint: danger ? .isletRed : .agentOrange, size: 12)
                    Text("\(request.agent) · \(request.project)")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Spacer(minLength: 6)
                    if hub.requests.count > 1 {
                        Text("+\(hub.requests.count - 1)")
                            .font(.system(size: 10, weight: .bold, design: .rounded))
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Capsule().fill(Color.white.opacity(0.14)))
                            .foregroundStyle(.white)
                    }
                    Text(danger ? "DİKKAT · SENİ BEKLİYOR" : "SENİ BEKLİYOR")
                        .font(.system(size: 9.5, weight: .heavy, design: .rounded))
                        .tracking(0.6)
                        .padding(.horizontal, 7).padding(.vertical, 3)
                        .background(Capsule().fill((danger ? Color.isletRed : Color.agentOrange).opacity(0.22)))
                        .foregroundStyle(danger ? Color.isletRed : Color.agentOrange)
                }

                HStack(alignment: .top, spacing: 6) {
                    Text(request.tool)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color.notchSecondary)
                    Text(request.summary.isEmpty ? "—" : (request.tool == "Bash" ? "$ " : "") + request.summary)
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, 10).padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.white.opacity(0.08)))

                HStack(spacing: 8) {
                    Button("Terminalde sor") { hub.decide(request, .ask) }
                        .buttonStyle(AgentButtonStyle(kind: .plain))
                        .help("Islet'te cevaplama; Claude kendi penceresinde sorsun")
                    Spacer()
                    Button("Reddet") { hub.decide(request, .deny) }
                        .buttonStyle(AgentButtonStyle(kind: .secondary))
                        .keyboardShortcut(.cancelAction)
                    Button("İzin ver") { hub.decide(request, .allow) }
                        .buttonStyle(AgentButtonStyle(kind: danger ? .danger : .primary))
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, notchHeight + 4)
            .padding(.bottom, 12)
            .id(request.id)
        }
    }
}

struct AgentButtonStyle: ButtonStyle {
    enum Kind { case primary, secondary, danger, plain }
    var kind: Kind

    func makeBody(configuration: Configuration) -> some View {
        let fill: Color = switch kind {
        case .primary: .agentOrange
        case .danger: .isletRed
        case .secondary: .white.opacity(0.14)
        case .plain: .clear
        }
        configuration.label
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(kind == .plain ? Color.notchSecondary : (kind == .secondary ? .white : .black))
            .padding(.horizontal, kind == .plain ? 4 : 14)
            .padding(.vertical, 6)
            .background(Capsule().fill(fill))
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .animation(.spring(response: 0.2, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

// MARK: - Compact: an agent is working

struct CompactAgentView: View {
    let hub: AgentHub
    let ear: CGFloat
    let notchWidth: CGFloat
    let height: CGFloat

    var body: some View {
        let working = hub.sessions.filter { $0.phase == .working }
        HStack(spacing: 0) {
            HStack(spacing: 6) {
                AgentSpark(active: true, size: 12)
                Text(working.count > 1 ? "\(working.count) ajan" : (working.first?.project ?? "Claude"))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.leading, 10)
            .frame(width: ear)

            Color.clear.frame(width: notchWidth)

            HStack {
                Spacer(minLength: 0)
                if let first = working.min(by: { $0.startedAt < $1.startedAt }) {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        Text(Self.elapsed(from: first.startedAt, to: context.date))
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(Color.agentOrange)
                    }
                }
            }
            .padding(.trailing, 12)
            .frame(width: ear)
        }
        .frame(height: height)
    }

    static func elapsed(from start: Date, to now: Date) -> String {
        let s = max(0, Int(now.timeIntervalSince(start)))
        return s < 60 ? "\(s) sn" : s < 3600 ? "\(s / 60) dk" : "\(s / 3600) sa"
    }
}

// MARK: - Expanded tab

struct AgentsTabView: View {
    let hub: AgentHub
    let openSettings: () -> Void

    var body: some View {
        if hub.sessions.isEmpty && hub.requests.isEmpty {
            HStack(spacing: 16) {
                AgentSpark(active: false, size: 30)
                    .frame(width: 60)
                VStack(alignment: .leading, spacing: 6) {
                    Text(hub.claudeHooksInstalled ? "Şu an çalışan bir ajan yok" : "Claude Code'u çentiğe bağla")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                    Text(hub.claudeHooksInstalled
                         ? "Claude Code'da bir görev başlattığında burada ne yaptığını görürsün; izin istediğinde çentik turuncu yanar ve buradan onaylarsın."
                         : "Bağlayınca Claude'un ne yaptığını, ne zaman bitirdiğini görür ve izin isteklerini çentikten onaylar ya da reddedersin.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Color.notchSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if !hub.claudeHooksInstalled {
                        CapsuleButton(title: "Ayarlarda bağla", symbol: "link", tint: .agentOrange, action: openSettings)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.top, 4)
        } else {
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 6) {
                    ForEach(hub.requests) { request in
                        requestRow(request)
                    }
                    ForEach(hub.sessions) { session in
                        sessionRow(session)
                    }
                }
            }
        }
    }

    private func requestRow(_ request: AgentHub.Request) -> some View {
        HStack(spacing: 10) {
            AgentSpark(active: true, tint: request.risk == .danger ? .isletRed : .agentOrange, size: 12)
            VStack(alignment: .leading, spacing: 2) {
                Text("\(request.project) · \(request.tool)")
                    .font(.system(size: 11.5, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                Text(request.summary).font(.system(size: 11, design: .monospaced)).foregroundStyle(Color.notchSecondary)
                    .lineLimit(1).truncationMode(.middle)
            }
            Spacer(minLength: 6)
            Button("Reddet") { hub.decide(request, .deny) }.buttonStyle(AgentButtonStyle(kind: .secondary))
            Button("İzin ver") { hub.decide(request, .allow) }
                .buttonStyle(AgentButtonStyle(kind: request.risk == .danger ? .danger : .primary))
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.agentOrange.opacity(0.14)))
    }

    private func sessionRow(_ session: AgentHub.Session) -> some View {
        HStack(spacing: 10) {
            Group {
                switch session.phase {
                case .working: AgentSpark(active: true, size: 12)
                case .needsYou: Image(systemName: "hand.raised.fill").foregroundStyle(Color.agentOrange)
                case .waiting: Image(systemName: "ellipsis.bubble.fill").foregroundStyle(Color.notchSecondary)
                case .done: Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.isletGreen)
                }
            }
            .font(.system(size: 12, weight: .semibold))
            .frame(width: 18)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text("\(session.agent) · \(session.project)")
                        .font(.system(size: 11.5, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                    Text(phaseTitle(session.phase))
                        .font(.system(size: 10, weight: .medium)).foregroundStyle(Color.notchSecondary)
                }
                if !session.detail.isEmpty {
                    Text(session.detail).font(.system(size: 11)).foregroundStyle(Color.notchSecondary)
                        .lineLimit(1).truncationMode(.middle)
                }
            }
            Spacer(minLength: 6)
            TimelineView(.periodic(from: .now, by: 1)) { context in
                Text(CompactAgentView.elapsed(from: session.startedAt, to: session.phase == .done ? session.updatedAt : context.date))
                    .font(.system(size: 10.5, weight: .medium, design: .rounded)).monospacedDigit()
                    .foregroundStyle(Color.notchSecondary)
            }
            IslandIconButton(symbol: "xmark", size: 9, help: "Listeden kaldır") { hub.removeSession(session.id) }
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.white.opacity(0.06)))
    }

    private func phaseTitle(_ phase: AgentHub.Phase) -> String {
        switch phase {
        case .working: "çalışıyor"
        case .waiting: "seni bekliyor"
        case .needsYou: "izin istiyor"
        case .done: "bitti"
        }
    }
}

// MARK: - Shortcut echo

struct EchoView: View {
    let item: CommandEchoItem
    let ear: CGFloat
    let notchWidth: CGFloat
    let height: CGFloat

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 7) {
                Image(systemName: item.symbol)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .symbolEffect(.bounce, value: item.id)
                Text(item.title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.leading, 12)
            .frame(width: ear)

            Color.clear.frame(width: notchWidth)

            HStack(spacing: 6) {
                Spacer(minLength: 0)
                if let image = item.image {
                    Image(nsImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: 34, height: height - 10)
                        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                } else if let detail = item.detail {
                    Text(detail)
                        .font(.system(size: 11))
                        .foregroundStyle(Color.notchSecondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
            .padding(.trailing, 12)
            .frame(width: ear)
        }
        .frame(height: height)
    }
}

/// A soft light running around the island's outline.
struct NotchGlow: View {
    let shape: NotchShape
    let color: Color
    var pulsing = false

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            let pulse = pulsing ? 0.55 + 0.45 * sin(t * 4) : 1
            shape
                .stroke(
                    AngularGradient(colors: [color, color.opacity(0.15), color, color.opacity(0.15), color],
                                    center: .center, angle: .degrees(t * 120)),
                    lineWidth: 2)
                .shadow(color: color.opacity(0.8 * pulse), radius: 6)
                .opacity(pulse)
        }
        .allowsHitTesting(false)
    }
}
