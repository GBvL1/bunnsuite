import Foundation
import BunnSDK

/// MET Norway (yr.no) locationforecast. No gusts or precip probability in this feed.
enum MetNorway {
    static let name = "MET Norway · yr"

    static func fetch(_ p: Place, tz: TimeZone) async throws -> SourceForecast {
        let url = URL(string: String(format: "https://api.met.no/weatherapi/locationforecast/2.0/compact?lat=%.4f&lon=%.4f", p.lat, p.lon))!
        let j = try await HTTP.json(url)
        guard let series = (j["properties"] as? [String: Any])?["timeseries"] as? [[String: Any]] else { throw ProviderError.badData }
        var hours: [HourPoint] = []
        for e in series {
            guard let time = (e["time"] as? String).flatMap(HTTP.iso.date(from:)),
                  let data = e["data"] as? [String: Any],
                  let det = (data["instant"] as? [String: Any])?["details"] as? [String: Any],
                  let temp = det["air_temperature"] as? Double else { continue }
            // Only hourly steps: MET switches to 6h steps after ~2 days, which daily aggregation still uses.
            let block = (data["next_1_hours"] ?? data["next_6_hours"]) as? [String: Any]
            let sym = (block?["summary"] as? [String: Any])?["symbol_code"] as? String ?? "cloudy"
            hours.append(HourPoint(time: time, temp: temp, feelsLike: nil, condition: condition(sym), precipProb: nil,
                                   wind: det["wind_speed"] as? Double, gust: nil,
                                   windDir: det["wind_from_direction"] as? Double, humidity: det["relative_humidity"] as? Double,
                                   // Only the 1-hour amount; a 6-hour sum would inflate hourly values.
                                   precip: ((data["next_1_hours"] as? [String: Any])?["details"] as? [String: Any])?["precipitation_amount"] as? Double,
                                   pressure: det["air_pressure_at_sea_level"] as? Double))
        }
        guard let now = nearestNow(hours) else { throw ProviderError.badData }
        return SourceForecast(source: name, current: now, hourly: hours, daily: dailyFromHourly(hours, tz: tz))
    }

    static func condition(_ s: String) -> Condition {
        if s.contains("thunder") { return .storm }
        if s.contains("snow") { return .snow }
        if s.contains("rain") || s.contains("sleet") { return .rain }
        if s.contains("fog") { return .fog }
        if s.hasPrefix("partlycloudy") || s.hasPrefix("fair") { return .partlyCloudy }
        if s.hasPrefix("clearsky") { return .clear }
        return .cloudy
    }
}
