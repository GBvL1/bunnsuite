import Foundation
import BunnSDK

/// One request, three weather models → three independent sources.
enum OpenMeteo {
    static let models = [("ecmwf_ifs025", "ECMWF"), ("gfs_seamless", "GFS · NOAA"), ("icon_seamless", "ICON · DWD")]

    static func fetch(_ p: Place) async throws -> (sources: [SourceForecast], tz: TimeZone) {
        let hourly = "temperature_2m,apparent_temperature,weather_code,precipitation_probability,wind_speed_10m,wind_direction_10m,wind_gusts_10m,relative_humidity_2m,precipitation,uv_index,pressure_msl,visibility,dew_point_2m,freezing_level_height,cape"
        let daily = "temperature_2m_max,temperature_2m_min,weather_code,precipitation_probability_max,sunrise,sunset,uv_index_max,precipitation_sum,sunshine_duration"
        var c = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        c.queryItems = [
            .init(name: "latitude", value: "\(p.lat)"), .init(name: "longitude", value: "\(p.lon)"),
            .init(name: "models", value: models.map(\.0).joined(separator: ",")),
            .init(name: "hourly", value: hourly), .init(name: "daily", value: daily),
            .init(name: "timezone", value: "auto"), .init(name: "forecast_days", value: "10"),
            .init(name: "wind_speed_unit", value: "ms"),
        ]
        let j = try await HTTP.json(c.url!)
        let tz = TimeZone(identifier: j["timezone"] as? String ?? "") ?? .current
        let hf = DateFormatter(); hf.timeZone = tz; hf.dateFormat = "yyyy-MM-dd'T'HH:mm"; hf.locale = Locale(identifier: "en_US_POSIX")
        let df = DateFormatter(); df.timeZone = tz; df.dateFormat = "yyyy-MM-dd"; df.locale = hf.locale

        guard let h = j["hourly"] as? [String: Any], let d = j["daily"] as? [String: Any],
              let hTimes = (h["time"] as? [String])?.map({ hf.date(from: $0) }),
              let dTimes = (d["time"] as? [String])?.map({ df.date(from: $0) }) else { throw ProviderError.badData }

        // JSON nulls come back as NSNull; treat them as missing (ICON's horizon is shorter).
        func nums(_ block: [String: Any], _ key: String) -> [Double?] {
            (block[key] as? [Any])?.map { $0 as? Double ?? ($0 as? Int).map(Double.init) } ?? []
        }
        func at<T>(_ a: [T?], _ i: Int) -> T? { i < a.count ? a[i] : nil }

        var out: [SourceForecast] = []
        for (id, name) in models {
            let t = nums(h, "temperature_2m_\(id)"), fl = nums(h, "apparent_temperature_\(id)")
            let wc = nums(h, "weather_code_\(id)"), pp = nums(h, "precipitation_probability_\(id)")
            let ws = nums(h, "wind_speed_10m_\(id)"), wd = nums(h, "wind_direction_10m_\(id)")
            let wg = nums(h, "wind_gusts_10m_\(id)"), rh = nums(h, "relative_humidity_2m_\(id)")
            let pr = nums(h, "precipitation_\(id)"), uv = nums(h, "uv_index_\(id)")
            let ps = nums(h, "pressure_msl_\(id)"), vis = nums(h, "visibility_\(id)"), dw = nums(h, "dew_point_2m_\(id)")
            let fz = nums(h, "freezing_level_height_\(id)"), cp = nums(h, "cape_\(id)")
            var hours: [HourPoint] = []
            for (i, time) in hTimes.enumerated() {
                guard let time, let temp = at(t, i), let code = at(wc, i) else { continue }
                hours.append(HourPoint(time: time, temp: temp, feelsLike: at(fl, i), condition: Condition(wmo: Int(code)),
                                       precipProb: at(pp, i), wind: at(ws, i), gust: at(wg, i), windDir: at(wd, i), humidity: at(rh, i),
                                       precip: at(pr, i), uv: at(uv, i), pressure: at(ps, i), visibility: at(vis, i), dewPoint: at(dw, i),
                                       freezingLevel: at(fz, i), cape: at(cp, i)))
            }
            let hi = nums(d, "temperature_2m_max_\(id)"), lo = nums(d, "temperature_2m_min_\(id)")
            let dc = nums(d, "weather_code_\(id)"), dp = nums(d, "precipitation_probability_max_\(id)")
            let rise = (d["sunrise_\(id)"] as? [Any]) ?? [], set = (d["sunset_\(id)"] as? [Any]) ?? []
            let um = nums(d, "uv_index_max_\(id)"), sum = nums(d, "precipitation_sum_\(id)"), sun = nums(d, "sunshine_duration_\(id)")
            var days: [DayPoint] = []
            for (i, date) in dTimes.enumerated() {
                guard let date, let high = at(hi, i), let low = at(lo, i), let code = at(dc, i) else { continue }
                days.append(DayPoint(date: date, high: high, low: low, condition: Condition(wmo: Int(code)), precipProb: at(dp, i),
                                     sunrise: (i < rise.count ? rise[i] as? String : nil).flatMap(hf.date(from:)),
                                     sunset: (i < set.count ? set[i] as? String : nil).flatMap(hf.date(from:)), uvMax: at(um, i), precipSum: at(sum, i), sunshine: at(sun, i)))
            }
            if let now = nearestNow(hours) { out.append(SourceForecast(source: name, current: now, hourly: hours, daily: days)) }
        }
        guard !out.isEmpty else { throw ProviderError.badData }
        return (out, tz)
    }
}
