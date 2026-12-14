import Foundation
import BunnSDK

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
    var notes: String? = nil
    var url: URL? = nil
    var attendees: [String] = []
    var calID: String = ""          // EventKit calendar identifier, for the hide-calendar setting
    var ekID: String? = nil         // EventKit event identifier, to open it in Calendar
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

extension Planner {
    /// Ids of timed events that overlap another timed event.
    static func overlapping(_ events: [PlannerEvent]) -> Set<String> {
        let t = events.filter { !$0.allDay }
        var out = Set<String>()
        for (i, a) in t.enumerated() { for b in t[(i + 1)...] where a.start < b.end && b.start < a.end { out.insert(a.id); out.insert(b.id) } }
        return out
    }

    /// When nothing is running and something is still to come: the start of the next timed event ("Free until 15:00").
    static func freeUntil(_ events: [PlannerEvent], now: Date) -> Date? {
        let t = events.filter { !$0.allDay && $0.end > now }.sorted { $0.start < $1.start }
        guard let f = t.first, f.start > now else { return nil }
        return f.start
    }

    /// Free stretches of at least `minutes` between `from` and `to` o'clock on the day of `day`, after `now`.
    static func gaps(_ events: [PlannerEvent], day: Date, now: Date, from: Int = 9, to: Int = 18, minutes: Int = 45) -> [(start: Date, end: Date)] {
        let cal = Calendar.current
        guard let open = cal.date(bySettingHour: from, minute: 0, second: 0, of: day), let close = cal.date(bySettingHour: to, minute: 0, second: 0, of: day) else { return [] }
        var cursor = max(open, now), out: [(Date, Date)] = []
        for e in events.filter({ !$0.allDay && $0.end > cursor && $0.start < close }).sorted(by: { $0.start < $1.start }) {
            if e.start.timeIntervalSince(cursor) >= Double(minutes) * 60 { out.append((cursor, e.start)) }
            cursor = max(cursor, e.end)
        }
        if close.timeIntervalSince(cursor) >= Double(minutes) * 60 { out.append((cursor, close)) }
        return out
    }

    /// A Zoom, Meet or Teams link in the event's url, location or notes.
    static func joinURL(_ e: PlannerEvent) -> URL? {
        let hosts = ["zoom.us", "meet.google.com", "teams.microsoft.com", "teams.live.com", "whereby.com", "webex.com"]
        func hit(_ s: String?) -> URL? {
            guard let s, let det = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return nil }
            return det.matches(in: s, range: NSRange(s.startIndex..., in: s)).compactMap(\.url).first { u in hosts.contains { u.host?.hasSuffix($0) == true } }
        }
        if let u = e.url, hosts.contains(where: { u.host?.hasSuffix($0) == true }) { return u }
        return hit(e.location) ?? hit(e.notes)
    }

    /// "Lunch Maja tomorrow at 3pm" -> title and start. Without a date it starts at the next full hour.
    static func parseQuick(_ text: String) -> (title: String, start: Date)? {
        var t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return nil }
        // "fri 12" means Friday at 12:00, not Friday the 12th (the date detector's reading), unless a month or am/pm follows.
        t = t.replacingOccurrences(of: #"(?i)\b((?:mon|tue|wed|thu|fri|sat|sun)[a-z]*)\s+(\d{1,2})\b(?!\s*(?::|am|pm|st|nd|rd|th|jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec))"#, with: "$1 at $2:00", options: .regularExpression)
        let nextHour = Calendar.current.date(bySetting: .minute, value: 0, of: Date().addingTimeInterval(3600)) ?? Date()
        guard let det = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue),
              let m = det.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)), let d = m.date, let r = Range(m.range, in: t) else { return (t, nextHour) }
        var words = t.replacingCharacters(in: r, with: "").split(separator: " ").map(String.init)
        while let l = words.last?.lowercased(), ["at", "on", "by", "from", "@"].contains(l) { words.removeLast() }
        let title = words.joined(separator: " ")
        return title.isEmpty ? nil : (title, d)
    }

    /// "3 events, first Standup 09:00." for the morning briefing; nil on an empty day.
    static func briefLine(_ events: [PlannerEvent]) -> String? {
        let t = events.filter { !$0.allDay }.sorted { $0.start < $1.start }
        guard let f = t.first else { return nil }
        return "\(t.count) event\(t.count == 1 ? "" : "s"), first \(f.title) \(f.start.formatted(date: .omitted, time: .shortened))."
    }

    /// Leave alerts: events with a place, `lead` minutes before the start, still in the future.
    static func leaveAlerts(_ events: [PlannerEvent], now: Date, lead: Int) -> [(id: String, title: String, place: String, fire: Date)] {
        events.compactMap { e in
            guard !e.allDay, let p = shortLocation(e.location) else { return nil }
            let fire = e.start.addingTimeInterval(-Double(lead) * 60)
            return fire > now.addingTimeInterval(5) ? (e.id, e.title, p, fire) : nil
        }
    }

    /// The bunny's outfit for the forecast at an event, from the SF symbol and temperature the store keeps.
    static func wear(symbol: String, temp: Double) -> [BunnyAccessory] {
        if symbol.contains("bolt") { return [.rainHat, .umbrella, .boots] }
        if symbol.contains("rain") || symbol.contains("drizzle") { return [.umbrella, .boots] }
        if symbol.contains("snow") { return [.scarf, .earmuffs, .mittens] }
        if symbol.contains("fog") { return [.scarf, .lantern] }
        return temp < 5 ? [.scarf] : temp >= 22 ? [.boater] : []
    }

    static func shareText(_ e: PlannerEvent) -> String {
        let when = e.allDay ? e.start.formatted(date: .abbreviated, time: .omitted) : "\(e.start.formatted(date: .abbreviated, time: .shortened)) – \(e.end.formatted(date: .omitted, time: .shortened))"
        return [e.title, when, shortLocation(e.location)].compactMap { $0 }.joined(separator: "\n")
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
        let a = ev("a", 0, 3600), b = ev("b", 1800, 5400), c = ev("c", 7200, 9000)
        SelfTest.check(Planner.overlapping([a, b, c]) == ["a", "b"], "planner overlaps")
        SelfTest.check(Planner.freeUntil([c], now: now) == c.start && Planner.freeUntil([a], now: now) == nil && Planner.freeUntil([], now: now) == nil, "planner free until")
        let day = Calendar.current.startOfDay(for: now), nine = day.addingTimeInterval(9 * 3600)
        let g = Planner.gaps([PlannerEvent(id: "x", title: "x", start: nine.addingTimeInterval(1800), end: nine.addingTimeInterval(7200), allDay: false, calendar: "", hex: 0, location: nil)], day: day, now: day)
        SelfTest.check(g.count == 1 && g[0].start == nine.addingTimeInterval(7200), "planner gaps skip short and busy stretches")
        let join = PlannerEvent(id: "j", title: "j", start: now, end: now, allDay: false, calendar: "", hex: 0, location: nil, notes: "Join https://us02web.zoom.us/j/123 now")
        SelfTest.check(Planner.joinURL(join)?.host == "us02web.zoom.us" && Planner.joinURL(a) == nil, "planner join link")
        let q = Planner.parseQuick("Lunch Maja tomorrow at 3pm")
        SelfTest.check(q?.title == "Lunch Maja" && (q?.start ?? .distantPast) > Date() && Planner.parseQuick("  ") == nil && Planner.parseQuick("Lunch Maja fri 12").map { Calendar.current.component(.hour, from: $0.start) == 12 && Calendar.current.component(.weekday, from: $0.start) == 6 && $0.title == "Lunch Maja" } == true && Planner.parseQuick("Dentist")?.title == "Dentist", "planner quick add parse")
        SelfTest.check(Planner.briefLine([a, c]) == "2 events, first a \(a.start.formatted(date: .omitted, time: .shortened))." && Planner.briefLine([]) == nil, "planner brief line")
        let placed = PlannerEvent(id: "p", title: "P", start: now.addingTimeInterval(3600), end: now.addingTimeInterval(7200), allDay: false, calendar: "", hex: 0, location: "Cafe X\nSt")
        SelfTest.check(Planner.leaveAlerts([placed, a], now: now, lead: 20).map(\.id) == ["p"] && Planner.leaveAlerts([placed], now: now, lead: 90).isEmpty, "planner leave alerts")
        SelfTest.check(Planner.wear(symbol: "cloud.rain.fill", temp: 10) == [.umbrella, .boots] && Planner.wear(symbol: "sun.max.fill", temp: 25) == [.boater] && Planner.wear(symbol: "cloud.fill", temp: 12).isEmpty, "planner event outfit")
        let feed = EventFeed(fahrenheit: false, updated: now, events: [
            .init(title: "A", start: now.addingTimeInterval(-900), end: now.addingTimeInterval(-60), hex: 0),
            .init(title: "B", start: now.addingTimeInterval(60), end: now.addingTimeInterval(900), hex: 0)])
        SelfTest.check(feed.nextLine(now: now)?.hasPrefix("B ") == true, "event feed next line skips ended")
    }
}
