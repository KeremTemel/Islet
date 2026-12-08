import AppKit
import EventKit
import Observation
import SwiftUI

struct CalendarEvent: Identifiable, Equatable {
    let id: String
    let title: String
    let start: Date
    let end: Date
    let isAllDay: Bool
    let color: Color
    let calendarName: String
    let meetingURL: URL?
    let location: String?

    var isOngoing: Bool { start <= Date() && end > Date() }
}

@MainActor
@Observable
final class CalendarService {
    private(set) var authorization: EKAuthorizationStatus = EKEventStore.authorizationStatus(for: .event)
    private(set) var todayEvents: [CalendarEvent] = []
    private(set) var tomorrowEvents: [CalendarEvent] = []
    /// Today (what's left of it) and the next 13 days.
    private(set) var upcoming: [CalendarEvent] = []
    /// Bumped whenever the calendar database changes, so month views reload their dots.
    private(set) var revision = 0
    @ObservationIgnored private var monthCache: [String: Set<Int>] = [:]

    @ObservationIgnored var onReminder: ((CalendarEvent, Int) -> Void)?
    @ObservationIgnored private let store = EKEventStore()
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var observer: NSObjectProtocol?
    @ObservationIgnored private var reminded: Set<String> = []
    @ObservationIgnored private let settings = AppSettings.shared

    var isAuthorized: Bool { authorization == .fullAccess }

    func start() {
        observer = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.monthCache = [:]
                self?.revision += 1
                self?.reload()
            }
        }
        timer = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.reload()
                self?.checkReminders()
            }
        }
        if settings.calendarEnabled && authorization == .notDetermined {
            requestAccess()
        } else {
            reload()
        }
    }

    func requestAccess() {
        store.requestFullAccessToEvents { [weak self] _, _ in
            Task { @MainActor in
                guard let self else { return }
                self.authorization = EKEventStore.authorizationStatus(for: .event)
                self.reload()
            }
        }
    }

    func reload() {
        let status = EKEventStore.authorizationStatus(for: .event)
        if status != authorization { authorization = status }
        guard settings.calendarEnabled, isAuthorized else {
            if !todayEvents.isEmpty { todayEvents = [] }
            if !tomorrowEvents.isEmpty { tomorrowEvents = [] }
            if !upcoming.isEmpty { upcoming = [] }
            return
        }
        let cal = Calendar.current
        let startOfToday = cal.startOfDay(for: Date())
        let startOfTomorrow = cal.date(byAdding: .day, value: 1, to: startOfToday)!
        let endOfTomorrow = cal.date(byAdding: .day, value: 2, to: startOfToday)!
        let endOfRange = cal.date(byAdding: .day, value: 14, to: startOfToday)!
        let predicate = store.predicateForEvents(withStart: startOfToday, end: endOfRange, calendars: nil)
        let now = Date()
        let events = store.events(matching: predicate)
            .filter { $0.endDate > now && (settings.showAllDayEvents || !$0.isAllDay) && $0.status != .canceled }
            .sorted { ($0.isAllDay ? 0 : 1, $0.startDate) < ($1.isAllDay ? 0 : 1, $1.startDate) }
            .map(Self.map)
        let newToday = events.filter { $0.start < startOfTomorrow }
        let newTomorrow = events.filter { $0.start >= startOfTomorrow && $0.start < endOfTomorrow }
        let newUpcoming = events.sorted { $0.start < $1.start }
        if newToday != todayEvents { todayEvents = newToday }
        if newTomorrow != tomorrowEvents { tomorrowEvents = newTomorrow }
        if newUpcoming != upcoming { upcoming = newUpcoming }
    }

    /// The next timed event that hasn't started yet, or the one going on now.
    var nextEvent: CalendarEvent? {
        upcoming.first { !$0.isAllDay && $0.end > Date() }
    }

    /// Every event on a day (all of today's too, including those already over), all-day ones first.
    func events(on day: Date) -> [CalendarEvent] {
        guard isAuthorized, settings.calendarEnabled else { return [] }
        let cal = Calendar.current
        let start = cal.startOfDay(for: day)
        let end = cal.date(byAdding: .day, value: 1, to: start)!
        return store.events(matching: store.predicateForEvents(withStart: start, end: end, calendars: nil))
            .filter { (settings.showAllDayEvents || !$0.isAllDay) && $0.status != .canceled }
            .sorted { ($0.isAllDay ? 0 : 1, $0.startDate) < ($1.isAllDay ? 0 : 1, $1.startDate) }
            .map(Self.map)
    }

    /// Days of the month (1…31) that have at least one event.
    func eventDays(inMonthOf date: Date) -> Set<Int> {
        guard isAuthorized, settings.calendarEnabled else { return [] }
        let cal = Calendar.current
        guard let interval = cal.dateInterval(of: .month, for: date) else { return [] }
        let key = "\(cal.component(.year, from: date))-\(cal.component(.month, from: date))"
        if let cached = monthCache[key] { return cached }
        var days = Set<Int>()
        for event in store.events(matching: store.predicateForEvents(withStart: interval.start, end: interval.end, calendars: nil))
        where event.status != .canceled && (settings.showAllDayEvents || !event.isAllDay) {
            // An event spanning several days marks each of them.
            var day = max(cal.startOfDay(for: event.startDate), interval.start)
            let last = min(event.endDate.addingTimeInterval(-1), interval.end.addingTimeInterval(-1))
            while day <= last {
                days.insert(cal.component(.day, from: day))
                day = cal.date(byAdding: .day, value: 1, to: day)!
            }
        }
        monthCache[key] = days
        return days
    }

    /// Adds an event to the default calendar; returns it for the confirmation line.
    @discardableResult
    func add(_ draft: EventDraft) throws -> CalendarEvent {
        let event = EKEvent(eventStore: store)
        event.title = draft.title
        event.startDate = draft.start
        event.endDate = draft.end
        event.isAllDay = draft.isAllDay
        guard let calendar = store.defaultCalendarForNewEvents else {
            throw NSError(domain: "Islet", code: 1, userInfo: [NSLocalizedDescriptionKey: "Varsayılan takvim yok"])
        }
        event.calendar = calendar
        try store.save(event, span: .thisEvent, commit: true)
        monthCache = [:]
        revision += 1
        reload()
        return Self.map(event)
    }

    func open(_ event: CalendarEvent) {
        if let url = URL(string: "ical://ekevent/\(event.id)") , NSWorkspace.shared.open(url) { return }
        if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.iCal") {
            NSWorkspace.shared.openApplication(at: app, configuration: .init())
        }
    }

    private func checkReminders() {
        let minutes = settings.eventReminderMinutes
        guard minutes > 0 else { return }
        let now = Date()
        for event in todayEvents where !event.isAllDay {
            let secondsUntil = event.start.timeIntervalSince(now)
            let key = "\(event.id)-\(event.start.timeIntervalSince1970)"
            guard secondsUntil > -60, secondsUntil <= Double(minutes * 60), !reminded.contains(key) else { continue }
            reminded.insert(key)
            onReminder?(event, max(0, Int((secondsUntil / 60).rounded(.up))))
        }
    }

    private static func map(_ e: EKEvent) -> CalendarEvent {
        CalendarEvent(
            id: e.eventIdentifier ?? UUID().uuidString,
            title: e.title ?? "Etkinlik",
            start: e.startDate,
            end: e.endDate,
            isAllDay: e.isAllDay,
            color: Color(cgColor: e.calendar?.cgColor ?? NSColor.systemBlue.cgColor),
            calendarName: e.calendar?.title ?? "",
            meetingURL: meetingURL(for: e),
            location: e.location)
    }

    private static let meetingPattern = try! NSRegularExpression(
        pattern: #"https?://[^\s<>"']*(zoom\.us/j|zoom\.us/my|meet\.google\.com|teams\.microsoft\.com|teams\.live\.com|webex\.com|facetime\.apple\.com|whereby\.com|meet\.jit\.si)[^\s<>"']*"#,
        options: [.caseInsensitive])

    static func meetingURL(for event: EKEvent) -> URL? {
        let text = [event.url?.absoluteString, event.location, event.notes].compactMap { $0 }.joined(separator: " ")
        let range = NSRange(text.startIndex..., in: text)
        guard let match = meetingPattern.firstMatch(in: text, range: range),
              let r = Range(match.range, in: text) else { return nil }
        return URL(string: String(text[r]))
    }
}
