import Foundation

/// What Bunntravel hands the desktop widget: the pinned stop or trip plus one more, already filtered.
/// Compiled into both the app and the widget. Same folder and rules as `WidgetFeed`.
public struct TravelFeed: Codable {
    public struct Row: Codable, Equatable {
        public var badge: String        // "4" or "4 · 17"
        public var symbol: String       // SF Symbol of the first ride
        public var title: String        // destination (stops); empty for trips
        public var when: Date           // best known departure
        public var end: Date?           // best known arrival (trips)
        public var delay: Int           // minutes
        public var cancelled: Bool
        public var platform: String?
        public init(badge: String, symbol: String, title: String, when: Date, end: Date? = nil, delay: Int, cancelled: Bool, platform: String? = nil) { self.badge = badge; self.symbol = symbol; self.title = title; self.when = when; self.end = end; self.delay = delay; self.cancelled = cancelled; self.platform = platform }
    }
    public struct Section: Codable, Equatable {
        public var title: String
        public var symbol: String
        public var rows: [Row]
        public init(title: String, symbol: String, rows: [Row]) { self.title = title; self.symbol = symbol; self.rows = rows }
    }
    public var updated: Date
    public var walkMin: Int
    public var sections: [Section]

    public static var file: URL { WidgetFeed.folder.appendingPathComponent("travel.json") }
    /// Small bunny pictures the app draws for the widget (it cannot draw them itself): sit, leap, sleep, droop.
    public static func bunnyURL(_ name: String) -> URL { WidgetFeed.folder.appendingPathComponent("travel-bunny-\(name).png") }

    public static func load() -> TravelFeed? {
        guard let d = try? Data(contentsOf: file) else { return nil }
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .secondsSince1970
        return try? dec.decode(TravelFeed.self, from: d)
    }

    /// "Now", "5 min", or the clock time past an hour. One place so the app and the widget agree.
    public static func countdown(_ when: Date, now: Date = Date()) -> String {
        let m = Int((when.timeIntervalSince(now) / 60).rounded(.down))
        return m < 1 ? "Now" : m < 60 ? "\(m) min" : when.formatted(date: .omitted, time: .shortened)
    }
    public init(updated: Date, walkMin: Int, sections: [Section]) { self.updated = updated; self.walkMin = walkMin; self.sections = sections }
}

extension TravelFeed {
    /// What the pinned section means right now: the next ride you can still catch, whether it is time to leave, and which
    /// bunny pose fits. One place, so the hero, the menu bar row and the widget never disagree.
    public struct Moment {
        public enum Pose { case sit, leap, sleep }
        public var row: Row?              // next departure that is not cancelled
        public var cancelled: Row?        // a cancelled one that would have left before it
        public var later: [Row]           // the two after `row`
        public var minutes: Int?          // until `row` leaves
        public var leaveIn: Int?          // minutes until you must walk out, `minutes` minus the walk
        public var go: Bool               // time to leave (or past it, but the ride has not gone)
        public var bad: Bool              // late by 5+ min, or one was cancelled: ears droop
        public var sleeping: Bool         // nothing within the hour
        public var text: String           // "7 min", "Now", "Nothing soon"
        public var pose: Pose { sleeping ? .sleep : go ? .leap : .sit }
        /// Which of the four widget pictures fits: ears droop only while sitting.
        public var bunnyName: String { pose == .sleep ? "sleep" : pose == .leap ? "leap" : bad ? "droop" : "sit" }

        public init(section: Section, now: Date = Date(), walkMin: Int) {
            let live = section.rows.filter { !$0.cancelled }
            let r = live.first
            let mins = r.map { Int($0.when.timeIntervalSince(now) / 60) }
            let leave = mins.map { $0 - walkMin }
            let c = section.rows.first { $0.cancelled && $0.when <= (r?.when ?? .distantFuture) }
            row = r; cancelled = c; later = Array(live.dropFirst().prefix(2))
            minutes = mins; leaveIn = leave
            go = r != nil && (leave ?? 1) <= 0 && (mins ?? -1) >= 0
            bad = c != nil || (r.map { $0.delay >= 5 } ?? false)
            sleeping = r == nil || (mins ?? 0) > 60
            text = r.map { TravelFeed.countdown($0.when, now: now) } ?? "Nothing soon"
        }
    }
}
