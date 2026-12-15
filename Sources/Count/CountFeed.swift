import Foundation
#if canImport(BunnSDK)
import BunnSDK   // the app gets WidgetFeed from the SDK; the widget compiles it in directly
#endif

/// Bunncount's countdowns, and the date maths both the app and the widget use. Compiled into both.
struct CountFeed: Codable, Equatable {
    struct Item: Codable, Equatable, Hashable, Identifiable {
        var id: String = UUID().uuidString
        var title: String
        var emoji: String
        var day: String        // "yyyy-MM-dd", a calendar day, not an instant, so it means the same in any time zone
        var yearly: Bool       // birthdays, holidays
        var rule: String? = nil   // a moving holiday: "easter", "goodFriday", "midsummerEve", "mothersDay", "fathersDay"; `day` is then only a fallback
    }
    var items: [Item]

    static var file: URL { WidgetFeed.folder.appendingPathComponent("count.json") }

    static func load() -> CountFeed? {
        guard let d = try? Data(contentsOf: file) else { return nil }
        return try? JSONDecoder().decode(CountFeed.self, from: d)
    }

    func write() {
        try? FileManager.default.createDirectory(at: WidgetFeed.folder, withIntermediateDirectories: true)
        if let d = try? JSONEncoder().encode(self) { try? d.write(to: Self.file, options: .atomic) }
    }

    /// One-tap holidays. Fixed ones carry a placeholder year (only month and day count); moving ones carry a `rule`. Dates are Swedish.
    static let holidays: [Item] = [
        Item(title: "Christmas Eve", emoji: "🎄", day: "2000-12-24", yearly: true),
        Item(title: "New Year's Eve", emoji: "🎆", day: "2000-12-31", yearly: true),
        Item(title: "Valentine's Day", emoji: "💌", day: "2000-02-14", yearly: true),
        Item(title: "Halloween", emoji: "🎃", day: "2000-10-31", yearly: true),
        Item(title: "Good Friday", emoji: "✝️", day: "2000-04-21", yearly: true, rule: "goodFriday"),
        Item(title: "Easter", emoji: "🐣", day: "2000-04-23", yearly: true, rule: "easter"),
        Item(title: "Midsummer Eve", emoji: "🌼", day: "2000-06-23", yearly: true, rule: "midsummerEve"),
        Item(title: "Mother's Day", emoji: "💐", day: "2000-05-28", yearly: true, rule: "mothersDay"),
        Item(title: "Father's Day", emoji: "👔", day: "2000-11-12", yearly: true, rule: "fathersDay"),
    ]

    /// The date of a moving holiday in `year`.
    static func ruleDate(_ rule: String, year: Int, cal: Calendar = .current) -> Date? {
        func d(_ m: Int, _ day: Int) -> Date? { cal.date(from: DateComponents(year: year, month: m, day: day)) }
        /// The first date from `start` (up to 7 days on) that falls on `weekday` (1 = Sunday).
        func onOrAfter(_ start: Date?, weekday: Int) -> Date? {
            guard let start else { return nil }
            return cal.date(byAdding: .day, value: (weekday - cal.component(.weekday, from: start) + 7) % 7, to: start)
        }
        func easter() -> Date? {   // anonymous Gregorian algorithm
            let a = year % 19, b = year / 100, c = year % 100, dd = b / 4, e = b % 4, f = (b + 8) / 25, g = (b - f + 1) / 3
            let h = (19 * a + b - dd - g + 15) % 30, i = c / 4, k = c % 4, l = (32 + 2 * e + 2 * i - h - k) % 7, m = (a + 11 * h + 22 * l) / 451
            let t = h + l - 7 * m + 114
            return d(t / 31, t % 31 + 1)
        }
        switch rule {
        case "easter": return easter()
        case "goodFriday": return easter().flatMap { cal.date(byAdding: .day, value: -2, to: $0) }
        case "midsummerEve": return onOrAfter(d(6, 19), weekday: 6)                       // the Friday from 19 to 25 June
        case "mothersDay": return onOrAfter(d(5, 25), weekday: 1)                         // the last Sunday of May
        case "fathersDay": return onOrAfter(d(11, 8), weekday: 1)                         // the second Sunday of November
        default: return nil
        }
    }

    /// Countdowns still ahead, soonest first, with their days left. Past one-offs are left out.
    static func upcoming(_ items: [Item], now: Date = .now, cal: Calendar = .current) -> [(item: Item, days: Int)] {
        items.compactMap { i in i.daysLeft(from: now, cal: cal).map { (i, $0) } }.sorted { ($0.days, $0.item.title) < ($1.days, $1.item.title) }
    }
}

extension CountFeed.Item {
    static func dayString(_ d: Date, cal: Calendar = .current) -> String {
        let c = cal.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year ?? 2000, c.month ?? 1, c.day ?? 1)
    }

    /// The stored day as midnight in `cal`'s time zone.
    func date(cal: Calendar = .current) -> Date? {
        let p = day.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return nil }
        return cal.date(from: DateComponents(year: p[0], month: p[1], day: p[2]))
    }

    /// The next day it happens, today included. nil for a one-off that has passed.
    func next(after now: Date = .now, cal: Calendar = .current) -> Date? {
        let today = cal.startOfDay(for: now)
        if let rule {
            let y = cal.component(.year, from: today)
            for year in [y, y + 1] { if let r = CountFeed.ruleDate(rule, year: year, cal: cal), r >= today { return r } }
            return nil
        }
        guard let d = date(cal: cal) else { return nil }
        guard yearly else { return d >= today ? d : nil }
        let md = cal.dateComponents([.month, .day], from: d)
        // .nextTime: a 29 February birthday falls on 1 March in other years
        return cal.nextDate(after: today.addingTimeInterval(-1), matching: md, matchingPolicy: .nextTime)
    }

    func daysLeft(from now: Date = .now, cal: Calendar = .current) -> Int? {
        next(after: now, cal: cal).map { cal.dateComponents([.day], from: cal.startOfDay(for: now), to: $0).day ?? 0 }
    }
}
