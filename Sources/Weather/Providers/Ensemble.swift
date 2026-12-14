import Foundation
import BunnSDK

/// ECMWF's 50 ensemble runs for the next two days: how far apart the outcomes are.
/// Used for the shaded band on the temperature chart and "7 in 10 runs show rain".
struct Ensemble {
    struct Hour { var time: Date; var low: Double; var mid: Double; var high: Double; var rainShare: Double }   // low/high = 10th/90th percentile
    var hours: [Hour]
    var members: Int

    func hour(near t: Date) -> Hour? { hours.min { abs($0.time.timeIntervalSince(t)) < abs($1.time.timeIntervalSince(t)) } }

    /// Linear interpolation on a sorted array.
    static func percentile(_ sorted: [Double], _ q: Double) -> Double {
        guard sorted.count > 1 else { return sorted.first ?? 0 }
        let pos = q * Double(sorted.count - 1), i = Int(pos.rounded(.down))
        return sorted[i] + (sorted[min(i + 1, sorted.count - 1)] - sorted[i]) * (pos - Double(i))
    }

    static func parse(_ j: [String: Any]) -> Ensemble? {
        guard let h = j["hourly"] as? [String: Any], let times = h["time"] as? [String] else { return nil }
        let f = DateFormatter(); f.timeZone = TimeZone(identifier: "UTC"); f.dateFormat = "yyyy-MM-dd'T'HH:mm"; f.locale = Locale(identifier: "en_US_POSIX")
        // "temperature_2m" is the control run, "temperature_2m_member01…" the perturbed ones.
        func series(_ prefix: String) -> [[Double?]] {
            h.keys.filter { $0 == prefix || $0.hasPrefix(prefix + "_member") }
                .compactMap { (h[$0] as? [Any])?.map { ($0 as? NSNumber)?.doubleValue } }
        }
        let temps = series("temperature_2m"), rain = series("precipitation")
        guard temps.count >= 5 else { return nil }
        let hours: [Hour] = times.enumerated().compactMap { i, t in
            guard let d = f.date(from: t) else { return nil }
            let v = temps.compactMap { i < $0.count ? $0[i] : nil }.sorted()
            guard v.count >= 5 else { return nil }
            let r = rain.compactMap { i < $0.count ? $0[i] : nil }
            let share = r.isEmpty ? 0 : Double(r.filter { $0 >= 0.2 }.count) / Double(r.count)
            return Hour(time: d, low: percentile(v, 0.1), mid: percentile(v, 0.5), high: percentile(v, 0.9), rainShare: share)
        }
        return hours.isEmpty ? nil : Ensemble(hours: hours, members: temps.count)
    }

    private actor Cache {
        var items: [String: (Date, Ensemble)] = [:]
        func get(_ k: String) -> Ensemble? { items[k].flatMap { Date().timeIntervalSince($0.0) < 3600 ? $0.1 : nil } }
        func set(_ k: String, _ e: Ensemble) { items[k] = (Date(), e) }
    }
    private static let cache = Cache()

    /// The model only re-runs every six hours, so one request an hour per place is plenty.
    static func fetch(_ p: Place) async throws -> Ensemble {
        if let e = await cache.get(p.id) { return e }
        var c = URLComponents(string: "https://ensemble-api.open-meteo.com/v1/ensemble")!
        c.queryItems = [.init(name: "latitude", value: "\(p.lat)"), .init(name: "longitude", value: "\(p.lon)"),
                        .init(name: "models", value: "ecmwf_ifs025"), .init(name: "hourly", value: "temperature_2m,precipitation"),
                        .init(name: "forecast_days", value: "2"), .init(name: "timezone", value: "UTC")]
        guard let e = parse(try await HTTP.json(c.url!)) else { throw ProviderError.badData }
        await cache.set(p.id, e)
        return e
    }
}
