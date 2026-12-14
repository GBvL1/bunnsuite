import Foundation
import BunnSDK

/// Yesterday's high and the 1991-2020 normal high for today's date, to say "3° warmer than yesterday".
struct History {
    var yesterdayHigh: Double?
    var normalHigh: Double?

    /// "3° warmer than yesterday · 2° above normal". Differences are in °C; `fahrenheit` scales them for display.
    static func line(today: Double, _ h: History, fahrenheit: Bool) -> String? {
        let k = fahrenheit ? 1.8 : 1
        var parts: [String] = []
        if let y = h.yesterdayHigh {
            let d = (today - y) * k, n = Int(abs(d).rounded())
            parts.append(n == 0 ? "Same as yesterday" : "\(n)° \(d > 0 ? "warmer" : "colder") than yesterday")
        }
        if let m = h.normalHigh {
            let d = (today - m) * k, n = Int(abs(d).rounded())
            parts.append(n == 0 ? "Normal for the date" : "\(n)° \(d > 0 ? "above" : "below") normal")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    // MARK: Normals

    /// Mean high per "MM-DD" over the given days.
    static func table(times: [String], highs: [Double?]) -> [String: Double] {
        var sums: [String: (Double, Int)] = [:]
        for (t, v) in zip(times, highs) {
            guard let v, t.count == 10 else { continue }
            let key = String(t.suffix(5))
            let s = sums[key] ?? (0, 0)
            sums[key] = (s.0 + v, s.1 + 1)
        }
        return sums.mapValues { $0.0 / Double($0.1) }
    }

    /// The date's own mean widened to ±7 days, so a single odd day does not move it. Wraps over New Year.
    static func normal(_ table: [String: Double], month: Int, day: Int) -> Double? {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
        guard let centre = cal.date(from: DateComponents(year: 2023, month: month, day: day)) else { return nil }   // non-leap reference year
        let vals: [Double] = (-7...7).compactMap { off in
            guard let d = cal.date(byAdding: .day, value: off, to: centre) else { return nil }
            return table[String(format: "%02d-%02d", cal.component(.month, from: d), cal.component(.day, from: d))]
        }
        return vals.isEmpty ? nil : vals.reduce(0, +) / Double(vals.count)
    }

    // MARK: Fetch

    private actor Cache {
        var yesterday: [String: Double] = [:]
        func get(_ k: String) -> Double? { yesterday[k] }
        func set(_ k: String, _ v: Double) { yesterday = yesterday.filter { $0.key.hasSuffix(k.suffix(10)) }; yesterday[k] = v }
    }
    private static let cache = Cache()

    static func fetch(_ p: Place, tz: TimeZone) async -> History {
        var made = Calendar(identifier: .gregorian); made.timeZone = tz
        let cal = made
        let c = cal.dateComponents([.year, .month, .day], from: Date())
        async let y = yesterday(p, c, cal)
        async let n = normalHigh(p, month: c.month ?? 1, day: c.day ?? 1)
        return History(yesterdayHigh: await y, normalHigh: await n)
    }

    private static func yesterday(_ p: Place, _ c: DateComponents, _ cal: Calendar) async -> Double? {
        let key = "\(p.id)|" + String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
        if let v = await cache.get(key) { return v }
        var u = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        u.queryItems = [.init(name: "latitude", value: "\(p.lat)"), .init(name: "longitude", value: "\(p.lon)"),
                        .init(name: "daily", value: "temperature_2m_max"), .init(name: "past_days", value: "1"),
                        .init(name: "forecast_days", value: "1"), .init(name: "timezone", value: cal.timeZone.identifier)]
        guard let j = try? await HTTP.json(u.url!), let d = j["daily"] as? [String: Any],
              let v = (d["temperature_2m_max"] as? [Any])?.first as? NSNumber else { return nil }
        await cache.set(key, v.doubleValue)
        return v.doubleValue
    }

    /// One 30-year request per place, ever; the table is kept in UserDefaults.
    private static func normalHigh(_ p: Place, month: Int, day: Int) async -> Double? {
        let key = "normals|\(p.id)"
        if let t = UserDefaults.standard.dictionary(forKey: key) as? [String: Double] { return normal(t, month: month, day: day) }
        var u = URLComponents(string: "https://archive-api.open-meteo.com/v1/archive")!
        u.queryItems = [.init(name: "latitude", value: "\(p.lat)"), .init(name: "longitude", value: "\(p.lon)"),
                        .init(name: "start_date", value: "1991-01-01"), .init(name: "end_date", value: "2020-12-31"),
                        .init(name: "daily", value: "temperature_2m_max"), .init(name: "timezone", value: "UTC")]
        guard let j = try? await HTTP.json(u.url!), let d = j["daily"] as? [String: Any],
              let times = d["time"] as? [String], let raw = d["temperature_2m_max"] as? [Any] else { return nil }
        let t = table(times: times, highs: raw.map { ($0 as? NSNumber)?.doubleValue })
        guard t.count >= 360 else { return nil }
        UserDefaults.standard.set(t, forKey: key)
        return normal(t, month: month, day: day)
    }
}
