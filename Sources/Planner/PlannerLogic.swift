import Foundation

/// One calendar event, copied out of EventKit so the logic and the views stay plain values.
struct PlannerEvent: Identifiable, Equatable {
    var id: String
    var title: String
    var start: Date
    var end: Date
    var allDay: Bool
    var calendar: String
    var hex: Int                    // calendar colour 0xRRGGBB
    var location: String?
    var coord: [Double]? = nil      // [lat, lon] when the event carries one
}

enum Planner {
    /// Upcoming timed events: skips all-day events and ones that already ended; a running event counts.
    static func nextEvents(from events: [PlannerEvent], now: Date, limit: Int = 5) -> [PlannerEvent] {
        Array(events.filter { !$0.allDay && $0.end > now }.sorted { $0.start < $1.start }.prefix(limit))
    }

    /// First line of a location, which for Apple Calendar is the venue name.
    static func shortLocation(_ s: String?) -> String? {
        guard let l = s?.split(whereSeparator: \.isNewline).first.map({ $0.trimmingCharacters(in: .whitespaces) }), !l.isEmpty else { return nil }
        return l
    }
}

enum PlannerTests {
    static func run() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        func ev(_ id: String, _ s: Double, _ e: Double, allDay: Bool = false) -> PlannerEvent {
            PlannerEvent(id: id, title: id, start: now.addingTimeInterval(s), end: now.addingTimeInterval(e), allDay: allDay, calendar: "c", hex: 0, location: nil)
        }
        let all = [ev("later", 7200, 10800), ev("ended", -7200, -3600), ev("day", -3600, 80000, allDay: true),
                   ev("running", -600, 600), ev("soon", 600, 1200)]
        SelfTest.check(Planner.nextEvents(from: all, now: now).map(\.id) == ["running", "soon", "later"], "planner next events skip ended and all-day, sorted")
        SelfTest.check(Planner.nextEvents(from: all, now: now, limit: 1).count == 1, "planner next events limit")
        SelfTest.check(Planner.nextEvents(from: [], now: now).isEmpty, "planner no events")
        SelfTest.check(Planner.shortLocation("Cafe X\nMain St 1") == "Cafe X" && Planner.shortLocation("  ") == nil && Planner.shortLocation(nil) == nil, "planner short location")
        let feed = EventFeed(fahrenheit: false, updated: now, events: [
            .init(title: "A", start: now.addingTimeInterval(-900), end: now.addingTimeInterval(-60), hex: 0),
            .init(title: "B", start: now.addingTimeInterval(60), end: now.addingTimeInterval(900), hex: 0)])
        SelfTest.check(feed.nextLine(now: now)?.hasPrefix("B ") == true, "event feed next line skips ended")
    }
}
