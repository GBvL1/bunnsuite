import Foundation

/// NOAA sunrise/sunset approximation (±2 min), so day/night never depends on one provider being up.
public enum Sun {
    public static func times(day: Date, tz: TimeZone, lat: Double, lon: Double) -> (rise: Date, set: Date)? {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = tz
        let c = cal.dateComponents([.year, .month, .day], from: day)
        var utc = Calendar(identifier: .gregorian); utc.timeZone = TimeZone(identifier: "UTC")!
        guard let midnight = utc.date(from: c), let n = utc.ordinality(of: .day, in: .year, for: midnight) else { return nil }
        let g = 2 * Double.pi / 365 * Double(n - 1)
        let eq = 229.18 * (0.000075 + 0.001868 * cos(g) - 0.032077 * sin(g) - 0.014615 * cos(2 * g) - 0.040849 * sin(2 * g))
        let decl = 0.006918 - 0.399912 * cos(g) + 0.070257 * sin(g) - 0.006758 * cos(2 * g)
            + 0.000907 * sin(2 * g) - 0.002697 * cos(3 * g) + 0.00148 * sin(3 * g)
        let phi = lat * .pi / 180
        let x = cos(90.833 * .pi / 180) / (cos(phi) * cos(decl)) - tan(phi) * tan(decl)
        guard abs(x) <= 1 else { return nil }  // polar day or night
        let ha = acos(x) * 180 / .pi
        let rise = 720 - 4 * (lon + ha) - eq, set = 720 - 4 * (lon - ha) - eq
        return (midnight.addingTimeInterval(rise * 60), midnight.addingTimeInterval(set * 60))
    }
}

public enum Moon {
    /// 0 = new, 0.5 = full. Mean synodic month from the 2000-01-06 new moon; good to about a day.
    public static func phase(_ date: Date) -> Double {
        let jd = date.timeIntervalSince1970 / 86400 + 2440587.5
        let x = (jd - 2451550.26) / 29.530588853
        return x - x.rounded(.down)
    }
    public static func illumination(_ phase: Double) -> Double { (1 - cos(2 * .pi * phase)) / 2 }
    public static func name(_ phase: Double) -> String {
        ["New moon", "Waxing crescent", "First quarter", "Waxing gibbous",
         "Full moon", "Waning gibbous", "Last quarter", "Waning crescent"][Int(phase * 8 + 0.5) % 8]
    }
    public static func daysToFull(_ phase: Double) -> Int {
        Int((((0.5 - phase + 1).truncatingRemainder(dividingBy: 1)) * 29.53).rounded())
    }
}
