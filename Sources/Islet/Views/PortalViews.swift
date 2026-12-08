import AppKit
import SwiftUI
import UniformTypeIdentifiers

extension Color {
    static let portalBlue = Color(red: 0.25, green: 0.55, blue: 1.0)
    static let portalViolet = Color(red: 0.62, green: 0.36, blue: 1.0)
    static let portalCyan = Color(red: 0.2, green: 0.9, blue: 1.0)
}

// MARK: - Ring

/// A swirling portal: two counter-rotating conic gradients with a dark core and an optional
/// progress arc around it.
struct PortalRing: View {
    var size: CGFloat
    var progress: Double?
    var intensity: Double = 1
    var done = false

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 60)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            ZStack {
                Circle()
                    .fill(AngularGradient(colors: [.portalBlue, .portalViolet, .portalCyan, .portalBlue], center: .center))
                    .rotationEffect(.radians(t * 2.4 * intensity))
                    .blur(radius: size * 0.06)
                Circle()
                    .fill(AngularGradient(colors: [.clear, .white.opacity(0.7), .clear, .portalCyan.opacity(0.8), .clear], center: .center))
                    .rotationEffect(.radians(-t * 3.6 * intensity))
                    .blur(radius: size * 0.03)
                    .blendMode(.plusLighter)
                Circle()
                    .fill(RadialGradient(colors: [.black, .black.opacity(0.92), .black.opacity(0)],
                                         center: .center, startRadius: 0, endRadius: size * 0.42))
                    .padding(size * 0.12)
                if let progress {
                    Circle()
                        .trim(from: 0, to: max(0.02, progress))
                        .stroke(Color.white, style: StrokeStyle(lineWidth: max(2, size * 0.05), lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .padding(-size * 0.06)
                        .animation(.easeOut(duration: 0.2), value: progress)
                }
            }
            .frame(width: size, height: size)
            .shadow(color: (done ? Color.isletGreen : Color.portalBlue).opacity(0.75), radius: size * (done ? 0.4 : 0.25))
            .scaleEffect(1 + 0.04 * sin(t * 3))
        }
        .frame(width: size, height: size)
    }
}

// MARK: - Transfer shown in the closed island

/// Drops out of the notch while something travels through the portal.
struct PortalTransferView: View {
    let portal: PortalService
    let notchHeight: CGFloat
    var onOpen: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: notchHeight)
            if let transfer = portal.transfer {
                HStack(spacing: 14) {
                    ZStack {
                        PortalRing(size: 44, progress: progress(of: transfer), done: isArrived(transfer))
                        traveller(transfer)
                    }
                    .frame(width: 54, height: 54)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(title(of: transfer))
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Text(subtitle(of: transfer))
                            .font(.system(size: 12))
                            .foregroundStyle(Color.notchSecondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    Spacer(minLength: 8)
                    trailing(transfer)
                }
                .padding(.horizontal, 16)
                .frame(maxHeight: .infinity)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: onOpen)
    }

    private func isArrived(_ t: PortalService.Transfer) -> Bool {
        if case .arrived = t { return true }
        return false
    }

    private func progress(of t: PortalService.Transfer) -> Double? {
        if case let .receiving(_, _, p) = t { return p }
        return nil
    }

    @ViewBuilder private func traveller(_ t: PortalService.Transfer) -> some View {
        switch t {
        case let .arrived(item):
            PortalEmerge { PortalItemThumb(item: item, size: 30) }
        case let .sending(_, kind, _):
            PortalSuckIn { kindIcon(kind).font(.system(size: 18, weight: .semibold)).foregroundStyle(.white) }
        case let .receiving(_, kind, _):
            kindIcon(kind).font(.system(size: 15, weight: .semibold)).foregroundStyle(.white.opacity(0.9))
        }
    }

    private func title(of t: PortalService.Transfer) -> String {
        switch t {
        case .receiving: "iPhone'dan geliyor…"
        case let .arrived(item):
            switch item.kind {
            case .link: "Bağlantı geldi"
            case .text: "Metin panoya kopyalandı"
            default: item.viaAirDrop ? "AirDrop'tan geldi" : "Portal'dan geldi"
            }
        case let .sending(_, _, airDrop): airDrop ? "AirDrop ile gönderiliyor" : "iPhone'a gönderildi"
        }
    }

    private func subtitle(of t: PortalService.Transfer) -> String {
        switch t {
        case let .receiving(name, _, p): "\(name) · %\(Int(p * 100))"
        case let .arrived(item): item.text.map { String($0.prefix(80)) } ?? item.name
        case let .sending(name, _, airDrop): airDrop || portal.isPhoneConnected ? name : "\(name) · telefonda Portal'ı aç"
        }
    }

    @ViewBuilder private func trailing(_ t: PortalService.Transfer) -> some View {
        if case let .arrived(item) = t, let url = item.url {
            if item.kind == .link {
                CapsuleButton(title: "Aç", symbol: "safari.fill", tint: .portalCyan, filled: true) { NSWorkspace.shared.open(url) }
            } else {
                CapsuleButton(title: "Göster", symbol: "folder.fill", tint: .portalCyan, filled: true) {
                    NSWorkspace.shared.activateFileViewerSelecting([url])
                }
            }
        }
    }
}

func kindIcon(_ kind: PortalService.Kind) -> Image {
    switch kind {
    case .image: Image(systemName: "photo.fill")
    case .video: Image(systemName: "film.fill")
    case .file: Image(systemName: "doc.fill")
    case .text: Image(systemName: "text.quote")
    case .link: Image(systemName: "link")
    }
}

/// Content that spins and shrinks into the portal.
struct PortalSuckIn<Content: View>: View {
    @ViewBuilder var content: Content
    @State private var gone = false

    var body: some View {
        content
            .scaleEffect(gone ? 0.05 : 1.15)
            .rotationEffect(.degrees(gone ? 540 : 0))
            .opacity(gone ? 0 : 1)
            .onAppear {
                withAnimation(.easeIn(duration: 0.9).delay(0.15)) { gone = true }
            }
    }
}

/// Content that bursts out of the portal.
struct PortalEmerge<Content: View>: View {
    @ViewBuilder var content: Content
    @State private var out = false

    var body: some View {
        content
            .scaleEffect(out ? 1 : 0.05)
            .rotationEffect(.degrees(out ? 0 : -360))
            .opacity(out ? 1 : 0)
            .onAppear {
                withAnimation(.spring(response: 0.6, dampingFraction: 0.62).delay(0.1)) { out = true }
            }
    }
}

struct PortalItemThumb: View {
    let item: PortalService.Item
    var size: CGFloat

    var body: some View {
        Group {
            if let thumbnail = item.thumbnail {
                Image(nsImage: thumbnail).resizable().aspectRatio(contentMode: .fill)
            } else if let url = item.url, item.kind != .link {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().aspectRatio(contentMode: .fit)
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius: size * 0.22, style: .continuous).fill(Color.white.opacity(0.14))
                    kindIcon(item.kind).font(.system(size: size * 0.45, weight: .semibold)).foregroundStyle(.white)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.22, style: .continuous))
    }
}

// MARK: - Portal tab (expanded island)

struct PortalTabView: View {
    let vm: NotchViewModel
    @State private var targeted = false
    @State private var showQR = false

    private var portal: PortalService { vm.app.portal }
    private var settings: AppSettings { vm.settings }

    var body: some View {
        HStack(spacing: 12) {
            status
                .frame(width: 150)
            dropZone
                .frame(maxWidth: .infinity)
            recent
                .frame(width: 168)
        }
        .onChange(of: targeted) { _, value in vm.isDropTargeted = value }
    }

    // Left: AirDrop status, or the optional Wi-Fi QR code.
    @ViewBuilder private var status: some View {
        VStack(spacing: 7) {
            if showQR, portal.isRunning, let url = portal.pairingURL, let qr = portal.qrImage(for: url, size: 240) {
                Image(nsImage: qr)
                    .interpolation(.none)
                    .resizable()
                    .frame(width: 104, height: 104)
                    .padding(6)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.white))
                    .onTapGesture { showQR = false }
                Text(portal.isPhoneConnected ? "\(portal.phoneName ?? "iPhone") bağlı" : "Wi-Fi için okut")
                    .font(.system(size: 10.5, weight: .medium)).foregroundStyle(Color.notchSecondary)
                    .lineLimit(1)
            } else {
                PortalRing(size: 58, intensity: portal.watchingAirDrop ? 0.7 : 0.25)
                    .overlay {
                        Image(systemName: "iphone.radiowaves.left.and.right")
                            .font(.system(size: 19, weight: .semibold)).foregroundStyle(.white)
                    }
                Text("AirDrop portalı")
                    .font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                if let error = portal.airDropError {
                    Text(error)
                        .font(.system(size: 10.5)).foregroundStyle(Color.isletOrange)
                        .multilineTextAlignment(.center).lineLimit(2)
                    CapsuleButton(title: "İzin ver", symbol: "lock.open.fill") {
                        vm.collapse()
                        vm.app.openSettings(.portal)
                    }
                } else if portal.watchingAirDrop {
                    Text("iPhone'dan gönder, kenardan çıksın")
                        .font(.system(size: 10.5)).foregroundStyle(Color.isletGreen)
                        .multilineTextAlignment(.center).lineLimit(2)
                } else {
                    Text("Gelenler izlenmiyor")
                        .font(.system(size: 10.5)).foregroundStyle(Color.notchSecondary)
                }
                if settings.portalWebEnabled, portal.isRunning {
                    Button(portal.isPhoneConnected ? "Wi-Fi: bağlı" : "Wi-Fi QR") { showQR = true }
                        .buttonStyle(.plain)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(Color.notchSecondary)
                }
            }
        }
        .frame(maxHeight: .infinity)
    }

    // Center: drop to send with AirDrop.
    private var dropZone: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color.white.opacity(targeted ? 0.08 : 0.03))
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(targeted ? Color.portalCyan : Color.white.opacity(0.18),
                              style: StrokeStyle(lineWidth: 1.5, dash: targeted ? [] : [6, 5]))
            VStack(spacing: 8) {
                PortalRing(size: targeted ? 70 : 56, intensity: targeted ? 2 : 0.8)
                    .animation(.spring(response: 0.35, dampingFraction: 0.6), value: targeted)
                Text(targeted ? "Bırak, AirDrop ile fırlasın" : "Dosyaları portala bırak")
                    .font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                HStack(spacing: 6) {
                    CapsuleButton(title: "Panoyu gönder", symbol: "doc.on.clipboard") {
                        vm.collapse()
                        portal.airDropClipboard()
                    }
                    if !portal.shelf.model.items.isEmpty || settings.portalShowOnMac {
                        CapsuleButton(title: "Efekt", symbol: "sparkles") { portal.previewEffect() }
                    }
                }
            }
        }
        .onDrop(of: [.fileURL, .url, .plainText], isTargeted: $targeted) { providers in
            handleDrop(providers)
            return true
        }
    }

    // Right: what came through recently.
    @ViewBuilder private var recent: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Son gelenler")
                .font(.system(size: 11, weight: .semibold)).foregroundStyle(Color.notchSecondary)
            if portal.recent.isEmpty {
                Text("iPhone'da Paylaş › AirDrop ile bu Mac'i seç; gelen ekranın sağ kenarından çıkar.")
                    .font(.system(size: 11)).foregroundStyle(Color.white.opacity(0.4))
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(48), spacing: 8), count: 3), spacing: 8) {
                    ForEach(portal.recent.prefix(6)) { item in
                        PortalItemThumb(item: item, size: 48)
                            .help(item.text ?? item.name)
                            .onTapGesture(count: 2) { open(item) }
                            .onDrag { dragProvider(for: item) }
                            .contextMenu {
                                Button("Aç") { open(item) }
                                if let url = item.url, item.kind != .link {
                                    Button("Finder'da Göster") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                                    Button("Tepsiye ekle") { vm.app.tray.add([url]) }
                                    Button("AirDrop ile geri gönder") { portal.airDrop([url]) }
                                }
                                if let text = item.text {
                                    Button("Kopyala") {
                                        NSPasteboard.general.clearContents()
                                        NSPasteboard.general.setString(text, forType: .string)
                                    }
                                }
                            }
                    }
                }
                Spacer(minLength: 0)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private func open(_ item: PortalService.Item) {
        if let url = item.url { NSWorkspace.shared.open(url) }
    }

    private func dragProvider(for item: PortalService.Item) -> NSItemProvider {
        if let url = item.url, item.kind != .link { return NSItemProvider(contentsOf: url) ?? NSItemProvider() }
        return NSItemProvider(object: (item.text ?? item.name) as NSString)
    }

    private func handleDrop(_ providers: [NSItemProvider]) {
        let portal = self.portal
        let vm = self.vm
        let collector = DropCollector()
        let group = DispatchGroup()
        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                group.enter()
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    if let url { collector.add(url) }
                    group.leave()
                }
            } else if provider.canLoadObject(ofClass: URL.self) {
                group.enter()
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    if let url { collector.add(url) }
                    group.leave()
                }
            } else if provider.canLoadObject(ofClass: NSString.self) {
                group.enter()
                _ = provider.loadObject(ofClass: NSString.self) { text, _ in
                    if let text = text as? String { collector.addText(text) }
                    group.leave()
                }
            }
        }
        group.notify(queue: .main) {
            MainActor.assumeIsolated {
                vm.collapse()
                let urls = collector.urls
                if !urls.isEmpty {
                    portal.airDrop(urls)
                } else if let text = collector.text {
                    portal.airDrop(text: text)
                }
            }
        }
    }
}

/// Gathers what a drop delivered on background queues.
private final class DropCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var _urls: [URL] = []
    private var _text: String?
    func add(_ url: URL) { lock.withLock { _urls.append(url) } }
    func addText(_ text: String) { lock.withLock { _text = text } }
    var urls: [URL] { lock.withLock { _urls } }
    var text: String? { lock.withLock { _text } }
}
