import Foundation
import BunnSDK

/// Rain over the next ~2 hours in 5-15 minute steps.
/// MET Norway's radar nowcast where it covers the place, otherwise Open-Meteo's 15-minute precipitation.
struct Nowcast {
    struct Step { var time: Date; var rate: Double }   // rate in mm/h
    var steps: [Step]
    var source: String

    /// Light drizzle starts at 0.1 mm/h.
    static let wet = 0.1
    static let window: TimeInterval = 2 * 3600

    private func window(_ now: Date) -> [Step] {
        guard !steps.isEmpty else { return [] }
        // The step we are in is the last one at or before now.
        let i = steps.lastIndex { $0.time <= now } ?? 0
        return steps[i...].filter { $0.time <= now.addingTimeInterval(Nowcast.window) }
    }

    /// Rate per step for the sparkline, from now on.
    func upcoming(_ now: Date) -> [Step] { window(now) }

    var isEmpty: Bool { steps.isEmpty }

    func isRaining(_ now: Date) -> Bool { (window(now).first?.rate ?? 0) >= Nowcast.wet }

    /// When dry now: the first wet step in the window.
    func rainStart(_ now: Date) -> Date? {
        let w = window(now)
        guard let first = w.first, first.rate < Nowcast.wet else { return nil }
        return w.first { $0.rate >= Nowcast.wet }?.time
    }

    /// When raining now: the first dry step in the window.
    func rainStop(_ now: Date) -> Date? {
        let w = window(now)
        guard let first = w.first, first.rate >= Nowcast.wet else { return nil }
        return w.first { $0.rate < Nowcast.wet }?.time
    }

    /// "Rain starts in 12 min", "Rain stops in 25 min"; nil when it stays dry.
    func line(_ now: Date) -> String? {
        if isRaining(now) {
            guard let stop = rainStop(now) else { return "Rain for at least the next 2 hours" }
            let m = Int((stop.timeIntervalSince(now) / 60).rounded())
            return m <= 1 ? "Rain is about to stop" : "Rain stops in \(m) min"
        }
        guard let start = rainStart(now) else { return nil }
        let m = Int((start.timeIntervalSince(now) / 60).rounded())
        return m <= 1 ? "Rain any minute now" : "Rain starts in \(m) min"
    }

    /// `BUNN_NOWCAST=start|stop` fakes a rain series, for design checks.
    private static var fake: Nowcast? {
        guard let mode = ProcessInfo.processInfo.environment["BUNN_NOWCAST"] else { return nil }
        let rates: [Double] = mode == "stop" ? [1.2, 1.5, 0.8, 0.4, 0, 0, 0, 0, 0] : [0, 0, 0, 0.3, 0.9, 1.6, 1.2, 0.6, 0.2]
        let t0 = Date(timeIntervalSince1970: (Date().timeIntervalSince1970 / 300).rounded(.down) * 300)
        return Nowcast(steps: rates.enumerated().map { .init(time: t0.addingTimeInterval(Double($0.offset) * 600), rate: $0.element) }, source: "fake")
    }

    static func fetch(_ p: Place) async throws -> Nowcast {
        if let fake { return fake }
        if let met = try? await met(p) { return met }
        return try await openMeteo(p)
    }

    /// Nordic radar extrapolation. Outside radar coverage `radar_coverage` is not "ok" or the request is refused.
    private static func met(_ p: Place) async throws -> Nowcast {
        let url = URL(string: String(format: "https://api.met.no/weatherapi/nowcast/2.0/complete?lat=%.4f&lon=%.4f", p.lat, p.lon))!
        let j = try await HTTP.json(url)
        guard let props = j["properties"] as? [String: Any],
              (props["meta"] as? [String: Any])?["radar_coverage"] as? String == "ok",
              let series = props["timeseries"] as? [[String: Any]] else { throw ProviderError.notCovered }
        let steps: [Step] = series.compactMap { e in
            guard let t = (e["time"] as? String).flatMap(HTTP.iso.date(from:)),
                  let det = ((e["data"] as? [String: Any])?["instant"] as? [String: Any])?["details"] as? [String: Any],
                  let rate = det["precipitation_rate"] as? Double else { return nil }   // missing where radar quality is poor
            return Step(time: t, rate: rate)
        }
        guard steps.count >= 4 else { throw ProviderError.badData }
        return Nowcast(steps: steps, source: "MET Norway radar")
    }

    private static func openMeteo(_ p: Place) async throws -> Nowcast {
        var c = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        c.queryItems = [.init(name: "latitude", value: "\(p.lat)"), .init(name: "longitude", value: "\(p.lon)"),
                        .init(name: "minutely_15", value: "precipitation"), .init(name: "forecast_minutely_15", value: "12"),
                        .init(name: "timezone", value: "UTC")]
        let j = try await HTTP.json(c.url!)
        let f = DateFormatter(); f.timeZone = TimeZone(identifier: "UTC"); f.dateFormat = "yyyy-MM-dd'T'HH:mm"; f.locale = Locale(identifier: "en_US_POSIX")
        guard let m = j["minutely_15"] as? [String: Any], let times = m["time"] as? [String],
              let mm = m["precipitation"] as? [Any] else { throw ProviderError.badData }
        // The value is millimetres in 15 minutes; ×4 makes it mm/h like the radar feed.
        let steps: [Step] = zip(times, mm).compactMap { t, v in
            guard let d = f.date(from: t), let x = (v as? NSNumber)?.doubleValue else { return nil }
            return Step(time: d, rate: x * 4)
        }
        guard steps.count >= 4 else { throw ProviderError.badData }
        return Nowcast(steps: steps, source: "Open-Meteo")
    }
}
