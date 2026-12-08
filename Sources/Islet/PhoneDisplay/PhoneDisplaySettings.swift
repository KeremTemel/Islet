import AppKit
import SwiftUI

struct PhoneDisplaySettings: View {
    @Bindable var settings: AppSettings
    let service: PhoneDisplayService
    @State private var showIP = false

    var body: some View {
        Form {
            Section {
                Toggle("Mac'i iPhone'dan kullan", isOn: $settings.phoneDisplayEnabled)
                Picker("iPhone'da", selection: $settings.phoneDisplayMode) {
                    ForEach(PhoneScreenMode.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
            } footer: {
                Text("“Mac ekranını göster” açık uygulamalarınla birlikte Mac'in kendi ekranını iPhone'a getirir. “İkinci ekran ekle” Mac'in yanına boş bir ekran ekler. Sayfadaki Fare modunda parmağın imleci gezdirir: dokun = tıkla, iki parmakla dokun = sağ tık, iki parmakla kaydır = kaydır, iki parmakla aç = yakınlaştır. Alttaki çubukta klavye, ⌘ ⌥ ⌃ ⇧, kısayollar, ekran, görüntü kalitesi ve Perde var.")
            }

            if settings.phoneDisplayEnabled {
                Section {
                    Toggle("Dışarıdan erişim (Tailscale)", isOn: $settings.phoneRemoteEnabled)
                    if settings.phoneRemoteEnabled {
                        Toggle("Uzaktan erişim açıkken Mac uyumasın", isOn: $settings.phoneKeepAwake)
                        if let url = service.remoteURL, let qr = PhoneDisplayService.qrImage(for: url) {
                            HStack(alignment: .top, spacing: 14) {
                                Image(nsImage: qr)
                                    .interpolation(.none)
                                    .resizable()
                                    .frame(width: 120, height: 120)
                                    .padding(6)
                                    .background(Color.white, in: RoundedRectangle(cornerRadius: 8))
                                VStack(alignment: .leading, spacing: 6) {
                                    Text("Tailscale bulundu. iPhone'da da Tailscale açıkken bu karekodu okut; evden uzaktayken de bağlanır.")
                                    Button("Uzak bağlantıyı kopyala") {
                                        NSPasteboard.general.clearContents()
                                        NSPasteboard.general.setString(url.absoluteString, forType: .string)
                                    }
                                }
                                .font(.callout)
                            }
                        } else {
                            Label(TailscaleInfo.appInstalled ? "Tailscale kurulu ama bağlı değil. Tailscale'i açıp oturum aç." : "Tailscale bulunamadı. Mac'e ve iPhone'a Tailscale kurup aynı hesapla oturum açınca dışarıdan da bağlanabilirsin.",
                                  systemImage: "network.slash")
                                .foregroundStyle(.secondary)
                            Button("tailscale.com/download") { NSWorkspace.shared.open(URL(string: "https://tailscale.com/download")!) }
                        }
                    }
                } header: {
                    Text("Dışarıdan")
                } footer: {
                    Text("Bağlantı Tailscale'in şifreli ağından ve gizli anahtarla açılır; internete açık bir kapı açılmaz. Uyuyan ya da kapağı kapalı Mac'e ulaşılamaz. Mac kilitliyse Islet kilidi açamaz; kilitli bir Mac için macOS'un Ekran Paylaşımı'nı kullan.")
                }
            }

            if settings.phoneDisplayEnabled {
                Section("Bağlan") {
                    HStack(alignment: .top, spacing: 18) {
                        if let url = showIP ? service.ipURL : service.pairingURL, let qr = PhoneDisplayService.qrImage(for: url) {
                            Image(nsImage: qr)
                                .interpolation(.none)
                                .resizable()
                                .frame(width: 150, height: 150)
                                .padding(8)
                                .background(Color.white, in: RoundedRectangle(cornerRadius: 10))
                        }
                        VStack(alignment: .leading, spacing: 8) {
                            Text("1. iPhone ile Mac aynı Wi‑Fi'da olsun.")
                            Text("2. iPhone kamerasıyla karekodu okut, Safari'de aç.")
                            Text("3. Tam ekran için Safari'de Paylaş › Ana Ekrana Ekle.")
                            Text("4. iPhone'u yan çevir; Mac ekranı da yatay olur.")
                            Toggle("Karekodda IP adresini kullan", isOn: $showIP)
                                .font(.callout)
                                .help("iPhone “.local” adını bulamazsa bunu aç.")
                            HStack {
                                if let url = showIP ? service.ipURL : service.pairingURL {
                                    Button("Bağlantıyı kopyala") {
                                        NSPasteboard.general.clearContents()
                                        NSPasteboard.general.setString(url.absoluteString, forType: .string)
                                    }
                                }
                                Button("Yeni anahtar") { service.regenerateToken() }
                                    .help("Eski karekodla bağlanan cihazların bağlantısı kesilir.")
                            }
                        }
                        .font(.callout)
                    }
                    .padding(.vertical, 4)
                }

                Section("Durum") {
                    LabeledContent("Bağlantı") {
                        HStack(spacing: 6) {
                            Circle().fill(statusColor).frame(width: 8, height: 8)
                            Text(statusText)
                        }
                    }
                    if let size = service.displaySize {
                        LabeledContent("Mac'teki ekran", value: "\(Int(size.width)) × \(Int(size.height)) nokta · \(service.fps) kare/sn")
                    }
                    if service.needsScreenRecording {
                        HStack {
                            Label("Ekran kaydı izni gerekli", systemImage: "rectangle.dashed.badge.record")
                                .foregroundStyle(.orange)
                            Spacer()
                            Button("Ayarları aç") {
                                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
                            }
                        }
                    }
                    if service.needsAccessibility {
                        HStack {
                            Label("Dokunmalar için Erişilebilirlik izni gerekli", systemImage: "hand.tap")
                                .foregroundStyle(.orange)
                            Spacer()
                            Button("Ayarları aç") {
                                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
                            }
                        }
                    }
                }

                Section {
                    Picker("İkinci ekran alanı", selection: $settings.phoneDisplayScale) {
                        Text("Büyük yazı").tag(1.0)
                        Text("Dengeli").tag(1.3)
                        Text("Daha çok alan").tag(1.6)
                        Text("En çok alan").tag(2.0)
                    }
                    Picker("Görüntü", selection: $settings.phoneDisplayQuality) {
                        ForEach(PhoneDisplayQuality.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                } header: {
                    Text("Görünüm")
                } footer: {
                    Text("Daha çok alan seçince Mac ekranına daha çok şey sığar ama yazılar küçülür. “Keskin” daha net, “Akıcı” daha hızlıdır. İkinci ekranın yerini Sistem Ayarları › Ekranlar'dan değiştirebilirsin; iPhone ayrıldıktan 20 saniye sonra kaldırılır ve pencereler Mac'e döner.")
                }
            }
        }
        .formStyle(.grouped)
    }

    private var statusText: String {
        switch service.phase {
        case .off: "Kapalı"
        case .waiting: "iPhone bekleniyor"
        case .starting: "Ekran hazırlanıyor…"
        case .live: service.clients > 1 ? "\(service.clients) cihaz bağlı" : "iPhone bağlı"
        case .failed(let message): message
        }
    }

    private var statusColor: Color {
        switch service.phase {
        case .live: .green
        case .waiting, .starting: .yellow
        case .failed: .red
        case .off: .gray
        }
    }
}
