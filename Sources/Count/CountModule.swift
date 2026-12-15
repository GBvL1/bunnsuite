import SwiftUI
@preconcurrency import UserNotifications
import WidgetKit
import Contacts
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
    var localKeys: Set<String> { [CountModel.contactsKey] }   // the Contacts switch is per Mac: the permission is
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
    /// The user's own countdowns (synced, editable).
    private(set) var own: [CountItem] = []
    /// Birthdays from Contacts and dated Bunntravel trips: rebuilt from their sources, never saved here.
    private(set) var contacts: [CountItem] = []
    private(set) var trips: [CountItem] = []
    var items: [CountItem] { own + contacts + trips }
    static func isLive(_ i: CountItem) -> Bool { i.id.hasPrefix("contact-") || i.id.hasPrefix("trip-") }
    static let contactsKey = "count.contacts"
    var contactsOn: Bool { store.bool(forKey: Self.contactsKey) }
    private(set) var contactsDenied = false
    /// Bumped at midnight, so views that count days redraw.
    private(set) var today = Date()
    var upcoming: [(item: CountItem, days: Int)] { _ = today; return CountFeed.upcoming(items) }
    var past: [CountItem] { items.filter { $0.next() == nil }.sorted { $0.day > $1.day } }

    @ObservationIgnored private let store = Bunn.defaults(for: "count")
    @ObservationIgnored private var dayWatch: NSObjectProtocol?
    @ObservationIgnored private var sourceWatches: [NSObjectProtocol] = []
    // The bare .build binary has no bundle, and UNUserNotificationCenter crashes without one.
    private static var center: UNUserNotificationCenter? { Bundle.main.bundleIdentifier == nil ? nil : .current() }

    init() { own = Self.decode(store.data(forKey: Self.key)) }

    func start() {
        reload()
        guard dayWatch == nil else { return }
        let nc = NotificationCenter.default
        sourceWatches = [
            nc.addObserver(forName: .CNContactStoreDidChange, object: nil, queue: .main) { _ in MainActor.assumeIsolated { CountModel.shared.loadContacts() } },
            nc.addObserver(forName: Notification.Name("app.bunnsuite.datedTrips"), object: nil, queue: .main) { _ in MainActor.assumeIsolated { CountModel.shared.loadTrips() } },
        ]
        dayWatch = NotificationCenter.default.addObserver(forName: .NSCalendarDayChanged, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { CountModel.shared.today = Date(); CountModel.shared.publish() }
        }
    }

    /// Removed in the store: no widget data, no notifications left behind.
    func stop() {
        if let w = dayWatch { NotificationCenter.default.removeObserver(w); dayWatch = nil }
        for w in sourceWatches { NotificationCenter.default.removeObserver(w) }
        sourceWatches = []
        guard let center = Self.center else { return }
        center.getPendingNotificationRequests { reqs in
            center.removePendingNotificationRequests(withIdentifiers: reqs.map(\.identifier).filter { $0.hasPrefix("count.") })
        }
    }

    /// Synced from another Mac, or at launch.
    func reload() { own = Self.decode(store.data(forKey: Self.key)); loadTrips(); loadContacts(); publish() }

    func save(_ item: CountItem) {
        if own.isEmpty { Self.center?.requestAuthorization(options: [.alert, .sound]) { _, _ in } }
        if let i = own.firstIndex(where: { $0.id == item.id }) { own[i] = item } else { own.append(item) }
        persist()
    }

    func remove(_ id: String) { own.removeAll { $0.id == id }; persist() }

    private func persist() {
        store.set(try? JSONEncoder().encode(own), forKey: Self.key)
        publish()
    }

    // MARK: Live sources

    /// The switch in the page. Turning it on asks for Contacts access once.
    func setContacts(_ on: Bool) {
        store.set(on, forKey: Self.contactsKey)
        guard on else { contacts = []; contactsDenied = false; publish(); return }
        CNContactStore().requestAccess(for: .contacts) { granted, _ in
            Task { @MainActor in CountModel.shared.contactsDenied = !granted; CountModel.shared.loadContacts() }
        }
    }

    /// Everyone with a birthday. Never prompts: without access (or with the switch off) the list is empty. A birthday without a year counts from 2000.
    func loadContacts() {
        guard contactsOn, CNContactStore.authorizationStatus(for: .contacts) == .authorized else {
            if !contacts.isEmpty { contacts = []; publish() }
            contactsDenied = contactsOn && CNContactStore.authorizationStatus(for: .contacts) != .notDetermined
            return
        }
        contactsDenied = false
        Task.detached(priority: .utility) {
            var found: [CountItem] = []
            let req = CNContactFetchRequest(keysToFetch: [CNContactGivenNameKey, CNContactFamilyNameKey, CNContactNicknameKey, CNContactBirthdayKey] as [CNKeyDescriptor])
            try? CNContactStore().enumerateContacts(with: req) { c, _ in
                guard let b = c.birthday, let m = b.month, let d = b.day else { return }
                let name = c.nickname.isEmpty ? [c.givenName, c.familyName].filter { !$0.isEmpty }.joined(separator: " ") : c.nickname
                guard !name.isEmpty else { return }
                found.append(CountItem(id: "contact-" + c.identifier, title: "\(name)'s birthday", emoji: "🎂", day: String(format: "%04d-%02d-%02d", b.year ?? 2000, m, d), yearly: true))
            }
            let list = found
            await MainActor.run { CountModel.shared.contacts = list; CountModel.shared.publish() }
        }
    }

    /// Bunntravel writes its trips that have a travel date to `dated-trips.json` (`[{id, title, day}]`) and posts "app.bunnsuite.datedTrips".
    private struct DatedTrip: Codable { var id: String; var title: String; var day: String }
    func loadTrips() {
        let file = WidgetFeed.folder.appendingPathComponent("dated-trips.json")
        let list = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode([DatedTrip].self, from: $0) } ?? []
        let new = list.map { CountItem(id: "trip-" + $0.id, title: $0.title, emoji: "🚆", day: $0.day, yearly: false) }
        if new != trips { trips = new; publish() }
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

    /// A one-tap holiday as a countdown of its own: new id, and the day set to its next date.
    static func holiday(_ h: CountItem) -> CountItem {
        var i = h; i.id = UUID().uuidString
        if let n = h.next() { i.day = CountItem.dayString(n) }
        return i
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
        func rule(_ r: String) -> String? { CountItem(title: r, emoji: "x", day: "2000-01-01", yearly: true, rule: r).next(after: now, cal: cal).map { CountItem.dayString($0, cal: cal) } }
        check(rule("easter") == "2027-03-28", "count: Easter 2027 is 28 March")
        check(rule("goodFriday") == "2027-03-26", "count: Good Friday 2027 is 26 March")
        check(rule("midsummerEve") == "2027-06-25", "count: Midsummer Eve 2027 is 25 June")
        check(rule("mothersDay") == "2027-05-30", "count: Mother's Day 2027 is 30 May")
        check(rule("fathersDay") == "2027-11-14", "count: Father's Day 2027 is 14 November")
        func ruleDay(_ r: String, _ y: Int) -> String? { CountFeed.ruleDate(r, year: y, cal: cal).map { CountItem.dayString($0, cal: cal) } }
        check(ruleDay("easter", 2026) == "2026-04-05" && ruleDay("easter", 2024) == "2024-03-31", "count: Easter 2026 and 2024")
        check(ruleDay("midsummerEve", 2026) == "2026-06-19" && ruleDay("mothersDay", 2026) == "2026-05-31" && ruleDay("fathersDay", 2026) == "2026-11-08", "count: 2026 edge dates (19 June, 31 May, 8 November)")
        check(CountFeed.holidays.allSatisfy { $0.next(after: now, cal: cal) != nil }, "count: every one-tap holiday has a next date")
        check(CountFeed.upcoming([xmas], now: now, cal: cal).first?.days == 9 && (try? JSONDecoder().decode(CountFeed.Item.self, from: Data(#"{"id":"1","title":"t","emoji":"x","day":"2026-12-24","yearly":false}"#.utf8))) != nil, "count: items saved before rules existed still decode")
    }
}
