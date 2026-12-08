import SwiftUI

private let trLocale = Locale(identifier: "tr_TR")

enum CalendarText {
    static let weekday: DateFormatter = make("EEEE")
    static let month: DateFormatter = make("MMMM")
    static let monthYear: DateFormatter = make("LLLL yyyy")
    static let dayTitle: DateFormatter = make("d MMMM EEEE")
    static let shortDay: DateFormatter = make("EEE")
    static let time: DateFormatter = make("HH:mm")

    static func make(_ format: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = trLocale
        f.dateFormat = format
        return f
    }

    /// One letter per weekday in the order the week starts (P S Ç P C C P).
    static var weekdayLetters: [String] {
        let f = DateFormatter()
        f.locale = trLocale
        let symbols = f.veryShortStandaloneWeekdaySymbols ?? ["P", "P", "S", "Ç", "P", "C", "C"]
        let first = Calendar.current.firstWeekday - 1
        return Array(symbols[first...] + symbols[..<first])
    }

    static func timeLine(_ event: CalendarEvent, now: Date) -> String {
        if event.isAllDay { return "Tüm gün" }
        if event.start <= now && event.end > now {
            let left = Int(event.end.timeIntervalSince(now) / 60)
            return left < 60 ? "Şimdi · \(max(1, left)) dk kaldı" : "Şimdi · \(time.string(from: event.end))'e kadar"
        }
        let minutes = Int(event.start.timeIntervalSince(now) / 60)
        if minutes >= 0 && minutes < 60 { return "\(max(1, minutes)) dk sonra" }
        if minutes >= 60 && minutes < 180 && Calendar.current.isDate(event.start, inSameDayAs: now) {
            return "\(minutes / 60) sa \(minutes % 60) dk sonra · \(time.string(from: event.start))"
        }
        return "\(time.string(from: event.start)) – \(time.string(from: event.end))"
    }
}

/// The home tab's calendar column: today, a week strip to look at other days, the next event with a
/// countdown, and a field to add one by typing ("yarın 15:00 kahve").
struct CalendarCard: View {
    let calendar: CalendarService
    var weather: WeatherService?
    var onEditing: (Bool) -> Void = { _ in }
    @State private var selected = Calendar.current.startOfDay(for: Date())
    @State private var adding = false

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            CalendarHeader(date: selected, canAdd: calendar.isAuthorized, adding: adding) { setAdding(!adding) }
            if !calendar.isAuthorized {
                CalendarAccessPrompt(calendar: calendar)
            } else {
                WeekStrip(calendar: calendar, selected: $selected)
                if adding {
                    QuickAddField(calendar: calendar, day: selected) { added in
                        if let added { selected = Calendar.current.startOfDay(for: added.start) }
                        setAdding(false)
                    }
                } else {
                    DayAgenda(calendar: calendar, day: selected, weather: weather)
                }
            }
            Spacer(minLength: 0)
        }
    }

    private func setAdding(_ on: Bool) {
        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { adding = on }
        onEditing(on)
    }
}

/// The calendar-only home layout: a month on the left, the chosen day on the right.
struct CalendarFullView: View {
    let calendar: CalendarService
    var weather: WeatherService?
    var onEditing: (Bool) -> Void = { _ in }
    @State private var selected = Calendar.current.startOfDay(for: Date())
    @State private var month = Date()
    @State private var adding = false

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            if calendar.isAuthorized {
                MonthGrid(calendar: calendar, month: $month, selected: $selected)
                    .frame(width: 236)
                Rectangle().fill(Color.white.opacity(0.08)).frame(width: 1).padding(.vertical, 4)
            }
            VStack(alignment: .leading, spacing: 7) {
                HStack(alignment: .firstTextBaseline) {
                    Text(dayTitle)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                    Spacer()
                    if calendar.isAuthorized {
                        IslandIconButton(symbol: adding ? "xmark" : "plus", size: 10, help: adding ? "Vazgeç" : "Etkinlik ekle") { setAdding(!adding) }
                    }
                }
                if !calendar.isAuthorized {
                    CalendarAccessPrompt(calendar: calendar)
                } else if adding {
                    QuickAddField(calendar: calendar, day: selected) { added in
                        if let added {
                            selected = Calendar.current.startOfDay(for: added.start)
                            month = added.start
                        }
                        setAdding(false)
                    }
                } else {
                    DayAgenda(calendar: calendar, day: selected, weather: weather)
                }
                Spacer(minLength: 0)
            }
        }
    }

    private var dayTitle: String {
        let cal = Calendar.current
        if cal.isDateInToday(selected) { return "Bugün · " + CalendarText.dayTitle.string(from: selected) }
        if cal.isDateInTomorrow(selected) { return "Yarın · " + CalendarText.dayTitle.string(from: selected) }
        return CalendarText.dayTitle.string(from: selected)
    }

    private func setAdding(_ on: Bool) {
        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { adding = on }
        onEditing(on)
    }
}

// MARK: - Pieces

private struct CalendarHeader: View {
    let date: Date
    let canAdd: Bool
    let adding: Bool
    let toggleAdd: () -> Void

    var body: some View {
        let today = Date()
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(CalendarText.weekday.string(from: today).uppercased(with: trLocale))
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(Color.isletRed)
            Text("\(Calendar.current.component(.day, from: today))")
                .font(.system(size: 22, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
            Text(CalendarText.month.string(from: today))
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Color.notchSecondary)
            Spacer()
            if canAdd {
                IslandIconButton(symbol: adding ? "xmark" : "plus", size: 10, help: adding ? "Vazgeç" : "Etkinlik ekle", action: toggleAdd)
                    .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4 }
            }
        }
    }
}

private struct CalendarAccessPrompt: View {
    let calendar: CalendarService

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Etkinliklerini görmek için takvim erişimi gerekli.")
                .font(.system(size: 12))
                .foregroundStyle(Color.notchSecondary)
                .fixedSize(horizontal: false, vertical: true)
            CapsuleButton(title: "Erişim ver", symbol: "calendar.badge.plus") { calendar.requestAccess() }
        }
    }
}

/// This week, one column a day: letter, number, a dot when something's on.
private struct WeekStrip: View {
    let calendar: CalendarService
    @Binding var selected: Date

    var body: some View {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let start = cal.dateInterval(of: .weekOfYear, for: today)?.start ?? today
        let days = (0..<7).compactMap { cal.date(byAdding: .day, value: $0, to: start) }
        let letters = CalendarText.weekdayLetters
        let _ = calendar.revision
        HStack(spacing: 0) {
            ForEach(Array(days.enumerated()), id: \.offset) { index, day in
                let isToday = cal.isDate(day, inSameDayAs: today)
                let isSelected = cal.isDate(day, inSameDayAs: selected)
                let busy = calendar.eventDays(inMonthOf: day).contains(cal.component(.day, from: day))
                Button {
                    withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) { selected = day }
                } label: {
                    VStack(spacing: 2) {
                        Text(letters[index])
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(Color.white.opacity(day < today ? 0.3 : 0.5))
                        Text("\(cal.component(.day, from: day))")
                            .font(.system(size: 12, weight: isToday || isSelected ? .bold : .medium, design: .rounded))
                            .foregroundStyle(isToday ? Color.white : Color.white.opacity(day < today ? 0.4 : 0.85))
                            .frame(width: 22, height: 22)
                            .background(Circle().fill(isToday ? Color.isletRed : Color.clear))
                            .overlay(Circle().strokeBorder(Color.white.opacity(isSelected && !isToday ? 0.7 : 0), lineWidth: 1.2))
                        Circle()
                            .fill(busy ? Color.white.opacity(0.6) : Color.clear)
                            .frame(width: 3.5, height: 3.5)
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// A month to pick a day from, with dots on busy days.
private struct MonthGrid: View {
    let calendar: CalendarService
    @Binding var month: Date
    @Binding var selected: Date

    var body: some View {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let interval = cal.dateInterval(of: .month, for: month)!
        let firstWeekday = cal.component(.weekday, from: interval.start)
        let leading = (firstWeekday - cal.firstWeekday + 7) % 7
        let count = cal.range(of: .day, in: .month, for: month)?.count ?? 30
        let rows = Int(ceil(Double(leading + count) / 7))
        let _ = calendar.revision
        let busy = calendar.eventDays(inMonthOf: month)
        VStack(spacing: 4) {
            HStack {
                Text(CalendarText.monthYear.string(from: month).capitalized(with: trLocale))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                Spacer()
                IslandIconButton(symbol: "chevron.left", size: 9, help: "Önceki ay") { shift(-1) }
                if !cal.isDate(month, equalTo: today, toGranularity: .month) {
                    Button("Bugün") {
                        month = today
                        selected = today
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Color.isletRed)
                }
                IslandIconButton(symbol: "chevron.right", size: 9, help: "Sonraki ay") { shift(1) }
            }
            HStack(spacing: 0) {
                ForEach(Array(CalendarText.weekdayLetters.enumerated()), id: \.offset) { _, letter in
                    Text(letter)
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.45))
                        .frame(maxWidth: .infinity)
                }
            }
            VStack(spacing: 1) {
                ForEach(0..<rows, id: \.self) { row in
                    HStack(spacing: 0) {
                        ForEach(0..<7, id: \.self) { column in
                            let number = row * 7 + column - leading + 1
                            if number >= 1 && number <= count {
                                let day = cal.date(byAdding: .day, value: number - 1, to: interval.start)!
                                dayCell(day, number: number, today: today, busy: busy.contains(number))
                            } else {
                                Color.clear.frame(maxWidth: .infinity, maxHeight: .infinity)
                            }
                        }
                    }
                }
            }
        }
        .gesture(DragGesture(minimumDistance: 30).onEnded { value in
            if abs(value.translation.width) > abs(value.translation.height) { shift(value.translation.width < 0 ? 1 : -1) }
        })
    }

    private func dayCell(_ day: Date, number: Int, today: Date, busy: Bool) -> some View {
        let cal = Calendar.current
        let isToday = cal.isDate(day, inSameDayAs: today)
        let isSelected = cal.isDate(day, inSameDayAs: selected)
        let weekend = cal.isDateInWeekend(day)
        return Button {
            selected = day
        } label: {
            VStack(spacing: 0) {
                Text("\(number)")
                    .font(.system(size: 11, weight: isToday || isSelected ? .bold : .regular, design: .rounded))
                    .foregroundStyle(isToday ? Color.white : Color.white.opacity(day < today ? 0.35 : (weekend ? 0.6 : 0.85)))
                    .frame(width: 19, height: 19)
                    .background(Circle().fill(isToday ? Color.isletRed : (isSelected ? Color.white.opacity(0.18) : .clear)))
                Circle().fill(busy ? Color.white.opacity(0.55) : .clear).frame(width: 3, height: 3)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func shift(_ months: Int) {
        withAnimation(.easeInOut(duration: 0.2)) {
            month = Calendar.current.date(byAdding: .month, value: months, to: month) ?? month
        }
    }
}

/// What's on a day. For today: the next event up front with a countdown, the rest below it.
private struct DayAgenda: View {
    let calendar: CalendarService
    let day: Date
    var weather: WeatherService?
    @State private var otherDay: [CalendarEvent] = []

    var body: some View {
        let isToday = Calendar.current.isDateInToday(day)
        TimelineView(.everyMinute) { context in
            let now = context.date
            let events = isToday ? calendar.todayEvents.filter { $0.end > now } : otherDay
            if events.isEmpty {
                EmptyDay(calendar: calendar, day: day, weather: weather, now: now)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 5) {
                        let next = isToday ? events.first(where: { !$0.isAllDay }) : nil
                        if let next {
                            NextUpCard(event: next, now: now) { calendar.open(next) }
                        }
                        ForEach(events.filter { $0.id != next?.id }) { event in
                            EventRow(event: event, time: CalendarText.timeLine(event, now: now), dimmed: !isToday && event.end < now) {
                                calendar.open(event)
                            }
                        }
                    }
                }
            }
        }
        .task(id: "\(day.timeIntervalSince1970)-\(calendar.revision)") {
            otherDay = Calendar.current.isDateInToday(day) ? [] : calendar.events(on: day)
        }
    }
}

private struct EmptyDay: View {
    let calendar: CalendarService
    let day: Date
    var weather: WeatherService?
    let now: Date

    var body: some View {
        let isToday = Calendar.current.isDateInToday(day)
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                if isToday, let current = weather?.current {
                    Image(systemName: WeatherService.symbol(current.code, isDay: current.isDay))
                        .symbolRenderingMode(.multicolor)
                        .font(.system(size: 17))
                    Text("\(Int(current.temperature.rounded()))\(weather?.unit ?? "°") · \(WeatherService.title(current.code))")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Color.notchSecondary)
                        .lineLimit(1)
                } else {
                    Image(systemName: isToday ? "sun.max.fill" : "calendar")
                        .font(.system(size: 17))
                        .foregroundStyle(isToday ? Color.isletOrange : Color.notchSecondary)
                }
            }
            Text(isToday ? (calendar.todayEvents.isEmpty ? "Günün boş" : "Bugün başka etkinlik yok") : "Bu gün boş")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
            if let next = calendar.upcoming.first(where: { $0.start > max(now, Calendar.current.startOfDay(for: day)) && !Calendar.current.isDate($0.start, inSameDayAs: day) }) {
                Button {
                    calendar.open(next)
                } label: {
                    HStack(spacing: 5) {
                        Circle().fill(next.color).frame(width: 6, height: 6)
                        Text("\(relativeDay(next.start)) \(next.isAllDay ? "" : CalendarText.time.string(from: next.start) + " ")· \(next.title)")
                            .lineLimit(1)
                    }
                    .font(.system(size: 11))
                    .foregroundStyle(Color.notchSecondary)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func relativeDay(_ date: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(date) { return "Bugün" }
        if cal.isDateInTomorrow(date) { return "Yarın" }
        return CalendarText.shortDay.string(from: date)
    }
}

/// The next (or current) event, a little larger, with how long until it starts or how much is left.
private struct NextUpCard: View {
    let event: CalendarEvent
    let now: Date
    let onOpen: () -> Void

    var body: some View {
        let ongoing = event.start <= now && event.end > now
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Circle().fill(event.color).frame(width: 7, height: 7)
                Text(event.title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Spacer(minLength: 2)
                if let url = event.meetingURL, event.start.timeIntervalSince(now) < 15 * 60 {
                    Button {
                        NSWorkspace.shared.open(url)
                    } label: {
                        Label("Katıl", systemImage: "video.fill")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(Color.isletGreen))
                    }
                    .buttonStyle(PressableButtonStyle())
                    .help("Toplantıya katıl")
                }
            }
            Text(CalendarText.timeLine(event, now: now) + (event.location.map { " · \($0)" } ?? ""))
                .font(.system(size: 11))
                .foregroundStyle(ongoing ? event.color : Color.notchSecondary)
                .lineLimit(1)
            if ongoing {
                GeometryReader { geo in
                    let progress = max(0, min(1, now.timeIntervalSince(event.start) / max(1, event.end.timeIntervalSince(event.start))))
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.12))
                        Capsule().fill(event.color).frame(width: geo.size.width * progress)
                    }
                }
                .frame(height: 3)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(event.color.opacity(0.16)))
        .contentShape(Rectangle())
        .onTapGesture(perform: onOpen)
    }
}

private struct EventRow: View {
    let event: CalendarEvent
    let time: String
    var dimmed = false
    var onOpen: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 2)
                .fill(event.color)
                .frame(width: 3.5)
            VStack(alignment: .leading, spacing: 1) {
                Text(event.title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(time)
                    .font(.system(size: 11))
                    .foregroundStyle(event.isOngoing ? event.color : Color.notchSecondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            if let url = event.meetingURL, event.start.timeIntervalSinceNow < 15 * 60, event.end > Date() {
                Button {
                    NSWorkspace.shared.open(url)
                } label: {
                    Image(systemName: "video.fill")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.black)
                        .padding(6)
                        .background(Circle().fill(Color.isletGreen))
                }
                .buttonStyle(PressableButtonStyle())
                .help("Toplantıya katıl")
            }
        }
        .frame(height: 30)
        .opacity(dimmed ? 0.45 : 1)
        .contentShape(Rectangle())
        .onTapGesture(perform: onOpen)
    }
}

/// One line to add an event: "yarın 15:00 kahve", "cuma 9.30-11 sunum", "12 aralık doğum günü".
private struct QuickAddField: View {
    let calendar: CalendarService
    let day: Date
    let done: (CalendarEvent?) -> Void
    @State private var text = ""
    @State private var message: String?
    @State private var saved: CalendarEvent?
    @FocusState private var focused: Bool

    var body: some View {
        let draft = EventDraftParser.parse(text, day: day)
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Image(systemName: "calendar.badge.plus")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.isletRed)
                TextField("Yarın 15:00 kahve", text: $text)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5))
                    .foregroundStyle(.white)
                    .focused($focused)
                    .onSubmit(save)
                    .onExitCommand { done(nil) }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.09)))

            if let saved {
                Label("Eklendi · \(EventDraft(title: saved.title, start: saved.start, end: saved.end, isAllDay: saved.isAllDay).summary)", systemImage: "checkmark.circle.fill")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Color.isletGreen)
                    .lineLimit(1)
            } else if let message {
                Text(message)
                    .font(.system(size: 11))
                    .foregroundStyle(Color.isletRed)
                    .lineLimit(2)
            } else if let draft {
                HStack(spacing: 5) {
                    Text(draft.title).fontWeight(.semibold).foregroundStyle(.white)
                    Text(draft.summary).foregroundStyle(Color.notchSecondary)
                }
                .font(.system(size: 11))
                .lineLimit(1)
            }
            Text("Gün ve saati yazman yeterli · ↩ ekle · esc vazgeç")
                .font(.system(size: 9.5))
                .foregroundStyle(Color.white.opacity(0.35))
        }
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { focused = true }
        }
    }

    private func save() {
        guard saved == nil, let draft = EventDraftParser.parse(text, day: day) else { return }
        do {
            let event = try calendar.add(draft)
            saved = event
            message = nil
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.3) { done(event) }
        } catch {
            message = "Eklenemedi: \(error.localizedDescription)"
        }
    }
}
