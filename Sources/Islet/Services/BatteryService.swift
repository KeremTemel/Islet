import Foundation
import IOKit.ps
import Observation

@MainActor
@Observable
final class BatteryService {
    enum Event {
        case pluggedIn(level: Int)
        case unplugged(level: Int)
        case lowBattery(level: Int)
        case lowPowerMode(enabled: Bool)
    }

    private(set) var hasBattery = false
    private(set) var level = 100
    private(set) var isCharging = false
    private(set) var isPluggedIn = false
    private(set) var isLowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
    private(set) var minutesRemaining: Int?

    @ObservationIgnored var onEvent: ((Event) -> Void)?
    @ObservationIgnored private var runLoopSource: CFRunLoopSource?
    @ObservationIgnored private var lowNotified = false
    @ObservationIgnored private var observer: NSObjectProtocol?
    @ObservationIgnored private var didInitialRead = false

    func start() {
        read()
        let context = Unmanaged.passUnretained(self).toOpaque()
        if let source = IOPSNotificationCreateRunLoopSource({ ctx in
            guard let ctx else { return }
            let service = Unmanaged<BatteryService>.fromOpaque(ctx).takeUnretainedValue()
            MainActor.assumeIsolated { service.read() }
        }, context)?.takeRetainedValue() {
            runLoopSource = source
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
        }
        observer = NotificationCenter.default.addObserver(
            forName: Notification.Name.NSProcessInfoPowerStateDidChange, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let enabled = ProcessInfo.processInfo.isLowPowerModeEnabled
                guard enabled != self.isLowPowerMode else { return }
                self.isLowPowerMode = enabled
                self.onEvent?(.lowPowerMode(enabled: enabled))
            }
        }
    }

    func read() {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return }

        var found = false
        for source in list {
            guard let desc = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  (desc["Type"] as? String) == "InternalBattery" else { continue }
            found = true
            let current = desc["Current Capacity"] as? Int ?? 0
            let max = desc["Max Capacity"] as? Int ?? 100
            let newLevel = max > 0 ? Int((Double(current) / Double(max) * 100).rounded()) : current
            let plugged = (desc["Power Source State"] as? String) == "AC Power"
            let charging = desc["Is Charging"] as? Bool ?? false
            let remaining = desc["Time to Empty"] as? Int

            let wasPlugged = isPluggedIn
            let newRemaining = (remaining ?? -1) > 0 ? remaining : nil
            if level != newLevel { level = newLevel }
            if isCharging != charging { isCharging = charging }
            if isPluggedIn != plugged { isPluggedIn = plugged }
            if minutesRemaining != newRemaining { minutesRemaining = newRemaining }

            if didInitialRead && plugged != wasPlugged {
                onEvent?(plugged ? .pluggedIn(level: newLevel) : .unplugged(level: newLevel))
            }
            let threshold = Int(AppSettings.shared.lowBatteryThreshold)
            if plugged || newLevel > threshold {
                lowNotified = false
            } else if !lowNotified && newLevel <= threshold {
                lowNotified = true
                onEvent?(.lowBattery(level: newLevel))
            }
            break
        }
        if hasBattery != found { hasBattery = found }
        didInitialRead = true
    }
}
