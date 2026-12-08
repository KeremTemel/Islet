import AppKit
import IOKit.pwr_mgt
import Observation
import os

/// How long one cup lasts.
enum CoffeeDuration: Int, CaseIterable, Identifiable {
    case indefinite = 0
    case m15 = 15, m30 = 30, h1 = 60, h2 = 120, h4 = 240, h8 = 480

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .indefinite: "Ben kapatana kadar"
        case .m15: "15 dakika"
        case .m30: "30 dakika"
        case .h1: "1 saat"
        case .h2: "2 saat"
        case .h4: "4 saat"
        case .h8: "8 saat"
        }
    }

    static func title(minutes: Int) -> String {
        CoffeeDuration(rawValue: minutes)?.title ?? "\(minutes) dakika"
    }
}

/// "Kahve modu": keeps the Mac (and, if wanted, the screen) awake, for a while or until turned off.
///
/// Three things work together. A system assertion stops idle sleep; a display assertion keeps the
/// screen lit; and a little "the user is here" signal every half minute stops the screen saver and
/// the automatic lock, which otherwise still arrive on their own idle timer. The state is saved, so
/// a running cup survives Islet relaunching.
@MainActor
@Observable
final class KeepAwakeService {
    private(set) var isActive = false
    /// When the cup runs out; nil while it lasts until turned off.
    private(set) var until: Date?
    /// Why it is on: by hand, or because the charger is plugged in.
    private(set) var automatic = false

    /// Called on every on/off change: (active, minutes or nil for indefinite).
    @ObservationIgnored var onChange: ((Bool, Int?) -> Void)?
    @ObservationIgnored weak var battery: BatteryService?

    @ObservationIgnored private var systemAssertion: IOPMAssertionID = 0
    @ObservationIgnored private var displayAssertion: IOPMAssertionID = 0
    @ObservationIgnored private var activityAssertion: IOPMAssertionID = 0
    @ObservationIgnored private var heartbeat: Timer?
    @ObservationIgnored private var expiry: DispatchWorkItem?
    @ObservationIgnored private var observing = false
    @ObservationIgnored private var wakeObserver: NSObjectProtocol?
    @ObservationIgnored private var settings: AppSettings { .shared }

    static let hotKeyID: UInt32 = 2
    nonisolated static let log = Logger(subsystem: "app.islet.Islet", category: "coffee")

    // MARK: Lifecycle

    /// Picks up a cup that was running when Islet last quit, and wires settings and the shortcut.
    func start() {
        let saved = settings.coffeeUntil
        if settings.coffeeResume, saved != 0 {
            if saved < 0 {
                turnOn(until: nil, automatic: false, announce: false)
            } else if saved > Date().timeIntervalSince1970 + 5 {
                turnOn(until: Date(timeIntervalSince1970: saved), automatic: false, announce: false)
            } else {
                settings.coffeeUntil = 0
            }
        } else if saved != 0 {
            settings.coffeeUntil = 0
        }
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.didWake() }
        }
        registerHotKey()
        observeSettings()
        powerChanged()
    }

    /// Islet is quitting: drop the assertions but remember the cup (unless resuming is off).
    func suspend() {
        releaseAssertions()
        heartbeat?.invalidate()
        heartbeat = nil
        if !settings.coffeeResume || automatic { settings.coffeeUntil = 0 }
    }

    // MARK: Turning on and off

    func toggle() {
        isActive ? disable() : enable(minutes: settings.coffeeDefaultMinutes)
    }

    /// `minutes` 0 = until turned off.
    func enable(minutes: Int) {
        let end = minutes > 0 ? Date().addingTimeInterval(TimeInterval(minutes * 60)) : nil
        turnOn(until: end, automatic: false, announce: true)
    }

    /// Adds time to a running cup (or starts one).
    func extend(minutes: Int) {
        guard isActive, let current = until else { return enable(minutes: minutes) }
        turnOn(until: max(current, Date()).addingTimeInterval(TimeInterval(minutes * 60)), automatic: false, announce: true)
    }

    func disable() {
        turnOff(announce: true)
    }

    private func turnOn(until end: Date?, automatic: Bool, announce: Bool) {
        if let floor = lowBatteryFloor() {
            Self.log.notice("not starting: battery under \(floor)%")
            if announce { onChange?(false, nil) }
            return
        }
        until = end
        self.automatic = automatic
        isActive = true
        settings.coffeeUntil = end.map(\.timeIntervalSince1970) ?? -1
        applyAssertions()
        scheduleExpiry()
        startHeartbeat()
        Self.log.notice("on until \(end?.description ?? "turned off", privacy: .public)")
        if announce { onChange?(true, end.map { Int(($0.timeIntervalSinceNow / 60).rounded()) }) }
    }

    private func turnOff(announce: Bool) {
        guard isActive else { return }
        isActive = false
        automatic = false
        until = nil
        settings.coffeeUntil = 0
        expiry?.cancel()
        expiry = nil
        heartbeat?.invalidate()
        heartbeat = nil
        releaseAssertions()
        Self.log.notice("off")
        if announce { onChange?(false, nil) }
    }

    // MARK: Time left

    var remaining: TimeInterval? {
        guard isActive, let until else { return nil }
        return max(0, until.timeIntervalSinceNow)
    }

    /// "1 sa 20 dk kaldı", "12 dk kaldı", "Süresiz".
    func remainingText(at now: Date = Date()) -> String {
        guard isActive else { return "Kapalı" }
        guard let until else { return automatic ? "Şarjdayken açık" : "Süresiz" }
        let seconds = max(0, Int(until.timeIntervalSince(now)))
        let h = seconds / 3600, m = (seconds % 3600 + 59) / 60
        if seconds < 60 { return "1 dk'dan az kaldı" }
        if h == 0 { return "\(m) dk kaldı" }
        return m == 0 || m == 60 ? "\(m == 60 ? h + 1 : h) sa kaldı" : "\(h) sa \(m) dk kaldı"
    }

    // MARK: Power

    /// Called on charger and battery level changes.
    func powerChanged() {
        if isActive, let floor = lowBatteryFloor() {
            Self.log.notice("battery under \(floor)%, stopping")
            turnOff(announce: true)
            return
        }
        guard let battery else { return }
        let plugged = !battery.hasBattery || battery.isPluggedIn
        if settings.coffeeWhilePluggedIn {
            if plugged, !isActive {
                turnOn(until: nil, automatic: true, announce: true)
            } else if !plugged, isActive, automatic {
                turnOff(announce: true)
            }
        } else if isActive, automatic {
            turnOff(announce: true)
        }
    }

    /// The floor when running on a battery that is under it, otherwise nil.
    private func lowBatteryFloor() -> Int? {
        let floor = settings.coffeeBatteryFloor
        guard floor > 0, let battery, battery.hasBattery, !battery.isPluggedIn, battery.level < floor else { return nil }
        return floor
    }

    // MARK: Assertions

    private func applyAssertions() {
        releaseAssertions()
        guard isActive else { return }
        let reason = "Islet kahve modu" as CFString
        IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleSystemSleep as CFString,
                                    IOPMAssertionLevel(kIOPMAssertionLevelOn), reason, &systemAssertion)
        if settings.coffeeKeepDisplay {
            IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                                        IOPMAssertionLevel(kIOPMAssertionLevelOn), reason, &displayAssertion)
        }
        declareActivity()
    }

    private func releaseAssertions() {
        for id in [systemAssertion, displayAssertion, activityAssertion] where id != 0 { IOPMAssertionRelease(id) }
        systemAssertion = 0
        displayAssertion = 0
        activityAssertion = 0
    }

    /// Resets the idle clock so the screen saver and the automatic lock stay away.
    private func declareActivity() {
        guard isActive, settings.coffeePreventLock, settings.coffeeKeepDisplay else { return }
        IOPMAssertionDeclareUserActivity("Islet kahve modu" as CFString, kIOPMUserActiveLocal, &activityAssertion)
    }

    private func startHeartbeat() {
        heartbeat?.invalidate()
        let timer = Timer(timeInterval: 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if let until = self.until, until <= Date() { return self.turnOff(announce: true) }
                self.declareActivity()
                self.powerChanged()
            }
        }
        timer.tolerance = 3
        RunLoop.main.add(timer, forMode: .common)
        heartbeat = timer
    }

    private func scheduleExpiry() {
        expiry?.cancel()
        expiry = nil
        guard let until else { return }
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self, let end = self.until, end <= Date().addingTimeInterval(1) else { return }
                self.turnOff(announce: true)
            }
        }
        expiry = work
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0, until.timeIntervalSinceNow), execute: work)
    }

    /// Sleep can still happen (lid closed, Apple menu → Sleep). Afterwards the timers are re-checked.
    private func didWake() {
        guard isActive else { return }
        if let until, until <= Date() { return turnOff(announce: true) }
        applyAssertions()
        scheduleExpiry()
    }

    // MARK: Settings and shortcut

    func registerHotKey() {
        HotKeyCenter.shared.register(id: Self.hotKeyID, keyCode: settings.coffeeHotKeyCode,
                                     modifiers: settings.coffeeHotKeyMods) { [weak self] in self?.toggle() }
    }

    private func observeSettings() {
        withObservationTracking {
            _ = settings.coffeeKeepDisplay
            _ = settings.coffeePreventLock
            _ = settings.coffeeWhilePluggedIn
            _ = settings.coffeeBatteryFloor
            _ = settings.coffeeHotKeyCode
            _ = settings.coffeeHotKeyMods
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if self.isActive { self.applyAssertions() }
                self.registerHotKey()
                self.powerChanged()
                self.observeSettings()
            }
        }
    }
}
