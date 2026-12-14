import Foundation
import BunnSDK

/// One source's forecast, already normalised to metric units (°C, m/s, %, mm).
struct SourceForecast {
    var source: String
    var current: HourPoint
    var hourly: [HourPoint]
    var daily: [DayPoint]
}

struct HourPoint {
    var time: Date
    var temp: Double
    var feelsLike: Double?
    var condition: Condition
    var precipProb: Double?
    var wind: Double?
    var gust: Double?
    var windDir: Double?
    var humidity: Double?
    var precip: Double? = nil       // mm in that hour
    var uv: Double? = nil
    var pressure: Double? = nil     // hPa at sea level
    var visibility: Double? = nil   // metres
    var dewPoint: Double? = nil
    var freezingLevel: Double? = nil  // metres above sea level
    var cape: Double? = nil           // J/kg
}

struct DayPoint {
    var date: Date          // start of local day
    var high: Double
    var low: Double
    var condition: Condition
    var precipProb: Double?
    var sunrise: Date?
    var sunset: Date?
    var uvMax: Double? = nil
    var precipSum: Double? = nil
    var sunshine: Double? = nil     // seconds of sun in the day
}

/// A value averaged across sources, with its spread so the UI can show agreement.
struct Avg {
    var mean: Double   // holds the median (see Aggregator.avg); name kept to avoid churn
    var min: Double
    var max: Double
    var count: Int
    var spread: Double { max - min }
}

struct Forecast {
    var current: AvgHour
    var hourly: [AvgHour]       // next 24 h
    var allHours: [AvgHour]     // whole forecast, for day detail
    var daily: [AvgDay]
    var sources: [SourceStatus]
}

struct AvgHour {
    var time: Date
    var temp: Avg
    var feelsLike: Avg?
    var condition: Condition
    var precipProb: Avg?
    var wind: Avg?
    var gust: Avg?
    var windDir: Double?
    var humidity: Avg?
    var precip: Avg? = nil
    var uv: Avg? = nil
    var pressure: Avg? = nil
    var visibility: Avg? = nil
    var dewPoint: Avg? = nil
    var freezingLevel: Avg? = nil
    var cape: Avg? = nil
}

struct AvgDay: Identifiable {
    var id: Date { date }
    var date: Date
    var high: Avg
    var low: Avg
    var condition: Condition
    var precipProb: Avg?
    var sunrise: Date?
    var sunset: Date?
    var uvMax: Avg? = nil
    var precipSum: Avg? = nil
    var sunshine: Avg? = nil
}

struct SourceStatus: Identifiable {
    var id: String { name }
    var name: String
    var currentTemp: Double?   // nil = failed / not covering this place
    var note: String?
}

struct Place: Codable, Hashable, Identifiable {
    var id: String { "\(name)|\(lat)|\(lon)" }
    var name: String
    var region: String
    var lat: Double
    var lon: Double
    var timezone: String?
    var isCurrent: Bool? = nil   // the "My Location" entry; optional so older saves decode
}
