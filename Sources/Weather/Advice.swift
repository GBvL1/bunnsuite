import Foundation
import BunnSDK

/// How far apart the models are, over now + the next 6 hours.
enum Confidence {
    case sure, fairly, unsure

    static func of(_ f: Forecast) -> Confidence? {
        guard f.current.temp.count > 1 else { return nil }   // one model: nothing to agree on
        let hours = [f.current] + f.hourly.prefix(6)
        let score = hours.map { max($0.temp.spread / 4, ($0.precipProb?.spread ?? 0) / 50) }.max()!
        return score < 0.5 ? .sure : score < 1 ? .fairly : .unsure
    }

    var droop: Double { self == .sure ? 0 : self == .fairly ? 0.5 : 1 }
    var line: String {
        switch self {
        case .sure: "Forecasts agree"
        case .fairly: "Forecasts mostly agree"
        case .unsure: "Forecasts disagree, check back later"
        }
    }
}

/// What to wear for the next 12 hours: the bunny wears it, the verdict says why.
struct Outfit {
    var wear: [BunnyAccessory]
    var verdict: String

    // MARK: Personal comfort

    static let comfortKey = "comfortOffset", comfortVoteKey = "comfortVote"
    /// How much colder you feel than the forecast, in °C (-5...5). Negative: you run cold, so the bunny dresses warmer.
    static var comfort: Double { max(-5, min(5, UserDefaults.standard.double(forKey: comfortKey))) }
    /// One "too cold / too warm" answer counts per day, so a stray click cannot drag the offset away.
    static func vote(_ step: Double, now: Date = Date()) {
        let day = ISO8601DateFormatter().string(from: Calendar.current.startOfDay(for: now))
        guard UserDefaults.standard.string(forKey: comfortVoteKey) != day else { return }
        UserDefaults.standard.set(day, forKey: comfortVoteKey)
        UserDefaults.standard.set(max(-5, min(5, comfort + step)), forKey: comfortKey)
    }
    static func votedToday(now: Date = Date()) -> Bool {
        UserDefaults.standard.string(forKey: comfortVoteKey) == ISO8601DateFormatter().string(from: Calendar.current.startOfDay(for: now))
    }

    // MARK: Festive wear

    /// One hat for a holiday: Lucia (13 Dec), Christmas (24-26 Dec), New Year (31 Dec, 1 Jan), Midsummer (the Friday 19-25 Jun).
    static func festive(_ date: Date, calendar: Calendar = .current) -> BunnyAccessory? {
        let c = calendar.dateComponents([.month, .day, .weekday], from: date)
        guard let m = c.month, let d = c.day else { return nil }
        switch (m, d) {
        case (12, 13): return .candleCrown
        case (12, 24...26): return .santaHat
        case (12, 31), (1, 1): return .partyHat
        case (6, 19...25): return c.weekday == 6 ? .wreath : nil
        default: return nil
        }
    }
    private static let hats: Set<BunnyAccessory> = [.boater, .rainHat, .beanie, .earmuffs]

    /// The forecast outfit with your comfort offset and a holiday hat on top (a holiday hat replaces any other hat).
    static func of(_ f: Forecast, tz: TimeZone, offset: Double = Outfit.comfort, now: Date = Date()) -> Outfit {
        var o = base(f, tz: tz, offset: offset)
        var cal = Calendar.current; cal.timeZone = tz
        if let h = festive(now, calendar: cal) { o.wear = o.wear.filter { !hats.contains($0) } + [h] }
        return o
    }

    private static func base(_ f: Forecast, tz: TimeZone, offset: Double) -> Outfit {
        let hours = [f.current] + f.hourly.prefix(12)
        func feels(_ h: AvgHour) -> Double { h.feelsLike?.mean ?? h.temp.mean }
        let coldest = hours.map(feels).min()!
        let felt = coldest + offset   // what you would feel: decides the layers, while the text keeps the real number

        if let h = hours.first(where: { wet($0, prob: 50, mm: 0.5) }) {
            let when = h.time == f.current.time ? "now" : "from \(clock(h.time, tz))"
            return Outfit(wear: h.condition == .snow ? [.scarf, .earmuffs, .mittens] : h.condition == .storm ? [.rainHat, .umbrella, .boots] : [.umbrella, .boots], verdict: "\(h.condition == .snow ? "Snow" : "Umbrella") \(when) · feels like \(deg(coldest))")
        }
        if felt < 2 { return Outfit(wear: felt < 0 ? [.scarf, .beanie, .mittens] : [.scarf], verdict: "Scarf and warm layers · down to \(deg(coldest))") }
        if f.current.condition == .fog { return Outfit(wear: [.scarf, .lantern], verdict: "Foggy · wear something bright") }
        if let g = f.current.gust?.mean, g >= 11 { return Outfit(wear: [.kite], verdict: "Windy · gusts up to \(Int((g * 3.6).rounded())) km/h") }   // m/s
        if let h = hours.max(by: { ($0.uv?.mean ?? 0) < ($1.uv?.mean ?? 0) }), let uv = h.uv?.mean, uv >= 6 {
            return Outfit(wear: feels(f.current) + offset >= 25 ? [.sunglasses, .iceCream] : [.sunglasses], verdict: "Sunglasses and sunscreen · UV \(Int(uv.rounded())) at \(clock(h.time, tz))")
        }
        if f.current.condition == .clear && feels(f.current) + offset >= 18 {
            return Outfit(wear: [.boater], verdict: "Light clothes and a sun hat")
        }
        let layer = felt < 10 ? "Warm jacket" : felt < 17 ? "Light jacket" : "T-shirt weather"
        return Outfit(wear: [], verdict: "\(layer) · down to \(deg(coldest))")
    }

    /// The commute bunny: the tuxedo plus whatever of today's weather gear suits a walk to the stop.
    static func walk(_ o: Outfit?) -> [BunnyAccessory] {
        [.tuxedo] + (o?.wear.filter { [.umbrella, .rainHat, .beanie, .earmuffs, .mittens, .boots].contains($0) } ?? [])
    }

    /// Rough outfit for a day's condition (day cards, no hourly data).
    static func typical(_ c: Condition) -> [BunnyAccessory] {
        switch c {
        case .rain: [.umbrella, .boots]
        case .storm: [.rainHat, .umbrella, .boots]
        case .snow: [.scarf, .earmuffs, .mittens]
        case .fog: [.scarf, .lantern]
        case .clear: [.boater]
        default: []
        }
    }

    private static func wet(_ h: AvgHour, prob: Double, mm: Double) -> Bool {
        [.rain, .storm].contains(h.condition) || (h.precipProb?.mean ?? 0) >= prob || (h.precip?.mean ?? 0) >= mm
    }

    /// First rainy hour starting within `within` seconds, nil if it is already raining.
    static func rainSoon(_ f: Forecast, within: TimeInterval = 2 * 3600) -> Date? {
        guard ![.rain, .storm].contains(f.current.condition) else { return nil }
        return f.hourly.first {
            $0.time.timeIntervalSince(f.current.time) <= within
                && ($0.precipProb?.mean ?? 0) >= 60 && ($0.precip?.mean ?? 1) >= 0.2
        }?.time
    }
}
