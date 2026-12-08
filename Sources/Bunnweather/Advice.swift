import Foundation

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
    var accessory: BunnyAccessory
    var verdict: String

    static func of(_ f: Forecast, tz: TimeZone) -> Outfit {
        let hours = [f.current] + f.hourly.prefix(12)
        func feels(_ h: AvgHour) -> Double { h.feelsLike?.mean ?? h.temp.mean }
        let coldest = hours.map(feels).min()!

        if let h = hours.first(where: { wet($0, prob: 50, mm: 0.5) }) {
            let when = h.time == f.current.time ? "now" : "from \(clock(h.time, tz))"
            return Outfit(accessory: .umbrella, verdict: "\(h.condition == .snow ? "Snow" : "Umbrella") \(when) · feels like \(deg(coldest))")
        }
        if coldest < 2 { return Outfit(accessory: .scarf, verdict: "Scarf and warm layers · down to \(deg(coldest))") }
        if let h = hours.max(by: { ($0.uv?.mean ?? 0) < ($1.uv?.mean ?? 0) }), let uv = h.uv?.mean, uv >= 6 {
            return Outfit(accessory: .sunglasses, verdict: "Sunglasses and sunscreen · UV \(Int(uv.rounded())) at \(clock(h.time, tz))")
        }
        if f.current.condition == .clear && feels(f.current) >= 18 {
            return Outfit(accessory: .boater, verdict: "Light clothes and a sun hat")
        }
        let layer = coldest < 10 ? "Warm jacket" : coldest < 17 ? "Light jacket" : "T-shirt weather"
        return Outfit(accessory: .none, verdict: "\(layer) · down to \(deg(coldest))")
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
