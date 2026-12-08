import AppKit
import Observation
import SwiftUI

enum NotchTab: String, CaseIterable, Identifiable {
    case home, agents, portal, tray, timer, notes, clipboard, prompter
    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .home: "house.fill"
        case .agents: "sparkles"
        case .prompter: "text.aligncenter"
        case .portal: "hurricane"
        case .tray: "tray.full.fill"
        case .timer: "timer"
        case .notes: "note.text"
        case .clipboard: "doc.on.clipboard.fill"
        }
    }

    var title: String {
        switch self {
        case .home: "Ana"
        case .agents: "Ajanlar"
        case .prompter: "Prompter"
        case .portal: "Portal"
        case .tray: "Tepsi"
        case .timer: "Zamanlayıcı"
        case .notes: "Notlar"
        case .clipboard: "Pano"
        }
    }
}

enum HUDKind: Equatable {
    case volume(level: Float, muted: Bool)
    case brightness(level: Float)
}

struct NotchPeek: Identifiable, Equatable {
    enum Trailing: Equatable {
        case none
        case battery(level: Int, charging: Bool)
        case text(String)
        case join(URL)
    }

    let id = UUID()
    var symbol: String
    var tint: Color = .white
    var image: NSImage?
    var title: String
    var subtitle: String?
    var trailing: Trailing = .none
    var duration: TimeInterval?
    let createdAt = Date()

    static func == (a: NotchPeek, b: NotchPeek) -> Bool { a.id == b.id }
}

enum NotchDisplayState: Equatable {
    case closed, compactMusic, compactTimer, compactAgent, hud, echo, portal, peek, agentRequest, expanded
}

/// A quick acknowledgement of a keyboard shortcut (⌘C, ⌘V, screenshot…).
struct CommandEchoItem: Equatable {
    let id = UUID()
    var symbol: String
    var title: String
    var detail: String?
    var image: NSImage?
    static func == (a: CommandEchoItem, b: CommandEchoItem) -> Bool { a.id == b.id }
}

struct NotchMetrics {
    var size: CGSize
    var topRadius: CGFloat
    var bottomRadius: CGFloat
}

@MainActor
@Observable
final class NotchViewModel {
    let app: AppModel

    var geometry = NotchGeometry(notchSize: CGSize(width: 190, height: 32), hasHardwareNotch: false)
    private(set) var isExpanded = false
    var tab: NotchTab = .home {
        didSet { if tab != oldValue { onTabChange?(tab) } }
    }
    private(set) var hud: HUDKind?
    private(set) var currentPeek: NotchPeek?
    private(set) var echo: CommandEchoItem?
    /// Briefly lights up the island's outline (shortcut echoes, charging…).
    private(set) var glow: Color?
    var isHovering = false
    var isHidden = false
    var isDropTargeted = false
    /// While pinned the island does not collapse when the pointer leaves (e.g. typing a note).
    var isPinned = false
    /// The weather details replace the tab content while shown.
    var showWeather = false

    @ObservationIgnored var onTabChange: ((NotchTab) -> Void)?
    @ObservationIgnored var onExpandChange: ((Bool) -> Void)?
    /// Makes the island the key window so a text field in it can be typed into.
    @ObservationIgnored var requestKeyboard: () -> Void = {}

    /// Keeps the island open (and typeable) while something in it is being edited.
    func setEditing(_ editing: Bool) {
        isPinned = editing || tab == .notes || tab == .prompter
        if editing { requestKeyboard() }
    }
    @ObservationIgnored private var peekQueue: [NotchPeek] = []
    @ObservationIgnored private var hudWork: DispatchWorkItem?
    @ObservationIgnored private var peekWork: DispatchWorkItem?
    @ObservationIgnored private var echoWork: DispatchWorkItem?
    @ObservationIgnored private var glowWork: DispatchWorkItem?

    init(app: AppModel) {
        self.app = app
    }

    var settings: AppSettings { app.settings }
    var notchSize: CGSize { geometry.notchSize }

    // MARK: State

    var displayState: NotchDisplayState {
        if isExpanded { return .expanded }
        if app.agents.pending != nil, settings.agentsAutoShow { return .agentRequest }
        if hud != nil { return .hud }
        if echo != nil { return .echo }
        if app.portal.transfer != nil { return .portal }
        if currentPeek != nil { return .peek }
        if app.timer.isActive { return .compactTimer }
        if showsCompactMusic { return .compactMusic }
        if settings.agentsShowWorking, app.agents.workingCount > 0 { return .compactAgent }
        return .closed
    }

    private var showsCompactMusic: Bool {
        guard settings.nowPlayingEnabled, let np = app.media.nowPlaying else { return false }
        if np.isPlaying { return true }
        return settings.showCompactWhenPaused
    }

    func metrics(for state: NotchDisplayState) -> NotchMetrics {
        let n = notchSize
        switch state {
        case .closed:
            let grow: CGFloat = isHovering ? 8 : 0
            return NotchMetrics(size: CGSize(width: n.width + 12 + grow, height: n.height + grow / 3), topRadius: 6, bottomRadius: 10)
        case .compactAgent:
            return NotchMetrics(size: CGSize(width: n.width + 12 + 74 * 2, height: n.height), topRadius: 6, bottomRadius: 12)
        case .echo:
            return NotchMetrics(size: CGSize(width: n.width + 12 + 108 * 2, height: n.height), topRadius: 6, bottomRadius: 12)
        case .agentRequest:
            return NotchMetrics(size: CGSize(width: max(n.width + 330, 560), height: n.height + 124), topRadius: 12, bottomRadius: 28)
        case .compactMusic, .compactTimer:
            let ear = state == .compactTimer ? 64 : n.height + 6
            return NotchMetrics(size: CGSize(width: n.width + 12 + ear * 2, height: n.height), topRadius: 6, bottomRadius: 12)
        case .hud:
            let ear: CGFloat = settings.hudShowPercentage ? 96 : 80
            return NotchMetrics(size: CGSize(width: n.width + 12 + ear * 2, height: n.height), topRadius: 6, bottomRadius: 12)
        case .peek:
            return NotchMetrics(size: CGSize(width: max(n.width + 230, 420), height: n.height + 56), topRadius: 10, bottomRadius: 24)
        case .portal:
            return NotchMetrics(size: CGSize(width: max(n.width + 270, 460), height: n.height + 72), topRadius: 12, bottomRadius: 28)
        case .expanded:
            return NotchMetrics(size: CGSize(width: max(n.width + 440, 690), height: n.height + 196), topRadius: 14, bottomRadius: 32)
        }
    }

    var currentMetrics: NotchMetrics { metrics(for: displayState) }

    // MARK: Expand / collapse

    func expand(tab newTab: NotchTab? = nil) {
        if let newTab { tab = newTab }
        guard !isExpanded else { return }
        isExpanded = true
        hud = nil
        if settings.hapticsEnabled {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }
        onExpandChange?(true)
    }

    func collapse() {
        guard isExpanded else { return }
        isExpanded = false
        isPinned = false
        isDropTargeted = false
        showWeather = false
        onExpandChange?(false)
        // Show anything that queued up while the island was open (if still fresh).
        peekQueue.removeAll { Date().timeIntervalSince($0.createdAt) > 12 }
        if currentPeek == nil { showNextPeek(after: 0.35) }
    }

    func toggle() {
        isExpanded ? collapse() : expand()
    }

    // MARK: HUD

    func showHUD(_ kind: HUDKind) {
        guard !isExpanded else { return }
        hud = kind
        hudWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.hud = nil }
        }
        hudWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + settings.hudDuration, execute: work)
    }

    // MARK: Echo & glow

    func showEcho(_ item: CommandEchoItem) {
        guard !isExpanded, hud == nil else { flash(.white); return }
        echo = item
        echoWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.echo = nil }
        }
        echoWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.3, execute: work)
        if settings.echoGlow { flash(.white) }
    }

    func flash(_ color: Color, duration: TimeInterval = 0.9) {
        glow = color
        glowWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.glow = nil }
        }
        glowWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: work)
    }

    // MARK: Peeks

    func enqueuePeek(_ peek: NotchPeek) {
        peekQueue.append(peek)
        if currentPeek == nil && !isExpanded { showNextPeek(after: 0) }
    }

    func dismissPeek() {
        peekWork?.cancel()
        currentPeek = nil
        showNextPeek(after: 0.3)
    }

    private func showNextPeek(after delay: TimeInterval) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.currentPeek == nil, !self.isExpanded, !self.peekQueue.isEmpty else { return }
                let peek = self.peekQueue.removeFirst()
                self.currentPeek = peek
                let work = DispatchWorkItem { [weak self] in
                    MainActor.assumeIsolated { self?.dismissPeek() }
                }
                self.peekWork = work
                DispatchQueue.main.asyncAfter(deadline: .now() + (peek.duration ?? self.settings.peekDuration), execute: work)
            }
        }
    }
}
