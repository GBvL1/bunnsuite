import SwiftUI
@preconcurrency import UserNotifications
import WidgetKit
import BunnSDK

/// Bunncount: days until the things you look forward to, with a bunny who gets more excited as the day nears.
@MainActor final class CountModule: SuiteModule {
    let id = "count", title = "Bunncount", symbol = "hourglass"
    static let logo = Mascot(breed: "dutch", wear: ["partyHat"])
    var mascot: Mascot? { Self.logo }
    func root() -> AnyView { AnyView(CountRoot()) }
    /// A row in the menu bar pop-up only when something is a week away or less.
    func peekRow(_ palette: Palette) -> AnyView? {
        guard let n = CountModel.shared.upcoming.first, n.days <= 7 else { return nil }
        return AnyView(CountPeekRow(palette: palette, item: n.item, days: n.days))
    }
    func labelMark() -> AnyView? { nil }
    func settingsCard(_ palette: Palette) -> AnyView? { nil }
    func launch() async { CountModel.shared.start() }
    func menuOpened() {}
    func stop() { CountModel.shared.stop() }
    func dataChanged(_ keys: Set<String>) { CountModel.shared.reload() }
    func handle(url: URL) {}
    func runTests(_ check: (Bool, String) -> Void) { CountModel.runTests(check) }
}

@_cdecl("bunnModule")
public func bunnModule() -> UnsafeMutableRawPointer {
    MainActor.assumeIsolated { Unmanaged.passRetained(CountModule() as AnyObject).toOpaque() }
}

typealias CountItem = CountFeed.Item

/// The countdowns (synced), the widget file and the on-the-day notifications. Wakes only when the day changes.
@MainActor @Observable final class CountModel {
    static let shared = CountModel()
    static let key = "count.items"
    private(set) var items: [CountItem] = []
    /// Bumped at midnight, so views that count days redraw.
    private(set) var today = Date()
    var upcoming: [(item: CountItem, days: Int)] { _ = today; return CountFeed.upcoming(items) }
    var past: [CountItem] { items.filter { $0.next() == nil }.sorted { $0.day > $1.day } }

    @ObservationIgnored private let store = Bunn.defaults(for: "count")
    @ObservationIgnored private var dayWatch: NSObjectProtocol?
    // The bare .build binary has no bundle, and UNUserNotificationCenter crashes without one.
    private static var center: UNUserNotificationCenter? { Bundle.main.bundleIdentifier == nil ? nil : .current() }

    init() { items = Self.decode(store.data(forKey: Self.key)) }

    func start() {
        reload()
        guard dayWatch == nil else { return }
        dayWatch = NotificationCenter.default.addObserver(forName: .NSCalendarDayChanged, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { CountModel.shared.today = Date(); CountModel.shared.publish() }
        }
    }

    /// Removed in the store: no widget data, no notifications left behind.
    func stop() {
        if let w = dayWatch { NotificationCenter.default.removeObserver(w); dayWatch = nil }
        guard let center = Self.center else { return }
        center.getPendingNotificationRequests { reqs in
            center.removePendingNotificationRequests(withIdentifiers: reqs.map(\.identifier).filter { $0.hasPrefix("count.") })
        }
    }

    /// Synced from another Mac, or at launch.
    func reload() { items = Self.decode(store.data(forKey: Self.key)); publish() }

    func save(_ item: CountItem) {
        if items.isEmpty { Self.center?.requestAuthorization(options: [.alert, .sound]) { _, _ in } }
        if let i = items.firstIndex(where: { $0.id == item.id }) { items[i] = item } else { items.append(item) }
        persist()
    }

    func remove(_ id: String) { items.removeAll { $0.id == id }; persist() }

    private func persist() {
        store.set(try? JSONEncoder().encode(items), forKey: Self.key)
        publish()
    }

    /// Widget file, widget reload, and one notification at 9:00 on each day that is still ahead.
    private func publish() {
        CountFeed(items: items).write()
        WidgetCenter.shared.reloadTimelines(ofKind: "app.bunnsuite.count")
        guard let center = Self.center else { return }
        let ahead = CountFeed.upcoming(items)
        center.getPendingNotificationRequests { reqs in
            center.removePendingNotificationRequests(withIdentifiers: reqs.map(\.identifier).filter { $0.hasPrefix("count.") })
            for (item, _) in ahead.prefix(60) {   // macOS keeps 64 pending per app
                guard let day = item.next() else { continue }
                var when = Calendar.current.dateComponents([.year, .month, .day], from: day); when.hour = 9
                let c = UNMutableNotificationContent()
                c.title = "\(item.emoji) \(item.title)"
                c.body = "It's today! The bunny is hopping."
                c.sound = .default
                center.add(UNNotificationRequest(identifier: "count.\(item.id)", content: c, trigger: UNCalendarNotificationTrigger(dateMatching: when, repeats: false)))
            }
        }
    }

    private static func decode(_ d: Data?) -> [CountItem] { d.flatMap { try? JSONDecoder().decode([CountItem].self, from: $0) } ?? [] }

    /// Holidays offered as one-tap countdowns (fixed dates only).
    static let holidays: [(title: String, emoji: String, month: Int, day: Int)] = [
        ("Christmas Eve", "🎄", 12, 24), ("New Year's Eve", "🎆", 12, 31), ("Valentine's Day", "💌", 2, 14), ("Halloween", "🎃", 10, 31),
    ]
    static func holiday(_ h: (title: String, emoji: String, month: Int, day: Int)) -> CountItem {
        let y = Calendar.current.component(.year, from: Date())
        return CountItem(title: h.title, emoji: h.emoji, day: String(format: "%04d-%02d-%02d", y, h.month, h.day), yearly: true)
    }

    static func runTests(_ check: (Bool, String) -> Void) {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "Europe/Stockholm")!
        let now = cal.date(from: DateComponents(year: 2026, month: 12, day: 15, hour: 23, minute: 30))!
        let xmas = CountItem(title: "Xmas", emoji: "🎄", day: "2020-12-24", yearly: true)
        check(xmas.daysLeft(from: now, cal: cal) == 9, "count: yearly day later this year counts 9 days")
        let past = CountItem(title: "Bday", emoji: "🎂", day: "1990-03-01", yearly: true)
        check(past.daysLeft(from: now, cal: cal) == 76, "count: yearly day already passed rolls to next year")
        let today = CountItem(title: "Today", emoji: "✨", day: "2026-12-15", yearly: false)
        check(today.daysLeft(from: now, cal: cal) == 0, "count: today is 0 days, late in the evening too")
        let gone = CountItem(title: "Gone", emoji: "x", day: "2026-12-14", yearly: false)
        check(gone.daysLeft(from: now, cal: cal) == nil, "count: a passed one-off has no days left")
        let leap = CountItem(title: "Leap", emoji: "🐸", day: "2024-02-29", yearly: true)
        check(leap.next(after: now, cal: cal) != nil, "count: a 29 February birthday still comes round")
        let order = CountFeed.upcoming([past, gone, xmas, today], now: now, cal: cal).map(\.item.title)
        check(order == ["Today", "Xmas", "Bday"], "count: upcoming is soonest first without passed ones")
        check(CountItem.dayString(cal.date(from: DateComponents(year: 2027, month: 1, day: 5))!, cal: cal) == "2027-01-05", "count: day string round trip")
    }
}
