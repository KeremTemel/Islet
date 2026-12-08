import AppKit
import SwiftUI

/// Settings for the coffee mode and the keyboard lock.
struct ToolsSettings: View {
    @Bindable var settings: AppSettings
    let keepAwake: KeepAwakeService
    let keyLock: KeyboardLock

    var body: some View {
        Form {
            coffee
            keyboard
        }
        .formStyle(.grouped)
    }

    // MARK: Coffee

    @ViewBuilder
    private var coffee: some View {
        Section {
            HStack(spacing: 14) {
                Image(systemName: keepAwake.isActive ? "cup.and.heat.waves.fill" : "cup.and.saucer.fill")
                    .font(.system(size: 26))
                    .foregroundStyle(keepAwake.isActive ? Color.orange : Color.secondary)
                    .frame(width: 40)
                    .symbolEffect(.pulse, isActive: keepAwake.isActive)
                VStack(alignment: .leading, spacing: 2) {
                    Text(keepAwake.isActive ? "Kahve modu açık" : "Kahve modu kapalı").font(.headline)
                    TimelineView(.periodic(from: .now, by: 15)) { context in
                        Text(keepAwake.isActive ? keepAwake.remainingText(at: context.date) : "Mac boşta kalınca uyuyabilir")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if keepAwake.isActive {
                    if keepAwake.until != nil {
                        Menu("Süre ekle") {
                            ForEach([15, 30, 60, 120], id: \.self) { m in
                                Button("+ \(CoffeeDuration.title(minutes: m))") { keepAwake.extend(minutes: m) }
                            }
                        }
                        .fixedSize()
                    }
                    Button("Kapat") { keepAwake.disable() }
                } else {
                    Menu {
                        ForEach(CoffeeDuration.allCases) { d in
                            Button(d.title) { keepAwake.enable(minutes: d.rawValue) }
                        }
                    } label: {
                        Text("Aç")
                    } primaryAction: {
                        keepAwake.enable(minutes: settings.coffeeDefaultMinutes)
                    }
                    .fixedSize()
                }
            }
            .padding(.vertical, 4)
        } header: {
            Text("Kahve modu")
        } footer: {
            Text("Açıkken Mac boşta kaldığı için uyumaz. Kapağı kapatmak veya Apple menüsünden Uyut demek yine uyutur. Islet yeniden açılırsa kaldığı yerden sürer.")
        }

        Section("Kahve modu ayarları") {
            Picker("Fincana tıklayınca", selection: $settings.coffeeDefaultMinutes) {
                ForEach(CoffeeDuration.allCases) { Text($0.title).tag($0.rawValue) }
            }
            Toggle("Ekranı da açık tut", isOn: $settings.coffeeKeepDisplay)
            Toggle("Ekran koruyucuyu ve otomatik kilidi engelle", isOn: $settings.coffeePreventLock)
                .disabled(!settings.coffeeKeepDisplay)
            Toggle("Şarja takılıyken kendiliğinden aç", isOn: $settings.coffeeWhilePluggedIn)
            Picker("Pil şu seviyenin altına inince kapat", selection: $settings.coffeeBatteryFloor) {
                Text("Hiçbir zaman").tag(0)
                ForEach([5, 10, 20, 30, 50], id: \.self) { Text("%\($0)").tag($0) }
            }
            Toggle("Islet yeniden açılınca kaldığı yerden sürsün", isOn: $settings.coffeeResume)
            Toggle("Açılıp kapanınca adada göster", isOn: $settings.coffeeShowInNotch)
            LabeledContent("Kısayol") {
                ShortcutRecorder(keyCode: $settings.coffeeHotKeyCode, modifiers: $settings.coffeeHotKeyMods) { recording in
                    if recording { HotKeyCenter.shared.unregister(id: KeepAwakeService.hotKeyID) } else { keepAwake.registerHotKey() }
                }
            }
        }
    }

    // MARK: Keyboard lock

    @ViewBuilder
    private var keyboard: some View {
        Section {
            HStack(spacing: 14) {
                Image(systemName: "keyboard.fill")
                    .font(.system(size: 24))
                    .foregroundStyle(keyLock.isLocked ? Color.orange : Color.secondary)
                    .frame(width: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Klavye kilidi").font(.headline)
                    Text("Klavyeyi silerken ya da kedi üstünden geçerken tuşlar hiçbir şey yapmaz.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button(keyLock.isLocked ? "Kilidi aç" : "Şimdi kilitle") { keyLock.toggle() }
                    .buttonStyle(.borderedProminent)
                    .tint(.orange)
            }
            .padding(.vertical, 4)
            if keyLock.permissionMissing {
                HStack {
                    Label("Erişilebilirlik izni gerekli", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    Spacer()
                    Button("İzin ver") {
                        MediaKeyTap.requestPermission()
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
                    }
                }
            }
        } header: {
            Text("Klavye kilidi")
        } footer: {
            Text("Harfler, değiştirici tuşlar, ses, parlaklık ve medya tuşları engellenir. Açma kısayolu ve ekrandaki \"Kilidi aç\" düğmesi her zaman çalışır. Güç düğmesi ve Touch ID engellenemez.")
        }

        Section("Klavye kilidi ayarları") {
            LabeledContent("Kilitle / aç") {
                ShortcutRecorder(keyCode: $settings.keyLockHotKeyCode, modifiers: $settings.keyLockHotKeyMods) { keyLock.pauseHotKey($0) }
            }
            Picker("Kendiliğinden açıl", selection: $settings.keyLockAutoUnlock) {
                Text("Hiçbir zaman").tag(0)
                Text("30 saniye sonra").tag(30)
                Text("1 dakika sonra").tag(60)
                Text("2 dakika sonra").tag(120)
                Text("5 dakika sonra").tag(300)
            }
            Toggle("Fare ve trackpad tıklamalarını da engelle", isOn: $settings.keyLockPointer)
            Toggle("Kilitliyken ekranı karart", isOn: $settings.keyLockDim)
        }
    }
}
