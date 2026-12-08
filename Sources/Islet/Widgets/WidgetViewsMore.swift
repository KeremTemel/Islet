import AppKit
import SwiftUI

// MARK: - Large calendar and weather

/// The month with the next events beside it, and what comes after those below.
struct MonthLargeWidget: View {
    let calendar: CalendarService

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            MonthWidget(calendar: calendar, wide: true).frame(height: 132)
            Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)
            TimelineView(.everyMinute) { context in
                let later = calendar.upcoming.filter { $0.end > context.date }.dropFirst(3).prefix(4)
                VStack(alignment: .leading, spacing: 6) {
                    WidgetLabel(text: "Daha sonra")
                    if later.isEmpty {
                        Text("Başka etkinlik yok").font(.system(size: 11.5)).foregroundStyle(Color.notchSecondary)
                    }
                    ForEach(Array(later)) { event in
                        AgendaRow(event: event, now: context.date, compact: true) { calendar.open(event) }
                    }
                    Spacer(minLength: 0)
                }
            }
        }
    }
}

/// Now and the next hours on top, the coming days below.
struct WeatherLargeWidget: View {
    let weather: WeatherService
    let settings: AppSettings
    let choosePlace: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            WeatherWidget(weather: weather, settings: settings, wide: true, choosePlace: choosePlace).frame(height: 132)
            if weather.hasPlace, !weather.days.isEmpty {
                Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)
                let days = Array(weather.days.prefix(5))
                let low = days.map(\.low).min() ?? 0, high = days.map(\.high).max() ?? 1
                VStack(spacing: 7) {
                    ForEach(days) { day in
                        HStack(spacing: 8) {
                            Text(Calendar.current.isDateInToday(day.date) ? "Bugün" : widgetFormatter("EEE").string(from: day.date))
                                .font(.system(size: 11.5, weight: .semibold)).foregroundStyle(.white)
                                .frame(width: 44, alignment: .leading)
                            Image(systemName: WeatherService.symbol(day.code))
                                .symbolRenderingMode(.multicolor).font(.system(size: 13)).frame(width: 22)
                            Text("\(Int(day.low.rounded()))°").font(.system(size: 11, weight: .medium)).foregroundStyle(Color.notchSecondary)
                                .frame(width: 30, alignment: .trailing)
                            GeometryReader { geo in
                                let span = max(1, high - low)
                                let start = (day.low - low) / span, end = (day.high - low) / span
                                ZStack(alignment: .leading) {
                                    Capsule().fill(Color.white.opacity(0.1))
                                    Capsule()
                                        .fill(LinearGradient(colors: [.cyan, .yellow, .orange], startPoint: .leading, endPoint: .trailing))
                                        .frame(width: max(6, geo.size.width * (end - start)))
                                        .offset(x: geo.size.width * start)
                                }
                            }
                            .frame(height: 5)
                            Text("\(Int(day.high.rounded()))°").font(.system(size: 11, weight: .semibold)).foregroundStyle(.white)
                                .frame(width: 30, alignment: .leading)
                        }
                    }
                }
                Spacer(minLength: 0)
            }
        }
    }
}

// MARK: - Agenda

struct AgendaRow: View {
    let event: CalendarEvent
    let now: Date
    var compact = false
    let open: () -> Void

    var body: some View {
        HStack(spacing: 7) {
            RoundedRectangle(cornerRadius: 1.5).fill(event.color).frame(width: 3, height: compact ? 24 : 28)
            VStack(alignment: .leading, spacing: 0) {
                Text(event.title).font(.system(size: compact ? 11.5 : 12, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                Text(detail).font(.system(size: 10)).foregroundStyle(event.isOngoing ? event.color : Color.notchSecondary).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: open)
    }

    private var detail: String {
        let cal = Calendar.current
        if cal.isDateInToday(event.start) || event.isOngoing { return CalendarText.timeLine(event, now: now) }
        let day = cal.isDateInTomorrow(event.start) ? "Yarın" : widgetFormatter("d MMM EEE").string(from: event.start)
        return event.isAllDay ? "\(day), tüm gün" : "\(day) \(widgetFormatter("HH:mm").string(from: event.start))"
    }
}

struct AgendaWidget: View {
    let calendar: CalendarService
    let size: WidgetSize
    let openSettings: () -> Void

    var body: some View {
        TimelineView(.everyMinute) { context in
            let now = context.date
            let events = calendar.upcoming.filter { $0.end > now }
            VStack(alignment: .leading, spacing: 7) {
                HStack {
                    WidgetLabel(text: "Yaklaşanlar", color: .isletRed)
                    Spacer()
                    Text(widgetFormatter("d MMMM").string(from: now)).font(.system(size: 10, weight: .medium)).foregroundStyle(Color.notchSecondary)
                }
                if !calendar.isAuthorized {
                    Spacer(minLength: 0)
                    Text("Takvim erişimi yok").font(.system(size: 11.5, weight: .semibold)).foregroundStyle(.white)
                    Button("İzin ver") { calendar.requestAccess() }
                        .buttonStyle(.plain).font(.system(size: 11, weight: .semibold)).foregroundStyle(Color.isletRed)
                    Spacer(minLength: 0)
                } else if events.isEmpty {
                    Spacer(minLength: 0)
                    Image(systemName: "checkmark.circle").font(.system(size: 22)).foregroundStyle(Color.isletGreen)
                    Text("İki hafta boyunca boş").font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                    Spacer(minLength: 0)
                } else if size == .small {
                    let next = events[0]
                    Spacer(minLength: 0)
                    RoundedRectangle(cornerRadius: 1.5).fill(next.color).frame(width: 26, height: 3)
                    Text(next.title).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white).lineLimit(2)
                    Text(AgendaRow(event: next, now: now, open: {}).detailText)
                        .font(.system(size: 10.5, weight: .medium)).foregroundStyle(next.isOngoing ? next.color : Color.notchSecondary).lineLimit(1)
                    Spacer(minLength: 0)
                    if events.count > 1 {
                        Text("+\(events.count - 1) etkinlik daha").font(.system(size: 10)).foregroundStyle(Color.notchSecondary)
                    }
                } else {
                    let shown = Array(events.prefix(size == .large ? 8 : 3))
                    ForEach(Array(shown.enumerated()), id: \.element.id) { index, event in
                        if size == .large, index == 0 || !Calendar.current.isDate(event.start, inSameDayAs: shown[index - 1].start) {
                            Text(dayTitle(event.start, now: now))
                                .font(.system(size: 10, weight: .bold)).foregroundStyle(Color.white.opacity(0.45))
                                .padding(.top, index == 0 ? 0 : 3)
                        }
                        AgendaRow(event: event, now: now, compact: size == .large) { calendar.open(event) }
                    }
                    Spacer(minLength: 0)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func dayTitle(_ date: Date, now: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(date) || date < now { return "BUGÜN" }
        if cal.isDateInTomorrow(date) { return "YARIN" }
        return widgetFormatter("d MMMM EEEE").string(from: date).uppercased(with: widgetLocale)
    }
}

private extension AgendaRow {
    var detailText: String { detail }
}

// MARK: - Time passing

struct ProgressWidget: View {
    let wide: Bool

    private struct Period: Identifiable {
        let id: String
        let fraction: Double
        let color: Color
        let left: String
    }

    var body: some View {
        TimelineView(.everyMinute) { context in
            let periods = Self.periods(context.date)
            if wide {
                VStack(alignment: .leading, spacing: 9) {
                    ForEach(periods) { p in
                        HStack(spacing: 10) {
                            Text(p.id).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(.white).frame(width: 40, alignment: .leading)
                            WidgetBar(value: p.fraction, color: p.color)
                            Text("%\(Int(p.fraction * 100))").font(.system(size: 11, weight: .semibold, design: .rounded)).monospacedDigit()
                                .foregroundStyle(.white).frame(width: 36, alignment: .trailing)
                        }
                    }
                    Spacer(minLength: 0)
                    Text(periods.last?.left ?? "").font(.system(size: 10.5)).foregroundStyle(Color.notchSecondary)
                }
            } else {
                let year = periods.last!
                VStack(alignment: .leading, spacing: 4) {
                    WidgetLabel(text: widgetFormatter("yyyy").string(from: context.date), color: year.color)
                    Text("%\(Int(year.fraction * 100))")
                        .font(.system(size: 34, weight: .semibold, design: .rounded)).foregroundStyle(.white)
                    Text("yılın geçti").font(.system(size: 10.5)).foregroundStyle(Color.notchSecondary)
                    Spacer(minLength: 0)
                    ForEach(periods.dropLast()) { p in
                        HStack(spacing: 6) {
                            Text(p.id).font(.system(size: 9.5, weight: .semibold)).foregroundStyle(Color.notchSecondary).frame(width: 34, alignment: .leading)
                            WidgetBar(value: p.fraction, color: p.color)
                        }
                    }
                }
            }
        }
    }

    private static func periods(_ now: Date) -> [Period] {
        let cal = Calendar.current
        func fraction(_ unit: Calendar.Component) -> (Double, DateInterval?) {
            guard let interval = cal.dateInterval(of: unit, for: now) else { return (0, nil) }
            return (now.timeIntervalSince(interval.start) / interval.duration, interval)
        }
        let (day, _) = fraction(.day)
        let (week, _) = fraction(.weekOfYear)
        let (month, _) = fraction(.month)
        let (year, yearInterval) = fraction(.year)
        let daysLeft = yearInterval.map { cal.dateComponents([.day], from: now, to: $0.end).day ?? 0 } ?? 0
        return [
            Period(id: "Gün", fraction: day, color: .orange, left: ""),
            Period(id: "Hafta", fraction: week, color: .mint, left: ""),
            Period(id: "Ay", fraction: month, color: .cyan, left: ""),
            Period(id: "Yıl", fraction: year, color: .purple, left: "Yılın bitmesine \(daysLeft) gün"),
        ]
    }
}

// MARK: - Music

private func clock(_ seconds: Double) -> String {
    let s = max(0, Int(seconds.rounded(.down)))
    return String(format: "%d:%02d", s / 60, s % 60)
}

private struct MediaControls: View {
    let media: MediaController
    let isPlaying: Bool
    var size: CGFloat = 15

    var body: some View {
        HStack {
            button("backward.fill", size: size, help: "Önceki") { media.previous() }
            Spacer(minLength: 0)
            button(isPlaying ? "pause.fill" : "play.fill", size: size * 1.35, help: isPlaying ? "Duraklat" : "Çal") { media.togglePlayPause() }
            Spacer(minLength: 0)
            button("forward.fill", size: size, help: "Sonraki") { media.next() }
        }
    }

    private func button(_ symbol: String, size: CGFloat, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: size * 2, height: size * 1.8)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableButtonStyle())
        .help(help)
    }
}

private struct MediaProgress: View {
    let np: NowPlaying

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let elapsed = min(np.duration, np.currentElapsed(at: context.date))
            VStack(spacing: 3) {
                WidgetBar(value: np.duration > 0 ? elapsed / np.duration : 0, color: .white.opacity(0.85))
                HStack {
                    Text(clock(elapsed))
                    Spacer()
                    Text("-" + clock(np.duration - elapsed))
                }
                .font(.system(size: 9.5, weight: .medium, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(Color.notchSecondary)
            }
        }
    }
}

private struct NothingPlaying: View {
    let media: MediaController
    var symbol = "music.note"

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: 26, weight: .semibold)).foregroundStyle(Color.pink.opacity(0.85))
            Text("Şu an çalan yok").font(.system(size: 11.5, weight: .semibold)).foregroundStyle(.white)
            Button("Müziği aç") { media.openSourceApp() }
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(Capsule().fill(Color.white.opacity(0.12)))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// The song that's playing, with its cover and controls.
struct MusicWidget: View {
    let media: MediaController
    let size: WidgetSize

    var body: some View {
        Group {
            if let np = media.nowPlaying {
                switch size {
                case .small: small(np)
                case .wide: wide(np)
                case .large: large(np)
                }
            } else {
                NothingPlaying(media: media)
            }
        }
        .background(
            LinearGradient(colors: [media.accentColor.opacity(media.nowPlaying == nil || media.artwork == nil ? 0 : 0.35), .clear],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
                .padding(-12))
    }

    private func titles(_ np: NowPlaying, size: CGFloat, center: Bool = false) -> some View {
        VStack(alignment: center ? .center : .leading, spacing: 1) {
            Text(np.title.isEmpty ? "Bilinmeyen şarkı" : np.title)
                .font(.system(size: size, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
            Text(np.artist).font(.system(size: size - 2)).foregroundStyle(Color.white.opacity(0.65)).lineLimit(1)
        }
    }

    private func small(_ np: NowPlaying) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top) {
                ArtworkView(image: media.artwork, size: 58, cornerRadius: 12)
                    .onTapGesture { media.openSourceApp() }
                Spacer(minLength: 0)
                WaveformView(isPlaying: np.isPlaying, color: media.accentColor, barCount: 4, maxHeight: 14)
            }
            Spacer(minLength: 0)
            titles(np, size: 12.5)
            MediaControls(media: media, isPlaying: np.isPlaying, size: 12)
        }
    }

    private func wide(_ np: NowPlaying) -> some View {
        HStack(spacing: 14) {
            ArtworkView(image: media.artwork, size: 132, cornerRadius: 14)
                .onTapGesture { media.openSourceApp() }
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text(np.source.displayName)
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(media.artwork == nil ? Color.notchSecondary : media.accentColor)
                    Spacer()
                    WaveformView(isPlaying: np.isPlaying, color: media.accentColor, barCount: 4, maxHeight: 12)
                }
                titles(np, size: 13.5)
                Spacer(minLength: 0)
                if np.duration > 0 { MediaProgress(np: np) }
                MediaControls(media: media, isPlaying: np.isPlaying, size: 14)
            }
        }
    }

    private func large(_ np: NowPlaying) -> some View {
        VStack(spacing: 10) {
            ArtworkView(image: media.artwork, size: 178, cornerRadius: 18)
                .shadow(color: media.accentColor.opacity(0.45), radius: 16, y: 6)
                .onTapGesture { media.openSourceApp() }
                .padding(.top, 4)
            titles(np, size: 15, center: true)
            Spacer(minLength: 0)
            if np.duration > 0 { MediaProgress(np: np) }
            MediaControls(media: media, isPlaying: np.isPlaying, size: 17)
        }
    }
}

/// A record that spins while music plays, with the cover as its label.
struct VinylWidget: View {
    let media: MediaController
    let size: WidgetSize
    @State private var banked: Double = 0
    @State private var since: Date?

    var body: some View {
        let np = media.nowPlaying
        let playing = np?.isPlaying ?? false
        Group {
            switch size {
            case .small:
                record(playing)
            case .wide:
                HStack(spacing: 14) {
                    record(playing).frame(width: 132, height: 132)
                    VStack(alignment: .leading, spacing: 5) {
                        WidgetLabel(text: "Plak", color: Color(nsColor: .systemBrown))
                        if let np {
                            Text(np.title).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(.white).lineLimit(2)
                            Text(np.artist).font(.system(size: 11.5)).foregroundStyle(Color.white.opacity(0.65)).lineLimit(1)
                            Spacer(minLength: 0)
                            MediaControls(media: media, isPlaying: playing, size: 14)
                        } else {
                            Text("Şu an çalan yok").font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                            Spacer(minLength: 0)
                            Button("Müziği aç") { media.openSourceApp() }
                                .buttonStyle(.plain).font(.system(size: 11, weight: .semibold)).foregroundStyle(Color.pink)
                        }
                    }
                }
            case .large:
                VStack(spacing: 10) {
                    record(playing).frame(width: 214, height: 214)
                    if let np {
                        VStack(spacing: 1) {
                            Text(np.title).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                            Text(np.artist).font(.system(size: 12)).foregroundStyle(Color.white.opacity(0.65)).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                        MediaControls(media: media, isPlaying: playing, size: 16)
                    } else {
                        Text("Şu an çalan yok").font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                        Spacer(minLength: 0)
                    }
                }
            }
        }
        .onAppear { if playing { since = Date() } }
        .onChange(of: playing) { _, now in
            if now {
                since = Date()
            } else if let since {
                banked += Date().timeIntervalSince(since)
                self.since = nil
            }
        }
    }

    private func record(_ playing: Bool) -> some View {
        TimelineView(.animation(minimumInterval: 1 / 24, paused: !playing)) { context in
            // 33⅓ turns a minute = 200° a second.
            let seconds = banked + (since.map { context.date.timeIntervalSince($0) } ?? 0)
            GeometryReader { geo in
                let side = min(geo.size.width, geo.size.height)
                ZStack {
                    VinylDisc(artwork: media.artwork, tint: media.accentColor, side: side * 0.9)
                        .rotationEffect(.degrees((seconds * 200).truncatingRemainder(dividingBy: 360)))
                        .overlay(
                            Circle().fill(AngularGradient(colors: [.clear, .white.opacity(0.10), .clear, .clear, .white.opacity(0.07), .clear],
                                                          center: .center))
                                .frame(width: side * 0.9, height: side * 0.9)
                                .allowsHitTesting(false))
                        .position(x: side * 0.47, y: side * 0.52)
                    Tonearm(on: playing, side: side)
                }
                .frame(width: side, height: side)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .contentShape(Circle())
        .onTapGesture {
            if media.nowPlaying == nil { media.openSourceApp() } else { media.togglePlayPause() }
        }
        .help(playing ? "Duraklat" : "Çal")
    }
}

private struct VinylDisc: View {
    let artwork: NSImage?
    let tint: Color
    let side: CGFloat

    var body: some View {
        ZStack {
            Circle().fill(RadialGradient(colors: [Color(white: 0.17), Color(white: 0.05)], center: .center, startRadius: 0, endRadius: side / 2))
            ForEach(0..<12, id: \.self) { i in
                Circle()
                    .stroke(Color.white.opacity(i % 3 == 0 ? 0.08 : 0.04), lineWidth: 0.6)
                    .frame(width: side * (0.96 - CGFloat(i) * 0.044), height: side * (0.96 - CGFloat(i) * 0.044))
            }
            Group {
                if let artwork {
                    Image(nsImage: artwork).resizable().aspectRatio(contentMode: .fill)
                } else {
                    ZStack {
                        Circle().fill(tint == .white ? Color(nsColor: .systemPink) : tint)
                        Image(systemName: "music.note").font(.system(size: side * 0.11, weight: .bold)).foregroundStyle(.white.opacity(0.85))
                    }
                }
            }
            .frame(width: side * 0.38, height: side * 0.38)
            .clipShape(Circle())
            Circle().fill(Color.black.opacity(0.85)).frame(width: side * 0.045, height: side * 0.045)
        }
        .frame(width: side, height: side)
        .shadow(color: .black.opacity(0.5), radius: 6, y: 3)
    }
}

private struct Tonearm: View {
    let on: Bool
    let side: CGFloat

    var body: some View {
        let length = side * 0.6
        ZStack(alignment: .top) {
            Capsule()
                .fill(LinearGradient(colors: [Color(white: 0.9), Color(white: 0.55)], startPoint: .leading, endPoint: .trailing))
                .frame(width: side * 0.03, height: length)
                .overlay(alignment: .bottom) {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(Color(white: 0.75))
                        .frame(width: side * 0.065, height: side * 0.1)
                        .offset(y: side * 0.03)
                }
                .rotationEffect(.degrees(on ? 17 : -9), anchor: .top)
                .animation(.easeInOut(duration: 0.6), value: on)
            Circle()
                .fill(RadialGradient(colors: [Color(white: 0.85), Color(white: 0.45)], center: .center, startRadius: 0, endRadius: side * 0.05))
                .frame(width: side * 0.1, height: side * 0.1)
                .offset(y: -side * 0.04)
        }
        .frame(width: side * 0.1, height: length, alignment: .top)
        .position(x: side * 0.9, y: side * 0.06 + length / 2)
        .allowsHitTesting(false)
    }
}

/// The words of the playing song, line by line in time (from LRCLIB, like the island's lyrics view).
struct LyricsWidget: View {
    let media: MediaController
    let lyrics: LyricsService
    let settings: AppSettings
    let size: WidgetSize
    let live: Bool

    private var visibleLines: Int { size == .large ? 9 : size == .wide ? 3 : 4 }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "quote.bubble.fill").font(.system(size: 10)).foregroundStyle(Color.pink)
                WidgetLabel(text: live ? (media.nowPlaying?.title ?? "Şarkı sözleri") : "Şarkı sözleri", color: .pink)
            }
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
        .onAppear(perform: load)
        .onChange(of: media.nowPlaying?.trackID) { _, _ in load() }
    }

    private func load() {
        guard live, settings.lyricsEnabled, let np = media.nowPlaying else { return }
        lyrics.load(for: np)
    }

    @ViewBuilder private var content: some View {
        if !live {
            message("Bir şarkı çalınca sözleri burada satır satır akar.")
        } else if !settings.lyricsEnabled {
            message("Şarkı sözleri Ayarlar › Şimdi Çalan'da kapalı.")
        } else if let np = media.nowPlaying {
            switch lyrics.state {
            case .idle, .loading:
                ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
            case .notFound:
                message("Bu şarkının sözleri bulunamadı.")
            case .plain(let text):
                ScrollView(.vertical, showsIndicators: false) {
                    Text(text).font(.system(size: 12, weight: .medium)).foregroundStyle(Color.white.opacity(0.85))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            case .synced(let lines):
                TimelineView(.periodic(from: .now, by: 0.25)) { context in
                    let current = LyricsService.index(in: lines, at: np.currentElapsed(at: context.date))
                    let lead = size == .large ? 2 : 0
                    let start = max(0, min((current ?? -1) - lead, lines.count - visibleLines))
                    let shown = Array(lines.enumerated()).dropFirst(start).prefix(visibleLines)
                    VStack(alignment: .leading, spacing: size == .large ? 7 : 5) {
                        ForEach(Array(shown), id: \.offset) { index, line in
                            Text(line.text.isEmpty ? "♪" : line.text)
                                .font(.system(size: index == current ? (size == .small ? 14 : 15) : 12.5, weight: index == current ? .bold : .medium))
                                .foregroundStyle(Color.white.opacity(index == current ? 1 : (current.map { index < $0 } ?? false) ? 0.3 : 0.5))
                                .lineLimit(2)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 0)
                    }
                    .animation(.easeInOut(duration: 0.3), value: current)
                }
            }
        } else {
            message("Bir şarkı çal; sözleri burada akar.")
        }
    }

    private func message(_ text: String) -> some View {
        Text(text).font(.system(size: 12, weight: .medium)).foregroundStyle(Color.notchSecondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

// MARK: - Sky

/// Sunrise and sunset from the date and place (the standard sunrise equation, a minute or so off).
enum SolarTimes {
    struct Day {
        var rise: Date?
        var set: Date?
        /// The sun never sets (true) or never rises (false) that day.
        var polar: Bool?
    }

    static func compute(date: Date, latitude: Double, longitude: Double) -> Day {
        let cal = Calendar.current
        guard let noon = cal.date(bySettingHour: 12, minute: 0, second: 0, of: date) else { return Day() }
        let jd = noon.timeIntervalSince1970 / 86400 + 2440587.5
        let n = (jd - 2451545.0 + 0.0008).rounded()
        let jStar = n - longitude / 360
        let m = (357.5291 + 0.98560028 * jStar).truncatingRemainder(dividingBy: 360)
        let mr = m * .pi / 180
        let c = 1.9148 * sin(mr) + 0.02 * sin(2 * mr) + 0.0003 * sin(3 * mr)
        let lambda = (m + c + 180 + 102.9372).truncatingRemainder(dividingBy: 360) * .pi / 180
        let transit = 2451545.0 + jStar + 0.0053 * sin(mr) - 0.0069 * sin(2 * lambda)
        let delta = asin(sin(lambda) * sin(23.4397 * .pi / 180))
        let phi = latitude * .pi / 180
        let cosOmega = (sin(-0.833 * .pi / 180) - sin(phi) * sin(delta)) / (cos(phi) * cos(delta))
        if cosOmega < -1 { return Day(polar: true) }
        if cosOmega > 1 { return Day(polar: false) }
        let omega = acos(cosOmega) * 180 / .pi
        func toDate(_ j: Double) -> Date { Date(timeIntervalSince1970: (j - 2440587.5) * 86400) }
        return Day(rise: toDate(transit - omega / 360), set: toDate(transit + omega / 360))
    }
}

private func span(_ seconds: TimeInterval) -> String {
    let minutes = max(0, Int(seconds / 60))
    return minutes >= 60 ? "\(minutes / 60) sa \(minutes % 60) dk" : "\(minutes) dk"
}

struct SunWidget: View {
    let settings: AppSettings
    let wide: Bool
    let choosePlace: () -> Void

    var body: some View {
        if settings.weatherCity.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: "sunrise.fill").symbolRenderingMode(.multicolor).font(.system(size: 28))
                Button("Şehir seç", action: choosePlace)
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(Capsule().fill(Color.white.opacity(0.12)))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            TimelineView(.everyMinute) { context in
                let now = context.date
                let today = SolarTimes.compute(date: now, latitude: settings.weatherLatitude, longitude: settings.weatherLongitude)
                if let rise = today.rise, let set = today.set {
                    let progress = (now.timeIntervalSince(rise) / set.timeIntervalSince(rise))
                    let hm = widgetFormatter("HH:mm")
                    if wide {
                        HStack(spacing: 16) {
                            VStack(alignment: .leading, spacing: 4) {
                                WidgetLabel(text: settings.weatherCity, color: .yellow)
                                SunArc(progress: progress).frame(height: 70)
                                HStack {
                                    Text(hm.string(from: rise))
                                    Spacer()
                                    Text(hm.string(from: set))
                                }
                                .font(.system(size: 10.5, weight: .semibold, design: .rounded)).foregroundStyle(Color.notchSecondary)
                            }
                            .frame(width: 130)
                            VStack(alignment: .leading, spacing: 7) {
                                row("sunrise.fill", "Gün doğumu", hm.string(from: rise))
                                row("sunset.fill", "Gün batımı", hm.string(from: set))
                                row("sun.max.fill", "Gün uzunluğu", span(set.timeIntervalSince(rise)))
                                Text(nextEvent(now: now, rise: rise, set: set))
                                    .font(.system(size: 10.5)).foregroundStyle(Color.notchSecondary)
                            }
                        }
                    } else {
                        VStack(alignment: .leading, spacing: 4) {
                            WidgetLabel(text: settings.weatherCity, color: .yellow)
                            SunArc(progress: progress).frame(height: 54)
                            Spacer(minLength: 0)
                            HStack(alignment: .bottom) {
                                VStack(alignment: .leading, spacing: 0) {
                                    Image(systemName: "sunrise.fill").symbolRenderingMode(.multicolor).font(.system(size: 12))
                                    Text(hm.string(from: rise)).font(.system(size: 15, weight: .semibold, design: .rounded)).foregroundStyle(.white)
                                }
                                Spacer()
                                VStack(alignment: .trailing, spacing: 0) {
                                    Image(systemName: "sunset.fill").symbolRenderingMode(.multicolor).font(.system(size: 12))
                                    Text(hm.string(from: set)).font(.system(size: 15, weight: .semibold, design: .rounded)).foregroundStyle(.white)
                                }
                            }
                            Text(nextEvent(now: now, rise: rise, set: set)).font(.system(size: 9.5)).foregroundStyle(Color.notchSecondary).lineLimit(1)
                        }
                    }
                } else {
                    VStack(spacing: 6) {
                        Image(systemName: today.polar == true ? "sun.max.fill" : "moon.fill").symbolRenderingMode(.multicolor).font(.system(size: 26))
                        Text(today.polar == true ? "Güneş bugün batmıyor" : "Güneş bugün doğmuyor")
                            .font(.system(size: 11.5, weight: .semibold)).foregroundStyle(.white)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
    }

    private func row(_ symbol: String, _ title: String, _ value: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol).symbolRenderingMode(.multicolor).font(.system(size: 12)).frame(width: 18)
            Text(title).font(.system(size: 11)).foregroundStyle(Color.notchSecondary)
            Spacer(minLength: 4)
            Text(value).font(.system(size: 12, weight: .semibold, design: .rounded)).foregroundStyle(.white)
        }
    }

    private func nextEvent(now: Date, rise: Date, set: Date) -> String {
        if now < rise { return "Doğuşa \(span(rise.timeIntervalSince(now)))" }
        if now < set { return "Batışa \(span(set.timeIntervalSince(now)))" }
        return "Güneş battı"
    }
}

private struct SunArc: View {
    let progress: Double

    var body: some View {
        Canvas { c, size in
            let inset: CGFloat = 7
            let rx = size.width / 2 - inset, ry = size.height - inset * 1.6
            let center = CGPoint(x: size.width / 2, y: size.height - inset * 0.6)
            func point(_ t: Double) -> CGPoint {
                let a = Double.pi * (1 - t)
                return CGPoint(x: center.x + rx * cos(a), y: center.y - ry * sin(a))
            }
            var arc = Path()
            arc.move(to: point(0))
            for i in 1...40 { arc.addLine(to: point(Double(i) / 40)) }
            c.stroke(arc, with: .color(.white.opacity(0.25)), style: StrokeStyle(lineWidth: 1.2, dash: [3, 3]))
            var horizon = Path()
            horizon.move(to: CGPoint(x: 0, y: center.y))
            horizon.addLine(to: CGPoint(x: size.width, y: center.y))
            c.stroke(horizon, with: .color(.white.opacity(0.2)), lineWidth: 1)
            let t = min(1, max(0, progress))
            if progress > 0 {
                var done = Path()
                done.move(to: point(0))
                for i in 1...40 where Double(i) / 40 <= t { done.addLine(to: point(Double(i) / 40)) }
                done.addLine(to: point(t))
                c.stroke(done, with: .color(.yellow.opacity(0.85)), lineWidth: 2)
            }
            let sun = point(t)
            let day = progress > 0 && progress < 1
            let r: CGFloat = day ? 6 : 4.5
            if day {
                c.fill(Path(ellipseIn: CGRect(x: sun.x - r * 2, y: sun.y - r * 2, width: r * 4, height: r * 4)), with: .color(.yellow.opacity(0.2)))
            }
            c.fill(Path(ellipseIn: CGRect(x: sun.x - r, y: sun.y - r, width: r * 2, height: r * 2)), with: .color(day ? .yellow : .white.opacity(0.4)))
        }
    }
}

/// The moon's age from a known new moon and the average month (good to a few hours).
struct MoonPhase {
    static let month = 29.530588853
    let age: Double

    init(date: Date) {
        let reference = Date(timeIntervalSince1970: 947_182_440) // 6 Jan 2000 18:14 UTC, a new moon
        let days = date.timeIntervalSince(reference) / 86400
        let a = days.truncatingRemainder(dividingBy: Self.month)
        age = a < 0 ? a + Self.month : a
    }

    var angle: Double { 2 * .pi * age / Self.month }
    var illumination: Double { (1 - cos(angle)) / 2 }
    var waxing: Bool { age < Self.month / 2 }

    var name: String {
        switch age {
        case ..<1.85: "Yeni Ay"
        case ..<5.54: "Büyüyen Hilal"
        case ..<9.23: "İlk Dördün"
        case ..<12.92: "Büyüyen Ay"
        case ..<16.61: "Dolunay"
        case ..<20.30: "Küçülen Ay"
        case ..<23.99: "Son Dördün"
        case ..<27.68: "Küçülen Hilal"
        default: "Yeni Ay"
        }
    }

    var daysToFull: Double {
        let half = Self.month / 2
        return age <= half ? half - age : Self.month - age + half
    }

    var daysToNew: Double { Self.month - age }
}

struct MoonWidget: View {
    let wide: Bool

    var body: some View {
        TimelineView(.everyMinute) { context in
            let phase = MoonPhase(date: context.date)
            if wide {
                HStack(spacing: 16) {
                    MoonDisc(phase: phase).frame(width: 112, height: 112)
                    VStack(alignment: .leading, spacing: 5) {
                        WidgetLabel(text: "Bu gece", color: .indigo)
                        Text(phase.name).font(.system(size: 17, weight: .semibold)).foregroundStyle(.white)
                        Text("%\(Int((phase.illumination * 100).rounded())) aydınlık").font(.system(size: 11.5)).foregroundStyle(Color.notchSecondary)
                        Spacer(minLength: 0)
                        Text(phase.daysToFull < 0.6 ? "Bu gece dolunay" : "Dolunaya \(Int(phase.daysToFull.rounded())) gün")
                            .font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.85))
                        Text("Yeni aya \(Int(phase.daysToNew.rounded())) gün").font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.85))
                    }
                    Spacer(minLength: 0)
                }
            } else {
                VStack(spacing: 6) {
                    MoonDisc(phase: phase).frame(width: 80, height: 80)
                    Text(phase.name).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                    Text("%\(Int((phase.illumination * 100).rounded())) aydınlık").font(.system(size: 10.5)).foregroundStyle(Color.notchSecondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }
}

struct MoonDisc: View {
    let phase: MoonPhase

    var body: some View {
        Canvas { c, size in
            let r = min(size.width, size.height) / 2 - 1
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let disc = Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2))
            c.fill(disc, with: .color(Color(white: 0.16)))
            // The lit part: between one limb and the terminator, an ellipse that sweeps across.
            let k = cos(phase.angle)
            let side: CGFloat = phase.waxing ? 1 : -1
            var lit = Path()
            let steps = 48
            for i in 0...steps {
                let t = Double.pi * Double(i) / Double(steps)
                let p = CGPoint(x: center.x + side * r * sin(t), y: center.y - r * cos(t))
                if i == 0 { lit.move(to: p) } else { lit.addLine(to: p) }
            }
            for i in stride(from: steps, through: 0, by: -1) {
                let t = Double.pi * Double(i) / Double(steps)
                lit.addLine(to: CGPoint(x: center.x + side * k * r * sin(t), y: center.y - r * cos(t)))
            }
            lit.closeSubpath()
            c.fill(lit, with: .radialGradient(Gradient(colors: [Color(red: 1, green: 0.98, blue: 0.9), Color(red: 0.86, green: 0.84, blue: 0.76)]),
                                              center: center, startRadius: 0, endRadius: r))
            // A few seas and craters, faint, over the whole face.
            for (x, y, s) in [(-0.3, -0.25, 0.28), (0.2, -0.35, 0.18), (0.25, 0.2, 0.32), (-0.35, 0.3, 0.16), (0.05, 0.05, 0.12), (-0.1, 0.55, 0.1)] {
                let rect = CGRect(x: center.x + r * x - r * s / 2, y: center.y + r * y - r * s / 2, width: r * s, height: r * s)
                c.fill(Path(ellipseIn: rect), with: .color(.black.opacity(0.09)))
            }
            c.stroke(disc, with: .color(.white.opacity(0.12)), lineWidth: 0.8)
        }
        .shadow(color: .white.opacity(phase.illumination * 0.25), radius: 10)
    }
}

// MARK: - Shortcuts

struct ShortcutsWidget: View {
    let app: AppModel
    let wide: Bool

    var body: some View {
        let toggles: [ShortcutToggle] = [
            ShortcutToggle(symbol: "cup.and.saucer.fill", title: "Uyanık", on: app.keepAwake.isActive, color: .orange) { app.keepAwake.toggle() },
            ShortcutToggle(symbol: "keyboard.fill", title: "Klavye kilidi", on: app.keyLock.isLocked, color: .red) { app.keyLock.toggle() },
            ShortcutToggle(symbol: "clock.fill", title: "Bekleme", on: app.standby.isShowing, color: .yellow) { app.standby.toggle() },
            ShortcutToggle(symbol: "square.grid.3x3.square", title: "Halı", on: app.settings.rugEnabled, color: .pink) { app.settings.rugEnabled.toggle() },
        ]
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: wide ? 4 : 2), spacing: 8) {
            ForEach(toggles) { $0 }
        }
        .frame(maxHeight: .infinity)
    }
}

private struct ShortcutToggle: View, Identifiable {
    let symbol: String
    let title: String
    let on: Bool
    let color: Color
    let action: () -> Void
    var id: String { title }

    var body: some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(on ? Color.black : Color.white)
                    .frame(width: 38, height: 38)
                    .background(Circle().fill(on ? color : Color.white.opacity(0.12)))
                Text(title).font(.system(size: 9.5, weight: .semibold)).foregroundStyle(.white.opacity(on ? 1 : 0.7)).lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableButtonStyle())
        .help(on ? "\(title): açık" : "\(title): kapalı")
    }
}

// MARK: - Stopwatch

struct StopwatchWidget: View {
    let item: WidgetItem
    let board: WidgetBoard

    var body: some View {
        let running = item.date != nil
        TimelineView(.animation(minimumInterval: 0.1, paused: !running)) { context in
            let total = item.value + (item.date.map { context.date.timeIntervalSince($0) } ?? 0)
            VStack(alignment: .leading, spacing: 6) {
                WidgetLabel(text: "Kronometre", color: .orange)
                Spacer(minLength: 0)
                Text(Self.format(total))
                    .font(.system(size: item.wide ? 44 : 30, weight: .medium, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                Spacer(minLength: 0)
                HStack(spacing: 8) {
                    pill(running ? "Durdur" : total > 0 ? "Sürdür" : "Başlat", color: running ? .red : .green) { toggle(total: total) }
                    pill("Sıfırla", color: .white) { reset() }
                        .opacity(total > 0 ? 1 : 0.4)
                        .disabled(total == 0)
                }
            }
        }
    }

    private func pill(_ title: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(color == .white ? Color.white : color)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 7)
                .background(Capsule().fill((color == .white ? Color.white : color).opacity(0.16)))
        }
        .buttonStyle(PressableButtonStyle())
    }

    private func toggle(total: Double) {
        var changed = item
        if let started = item.date {
            changed.value += Date().timeIntervalSince(started)
            changed.date = nil
        } else {
            changed.date = Date()
        }
        board.update(changed)
    }

    private func reset() {
        var changed = item
        changed.value = 0
        changed.date = nil
        board.update(changed)
    }

    static func format(_ seconds: Double) -> String {
        let tenths = Int((seconds * 10).rounded(.down))
        let s = tenths / 10, h = s / 3600, m = (s % 3600) / 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s % 60) : String(format: "%02d:%02d,%d", m, s % 60, tenths % 10)
    }
}

// MARK: - Proverb

struct ProverbWidget: View {
    let wide: Bool

    var body: some View {
        TimelineView(.everyMinute) { context in
            let day = Calendar.current.ordinality(of: .day, in: .era, for: context.date) ?? 0
            let text = Self.proverbs[day % Self.proverbs.count]
            VStack(alignment: .leading, spacing: 6) {
                WidgetLabel(text: "Günün sözü", color: .purple)
                Spacer(minLength: 0)
                Text("“\(text)”")
                    .font(.system(size: wide ? 18 : 14.5, weight: .semibold, design: .serif))
                    .foregroundStyle(.white)
                    .minimumScaleFactor(0.7)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Text("Atasözü").font(.system(size: 10)).foregroundStyle(Color.notchSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    static let proverbs = [
        "Damlaya damlaya göl olur.", "Bugünün işini yarına bırakma.", "Sakla samanı, gelir zamanı.", "Ağaç yaşken eğilir.",
        "Bir elin nesi var, iki elin sesi var.", "Dost kara günde belli olur.", "İşleyen demir ışıldar.",
        "Söz gümüşse sükût altındır.", "Tatlı dil yılanı deliğinden çıkarır.", "Üzüm üzüme baka baka kararır.",
        "Sabreden derviş muradına ermiş.", "Acele işe şeytan karışır.", "Dereyi görmeden paçaları sıvama.",
        "Emek olmadan yemek olmaz.", "Güneş balçıkla sıvanmaz.", "Hatasız kul olmaz.", "Mum dibine ışık vermez.",
        "Nerde birlik, orada dirlik.", "Öfkeyle kalkan zararla oturur.", "Rüzgâr eken fırtına biçer.",
        "Taşıma su ile değirmen dönmez.", "Yalancının mumu yatsıya kadar yanar.", "Ak akçe kara gün içindir.",
        "Komşu komşunun külüne muhtaçtır.", "Gülme komşuna, gelir başına.", "El elden üstündür.",
        "Keskin sirke küpüne zarar.", "Az veren candan, çok veren maldan.", "Yuvarlanan taş yosun tutmaz.",
        "Ayağını yorganına göre uzat.", "Bin bilsen de bir bilene danış.", "Kervan yolda düzülür.",
        "Akıl akıldan üstündür.", "Ne ekersen onu biçersin.", "Gönül ne kahve ister ne kahvehane, gönül sohbet ister kahve bahane.",
        "Bir kahvenin kırk yıl hatırı vardır.", "Eşek hoşaftan ne anlar.", "Her kuşun eti yenmez.", "İyilik eden iyilik bulur.",
        "Su testisi su yolunda kırılır.", "Yol sormakla bulunur.", "Kaz gelecek yerden tavuk esirgenmez.",
    ]
}
