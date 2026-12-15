import Foundation
import BunnSDK

/// Bunnfall's settings domain. `on` and the bunny's progress stay on this Mac (a desktop overlay is per machine); the look syncs.
enum FallData {
    static let store = Bunn.defaults(for: "fall")
    static let local: Set<String> = [Key.on, Key.bunnyMinutes, Key.tab]
    enum Key {
        static let on = "fall.on", kind = "fall.kind", second = "fall.second", amount = "fall.amount", speed = "fall.speed", size = "fall.size"
        static let wind = "fall.wind", gust = "fall.gust", sway = "fall.sway", depth = "fall.depth"
        static let settle = "fall.settle", bottom = "fall.bottom", menuBar = "fall.menuBar", all = "fall.allScreens", behind = "fall.behind"
        static let schedule = "fall.schedule", from = "fall.from", to = "fall.to"
        static let valentine = "fall.valentine", halloween = "fall.halloween", newYear = "fall.newYear"
        static let realAmount = "fall.realAmount", realWind = "fall.realWind", realPiles = "fall.realPiles"
        static let bunny = "fall.bunny", bunnySpeed = "fall.bunnySpeed", bunnyHop = "fall.bunnyHop", bunnyMinutes = "fall.bunnyMinutes"
        static let restCovered = "fall.restCovered", pauseFull = "fall.pauseFull", battery = "fall.battery", batteryLevel = "fall.batteryLevel", cap = "fall.cap"
        static let brush = "fall.brush", presets = "fall.presets", tab = "fall.tab"
    }
}

/// What the user picks: a particle kind, or Auto.
enum FallKind: String, CaseIterable, Identifiable, Codable {
    case snow, leaves, blossom, rain, carrots, party, bunnies, fireflies, dandelion, bubbles, hearts, halloween, auto
    var id: String { rawValue }
    var particle: ParticleKind? { ParticleKind(rawValue: rawValue) }
    var label: String { particle?.label ?? "Auto" }
    var symbol: String { particle?.symbol ?? "wand.and.stars" }
}

/// Everything the user can adjust, read in one go. Equatable so a change notification that changed nothing does nothing.
struct FallSettings: Equatable {
    var on = false
    var kind = FallKind.snow
    var second: FallKind?            // mixed in (never Auto)
    var amount = 1      // 0 flurry … 3 blizzard
    var speed = 1       // 0 slow … 2 fast
    var size = 1        // 0 small … 2 large
    var wind = 0        // -2 … 2, negative blows left
    var gust = 1        // 0 off … 3 strong
    var sway = 1        // 0 off … 3 lots
    var depth = true
    var settle = true
    var bottom = true
    var menuBar = false          // a drift hanging under the menu bar (in front mode)
    var allScreens = true
    var behind = false           // true: below every window, above the desktop icons
    var schedule = 0             // 0 always, 1 hours, 2 weekends, 3 only while it snows outside
    var from = 18, to = 23       // hours, for schedule 1 (may wrap past midnight)
    var valentine = true, halloween = true, newYear = true
    var realAmount = true, realWind = true, realPiles = true   // Auto follows the real weather
    var bunny = false, bunnySpeed = 1, bunnyHop = true         // the desktop bunny; speed 0 slow … 2 fast
    var restCovered = true       // behind mode: rest while a window covers the screen
    var pauseFull = true         // front mode: rest in full screen
    var battery = 0              // 0 ignore, 1 fewer flakes, 2 stop
    var batteryLevel = 20
    var cap = 1                  // flakes on big screens: 0 no cap, 1 normal, 2 low
    var brush = false

    /// Settings a preset carries: how it looks, not where it goes or when.
    struct Look: Equatable, Codable {
        var kind: FallKind, second: FallKind?, amount: Int, speed: Int, size: Int, wind: Int, gust: Int, sway: Int, depth: Bool
    }
    var look: Look {
        get { Look(kind: kind, second: second, amount: amount, speed: speed, size: size, wind: wind, gust: gust, sway: sway, depth: depth) }
        set { kind = newValue.kind; second = newValue.second; amount = newValue.amount; speed = newValue.speed; size = newValue.size
              wind = newValue.wind; gust = newValue.gust; sway = newValue.sway; depth = newValue.depth }
    }

    static func load() -> FallSettings {
        let d = FallData.store, K = FallData.Key.self
        func int(_ k: String, _ def: Int, _ r: ClosedRange<Int>) -> Int { d.object(forKey: k) == nil ? def : min(r.upperBound, max(r.lowerBound, d.integer(forKey: k))) }
        func bool(_ k: String, _ def: Bool) -> Bool { d.object(forKey: k) == nil ? def : d.bool(forKey: k) }
        var s = FallSettings()
        s.on = bool(K.on, false)
        s.kind = FallKind(rawValue: d.string(forKey: K.kind) ?? "") ?? .snow
        s.second = FallKind(rawValue: d.string(forKey: K.second) ?? "").flatMap { $0 == .auto ? nil : $0 }
        s.amount = int(K.amount, 1, 0...3); s.speed = int(K.speed, 1, 0...2); s.size = int(K.size, 1, 0...2); s.wind = int(K.wind, 0, -2...2)
        s.gust = int(K.gust, 1, 0...3); s.sway = int(K.sway, 1, 0...3); s.depth = bool(K.depth, true)
        s.settle = bool(K.settle, true); s.bottom = bool(K.bottom, true); s.menuBar = bool(K.menuBar, false)
        s.allScreens = bool(K.all, true); s.behind = bool(K.behind, false)
        s.schedule = int(K.schedule, 0, 0...3); s.from = int(K.from, 18, 0...23); s.to = int(K.to, 23, 0...23)
        s.valentine = bool(K.valentine, true); s.halloween = bool(K.halloween, true); s.newYear = bool(K.newYear, true)
        s.realAmount = bool(K.realAmount, true); s.realWind = bool(K.realWind, true); s.realPiles = bool(K.realPiles, true)
        s.bunny = bool(K.bunny, false); s.bunnySpeed = int(K.bunnySpeed, 1, 0...2); s.bunnyHop = bool(K.bunnyHop, true)
        s.restCovered = bool(K.restCovered, true); s.pauseFull = bool(K.pauseFull, true)
        s.battery = int(K.battery, 0, 0...2); s.batteryLevel = int(K.batteryLevel, 20, 5...50); s.cap = int(K.cap, 1, 0...2)
        s.brush = bool(K.brush, false)
        return s
    }

    /// Writes a preset's look into the store (the page's bindings and the controller then follow).
    static func apply(_ l: Look) {
        let d = FallData.store, K = FallData.Key.self
        d.set(l.kind.rawValue, forKey: K.kind); d.set(l.second?.rawValue ?? "", forKey: K.second)
        d.set(l.amount, forKey: K.amount); d.set(l.speed, forKey: K.speed); d.set(l.size, forKey: K.size); d.set(l.wind, forKey: K.wind)
        d.set(l.gust, forKey: K.gust); d.set(l.sway, forKey: K.sway); d.set(l.depth, forKey: K.depth)
    }
}

/// Built-in and saved looks. The saved ones are a JSON list in the (synced) store.
struct FallPreset: Codable, Equatable, Identifiable {
    var name: String
    var look: FallSettings.Look
    var id: String { name }

    static let builtIn: [FallPreset] = [
        .init(name: "Cosy evening", look: .init(kind: .snow, second: nil, amount: 1, speed: 0, size: 1, wind: 0, gust: 0, sway: 2, depth: true)),
        .init(name: "Gentle autumn", look: .init(kind: .leaves, second: nil, amount: 1, speed: 1, size: 1, wind: 1, gust: 2, sway: 2, depth: true)),
        .init(name: "Spring breeze", look: .init(kind: .blossom, second: .rain, amount: 1, speed: 1, size: 1, wind: -1, gust: 1, sway: 2, depth: true)),
        .init(name: "Blizzard", look: .init(kind: .snow, second: nil, amount: 3, speed: 2, size: 1, wind: 2, gust: 3, sway: 1, depth: true)),
        .init(name: "Summer night", look: .init(kind: .fireflies, second: nil, amount: 1, speed: 1, size: 1, wind: 0, gust: 0, sway: 0, depth: false)),
    ]
    static func saved() -> [FallPreset] {
        guard let s = FallData.store.string(forKey: FallData.Key.presets), let d = s.data(using: .utf8) else { return [] }
        return (try? JSONDecoder().decode([FallPreset].self, from: d)) ?? []
    }
    static func save(_ list: [FallPreset]) {
        if let d = try? JSONEncoder().encode(list), let s = String(data: d, encoding: .utf8) { FallData.store.set(s, forKey: FallData.Key.presets) }
    }
}

/// The ParticleLook a setting and a weather reading make. Pure, so it can be tested.
enum FallLook {
    static func make(_ s: FallSettings, kind: ParticleKind, weather: FallWeather?, fewer: Bool, area: CGFloat) -> ParticleLook {
        var amount = Double(s.amount), wind = Double(s.wind) / 2
        if s.kind == .auto, let w = weather {
            if s.realAmount, let p = w.precip, p > 0 { amount = min(3, 0.5 + p * 0.9) }
            if s.realWind, let ms = w.wind, let from = w.windFrom {
                let toward = (from + 180) * .pi / 180             // the way the wind blows
                wind = max(-1, min(1, sin(toward) * min(ms, 14) / 14 * 1.6))
            }
        }
        if fewer { amount = max(0, amount - 1) }
        let cap: Double? = [nil, 700, 350][s.cap]
        return ParticleLook(kind: kind, second: s.kind == .auto ? nil : s.second?.particle, amount: amount, speed: [0.6, 1, 1.7][s.speed], size: [0.7, 1, 1.5][s.size],
                            wind: wind, gust: Double(s.gust) / 3, sway: Double(s.sway) / 3, depth: s.depth, maxAlive: cap)
    }
}

/// What Auto knows about the weather outside.
struct FallWeather: Equatable {
    var symbol: String?
    var temp: Double?
    var wind: Double?, windFrom: Double?, precip: Double?
    var snowing: Bool { symbol?.contains("snow") ?? false }
}

/// Auto: holidays, the weather, then the season. nil = nothing falls.
enum FallAuto {
    static func pick(symbol: String?, month: Int, lat: Double, day: Int = 1, hour: Int = 12, s: FallSettings = FallSettings()) -> FallKind? {
        if s.valentine && month == 2 && day == 14 { return .hearts }
        if s.halloween && month == 10 && day == 31 { return .halloween }
        if s.newYear && ((month == 12 && day == 31 && hour >= 18) || (month == 1 && day == 1 && hour < 3)) { return .party }
        if let w = symbol {
            if w.contains("snow") { return .snow }
            if ["rain", "drizzle", "bolt", "hail", "sleet"].contains(where: w.contains) { return .rain }
        }
        let m = lat < 0 ? (month + 5) % 12 + 1 : month   // southern hemisphere: shift by six months
        switch m {
        case 12, 1, 2: return .snow
        case 3, 4, 5: return .blossom
        case 9, 10, 11: return .leaves
        default: return (hour >= 21 || hour < 5) ? .fireflies : .dandelion
        }
    }
}

/// When it may fall. A pure function of the settings, the time and the weather.
enum FallSchedule {
    static func active(_ s: FallSettings, at d: Date, snowing: Bool, calendar: Calendar = .current) -> Bool {
        switch s.schedule {
        case 1:
            let h = calendar.component(.hour, from: d)
            return s.from <= s.to ? (h >= s.from && h <= s.to) : (h >= s.from || h <= s.to)   // wraps past midnight
        case 2: return calendar.isDateInWeekend(d)
        case 3: return snowing
        default: return true
        }
    }
    /// The next moment `active` can change by itself (hours and weekends); nil when only the weather decides.
    static func nextChange(_ s: FallSettings, after d: Date, calendar: Calendar = .current) -> Date? {
        switch s.schedule {
        case 1:
            let h = calendar.component(.hour, from: d)
            let edges = [s.from, (s.to + 1) % 24]
            let next = edges.map { e -> Int in (e - h + 24) % 24 == 0 ? 24 : (e - h + 24) % 24 }.min() ?? 1
            return calendar.date(bySettingHour: calendar.component(.hour, from: d), minute: 0, second: 0, of: d)?.addingTimeInterval(Double(next) * 3600)
        case 2: return calendar.startOfDay(for: d).addingTimeInterval(86400)
        default: return nil
        }
    }
}

/// Battery rule. Pure.
enum FallBattery {
    enum Verdict { case normal, fewer, stop }
    static func verdict(mode: Int, level: Int, onBattery: Bool, threshold: Int) -> Verdict {
        guard mode > 0, onBattery, level <= threshold else { return .normal }
        return mode == 2 ? .stop : .fewer
    }
}
