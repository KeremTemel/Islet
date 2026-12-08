import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct WidgetSettings: View {
    @Bindable var settings: AppSettings
    let app: AppModel
    @State private var category: WidgetCategory?
    @State private var justAdded: WidgetKind?

    private var board: WidgetBoard { app.widgets }

    var body: some View {
        Form {
            Section {
                Toggle("Widget'ları masaüstünde göster", isOn: $settings.desktopWidgetsEnabled)
                Toggle("Yerlerini kilitle", isOn: $settings.desktopWidgetsLocked)
                    .disabled(!settings.desktopWidgetsEnabled)
                Picker("Görünüm", selection: $settings.desktopWidgetStyle) {
                    ForEach(DesktopWidgetStyle.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .disabled(!settings.desktopWidgetsEnabled)
            } footer: {
                Text("Masaüstü widget'ları simgelerin üstünde, pencerelerin altında durur. Arka planından tutup sürükle; bıraktığın yere hizalanır. Sağ tıkla boyutunu değiştir ya da kaldır.")
            }

            Section {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        chip(nil, title: "Tümü", symbol: "square.grid.2x2")
                        ForEach(WidgetCategory.allCases) { chip($0, title: $0.title, symbol: $0.symbol) }
                    }
                    .padding(.vertical, 2)
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150, maximum: 220), spacing: 12)], spacing: 14) {
                    ForEach(WidgetKind.allCases.filter { category == nil || $0.category == category }) { kind in
                        GalleryPreviewCell(kind: kind, app: app, added: justAdded == kind) { size in
                            board.add(kind, to: .desktop, size: size)
                            withAnimation { justAdded = kind }
                            DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
                                if justAdded == kind { withAnimation { justAdded = nil } }
                            }
                        }
                    }
                }
                .padding(.vertical, 4)
            } header: {
                Text("Galeri")
            } footer: {
                Text("Önizlemeler canlıdır. “Ekle”ye basınca masaüstüne eklenir; boyutu menüden seçebilirsin.")
            }

            placeSection(.desktop, title: "Masaüstündekiler", empty: "Masaüstünde henüz widget yok. Galeriden ekle.")
        }
        .formStyle(.grouped)
    }

    private func chip(_ value: WidgetCategory?, title: String, symbol: String) -> some View {
        Button {
            withAnimation(.easeInOut(duration: 0.15)) { category = value }
        } label: {
            Label(title, systemImage: symbol)
                .font(.system(size: 11.5, weight: .medium))
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(Capsule().fill(category == value ? Color.accentColor.opacity(0.85) : Color.secondary.opacity(0.12)))
                .foregroundStyle(category == value ? Color.white : Color.primary)
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder private func placeSection(_ place: WidgetPlace, title: String, empty: String) -> some View {
        let items = board.items(on: place)
        Section {
            if items.isEmpty {
                Text(empty).foregroundStyle(.secondary)
            }
            ForEach(items) { item in
                WidgetRow(item: binding(for: item), board: board)
            }
        } header: {
            Text(title)
        }
    }

    private func binding(for item: WidgetItem) -> Binding<WidgetItem> {
        Binding(
            get: { board.item(item.id) ?? item },
            set: { board.update($0) })
    }
}

/// One kind in the gallery: a live, scaled-down preview on a dark card, and an add button.
private struct GalleryPreviewCell: View {
    let kind: WidgetKind
    let app: AppModel
    let added: Bool
    let add: (WidgetSize?) -> Void
    @State private var hovering = false

    var body: some View {
        let item = WidgetItem(kind: kind, size: .small)
        let scale: CGFloat = 0.72
        VStack(alignment: .leading, spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(LinearGradient(colors: [Color(white: 0.24), Color(white: 0.12)], startPoint: .top, endPoint: .bottom))
                WidgetTile(item: item, context: WidgetContext(app: app, surface: .preview))
                    .environment(\.colorScheme, .dark)
                    .scaleEffect(scale)
                    .frame(width: WidgetMetrics.small * scale, height: WidgetMetrics.height * scale)
                    .allowsHitTesting(false)
                    .shadow(color: .black.opacity(0.35), radius: 6, y: 3)
            }
            .frame(height: WidgetMetrics.height * scale + 22)
            .overlay(alignment: .topTrailing) {
                if added {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 18))
                        .foregroundStyle(.white, .green)
                        .padding(6)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            HStack(alignment: .top, spacing: 6) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(kind.title).font(.system(size: 12, weight: .semibold))
                    Text(kind.blurb).font(.system(size: 10.5)).foregroundStyle(.secondary).lineLimit(2)
                }
                Spacer(minLength: 0)
                Menu {
                    ForEach(kind.sizes) { size in
                        Button("\(size.title) ekle") { add(size) }
                    }
                } label: {
                    Text("Ekle")
                } primaryAction: {
                    add(nil)
                }
                .menuStyle(.borderedButton)
                .controlSize(.small)
                .fixedSize()
                .help("Masaüstüne ekle")
            }
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.secondary.opacity(hovering ? 0.1 : 0.05)))
        .onHover { hovering = $0 }
    }
}

private struct WidgetRow: View {
    @Binding var item: WidgetItem
    let board: WidgetBoard
    @State private var expanded = false

    var body: some View {
        DisclosureGroup(isExpanded: $expanded) {
            options.padding(.vertical, 4)
        } label: {
            HStack(spacing: 10) {
                Image(systemName: item.kind.symbol)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 22, height: 22)
                    .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color(nsColor: item.kind.tint)))
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.kind.title)
                    if let detail {
                        Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                Spacer()
                Picker("", selection: $item.size) {
                    ForEach(item.kind.sizes) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                Menu {
                    Button("Yeniden yerleştir") {
                        var changed = item
                        changed.x = nil
                        changed.y = nil
                        board.update(changed)
                    }
                    Divider()
                    Button("Kaldır", role: .destructive) { board.remove(item.id) }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Diğer")
            }
        }
    }

    private var detail: String? {
        switch item.kind {
        case .countdown:
            guard let date = item.date else { return item.title }
            let f = DateFormatter()
            f.locale = Locale(identifier: "tr_TR")
            f.dateStyle = .medium
            return "\(item.title.isEmpty ? "Geri sayım" : item.title) · \(f.string(from: date))"
        case .worldClock:
            return item.zones.map(WorldClockNames.city).joined(separator: ", ")
        case .photo:
            return item.paths.isEmpty ? "Seçilmedi" : item.paths.map { ($0 as NSString).lastPathComponent }.joined(separator: ", ")
        case .apps:
            return item.paths.map { FileManager.default.displayName(atPath: $0).replacingOccurrences(of: ".app", with: "") }.joined(separator: ", ")
        case .note:
            return item.text.isEmpty ? nil : item.text.replacingOccurrences(of: "\n", with: " ")
        default:
            return item.kind.blurb
        }
    }

    @ViewBuilder private var options: some View {
        switch item.kind {
        case .countdown:
            TextField("Başlık", text: $item.title)
            DatePicker("Tarih", selection: Binding(get: { item.date ?? Date() }, set: { item.date = $0 }),
                       displayedComponents: [.date, .hourAndMinute])
        case .worldClock:
            ForEach(item.zones, id: \.self) { zone in
                HStack {
                    Text(WorldClockNames.city(zone))
                    Text(zone).font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button {
                        item.zones.removeAll { $0 == zone }
                    } label: {
                        Image(systemName: "minus.circle").foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            Menu("Şehir ekle") {
                ForEach(WorldClockNames.common, id: \.self) { zone in
                    Button(WorldClockNames.city(zone)) {
                        if !item.zones.contains(zone) { item.zones.append(zone) }
                    }
                    .disabled(item.zones.contains(zone))
                }
            }
            .fixedSize()
            Text("Küçük boyutta ilk üç şehir, genişte ilk dört şehir görünür.").font(.caption).foregroundStyle(.secondary)
        case .note:
            TextField("Başlık", text: $item.title, prompt: Text("Not"))
            TextEditor(text: $item.text)
                .font(.body)
                .frame(height: 70)
        case .photo:
            HStack {
                Text(item.paths.isEmpty ? "Fotoğraf ya da klasör seçilmedi" : "\(item.paths.count) öğe seçili")
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Seç…") {
                    let panel = NSOpenPanel()
                    panel.allowedContentTypes = [.image, .folder]
                    panel.canChooseDirectories = true
                    panel.allowsMultipleSelection = true
                    if panel.runModal() == .OK { item.paths = panel.urls.map(\.path) }
                }
            }
            Text("Bir klasör seçersen içindeki fotoğraflar 30 saniyede bir değişir. Çift tıklayınca fotoğraf açılır.")
                .font(.caption).foregroundStyle(.secondary)
        case .apps:
            ForEach(item.paths, id: \.self) { path in
                HStack {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: path)).resizable().frame(width: 18, height: 18)
                    Text(FileManager.default.displayName(atPath: path).replacingOccurrences(of: ".app", with: ""))
                    Spacer()
                    Button {
                        item.paths.removeAll { $0 == path }
                    } label: {
                        Image(systemName: "minus.circle").foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            Button("Uygulama ekle…") {
                let panel = NSOpenPanel()
                panel.allowedContentTypes = [.application]
                panel.allowsMultipleSelection = true
                panel.directoryURL = URL(fileURLWithPath: "/Applications")
                if panel.runModal() == .OK {
                    for url in panel.urls where !item.paths.contains(url.path) { item.paths.append(url.path) }
                }
            }
            Text("Küçük boyutta 4, genişte 8, büyükte 16 uygulama görünür.").font(.caption).foregroundStyle(.secondary)
        case .sun, .weather:
            Text("Şehri Ayarlar › Hava Durumu'ndan seçilir.").foregroundStyle(.secondary)
        case .lyrics:
            Text("Sözler, şarkı değişince LRCLIB'den alınır (yalnızca şarkı adı, sanatçı, albüm ve süre gönderilir). Ayarlar › Şimdi Çalan'dan kapatılabilir.")
                .font(.caption).foregroundStyle(.secondary)
        default:
            Text("Bu widget'ın ayarı yok.").foregroundStyle(.secondary)
        }
    }
}

enum WorldClockNames {
    static let common = [
        "Europe/Istanbul", "Europe/London", "Europe/Paris", "Europe/Berlin", "Europe/Amsterdam", "Europe/Rome", "Europe/Madrid",
        "Europe/Athens", "Europe/Moscow", "Europe/Kyiv", "Asia/Baku", "Asia/Tbilisi", "Asia/Dubai", "Asia/Riyadh", "Asia/Tehran",
        "Asia/Kolkata", "Asia/Bangkok", "Asia/Singapore", "Asia/Hong_Kong", "Asia/Shanghai", "Asia/Seoul", "Asia/Tokyo",
        "Australia/Sydney", "Pacific/Auckland", "Africa/Cairo", "America/New_York", "America/Toronto", "America/Chicago",
        "America/Denver", "America/Los_Angeles", "America/Mexico_City", "America/Sao_Paulo", "Pacific/Honolulu",
    ].filter { TimeZone(identifier: $0) != nil }

    static func city(_ identifier: String) -> String {
        let names: [String: String] = [
            "London": "Londra", "New_York": "New York", "Los_Angeles": "Los Angeles", "Istanbul": "İstanbul", "Moscow": "Moskova",
            "Sydney": "Sidney", "Shanghai": "Şanghay", "Hong_Kong": "Hong Kong", "Singapore": "Singapur", "Rome": "Roma",
            "Athens": "Atina", "Cairo": "Kahire", "Seoul": "Seul", "Sao_Paulo": "São Paulo", "Mexico_City": "Meksiko",
            "Kolkata": "Kalküta", "Baku": "Bakü", "Tbilisi": "Tiflis", "Kyiv": "Kiev", "Riyadh": "Riyad", "Tehran": "Tahran",
        ]
        let last = identifier.split(separator: "/").last.map(String.init) ?? identifier
        return names[last] ?? last.replacingOccurrences(of: "_", with: " ")
    }
}
