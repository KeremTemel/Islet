import AppKit
import SwiftUI
import UniformTypeIdentifiers

enum WidgetMetrics {
    static let height: CGFloat = 156
    static let small: CGFloat = 150
    static let spacing: CGFloat = 10
    static let corner: CGFloat = 20

    static func size(_ size: WidgetSize, on surface: WidgetSurface) -> CGSize {
        switch size {
        case .small: return CGSize(width: small, height: height)
        case .wide: return CGSize(width: small * 2 + spacing, height: height)
        case .large: return CGSize(width: small * 2 + spacing, height: height * 2 + spacing)
        }
    }

    static func width(_ item: WidgetItem) -> CGFloat { size(item.size, on: .desktop).width }
}

let widgetLocale = Locale(identifier: "tr_TR")

func widgetFormatter(_ format: String, zone: TimeZone = .current) -> DateFormatter {
    let f = DateFormatter()
    f.locale = widgetLocale
    f.timeZone = zone
    f.dateFormat = format
    return f
}

enum WidgetSurface {
    case desktop, preview
}

/// What a widget needs from wherever it is shown.
@MainActor
struct WidgetContext {
    let app: AppModel
    var surface: WidgetSurface
    /// A text field inside wants (or no longer wants) the keyboard.
    var onEditing: @MainActor (Bool) -> Void = { _ in }
    /// Called before Islet opens a window of its own (closes the island).
    var dismiss: @MainActor () -> Void = {}

    var board: WidgetBoard { app.widgets }
    var isLive: Bool { surface != .preview }

    func openSettings(_ section: SettingsSection) {
        dismiss()
        app.openSettings(section)
    }
}

// MARK: - Tile

struct WidgetTile: View {
    let item: WidgetItem
    let context: WidgetContext

    private var board: WidgetBoard { context.board }
    private var app: AppModel { context.app }
    private var frame: CGSize { WidgetMetrics.size(item.size, on: context.surface) }
    private var large: Bool { item.size == .large }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: WidgetMetrics.corner, style: .continuous)
        content
            .frame(width: frame.width, height: frame.height)
            .background(background(shape))
            .clipShape(shape)
            .overlay(shape.strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
            .contentShape(shape)
            .contextMenu { if context.surface != .preview { menu } }
    }

    @ViewBuilder private func background(_ shape: RoundedRectangle) -> some View {
        switch context.surface {
        case .preview: shape.fill(Color(white: 0.13))
        case .desktop:
            shape.fill(app.settings.desktopWidgetStyle == .glass ? Color.black.opacity(0.22) : Color(white: 0.1).opacity(0.94))
        }
    }

    @ViewBuilder private var content: some View {
        switch item.kind {
        case .clock: ClockWidget(wide: item.wide).padding(12)
        case .worldClock: WorldClockWidget(item: item).padding(12)
        case .month:
            if large { MonthLargeWidget(calendar: app.calendar).padding(12) } else { MonthWidget(calendar: app.calendar, wide: item.wide).padding(12) }
        case .agenda: AgendaWidget(calendar: app.calendar, size: effectiveSize) { context.openSettings(.calendar) }.padding(12)
        case .countdown: CountdownWidget(item: item).padding(12)
        case .progress: ProgressWidget(wide: item.wide).padding(12)
        case .music: MusicWidget(media: app.media, size: effectiveSize).padding(12)
        case .vinyl: VinylWidget(media: app.media, size: effectiveSize).padding(12)
        case .lyrics: LyricsWidget(media: app.media, lyrics: app.lyrics, settings: app.settings, size: effectiveSize, live: context.isLive).padding(12)
        case .weather:
            if large {
                WeatherLargeWidget(weather: app.weather, settings: app.settings) { context.openSettings(.weather) }.padding(12)
            } else {
                WeatherWidget(weather: app.weather, settings: app.settings, wide: item.wide) { context.openSettings(.weather) }.padding(12)
            }
        case .sun: SunWidget(settings: app.settings, wide: item.wide) { context.openSettings(.weather) }.padding(12)
        case .moon: MoonWidget(wide: item.wide).padding(12)
        case .system: SystemWidget(stats: app.systemStats, wide: item.wide).padding(12)
        case .network: NetworkWidget(stats: app.systemStats, wide: item.wide).padding(12)
        case .battery: BatteryWidget(battery: app.battery, wide: item.wide).padding(12)
        case .shortcuts: ShortcutsWidget(app: app, wide: item.wide).padding(12)
        case .timer: TimerWidget(timer: app.timer, wide: item.wide).padding(12)
        case .stopwatch: StopwatchWidget(item: item, board: board).padding(12)
        case .note: NoteWidget(item: item, board: board, onEditing: context.onEditing).padding(10)
        case .apps: AppsWidget(item: item.size == .large && !large ? { var i = item; i.size = .wide; return i }() : item) { chooseApps() }.padding(10)
        case .photo: PhotoWidget(item: item) { choosePhotos() }
        case .proverb: ProverbWidget(wide: item.wide).padding(12)
        }
    }

    private var effectiveSize: WidgetSize { item.size == .large && !large ? .wide : item.size }

    @ViewBuilder private var menu: some View {
        Picker("Boyut", selection: Binding(get: { item.size }, set: { size in
            var changed = item
            changed.size = size
            board.update(changed)
        })) {
            ForEach(item.kind.sizes) { Text($0.title).tag($0) }
        }
        switch item.kind {
        case .photo:
            Button("Fotoğraf seç…") { choosePhotos() }
        case .apps:
            Button("Uygulama ekle…") { chooseApps() }
            if !item.paths.isEmpty {
                Button("Son uygulamayı çıkar") {
                    var changed = item
                    changed.paths.removeLast()
                    board.update(changed)
                }
            }
        case .countdown, .worldClock, .note:
            Button("Düzenle…") { context.openSettings(.widgets) }
        case .weather, .sun:
            Button("Şehir seç…") { context.openSettings(.weather) }
        default:
            EmptyView()
        }
        Divider()
        Button("Widget ayarları…") { context.openSettings(.widgets) }
        Button("Kaldır", role: .destructive) {
            withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { board.remove(item.id) }
        }
    }

    private func choosePhotos() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image, .folder]
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.message = "Widget'ta dönecek fotoğrafları ya da bir klasörü seç"
        NSApp.activate()
        guard panel.runModal() == .OK, !panel.urls.isEmpty else { return }
        var changed = item
        changed.paths = panel.urls.map(\.path)
        board.update(changed)
    }

    private func chooseApps() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = true
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.message = "Widget'a eklenecek uygulamaları seç"
        NSApp.activate()
        guard panel.runModal() == .OK else { return }
        var changed = item
        for url in panel.urls where !changed.paths.contains(url.path) { changed.paths.append(url.path) }
        board.update(changed)
    }
}

// MARK: - Small pieces

struct WidgetLabel: View {
    let text: String
    var color: Color = .notchSecondary

    var body: some View {
        Text(text.uppercased(with: widgetLocale))
            .font(.system(size: 9.5, weight: .bold))
            .foregroundStyle(color)
            .lineLimit(1)
    }
}

struct WidgetRing: View {
    let value: Double
    let color: Color
    var lineWidth: CGFloat = 6

    var body: some View {
        ZStack {
            Circle().stroke(Color.white.opacity(0.1), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: max(0.001, min(1, value)))
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .animation(.easeInOut(duration: 0.4), value: value)
    }
}

struct WidgetBar: View {
    let value: Double
    let color: Color

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.1))
                Capsule().fill(color).frame(width: max(4, geo.size.width * min(1, max(0, value))))
            }
        }
        .frame(height: 5)
        .animation(.easeInOut(duration: 0.4), value: value)
    }
}

struct WidgetSparkline: View {
    let values: [Double]
    let color: Color
    var maxValue: Double?

    var body: some View {
        GeometryReader { geo in
            let top = max(maxValue ?? (values.max() ?? 1), 1)
            let points = values.enumerated().map { i, v in
                CGPoint(x: values.count > 1 ? geo.size.width * CGFloat(i) / CGFloat(values.count - 1) : 0,
                        y: geo.size.height * (1 - CGFloat(v / top)))
            }
            ZStack {
                Path { p in
                    guard let first = points.first else { return }
                    p.move(to: CGPoint(x: first.x, y: geo.size.height))
                    points.forEach { p.addLine(to: $0) }
                    p.addLine(to: CGPoint(x: points.last!.x, y: geo.size.height))
                    p.closeSubpath()
                }
                .fill(LinearGradient(colors: [color.opacity(0.35), color.opacity(0)], startPoint: .top, endPoint: .bottom))
                Path { p in
                    guard let first = points.first else { return }
                    p.move(to: first)
                    points.dropFirst().forEach { p.addLine(to: $0) }
                }
                .stroke(color, style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
            }
        }
    }
}

// MARK: - Clock

struct WidgetClockFace: View {
    let date: Date
    var zone: TimeZone = .current
    var showSeconds = true

    var body: some View {
        Canvas { ctx, size in
            var cal = Calendar(identifier: .gregorian)
            cal.timeZone = zone
            let c = cal.dateComponents([.hour, .minute, .second, .nanosecond], from: date)
            let hour = Double(c.hour ?? 0), minute = Double(c.minute ?? 0)
            let second = Double(c.second ?? 0) + Double(c.nanosecond ?? 0) / 1e9
            let night = hour < 6 || hour >= 19
            let r = min(size.width, size.height) / 2
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let face = night ? Color(white: 0.12) : Color.white
            let ink = night ? Color.white : Color.black
            ctx.fill(Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)), with: .color(face))
            func point(_ angle: Double, _ length: CGFloat) -> CGPoint {
                CGPoint(x: center.x + sin(angle) * length, y: center.y - cos(angle) * length)
            }
            for i in 0..<60 {
                let a = Double(i) / 60 * 2 * .pi
                let major = i % 5 == 0
                var p = Path()
                p.move(to: point(a, r * (major ? 0.80 : 0.86)))
                p.addLine(to: point(a, r * 0.92))
                ctx.stroke(p, with: .color(ink.opacity(major ? 0.85 : 0.3)), lineWidth: major ? max(1.2, r * 0.035) : 0.7)
            }
            if r > 40 {
                for n in [12, 3, 6, 9] {
                    let a = Double(n % 12) / 12 * 2 * .pi
                    ctx.draw(Text("\(n)").font(.system(size: r * 0.2, weight: .semibold, design: .rounded)).foregroundColor(ink),
                             at: point(a, r * 0.62))
                }
            }
            func hand(_ angle: Double, _ length: CGFloat, _ width: CGFloat, _ color: Color) {
                var p = Path()
                p.move(to: point(angle + .pi, r * 0.1))
                p.addLine(to: point(angle, length))
                ctx.stroke(p, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round))
            }
            hand((hour.truncatingRemainder(dividingBy: 12) + minute / 60) / 12 * 2 * .pi, r * 0.5, max(2.5, r * 0.07), ink)
            hand((minute + second / 60) / 60 * 2 * .pi, r * 0.78, max(2, r * 0.05), ink)
            if showSeconds {
                hand(second / 60 * 2 * .pi, r * 0.84, max(1, r * 0.02), .orange)
            }
            let dot = max(2.5, r * 0.06)
            ctx.fill(Path(ellipseIn: CGRect(x: center.x - dot, y: center.y - dot, width: dot * 2, height: dot * 2)), with: .color(showSeconds ? .orange : ink))
        }
    }
}

private struct ClockWidget: View {
    let wide: Bool

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            if wide {
                HStack(spacing: 16) {
                    WidgetClockFace(date: context.date).frame(width: 124, height: 124)
                    VStack(alignment: .leading, spacing: 2) {
                        WidgetLabel(text: widgetFormatter("EEEE").string(from: context.date), color: .isletRed)
                        Text(widgetFormatter("HH:mm").string(from: context.date))
                            .font(.system(size: 40, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.white)
                        Text(widgetFormatter("d MMMM yyyy").string(from: context.date))
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Color.notchSecondary)
                    }
                    Spacer(minLength: 0)
                }
            } else {
                WidgetClockFace(date: context.date).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }
}

private struct WorldClockWidget: View {
    let item: WidgetItem

    var body: some View {
        let zones = item.zones.compactMap(TimeZone.init(identifier:))
        TimelineView(.periodic(from: .now, by: 1)) { context in
            if zones.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "globe").font(.system(size: 22)).foregroundStyle(Color.notchSecondary)
                    Text("Ayarlar'dan şehir ekle").font(.system(size: 11)).foregroundStyle(Color.notchSecondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if item.wide {
                HStack(spacing: 10) {
                    ForEach(Array(zones.prefix(4).enumerated()), id: \.offset) { _, zone in
                        VStack(spacing: 5) {
                            WidgetClockFace(date: context.date, zone: zone, showSeconds: false).frame(width: 62, height: 62)
                            Text(WorldClockNames.city(zone.identifier))
                                .font(.system(size: 11, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                            Text(relative(zone, context.date))
                                .font(.system(size: 9.5)).foregroundStyle(Color.notchSecondary).lineLimit(1)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .frame(maxHeight: .infinity)
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(zones.prefix(3).enumerated()), id: \.offset) { _, zone in
                        HStack(alignment: .firstTextBaseline) {
                            VStack(alignment: .leading, spacing: 0) {
                                Text(WorldClockNames.city(zone.identifier))
                                    .font(.system(size: 11, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                                Text(relative(zone, context.date))
                                    .font(.system(size: 9)).foregroundStyle(Color.notchSecondary).lineLimit(1)
                            }
                            Spacer(minLength: 2)
                            Text(widgetFormatter("HH:mm", zone: zone).string(from: context.date))
                                .font(.system(size: 17, weight: .semibold, design: .rounded)).monospacedDigit()
                                .foregroundStyle(.white)
                        }
                    }
                    Spacer(minLength: 0)
                }
            }
        }
    }

    private func relative(_ zone: TimeZone, _ now: Date) -> String {
        let diff = Double(zone.secondsFromGMT(for: now) - TimeZone.current.secondsFromGMT(for: now)) / 3600
        var local = Calendar.current
        local.timeZone = .current
        var there = Calendar.current
        there.timeZone = zone
        let dayHere = local.component(.day, from: now), dayThere = there.component(.day, from: now)
        let day = dayThere == dayHere ? "Bugün" : (there.startOfDay(for: now) > local.startOfDay(for: now) || (dayThere > dayHere && dayThere - dayHere < 20) || (dayHere - dayThere > 20) ? "Yarın" : "Dün")
        if diff == 0 { return "\(day), aynı saat" }
        let hours = diff == diff.rounded() ? "\(Int(abs(diff)))" : String(format: "%.1f", abs(diff))
        return "\(day), \(diff > 0 ? "+" : "−")\(hours) sa"
    }
}

// MARK: - Calendar & weather

struct MonthWidget: View {
    let calendar: CalendarService
    let wide: Bool

    var body: some View {
        TimelineView(.everyMinute) { context in
            HStack(alignment: .top, spacing: 14) {
                grid(context.date).frame(width: 126)
                if wide {
                    VStack(alignment: .leading, spacing: 6) {
                        WidgetLabel(text: "Sıradaki")
                        let events = calendar.upcoming.filter { $0.end > context.date }.prefix(3)
                        if !calendar.isAuthorized {
                            Text("Takvim erişimi yok").font(.system(size: 11)).foregroundStyle(Color.notchSecondary)
                        } else if events.isEmpty {
                            Text("İki hafta boyunca boş").font(.system(size: 11.5, weight: .medium)).foregroundStyle(.white)
                        }
                        ForEach(Array(events)) { event in
                            HStack(spacing: 6) {
                                RoundedRectangle(cornerRadius: 1.5).fill(event.color).frame(width: 3, height: 26)
                                VStack(alignment: .leading, spacing: 0) {
                                    Text(event.title).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                                    Text(when(event)).font(.system(size: 10)).foregroundStyle(Color.notchSecondary).lineLimit(1)
                                }
                            }
                            .contentShape(Rectangle())
                            .onTapGesture { calendar.open(event) }
                        }
                        Spacer(minLength: 0)
                    }
                }
            }
        }
    }

    private func grid(_ now: Date) -> some View {
        let cal = Calendar.current
        let interval = cal.dateInterval(of: .month, for: now)!
        let leading = (cal.component(.weekday, from: interval.start) - cal.firstWeekday + 7) % 7
        let count = cal.range(of: .day, in: .month, for: now)?.count ?? 30
        let today = cal.component(.day, from: now)
        let _ = calendar.revision
        let busy = calendar.eventDays(inMonthOf: now)
        let f = DateFormatter()
        f.locale = widgetLocale
        let symbols = f.veryShortStandaloneWeekdaySymbols ?? []
        let first = cal.firstWeekday - 1
        let letters = symbols.isEmpty ? [] : Array(symbols[first...] + symbols[..<first])
        let rows = Int(ceil(Double(leading + count) / 7))
        return VStack(alignment: .leading, spacing: 2) {
            WidgetLabel(text: widgetFormatter("LLLL").string(from: now), color: .isletRed)
            HStack(spacing: 0) {
                ForEach(Array(letters.enumerated()), id: \.offset) { _, l in
                    Text(l).font(.system(size: 8, weight: .bold)).foregroundStyle(Color.white.opacity(0.4)).frame(maxWidth: .infinity)
                }
            }
            ForEach(0..<rows, id: \.self) { row in
                HStack(spacing: 0) {
                    ForEach(0..<7, id: \.self) { column in
                        let n = row * 7 + column - leading + 1
                        ZStack {
                            if n == today { Circle().fill(Color.isletRed).frame(width: 15, height: 15) }
                            if n >= 1 && n <= count {
                                Text("\(n)")
                                    .font(.system(size: 9.5, weight: n == today ? .bold : .medium, design: .rounded))
                                    .foregroundStyle(n == today ? Color.white : Color.white.opacity(n < today ? 0.35 : 0.85))
                                if busy.contains(n) && n != today {
                                    Circle().fill(Color.white.opacity(0.55)).frame(width: 2.5, height: 2.5).offset(y: 7)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 15)
                    }
                }
            }
            Spacer(minLength: 0)
        }
    }

    private func when(_ event: CalendarEvent) -> String {
        let cal = Calendar.current
        let day = cal.isDateInToday(event.start) ? "Bugün" : cal.isDateInTomorrow(event.start) ? "Yarın" : widgetFormatter("EEE d").string(from: event.start)
        return event.isAllDay ? "\(day), tüm gün" : "\(day) \(widgetFormatter("HH:mm").string(from: event.start))"
    }
}

struct WeatherWidget: View {
    let weather: WeatherService
    let settings: AppSettings
    let wide: Bool
    let choosePlace: () -> Void

    var body: some View {
        if !weather.hasPlace {
            VStack(spacing: 8) {
                Image(systemName: "cloud.sun.fill").symbolRenderingMode(.multicolor).font(.system(size: 28))
                Button("Şehir seç", action: choosePlace)
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(Capsule().fill(Color.white.opacity(0.12)))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let current = weather.current {
            HStack(alignment: .top, spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    WidgetLabel(text: settings.weatherCity, color: .white.opacity(0.8))
                    Text("\(Int(current.temperature.rounded()))°")
                        .font(.system(size: 38, weight: .medium, design: .rounded))
                        .foregroundStyle(.white)
                    Spacer(minLength: 0)
                    Image(systemName: WeatherService.symbol(current.code, isDay: current.isDay))
                        .symbolRenderingMode(.multicolor)
                        .font(.system(size: 18))
                    Text(WeatherService.title(current.code))
                        .font(.system(size: 11.5, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                    if let today = weather.days.first {
                        Text("Y:\(Int(today.high.rounded()))°  D:\(Int(today.low.rounded()))°")
                            .font(.system(size: 10.5, weight: .medium)).foregroundStyle(Color.notchSecondary)
                    }
                }
                .frame(width: 126, alignment: .leading)
                if wide {
                    HStack(spacing: 0) {
                        ForEach(weather.hours.prefix(5)) { hour in
                            VStack(spacing: 8) {
                                Text(widgetFormatter("HH").string(from: hour.date))
                                    .font(.system(size: 10.5, weight: .semibold)).foregroundStyle(Color.notchSecondary)
                                Image(systemName: WeatherService.symbol(hour.code, isDay: isDay(hour.date)))
                                    .symbolRenderingMode(.multicolor).font(.system(size: 15)).frame(height: 20)
                                Text("\(Int(hour.temperature.rounded()))°")
                                    .font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                                if hour.precipitation > 0 {
                                    Text("%\(hour.precipitation)").font(.system(size: 9)).foregroundStyle(Color.cyan)
                                }
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                    .frame(maxHeight: .infinity, alignment: .center)
                }
            }
        } else {
            VStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text(weather.errorMessage ?? "Hava durumu yükleniyor").font(.system(size: 10.5)).foregroundStyle(Color.notchSecondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .onAppear { weather.refresh() }
        }
    }

    private func isDay(_ date: Date) -> Bool {
        let hour = Calendar.current.component(.hour, from: date)
        return hour >= 7 && hour < 19
    }
}

// MARK: - System

private struct SystemWidget: View {
    let stats: SystemStats
    let wide: Bool

    var body: some View {
        Group {
            if wide {
                HStack(alignment: .top, spacing: 16) {
                    VStack(alignment: .leading, spacing: 4) {
                        WidgetLabel(text: "İşlemci", color: .isletGreen)
                        Text("%\(Int(stats.cpu * 100))")
                            .font(.system(size: 26, weight: .semibold, design: .rounded)).monospacedDigit().foregroundStyle(.white)
                        WidgetSparkline(values: stats.cpuHistory, color: .isletGreen, maxValue: 1).frame(height: 60)
                    }
                    .frame(width: 126)
                    VStack(alignment: .leading, spacing: 9) {
                        meter("Bellek", value: stats.memoryFraction, detail: "\(SystemStats.size(stats.memoryUsed)) / \(SystemStats.size(stats.memoryTotal))", color: .cyan)
                        meter("Disk", value: stats.diskFraction, detail: "\(SystemStats.size(stats.diskFree)) boş", color: .orange)
                        Text("Açık kalma: \(uptime)")
                            .font(.system(size: 10)).foregroundStyle(Color.notchSecondary)
                        Spacer(minLength: 0)
                    }
                }
            } else {
                VStack(spacing: 10) {
                    HStack(spacing: 12) {
                        ringStat("CPU", stats.cpu, .isletGreen)
                        ringStat("RAM", stats.memoryFraction, .cyan)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Text("Disk").font(.system(size: 10, weight: .semibold)).foregroundStyle(Color.notchSecondary)
                            Spacer()
                            Text("\(SystemStats.size(stats.diskFree)) boş").font(.system(size: 10)).foregroundStyle(.white)
                        }
                        WidgetBar(value: stats.diskFraction, color: .orange)
                    }
                }
                .frame(maxHeight: .infinity)
            }
        }
        .onAppear { stats.retain() }
        .onDisappear { stats.release() }
    }

    private func ringStat(_ title: String, _ value: Double, _ color: Color) -> some View {
        ZStack {
            WidgetRing(value: value, color: color, lineWidth: 6)
            VStack(spacing: 0) {
                Text("\(Int(value * 100))").font(.system(size: 15, weight: .semibold, design: .rounded)).monospacedDigit().foregroundStyle(.white)
                Text(title).font(.system(size: 8.5, weight: .bold)).foregroundStyle(Color.notchSecondary)
            }
        }
        .frame(width: 56, height: 56)
    }

    private func meter(_ title: String, value: Double, detail: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(title).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(.white)
                Spacer()
                Text(detail).font(.system(size: 10)).foregroundStyle(Color.notchSecondary).lineLimit(1)
            }
            WidgetBar(value: value, color: color)
        }
    }

    private var uptime: String {
        let s = Int(ProcessInfo.processInfo.systemUptime)
        let days = s / 86400, hours = (s % 86400) / 3600, minutes = (s % 3600) / 60
        return days > 0 ? "\(days) gün \(hours) sa" : "\(hours) sa \(minutes) dk"
    }
}

private struct NetworkWidget: View {
    let stats: SystemStats
    let wide: Bool

    var body: some View {
        let top = max((stats.downHistory + stats.upHistory).max() ?? 1, 64 * 1024)
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top) {
                rate("arrow.down", stats.down, .cyan)
                Spacer(minLength: 4)
                rate("arrow.up", stats.up, .orange)
            }
            ZStack {
                WidgetSparkline(values: stats.downHistory, color: .cyan, maxValue: top)
                WidgetSparkline(values: stats.upHistory, color: .orange, maxValue: top)
            }
            if wide {
                Text("Yerel IP: \(stats.localIP ?? "—")").font(.system(size: 10)).foregroundStyle(Color.notchSecondary)
            }
        }
        .onAppear { stats.retain() }
        .onDisappear { stats.release() }
    }

    private func rate(_ symbol: String, _ value: Double, _ color: Color) -> some View {
        HStack(spacing: 3) {
            Image(systemName: symbol).font(.system(size: 10, weight: .bold)).foregroundStyle(color)
            Text(SystemStats.rate(value))
                .font(.system(size: wide ? 17 : 13, weight: .semibold, design: .rounded)).monospacedDigit()
                .foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.7)
        }
    }
}

private struct BatteryWidget: View {
    let battery: BatteryService
    let wide: Bool

    var body: some View {
        let color: Color = battery.isCharging || battery.isPluggedIn ? .isletGreen : (battery.level <= 20 ? .isletRed : (battery.isLowPowerMode ? .yellow : .isletGreen))
        HStack(spacing: 16) {
            ZStack {
                WidgetRing(value: Double(battery.level) / 100, color: color, lineWidth: 8)
                VStack(spacing: 0) {
                    if battery.isCharging {
                        Image(systemName: "bolt.fill").font(.system(size: 12)).foregroundStyle(color)
                    }
                    Text("%\(battery.level)").font(.system(size: 18, weight: .semibold, design: .rounded)).foregroundStyle(.white)
                }
            }
            .frame(width: 92, height: 92)
            .frame(maxWidth: wide ? nil : .infinity)
            if wide {
                VStack(alignment: .leading, spacing: 4) {
                    WidgetLabel(text: "Mac", color: .white.opacity(0.8))
                    Text(status).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                    if battery.isLowPowerMode {
                        Label("Düşük güç modu", systemImage: "leaf.fill").font(.system(size: 10.5)).foregroundStyle(.yellow)
                    }
                    Spacer(minLength: 0)
                }
                Spacer(minLength: 0)
            }
        }
        .frame(maxHeight: .infinity)
        .overlay(alignment: .bottom) {
            if !wide {
                Text(status).font(.system(size: 9.5)).foregroundStyle(Color.notchSecondary).lineLimit(1).offset(y: 4)
            }
        }
    }

    private var status: String {
        if !battery.hasBattery { return "Pil yok" }
        if battery.isCharging { return "Şarj oluyor" }
        if battery.isPluggedIn { return "Adaptöre bağlı" }
        if let m = battery.minutesRemaining { return "\(m / 60) sa \(m % 60) dk kaldı" }
        return "Pilde"
    }
}

// MARK: - Timer & countdown

private struct TimerWidget: View {
    let timer: TimerService
    let wide: Bool

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            if timer.isActive {
                HStack(spacing: 14) {
                    ZStack {
                        WidgetRing(value: 1 - timer.progress(at: context.date), color: .isletOrange, lineWidth: 7)
                        Text(formatTime(timer.remaining(at: context.date)))
                            .font(.system(size: 17, weight: .semibold, design: .rounded)).monospacedDigit().foregroundStyle(.white)
                    }
                    .frame(width: 96, height: 96)
                    VStack(spacing: 8) {
                        if timer.isRunning {
                            control("pause.fill") { timer.pause() }
                        } else {
                            control("play.fill") { timer.resume() }
                        }
                        control("xmark") { timer.stop() }
                    }
                    if wide {
                        VStack(alignment: .leading, spacing: 3) {
                            WidgetLabel(text: timer.label, color: .isletOrange)
                            Text(timer.isRunning ? "Çalışıyor" : "Duraklatıldı").font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                            Button("+1 dk") { timer.addMinute() }
                                .buttonStyle(.plain).font(.system(size: 11, weight: .semibold)).foregroundStyle(Color.isletOrange)
                        }
                        Spacer(minLength: 0)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    WidgetLabel(text: "Zamanlayıcı", color: .isletOrange)
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: wide ? 3 : 2), spacing: 6) {
                        ForEach(wide ? [5, 10, 15, 25, 45, 60] : [5, 15, 25, 60], id: \.self) { minutes in
                            Button {
                                timer.start(minutes: minutes)
                            } label: {
                                Text("\(minutes) dk")
                                    .font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                                    .frame(maxWidth: .infinity).frame(height: 34)
                                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.isletOrange.opacity(0.22)))
                            }
                            .buttonStyle(PressableButtonStyle())
                        }
                    }
                    Spacer(minLength: 0)
                }
            }
        }
    }

    private func control(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 12, weight: .bold)).foregroundStyle(.white)
                .frame(width: 32, height: 32).background(Circle().fill(Color.white.opacity(0.14)))
        }
        .buttonStyle(PressableButtonStyle())
    }
}

private struct CountdownWidget: View {
    let item: WidgetItem

    var body: some View {
        TimelineView(.everyMinute) { context in
            let target = item.date ?? context.date
            let seconds = target.timeIntervalSince(context.date)
            let days = Int(seconds / 86400), hours = Int(seconds.truncatingRemainder(dividingBy: 86400) / 3600)
            let minutes = Int(seconds.truncatingRemainder(dividingBy: 3600) / 60)
            VStack(alignment: .leading, spacing: 4) {
                WidgetLabel(text: item.title.isEmpty ? "Geri sayım" : item.title, color: Color(nsColor: .systemPurple))
                Spacer(minLength: 0)
                if seconds <= 0 {
                    Text("Geldi! 🎉").font(.system(size: 24, weight: .semibold, design: .rounded)).foregroundStyle(.white)
                } else if item.wide {
                    HStack(spacing: 8) {
                        box(days, "gün")
                        box(hours, "saat")
                        box(minutes, "dakika")
                    }
                } else if days >= 1 {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text("\(days)").font(.system(size: 44, weight: .semibold, design: .rounded)).foregroundStyle(.white)
                        Text("gün").font(.system(size: 14, weight: .semibold)).foregroundStyle(Color.notchSecondary)
                    }
                } else {
                    Text("\(hours) sa \(minutes) dk").font(.system(size: 24, weight: .semibold, design: .rounded)).foregroundStyle(.white)
                }
                Text(widgetFormatter("d MMMM yyyy, EEEE").string(from: target))
                    .font(.system(size: 10.5)).foregroundStyle(Color.notchSecondary).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func box(_ value: Int, _ unit: String) -> some View {
        VStack(spacing: 0) {
            Text("\(value)").font(.system(size: 30, weight: .semibold, design: .rounded)).monospacedDigit().foregroundStyle(.white)
            Text(unit).font(.system(size: 10, weight: .semibold)).foregroundStyle(Color.notchSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(nsColor: .systemPurple).opacity(0.2)))
    }
}

// MARK: - Note, photo, apps

private struct NoteWidget: View {
    let item: WidgetItem
    let board: WidgetBoard
    let onEditing: (Bool) -> Void
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            WidgetLabel(text: item.title.isEmpty ? "Not" : item.title, color: .yellow)
                .padding(.leading, 4)
            ZStack(alignment: .topLeading) {
                if text.isEmpty {
                    Text("Bir şey yaz…").font(.system(size: 12)).foregroundStyle(Color.white.opacity(0.3)).padding(.top, 1).padding(.leading, 5)
                }
                TextEditor(text: $text)
                    .font(.system(size: 12))
                    .foregroundStyle(.white)
                    .scrollContentBackground(.hidden)
                    .focused($focused)
            }
        }
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.yellow.opacity(0.08)).padding(-4))
        .simultaneousGesture(TapGesture().onEnded {
            onEditing(true)
            focused = true
        })
        .onAppear { text = item.text }
        .onChange(of: focused) { _, on in onEditing(on) }
        .onChange(of: text) { _, new in
            guard new != item.text else { return }
            var changed = item
            changed.text = new
            board.update(changed)
        }
    }
}

private struct PhotoWidget: View {
    let item: WidgetItem
    let choose: () -> Void
    @State private var images: [URL] = []
    @State private var cache: [URL: NSImage] = [:]

    var body: some View {
        Group {
            if images.isEmpty {
                Button(action: choose) {
                    VStack(spacing: 8) {
                        Image(systemName: "photo.on.rectangle.angled").font(.system(size: 26)).foregroundStyle(Color(nsColor: .systemPink))
                        Text("Fotoğraf seç").font(.system(size: 11.5, weight: .semibold)).foregroundStyle(.white)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } else {
                TimelineView(.periodic(from: .now, by: 30)) { context in
                    let index = Int(context.date.timeIntervalSince1970 / 30) % images.count
                    let url = images[index]
                    ZStack {
                        if let image = cache[url] {
                            Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
                                .frame(width: WidgetMetrics.width(item), height: WidgetMetrics.height).clipped()
                                .transition(.opacity)
                        } else {
                            Color.white.opacity(0.05)
                        }
                    }
                    .animation(.easeInOut(duration: 0.6), value: url)
                    .task(id: url) { await load(url, next: images[(index + 1) % images.count]) }
                    .onTapGesture(count: 2) { NSWorkspace.shared.open(url) }
                }
            }
        }
        .task(id: item.paths) { images = Self.collect(item.paths) }
    }

    private func load(_ url: URL, next: URL) async {
        for target in [url, next] where cache[target] == nil {
            let size = WidgetMetrics.width(item) * 2
            let image = await Task.detached(priority: .utility) { () -> NSImage? in
                guard let source = CGImageSourceCreateWithURL(target as CFURL, nil),
                      let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                          kCGImageSourceCreateThumbnailFromImageAlways: true,
                          kCGImageSourceThumbnailMaxPixelSize: Int(size * 1.5),
                          kCGImageSourceCreateThumbnailWithTransform: true,
                      ] as CFDictionary) else { return nil }
                return NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
            }.value
            if let image { cache[target] = image }
        }
        if cache.count > 12 { cache = cache.filter { $0.key == url || $0.key == next } }
    }

    static func collect(_ paths: [String]) -> [URL] {
        var result: [URL] = []
        let imageExtensions: Set<String> = ["jpg", "jpeg", "png", "heic", "heif", "gif", "tiff", "webp", "bmp"]
        for path in paths {
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: path, isDirectory: &isDir) else { continue }
            if isDir.boolValue {
                let files = (try? FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: path), includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
                result += files.filter { imageExtensions.contains($0.pathExtension.lowercased()) }.sorted { $0.lastPathComponent < $1.lastPathComponent }.prefix(300)
            } else {
                result.append(URL(fileURLWithPath: path))
            }
        }
        return result
    }
}

private struct AppsWidget: View {
    let item: WidgetItem
    let add: () -> Void

    var body: some View {
        let limit = item.size == .large ? 16 : item.wide ? 8 : 4
        let apps = item.paths.filter { FileManager.default.fileExists(atPath: $0) }.prefix(limit)
        let running = Set(NSWorkspace.shared.runningApplications.compactMap { $0.bundleURL?.path })
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: item.wide ? 4 : 2), spacing: 6) {
            ForEach(Array(apps), id: \.self) { path in
                AppIconButton(path: path, running: running.contains(path))
            }
            if apps.count < limit {
                Button(action: add) {
                    Image(systemName: "plus").font(.system(size: 14, weight: .semibold)).foregroundStyle(Color.white.opacity(0.5))
                        .frame(width: 50, height: 50)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.white.opacity(0.2), style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
                }
                .buttonStyle(PressableButtonStyle())
                .help("Uygulama ekle")
            }
        }
        .frame(maxHeight: .infinity)
    }
}

struct AppIconButton: View {
    let path: String
    let running: Bool
    @State private var hovering = false

    var body: some View {
        Button {
            NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: path), configuration: NSWorkspace.OpenConfiguration())
        } label: {
            VStack(spacing: 2) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: path))
                    .resizable().frame(width: 48, height: 48)
                    .scaleEffect(hovering ? 1.08 : 1)
                Circle().fill(running ? Color.white.opacity(0.7) : .clear).frame(width: 3.5, height: 3.5)
            }
        }
        .buttonStyle(PressableButtonStyle())
        .onHover { h in withAnimation(.spring(response: 0.25, dampingFraction: 0.7)) { hovering = h } }
        .help(FileManager.default.displayName(atPath: path).replacingOccurrences(of: ".app", with: ""))
    }
}
