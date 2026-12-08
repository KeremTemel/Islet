import AppKit
import Observation
import OSLog

/// Hides menu bar icons the way Hidden Bar does: a "│" separator and a "‹" arrow are added to the
/// menu bar; everything ⌘-dragged to the left of the separator disappears when the bar is collapsed,
/// because the separator then grows thousands of points wide and pushes those icons off the screen.
///
/// macOS 27 draws the menu bar itself (MenuBarAgent): it ignores a status item that wide and instead
/// collects the icons that don't fit behind its own "«" button. There the arrow and separator aren't
/// added at all; the shortcut clicks "«" and Settings lists the icons and links to macOS's Menu Bar settings.
@MainActor
@Observable
final class MenuBarHider {
    enum Problem: Equatable {
        case none
        /// The separator is to the right of the arrow, so collapsing would hide the wrong icons.
        case misplaced
        /// macOS didn't keep the wide separator on screen.
        case refusedByMacOS
    }

    private(set) var collapsed = false
    /// macOS 27 and later: macOS hides the extra icons itself, so the arrow and separator stay out.
    private(set) var macOSManaged = false
    private(set) var problem: Problem = .none
    var hotKeyTaken = false
    @ObservationIgnored var openSettings: () -> Void = {}

    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private var arrow: NSStatusItem?
    @ObservationIgnored private var separator: NSStatusItem?
    @ObservationIgnored private var autoCollapse: Timer?
    @ObservationIgnored private var observing = false
    @ObservationIgnored private var expandedAt = Date()

    static let hotKeyID: UInt32 = 6
    private static let usedKey = "menuBarHiderUsed"
    static let expandedLength: CGFloat = 20
    nonisolated static let log = Logger(subsystem: "app.islet.Islet", category: "menubar")

    init(settings: AppSettings) {
        self.settings = settings
    }

    /// Wide enough to push everything to its left past the screen edge; macOS caps a status item at 10 000.
    static var collapsedLength: CGFloat {
        let widest = NSScreen.screens.map(\.frame.width).max() ?? 1728
        return max(500, min(widest * 2, 10_000))
    }

    // MARK: Settings

    func apply() {
        macOSManaged = MenuBarExtras.macOSManagesOverflow
        if settings.menuBarHiderEnabled, !macOSManaged {
            install()
        } else {
            uninstall()
        }
        registerHotKey()
        if !observing {
            observing = true
            observeSettings()
        }
    }

    private func observeSettings() {
        withObservationTracking {
            _ = settings.menuBarHiderEnabled
            _ = settings.menuBarHotKeyCode
            _ = settings.menuBarHotKeyMods
            _ = settings.menuBarAutoCollapseSeconds
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.apply()
                self.observeSettings()
            }
        }
    }

    func pauseHotKey(_ paused: Bool) {
        if paused { HotKeyCenter.shared.unregister(id: Self.hotKeyID) } else { registerHotKey() }
    }

    private func registerHotKey() {
        guard settings.menuBarHiderEnabled else {
            HotKeyCenter.shared.unregister(id: Self.hotKeyID)
            return
        }
        hotKeyTaken = !HotKeyCenter.shared.register(id: Self.hotKeyID, keyCode: settings.menuBarHotKeyCode,
                                                    modifiers: settings.menuBarHotKeyMods) { [weak self] in self?.toggle() }
    }

    // MARK: Status items

    private func install() {
        guard arrow == nil else { return }
        // New status items appear to the left of older ones: the arrow first, then the separator to its left.
        let arrow = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        arrow.autosaveName = "islet_bar_arrow"
        arrow.button?.target = self
        arrow.button?.action = #selector(arrowClicked)
        arrow.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        arrow.button?.toolTip = "Gizli simgeler (⌥ tıkla: ayarlar)"
        self.arrow = arrow

        let separator = NSStatusBar.system.statusItem(withLength: Self.expandedLength)
        separator.autosaveName = "islet_bar_separator"
        separator.button?.image = Self.separatorImage
        separator.button?.toolTip = "Bu çizginin solundaki simgeler gizlenir. Simgeleri ⌘ ile sürükleyerek yerleştir."
        separator.button?.appearsDisabled = true
        self.separator = separator

        collapsed = false
        updateArrow()
        Self.log.notice("menu bar hider installed")
        // macOS needs a moment to place new items before their order can be checked.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
            MainActor.assumeIsolated {
                // Only once the bar has been used: on the very first run nothing sits left of the separator yet.
                guard let self, self.settings.menuBarCollapseOnLaunch,
                      UserDefaults.standard.bool(forKey: Self.usedKey) else { return }
                self.collapse()
            }
        }
    }

    private func uninstall() {
        autoCollapse?.invalidate()
        autoCollapse = nil
        if let separator { NSStatusBar.system.removeStatusItem(separator) }
        if let arrow { NSStatusBar.system.removeStatusItem(arrow) }
        separator = nil
        arrow = nil
        collapsed = false
        problem = .none
    }

    @objc private func arrowClicked() {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.option) == true {
            openSettings()
            return
        }
        toggle()
    }

    func toggle() {
        if macOSManaged {
            MenuBarExtras.revealOverflow()
            return
        }
        guard arrow != nil else { return }
        if !collapsed { UserDefaults.standard.set(true, forKey: Self.usedKey) }
        collapsed ? expand() : collapse()
    }

    /// Whether the separator sits left of the arrow (or right of it in a right-to-left layout).
    private var arrangementValid: Bool? {
        guard let a = arrow?.button?.window?.frame, let s = separator?.button?.window?.frame,
              a.origin != .zero, s.origin != .zero else { return nil }
        return NSApp.userInterfaceLayoutDirection == .rightToLeft ? s.minX >= a.minX : s.minX <= a.minX
    }

    func collapse() {
        guard let separator, !collapsed else { return }
        guard arrangementValid != false else {
            problem = .misplaced
            Self.log.notice("not collapsing: separator is right of the arrow")
            return
        }
        separator.length = Self.collapsedLength
        collapsed = true
        autoCollapse?.invalidate()
        updateArrow()
        // Did macOS keep it? A refused item loses its window or stays narrow.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.collapsed, let separator = self.separator else { return }
                // What Islet's window says and what macOS really drew can differ: ask Accessibility too.
                let width = min(separator.button?.window?.frame.width ?? 0, MenuBarExtras.ownWidestWidth() ?? .infinity)
                if !separator.isVisible || width < 200 {
                    Self.log.notice("macOS refused the wide separator (width \(Int(width))); expanding")
                    self.problem = .refusedByMacOS
                    self.expand()
                } else if self.problem != .none {
                    self.problem = .none
                }
            }
        }
    }

    func expand() {
        guard let separator else { return }
        separator.length = Self.expandedLength
        separator.isVisible = true
        collapsed = false
        expandedAt = Date()
        updateArrow()
        scheduleAutoCollapse()
    }

    private func scheduleAutoCollapse() {
        autoCollapse?.invalidate()
        let seconds = settings.menuBarAutoCollapseSeconds
        guard seconds > 0, problem != .refusedByMacOS else { return }
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.autoCollapseTick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        autoCollapse = timer
    }

    private func autoCollapseTick() {
        guard !collapsed else {
            autoCollapse?.invalidate()
            autoCollapse = nil
            return
        }
        // Not while the pointer is up in the menu bar (about to click a revealed icon) or a menu is open.
        let mouse = NSEvent.mouseLocation
        if let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }),
           mouse.y >= screen.visibleFrame.maxY - 1 {
            expandedAt = Date()
            return
        }
        guard Date().timeIntervalSince(expandedAt) >= Double(settings.menuBarAutoCollapseSeconds) else { return }
        collapse()
    }

    private func updateArrow() {
        guard let button = arrow?.button else { return }
        let symbol = collapsed ? "chevron.left" : "chevron.right"
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: collapsed ? "Gizli simgeleri göster" : "Simgeleri gizle")
        image?.isTemplate = true
        button.image = image?.withSymbolConfiguration(.init(pointSize: 12, weight: .semibold))
    }

    private static let separatorImage: NSImage = {
        let image = NSImage(size: NSSize(width: 6, height: 16), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: NSRect(x: rect.midX - 0.75, y: 1.5, width: 1.5, height: rect.height - 3), xRadius: 0.75, yRadius: 0.75).fill()
            return true
        }
        image.isTemplate = true
        return image
    }()

    /// macOS 26 and later can hide any app's icon itself: System Settings › Menu Bar.
    static func openSystemMenuBarSettings() {
        // Opening an unknown pane still "succeeds", so the one that exists on macOS 26–27 goes first.
        let urls = ["x-apple.systempreferences:com.apple.ControlCenter-Settings.extension",
                    "x-apple.systempreferences:com.apple.MenuBar-Settings.extension"]
        for string in urls {
            if let url = URL(string: string), NSWorkspace.shared.open(url) { return }
        }
    }

    var debugState: String {
        "enabled=\(settings.menuBarHiderEnabled) macOSManaged=\(macOSManaged) overflow=\(MenuBarExtras.overflowButtonFrame().map { NSStringFromRect($0) } ?? "-") collapsed=\(collapsed) problem=\(problem) valid=\(arrangementValid.map(String.init) ?? "?") " +
            "arrow=\(arrow?.button?.window.map { NSStringFromRect($0.frame) } ?? "-") " +
            "separator=\(separator?.button?.window.map { NSStringFromRect($0.frame) } ?? "-") len=\(separator?.length ?? -1) visible=\(separator?.isVisible ?? false)"
    }
}
