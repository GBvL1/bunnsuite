import Foundation

struct Badge: Identifiable {
    let id: String
    let title: String
    let symbol: String
    let hint: String
}

/// Small weather-event badges, earned by seeing the weather happen in any of your places.
enum Achievements {
    static let all: [Badge] = [
        Badge(id: "snow", title: "First flakes", symbol: "snowflake", hint: "Snow falling in one of your places"),
        Badge(id: "thunder", title: "Thunder bunny", symbol: "cloud.bolt.fill", hint: "A thunderstorm in one of your places"),
        Badge(id: "deepfreeze", title: "Deep freeze", symbol: "thermometer.snowflake", hint: "−10 °C or colder"),
        Badge(id: "heat", title: "Heat wave", symbol: "thermometer.sun.fill", hint: "30 °C or warmer"),
        Badge(id: "gale", title: "Gale watch", symbol: "wind", hint: "Gusts of 20 m/s or more"),
        Badge(id: "fog", title: "Lost in the fog", symbol: "cloud.fog.fill", hint: "Fog in one of your places"),
        Badge(id: "sun", title: "Sunscreen bunny", symbol: "sun.max.fill", hint: "UV index 6 or higher"),
        Badge(id: "owl", title: "Night owl", symbol: "moon.stars.fill", hint: "Check the weather between midnight and 4"),
        Badge(id: "early", title: "Early bunny", symbol: "sunrise.fill", hint: "Check the weather between 5 and 7"),
        Badge(id: "traveller", title: "Globetrotter", symbol: "map.fill", hint: "Save five places"),
        Badge(id: "warned", title: "Heeded the warning", symbol: "exclamationmark.triangle.fill", hint: "An official warning for one of your places"),
    ]
    private static let key = "badges"

    /// Which badges the current conditions earn. `hour` is the user's local hour when they opened the window;
    /// nil for background refreshes, which must not earn the time-of-day badges.
    static func earned(_ f: Forecast, warnings: [WeatherWarning], placeCount: Int, hour: Int?) -> Set<String> {
        let c = f.current
        var out: Set<String> = []
        if c.condition == .snow { out.insert("snow") }
        if c.condition == .storm { out.insert("thunder") }
        if c.condition == .fog { out.insert("fog") }
        if c.temp.mean <= -10 { out.insert("deepfreeze") }
        if c.temp.mean >= 30 { out.insert("heat") }
        if (c.gust?.mean ?? 0) >= 20 { out.insert("gale") }
        if (c.uv?.mean ?? 0) >= 6 { out.insert("sun") }
        if let hour, (0..<4).contains(hour) { out.insert("owl") }
        if let hour, (5..<7).contains(hour) { out.insert("early") }
        if placeCount >= 5 { out.insert("traveller") }
        if warnings.contains(where: { $0.level >= .yellow }) { out.insert("warned") }
        return out
    }

    /// Records new badges and returns just those, in display order.
    static func unlock(_ ids: Set<String>, into have: inout [String: Date], now: Date = Date()) -> [Badge] {
        let new = all.filter { ids.contains($0.id) && have[$0.id] == nil }
        for b in new { have[b.id] = now }
        return new
    }

    static func load() -> [String: Date] {
        (UserDefaults.standard.dictionary(forKey: key) as? [String: Double] ?? [:]).mapValues { Date(timeIntervalSince1970: $0) }
    }

    static func save(_ have: [String: Date]) {
        UserDefaults.standard.set(have.mapValues(\.timeIntervalSince1970), forKey: key)
    }
}
