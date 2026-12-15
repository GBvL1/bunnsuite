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
        guard let d = date(cal: cal) else { return nil }
        let today = cal.startOfDay(for: now)
        guard yearly else { return d >= today ? d : nil }
        let md = cal.dateComponents([.month, .day], from: d)
        // .nextTime: a 29 February birthday falls on 1 March in other years
        return cal.nextDate(after: today.addingTimeInterval(-1), matching: md, matchingPolicy: .nextTime)
    }

    func daysLeft(from now: Date = .now, cal: Calendar = .current) -> Int? {
        next(after: now, cal: cal).map { cal.dateComponents([.day], from: cal.startOfDay(for: now), to: $0).day ?? 0 }
    }
}
