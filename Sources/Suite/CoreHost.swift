import SwiftUI
import BunnSDK

/// What downloaded apps may ask of the core (see docs/sdk.md). Thin adapters over the stores; nothing else leaks out.
@MainActor final class CoreHost: SuiteHost {
    private let places: PlacesStore
    init(places: PlacesStore) { self.places = places }

    private var current: Place? { places.here ?? places.selected }

    var here: BunnPlace? { places.here.map(Self.bunn) }
    var currentPlace: BunnPlace? { current.map(Self.bunn) }
    private static func bunn(_ p: Place) -> BunnPlace { BunnPlace(id: p.id, name: p.name, lat: p.lat, lon: p.lon, timezone: p.timezone) }

    var walkWear: [BunnyAccessory] {
        Outfit.walk(current.flatMap { places.weather[$0.id] }.map { Outfit.of($0.forecast, tz: $0.timezone) })
    }

    // Bunnclock provides timers once it has loaded; before that (or without it) the request is dropped.
    func addTimer(_ seconds: TimeInterval, label: String) { Bunn.timers?.addTimer(seconds, label: label) }
    func partnerZoneChanged() { Bunn.timers?.refresh() }

    func isInstalled(_ id: String) -> Bool { ModuleRegistry.shared.module(id) != nil }
    func calendarChanged() { Nudge.reschedule() }

    var placeZones: [String] { Array(Set(places.places.compactMap(\.timezone))).sorted() }

    func dayWeather(on day: Date) -> BunnDayWeather? {
        guard let p = current, let f = places.weather[p.id]?.forecast,
              let d = f.daily.first(where: { Calendar.current.isDate($0.date, inSameDayAs: day) }) else { return nil }
        return BunnDayWeather(symbol: d.condition.symbol(isDay: true), high: d.high.mean, low: d.low.mean)
    }

    /// One Open-Meteo request per ~11 km square per hour, shared by every caller there.
    private var cache: [String: (f: Forecast, tz: TimeZone, at: Date)] = [:]

    func weather(lat: Double, lon: Double, at t: Date) async -> BunnWeatherPoint? {
        let key = String(format: "%.1f,%.1f", lat, lon), now = Date()
        var entry = cache[key]
        if entry == nil || now.timeIntervalSince(entry!.at) > 3600 {
            if let r = try? await OpenMeteo.fetch(Place(name: "", region: "", lat: lat, lon: lon)),
               let f = Aggregator.combine(r.sources, statuses: []) {
                entry = (f, r.tz, now); cache[key] = entry
            }
        }
        guard let e = entry,
              let h = e.f.allHours.min(by: { abs($0.time.timeIntervalSince(t)) < abs($1.time.timeIntervalSince(t)) }),
              abs(h.time.timeIntervalSince(t)) <= 1800 else { return nil }
        return BunnWeatherPoint(symbol: h.condition.symbol(isDay: isDaylight(t, e.f, e.tz)), temp: h.temp.mean)
    }
}
