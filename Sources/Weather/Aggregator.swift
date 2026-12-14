import Foundation
import BunnSDK

enum Aggregator {
    static func avg(_ values: [Double]) -> Avg? {
        guard !values.isEmpty else { return nil }
        // Median, so one outlier model (often GFS) can't drag the value.
        let s = values.sorted(), n = s.count
        let mid = n % 2 == 1 ? s[n / 2] : (s[n / 2 - 1] + s[n / 2]) / 2
        return Avg(mean: mid, min: s.first!, max: s.last!, count: n)
    }

    /// Circular mean, so 350° and 10° average to 0°, not 180°.
    static func direction(_ degrees: [Double]) -> Double? {
        guard !degrees.isEmpty else { return nil }
        let x = degrees.reduce(0) { $0 + cos($1 * .pi / 180) }
        let y = degrees.reduce(0) { $0 + sin($1 * .pi / 180) }
        let a = atan2(y, x) * 180 / .pi
        return a < 0 ? a + 360 : a
    }

    static func hour(_ points: [HourPoint], at time: Date) -> AvgHour? {
        guard let temp = avg(points.map(\.temp)) else { return nil }
        return AvgHour(time: time, temp: temp,
                       feelsLike: avg(points.compactMap(\.feelsLike)),
                       condition: majority(points.map(\.condition)),
                       precipProb: avg(points.compactMap(\.precipProb)),
                       wind: avg(points.compactMap(\.wind)),
                       gust: avg(points.compactMap(\.gust)),
                       windDir: direction(points.compactMap(\.windDir)),
                       humidity: avg(points.compactMap(\.humidity)),
                       precip: avg(points.compactMap(\.precip)),
                       uv: avg(points.compactMap(\.uv)),
                       pressure: avg(points.compactMap(\.pressure)),
                       visibility: avg(points.compactMap(\.visibility)),
                       dewPoint: avg(points.compactMap(\.dewPoint)),
                       freezingLevel: avg(points.compactMap(\.freezingLevel)),
                       cape: avg(points.compactMap(\.cape)))
    }

    static func combine(_ sources: [SourceForecast], statuses: [SourceStatus], now: Date = Date()) -> Forecast? {
        guard let current = hour(sources.map(\.current), at: now) else { return nil }

        let thisHour = Date(timeIntervalSince1970: (now.timeIntervalSince1970 / 3600).rounded(.down) * 3600)
        let byHour = Dictionary(grouping: sources.flatMap(\.hourly)) { $0.time }
        let allHours = byHour.keys.sorted().compactMap { hour(byHour[$0]!, at: $0) }
        let hourly = allHours.filter { $0.time > thisHour && $0.time <= thisHour.addingTimeInterval(24 * 3600) }

        let byDay = Dictionary(grouping: sources.flatMap(\.daily)) { $0.date }
        // Drop days that are already over in the place's time zone.
        let daily: [AvgDay] = byDay.keys.filter { $0 > now.addingTimeInterval(-24 * 3600) }.sorted().prefix(10).map { day in
            let ds = byDay[day]!
            return AvgDay(date: day,
                          high: avg(ds.map(\.high))!, low: avg(ds.map(\.low))!,
                          condition: majority(ds.map(\.condition)),
                          precipProb: avg(ds.compactMap(\.precipProb)),
                          sunrise: ds.lazy.compactMap(\.sunrise).first,
                          sunset: ds.lazy.compactMap(\.sunset).first,
                          uvMax: avg(ds.compactMap(\.uvMax)),
                          precipSum: avg(ds.compactMap(\.precipSum)),
                          sunshine: avg(ds.compactMap(\.sunshine)))
        }
        return Forecast(current: current, hourly: hourly, allHours: allHours, daily: daily, sources: statuses)
    }
}
