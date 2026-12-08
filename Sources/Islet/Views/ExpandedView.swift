import SwiftUI

struct ExpandedView: View {
    let vm: NotchViewModel
    let ear: CGFloat
    let notchWidth: CGFloat
    let notchHeight: CGFloat

    private var visibleTabs: [NotchTab] {
        NotchTab.allCases.filter { tab in
            switch tab {
            case .tray: vm.settings.trayEnabled
            case .clipboard: vm.settings.clipboardHistoryEnabled
            case .portal: vm.settings.portalEnabled
            case .agents: vm.settings.agentsEnabled
            default: true
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Group {
                if vm.showWeather {
                    WeatherCard(weather: vm.app.weather, settings: vm.settings) { vm.collapse(); vm.app.openSettings(.weather) }
                } else {
                switch vm.tab {
                case .home: HomeView(vm: vm)
                case .agents: AgentsTabView(hub: vm.app.agents) { vm.collapse(); vm.app.openSettings(.agents) }
                case .prompter: TeleprompterView(vm: vm)
                case .portal: PortalTabView(vm: vm)
                case .tray: TrayView(vm: vm)
                case .timer: TimerTabView(timer: vm.app.timer, settings: vm.settings)
                case .notes: NotesView(settings: vm.settings)
                case .clipboard: ClipboardView(store: vm.app.clipboard)
                }
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 10)
            .padding(.bottom, 14)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .transition(.opacity)
            .id(vm.showWeather ? "weather" : vm.tab.rawValue)
        }
    }

    private var header: some View {
        HStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(visibleTabs) { tab in
                    IslandIconButton(symbol: tab.symbol, size: 12, isActive: vm.tab == tab, help: tab.title) {
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { vm.tab = tab }
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.leading, 12)
            .frame(width: ear)

            Color.clear.frame(width: notchWidth)

            HStack(spacing: 4) {
                Spacer(minLength: 0)
                if vm.settings.showBatteryInHeader && vm.app.battery.hasBattery {
                    HStack(spacing: 5) {
                        Text("%\(vm.app.battery.level)")
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(Color.notchSecondary)
                        BatteryGlyph(level: vm.app.battery.level, charging: vm.app.battery.isCharging || vm.app.battery.isPluggedIn, width: 22)
                    }
                    .padding(.trailing, 4)
                    .help(batteryHelp)
                }
                if vm.settings.weatherEnabled {
                    WeatherHeaderButton(vm: vm)
                }
                EffectsMenuButton(settings: vm.settings)
                IslandIconButton(
                    symbol: vm.app.keepAwake.isActive ? "cup.and.heat.waves.fill" : "cup.and.saucer",
                    size: 12, tint: vm.app.keepAwake.isActive ? .isletOrange : .white,
                    help: vm.app.keepAwake.isActive
                        ? "Kahve modu: \(vm.app.keepAwake.remainingText()) · sağ tık: süre"
                        : "Kahve modu (\(CoffeeDuration.title(minutes: vm.settings.coffeeDefaultMinutes).lowercased())) · sağ tık: süre"
                ) {
                    vm.app.keepAwake.toggle()
                }
                .contextMenu {
                    if vm.app.keepAwake.isActive {
                        Text(vm.app.keepAwake.remainingText())
                        if vm.app.keepAwake.until != nil {
                            ForEach([15, 30, 60], id: \.self) { m in
                                Button("+ \(CoffeeDuration.title(minutes: m))") { vm.app.keepAwake.extend(minutes: m) }
                            }
                        }
                        Button("Kapat") { vm.app.keepAwake.disable() }
                    } else {
                        ForEach(CoffeeDuration.allCases) { d in
                            Button(d.title) { vm.app.keepAwake.enable(minutes: d.rawValue) }
                        }
                    }
                    Divider()
                    Button("Klavyeyi kilitle") { vm.app.keyLock.lock() }
                    if vm.app.faceUnlock.hasTemplate && vm.app.faceUnlock.hasPassword {
                        Button(vm.settings.faceUnlockEnabled ? "Yüzle kilit açmayı kapat" : "Yüzle kilit açmayı aç") {
                            vm.settings.faceUnlockEnabled.toggle()
                        }
                    }
                    Button("Bekleme modu") {
                        vm.collapse()
                        vm.app.standby.show()
                    }
                }
                IslandIconButton(symbol: "gearshape.fill", size: 12, help: "Ayarlar") {
                    vm.collapse()
                    vm.app.openSettings(nil)
                }
            }
            .padding(.trailing, 12)
            .frame(width: ear)
        }
        .frame(height: notchHeight)
    }

    private var batteryHelp: String {
        let b = vm.app.battery
        if b.isPluggedIn { return b.isCharging ? "Şarj oluyor" : "Güç adaptörüne bağlı" }
        if let m = b.minutesRemaining { return "Kalan: \(m / 60) sa \(m % 60) dk" }
        return "Pil"
    }
}

struct HomeView: View {
    let vm: NotchViewModel

    var body: some View {
        switch vm.settings.homeLayout {
        case .duo:
            HStack(spacing: 12) {
                NowPlayingCard(media: vm.app.media, settings: vm.settings, lyrics: vm.app.lyrics, outputs: vm.app.outputs)
                    .frame(maxWidth: .infinity)
                if vm.settings.calendarEnabled {
                    Rectangle().fill(Color.white.opacity(0.08)).frame(width: 1).padding(.vertical, 6)
                    CalendarCard(calendar: vm.app.calendar, weather: vm.settings.weatherEnabled ? vm.app.weather : nil,
                                 onEditing: { vm.setEditing($0) })
                        .frame(width: 210)
                }
            }
        case .nowPlaying:
            NowPlayingCard(media: vm.app.media, settings: vm.settings, large: true, lyrics: vm.app.lyrics, outputs: vm.app.outputs)
        case .calendar:
            CalendarFullView(calendar: vm.app.calendar, weather: vm.settings.weatherEnabled ? vm.app.weather : nil,
                             onEditing: { vm.setEditing($0) })
        }
    }
}

/// Header button: click toggles the screen effect, the menu picks which one.
struct EffectsMenuButton: View {
    let settings: AppSettings
    @State private var hovering = false

    var body: some View {
        Menu {
            ForEach(ScreenEffectKind.allCases, id: \.self) { kind in
                Button {
                    if settings.effectActive && settings.effectKind == kind {
                        settings.effectActive = false
                    } else {
                        settings.effectKind = kind
                        settings.effectActive = true
                    }
                } label: {
                    Label(kind.title, systemImage: settings.effectActive && settings.effectKind == kind ? "checkmark" : kind.symbol)
                }
            }
            if settings.effectActive {
                Divider()
                Button("Efekti durdur") { settings.effectActive = false }
            }
        } label: {
            Image(systemName: settings.effectActive ? settings.effectKind.symbol : "snowflake")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(settings.effectActive ? Color.portalCyan : Color.white.opacity(hovering ? 1 : 0.75))
                .frame(width: 26, height: 26)
                .background(Circle().fill(Color.white.opacity(settings.effectActive ? 0.18 : (hovering ? 0.1 : 0))))
                .contentShape(Circle())
        } primaryAction: {
            settings.effectActive.toggle()
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .onHover { hovering = $0 }
        .help(settings.effectActive ? "Ekran efekti: \(settings.effectKind.title)" : "Ekran efektleri")
    }
}
