import Foundation
import BunnSDK

/// Waves and sea temperature from Open-Meteo's marine model, for places near the coast.
/// Not for navigation. The model answers with null for inland places, which means "no card".
struct Marine {
    var waveHeight: Double      // m, now
    var wavePeriod: Double?     // s, now
    var seaTemp: Double?        // °C, now
    var peakHeight: Double      // m, highest in the next 24 h
    var peakTime: Date
    var distanceKm: Double      // to the sea point the model answered with

    static let maxDistanceKm = 40.0

    static func parse(_ j: [String: Any], lat: Double, lon: Double, now: Date) -> Marine? {
        guard let h = j["hourly"] as? [String: Any], let times = h["time"] as? [String],
              let la = j["latitude"] as? Double, let lo = j["longitude"] as? Double else { return nil }
        let km = distanceKm(lat, lon, la, lo)
        guard km <= maxDistanceKm else { return nil }
        let f = DateFormatter(); f.timeZone = TimeZone(identifier: "UTC"); f.dateFormat = "yyyy-MM-dd'T'HH:mm"; f.locale = Locale(identifier: "en_US_POSIX")
        func nums(_ k: String) -> [Double?] { (h[k] as? [Any])?.map { ($0 as? NSNumber)?.doubleValue } ?? [] }
        let wave = nums("wave_height"), period = nums("wave_period"), sst = nums("sea_surface_temperature")
        let hours = times.enumerated().compactMap { i, t -> (Int, Date)? in f.date(from: t).map { (i, $0) } }
        guard let (i, _) = hours.min(by: { abs($0.1.timeIntervalSince(now)) < abs($1.1.timeIntervalSince(now)) }),
              i < wave.count, let now0 = wave[i] else { return nil }   // all-null array: inland
        let next = hours.filter { $0.1 >= now && $0.1 <= now.addingTimeInterval(24 * 3600) && $0.0 < wave.count && wave[$0.0] != nil }
        let peak = next.max { wave[$0.0]! < wave[$1.0]! }
        return Marine(waveHeight: now0, wavePeriod: i < period.count ? period[i] : nil, seaTemp: i < sst.count ? sst[i] : nil,
                      peakHeight: peak.flatMap { wave[$0.0] } ?? now0, peakTime: peak?.1 ?? now, distanceKm: km)
    }

    static func distanceKm(_ lat1: Double, _ lon1: Double, _ lat2: Double, _ lon2: Double) -> Double {
        let r = 6371.0, p = Double.pi / 180
        let a = pow(sin((lat2 - lat1) * p / 2), 2) + cos(lat1 * p) * cos(lat2 * p) * pow(sin((lon2 - lon1) * p / 2), 2)
        return 2 * r * asin(min(1, sqrt(a)))
    }

    private actor Cache {
        var items: [String: (Date, Marine?)] = [:]
        func get(_ k: String) -> (Marine?)? {
            guard let (at, m) = items[k] else { return nil }
            // Inland answers never change, so they are kept a day; sea states three hours.
            return Date().timeIntervalSince(at) < (m == nil ? 86400 : 3 * 3600) ? .some(m) : nil
        }
        func set(_ k: String, _ m: Marine?) { items[k] = (Date(), m) }
    }
    private static let cache = Cache()

    static func fetch(_ p: Place) async -> Marine? {
        if let hit = await cache.get(p.id) { return hit }
        var c = URLComponents(string: "https://marine-api.open-meteo.com/v1/marine")!
        c.queryItems = [.init(name: "latitude", value: "\(p.lat)"), .init(name: "longitude", value: "\(p.lon)"),
                        .init(name: "hourly", value: "wave_height,wave_period,sea_surface_temperature"),
                        .init(name: "forecast_days", value: "2"), .init(name: "timezone", value: "UTC")]
        guard let j = try? await HTTP.json(c.url!) else { return nil }   // a failed request is not cached
        let m = parse(j, lat: p.lat, lon: p.lon, now: Date())
        await cache.set(p.id, m)
        return m
    }
}
