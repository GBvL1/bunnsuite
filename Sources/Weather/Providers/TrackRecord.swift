import Foundation
import BunnSDK

/// How wrong the forecasts for this place were over the past week, by how far ahead they were made.
/// From Open-Meteo's Previous Runs API (one model's archived forecasts), so it is a guide, not a score for our median.
struct TrackRecord {
    var error: [Int: Double]   // lead days (1...3) → mean absolute temperature error in °C
    var hours: Int             // hours compared per lead

    func line(fahrenheit: Bool) -> String? {
        guard let a = error[1], let c = error[3] else { return nil }
        let k = fahrenheit ? 1.8 : 1
        return String(format: "Last 7 days here: off by %.1f° a day ahead, %.1f° three days ahead", a * k, c * k)
    }

    static func parse(_ j: [String: Any], now: Date) -> TrackRecord? {
        guard let h = j["hourly"] as? [String: Any], let times = h["time"] as? [String] else { return nil }
        let f = DateFormatter(); f.timeZone = TimeZone(identifier: "UTC"); f.dateFormat = "yyyy-MM-dd'T'HH:mm"; f.locale = Locale(identifier: "en_US_POSIX")
        func nums(_ k: String) -> [Double?] { (h[k] as? [Any])?.map { ($0 as? NSNumber)?.doubleValue } ?? [] }
        let actual = nums("temperature_2m")
        var error: [Int: Double] = [:], count = 0
        for lead in 1...3 {
            let prev = nums("temperature_2m_previous_day\(lead)")
            var sum = 0.0, n = 0
            for (i, t) in times.enumerated() where i < actual.count && i < prev.count {
                // Only hours that have already happened count as "what really happened".
                guard let d = f.date(from: t), d < now, let a = actual[i], let p = prev[i] else { continue }
                sum += abs(a - p); n += 1
            }
            guard n >= 48 else { return nil }
            error[lead] = sum / Double(n); count = n
        }
        return TrackRecord(error: error, hours: count)
    }

    private actor Cache {
        var items: [String: (Date, TrackRecord)] = [:]
        func get(_ k: String) -> TrackRecord? { items[k].flatMap { Date().timeIntervalSince($0.0) < 6 * 3600 ? $0.1 : nil } }
        func set(_ k: String, _ v: TrackRecord) { items[k] = (Date(), v) }
    }
    private static let cache = Cache()

    static func fetch(_ p: Place) async throws -> TrackRecord {
        if let t = await cache.get(p.id) { return t }
        var c = URLComponents(string: "https://previous-runs-api.open-meteo.com/v1/forecast")!
        c.queryItems = [.init(name: "latitude", value: "\(p.lat)"), .init(name: "longitude", value: "\(p.lon)"),
                        .init(name: "hourly", value: "temperature_2m,temperature_2m_previous_day1,temperature_2m_previous_day2,temperature_2m_previous_day3"),
                        .init(name: "past_days", value: "7"), .init(name: "forecast_days", value: "1"), .init(name: "timezone", value: "UTC")]
        guard let t = parse(try await HTTP.json(c.url!), now: Date()) else { throw ProviderError.badData }
        await cache.set(p.id, t)
        return t
    }
}
