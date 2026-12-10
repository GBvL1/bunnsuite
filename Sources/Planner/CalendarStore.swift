import SwiftUI
import EventKit
import CoreLocation
import WidgetKit

/// Forecast at an event's start.
struct EventWeather: Equatable {
    var symbol: String
    var temp: Double   // °C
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
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: begin()
        case .notDetermined: access = .unknown
        default: access = .denied
        }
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
    }

    func reload() {
        guard access == .granted else { return }
        let cal = Calendar.current, now = Date()
        let d0 = cal.startOfDay(for: day)
        dayEvents = events(d0, cal.date(byAdding: .day, value: 1, to: d0)!)
        upcoming = Planner.nextEvents(from: events(now, now.addingTimeInterval(7 * 86400)), now: now)
        writeFeed()
        enrich()
    }

    // MARK: EventKit

    private func events(_ from: Date, _ to: Date) -> [PlannerEvent] {
        if demo { return Self.demoEvents(from, to) }
        return ek.events(matching: ek.predicateForEvents(withStart: from, end: to, calendars: nil)).map { e in
            let c = e.calendar.flatMap { NSColor(cgColor: $0.cgColor)?.usingColorSpace(.sRGB) }
            let hex = c.map { Int($0.redComponent * 255) << 16 | Int($0.greenComponent * 255) << 8 | Int($0.blueComponent * 255) } ?? 0xC9A96B
            let g = e.structuredLocation?.geoLocation?.coordinate
            return PlannerEvent(id: "\(e.eventIdentifier ?? e.title ?? "")|\(Int(e.startDate.timeIntervalSince1970))",
                                title: e.title ?? "Untitled", start: e.startDate, end: e.endDate, allDay: e.isAllDay,
                                calendar: e.calendar?.title ?? "", hex: hex,
                                location: e.location ?? e.structuredLocation?.title,
                                coord: g.map { [$0.latitude, $0.longitude] })
        }
        .sorted { ($0.allDay ? 0 : 1, $0.start) < ($1.allDay ? 0 : 1, $1.start) }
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
        let evs = upcoming.map { e in
            EventFeed.Event(title: e.title, start: e.start, end: e.end, location: Planner.shortLocation(e.location), hex: e.hex,
                            symbol: weather[e.id]?.symbol, temp: weather[e.id]?.temp)
        }
        let feed = EventFeed(fahrenheit: Units.fahrenheit, updated: Date(), events: evs)
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .secondsSince1970
        guard !demo, let data = try? enc.encode(EventFeed(fahrenheit: feed.fahrenheit, updated: .distantPast, events: evs)), data != lastFeed else { return }
        lastFeed = data   // `updated` is left out of the comparison so an unchanged list does not reload the widget
        do {
            try FileManager.default.createDirectory(at: WidgetFeed.folder, withIntermediateDirectories: true)
            try enc.encode(feed).write(to: EventFeed.file, options: .atomic)
        } catch { return }
        WidgetCenter.shared.reloadTimelines(ofKind: "app.bunnweather.next")
    }

    // MARK: Preview data (BUNN_PLANNER_DEMO=1)

    private static func demoEvents(_ from: Date, _ to: Date) -> [PlannerEvent] {
        let cal = Calendar.current, d0 = cal.startOfDay(for: from)
        func at(_ h: Double) -> Date { d0.addingTimeInterval(h * 3600) }
        let all = [
            PlannerEvent(id: "a", title: "Midsommar Eve", start: d0, end: at(24), allDay: true, calendar: "Holidays", hex: 0xE7A9A0, location: nil),
            PlannerEvent(id: "b", title: "Standup", start: at(9), end: at(9.5), allDay: false, calendar: "Work", hex: 0x5B8DEF, location: nil),
            PlannerEvent(id: "c", title: "Lunch with Maja", start: at(12), end: at(13), allDay: false, calendar: "Home", hex: 0x7BC47F, location: "Cafe Pascal, Stockholm", coord: [59.34, 18.05]),
            PlannerEvent(id: "d", title: "Design review", start: at(15), end: at(16), allDay: false, calendar: "Work", hex: 0x5B8DEF, location: nil),
            PlannerEvent(id: "e", title: "Evening run", start: at(18.5), end: at(19.5), allDay: false, calendar: "Home", hex: 0x7BC47F, location: "Djurgarden", coord: [59.325, 18.11]),
        ]
        return all.filter { $0.start < to && $0.end > from }
    }
}
