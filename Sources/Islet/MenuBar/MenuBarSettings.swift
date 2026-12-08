import SwiftUI

struct MenuBarSettings: View {
    @Bindable var settings: AppSettings
    let hider: MenuBarHider
    @State private var extras: [MenuBarExtra] = []
    @State private var trusted = AXIsProcessTrusted()

    var body: some View {
        Form {
            if hider.macOSManaged {
                managedByMacOS
            } else {
                classic
            }
            iconList
        }
        .formStyle(.grouped)
        .onAppear(perform: reload)
    }

    // MARK: macOS 27

    @ViewBuilder
    private var managedByMacOS: some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                Label("Bu macOS sürümünde gizlemeyi macOS yapıyor", systemImage: "menubar.arrow.up.rectangle")
                    .font(.headline)
                Text("Sığmayan simgeler sağdaki « düğmesinin içine toplanır. Hangi simgenin her zaman görüneceğini, yer olursa görüneceğini ya da hiç görünmeyeceğini macOS'un Menü Çubuğu ayarlarında seçersin. Islet'in eski ‹ │ yöntemi bu sürümde çalışmadığı için kapatıldı; simgeleri sürüklemen gerekmez.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                VStack(alignment: .leading, spacing: 4) {
                    step(1, "Aşağıdaki düğmeyle Sistem Ayarları › Menü Çubuğu'nu aç.")
                    step(2, "\"Menü Çubuğunda İzin Ver\" listesinde gizlemek istediğin uygulamayı kapat.")
                    step(3, "Denetim Merkezi öğeleri (Wi‑Fi, pil, ses…) için \"Yer İzin Verirse\" ya da \"Menü Çubuğunda Gösterme\"yi seç.")
                }
                Button("Sistem Ayarları › Menü Çubuğu…") { MenuBarHider.openSystemMenuBarSettings() }
                    .buttonStyle(.borderedProminent)
            }
            .padding(.vertical, 4)
        }

        Section {
            Toggle("Kısayolla « gizli simgeleri aç", isOn: $settings.menuBarHiderEnabled)
            if settings.menuBarHiderEnabled {
                LabeledContent("Kısayol") {
                    ShortcutRecorder(keyCode: $settings.menuBarHotKeyCode, modifiers: $settings.menuBarHotKeyMods) { recording in
                        hider.pauseHotKey(recording)
                    }
                }
                if hider.hotKeyTaken {
                    Label("Bu kısayolu başka bir uygulama kullanıyor.", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }
        } footer: {
            Text("Kısayola basınca Islet, macOS'un « düğmesine senin yerine tıklar.")
        }
    }

    private func step(_ number: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text("\(number)")
                .font(.caption.weight(.bold))
                .frame(width: 18, height: 18)
                .background(Circle().fill(.quaternary))
            Text(text)
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: Older macOS

    @ViewBuilder
    private var classic: some View {
        Section {
            Toggle("Menü çubuğu simgelerini gizle", isOn: $settings.menuBarHiderEnabled)
            if settings.menuBarHiderEnabled {
                HStack {
                    Label(hider.collapsed ? "Simgeler gizli" : "Simgeler görünüyor",
                          systemImage: hider.collapsed ? "eye.slash" : "eye")
                    Spacer()
                    Button(hider.collapsed ? "Göster" : "Gizle") { hider.toggle() }
                }
            }
        } footer: {
            Text("Menü çubuğuna bir ‹ oku ve bir │ çizgisi eklenir. Gizlemek istediğin simgeleri ⌘ tuşunu basılı tutarak çizginin soluna sürükle; oka tıklayınca hepsi gizlenir ya da görünür. Sağ tık ya da ⌥ tıklama bu ayarları açar.")
        }

        if settings.menuBarHiderEnabled {
            switch hider.problem {
            case .none:
                EmptyView()
            case .misplaced:
                Section {
                    Label("│ çizgisi okun sağında kalmış. ⌘ ile sürükleyip okun soluna al; yoksa yanlış simgeler gizlenir.",
                          systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                }
            case .refusedByMacOS:
                Section {
                    Label("Bu macOS sürümü geniş ayırıcıyı ekrandan kaldırıyor, bu yüzden gizleme yapılamadı. macOS'un kendi ayarlarından her uygulamanın simgesini tek tek gizleyebilirsin.",
                          systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Button("Sistem Ayarları › Menü Çubuğu…") { MenuBarHider.openSystemMenuBarSettings() }
                }
            }

            Section("Davranış") {
                Picker("Gösterdikten sonra", selection: $settings.menuBarAutoCollapseSeconds) {
                    Text("5 sn sonra gizle").tag(5)
                    Text("10 sn sonra gizle").tag(10)
                    Text("30 sn sonra gizle").tag(30)
                    Text("1 dk sonra gizle").tag(60)
                    Text("Kendiliğinden gizleme").tag(0)
                }
                Toggle("Islet açılınca gizle", isOn: $settings.menuBarCollapseOnLaunch)
                LabeledContent("Kısayol") {
                    ShortcutRecorder(keyCode: $settings.menuBarHotKeyCode, modifiers: $settings.menuBarHotKeyMods) { recording in
                        hider.pauseHotKey(recording)
                    }
                }
                if hider.hotKeyTaken {
                    Label("Bu kısayolu başka bir uygulama kullanıyor.", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }

            Section {
                Button("Sistem Ayarları › Menü Çubuğu…") { MenuBarHider.openSystemMenuBarSettings() }
            } footer: {
                Text("İşaretçi menü çubuğundayken simgeler kendiliğinden gizlenmez. Kontrol Merkezi gibi macOS'un kendi öğeleri de oradan yönetilir.")
            }
        }
    }

    // MARK: Icons

    @ViewBuilder
    private var iconList: some View {
        Section {
            if !trusted {
                Label("Simgeleri listelemek için Islet'e Erişilebilirlik izni ver.", systemImage: "hand.raised")
                    .foregroundStyle(.secondary)
            } else if extras.isEmpty {
                Text("Uygulama simgesi bulunamadı.")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(extras) { extra in
                    HStack(spacing: 10) {
                        if let icon = extra.icon {
                            Image(nsImage: icon)
                                .resizable()
                                .frame(width: 22, height: 22)
                        }
                        VStack(alignment: .leading, spacing: 1) {
                            Text(extra.appName)
                            if !extra.detail.isEmpty {
                                Text(extra.detail)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                        Spacer()
                        Button("Aç") { MenuBarExtras.press(extra) }
                    }
                }
            }
        } header: {
            HStack {
                Text("Menü çubuğundaki uygulamalar")
                Spacer()
                Button {
                    reload()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.borderless)
                .help("Yenile")
            }
        } footer: {
            Text("« içine gizlenmiş olsalar da \"Aç\" o simgenin menüsünü açar. Islet'in kendi simgeleri listede yok.")
        }
    }

    private func reload() {
        trusted = AXIsProcessTrusted()
        extras = MenuBarExtras.list()
    }
}
