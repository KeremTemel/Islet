import AppKit
import Observation
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let model = AppModel()
    private lazy var vm = NotchViewModel(app: model)
    private var notch: NotchWindowController?
    private lazy var settingsWindow = SettingsWindowController(model: model)
    private var statusItem: StatusItemController?

    private let volume = VolumeService()
    private let brightness = BrightnessService()
    private let keyTap = MediaKeyTap()
    private let bluetooth = BluetoothService()
    private var permissionTimer: Timer?
    private var chimeTimer: Timer?
    private var lockObservers: [NSObjectProtocol] = []
    private var launchObserver: NSObjectProtocol?
    private lazy var lockScreen = LockScreenController(model: model, volume: volume)
    private lazy var echo = CommandEcho(settings: settings, vm: vm)
    private var warnedBrowsers: Set<String> = []

    /// Other notch apps: both islands would draw over each other and react to the same gestures.
    private static let otherNotchApps = [
        "com.henrikruscon.Alcove": "Alcove",
        "lo.cafe.NotchNook": "NotchNook",
        "theboringteam.boringnotch": "boring.notch",
    ]

    private var settings: AppSettings { model.settings }

    func applicationDidFinishLaunching(_ notification: Notification) {
        model.openSettings = { [weak self] section in self?.settingsWindow.show(section: section) }
        model.previewLockScreen = { [weak self] in self?.lockScreen.preview() }

        notch = NotchWindowController(vm: vm)

        statusItem = StatusItemController(
            settings: settings,
            model: model,
            line: model.line,
            onToggle: { [weak self] in self?.vm.toggle() },
            onSettings: { [weak self] in self?.settingsWindow.show() },
            onPortal: { [weak self] in self?.vm.expand(tab: .portal) },
            onLockPreview: { [weak self] in self?.lockScreen.preview() })
        statusItem?.setVisible(settings.showMenuBarIcon)

        startServices()
        wireEvents()
        setupKeyTap()
        scheduleHourlyChime()
        observeLockScreen()
        observeSettings()
        watchForOtherNotchApps()

        if !settings.didOnboard {
            settings.didOnboard = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
                MainActor.assumeIsolated {
                    self?.vm.enqueuePeek(NotchPeek(
                        symbol: "sparkles", tint: .isletOrange,
                        title: "Islet hazır", subtitle: "Notch'un üzerine gel veya tıkla",
                        duration: 4))
                    self?.settingsWindow.show(section: .permissions)
                }
            }
        }
    }

    private func watchForOtherNotchApps() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            MainActor.assumeIsolated {
                NSWorkspace.shared.runningApplications.forEach { self?.warnIfOtherNotchApp($0) }
            }
        }
        launchObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            MainActor.assumeIsolated { self?.warnIfOtherNotchApp(app) }
        }
    }

    private func warnIfOtherNotchApp(_ app: NSRunningApplication) {
        guard let id = app.bundleIdentifier, let name = Self.otherNotchApps[id] else { return }
        vm.enqueuePeek(NotchPeek(
            symbol: "exclamationmark.triangle.fill", tint: .isletOrange,
            title: "\(name) da açık", subtitle: "İki ada üst üste biner, birini kapat",
            duration: 6))
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        let handler = URLCommandHandler(
            vm: vm,
            openSettings: { [weak self] in self?.settingsWindow.show() },
            snapshot: { [weak self] target in
                switch target {
                case "settings": self?.settingsWindow.snapshotPNG()
                case "lockscreen": self?.lockScreen.snapshotPNG()
                default: self?.notch?.snapshotPNG()
                }
            },
            openSection: { [weak self] section in self?.settingsWindow.show(section: section) },
            previewLockScreen: { [weak self] seconds in self?.lockScreen.preview(seconds: seconds) })
        urls.forEach(handler.handle)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        settingsWindow.show()
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        model.keepAwake.suspend()
        model.keyLock.unlock()
        model.standby.close()
        model.portal.stop()
        model.line.stop()
        model.snap.stop()
        model.agents.stop()
        echo.stop()
    }

    // MARK: Tools

    private func startTools() {
        model.keepAwake.battery = model.battery
        model.keepAwake.onChange = { [weak self] active, minutes in
            guard let self, self.settings.coffeeShowInNotch else { return }
            self.vm.enqueuePeek(NotchPeek(
                symbol: active ? "cup.and.heat.waves.fill" : "cup.and.saucer",
                tint: active ? .isletOrange : .white,
                title: active ? "Kahve modu açık" : "Kahve modu kapandı",
                subtitle: active ? (minutes.map { CoffeeDuration.title(minutes: $0) } ?? "Ben kapatana kadar") : "Mac yine uykuya dalabilir",
                duration: 2.5))
        }
        model.keepAwake.start()
        model.keyLock.onChange = { [weak self] locked in
            self?.vm.enqueuePeek(NotchPeek(
                symbol: locked ? "keyboard.badge.ellipsis" : "keyboard",
                tint: locked ? .isletOrange : .white,
                title: locked ? "Klavye kilitlendi" : "Klavye açıldı",
                subtitle: locked ? "Açmak için \(HotKeyCenter.describe(keyCode: self?.settings.keyLockHotKeyCode ?? -1, modifiers: self?.settings.keyLockHotKeyMods ?? 0))" : nil,
                duration: 2.5))
        }
        model.keyLock.start()
        model.standby.start()
        model.menuBar.openSettings = { [weak self] in self?.model.openSettings(.menuBar) }
        model.menuBar.apply()
        model.faceID.start()
        model.faceUnlock.onStatus = { [weak self] status in self?.model.faceID.faceUnlockStatus(status) }
        model.faceID.onActivate = { [weak self] in self?.model.faceUnlock.lookNow() }
        model.faceUnlock.start()
        model.rug.apply()
        model.phoneDisplay.onConnected = { [weak self] connected in
            self?.vm.enqueuePeek(NotchPeek(
                symbol: connected ? "iphone.gen3.radiowaves.left.and.right" : "iphone.gen3.slash",
                tint: connected ? .isletGreen : .white,
                title: connected ? "iPhone Mac'e bağlandı" : "iPhone bağlantısı bitti",
                subtitle: connected ? "Ekran iPhone'da görünüyor" : nil,
                duration: 3))
        }
        model.phoneDisplay.apply()
        model.desktopWidgets.apply()
    }

    // MARK: Services

    private func startServices() {
        model.media.start()
        model.battery.start()
        model.calendar.start()
        model.clipboard.start()
        volume.start()
        bluetooth.start()
        model.wallpaper.start()
        model.effects.start()
        model.portal.apply()
        model.line.apply()
        model.snap.apply()
        startTools()
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            MainActor.assumeIsolated { self?.model.line.askOnboardingIfNeeded() }
        }
        lockScreen.background = { [weak self] in self?.model.wallpaper.lockBackground }
        lockScreen.start()
        model.outputs.start()
        model.weather.start()
        echo.apply()
        wireAgents()
        model.agents.apply()
    }

    private func wireAgents() {
        let hub = model.agents
        hub.onRequest = { [weak self] _ in
            guard let self else { return }
            if self.settings.agentsSound { NSSound(named: "Funk")?.play() }
            if self.settings.agentsAutoShow, self.vm.isExpanded { self.vm.tab = .agents }
        }
        hub.onFinished = { [weak self] session in
            guard let self, self.settings.agentsPeekOnDone, !self.vm.isExpanded else { return }
            self.vm.enqueuePeek(NotchPeek(symbol: "checkmark.seal.fill", tint: .isletGreen,
                                          title: "\(session.agent) bitirdi", subtitle: session.project, duration: 4))
        }
        hub.onWaiting = { [weak self] session, message in
            guard let self, self.settings.agentsPeekOnDone, !self.vm.isExpanded else { return }
            self.vm.enqueuePeek(NotchPeek(symbol: "ellipsis.bubble.fill", tint: .agentOrange,
                                          title: "\(session.agent) · \(session.project)", subtitle: message, duration: 5))
        }
    }

    private func wireEvents() {
        volume.onChange = { [weak self] level, muted in
            guard let self, self.settings.hudEnabled else { return }
            self.vm.showHUD(.volume(level: level, muted: muted))
        }

        model.media.onTrackChange = { [weak self] np, artwork in
            guard let self, self.settings.peekOnTrackChange, !self.vm.isExpanded else { return }
            self.vm.enqueuePeek(NotchPeek(
                symbol: "music.note", tint: self.model.media.accentColor, image: artwork,
                title: np.title, subtitle: np.artist, duration: 2.5))
        }

        model.battery.onEvent = { [weak self] event in
            guard let self else { return }
            self.model.keepAwake.powerChanged()
            switch event {
            case let .pluggedIn(level):
                self.model.standby.chargerConnected()
                guard self.settings.batteryNotifications else { return }
                self.vm.enqueuePeek(NotchPeek(
                    symbol: "bolt.fill", tint: .isletGreen, title: "Şarj oluyor",
                    subtitle: level >= 100 ? "Tamamen dolu" : nil,
                    trailing: .battery(level: level, charging: true)))
            case let .unplugged(level):
                guard self.settings.batteryNotifications else { return }
                self.vm.enqueuePeek(NotchPeek(
                    symbol: "battery.100percent", tint: .white, title: "Pil gücü",
                    subtitle: self.model.battery.minutesRemaining.map { "Yaklaşık \($0 / 60) sa \($0 % 60) dk" },
                    trailing: .battery(level: level, charging: false)))
            case let .lowBattery(level):
                guard self.settings.batteryNotifications else { return }
                if self.settings.lowBatterySound { NSSound(named: "Funk")?.play() }
                self.vm.enqueuePeek(NotchPeek(
                    symbol: "battery.25percent", tint: .isletRed, title: "Pil zayıf",
                    subtitle: "Şarj cihazını tak", trailing: .battery(level: level, charging: false), duration: 5))
            case let .lowPowerMode(enabled):
                guard self.settings.notifyLowPowerMode else { return }
                self.vm.enqueuePeek(NotchPeek(
                    symbol: "leaf.fill", tint: enabled ? .isletOrange : .white,
                    title: enabled ? "Düşük güç modu açık" : "Düşük güç modu kapalı",
                    trailing: .battery(level: self.model.battery.level, charging: self.model.battery.isCharging)))
            }
        }

        model.calendar.onReminder = { [weak self] event, minutes in
            guard let self else { return }
            if self.settings.eventReminderSound { NSSound(named: "Glass")?.play() }
            let title = minutes <= 0 ? "Şimdi başlıyor" : "\(minutes) dk içinde başlıyor"
            self.vm.enqueuePeek(NotchPeek(
                symbol: "calendar", tint: event.color, title: event.title, subtitle: title,
                trailing: event.meetingURL.map { .join($0) } ?? .none, duration: 8))
        }

        model.timer.onFinish = { [weak self] in
            guard let self else { return }
            if self.settings.timerSound { NSSound(named: "Hero")?.play() }
            self.vm.enqueuePeek(NotchPeek(
                symbol: "timer", tint: .isletOrange, title: "Süre doldu",
                subtitle: self.model.timer.label, duration: 6))
        }

        model.portal.addToTrayHandler = { [weak self] urls in
            self?.model.tray.add(urls)
        }
        model.portal.onArrived = { [weak self] item in
            guard let self, self.settings.portalAddToTray, self.settings.trayEnabled,
                  let url = item.url, item.kind != .link else { return }
            self.model.tray.add([url])
        }
        observeBrowserPermissions()

        bluetooth.onEvent = { [weak self] event in
            MainActor.assumeIsolated {
                guard let self, self.settings.bluetoothNotifications else { return }
                self.vm.enqueuePeek(NotchPeek(
                    symbol: event.symbol, tint: event.connected ? .white : Color.notchSecondary,
                    title: event.name, subtitle: event.connected ? "Bağlandı" : "Bağlantı kesildi",
                    trailing: event.battery.map { .battery(level: $0, charging: false) } ?? .none))
            }
        }
    }

    /// Browsers only let Islet read the playing song once "Allow JavaScript from Apple Events" is on.
    private func observeBrowserPermissions() {
        withObservationTracking {
            _ = model.media.browsersBlockingJS
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                let new = Set(self.model.media.browsersBlockingJS).subtracting(self.warnedBrowsers)
                if let name = new.first {
                    self.warnedBrowsers.formUnion(new)
                    self.vm.enqueuePeek(NotchPeek(
                        symbol: "globe", tint: .isletOrange,
                        title: "\(name) için izin gerekli",
                        subtitle: "Ayarlar › Şu An Çalan bölümüne bak", duration: 6))
                }
                self.observeBrowserPermissions()
            }
        }
    }

    // MARK: Media keys

    private func setupKeyTap() {
        keyTap.handler = { [weak self] key, fine, isDown in
            guard let self else { return false }
            return self.handleMediaKey(key, fine: fine, isDown: isDown)
        }
        tryStartKeyTap()
        // Accessibility may be granted later; keep checking quietly.
        permissionTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tryStartKeyTap() }
        }
    }

    private func tryStartKeyTap() {
        let wanted = settings.hudEnabled && settings.replaceSystemHUD
        if wanted && !keyTap.isRunning {
            keyTap.start()
        } else if !wanted && keyTap.isRunning {
            keyTap.stop()
        }
    }

    private func handleMediaKey(_ key: MediaKeyTap.Key, fine: Bool, isDown: Bool) -> Bool {
        guard settings.hudEnabled, settings.replaceSystemHUD else { return false }
        switch key {
        case .volumeUp, .volumeDown, .mute:
            guard volume.canSetVolume, let current = volume.volume else { return false }
            guard isDown else { return true }
            let step: Float = fine ? 1 / 64 : 1 / 16
            var muted = volume.isMuted
            var level = current
            switch key {
            case .volumeUp:
                if muted { volume.setMuted(false); muted = false }
                level = min(1, (current / step).rounded() * step + step)
            case .volumeDown:
                level = max(0, (current / step).rounded() * step - step)
                if level <= 0.001 && !muted { volume.setMuted(true); muted = true }
            default:
                muted.toggle()
                volume.setMuted(muted)
            }
            if key != .mute { volume.setVolume(level) }
            vm.showHUD(.volume(level: level, muted: muted))
            return true
        case .brightnessUp, .brightnessDown:
            guard let current = brightness.brightness else { return false }
            guard isDown else { return true }
            let step: Float = fine ? 1 / 64 : 1 / 16
            let level = key == .brightnessUp
                ? min(1, (current / step).rounded() * step + step)
                : max(0, (current / step).rounded() * step - step)
            brightness.setBrightness(level)
            vm.showHUD(.brightness(level: level))
            return true
        }
    }

    // MARK: Extras

    private func scheduleHourlyChime() {
        chimeTimer?.invalidate()
        let cal = Calendar.current
        guard let nextHour = cal.nextDate(after: Date(), matching: DateComponents(minute: 0, second: 0), matchingPolicy: .nextTime) else { return }
        let timer = Timer(fire: nextHour, interval: 3600, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.settings.hourlyChime else { return }
                NSSound(named: "Tink")?.play()
                let hour = Calendar.current.component(.hour, from: Date())
                self.vm.enqueuePeek(NotchPeek(
                    symbol: "bell.fill", tint: .isletOrange, title: String(format: "Saat %02d:00", hour), duration: 2.5))
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        chimeTimer = timer
    }

    private func observeLockScreen() {
        let center = DistributedNotificationCenter.default()
        let pairs: [(String, String)] = [("com.apple.screenIsLocked", "Bottle"), ("com.apple.screenIsUnlocked", "Pop")]
        for (name, sound) in pairs {
            lockObservers.append(center.addObserver(forName: Notification.Name(name), object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.model.wallpaper.setLocked(name == "com.apple.screenIsLocked")
                    guard self.settings.lockSounds else { return }
                    NSSound(named: NSSound.Name(sound))?.play()
                }
            })
        }
    }

    // MARK: Settings that need re-applying

    private func observeSettings() {
        withObservationTracking {
            _ = settings.displayChoice
            _ = settings.forceSimulatedNotch
            _ = settings.notchWidthAdjust
            _ = settings.notchHeightAdjust
            _ = settings.hideFromScreenCapture
            _ = settings.hideInFullscreen
            _ = settings.showMenuBarIcon
            _ = settings.hudEnabled
            _ = settings.replaceSystemHUD
            _ = settings.nowPlayingEnabled
            _ = settings.mediaSource
            _ = settings.calendarEnabled
            _ = settings.portalEnabled
            _ = settings.agentsEnabled
            _ = settings.echoEnabled
            _ = settings.weatherEnabled
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.notch?.reposition()
                self.statusItem?.setVisible(self.settings.showMenuBarIcon)
                self.tryStartKeyTap()
                self.model.media.poll()
                self.model.calendar.reload()
                self.model.portal.apply()
                self.model.agents.apply()
                self.echo.apply()
                self.model.weather.refresh()
                self.observeSettings()
            }
        }
    }
}
