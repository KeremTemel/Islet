import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Pick an app on the left (or drop one anywhere), check what it left behind, send it all to the Trash.
struct AppCleanerView: View {
    @Bindable var cleaner: AppCleaner
    @State private var mode = 0
    @State private var search = ""
    @State private var confirming = false
    @State private var dropTargeted = false

    var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $mode) {
                Text("Uygulamalar").tag(0)
                Text("Sahipsiz dosyalar").tag(1)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 300)
            .padding(.vertical, 10)
            Divider()
            if mode == 0 {
                HSplitView {
                    appList.frame(minWidth: 200, idealWidth: 230, maxWidth: 280)
                    detail.frame(minWidth: 320, maxWidth: .infinity)
                }
            } else {
                orphanList
            }
        }
        .onAppear { if cleaner.apps.isEmpty { cleaner.loadApps() } }
        .onDrop(of: [.fileURL], isTargeted: $dropTargeted) { providers in
            guard let provider = providers.first else { return false }
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                guard let url else { return }
                Task { @MainActor in
                    mode = 0
                    cleaner.select(url: url)
                }
            }
            return true
        }
        .overlay {
            if dropTargeted {
                RoundedRectangle(cornerRadius: 12).strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 2, dash: [6]))
                    .padding(6)
                    .allowsHitTesting(false)
            }
        }
    }

    // MARK: App list

    private var filtered: [InstalledApp] {
        let q = search.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return cleaner.apps }
        return cleaner.apps.filter { $0.name.localizedCaseInsensitiveContains(q) || ($0.bundleID ?? "").localizedCaseInsensitiveContains(q) }
    }

    private var appList: some View {
        VStack(spacing: 0) {
            TextField("Ara", text: $search)
                .textFieldStyle(.roundedBorder)
                .padding(8)
            if cleaner.loadingApps {
                ProgressView().frame(maxHeight: .infinity)
            } else {
                List(filtered, selection: Binding(get: { cleaner.selected?.id }, set: { id in
                    cleaner.select(cleaner.apps.first { $0.id == id })
                })) { app in
                    HStack(spacing: 8) {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: app.url.path))
                            .resizable()
                            .frame(width: 22, height: 22)
                        Text(app.name).lineLimit(1)
                    }
                    .tag(app.id)
                }
                .listStyle(.sidebar)
            }
            HStack {
                Text("\(cleaner.apps.count) uygulama").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button {
                    cleaner.loadApps()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.borderless)
                .help("Listeyi yenile")
            }
            .padding(8)
        }
    }

    // MARK: Detail

    @ViewBuilder
    private var detail: some View {
        if let app = cleaner.selected {
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: app.url.path))
                        .resizable()
                        .frame(width: 48, height: 48)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(app.name).font(.title3.weight(.semibold))
                        Text([app.bundleID, app.version.map { "Sürüm \($0)" }].compactMap { $0 }.joined(separator: " · "))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                    Spacer()
                }
                .padding(14)
                if app.isProtected {
                    notice("Bu uygulama macOS'un bir parçası, silinemez.", "lock.fill", .secondary)
                } else if app.isApple {
                    notice("Apple uygulaması. App Store'dan yeniden indirilebilir.", "info.circle", .secondary)
                }
                if cleaner.isSelectedAppRunning {
                    notice("Uygulama açık. Silmeden önce kapatılacak.", "exclamationmark.triangle.fill", .orange)
                }
                Divider()
                if cleaner.scanning {
                    ProgressView("Dosyaları arıyor…").frame(maxHeight: .infinity)
                } else {
                    fileList($cleaner.files)
                }
                Divider()
                footer(size: cleaner.selectedSize, count: cleaner.files.filter(\.selected).count,
                       disabled: app.isProtected || cleaner.working || cleaner.files.allSatisfy { !$0.selected },
                       title: "Çöp Kutusu'na taşı") { confirming = true }
            }
            .confirmationDialog("\(app.name) ve seçili \(cleaner.files.filter(\.selected).count) öge Çöp Kutusu'na taşınsın mı?",
                                isPresented: $confirming) {
                Button("Çöp Kutusu'na taşı", role: .destructive) { cleaner.removeSelected() }
                Button("Vazgeç", role: .cancel) {}
            } message: {
                Text("Toplam \(Self.bytes(cleaner.selectedSize)). Çöp Kutusu'ndan geri alabilirsin.")
            }
        } else {
            VStack(spacing: 10) {
                Image(systemName: "app.dashed").font(.system(size: 44)).foregroundStyle(.tertiary)
                Text("Soldan bir uygulama seç").font(.headline)
                Text("ya da bir uygulamayı buraya sürükle. Bıraktığı destek dosyaları, önbellekler, tercihler ve kapsayıcılar listelenir.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 300)
                if let message = cleaner.message {
                    Text(message).font(.callout).foregroundStyle(.green).padding(.top, 6)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func notice(_ text: String, _ symbol: String, _ color: Color) -> some View {
        Label(text, systemImage: symbol)
            .font(.callout)
            .foregroundStyle(color)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 14)
            .padding(.bottom, 8)
    }

    private func fileList(_ files: Binding<[CleanerFile]>) -> some View {
        List {
            ForEach(CleanerFile.Kind.allCases, id: \.self) { kind in
                let indices = files.wrappedValue.indices.filter { files.wrappedValue[$0].kind == kind }
                if !indices.isEmpty {
                    Section {
                        ForEach(indices, id: \.self) { i in
                            row(files[i])
                        }
                    } header: {
                        Label(kind.title, systemImage: kind.symbol)
                    }
                }
            }
        }
        .listStyle(.inset)
    }

    private func row(_ file: Binding<CleanerFile>) -> some View {
        let f = file.wrappedValue
        return HStack(spacing: 8) {
            Toggle("", isOn: file.selected).labelsHidden().toggleStyle(.checkbox)
            VStack(alignment: .leading, spacing: 1) {
                Text(f.url.lastPathComponent).lineLimit(1)
                Text((f.url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.head)
            }
            if f.system {
                Image(systemName: "lock.shield").foregroundStyle(.secondary).help("Sistem klasörü: parola sorulabilir")
            }
            Spacer()
            Text(Self.bytes(f.size)).font(.caption).monospacedDigit().foregroundStyle(.secondary)
            Button {
                NSWorkspace.shared.activateFileViewerSelecting([f.url])
            } label: {
                Image(systemName: "magnifyingglass")
            }
            .buttonStyle(.borderless)
            .help("Finder'da göster")
        }
    }

    private func footer(size: Int64, count: Int, disabled: Bool, title: String, action: @escaping () -> Void) -> some View {
        HStack {
            if cleaner.working {
                ProgressView().controlSize(.small)
            } else if let message = cleaner.message {
                Text(message).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Text("\(count) öge · \(Self.bytes(size))").font(.callout).monospacedDigit().foregroundStyle(.secondary)
            Button(title, role: .destructive, action: action)
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .disabled(disabled)
        }
        .padding(10)
    }

    // MARK: Orphans

    @State private var confirmingOrphans = false

    private var orphanList: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "questionmark.folder").font(.title2).foregroundStyle(.secondary)
                Text("Silinmiş uygulamalardan kalmış olabilecek dosyalar. Yalnızca bu Mac'te aynı üreticiden hiç uygulama olmayan kayıtlar gösterilir; hiçbiri kendiliğinden seçilmez. Emin olduklarını işaretle.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Spacer()
                Button(cleaner.orphansScanned ? "Yeniden tara" : "Tara") { cleaner.scanOrphans() }
                    .disabled(cleaner.scanningOrphans || cleaner.loadingApps)
            }
            .padding(14)
            Divider()
            if cleaner.scanningOrphans {
                ProgressView("Tarıyor…").frame(maxHeight: .infinity)
            } else if cleaner.orphansScanned && cleaner.orphans.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "checkmark.seal").font(.system(size: 36)).foregroundStyle(.green)
                    Text("Sahipsiz dosya bulunamadı").font(.headline)
                }
                .frame(maxHeight: .infinity)
            } else if !cleaner.orphansScanned {
                Spacer()
            } else {
                fileList($cleaner.orphans)
            }
            Divider()
            footer(size: cleaner.selectedOrphanSize, count: cleaner.orphans.filter(\.selected).count,
                   disabled: cleaner.working || cleaner.orphans.allSatisfy { !$0.selected },
                   title: "Seçilenleri Çöp Kutusu'na taşı") { confirmingOrphans = true }
        }
        .confirmationDialog("Seçili \(cleaner.orphans.filter(\.selected).count) öge Çöp Kutusu'na taşınsın mı?", isPresented: $confirmingOrphans) {
            Button("Çöp Kutusu'na taşı", role: .destructive) { cleaner.removeSelectedOrphans() }
            Button("Vazgeç", role: .cancel) {}
        } message: {
            Text("Toplam \(Self.bytes(cleaner.selectedOrphanSize)). Çöp Kutusu'ndan geri alabilirsin.")
        }
    }

    static func bytes(_ size: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
    }
}
