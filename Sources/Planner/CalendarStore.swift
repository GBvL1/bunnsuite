import SwiftUI
import EventKit
import CoreLocation
import WidgetKit
import BunnSDK

/// Forecast at an event's start.
struct EventWeather: Equatable {
    var symbol: String
    var temp: Double   // °C
}

struct PlannerReminder: Identifiable, Equatable {
    var id: String
    var title: String
    var due: Date?
}

/// Planner preferences, read straight from UserDefaults so Settings, the tab and the alerts agree.
enum PlannerSettings {
    static let hiddenKey = "plannerHidden"          // comma-separated calendar identifiers
    static let remindersKey = "plannerReminders"
    static let leaveKey = "plannerLeaveAlerts"
    static let leadKey = "plannerLeaveLead"         // minutes before the start, default 20
    static let peekKey = "plannerPeek"              // menu bar row, on by default
    static let sourceKey = "plannerSource"          // "apple" (default) or "google"; only one is read

    static var hidden: Set<String> {
        get { Set((UserDefaults.standard.string(forKey: hiddenKey) ?? "").split(separator: ",").map(String.init)) }
        set { UserDefaults.standard.set(newValue.sorted().joined(separator: ","), forKey: hiddenKey) }
    }
    static var lead: Int { UserDefaults.standard.object(forKey: leadKey) as? Int ?? 20 }
    static var peek: Bool { UserDefaults.standard.object(forKey: peekKey) as? Bool ?? true }
}

/// Reads every calendar macOS Calendar knows (iCloud, Google, ...) through EventKit. No polling: it reloads on
/// launch, on `EKEventStoreChanged` and when the day is changed.
@MainActor @Observable
final class CalendarStore {
    static let shared = CalendarStore()

    enum Access { case unknown, granted, denied }

    private(set) var access: Access = .unknown
    var day = Calendar.current.startOfDay(for: Date()) { didSet { reload() } }
    private(set) var dayEvents: [PlannerEvent] = []
    private(set) var week: [Date: [PlannerEvent]] = [:]          // start of day -> events, for the week around `day`
    private(set) var reminders: [PlannerReminder] = []
    var wantsAdd = false                                         // the menu bar's "+" asks the tab to open quick add
    private(set) var calendars: [(id: String, title: String, hex: Int)] = []
    private(set) var googleError: String?
    @ObservationIgnored private var todayAllDay: [String] = []
    @ObservationIgnored private var googleTask: Task<Void, Never>?
    @ObservationIgnored private var googleCache: [String: (at: Date, events: [PlannerEvent])] = [:]
    @ObservationIgnored private var googleCals: (at: Date, list: [GoogleCalendar.Cal])?
    @ObservationIgnored private var googleKnown: [PlannerEvent] = []
    private(set) var upcoming: [PlannerEvent] = []
    private(set) var weather: [String: EventWeather] = [:]

    @ObservationIgnored private let ek = EKEventStore()
    @ObservationIgnored private var observer: NSObjectProtocol?
    @ObservationIgnored private var debounce: Task<Void, Never>?
    @ObservationIgnored private var enrichTask: Task<Void, Never>?
    @ObservationIgnored private var coords: [String: [Double]] = [:]            // geocoded text; [] = not found
    @ObservationIgnored private var forecasts: [String: (f: Forecast, tz: TimeZone, at: Date)] = [:]
    @ObservationIgnored private var lastFeed: Data?
    @ObservationIgnored private let demo = ProcessInfo.processInfo.environment["BUNN_PLANNER_DEMO"] != nil

    /// Starts reading without ever prompting; the Planner tab asks, this only follows an earlier yes.
    func startIfAuthorized() {
        if demo { access = .granted; reload(); return }
        if UserDefaults.standard.string(forKey: PlannerSettings.sourceKey) == "google", GoogleCalendar.available {
            if GoogleCalendar.shared.signedIn { access = .granted; reload(); loadReminders() } else { access = .unknown }
            return
        }
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: begin()
        case .notDetermined: access = .unknown
        default: access = .denied
        }
    }

    /// Saves a one-off event in the default calendar. False when calendar access is not granted or saving fails.
    func addEvent(title: String, start: Date, minutes: Int, notes: String) -> Bool {
        guard access == .granted, let cal = ek.defaultCalendarForNewEvents else { return false }
        let e = EKEvent(eventStore: ek)
        e.title = title; e.startDate = start; e.endDate = start.addingTimeInterval(Double(minutes) * 60); e.notes = notes; e.calendar = cal
        return (try? ek.save(e, span: .thisEvent)) != nil
    }

    /// Saves a one-hour-style event in the active source (Google or the default Apple calendar).
    func add(title: String, start: Date, minutes: Int, notes: String) async -> Bool {
        guard useGoogle else { return addEvent(title: title, start: start, minutes: minutes, notes: notes) }
        do { try await GoogleCalendar.shared.insert(title: title, start: start, minutes: minutes, notes: notes) }
        catch { googleError = error.localizedDescription; return false }
        googleCache = [:]; reload()
        return true
    }

    func requestAccess() async {
        let ok = (try? await ek.requestFullAccessToEvents()) ?? false
        if ok { begin() } else { access = .denied }
    }

    private func begin() {
        access = .granted
        if observer == nil {
            observer = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: ek, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.debounce?.cancel()
                    self?.debounce = Task { try? await Task.sleep(for: .milliseconds(500)); if !Task.isCancelled { self?.reload() } }
                }
            }
        }
        reload()
        loadReminders()
    }

    func reload() {
        guard access == .granted else { return }
        if useGoogle { reloadGoogle(); return }
        let cal = Calendar.current, now = Date()
        let d0 = cal.startOfDay(for: day), w0 = cal.dateInterval(of: .weekOfYear, for: day)?.start ?? d0, t0 = cal.startOfDay(for: now)
        calendars = demo ? [] : ek.calendars(for: .event).map { c in (c.calendarIdentifier, c.title, Self.hex(c.cgColor)) }.sorted { $0.title < $1.title }
        apply(week: events(w0, cal.date(byAdding: .day, value: 7, to: w0)!), upcoming: events(now, now.addingTimeInterval(7 * 86400)),
              today: events(t0, cal.date(byAdding: .day, value: 1, to: t0)!))
    }

    /// Fills what the tab, the menu bar and the widget show, from whichever source was read.
    private func apply(week all: [PlannerEvent], upcoming up: [PlannerEvent], today: [PlannerEvent]) {
        let cal = Calendar.current, now = Date()
        let d0 = cal.startOfDay(for: day), w0 = cal.dateInterval(of: .weekOfYear, for: day)?.start ?? d0
        week = Dictionary(uniqueKeysWithValues: (0..<7).compactMap { cal.date(byAdding: .day, value: $0, to: w0) }.map { a in
            let b = cal.date(byAdding: .day, value: 1, to: a)!
            return (a, all.filter { $0.start < b && $0.end > a })
        })
        dayEvents = week[d0] ?? []
        upcoming = Planner.nextEvents(from: up, now: now, limit: 8)
        todayAllDay = today.filter(\.allDay).map(\.title)
        writeFeed()
        enrich()
        Nudge.reschedule()   // the morning briefing carries today's events
    }

    // MARK: Google source (optional, chosen in Settings; one source at a time)

    var useGoogle: Bool {
        !demo && GoogleCalendar.available && GoogleCalendar.shared.signedIn && UserDefaults.standard.string(forKey: PlannerSettings.sourceKey) == "google"
    }

    /// Signs in through the browser; true when Google is now connected.
    func connectGoogle() async -> Bool {
        do { try await GoogleCalendar.shared.signIn(); googleError = nil; return true }
        catch { googleError = error.localizedDescription; return false }
    }

    /// "apple" or "google": stores the choice and starts reading from it.
    func setSource(_ source: String) {
        UserDefaults.standard.set(source, forKey: PlannerSettings.sourceKey)
        googleTask?.cancel(); googleCache = [:]; googleCals = nil; googleKnown = []; googleError = nil
        calendars = []; week = [:]; dayEvents = []; upcoming = []
        access = .unknown
        startIfAuthorized()
    }

    /// The menu bar panel opened: Google has no push, so this is when it checks (five-minute cache).
    func refreshIfStale() { if useGoogle { reload() } }

    private func reloadGoogle() {
        googleTask?.cancel()
        googleTask = Task {
            let cal = Calendar.current, now = Date()
            let d0 = cal.startOfDay(for: day), w0 = cal.dateInterval(of: .weekOfYear, for: day)?.start ?? d0, t0 = cal.startOfDay(for: now)
            do {
                let cals = try await googleCalendars()
                if Task.isCancelled { return }
                calendars = cals.map { ($0.id, $0.title, $0.hex) }
                let shown = cals.filter { !PlannerSettings.hidden.contains($0.id) }
                let wk = try await googleEvents(w0, cal.date(byAdding: .day, value: 7, to: w0)!, shown)
                let up = try await googleEvents(t0, t0.addingTimeInterval(8 * 86400), shown)
                if Task.isCancelled { return }
                googleKnown = wk + up; googleError = nil
                apply(week: wk, upcoming: up.filter { $0.end > now }, today: up.filter { $0.start < t0.addingTimeInterval(86400) && $0.end > t0 })
            } catch {
                if Task.isCancelled { return }
                googleError = error.localizedDescription
                if !GoogleCalendar.shared.signedIn { access = .unknown }   // the token was revoked
            }
        }
    }

    private func googleCalendars() async throws -> [GoogleCalendar.Cal] {
        if let c = googleCals, Date().timeIntervalSince(c.at) < 600 { return c.list }
        let list = try await GoogleCalendar.shared.calendars()
        googleCals = (Date(), list)
        return list
    }

    private func googleEvents(_ from: Date, _ to: Date, _ cals: [GoogleCalendar.Cal]) async throws -> [PlannerEvent] {
        let key = "\(Int(from.timeIntervalSince1970))-\(Int(to.timeIntervalSince1970))-\(cals.map(\.id).joined(separator: ","))"
        if let c = googleCache[key], Date().timeIntervalSince(c.at) < 300 { return c.events }
        let evs = try await GoogleCalendar.shared.events(from, to, calendars: cals).sorted { ($0.allDay ? 0 : 1, $0.start) < ($1.allDay ? 0 : 1, $1.start) }
        googleCache[key] = (Date(), evs)
        googleCache = googleCache.filter { Date().timeIntervalSince($1.at) < 300 }
        return evs
    }

    // MARK: EventKit

    private func events(_ from: Date, _ to: Date) -> [PlannerEvent] {
        if demo { return Self.demoEvents(from, to).sorted { ($0.allDay ? 0 : 1, $0.start) < ($1.allDay ? 0 : 1, $1.start) } }
        let hidden = PlannerSettings.hidden
        let shown = hidden.isEmpty ? nil : ek.calendars(for: .event).filter { !hidden.contains($0.calendarIdentifier) }
        if shown?.isEmpty == true { return [] }
        return ek.events(matching: ek.predicateForEvents(withStart: from, end: to, calendars: shown)).map { e in
            let hex = e.calendar.map { Self.hex($0.cgColor) } ?? 0xC9A96B
            let g = e.structuredLocation?.geoLocation?.coordinate
            return PlannerEvent(id: "\(e.eventIdentifier ?? e.title ?? "")|\(Int(e.startDate.timeIntervalSince1970))",
                                title: e.title ?? "Untitled", start: e.startDate, end: e.endDate, allDay: e.isAllDay,
                                calendar: e.calendar?.title ?? "", hex: hex,
                                location: e.location ?? e.structuredLocation?.title,
                                coord: g.map { [$0.latitude, $0.longitude] },
                                notes: e.notes, url: e.url, attendees: (e.attendees ?? []).compactMap(\.name),
                                calID: e.calendar?.calendarIdentifier ?? "", ekID: e.eventIdentifier)
        }
        .sorted { ($0.allDay ? 0 : 1, $0.start) < ($1.allDay ? 0 : 1, $1.start) }
    }

    private static func hex(_ cg: CGColor) -> Int {
        guard let c = NSColor(cgColor: cg)?.usingColorSpace(.sRGB) else { return 0xC9A96B }
        return Int(c.redComponent * 255) << 16 | Int(c.greenComponent * 255) << 8 | Int(c.blueComponent * 255)
    }

    /// `bunnsuite://planner?day=<unix seconds>` (a widget row) jumps to that day.
    func open(url: URL) {
        guard let t = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "day" })?.value.flatMap(Double.init) else { return }
        day = Calendar.current.startOfDay(for: Date(timeIntervalSince1970: t))
    }

    /// Opens the event in Calendar; the plain app when the id is unknown.
    func openInCalendar(_ e: PlannerEvent) {
        if e.id.hasPrefix("g|") { if let u = e.ekID.flatMap(URL.init(string:)) { NSWorkspace.shared.open(u) }; return }
        if let id = e.ekID?.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed), let u = URL(string: "ical://ekevent/\(id)?method=show&options=more") {
            NSWorkspace.shared.open(u)
        } else if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.iCal") {
            NSWorkspace.shared.openApplication(at: app, configuration: .init())
        }
    }

    /// "3 events, first Standup 09:00." for the day a briefing lands on; nil without access or events.
    func briefingLine(on date: Date) -> String? {
        guard access == .granted else { return nil }
        let d0 = Calendar.current.startOfDay(for: date)
        if useGoogle { return Planner.briefLine(googleKnown.filter { $0.start < d0.addingTimeInterval(86400) && $0.end > d0 }) }
        return Planner.briefLine(events(d0, Calendar.current.date(byAdding: .day, value: 1, to: d0)!))
    }

    // MARK: Reminders (own permission, off unless switched on in Settings)

    var remindersAuthorized: Bool { EKEventStore.authorizationStatus(for: .reminder) == .fullAccess }

    func requestReminders() async -> Bool {
        let ok = (try? await ek.requestFullAccessToReminders()) ?? false
        loadReminders()
        return ok
    }

    func loadReminders() {
        guard UserDefaults.standard.bool(forKey: PlannerSettings.remindersKey), remindersAuthorized, !demo else { reminders = []; return }
        let end = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: Date()))
        ek.fetchReminders(matching: ek.predicateForIncompleteReminders(withDueDateStarting: nil, ending: end, calendars: nil)) { rs in
            let list = (rs ?? []).map { PlannerReminder(id: $0.calendarItemIdentifier, title: $0.title ?? "Reminder", due: $0.dueDateComponents.flatMap { Calendar.current.date(from: $0) }) }
                .sorted { ($0.due ?? .distantFuture) < ($1.due ?? .distantFuture) }
            Task { @MainActor in self.reminders = list }
        }
    }

    func complete(_ r: PlannerReminder) {
        guard let item = ek.calendarItem(withIdentifier: r.id) as? EKReminder else { return }
        item.isCompleted = true
        if (try? ek.save(item, commit: true)) != nil { reminders.removeAll { $0.id == r.id } }
    }

    // MARK: Weather at the event

    /// Geocodes (cached) and looks up the forecast for events that have a place, then refreshes the widget feed.
    private func enrich() {
        enrichTask?.cancel()
        let now = Date()
        var seen = Set<String>()
        let todo = (upcoming + dayEvents).filter { ($0.coord != nil || Planner.shortLocation($0.location) != nil) && $0.end > now && weather[$0.id] == nil && seen.insert($0.id).inserted }
        guard !todo.isEmpty else { return }
        enrichTask = Task {
            for e in todo {
                if Task.isCancelled { return }
                guard let c = await coordinate(e), let w = await forecast(at: c, e.start) else { continue }
                weather[e.id] = w
            }
            writeFeed()
        }
    }

    private func coordinate(_ e: PlannerEvent) async -> [Double]? {
        if let c = e.coord { return c }
        guard let text = e.location?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        if let c = coords[text] { return c.isEmpty ? nil : c }
        let loc = (try? await CLGeocoder().geocodeAddressString(text))?.first?.location?.coordinate
        coords[text] = loc.map { [$0.latitude, $0.longitude] } ?? []
        return coords[text]!.isEmpty ? nil : coords[text]
    }

    /// One Open-Meteo request per ~11 km square per hour, shared by all events there.
    private func forecast(at c: [Double], _ t: Date) async -> EventWeather? {
        let key = String(format: "%.1f,%.1f", c[0], c[1]), now = Date()
        var entry = forecasts[key]
        if entry == nil || now.timeIntervalSince(entry!.at) > 3600 {
            let p = Place(name: "", region: "", lat: c[0], lon: c[1])
            guard let r = try? await OpenMeteo.fetch(p), let f = Aggregator.combine(r.sources, statuses: []) else { return entry.flatMap { Self.pick($0.f, $0.tz, t) } }
            entry = (f, r.tz, now); forecasts[key] = entry
        }
        return Self.pick(entry!.f, entry!.tz, t)
    }

    private static func pick(_ f: Forecast, _ tz: TimeZone, _ t: Date) -> EventWeather? {
        guard let h = f.allHours.min(by: { abs($0.time.timeIntervalSince(t)) < abs($1.time.timeIntervalSince(t)) }),
              abs(h.time.timeIntervalSince(t)) <= 1800 else { return nil }
        return EventWeather(symbol: h.condition.symbol(isDay: isDaylight(t, f, tz)), temp: h.temp.mean)
    }

    // MARK: Widget feed

    private func writeFeed() {
        PlannerAlerts.plan(upcoming, weather: weather)
        let today = todayAllDay
        let evs = upcoming.map { e in
            EventFeed.Event(title: e.title, start: e.start, end: e.end, location: Planner.shortLocation(e.location), hex: e.hex,
                            symbol: weather[e.id]?.symbol, temp: weather[e.id]?.temp)
        }
        let feed = EventFeed(fahrenheit: Units.fahrenheit, updated: Date(), events: evs, allDay: today)
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .secondsSince1970
        guard !demo, let data = try? enc.encode(EventFeed(fahrenheit: feed.fahrenheit, updated: .distantPast, events: evs, allDay: today)), data != lastFeed else { return }
        lastFeed = data   // `updated` is left out of the comparison so an unchanged list does not reload the widget
        do {
            try FileManager.default.createDirectory(at: WidgetFeed.folder, withIntermediateDirectories: true)
            try enc.encode(feed).write(to: EventFeed.file, options: .atomic)
        } catch { return }
        WidgetCenter.shared.reloadTimelines(ofKind: "app.bunnweather.next")
    }

    // MARK: Preview data (BUNN_PLANNER_DEMO=1)

    private static func demoEvents(_ from: Date, _ to: Date) -> [PlannerEvent] {
        let cal = Calendar.current
        var out: [PlannerEvent] = [], d = cal.startOfDay(for: from)
        while d < to { out += demoDay(d, n: cal.component(.weekday, from: d)); d = cal.date(byAdding: .day, value: 1, to: d)! }
        return out.filter { $0.start < to && $0.end > from }
    }

    private static func demoDay(_ d0: Date, n: Int) -> [PlannerEvent] {
        func at(_ h: Double) -> Date { d0.addingTimeInterval(h * 3600) }
        let id = "\(Int(d0.timeIntervalSince1970))"
        let all = [
            PlannerEvent(id: "a"+id, title: "Midsommar Eve", start: d0, end: at(24), allDay: true, calendar: "Holidays", hex: 0xE7A9A0, location: nil),
            PlannerEvent(id: "b"+id, title: "Standup", start: at(9), end: at(9.5), allDay: false, calendar: "Work", hex: 0x5B8DEF, location: nil),
            PlannerEvent(id: "c"+id, title: "Lunch with Maja", start: at(12), end: at(13), allDay: false, calendar: "Home", hex: 0x7BC47F, location: "Cafe Pascal, Stockholm", coord: [59.34, 18.05]),
            PlannerEvent(id: "d"+id, title: "Design review", start: at(15), end: at(16), allDay: false, calendar: "Work", hex: 0x5B8DEF, location: nil),
            PlannerEvent(id: "e"+id, title: "Evening run", start: at(18.5), end: at(19.5), allDay: false, calendar: "Home", hex: 0x7BC47F, location: "Djurgarden", coord: [59.325, 18.11]),
            PlannerEvent(id: "f"+id, title: "Call with Alex", start: at(15.5), end: at(16.25), allDay: false, calendar: "Work", hex: 0x5B8DEF, location: nil, notes: "https://meet.google.com/abc-defg-hij"),
        ]
        return n % 2 == 0 ? all : Array(all.dropFirst(2))
    }
}
