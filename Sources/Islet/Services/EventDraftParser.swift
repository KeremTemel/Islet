import Foundation

/// An event typed in one line, before it's saved.
struct EventDraft: Equatable {
    var title: String
    var start: Date
    var end: Date
    var isAllDay: Bool

    /// "Yarın 15:00–16:00", "Cuma, tüm gün" — for the preview under the field.
    var summary: String {
        let cal = Calendar.current
        let day: String
        if cal.isDateInToday(start) { day = "Bugün" }
        else if cal.isDateInTomorrow(start) { day = "Yarın" }
        else { day = EventDraftParser.dayFormatter.string(from: start) }
        if isAllDay { return "\(day), tüm gün" }
        return "\(day) \(EventDraftParser.timeFormatter.string(from: start))–\(EventDraftParser.timeFormatter.string(from: end))"
    }
}

/// Understands short Turkish phrases: "yarın 15:00 kahve", "cuma 9.30-11 sunum", "12 aralık doğum günü",
/// "haftaya salı saat 14 dişçi 30 dk". Without a time the event lasts all day; without a day it's on `day`.
enum EventDraftParser {
    private static let tr = Locale(identifier: "tr_TR")

    static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "tr_TR")
        f.dateFormat = "d MMMM EEEE"
        return f
    }()

    static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "tr_TR")
        f.dateFormat = "HH:mm"
        return f
    }()

    private static let weekdays: [(String, Int)] = [
        ("pazartesi", 2), ("salı", 3), ("sali", 3), ("çarşamba", 4), ("carsamba", 4), ("perşembe", 5), ("persembe", 5),
        ("cumartesi", 7), ("cuma", 6), ("pazar", 1),
    ]
    private static let months = ["ocak", "şubat", "mart", "nisan", "mayıs", "haziran", "temmuz", "ağustos", "eylül", "ekim", "kasım", "aralık"]

    static func parse(_ input: String, day: Date = Date(), now: Date = Date()) -> EventDraft? {
        var text = " " + input.lowercased(with: tr).trimmingCharacters(in: .whitespacesAndNewlines) + " "
        guard text.trimmingCharacters(in: .whitespaces).count >= 2 else { return nil }
        let cal = Calendar.current
        var date: Date?
        var weekdayChosen = false

        func take(_ pattern: String) -> [String]? {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: []),
                  let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
            let groups = (0..<match.numberOfRanges).map { i -> String in
                guard let r = Range(match.range(at: i), in: text) else { return "" }
                return String(text[r])
            }
            if let whole = Range(match.range, in: text) { text.replaceSubrange(whole, with: " ") }
            return groups
        }

        let today = cal.startOfDay(for: now)
        // Relative days.
        if take(#"\s(öbür gün|ertesi gün|yarından sonra)\s"#) != nil {
            date = cal.date(byAdding: .day, value: 2, to: today)
        } else if take(#"\syarın\s"#) != nil {
            date = cal.date(byAdding: .day, value: 1, to: today)
        } else if take(#"\sbugün\s"#) != nil {
            date = today
        }
        // "12 aralık", "3 ocak 2027".
        if date == nil, let g = take(#"\s(\d{1,2})\s(\#(months.joined(separator: "|")))(?:\s(\d{4}))?\s"#),
           let d = Int(g[1]), let m = months.firstIndex(of: g[2]) {
            var comps = cal.dateComponents([.year], from: now)
            comps.month = m + 1
            comps.day = d
            if let y = Int(g[3]) { comps.year = y }
            if var candidate = cal.date(from: comps) {
                if g[3].isEmpty, candidate < today { candidate = cal.date(byAdding: .year, value: 1, to: candidate) ?? candidate }
                date = candidate
            }
        }
        // "5/12", "05/12/2026", "5.12.2026" (a lone "9.30" is a time, not a date).
        if date == nil, let g = take(#"\s(\d{1,2})/(\d{1,2})(?:/(\d{2,4}))?\s"#) ?? take(#"\s(\d{1,2})\.(\d{1,2})\.(\d{2,4})\s"#),
           let d = Int(g[1]), let m = Int(g[2]), (1...12).contains(m), (1...31).contains(d) {
            var comps = cal.dateComponents([.year], from: now)
            comps.day = d
            comps.month = m
            if var y = Int(g[3]) { if y < 100 { y += 2000 }; comps.year = y }
            if var candidate = cal.date(from: comps) {
                if g[3].isEmpty, candidate < today { candidate = cal.date(byAdding: .year, value: 1, to: candidate) ?? candidate }
                date = candidate
            }
        }
        // Weekdays, "haftaya salı".
        if date == nil {
            for (name, weekday) in weekdays {
                guard let g = take(#"\s(haftaya\s)?\#(name)(?:\sgünü)?\s"#) else { continue }
                var candidate = today
                while cal.component(.weekday, from: candidate) != weekday {
                    candidate = cal.date(byAdding: .day, value: 1, to: candidate)!
                }
                if !g[1].isEmpty { candidate = cal.date(byAdding: .day, value: 7, to: candidate)! }
                date = candidate
                weekdayChosen = g[1].isEmpty
                break
            }
        }

        // Times: "15:00-16:30", "9.30", "saat 14", "14'te".
        var startTime: (Int, Int)?
        var endTime: (Int, Int)?
        if let g = take(#"\s(?:saat\s)?(\d{1,2})(?:[:.](\d{2}))?\s?[-–]\s?(\d{1,2})(?:[:.](\d{2}))?(?:[’']?(?:de|da|te|ta))?\s"#),
           let h1 = Int(g[1]), let h2 = Int(g[3]), h1 < 24, h2 < 24 {
            startTime = (h1, Int(g[2]) ?? 0)
            endTime = (h2, Int(g[4]) ?? 0)
        } else if let g = take(#"\s(?:saat\s)?(\d{1,2})[:.](\d{2})(?:[’']?(?:de|da|te|ta))?\s"#), let h = Int(g[1]), let m = Int(g[2]), h < 24, m < 60 {
            startTime = (h, m)
        } else if let g = take(#"\ssaat\s(\d{1,2})(?:[’']?(?:de|da|te|ta))?\s"#), let h = Int(g[1]), h < 24 {
            startTime = (h, 0)
        } else if let g = take(#"\s(\d{1,2})[’']?(?:de|da|te|ta)\s"#), let h = Int(g[1]), h < 24 {
            startTime = (h, 0)
        }
        // Length: "30 dk", "2 saat", "1,5 saat".
        var duration: TimeInterval?
        if let g = take(#"\s(\d+(?:[.,]\d)?)\s?(dk|dakika|sa|saat)(?:\slık|\slik|lik|lık)?\s"#),
           let n = Double(g[1].replacingOccurrences(of: ",", with: ".")) {
            duration = g[2].hasPrefix("d") ? n * 60 : n * 3600
        }

        let base = date ?? cal.startOfDay(for: day)
        var title = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        // Put the user's own capitalisation back.
        if let range = input.range(of: title, options: [.caseInsensitive, .diacriticInsensitive]) { title = String(input[range]) }
        if title.isEmpty { title = "Yeni etkinlik" }
        title = title.prefix(1).uppercased(with: tr) + title.dropFirst()

        guard let (h, m) = startTime else {
            return EventDraft(title: title, start: base, end: cal.date(byAdding: .day, value: 1, to: base)!, isAllDay: true)
        }
        var start = cal.date(bySettingHour: h, minute: m, second: 0, of: base)!
        // "15:00 kahve" typed after three o'clock means tomorrow, when no day was given.
        if date == nil, cal.isDate(base, inSameDayAs: now), start < now.addingTimeInterval(-15 * 60) {
            start = cal.date(byAdding: .day, value: 1, to: start)!
        }
        // "cuma 9:30" said on a Friday afternoon means next Friday.
        if weekdayChosen, start < now.addingTimeInterval(-15 * 60) {
            start = cal.date(byAdding: .day, value: 7, to: start)!
        }
        var end = start.addingTimeInterval(duration ?? 3600)
        if let (h2, m2) = endTime {
            end = cal.date(bySettingHour: h2, minute: m2, second: 0, of: start)!
            if end <= start { end = cal.date(byAdding: .day, value: 1, to: end)! }
        }
        return EventDraft(title: title, start: start, end: end, isAllDay: false)
    }
}
