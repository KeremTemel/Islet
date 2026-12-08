import AppKit
import SwiftUI

enum LinePhotoMetrics {
    static let hoverZoom: CGFloat = 1.24
    static func corner(_ scale: CGFloat) -> CGFloat { 11 * scale }
    static func border(_ scale: CGFloat) -> CGFloat { 3 * scale }

    /// The ✕ sits on the photo's top-right corner; this is its whole clickable square (bigger than the
    /// drawn circle), in the same coordinates as `photo`.
    static let closeHitSize: CGFloat = 28
    static func closeCenter(photo: CGRect, scale s: CGFloat) -> CGPoint {
        CGPoint(x: photo.maxX - 1.5 * s, y: photo.minY + 1.5 * s)
    }
    static func closeButtonFrame(photo: CGRect, scale s: CGFloat) -> CGRect {
        let c = closeCenter(photo: photo, scale: s)
        let h = closeHitSize * s
        return CGRect(x: c.x - h / 2, y: c.y - h / 2, width: h, height: h)
    }
}

/// The two round buttons hanging from the right end of the rope.
enum LineControlsMetrics {
    enum Button { case clear, back }
    static let size: CGFloat = 28
    static let spacing: CGFloat = 6

    static func frame(layout: LineLayout) -> CGRect {
        let x = layout.width - 44
        return CGRect(x: x, y: layout.ropeY(x + size / 2) + 14, width: size, height: size * 2 + spacing)
    }

    static func buttons(canClear: Bool, canHangBack: Bool) -> [Button] {
        (canClear ? [.clear] : []) + (canHangBack ? [.back] : [])
    }

    static func rect(_ index: Int, layout: LineLayout) -> CGRect {
        let f = frame(layout: layout)
        return CGRect(x: f.minX, y: f.minY + CGFloat(index) * (size + spacing), width: size, height: size)
    }
}

/// The whole line: rope, pins and everything hanging from them.
struct LineRootView: View {
    let controller: LineController
    var state: LineState
    var store: LineStore

    private var animating: Bool { !store.swings.isEmpty || !state.ghosts.isEmpty }

    var body: some View {
        let layout = LineLayout(items: store.items, width: state.width, photoHeight: state.photoHeight)
        TimelineView(.animation(minimumInterval: 1 / 60, paused: !animating)) { _ in
            content(layout, now: Date())
        }
        .offset(y: state.down ? 0 : -(state.height + 12))
        .animation(state.down ? .spring(response: 0.5, dampingFraction: 0.64) : .easeIn(duration: 0.26), value: state.down)
        .frame(width: state.width, height: state.height, alignment: .topLeading)
    }

    @ViewBuilder
    private func content(_ layout: LineLayout, now: Date) -> some View {
        ZStack(alignment: .topLeading) {
            RopeView(layout: layout)
                .frame(width: state.width, height: state.height)
                .allowsHitTesting(false)

            if store.isEmpty && state.ghosts.isEmpty {
                emptyLine(layout)
            }

            if layout.hiddenCount > 0 {
                Text("+\(layout.hiddenCount)")
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Color.black.opacity(0.55)))
                    .offset(x: 14, y: layout.ropeY(24) + 6)
                    .allowsHitTesting(false)
            }

            ForEach(layout.slots, id: \.id) { slot in
                if let item = store.item(slot.id) {
                    LineItemView(
                        controller: controller, item: item, slot: slot, layout: layout,
                        image: state.images[item.id],
                        swing: swing(item.id, now: now),
                        hovered: state.hovered == item.id,
                        clickable: state.hovered == item.id && state.clickable,
                        zoom: state.zoomOnHover,
                        arriving: store.arriving.contains(item.id),
                        flash: store.flash?.id == item.id ? store.flash?.text : nil,
                        canHangBack: store.canHangBack,
                        isFirst: store.items.first?.id == item.id,
                        isLast: store.items.last?.id == item.id)
                        .animation(.spring(response: 0.46, dampingFraction: 0.8), value: slot.frame.minX)
                        .zIndex(state.hovered == item.id ? 1 : 0)
                }
            }

            ForEach(state.ghosts) { ghost in
                ghostView(ghost, layout: layout, now: now)
            }

            if state.controls {
                LineControls(controller: controller, layout: layout,
                             buttons: LineControlsMetrics.buttons(canClear: store.items.contains { !$0.pinned },
                                                                  canHangBack: store.canHangBack),
                             hover: state.controlHover)
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.18), value: state.controls)
        .frame(width: state.width, height: state.height, alignment: .topLeading)
    }

    private func swing(_ id: UUID, now: Date) -> Double {
        guard let kick = store.swings[id] else { return 0 }
        let t = now.timeIntervalSince(kick.start)
        guard t >= 0, t < 4.5 else { return 0 }
        return kick.amplitude * exp(-t * 1.25) * sin(t * 2 * .pi * 1.05)
    }

    /// A few empty pins and a hint while nothing hangs yet.
    private func emptyLine(_ layout: LineLayout) -> some View {
        let s = layout.scale
        let center = state.width / 2
        return ZStack(alignment: .topLeading) {
            ForEach([-1, 0, 1], id: \.self) { n in
                let x = center + CGFloat(n) * 70 * s
                Clothespin(scale: s, gold: false)
                    .rotationEffect(.radians(Double(n) * 0.06))
                    .offset(x: x - Clothespin.width(s) / 2, y: layout.ropeY(x) - 9 * s)
            }
            VStack(spacing: 2) {
                Text("İp boş").font(.system(size: 12, weight: .semibold))
                Text("Bir ekran görüntüsü al, buraya asılacak").font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.75))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(Capsule().fill(Color.black.opacity(0.6)))
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.12), lineWidth: 0.5))
            .fixedSize()
            .frame(width: 320)
            .offset(x: center - 160, y: layout.ropeY(center) + 34 * s)
        }
        .allowsHitTesting(false)
    }

    private func ghostView(_ ghost: LineGhost, layout: LineLayout, now: Date) -> some View {
        let t = max(0, now.timeIntervalSince(ghost.start))
        let s = layout.scale
        let slot = ghost.slot
        let fall = 0.5 * 1500 * t * t
        return LinePhotoCard(item: ghost.item, image: ghost.image, size: slot.frame.size, scale: s)
            .rotationEffect(.radians(slot.tilt + ghost.spin * t * 1.6), anchor: .top)
            .offset(x: slot.frame.minX, y: slot.frame.minY + fall)
            .opacity(max(0, 1 - t / 0.55))
            .allowsHitTesting(false)
    }
}

// MARK: - Rope

struct RopeView: View {
    let layout: LineLayout

    var body: some View {
        Canvas { context, size in
            let s = max(0.8, layout.scale)
            var path = Path()
            path.move(to: CGPoint(x: -2, y: layout.ropeY(-2)))
            var x: CGFloat = 4
            while x <= size.width + 2 {
                path.addLine(to: CGPoint(x: x, y: layout.ropeY(x)))
                x += 6
            }
            context.drawLayer { shadow in
                shadow.addFilter(.blur(radius: 1.6))
                shadow.translateBy(x: 0, y: 2.2)
                shadow.stroke(path, with: .color(.black.opacity(0.22)), lineWidth: 2.2 * s)
            }
            context.stroke(path, with: .color(Color(white: 0.4)), style: StrokeStyle(lineWidth: 1.6 * s, lineCap: .round))
            context.stroke(path.offsetBy(dx: 0, dy: -0.4 * s), with: .color(.white.opacity(0.5)),
                           style: StrokeStyle(lineWidth: 0.55 * s, lineCap: .round))
            // Twisted-cord texture.
            var twist = Path()
            var tx: CGFloat = 3
            while tx < size.width {
                let y = layout.ropeY(tx)
                twist.move(to: CGPoint(x: tx - 1.1 * s, y: y - 0.7 * s))
                twist.addLine(to: CGPoint(x: tx + 1.1 * s, y: y + 0.7 * s))
                tx += 4.5 * s
            }
            context.stroke(twist, with: .color(.black.opacity(0.16)), lineWidth: 0.5)

            for knotX in [8 * s, size.width - 8 * s] {
                let center = CGPoint(x: knotX, y: layout.ropeY(knotX))
                let r = 3.4 * s
                let rect = CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)
                context.fill(Path(ellipseIn: rect.offsetBy(dx: 0, dy: 1)), with: .color(.black.opacity(0.25)))
                context.fill(Path(ellipseIn: rect), with: .linearGradient(
                    Gradient(colors: [Color(white: 0.92), Color(white: 0.55)]),
                    startPoint: CGPoint(x: rect.minX, y: rect.minY), endPoint: CGPoint(x: rect.maxX, y: rect.maxY)))
                context.stroke(Path(ellipseIn: rect), with: .color(.black.opacity(0.35)), lineWidth: 0.5)
            }
        }
    }
}

// MARK: - Clothespin

/// A small vertical metal clothespin, the kind that grips the photo from above.
struct Clothespin: View {
    let scale: CGFloat
    let gold: Bool

    static func width(_ s: CGFloat) -> CGFloat { 13 * s }
    static func height(_ s: CGFloat) -> CGFloat { 30 * s }

    private var metal: [Color] {
        gold
            ? [Color(red: 1, green: 0.95, blue: 0.78), Color(red: 0.9, green: 0.74, blue: 0.36),
               Color(red: 0.7, green: 0.52, blue: 0.18), Color(red: 0.95, green: 0.84, blue: 0.55)]
            : [Color(white: 0.98), Color(white: 0.8), Color(white: 0.6), Color(white: 0.88)]
    }

    var body: some View {
        let s = scale
        let jawWidth = 4.4 * s
        let h = Self.height(s)
        ZStack {
            HStack(spacing: 0.8 * s) {
                jaw(width: jawWidth, height: h)
                jaw(width: jawWidth, height: h)
            }
            // The spring coil around the middle.
            Capsule()
                .stroke(LinearGradient(colors: [Color(white: 0.35), Color(white: 0.75), Color(white: 0.3)],
                                       startPoint: .leading, endPoint: .trailing), lineWidth: 1.15 * s)
                .frame(width: jawWidth * 2 + 3.6 * s, height: 4.4 * s)
                .offset(y: -h * 0.1)
            Capsule()
                .fill(Color.white.opacity(0.55))
                .frame(width: jawWidth * 1.4, height: 0.7 * s)
                .offset(y: -h * 0.1 - 1.4 * s)
        }
        .frame(width: Self.width(s), height: h)
        .shadow(color: .black.opacity(0.32), radius: 1.4 * s, x: 0, y: 1 * s)
    }

    private func jaw(width: CGFloat, height: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 1.9 * scale, style: .continuous)
            .fill(LinearGradient(colors: metal, startPoint: .leading, endPoint: .trailing))
            .overlay(
                RoundedRectangle(cornerRadius: 1.9 * scale, style: .continuous)
                    .strokeBorder(Color.black.opacity(0.28), lineWidth: 0.45))
            .frame(width: width, height: height)
    }
}

// MARK: - One hanging item

struct LineItemView: View {
    let controller: LineController
    let item: LineItem
    let slot: LineLayout.Slot
    let layout: LineLayout
    let image: NSImage?
    let swing: Double
    let hovered: Bool
    let clickable: Bool
    let zoom: Bool
    let arriving: Bool
    let flash: String?
    let canHangBack: Bool
    let isFirst: Bool
    let isLast: Bool

    var body: some View {
        let s = layout.scale
        let pinTop = slot.pin.y - 9 * s
        let containerHeight = slot.frame.maxY - pinTop
        let anchor = UnitPoint(x: 0.5, y: (slot.pin.y - pinTop) / containerHeight)
        let scale = hovered && zoom ? LinePhotoMetrics.hoverZoom : 1

        ZStack(alignment: .top) {
            // The ✕ goes on after the photo's own gestures and hit shape: half of it pokes out past the
            // corner, and a content shape applied over it would make that half unclickable.
            LinePhotoCard(item: item, image: image, size: slot.frame.size, scale: s)
                .contentShape(Rectangle())
                .onTapGesture(count: 2) { controller.open(item) }
                .onTapGesture { controller.quickLook(item) }
                .onDrag { dragProvider() }
                .contextMenu { menu }
                .overlay(alignment: .topTrailing) {
                    if clickable {
                        let half = LinePhotoMetrics.closeHitSize * s / 2
                        CornerButton(scale: s) { controller.dismiss(item) }
                            .offset(x: half - 1.5 * s, y: -(half - 1.5 * s))
                            .transition(.scale.combined(with: .opacity))
                    }
                }
                .padding(.top, slot.frame.minY - pinTop)
            Clothespin(scale: s, gold: item.pinned)
                .allowsHitTesting(false)
        }
        .frame(width: slot.frame.width, height: containerHeight, alignment: .top)
        .scaleEffect(scale, anchor: anchor)
        .rotationEffect(.radians(slot.tilt + swing), anchor: anchor)
        .animation(.spring(response: 0.3, dampingFraction: 0.72), value: hovered)
        .overlay(alignment: .bottom) {
            if let flash {
                Text(flash)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Color.black.opacity(0.72)))
                    .fixedSize()
                    .offset(y: 22 * s)
                    .transition(.opacity)
            }
        }
        .opacity(arriving ? 0 : 1)
        .offset(x: slot.frame.minX, y: pinTop)
    }

    private func dragProvider() -> NSItemProvider {
        switch item.kind {
        case .text:
            return NSItemProvider(object: (item.text ?? "") as NSString)
        case .link:
            if let link = item.link { return NSItemProvider(object: link as NSURL) }
            return NSItemProvider(object: (item.text ?? "") as NSString)
        default:
            guard let url = item.url else { return NSItemProvider() }
            return NSItemProvider(contentsOf: url) ?? NSItemProvider(object: url as NSURL)
        }
    }

    @ViewBuilder
    private var menu: some View {
        Button("Aç") { controller.open(item) }
        Button("Hızlı Bakış") { controller.quickLook(item) }
        if item.kind == .screenshot || item.kind == .image {
            Button("İşaretle") { controller.markup(item) }
        }
        if item.kind == .link {
            Button("Bağlantıyı aç") { controller.open(item) }
        }
        Divider()
        Button("Kopyala") { controller.copy(item) }
        if item.isFile {
            Button("Yolu kopyala") { controller.copyPath(item) }
        }
        Button("Paylaş…") { controller.share(item) }
        if item.isFile {
            Button("Finder'da göster") { controller.reveal(item) }
        }
        Button("Masaüstüne kaydet") { controller.saveToDesktop(item) }
        Divider()
        Button(item.pinned ? "Sabitlemeyi kaldır" : "Sabitle") { controller.setPinned(item, !item.pinned) }
        Divider()
        Button("İndir") { controller.takeDown([item.id]) }
        Button("Soldakilerin hepsini indir") { controller.takeDownLeft(of: item) }.disabled(isFirst)
        Button("Sağdakilerin hepsini indir") { controller.takeDownRight(of: item) }.disabled(isLast)
        Button("Hepsini indir") { controller.takeDownAll() }
        if canHangBack {
            Button("Geri as") { controller.hangBack() }
        }
        Button("Tümünü sil", role: .destructive) { controller.deleteAll() }
        Divider()
        if item.isFile {
            Button("Çöp Kutusu'na taşı", role: .destructive) { controller.trash(item) }
        } else {
            Button("Sil", role: .destructive) { controller.takeDown([item.id], trash: true) }
        }
    }
}

/// The ✕ in a photo's corner: a 17-point circle in a 28-point clickable square.
private struct CornerButton: View {
    let scale: CGFloat
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.system(size: 7.5 * scale, weight: .heavy))
                .foregroundStyle(.white)
                .frame(width: 17 * scale, height: 17 * scale)
                .background(Circle().fill(Color.black.opacity(0.72)))
                .overlay(Circle().strokeBorder(Color.white.opacity(0.45), lineWidth: 0.8))
                .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
                .frame(width: LinePhotoMetrics.closeHitSize * scale, height: LinePhotoMetrics.closeHitSize * scale)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Kaldır")
    }
}

/// "Tümünü sil" and "Geri as", hanging from the right end of the rope on a short string.
private struct LineControls: View {
    let controller: LineController
    let layout: LineLayout
    let buttons: [LineControlsMetrics.Button]
    let hover: Int?

    var body: some View {
        let frame = LineControlsMetrics.frame(layout: layout)
        ZStack(alignment: .topLeading) {
            if !buttons.isEmpty {
                Path { p in
                    p.move(to: CGPoint(x: frame.midX, y: layout.ropeY(frame.midX)))
                    p.addLine(to: CGPoint(x: frame.midX, y: frame.minY + 2))
                }
                .stroke(Color(white: 0.45), lineWidth: 1)
                .allowsHitTesting(false)
            }
            ForEach(Array(buttons.enumerated()), id: \.offset) { index, button in
                let rect = LineControlsMetrics.rect(index, layout: layout)
                let hot = hover == index
                Button {
                    switch button {
                    case .clear: controller.deleteAll()
                    case .back: controller.hangBack()
                    }
                } label: {
                    Image(systemName: button == .clear ? "trash.fill" : "arrow.uturn.backward")
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: rect.width, height: rect.height)
                        .background(Circle().fill(hot && button == .clear ? Color.red.opacity(0.9) : Color.black.opacity(0.68)))
                        .overlay(Circle().strokeBorder(Color.white.opacity(0.3), lineWidth: 0.7))
                        .shadow(color: .black.opacity(0.3), radius: 2.5, y: 1)
                        .scaleEffect(hot ? 1.1 : 1)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .overlay(alignment: .trailing) {
                    if hot {
                        Text(button == .clear ? "Tümünü sil" : "Geri as")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(Color.black.opacity(0.75)))
                            .fixedSize()
                            .offset(x: -(rect.width + 6))
                            .allowsHitTesting(false)
                            .transition(.opacity)
                    }
                }
                .animation(.spring(response: 0.25, dampingFraction: 0.7), value: hot)
                .offset(x: rect.minX, y: rect.minY)
            }
        }
    }
}

// MARK: - The photo (or note, or link card)

struct LinePhotoCard: View {
    let item: LineItem
    let image: NSImage?
    let size: CGSize
    let scale: CGFloat

    var body: some View {
        let r = LinePhotoMetrics.corner(scale)
        content
            .frame(width: size.width, height: size.height)
            .clipShape(RoundedRectangle(cornerRadius: r, style: .continuous))
            .overlay(glass(r))
            .shadow(color: .black.opacity(0.3), radius: 6 * scale, x: 0, y: 3 * scale)
    }

    @ViewBuilder
    private var content: some View {
        switch item.kind {
        case .text:
            NoteCard(text: item.text ?? "", scale: scale)
        case .link:
            LinkCard(url: item.link, text: item.text ?? "", scale: scale)
        default:
            ZStack {
                if let image {
                    Image(nsImage: image)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fill)
                        .frame(width: size.width, height: size.height)
                } else {
                    Rectangle().fill(Color(white: 0.2))
                    if let url = item.url {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                            .resizable()
                            .frame(width: size.height * 0.5, height: size.height * 0.5)
                    }
                }
                if item.kind == .recording {
                    Image(systemName: "play.fill")
                        .font(.system(size: 11 * scale, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 26 * scale, height: 26 * scale)
                        .background(Circle().fill(Color.black.opacity(0.55)))
                }
            }
        }
    }

    /// The translucent, slightly blue glass edge around every photo.
    private func glass(_ r: CGFloat) -> some View {
        let b = LinePhotoMetrics.border(scale)
        return ZStack {
            RoundedRectangle(cornerRadius: r, style: .continuous)
                .strokeBorder(
                    LinearGradient(colors: [Color.white.opacity(0.9), Color(red: 0.78, green: 0.86, blue: 0.98).opacity(0.62),
                                            Color(red: 0.86, green: 0.9, blue: 0.98).opacity(0.5), Color.white.opacity(0.72)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                    lineWidth: b)
            RoundedRectangle(cornerRadius: max(1, r - b), style: .continuous)
                .inset(by: b)
                .stroke(Color.black.opacity(0.2), lineWidth: 0.5)
            RoundedRectangle(cornerRadius: r, style: .continuous)
                .stroke(Color.black.opacity(0.14), lineWidth: 0.5)
        }
    }
}

private struct NoteCard: View {
    let text: String
    let scale: CGFloat

    var body: some View {
        ZStack(alignment: .topLeading) {
            LinearGradient(colors: [Color(red: 1, green: 0.99, blue: 0.94), Color(red: 0.98, green: 0.95, blue: 0.86)],
                           startPoint: .top, endPoint: .bottom)
            Text(text)
                .font(.system(size: 9.5 * scale, weight: .medium))
                .foregroundStyle(Color(white: 0.16))
                .lineLimit(7)
                .multilineTextAlignment(.leading)
                .padding(.horizontal, 8 * scale)
                .padding(.top, 10 * scale)
                .padding(.bottom, 6 * scale)
        }
    }
}

private struct LinkCard: View {
    let url: URL?
    let text: String
    let scale: CGFloat

    private var host: String {
        let host = url?.host ?? text
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    private var detail: String {
        guard let url else { return text }
        let path = url.path + (url.query.map { "?" + $0 } ?? "")
        return path.isEmpty || path == "/" ? url.absoluteString : path
    }

    private var tint: Color {
        let hash = host.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF }
        return Color(hue: Double(hash % 360) / 360, saturation: 0.55, brightness: 0.82)
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color(white: 0.985)
            VStack(alignment: .leading, spacing: 5 * scale) {
                HStack(spacing: 5 * scale) {
                    Text(String(host.prefix(1)).uppercased())
                        .font(.system(size: 10 * scale, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .frame(width: 18 * scale, height: 18 * scale)
                        .background(RoundedRectangle(cornerRadius: 4.5 * scale, style: .continuous).fill(tint))
                    Text(host)
                        .font(.system(size: 10 * scale, weight: .semibold))
                        .foregroundStyle(Color(white: 0.12))
                        .lineLimit(1)
                }
                Text(detail)
                    .font(.system(size: 8.5 * scale))
                    .foregroundStyle(Color(white: 0.42))
                    .lineLimit(3)
                Spacer(minLength: 0)
                HStack(spacing: 3 * scale) {
                    Image(systemName: "link")
                    Text("Bağlantı")
                }
                .font(.system(size: 8 * scale, weight: .medium))
                .foregroundStyle(tint)
            }
            .padding(.horizontal, 8 * scale)
            .padding(.top, 11 * scale)
            .padding(.bottom, 7 * scale)
        }
    }
}

// MARK: - Flight from the capture spot to the line

struct LineFlightView: View {
    let image: NSImage
    let from: CGRect
    let to: CGRect
    let start: Date
    let duration: Double
    let photoHeight: CGFloat

    var body: some View {
        TimelineView(.animation) { context in
            let t = min(1, max(0, context.date.timeIntervalSince(start) / duration))
            let e = t < 0.5 ? 4 * t * t * t : 1 - pow(-2 * t + 2, 3) / 2
            let x = from.midX + (to.midX - from.midX) * e
            let y = from.midY + (to.midY - from.midY) * e
            let w = from.width + (to.width - from.width) * e
            let h = from.height + (to.height - from.height) * e
            let distance = hypot(to.midX - from.midX, to.midY - from.midY)
            let lift = sin(e * .pi) * min(90, distance * 0.12)
            let s = photoHeight / 84
            let r = LinePhotoMetrics.corner(s) * e
            Image(nsImage: image)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fill)
                .frame(width: w, height: h)
                .clipShape(RoundedRectangle(cornerRadius: r, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: r, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.85 * e), lineWidth: max(0.5, LinePhotoMetrics.border(s) * e)))
                .shadow(color: .black.opacity(0.35 * min(1, e * 3)), radius: 10, y: 4)
                .rotationEffect(.radians(sin(e * .pi) * -0.07))
                .position(x: x, y: y - lift)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
