import AppKit
import IOKit.pwr_mgt
import Observation
import os
import SwiftUI

/// "Bekleme modu": the Mac turns into a big bedside / desk clock with a moving background.
/// Opens by hand, by shortcut, when the charger is plugged in, or after a stretch of idleness;
/// any key or click closes it.
@MainActor
@Observable
final class StandbyController {
    private(set) var isShowing = false
    private(set) var shownAt = Date()

    @ObservationIgnored unowned let model: AppModel
    @ObservationIgnored private var windows: [StandbyWindow] = []
    @ObservationIgnored private var idleTimer: Timer?
    @ObservationIgnored private var displayAssertion: IOPMAssertionID = 0
    @ObservationIgnored private var previousApp: NSRunningApplication?
    @ObservationIgnored private var cursorWork: DispatchWorkItem?
    @ObservationIgnored private var observing = false
    @ObservationIgnored private var settings: AppSettings { model.settings }

    static let hotKeyID: UInt32 = 4
    nonisolated static let log = Logger(subsystem: "app.islet.Islet", category: "standby")

    init(model: AppModel) {
        self.model = model
    }

    func start() {
        registerHotKey()
        updateIdleTimer()
        if !observing {
            observing = true
            observeSettings()
        }
    }

    func toggle() {
        isShowing ? close() : show()
    }

    // MARK: Showing

    func show() {
        guard !isShowing else { return }
        let screens: [NSScreen]
        switch settings.standbyScreen {
        case .all: screens = NSScreen.screens
        case .builtIn: screens = [NSScreen.screens.first { $0.isBuiltIn } ?? NSScreen.main].compactMap { $0 }
        case .main: screens = [NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main].compactMap { $0 }
        }
        guard !screens.isEmpty else { return }
        previousApp = NSWorkspace.shared.frontmostApplication
        isShowing = true
        shownAt = Date()
        for screen in screens {
            let window = StandbyWindow(screen: screen)
            window.exitOnMouse = settings.standbyExitOnMouse
            window.onExit = { [weak self] in self?.close() }
            window.onMouseMoved = { [weak self] in self?.scheduleCursorHide() }
            let wallpaper = settings.standbyBackground == .wallpaper
                ? NSWorkspace.shared.desktopImageURL(for: screen).flatMap { NSImage(contentsOf: $0) } : nil
            let host = NSHostingView(rootView: StandbyRootView(controller: self, settings: settings, weather: model.weather,
                                                               battery: model.battery, wallpaper: wallpaper))
            window.contentView = host
            window.alphaValue = 0
            window.makeKeyAndOrderFront(nil)
            NSAnimationContext.runAnimationGroup { $0.duration = 0.45; window.animator().alphaValue = 1 }
            windows.append(window)
        }
        NSApp.activate()
        windows.first?.makeKey()
        IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                                    IOPMAssertionLevel(kIOPMAssertionLevelOn), "Islet bekleme modu" as CFString, &displayAssertion)
        scheduleCursorHide()
        Self.log.notice("standby shown on \(screens.count) screen(s)")
    }

    func close() {
        guard isShowing else { return }
        isShowing = false
        cursorWork?.cancel()
        NSCursor.setHiddenUntilMouseMoves(false)
        if displayAssertion != 0 {
            IOPMAssertionRelease(displayAssertion)
            displayAssertion = 0
        }
        let leaving = windows
        windows.removeAll()
        for window in leaving {
            window.onExit = nil
            NSAnimationContext.runAnimationGroup({ $0.duration = 0.3; window.animator().alphaValue = 0 },
                                                 completionHandler: { window.orderOut(nil) })
        }
        if let previousApp, previousApp.processIdentifier != getpid() { previousApp.activate() }
        previousApp = nil
        Self.log.notice("standby closed")
    }

    private func scheduleCursorHide() {
        cursorWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard self?.isShowing == true else { return }
                NSCursor.setHiddenUntilMouseMoves(true)
            }
        }
        cursorWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: work)
    }

    // MARK: Triggers

    func chargerConnected() {
        guard settings.standbyOnCharge, !isShowing else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            MainActor.assumeIsolated { self?.show() }
        }
    }

    private func updateIdleTimer() {
        idleTimer?.invalidate()
        idleTimer = nil
        guard settings.standbyIdleMinutes > 0 else { return }
        let timer = Timer(timeInterval: 15, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkIdle() }
        }
        timer.tolerance = 3
        RunLoop.main.add(timer, forMode: .common)
        idleTimer = timer
    }

    private func checkIdle() {
        guard !isShowing, settings.standbyIdleMinutes > 0 else { return }
        let anyEvent = CGEventType(rawValue: ~0)!
        let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyEvent)
        guard idle >= Double(settings.standbyIdleMinutes * 60) else { return }
        // A video or presentation keeps the screen on: leave it alone, like a screen saver would.
        guard !Self.someoneKeepsDisplayOn() else { return }
        Self.log.notice("idle for \(Int(idle)) s, opening")
        show()
    }

    private static func someoneKeepsDisplayOn() -> Bool {
        var assertions: Unmanaged<CFDictionary>?
        guard IOPMCopyAssertionsByProcess(&assertions) == kIOReturnSuccess,
              let byProcess = assertions?.takeRetainedValue() as? [NSNumber: [[String: Any]]] else { return false }
        let me = getpid()
        for (pid, list) in byProcess where pid.int32Value != me {
            for assertion in list {
                let type = assertion[kIOPMAssertionTypeKey as String] as? String
                if type == kIOPMAssertionTypePreventUserIdleDisplaySleep as String || type == "NoDisplaySleepAssertion" { return true }
            }
        }
        return false
    }

    // MARK: Settings

    func registerHotKey() {
        HotKeyCenter.shared.register(id: Self.hotKeyID, keyCode: settings.standbyHotKeyCode,
                                     modifiers: settings.standbyHotKeyMods) { [weak self] in self?.toggle() }
    }

    func pauseHotKey(_ paused: Bool) {
        if paused { HotKeyCenter.shared.unregister(id: Self.hotKeyID) } else { registerHotKey() }
    }

    private func observeSettings() {
        withObservationTracking {
            _ = settings.standbyIdleMinutes
            _ = settings.standbyHotKeyCode
            _ = settings.standbyHotKeyMods
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                self?.updateIdleTimer()
                self?.registerHotKey()
                self?.observeSettings()
            }
        }
    }
}

/// A borderless full-screen window that closes on any key or click.
final class StandbyWindow: NSWindow {
    var onExit: (() -> Void)?
    var onMouseMoved: (() -> Void)?
    var exitOnMouse = false
    private let openedAt = Date()
    private var startMouse = NSEvent.mouseLocation

    init(screen: NSScreen) {
        super.init(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        setFrame(screen.frame, display: false)
        level = .screenSaver
        backgroundColor = .black
        isOpaque = true
        hasShadow = false
        isReleasedWhenClosed = false
        acceptsMouseMovedEvents = true
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    private func exit() {
        // The click or key that opened it must not close it straight away.
        guard Date().timeIntervalSince(openedAt) > 0.7 else { return }
        onExit?()
    }

    override func keyDown(with event: NSEvent) { exit() }
    override func mouseDown(with event: NSEvent) { exit() }
    override func rightMouseDown(with event: NSEvent) { exit() }
    override func otherMouseDown(with event: NSEvent) { exit() }

    override func mouseMoved(with event: NSEvent) {
        onMouseMoved?()
        guard exitOnMouse else { return }
        let p = NSEvent.mouseLocation
        if hypot(p.x - startMouse.x, p.y - startMouse.y) > 60 { exit() }
    }
}

/// Background, clock and the small extras, for one screen.
struct StandbyRootView: View {
    let controller: StandbyController
    @Bindable var settings: AppSettings
    let weather: WeatherService
    let battery: BatteryService
    let wallpaper: NSImage?
    var preview = false

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: false)) { context in
            GeometryReader { geo in
                content(date: context.date, size: geo.size)
            }
        }
        .ignoresSafeArea()
    }

    private func content(date: Date, size: CGSize) -> some View {
        let unit = min(size.width / 16, size.height / 9) * settings.standbyScale
        let night = settings.standbyNightDim && StandbyClock.isNight(date)
        let style = StandbyStyle(ink: night ? Color(red: 1, green: 0.22, blue: 0.18) : ink, weight: settings.standbyWeight,
                                 use24h: settings.standby24h, seconds: settings.standbySeconds,
                                 accent: night ? Color(red: 0.8, green: 0.1, blue: 0.08) : accent)
        let minuteIndex = Double(Int(date.timeIntervalSince1970 / 60))
        let shift = settings.standbyShift && !preview
            ? CGSize(width: sin(minuteIndex * 0.7) * unit * 0.18, height: cos(minuteIndex * 0.9) * unit * 0.12) : .zero
        let t = date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 100_000) * settings.standbySpeed
        return ZStack {
            StandbyBackgroundView(kind: settings.standbyBackground, t: t, wallpaper: wallpaper)
                .frame(width: size.width, height: size.height)
            VStack(spacing: unit * 0.35) {
                clock(date: date, style: style, unit: unit)
                if settings.standbyFace != .dashboard { footer(date: date, style: style, unit: unit) }
            }
            .shadow(color: .black.opacity(settings.standbyBackground == .black ? 0 : 0.28), radius: unit * 0.25, y: unit * 0.04)
            .offset(shift)
            if night { Color.black.opacity(0.45).allowsHitTesting(false) }
            if !preview, date.timeIntervalSince(controller.shownAt) < 3.5 {
                Text("Çıkmak için bir tuşa bas ya da tıkla")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white.opacity(0.75))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(Capsule().fill(Color.black.opacity(0.45)))
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .padding(.bottom, unit * 0.6)
                    .opacity(min(1, max(0, 3.5 - date.timeIntervalSince(controller.shownAt))))
            }
        }
        .frame(width: size.width, height: size.height)
        .clipped()
    }

    @ViewBuilder
    private func clock(date: Date, style: StandbyStyle, unit: CGFloat) -> some View {
        let face = StandbyFaceView(face: settings.standbyFace, date: date, style: style, unit: unit, info: info)
        if settings.standbyGlass {
            face
                .padding(.horizontal, unit * 0.7)
                .padding(.vertical, unit * 0.45)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: unit * 0.6, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: unit * 0.6, style: .continuous).strokeBorder(.white.opacity(0.18), lineWidth: 1))
                .environment(\.colorScheme, .dark)
        } else {
            face
        }
    }

    @ViewBuilder
    private func footer(date: Date, style: StandbyStyle, unit: CGFloat) -> some View {
        let pieces = footerPieces(date)
        if !pieces.isEmpty {
            HStack(spacing: unit * 0.4) {
                ForEach(Array(pieces.enumerated()), id: \.offset) { _, piece in
                    if let symbol = piece.symbol {
                        Label(piece.text, systemImage: symbol)
                    } else {
                        Text(piece.text)
                    }
                }
            }
            .font(.system(size: unit * 0.36, weight: .medium, design: .rounded))
            .foregroundStyle(style.ink.opacity(0.78))
            .labelStyle(.titleAndIcon)
        }
    }

    private func footerPieces(_ date: Date) -> [(text: String, symbol: String?)] {
        var pieces: [(String, String?)] = []
        if settings.standbyDate, settings.standbyFace != .serif { pieces.append((StandbyClock.dateLine(date), nil)) }
        let i = info
        if let w = i.weather { pieces.append((w, i.weatherSymbol)) }
        if let b = i.battery { pieces.append((b, i.charging ? "bolt.fill" : "battery.75percent")) }
        return pieces
    }

    private var info: StandbyInfo {
        var i = StandbyInfo()
        if settings.standbyWeather, let current = weather.current {
            i.weather = "\(Int(current.temperature.rounded()))\(weather.unit)"
            i.weatherSymbol = WeatherService.symbol(current.code, isDay: current.isDay)
        }
        if settings.standbyBattery, battery.hasBattery {
            i.battery = "%\(battery.level)"
            i.charging = battery.isCharging || battery.isPluggedIn
        }
        return i
    }

    private var ink: Color {
        switch settings.standbyInk {
        case .auto, .white: .white
        case .warm: Color(red: 1, green: 0.8, blue: 0.42)
        case .accent: Color(nsColor: .controlAccentColor)
        case .black: .black
        case .custom: Color(hex: settings.standbyCustomInk) ?? .white
        }
    }

    private var accent: Color {
        settings.standbyInk == .accent ? .white : Color(nsColor: .controlAccentColor)
    }
}
