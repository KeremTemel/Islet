import AppKit
import SwiftUI

extension LineController {
    /// First run: carry over Tendedero's choices if it was set up on this Mac, otherwise ask the
    /// same two questions it asks.
    func askOnboardingIfNeeded() {
        guard settings.lineEnabled, !settings.lineAskedOnboarding else { return }
        settings.lineAskedOnboarding = true

        if let tendedero = UserDefaults(suiteName: "app.tendedero.Tendedero"),
           tendedero.object(forKey: "inboxOffered") != nil || tendedero.object(forKey: "copyingOffered") != nil {
            settings.lineHandleScreenshots = tendedero.bool(forKey: "inboxEnabled")
            settings.lineClipImages = tendedero.bool(forKey: "clipboardEnabled")
            settings.lineClipText = tendedero.bool(forKey: "clipboardTextEnabled")
            settings.lineClipLinks = tendedero.bool(forKey: "clipboardLinksEnabled")
            peek(for: 3)
            return
        }

        NSApp.activate(ignoringOtherApps: true)
        let shots = NSAlert()
        shots.messageText = "Ekran görüntülerini Islet yönetsin mi?"
        shots.informativeText = "Ekran görüntüleri, kayan küçük resim olmadan anında ipin üzerine asılacak ve Masaüstünüzde birikmeyecek. Saklamak için bir klasöre sürükleyin ya da çarpı ile silin. Bunu Ayarlar › Çamaşır İpi’nden kapatabilirsiniz; Islet kapandığında ayarlarınız geri gelir."
        shots.addButton(withTitle: "Etkinleştir")
        shots.addButton(withTitle: "Şimdi değil")
        if shots.runModal() == .alertFirstButtonReturn { settings.lineHandleScreenshots = true }

        let copies = NSAlert()
        copies.messageText = "Kopyaladıklarını da as?"
        copies.informativeText = "Kopyaladığınız görseller, metinler ve bağlantılar da ipe asılabilir: metin bir not olarak, bağlantı sitesiyle birlikte. Hepsi bu Mac’te kalır ve parola alanlarından hiçbir şey saklanmaz."
        copies.addButton(withTitle: "Etkinleştir")
        copies.addButton(withTitle: "Şimdi değil")
        if copies.runModal() == .alertFirstButtonReturn {
            settings.lineClipImages = true
            settings.lineClipText = true
            settings.lineClipLinks = true
        }
    }
}

struct LineSettings: View {
    @Bindable var settings: AppSettings
    let line: LineController

    private static let counts = [5, 10, 15, 20, 30, 50]

    var body: some View {
        Form {
            Section {
                Toggle("Çamaşır ipi", isOn: $settings.lineEnabled)
                if settings.lineEnabled {
                    LabeledContent(line.store.isEmpty ? "İp boş" : "İpte \(line.store.count) tane") {
                        HStack {
                            Button(line.state.down ? "İpi gizle" : "İpi göster") { line.toggle() }
                            Button("Hepsini indir") { line.takeDownAll() }.disabled(line.store.isEmpty)
                            if line.store.canHangBack {
                                Button("Geri as") { line.hangBack() }
                            }
                        }
                    }
                }
            } footer: {
                Text("Son ekran görüntülerin ve kopyaladıkların menü çubuğunun hemen altındaki ipe asılır. En yenisi sağda durur; sürükleyip istediğin yere bırakabilirsin.")
            }

            if settings.lineEnabled {
                Section {
                    Picker("İpte kaç tane", selection: $settings.lineMaxItems) {
                        ForEach(Self.counts, id: \.self) { Text("\($0) tane").tag($0) }
                        Text("Sığdığı kadar").tag(0)
                    }
                } footer: {
                    Text(settings.lineHandleScreenshots
                         ? "Sınır dolunca en eski (sabitlenmemiş) olan ipten düşer ve Islet’in kaydettiği dosyası Çöp Kutusu’na gider. Örneğin 10 seçiliyken 11. ekran görüntüsü gelince ilki silinir."
                         : "Sınır dolunca en eski (sabitlenmemiş) olan ipten düşer. Dosyasının da silinmesi için “Ekran görüntülerini yönet”i aç.")
                }

                Section {
                    Toggle("Yeni bir şey asıldığında", isOn: $settings.lineRevealOnNew)
                    Toggle("İşaretçi menü çubuğunda durduğunda", isOn: $settings.lineRevealOnMenuBar)
                    LabeledContent("Kısayol") {
                        ShortcutRecorder(keyCode: $settings.lineHotKeyCode, modifiers: $settings.lineHotKeyMods) { recording in
                            line.pauseHotKey(recording)
                        }
                    }
                    if line.state.hotKeyTaken {
                        Label("Bu kısayolu başka bir uygulama kullanıyor. Tendedero açıksa kapat ya da başka bir kısayol seç.",
                              systemImage: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                    Picker("Kısayolla açılınca", selection: $settings.lineHoldSeconds) {
                        Text("10 sn dokunulmazsa kapanır").tag(10)
                        Text("20 sn dokunulmazsa kapanır").tag(20)
                        Text("45 sn dokunulmazsa kapanır").tag(45)
                        Text("2 dk dokunulmazsa kapanır").tag(120)
                        Text("Ben kapatana dek açık").tag(0)
                    }
                } header: {
                    Text("İpi indir")
                } footer: {
                    Text("Escape iptal eder. Sil kısayolu kaldırır. İşaretçi menü çubuğunda dururken açılan ip, kullanılmazsa birkaç saniyede kendiliğinden toplanır.")
                }

                Section {
                    LabeledContent("Tümünü sil") {
                        ShortcutRecorder(keyCode: $settings.lineClearHotKeyCode, modifiers: $settings.lineClearHotKeyMods) { recording in
                            line.pauseHotKey(recording)
                        }
                    }
                    if line.state.clearHotKeyTaken {
                        Label("Bu kısayolu başka bir uygulama kullanıyor; başka bir kısayol seç.", systemImage: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                } header: {
                    Text("Temizle")
                } footer: {
                    Text("Sabitlenmemiş her şeyi ipten indirir; Islet’in kaydettiği dosyalar Çöp Kutusu’na gider. İpin sağ ucundaki ↩ düğmesi ya da “Geri as” hepsini geri getirir. İpin sağ ucundaki çöp kutusu düğmesi de aynı işi yapar.")
                }

                Section("Görünüm") {
                    Picker("Boyut", selection: $settings.lineSize) {
                        ForEach(LineSize.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    Toggle("Üzerine gelince büyüt", isOn: $settings.lineZoomOnHover)
                    Toggle("Tam ekran uygulamaların üzerinde", isOn: $settings.lineOverFullScreen)
                    Toggle("Sesler", isOn: $settings.lineSounds)
                }

                Section {
                    Toggle("Ekran görüntüleri", isOn: $settings.lineScreenshots)
                    Toggle("Ekran kayıtları", isOn: $settings.lineRecordings)
                    Toggle(isOn: $settings.lineHandleScreenshots) {
                        caption("Ekran görüntülerini yönet", "Ekran görüntüleri anında asılır ve Masaüstünü atlar")
                    }
                    Toggle(isOn: $settings.lineCopyScreenshots) {
                        caption("Her ekran görüntüsünü kopyala", "Her yeni ekran görüntüsü asılırken panoya kopyalanır")
                    }
                    if line.state.screenshotStatus == .denied {
                        HStack {
                            Label("Klasöre erişim izni gerekli", systemImage: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange)
                            Spacer()
                            Button("İzin ver…") {
                                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_FilesAndFolders")!)
                            }
                        }
                    }
                    Button("Ekran görüntüleri klasörünü aç") {
                        let folder = ScreencapturePrefs.location
                        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                        NSWorkspace.shared.open(folder)
                    }
                } header: {
                    Text("Ekran görüntüleri")
                } footer: {
                    Text(settings.lineHandleScreenshots
                         ? "Yeni ekran görüntüleri Islet’in klasörüne kaydedilir. Islet kapandığında macOS ayarların geri gelir."
                         : "Ekran görüntüleri macOS’un kaydettiği yerde kalır: \(ScreencapturePrefs.location.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))")
                }

                Section {
                    Toggle(isOn: $settings.lineClipImages) { caption("Görseller", "Kopyaladığınız görseller de ipe asılır") }
                    Toggle(isOn: $settings.lineClipText) { caption("Metin", "Kopyaladığınız metin de ipe asılır") }
                    Toggle(isOn: $settings.lineClipLinks) { caption("Bağlantılar", "Kopyaladığınız bağlantılar da ipe asılır") }
                } header: {
                    Text("Kopyaladıklarını as")
                } footer: {
                    Text("Hepsi bu Mac’te kalır ve parola alanlarından hiçbir şey saklanmaz.")
                }

                Section {
                    ForEach(settings.lineFolders, id: \.self) { path in
                        HStack {
                            Image(systemName: "folder.fill").foregroundStyle(.blue)
                            Text((path as NSString).lastPathComponent)
                            Text(path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                                .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                            Spacer()
                            Button {
                                settings.lineFolders.removeAll { $0 == path }
                            } label: {
                                Image(systemName: "minus.circle.fill").foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    Button("Klasör ekle…") { addFolder() }
                } header: {
                    Text("Klasörleri de izle")
                } footer: {
                    Text("Bu klasöre kaydedilen yeni görseller ipe asılır.")
                }
            }
        }
        .formStyle(.grouped)
    }

    private func caption(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
            Text(detail).font(.caption).foregroundStyle(.secondary)
        }
    }

    private func addFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.prompt = "Ekle"
        guard panel.runModal() == .OK else { return }
        for url in panel.urls where !settings.lineFolders.contains(url.path) {
            settings.lineFolders.append(url.path)
        }
    }
}
