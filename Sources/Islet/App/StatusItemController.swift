import AppKit

@MainActor
final class StatusItemController: NSObject, NSMenuDelegate {
    private var item: NSStatusItem?
    private let settings: AppSettings
    private let onToggle: () -> Void
    private let onSettings: () -> Void
    private let onPortal: () -> Void
    private let onLockPreview: () -> Void
    private let line: LineController
    private let model: AppModel

    init(settings: AppSettings, model: AppModel, line: LineController, onToggle: @escaping () -> Void, onSettings: @escaping () -> Void,
         onPortal: @escaping () -> Void, onLockPreview: @escaping () -> Void) {
        self.settings = settings
        self.model = model
        self.line = line
        self.onToggle = onToggle
        self.onSettings = onSettings
        self.onPortal = onPortal
        self.onLockPreview = onLockPreview
        super.init()
    }

    func setVisible(_ visible: Bool) {
        if visible, item == nil {
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            item.button?.image = NSImage(systemSymbolName: "capsule.portrait.tophalf.filled", accessibilityDescription: "Islet")
                ?? NSImage(systemSymbolName: "capsule.fill", accessibilityDescription: "Islet")
            item.button?.image?.isTemplate = true
            let menu = NSMenu()
            menu.delegate = self
            item.menu = menu
            self.item = item
        } else if !visible, let item {
            NSStatusBar.system.removeStatusItem(item)
            self.item = nil
        }
    }

    /// Rebuilt every time it opens so check marks follow the current settings.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        add(menu, "Adayı Aç / Kapat", #selector(toggle))
        if settings.portalEnabled {
            add(menu, "Portal", #selector(portal), symbol: "hurricane")
        }
        if settings.lineEnabled {
            let toggle = add(menu, line.isShown ? "İpi gizle" : "İpi göster", #selector(toggleLine), symbol: "tshirt.fill")
            if settings.lineHotKeyCode >= 0 {
                toggle.keyEquivalent = HotKeyCenter.keyName(settings.lineHotKeyCode).lowercased()
                toggle.keyEquivalentModifierMask = Self.cocoaModifiers(settings.lineHotKeyMods)
            }
            let count = line.store.count
            let info = add(menu, count == 0 ? "İp boş" : "İpte \(count) tane", nil)
            info.isEnabled = false
            if line.store.canHangBack { add(menu, "Geri as", #selector(hangBack)) }
            if count > 0 {
                add(menu, "Hepsini indir", #selector(takeDownAll))
                let clear = add(menu, "Tümünü sil", #selector(deleteAll))
                if settings.lineClearHotKeyCode >= 0 {
                    clear.keyEquivalent = settings.lineClearHotKeyCode == 51 ? "\u{8}" : HotKeyCenter.keyName(settings.lineClearHotKeyCode).lowercased()
                    clear.keyEquivalentModifierMask = Self.cocoaModifiers(settings.lineClearHotKeyMods)
                }
            }
        }
        menu.addItem(.separator())

        let coffee = NSMenu()
        let awake = model.keepAwake
        if awake.isActive {
            add(coffee, awake.remainingText(), nil).isEnabled = false
            if awake.until != nil {
                for minutes in [15, 30, 60] {
                    add(coffee, "+ \(CoffeeDuration.title(minutes: minutes))", #selector(extendCoffee(_:))).tag = minutes
                }
            }
            coffee.addItem(.separator())
            add(coffee, "Kapat", #selector(stopCoffee))
        } else {
            for duration in CoffeeDuration.allCases {
                add(coffee, duration.title, #selector(startCoffee(_:))).tag = duration.rawValue
            }
        }
        let coffeeItem = add(menu, "Kahve Modu", nil, symbol: awake.isActive ? "cup.and.heat.waves.fill" : "cup.and.saucer")
        coffeeItem.submenu = coffee
        coffeeItem.state = awake.isActive ? .on : .off
        let lock = add(menu, model.keyLock.isLocked ? "Klavye Kilidini Aç" : "Klavyeyi Kilitle", #selector(toggleKeyLock), symbol: "keyboard")
        if settings.keyLockHotKeyCode >= 0 {
            lock.keyEquivalent = HotKeyCenter.keyName(settings.keyLockHotKeyCode).lowercased()
            lock.keyEquivalentModifierMask = Self.cocoaModifiers(settings.keyLockHotKeyMods)
        }
        let face = model.faceUnlock
        face.refresh()
        let faceItem = add(menu, "Yüzle Kilit Açma", #selector(toggleFaceUnlock), symbol: "faceid")
        if face.hasTemplate && face.hasPassword {
            faceItem.state = settings.faceUnlockEnabled ? .on : .off
            faceItem.toolTip = settings.faceUnlockEnabled ? "Açık: kilitliyken kamera yüzüne bakar. Tıkla, kapansın." : "Kapalı: kilitliyken kamera açılmaz. Tıkla, açılsın."
        } else {
            // Not set up yet: take them to where it's set up.
            faceItem.title = "Yüzle Kilit Açma: kur…"
            faceItem.action = #selector(openFaceSettings)
        }
        add(menu, "Bekleme Modu", #selector(showStandby), symbol: "clock")
        add(menu, "Uygulama Temizleyici…", #selector(openCleaner), symbol: "trash")
        menu.addItem(.separator())

        let effects = NSMenu()
        for kind in ScreenEffectKind.allCases {
            let entry = add(effects, kind.title, #selector(effect(_:)), symbol: kind.symbol)
            entry.representedObject = kind.rawValue
            entry.state = settings.effectActive && settings.effectKind == kind ? .on : .off
        }
        effects.addItem(.separator())
        add(effects, "Durdur", #selector(stopEffect)).isEnabled = settings.effectActive
        let effectsItem = add(menu, "Ekran Efektleri", nil, symbol: "snowflake")
        effectsItem.submenu = effects

        let wallpaper = add(menu, "Canlı Duvar Kâğıdı", #selector(toggleWallpaper), symbol: "photo.on.rectangle.angled")
        wallpaper.state = settings.wallpaperEnabled ? .on : .off
        add(menu, "Kilit Ekranını Önizle", #selector(lockPreview), symbol: "lock.fill")

        menu.addItem(.separator())
        add(menu, "Ayarlar…", #selector(openSettings), key: ",")
        add(menu, "Islet'ten Çık", #selector(quit), key: "q")
    }

    @discardableResult
    private func add(_ menu: NSMenu, _ title: String, _ action: Selector?, symbol: String? = nil, key: String = "") -> NSMenuItem {
        let entry = NSMenuItem(title: title, action: action, keyEquivalent: key)
        entry.target = action == nil ? nil : self
        if let symbol { entry.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
        menu.addItem(entry)
        return entry
    }

    @objc private func toggle() { onToggle() }
    @objc private func toggleLine() { line.toggle() }
    @objc private func hangBack() { line.hangBack() }
    @objc private func takeDownAll() { line.takeDownAll() }
    @objc private func deleteAll() { line.deleteAll() }
    @objc private func startCoffee(_ sender: NSMenuItem) { model.keepAwake.enable(minutes: sender.tag) }
    @objc private func extendCoffee(_ sender: NSMenuItem) { model.keepAwake.extend(minutes: sender.tag) }
    @objc private func stopCoffee() { model.keepAwake.disable() }
    @objc private func toggleKeyLock() { model.keyLock.toggle() }
    @objc private func showStandby() { model.standby.show() }
    @objc private func openCleaner() { model.openSettings(.cleaner) }
    @objc private func toggleFaceUnlock() { settings.faceUnlockEnabled.toggle() }
    @objc private func openFaceSettings() { model.openSettings(.lockScreen) }

    private static func cocoaModifiers(_ carbon: Int) -> NSEvent.ModifierFlags {
        var flags: NSEvent.ModifierFlags = []
        if carbon & 4096 != 0 { flags.insert(.control) }
        if carbon & 2048 != 0 { flags.insert(.option) }
        if carbon & 512 != 0 { flags.insert(.shift) }
        if carbon & 256 != 0 { flags.insert(.command) }
        return flags
    }
    @objc private func openSettings() { onSettings() }
    @objc private func portal() { onPortal() }
    @objc private func lockPreview() { onLockPreview() }
    @objc private func toggleWallpaper() { settings.wallpaperEnabled.toggle() }
    @objc private func stopEffect() { settings.effectActive = false }
    @objc private func quit() { NSApp.terminate(nil) }

    @objc private func effect(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let kind = ScreenEffectKind(rawValue: raw) else { return }
        if settings.effectActive && settings.effectKind == kind {
            settings.effectActive = false
        } else {
            settings.effectKind = kind
            settings.effectActive = true
        }
    }
}
