import Foundation
import BunnSDK

/// The pure parts of Bunnsky: light times, meteor showers, the stargazing call and the aurora rule of thumb. No I/O, so each is tested.

// MARK: Light

/// Sunrise, sunset and the soft hours around them. Golden hour is approximated as the hour before sunset and after sunrise,
/// blue hour as the half hour either side of the sun being down.
struct SkyLight: Equatable {
    var sunrise: Date, sunset: Date
    var goldenMorningEnd: Date { sunrise.addingTimeInterval(3600) }
    var goldenEveningStart: Date { sunset.addingTimeInterval(-3600) }
    var blueMorningStart: Date { sunrise.addingTimeInterval(-1800) }
    var blueEveningEnd: Date { sunset.addingTimeInterval(1800) }

    /// nil in polar day or night.
    static func on(_ day: Date, tz: TimeZone, lat: Double, lon: Double) -> SkyLight? {
        Sun.times(day: day, tz: tz, lat: lat, lon: lon).map { SkyLight(sunrise: $0.rise, sunset: $0.set) }
    }
}

// MARK: Meteor showers

struct SkyShower: Equatable {
    var name: String
    var peak: (month: Int, day: Int)
    var from: (month: Int, day: Int)
    var to: (month: Int, day: Int)
    var rate: Int   // meteors per hour at the best, under a dark sky

    static func == (a: SkyShower, b: SkyShower) -> Bool { a.name == b.name }

    static let all: [SkyShower] = [
        SkyShower(name: "Quadrantids", peak: (1, 4), from: (12, 28), to: (1, 12), rate: 110),
        SkyShower(name: "Lyrids", peak: (4, 22), from: (4, 14), to: (4, 30), rate: 18),
        SkyShower(name: "Eta Aquariids", peak: (5, 6), from: (4, 19), to: (5, 28), rate: 50),
        SkyShower(name: "Perseids", peak: (8, 12), from: (7, 17), to: (8, 24), rate: 100),
        SkyShower(name: "Orionids", peak: (10, 21), from: (10, 2), to: (11, 7), rate: 20),
        SkyShower(name: "Leonids", peak: (11, 17), from: (11, 6), to: (11, 30), rate: 15),
        SkyShower(name: "Geminids", peak: (12, 14), from: (12, 4), to: (12, 17), rate: 150),
        SkyShower(name: "Ursids", peak: (12, 22), from: (12, 17), to: (12, 26), rate: 10),
    ]

    struct Next: Equatable {
        var shower: SkyShower
        var peak: Date
        var days: Int        // until the peak night, 0 = tonight
        var active: Bool     // inside its window today
    }

    /// The shower whose peak comes next (today included).
    static func next(from now: Date, cal: Calendar = .current) -> Next? {
        let today = cal.startOfDay(for: now), year = cal.component(.year, from: today)
        func date(_ m: (month: Int, day: Int), _ y: Int) -> Date? { cal.date(from: DateComponents(year: y, month: m.month, day: m.day)) }
        var best: Next?
        for s in all {
            guard let peak = [year, year + 1].compactMap({ date(s.peak, $0) }).first(where: { $0 >= today }) else { continue }
            let days = cal.dateComponents([.day], from: today, to: peak).day ?? 0
            // the window may wrap the new year (Quadrantids): it ends in the year of the peak, starts in the year before when it begins later in the calendar
            let py = cal.component(.year, from: peak)
            let start = date(s.from, s.from.month > s.peak.month ? py - 1 : py), end = date(s.to, py)
            let active = start.map { today >= $0 } == true && end.map { today <= $0 } == true
            if best == nil || days < best!.days { best = Next(shower: s, peak: peak, days: days, active: active) }
        }
        return best
    }

    /// "Geminids peak tonight", "Perseids peak in 12 days".
    static func line(_ n: Next) -> String {
        n.days == 0 ? "\(n.shower.name) peak tonight" : n.days == 1 ? "\(n.shower.name) peak tomorrow" : "\(n.shower.name) peak in \(n.days) days"
    }

    /// The moon on the peak night: a bright one hides the fainter meteors.
    static func moonNote(_ n: Next) -> String? {
        SkyMoon.illumination(SkyMoon.phase(n.peak.addingTimeInterval(22 * 3600))) > 0.6 ? "A bright moon will hide the fainter ones." : nil
    }
}

// MARK: Stargazing

enum SkyRating: String, Equatable {
    case great, good, bright, patchy, cloudy

    var verdict: String {
        switch self {
        case .great: "Clear and dark: look up tonight"
        case .good: "Clear: a good night for stars"
        case .bright: "Clear, but the moon is bright"
        case .patchy: "Patchy clouds: stars come and go"
        case .cloudy: "Cloudy: no stars tonight"
        }
    }
    var isGood: Bool { self == .great || self == .good }

    /// From the night forecast's SF Symbol and the moon's illumination (0 to 1). nil when there is no forecast.
    static func rate(symbol: String?, illumination: Double) -> SkyRating? {
        guard let s = symbol else { return nil }
        if ["rain", "snow", "sleet", "hail", "bolt", "fog", "haze", "drizzle"].contains(where: s.contains) { return .cloudy }
        if s.hasPrefix("cloud.moon") || s.hasPrefix("cloud.sun") { return .patchy }
        if s.contains("cloud") { return .cloudy }
        return illumination < 0.4 ? .great : illumination < 0.75 ? .good : .bright
    }
}

// MARK: Aurora

/// A rough guide, not a forecast: the planetary Kp index that usually lifts the aurora over a latitude.
enum SkyAurora {
    enum Level: Equatable { case quiet, possible, likely }

    static func needed(lat: Double) -> Int? {
        switch abs(lat) {
        case 67...: 1
        case 64...: 2
        case 62...: 3
        case 58...: 5
        case 55...: 6
        case 50...: 7
        default: nil
        }
    }

    static func level(maxKp: Double, needed: Int) -> Level {
        maxKp >= Double(needed) ? .likely : maxKp >= Double(needed - 1) ? .possible : .quiet
    }

    /// The highest Kp in the next `hours` hours from NOAA's `noaa-planetary-k-index-forecast.json` (`[{time_tag, kp, ...}]`, times in UTC).
    static func maxKp(_ json: Data, from now: Date, hours: Double = 18) -> Double? {
        struct Row: Decodable { var time_tag: String; var kp: Double }
        guard let rows = try? JSONDecoder().decode([Row].self, from: json) else { return nil }
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"; f.timeZone = TimeZone(identifier: "UTC"); f.locale = Locale(identifier: "en_US_POSIX")
        // a reading covers the 3 hours after its time tag
        let kps = rows.compactMap { r -> Double? in
            guard let t = f.date(from: r.time_tag), t.addingTimeInterval(3 * 3600) > now, t < now.addingTimeInterval(hours * 3600) else { return nil }
            return r.kp
        }
        return kps.max()
    }
}

// MARK: Tests

enum SkyTests {
    static func run(_ check: (Bool, String) -> Void) {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "Europe/Stockholm")!
        func d(_ y: Int, _ m: Int, _ day: Int, _ h: Int = 12) -> Date { cal.date(from: DateComponents(year: y, month: m, day: day, hour: h))! }

        let n1 = SkyShower.next(from: d(2026, 12, 10), cal: cal)
        check(n1?.shower.name == "Geminids" && n1?.days == 4 && n1?.active == true, "sky: from 10 Dec the Geminids peak in 4 days and are active")
        let n2 = SkyShower.next(from: d(2026, 12, 15), cal: cal)
        check(n2?.shower.name == "Ursids" && n2?.days == 7, "sky: after the Geminids the Ursids are next, in 7 days")
        let n3 = SkyShower.next(from: d(2026, 12, 30), cal: cal)
        check(n3?.shower.name == "Quadrantids" && n3?.days == 5 && n3?.active == true, "sky: a shower window wraps the new year (Quadrantids from 28 Dec)")
        check(SkyShower.next(from: d(2026, 8, 12), cal: cal)?.days == 0 && SkyShower.line(SkyShower.next(from: d(2026, 8, 12), cal: cal)!) == "Perseids peak tonight", "sky: peak day reads tonight")
        check(SkyShower.next(from: d(2026, 6, 1), cal: cal)?.shower.name == "Perseids" && SkyShower.next(from: d(2026, 6, 1), cal: cal)?.active == false, "sky: in June the Perseids are next and not yet active")

        check(SkyRating.rate(symbol: "moon.stars.fill", illumination: 0.1) == .great, "sky: clear and dark is great")
        check(SkyRating.rate(symbol: "moon.stars.fill", illumination: 0.6) == .good, "sky: clear with a half moon is good")
        check(SkyRating.rate(symbol: "moon.stars.fill", illumination: 0.95) == .bright, "sky: clear with a full moon is bright")
        check(SkyRating.rate(symbol: "cloud.moon.fill", illumination: 0.1) == .patchy, "sky: partly cloudy is patchy")
        check(SkyRating.rate(symbol: "cloud.moon.rain.fill", illumination: 0.1) == .cloudy && SkyRating.rate(symbol: "cloud.fill", illumination: 0) == .cloudy, "sky: rain and overcast are cloudy")
        check(SkyRating.rate(symbol: nil, illumination: 0) == nil && SkyRating.great.isGood && !SkyRating.bright.isGood, "sky: no forecast gives no rating; great is good, bright is not")

        check(SkyAurora.needed(lat: 59.3) == 5 && SkyAurora.needed(lat: 68) == 1 && SkyAurora.needed(lat: 45) == nil && SkyAurora.needed(lat: -62) == 3, "sky: Kp needed by latitude")
        check(SkyAurora.level(maxKp: 5, needed: 5) == .likely && SkyAurora.level(maxKp: 4, needed: 5) == .possible && SkyAurora.level(maxKp: 2, needed: 5) == .quiet, "sky: aurora levels")
        let json = Data(#"[{"time_tag":"2026-12-15T00:00:00","kp":6.00,"observed":"observed"},{"time_tag":"2026-12-15T12:00:00","kp":2.33,"observed":"predicted"},{"time_tag":"2026-12-15T18:00:00","kp":4.00,"observed":"predicted"},{"time_tag":"2026-12-17T00:00:00","kp":8.00,"observed":"predicted"}]"#.utf8)
        let now = Date(timeIntervalSince1970: 1_797_336_000)   // 2026-12-15 12:00 UTC
        check(SkyAurora.maxKp(json, from: now) == 4.0, "sky: max Kp of the next 18 hours ignores the past and the far future")
        check(SkyAurora.maxKp(Data("nope".utf8), from: now) == nil, "sky: bad NOAA data gives nil")

        check(abs(SkyMoon.phase(Date(timeIntervalSince1970: 947_182_440))) < 0.02 || abs(SkyMoon.phase(Date(timeIntervalSince1970: 947_182_440)) - 1) < 0.02, "sky: new moon on 2000-01-06")
        let full = SkyMoon.next(0.5, after: d(2026, 12, 15))
        check(abs(full.timeIntervalSince(d(2026, 12, 24, 3))) < 1.5 * 86400, "sky: the next full moon is about 24 Dec 2026")
        check(SkyMoon.name(0.5) == "Full moon" && SkyMoon.symbol(0) == "moonphase.new.moon" && SkyMoon.illumination(0.5) > 0.99, "sky: moon names and symbols")

        if let l = SkyLight.on(d(2026, 12, 15), tz: cal.timeZone, lat: 59.33, lon: 18.07) {
            check(l.sunset > l.sunrise && l.goldenEveningStart == l.sunset.addingTimeInterval(-3600) && l.blueEveningEnd == l.sunset.addingTimeInterval(1800), "sky: golden and blue hour sit around sunset")
        } else { check(false, "sky: Stockholm has sunrise and sunset in December") }
        check(SkyLight.on(d(2026, 12, 15), tz: cal.timeZone, lat: 78, lon: 15) == nil, "sky: polar night has no sunrise")
    }
}
