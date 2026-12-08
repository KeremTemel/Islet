import AppKit
import Observation

/// One thing hanging on the clothesline.
struct LineItem: Codable, Identifiable, Equatable {
    enum Kind: String, Codable { case screenshot, recording, image, text, link }

    var id = UUID()
    var kind: Kind
    /// The file behind a screenshot, recording or image.
    var path: String?
    /// The words of a note, or the address of a link.
    var text: String?
    var date = Date()
    var pinned = false
    /// Islet made this file (a managed screenshot or a copied picture), so Islet may throw it away.
    var owned = false
    /// Width / height of the picture, used to size the photo.
    var aspect: Double = 1.4
    /// Where the file went in the Trash after ✕, so "Geri as" can bring it back.
    var trashedPath: String?

    var url: URL? { path.map { URL(fileURLWithPath: $0) } }
    var link: URL? { kind == .link ? text.flatMap(URL.init(string:)) : nil }
    var isFile: Bool { path != nil }

    var title: String {
        switch kind {
        case .text: return String((text ?? "").prefix(60))
        case .link: return link?.host ?? text ?? ""
        default: return url?.lastPathComponent ?? ""
        }
    }
}

/// Everything on the line, oldest first (left) to newest (right).
@MainActor
@Observable
final class LineStore {
    private(set) var items: [LineItem] = []
    /// Items still flying in from where they were captured; their spot is kept empty.
    var arriving: Set<UUID> = []
    /// Items dropping off the line, and when they started to fall.
    var falling: [UUID: Date] = [:]
    /// Swing kicks: when and how hard (radians, signed).
    var swings: [UUID: Swing] = [:]
    /// A short "Kopyalandı" note under an item.
    var flash: (id: UUID, text: String)?
    /// Recently taken down (not trashed), newest last, for "Geri as".
    private(set) var takenDown: [LineItem] = []
    /// How many items each recent take-down moved, newest last: "Geri as" undoes one whole action.
    @ObservationIgnored private var batches: [Int] = []

    struct Swing: Equatable {
        var start: Date
        var amplitude: Double
    }

    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored var capacityThatFits: () -> Int = { 12 }
    @ObservationIgnored var onEvicted: ((LineItem) -> Void)?

    init(settings: AppSettings) {
        self.settings = settings
        load()
    }

    var count: Int { items.count }
    var isEmpty: Bool { items.isEmpty }

    var limit: Int {
        settings.lineMaxItems > 0 ? settings.lineMaxItems : max(3, capacityThatFits())
    }

    // MARK: Changes

    /// Hangs a new item on the right end; the oldest unpinned items fall off past the limit.
    func hang(_ item: LineItem) {
        if let path = item.path, items.contains(where: { $0.path == path }) { return }
        if item.kind == .text || item.kind == .link,
           let last = items.last(where: { $0.kind == item.kind }), last.text == item.text {
            move(toEnd: last.id)
            return
        }
        items.append(item)
        kick(item.id, amplitude: Double.random(in: 0.16...0.24) * (Bool.random() ? 1 : -1))
        enforceLimit()
        persist()
    }

    private func move(toEnd id: UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        var item = items.remove(at: index)
        item.date = Date()
        items.append(item)
        kick(id, amplitude: 0.14)
        persist()
    }

    func enforceLimit() {
        let limit = self.limit
        while items.count > limit, let index = items.firstIndex(where: { !$0.pinned }) {
            let item = items.remove(at: index)
            onEvicted?(item)
        }
    }

    /// Takes items off the line without touching their files. `trashed` maps an item to where its
    /// file now sits in the Trash, so it can be hung back later.
    func takeDown(_ ids: [UUID], remember: Bool = true, trashed: [UUID: String] = [:]) {
        let set = Set(ids)
        let removed = items.filter { set.contains($0.id) }.map { item -> LineItem in
            var item = item
            item.trashedPath = trashed[item.id]
            return item
        }
        guard !removed.isEmpty else { return }
        items.removeAll { set.contains($0.id) }
        arriving.subtract(set)
        if remember {
            takenDown.append(contentsOf: removed)
            batches.append(removed.count)
            let keep = max(30, removed.count)
            if takenDown.count > keep { takenDown.removeFirst(takenDown.count - keep) }
            if batches.count > 30 { batches.removeFirst(batches.count - 30) }
        }
        for id in ids { swings[id] = nil }
        persist()
    }

    /// Puts the last taken-down items back ("Geri as"): the whole last action (one ✕, or "Tümünü sil"),
    /// or everything remembered. Never more than there is room for, so nothing newer falls off for it.
    func hangBack(all: Bool = false) {
        guard !takenDown.isEmpty else { return }
        var n = all ? takenDown.count : min(takenDown.count, max(1, batches.popLast() ?? 1))
        if all { batches.removeAll() }
        let room = max(0, limit - items.count)
        n = min(n, max(room, 1))
        let back = Array(takenDown.suffix(n))
        takenDown.removeLast(n)
        for var item in back {
            // Out of the Trash first, if ✕ put it there.
            if let path = item.path, let trashed = item.trashedPath, !FileManager.default.fileExists(atPath: path),
               FileManager.default.fileExists(atPath: trashed) {
                try? FileManager.default.moveItem(atPath: trashed, toPath: path)
            }
            item.trashedPath = nil
            guard item.path.map({ FileManager.default.fileExists(atPath: $0) }) ?? true else { continue }
            item.date = Date()
            items.append(item)
            kick(item.id, amplitude: 0.2)
        }
        enforceLimit()
        persist()
    }

    var canHangBack: Bool { !takenDown.isEmpty }

    func setPinned(_ id: UUID, _ pinned: Bool) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items[index].pinned = pinned
        kick(id, amplitude: 0.1)
        if !pinned { enforceLimit() }
        persist()
    }

    func update(_ id: UUID, aspect: Double) {
        guard let index = items.firstIndex(where: { $0.id == id }), abs(items[index].aspect - aspect) > 0.01 else { return }
        items[index].aspect = aspect
        persist()
    }

    func kick(_ id: UUID, amplitude: Double) {
        swings[id] = Swing(start: Date(), amplitude: amplitude)
    }

    func index(of id: UUID) -> Int? { items.firstIndex { $0.id == id } }
    func item(_ id: UUID) -> LineItem? { items.first { $0.id == id } }

    /// Drops items whose files were deleted or moved elsewhere.
    func prune() {
        let before = items.count
        items.removeAll { item in
            guard let path = item.path else { return false }
            return !FileManager.default.fileExists(atPath: path)
        }
        if items.count != before {
            LineController.log.notice("pruned \(before - self.items.count) item(s) whose files are gone")
            persist()
        }
    }

    // MARK: Persistence

    private func load() {
        guard let data = settings.lineItemsJSON.data(using: .utf8),
              let saved = try? JSONDecoder().decode([LineItem].self, from: data) else { return }
        items = saved.filter { item in
            guard let path = item.path else { return true }
            return FileManager.default.fileExists(atPath: path)
        }
    }

    func persist() {
        guard let data = try? JSONEncoder().encode(items), let json = String(data: data, encoding: .utf8) else { return }
        if settings.lineItemsJSON != json { settings.lineItemsJSON = json }
    }
}

/// Where everything sits: the rope's curve and each photo's spot, shared by drawing and hit-testing.
struct LineLayout {
    struct Slot {
        let id: UUID
        /// Where the clothespin grips the rope (top-left origin, panel coordinates).
        let pin: CGPoint
        /// The photo or card, before tilt and zoom.
        let frame: CGRect
        let tilt: Double
    }

    let width: CGFloat
    let photoHeight: CGFloat
    let slots: [Slot]
    let ropeTop: CGFloat
    let hiddenCount: Int

    static let gap: CGFloat = 26
    static let margin: CGFloat = 46

    var scale: CGFloat { photoHeight / 84 }
    var pinLength: CGFloat { 30 * scale }
    /// How far the photo's top edge sits below the point where the pin grips the rope.
    var photoDrop: CGFloat { 12 * scale }

    static func panelHeight(photoHeight: CGFloat) -> CGFloat { photoHeight * 1.5 + 78 }

    static func width(of item: LineItem, photoHeight h: CGFloat) -> CGFloat {
        switch item.kind {
        case .text: return h * 1.12
        case .link: return h * 1.5
        default: return h * min(1.9, max(0.58, item.aspect))
        }
    }

    /// How many average photos fit across a screen this wide.
    static func capacity(width: CGFloat, photoHeight h: CGFloat) -> Int {
        max(3, Int((width - margin * 2 + gap) / (h * 1.42 + gap)))
    }

    init(items: [LineItem], width: CGFloat, photoHeight: CGFloat) {
        self.width = width
        self.photoHeight = photoHeight
        ropeTop = 16
        // Newest on the right. A crowded line bunches up (photos overlap like laundry pushed
        // together); only when even that is too tight do the oldest drop out of view.
        let available = width - Self.margin * 2
        var shown = items
        var gap = Self.gap
        while !shown.isEmpty {
            let widths = shown.map { Self.width(of: $0, photoHeight: photoHeight) }
            let total = widths.reduce(0, +)
            guard shown.count > 1 else { break }
            let needed = (available - total) / CGFloat(shown.count - 1)
            if needed >= Self.gap { gap = Self.gap; break }
            let tightest = -0.5 * (widths.min() ?? photoHeight)
            if needed >= tightest { gap = needed; break }
            shown.removeFirst()
        }
        hiddenCount = items.count - shown.count
        let used = shown.map { Self.width(of: $0, photoHeight: photoHeight) }.reduce(0, +) + gap * CGFloat(max(0, shown.count - 1))
        var x = (width - used) / 2
        var slots: [Slot] = []
        let sagless = Self.baseRope(width: width, top: ropeTop)
        for item in shown {
            let w = Self.width(of: item, photoHeight: photoHeight)
            let cx = x + w / 2
            let pinY = sagless(cx) + 3 * (photoHeight / 84)
            let drop = 12 * (photoHeight / 84)
            slots.append(Slot(
                id: item.id,
                pin: CGPoint(x: cx, y: pinY),
                frame: CGRect(x: x, y: pinY + drop, width: w, height: photoHeight),
                tilt: Self.tilt(for: item.id)))
            x += w + gap
        }
        self.slots = slots
    }

    /// The rope's height across the screen: a gentle sag, pulled a little lower under each pin.
    func ropeY(_ x: CGFloat) -> CGFloat {
        var y = Self.baseRope(width: width, top: ropeTop)(x)
        for slot in slots {
            let d = (x - slot.pin.x) / (photoHeight * 0.9)
            y += 3 * scale * exp(-d * d)
        }
        return y
    }

    private static func baseRope(width: CGFloat, top: CGFloat) -> (CGFloat) -> CGFloat {
        { x in
            let u = width > 0 ? (2 * x / width - 1) : 0
            return top + 9 * (1 - u * u)
        }
    }

    /// A small, steady lean for each photo so the line looks hand-hung.
    static func tilt(for id: UUID) -> Double {
        let bytes = withUnsafeBytes(of: id.uuid) { Array($0) }
        let n = Double(Int(bytes[3]) | Int(bytes[7]) << 8) / 65535
        return (n * 2 - 1) * 0.055
    }

    func slot(_ id: UUID) -> Slot? { slots.first { $0.id == id } }
}
