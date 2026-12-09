import Foundation

/// `.build/Bunnweather --selftest` — no XCTest without Xcode.
enum SelfTest {
    static func check(_ ok: Bool, _ what: String) {
        if !ok { print("FAIL: \(what)"); exit(1) }
    }

    static func run() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        func src(_ name: String, _ temp: Double, _ c: Condition, dir: Double) -> SourceForecast {
            let p = HourPoint(time: now.addingTimeInterval(3600), temp: temp, feelsLike: nil, condition: c,
                              precipProb: nil, wind: 4, gust: nil, windDir: dir, humidity: nil)
            return SourceForecast(source: name, current: p, hourly: [p], daily: [])
        }
        let f = Aggregator.combine([src("a", 1, .snow, dir: 350), src("b", 2, .snow, dir: 10), src("c", 6, .clear, dir: 0)],
                                   statuses: [], now: now)!
        check(f.current.temp.mean == 2, "median temperature")
        check(Aggregator.avg([1, 2, 4, 10])!.mean == 3, "even-count median")
        check(f.current.temp.spread == 5, "spread")
        check(f.current.condition == .snow, "majority condition")
        check(f.current.windDir! < 1 || f.current.windDir! > 359, "circular wind direction")
        check(f.current.gust == nil, "missing values stay missing")
        check(f.hourly.count == 1 && f.hourly[0].temp.count == 3, "hourly merge")
        check(majority([.clear, .rain]) == .rain, "tie goes to severe")
        func nc(_ rates: [Double]) -> Nowcast {
            Nowcast(steps: rates.enumerated().map { .init(time: now.addingTimeInterval(Double($0.offset) * 300), rate: $0.element) }, source: "t")
        }
        check(nc([0, 0, 0.5, 0.5, 0, 0]).line(now) == "Rain starts in 10 min", "nowcast start")
        check(nc([1, 1, 0, 0, 0, 0]).line(now) == "Rain stops in 10 min", "nowcast stop")
        check(nc([0, 0, 0.05, 0, 0, 0]).line(now) == nil, "nowcast drizzle below threshold stays quiet")
        check(nc([1, 1, 1, 1, 1, 1]).line(now) == "Rain for at least the next 2 hours", "nowcast keeps raining")
        check(nc([0, 0, 0, 0]).rainStart(now.addingTimeInterval(400)) == nil && nc([]).line(now) == nil, "nowcast dry and empty")
        let extra = Aggregator.hour([HourPoint(time: now, temp: 1, condition: .clear, freezingLevel: 100, cape: 0),
                                     HourPoint(time: now, temp: 1, condition: .clear, freezingLevel: 300, cape: 500),
                                     HourPoint(time: now, temp: 1, condition: .clear, freezingLevel: 900, cape: 100)], at: now)!
        check(extra.freezingLevel?.mean == 300 && extra.cape?.mean == 100, "freezing level and cape median")
        check(Aggregator.combine([], statuses: [], now: now) == nil, "no sources → no forecast")
        check(Condition(wmo: 75) == .snow && MetNorway.condition("heavysleet") == .rain && SMHI.condition(26) == .snow, "code maps")
        let sto = TimeZone(identifier: "Europe/Stockholm")!
        let dec8 = ISO8601DateFormatter().date(from: "2026-12-08T12:00:00Z")!
        let sun = Sun.times(day: dec8, tz: sto, lat: 59.33, lon: 18.07)!
        check(abs(sun.rise.timeIntervalSince(ISO8601DateFormatter().date(from: "2026-12-08T07:28:00Z")!)) < 300, "sunrise")
        check(abs(sun.set.timeIntervalSince(ISO8601DateFormatter().date(from: "2026-12-08T13:50:00Z")!)) < 300, "sunset")
        check(Sun.times(day: dec8, tz: sto, lat: 78, lon: 15) == nil, "polar night")
        check(Units.temp(100, fahrenheit: true) == 212 && Units.temp(-40, fahrenheit: true) == -40, "fahrenheit")
        check(Units.wind(10, unit: "kmh") == 36 && abs(Units.wind(10, unit: "mph") - 22.37) < 0.01, "wind units")
        let full = Moon.phase(ISO8601DateFormatter().date(from: "2026-12-24T01:28:00Z")!)
        check(abs(full - 0.5) < 0.04 && Moon.name(full) == "Full moon", "moon phase")
        check(f.allHours.count == 1, "all hours kept")
        check(Pollen.level(0) == "None" && Pollen.level(100) == "High", "pollen levels")
        check(Breed.of("a") == Breed.of("a"), "stable breed")
        func fc(_ temps: [Double], now c: Condition = .clear, rainProb: Double? = nil, uv: Double? = nil) -> Forecast {
            let srcs = temps.enumerated().map { i, t in
                let cur = HourPoint(time: now, temp: t, condition: c, uv: uv)
                let next = HourPoint(time: now.addingTimeInterval(3600), temp: t, condition: c, precipProb: rainProb, uv: uv)
                return SourceForecast(source: "\(i)", current: cur, hourly: [next], daily: [])
            }
            return Aggregator.combine(srcs, statuses: [], now: now)!
        }
        check(Confidence.of(fc([10, 11])) == .sure && Confidence.of(fc([10, 13])) == .fairly && Confidence.of(fc([10, 16])) == .unsure, "confidence")
        check(Confidence.of(fc([10])) == nil, "one model has no confidence")
        check(Outfit.of(fc([10], rainProb: 80), tz: sto).wear.contains(.umbrella), "umbrella")
        check(Outfit.of(fc([-5]), tz: sto).wear == [.scarf, .beanie, .mittens], "scarf")
        check(Outfit.of(fc([20], uv: 7), tz: sto).wear.contains(.sunglasses), "sunglasses")
        check(Outfit.rainSoon(fc([10], rainProb: 80)) == now.addingTimeInterval(3600), "rain soon")
        check(Outfit.rainSoon(fc([10], rainProb: 20)) == nil, "dry stays quiet")
        check(Outfit.rainSoon(fc([10], now: .rain, rainProb: 80)) == nil, "already raining stays quiet")
        let store = PlacesStore()
        let saved = store.places
        store.places = ["a", "b", "c"].map { Place(name: $0, region: "", lat: 0, lon: 0) }
        store.move(store.places[0].id, to: 2)
        check(store.places.map(\.name) == ["b", "c", "a"], "move down")
        store.move(store.places[2].id, to: 0)
        check(store.places.map(\.name) == ["a", "b", "c"], "move up")
        store.places = saved   // the store saves on change; put the user's list back
        print("selftest ok")
    }

    /// `--live` — one real fetch, printing what each source said.
    static func live() async {
        for p in [PlacesStore.stockholm, Place(name: "Paris", region: "France", lat: 48.85, lon: 2.35)] {
            guard let r = await WeatherService.load(p) else { print("\(p.name): all sources failed"); continue }
            let f = r.forecast
            print("\(p.name): median \(String(format: "%.1f", f.current.temp.mean))°, \(f.current.condition.label), hours \(f.hourly.count), days \(f.daily.count)")
            print("  UV \(f.current.uv?.mean ?? -1), pressure \(f.current.pressure?.mean ?? -1), visibility \(f.current.visibility?.mean ?? -1), AQI \(r.air?.europeanAQI ?? -1)")
            print("  nowcast: \(r.nowcast.map { "\($0.source), \($0.steps.count) steps, \($0.line(Date()) ?? "dry")" } ?? "none")")
            for s in f.sources { print("  \(s.name): \(s.currentTemp.map { String(format: "%.1f°", $0) } ?? s.note ?? "-")") }
        }
    }
}
