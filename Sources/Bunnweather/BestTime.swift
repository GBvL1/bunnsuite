import Foundation
import BunnSDK

/// "Best time today": the two best dry, daylight hours for a walk, a run or drying laundry.
enum Activity: String, CaseIterable {
    case walk, run, laundry
    var label: String { ["walk": "Walk", "run": "Run", "laundry": "Laundry"][rawValue]! }
    var symbol: String { ["walk": "figure.walk", "run": "figure.run", "laundry": "tshirt"][rawValue]! }
}

enum BestTime {
    /// Higher is better; nil means this hour will not do (wet, too windy, dark or too cold for the activity).
    static func score(_ h: AvgHour, _ a: Activity, daylight: Bool, offset: Double) -> Double? {
        let wet = [.rain, .storm, .snow].contains(h.condition) || (h.precip?.mean ?? 0) >= 0.1 || (h.precipProb?.mean ?? 0) >= 50
        let feels = (h.feelsLike?.mean ?? h.temp.mean) + offset
        guard daylight, !wet, (h.gust?.mean ?? 0) < (a == .laundry ? 14 : 11) else { return nil }
        let s: Double
        switch a {
        case .walk: s = 10 - abs(feels - 15)
        case .run: s = 10 - abs(feels - 10)
        case .laundry:
            guard feels >= 5 else { return nil }
            s = (100 - (h.humidity?.mean ?? 70)) / 10 + min(h.wind?.mean ?? 0, 6) / 2
        }
        return s >= 3 ? s : nil
    }

    /// The best two consecutive hours from `now` to the end of today (in `tz`), earliest on a tie.
    static func of(_ f: Forecast, tz: TimeZone, activity: Activity, now: Date = Date(), offset: Double = Outfit.comfort) -> (start: Date, end: Date)? {
        var cal = Calendar.current; cal.timeZone = tz
        let hours = f.allHours.filter { $0.time >= now.addingTimeInterval(-3599) && cal.isDate($0.time, inSameDayAs: now) }
        var best: (Double, Date)?
        for (a, b) in zip(hours, hours.dropFirst()) where b.time.timeIntervalSince(a.time) == 3600 {
            guard let x = score(a, activity, daylight: isDaylight(a.time, f, tz), offset: offset),
                  let y = score(b, activity, daylight: isDaylight(b.time, f, tz), offset: offset) else { continue }
            if best == nil || x + y > best!.0 + 0.001 { best = (x + y, a.time) }
        }
        return best.map { ($0.1, $0.1.addingTimeInterval(2 * 3600)) }
    }
}
