import SwiftUI

struct NotchRootView: View {
    let vm: NotchViewModel

    var body: some View {
        let state = vm.displayState
        let metrics = vm.metrics(for: state)
        let shape = NotchShape(topRadius: metrics.topRadius, bottomRadius: metrics.bottomRadius)
        let elevated = state == .expanded || state == .peek || state == .portal || state == .agentRequest
        let needsYou = vm.app.agents.pending != nil

        ZStack(alignment: .top) {
            shape
                .fill(Color.black)
                .overlay {
                    if vm.settings.contrastOutline {
                        shape.stroke(Color.white.opacity(0.16), lineWidth: 1)
                    }
                }
                .shadow(color: .black.opacity(elevated ? 0.5 : 0), radius: elevated ? 16 : 0, y: elevated ? 6 : 0)
                .overlay {
                    if needsYou {
                        NotchGlow(shape: shape, color: vm.app.agents.pending?.risk == .danger ? .isletRed : .agentOrange, pulsing: true)
                    } else if let glow = vm.glow {
                        NotchGlow(shape: shape, color: glow)
                            .transition(.opacity.animation(.easeOut(duration: 0.4)))
                    }
                }

            content(for: state, metrics: metrics)
                .frame(width: metrics.size.width, height: metrics.size.height, alignment: .top)
                .clipShape(shape)
        }
        .frame(width: metrics.size.width, height: metrics.size.height)
        .contentShape(shape)
        .onTapGesture {
            if !vm.isExpanded { vm.expand() }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(.spring(response: 0.4, dampingFraction: 0.78), value: state)
        .animation(.spring(response: 0.3, dampingFraction: 0.7), value: vm.isHovering)
        .opacity(vm.isHidden ? 0 : 1)
        .environment(\.colorScheme, .dark)
    }

    @ViewBuilder
    private func content(for state: NotchDisplayState, metrics: NotchMetrics) -> some View {
        let notchWidth = vm.notchSize.width
        let notchHeight = vm.notchSize.height
        let ear = max(0, (metrics.size.width - 2 * metrics.topRadius - notchWidth) / 2)

        Group {
            switch state {
            case .closed:
                Color.clear
            case .compactMusic:
                CompactMusicView(media: vm.app.media, settings: vm.settings, ear: ear, notchWidth: notchWidth, height: notchHeight)
            case .compactTimer:
                CompactTimerView(timer: vm.app.timer, ear: ear, notchWidth: notchWidth, height: notchHeight)
            case .compactAgent:
                CompactAgentView(hub: vm.app.agents, ear: ear, notchWidth: notchWidth, height: notchHeight)
            case .echo:
                if let echo = vm.echo {
                    EchoView(item: echo, ear: ear, notchWidth: notchWidth, height: notchHeight)
                        .id(echo.id)
                }
            case .agentRequest:
                AgentRequestView(hub: vm.app.agents, notchHeight: notchHeight)
            case .hud:
                if let hud = vm.hud {
                    HUDView(kind: hud, settings: vm.settings, media: vm.app.media, ear: ear, notchWidth: notchWidth, height: notchHeight)
                }
            case .peek:
                if let peek = vm.currentPeek {
                    PeekView(peek: peek, notchHeight: notchHeight) { vm.dismissPeek() }
                        .id(peek.id)
                }
            case .portal:
                PortalTransferView(portal: vm.app.portal, notchHeight: notchHeight) { vm.expand(tab: .portal) }
            case .expanded:
                ExpandedView(vm: vm, ear: ear, notchWidth: notchWidth, notchHeight: notchHeight)
            }
        }
        .padding(.horizontal, metrics.topRadius)
        .transition(.asymmetric(
            insertion: .opacity.combined(with: .scale(scale: 0.92, anchor: .top)).animation(.easeOut(duration: 0.25).delay(0.06)),
            removal: .opacity.animation(.easeIn(duration: 0.12))))
    }
}
