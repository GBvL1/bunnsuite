import Foundation
import BunnSDK

/// SMHI snow1g point forecast. Nordic area only: returns 404 elsewhere (→ notCovered).
enum SMHI {
    static let name = "SMHI"

    static func fetch(_ p: Place, tz: TimeZone) async throws -> SourceForecast {
        let url = URL(string: String(format: "https://opendata-download-metfcst.smhi.se/api/category/snow1g/version/1/geotype/point/lon/%.4f/lat/%.4f/data.json", p.lon, p.lat))!
        let j = try await HTTP.json(url)
        guard let series = j["timeSeries"] as? [[String: Any]] else { throw ProviderError.badData }
        func num(_ d: [String: Any], _ k: String) -> Double? { d[k] as? Double ?? (d[k] as? Int).map(Double.init) }
        var hours: [HourPoint] = []
        for e in series {
            guard let time = (e["time"] as? String).flatMap(HTTP.iso.date(from:)),
                  let d = e["data"] as? [String: Any], let temp = num(d, "air_temperature") else { continue }
            hours.append(HourPoint(time: time, temp: temp, feelsLike: nil,
                                   condition: condition(Int(num(d, "symbol_code") ?? 5)),
                                   precipProb: num(d, "probability_of_precipitation"),
                                   wind: num(d, "wind_speed"), gust: num(d, "wind_speed_of_gust"),
                                   windDir: num(d, "wind_from_direction"), humidity: num(d, "relative_humidity"),
                                   precip: num(d, "precipitation_amount_mean"),
                                   pressure: num(d, "air_pressure_at_mean_sea_level"),
                                   visibility: num(d, "visibility_in_air").map { $0 * 1000 }))
        }
        guard let now = nearestNow(hours) else { throw ProviderError.badData }
        return SourceForecast(source: name, current: now, hourly: hours, daily: dailyFromHourly(hours, tz: tz))
    }

    /// SMHI Wsymb2 1–27.
    static func condition(_ c: Int) -> Condition {
        switch c {
        case 1: return .clear
        case 2...4: return .partlyCloudy
        case 5, 6: return .cloudy
        case 7: return .fog
        case 11, 21: return .storm
        case 15...17, 25...27: return .snow
        case 8...10, 12...14, 18...20, 22...24: return .rain
        default: return .cloudy
        }
    }
}
