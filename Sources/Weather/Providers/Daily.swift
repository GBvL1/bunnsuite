import Foundation
import BunnSDK

/// Builds daily highs/lows from an hourly series, for providers without a daily block.
func dailyFromHourly(_ hours: [HourPoint], tz: TimeZone) -> [DayPoint] {
    var cal = Calendar(identifier: .gregorian); cal.timeZone = tz
    let groups = Dictionary(grouping: hours) { cal.startOfDay(for: $0.time) }
    return groups.keys.sorted().compactMap { day in
        let hs = groups[day]!
        // Skip partial days with too little data to give an honest high/low.
        // A series starting mid-day (today) would miss the morning low, so require early-morning data.
        guard hs.count >= 4, hs.map(\.time).min()!.timeIntervalSince(day) <= 6 * 3600 else { return nil }
        let daytime = hs.filter { (9...18).contains(cal.component(.hour, from: $0.time)) }
        return DayPoint(date: day,
                        high: hs.map(\.temp).max()!,
                        low: hs.map(\.temp).min()!,
                        condition: majority((daytime.isEmpty ? hs : daytime).map(\.condition)),
                        precipProb: hs.compactMap(\.precipProb).max(),
                        sunrise: nil, sunset: nil)
    }
}

/// Most common condition; ties go to the more severe one (better to warn than surprise).
func majority(_ conds: [Condition]) -> Condition {
    let order: [Condition] = [.clear, .partlyCloudy, .cloudy, .fog, .rain, .snow, .storm]
    let counts = Dictionary(grouping: conds, by: { $0 }).mapValues(\.count)
    return counts.max { a, b in
        a.value != b.value ? a.value < b.value : order.firstIndex(of: a.key)! < order.firstIndex(of: b.key)!
    }?.key ?? .cloudy
}

/// The hourly point closest to now, used as a source's "current".
func nearestNow(_ hours: [HourPoint], now: Date = Date()) -> HourPoint? {
    hours.min { abs($0.time.timeIntervalSince(now)) < abs($1.time.timeIntervalSince(now)) }
}
