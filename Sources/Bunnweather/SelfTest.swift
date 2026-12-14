import Foundation
import BunnSDK

/// `.build/Bunnsuite --selftest` — no XCTest without Xcode.
enum SelfTest {
    static func check(_ ok: Bool, _ what: String) {
        if !ok { print("FAIL: \(what)"); exit(1) }
    }

    static func run() {
        Bunn.check = check
        check(Uninstall.leftovers.allSatisfy { $0.path.contains("app.bunnsuite") || $0.path.hasSuffix("Application Support/Bunnsuite") }, "uninstall only touches Bunnsuite's own folders")
        check(UpgradeNote.oldApps.keys.allSatisfy { $0 != "app.bunnsuite" }, "upgrade never targets itself")
        check(SourcePrefs.canSwitchOff(.gfs, []), "a source can go off while others remain")
        check(!SourcePrefs.canSwitchOff(.smhi, ["ecmwf", "gfs", "icon", "metno"]), "the last forecast source stays on")
        check(SourcePrefs.canSwitchOff(.air, ["ecmwf", "gfs", "icon", "metno"]), "extras can always go off")
        check(SourcePrefs.skipOpenMeteo(["ecmwf", "gfs", "icon"]) && !SourcePrefs.skipOpenMeteo(["ecmwf", "gfs"]), "open-meteo skipped only when all three models are off")
        func covers(_ id: String, _ q: String) -> Bool { Coverage.sources.first { $0.id == id }.map { Coverage.matches($0, q) } ?? false }
        check(covers("smhi", "oslo") && covers("entur", "Oslo") && !covers("sl", "oslo"), "coverage search: Oslo")
        check(covers("transitous", "japan") && !covers("entur", "japan") && covers("ecmwf", "japan"), "coverage search: Japan, worldwide sources always match")
        check(covers("smhi", "tromso") && covers("opendata", "zurich"), "coverage search ignores accents")
        check(!covers("smhi", "edinburgh") && !covers("warnings", "london"), "coverage search: outside the area")
        let builtIn = ["weather", "planner", "clock"], all = builtIn + ["commute", "pictureSwap"]   // the rail logic is pure; fixed ids keep it independent of what loaded
        check(RailOrder.resolve("", available: all) == all, "default rail order")
        check(RailOrder.resolve("clock,weather,clock,nope", available: all).prefix(2) == ["clock", "weather"] && Set(RailOrder.resolve("clock,weather", available: all)) == Set(all) && RailOrder.resolve("clock,weather,clock", available: all).count == all.count, "saved rail order: no dupes, none lost")
        check(RailOrder.resolve("commute,clock", available: builtIn) == ["clock", "weather", "planner"], "rail drops an app that is no longer installed")
        check(RailOrder.move(all, from: 0, to: 2) == ["planner", "clock", "weather", "commute", "pictureSwap"], "rail move down")
        check(RailOrder.move(all, from: 3, to: 1)[1] == "commute" && RailOrder.move(all, from: 3, to: 1).first == "weather", "rail move up")
        check(SuiteApp.allCases.allSatisfy { SuiteApp.from(url: URL(string: "bunnsuite://\($0.rawValue)")!) == $0 }, "suite links open every built-in app")
        check(SuiteApp.from(url: URL(string: "https://clock")!) == nil && Suite.host(URL(string: "https://store")!) == nil && Suite.host(URL(string: "bunnsuite://Store")!) == "store", "suite links ignore other URLs")
        StoreTests.run()
        // Downloaded apps run their own checks when one is installed or listed in BUNN_PLUGINS (a folder of unpacked apps).
        MainActor.assumeIsolated { ModuleRegistry.shared.runAllTests() }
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
        let d9 = ISO8601DateFormatter().date(from: "2026-12-09T12:00:00Z")!
        func json(_ s: String) -> Any { try! JSONSerialization.jsonObject(with: Data(s.utf8)) }
        let ring = "[[17,59],[19,59],[19,60],[17,60],[17,59]]", hole = "[[17.8,59.6],[18.4,59.6],[18.4,59.8],[17.8,59.8],[17.8,59.6]]"
        func smhiSample(_ coords: String, type: String = "Polygon", end: String = "2026-12-10T15:00:00.332Z") -> [[String: Any]] {
            json("""
            [{"event":{"en":"Snow"},"warningAreas":[{"id":7,"approximateStart":"2026-12-10T01:00:00.982Z","approximateEnd":"\(end)",
            "warningLevel":{"code":"YELLOW"},"eventDescription":{"en":"Snow"},
            "descriptions":[{"title":{"code":"INCIDENT"},"text":{"en":"Heavy snowfall."}}],
            "area":{"geometry":{"type":"\(type)","coordinates":\(coords)}}}]}]
            """) as! [[String: Any]]
        }
        let inStockholm = Warnings.smhi(smhiSample("[\(ring)]"), lat: 59.33, lon: 18.07, now: d9)
        check(inStockholm.count == 1 && inStockholm[0].level == .yellow && inStockholm[0].title == "Snow" && inStockholm[0].detail == "Heavy snowfall."
              && inStockholm[0].end != nil, "smhi warning inside polygon")
        check(Warnings.smhi(smhiSample("[\(ring)]"), lat: 55.6, lon: 13, now: d9).isEmpty, "smhi warning outside polygon")
        check(Warnings.smhi(smhiSample("[\(ring),\(hole)]"), lat: 59.7, lon: 18.1, now: d9).isEmpty, "smhi polygon hole")
        check(Warnings.smhi(smhiSample("[[\(ring)]]", type: "MultiPolygon"), lat: 59.33, lon: 18.07, now: d9).count == 1, "smhi multipolygon")
        check(Warnings.smhi(smhiSample("[\(ring)]", end: "2026-12-08T15:00:00Z"), lat: 59.33, lon: 18.07, now: d9).isEmpty, "ended warning dropped")
        let met = Warnings.met(json("""
            {"features":[{"when":{"interval":["2026-12-09T18:00:00+00:00","2026-12-10T20:00:00+00:00"]},
            "properties":{"id":"x1","awareness_level":"3; orange; Severe","eventAwarenessName":"Snow","description":"25 cm."}}]}
            """) as! [String: Any], now: d9)
        check(met.count == 1 && met[0].level == .orange && met[0].title == "Snow" && met[0].source == "MET Norway", "met alert parse")
        check(Warnings.met(["features": []], now: d9).isEmpty, "no met alerts")
        func day(_ date: Date, _ hi: Double, _ lo: Double, _ c: Condition, prob: Double?) -> DayPoint {
            DayPoint(date: date, high: hi, low: lo, condition: c, precipProb: prob)
        }
        let stoz = TimeZone(identifier: "Europe/Stockholm")!
        var stoCal = Calendar(identifier: .gregorian); stoCal.timeZone = stoz
        let today0 = stoCal.startOfDay(for: d9), tomorrow0 = stoCal.date(byAdding: .day, value: 1, to: today0)!
        let bf = Aggregator.combine([SourceForecast(source: "a", current: HourPoint(time: d9, temp: 0, condition: .snow), hourly: [],
                                                    daily: [day(today0, 1, -3, .cloudy, prob: 10), day(tomorrow0, 0, -4, .snow, prob: 80)])], statuses: [], now: d9)!
        let brief = Nudge.briefingText(bf, tz: stoz, place: "Stockholm", fire: tomorrow0.addingTimeInterval(7 * 3600))
        check(brief?.body == "Snow, 0° / -4°. 80% chance of snow. Boots and a warm scarf." && brief?.title == "Good morning · Stockholm", "briefing text")
        check(Nudge.briefingText(bf, tz: stoz, place: "x", fire: tomorrow0.addingTimeInterval(5 * 86400)) == nil, "briefing without a forecast day")
        let eve = Nudge.eveningText(bf, tz: stoz, place: "Stockholm", fire: today0.addingTimeInterval(20 * 3600), fahrenheit: false)
        check(eve?.body == "About the same as today · snow, 0° / -4° · boots and a warm scarf" && eve?.title == "Tomorrow · Stockholm", "evening text")
        check(Nudge.eveningText(bf, tz: stoz, place: "x", fire: tomorrow0.addingTimeInterval(20 * 3600), fahrenheit: false) == nil, "evening without a day after")
        // Personal comfort, holiday hats and the best-time window.
        let cool = Aggregator.combine([SourceForecast(source: "a", current: HourPoint(time: d9, temp: 5, condition: .cloudy), hourly: [], daily: [day(today0, 6, 2, .cloudy, prob: 0)])], statuses: [], now: d9)!
        check(Outfit.of(cool, tz: stoz, offset: 0, now: d9).verdict.hasPrefix("Warm jacket"), "outfit, no offset")
        check(Outfit.of(cool, tz: stoz, offset: 8, now: d9).verdict.hasPrefix("Light jacket"), "outfit, runs warm")
        check(Outfit.of(cool, tz: stoz, offset: -4, now: d9).wear == [.scarf], "outfit, runs cold")
        var gcal = Calendar(identifier: .gregorian); gcal.timeZone = stoz
        func on(_ y: Int, _ m: Int, _ d: Int) -> Date { gcal.date(from: DateComponents(year: y, month: m, day: d, hour: 12))! }
        check(Outfit.festive(on(2026, 12, 13), calendar: gcal) == .candleCrown && Outfit.festive(on(2026, 12, 25), calendar: gcal) == .santaHat
              && Outfit.festive(on(2026, 12, 31), calendar: gcal) == .partyHat && Outfit.festive(on(2027, 1, 1), calendar: gcal) == .partyHat, "festive days")
        check(Outfit.festive(on(2026, 6, 19), calendar: gcal) == .wreath && Outfit.festive(on(2026, 6, 20), calendar: gcal) == nil && Outfit.festive(on(2026, 12, 9), calendar: gcal) == nil, "midsummer is the Friday, other days plain")
        check(Outfit.of(cool, tz: stoz, offset: -4, now: on(2026, 12, 25)).wear == [.scarf, .santaHat], "holiday hat on top")
        func hp(_ h: Int, _ t: Double, wet: Bool = false) -> HourPoint {
            HourPoint(time: today0.addingTimeInterval(Double(h) * 3600), temp: t, feelsLike: t, condition: wet ? .rain : .clear,
                      precipProb: wet ? 90 : 0, wind: 2, gust: 4, windDir: 0, humidity: 50)
        }
        let dry = Aggregator.combine([SourceForecast(source: "a", current: hp(8, 14), hourly: [hp(9, 14), hp(10, 15, wet: true), hp(11, 15), hp(12, 16), hp(13, 15, wet: true)],
                                                     daily: [day(today0, 16, 10, .clear, prob: 0)])], statuses: [], now: today0.addingTimeInterval(8 * 3600))!
        let slot = BestTime.of(dry, tz: stoz, activity: .walk, now: today0.addingTimeInterval(8 * 3600), offset: 0)
        check(slot?.start == today0.addingTimeInterval(11 * 3600) && slot?.end == today0.addingTimeInterval(13 * 3600), "best walk window skips the wet hours")
        check(BestTime.of(dry, tz: stoz, activity: .walk, now: today0.addingTimeInterval(14 * 3600), offset: 0) == nil, "no window left today")
        check(Outfit.walk(Outfit(wear: [.umbrella, .scarf, .boots], verdict: "")) == [.tuxedo, .umbrella, .boots] && Outfit.walk(nil) == [.tuxedo], "commute bunny gear")
        var diary = DiaryFile()
        let snowDay = Aggregator.combine([SourceForecast(source: "a", current: HourPoint(time: d9, temp: -1, condition: .snow), hourly: [], daily: [day(today0, 0, -3, .snow, prob: 90)])], statuses: [], now: d9)!
        let first = Diary.badges(snowDay, tz: stoz, place: "Stockholm", file: &diary, now: d9)
        check(Set(first.map(\.id)) == ["firstSnow-2026", "firstFrost-2026"], "diary: first snow and frost")
        check(Diary.badges(snowDay, tz: stoz, place: "Stockholm", file: &diary, now: d9).isEmpty, "diary: no repeat badge")
        var rainy = DiaryFile()
        for back in 1...4 { rainy.log[String(format: "2026-12-%02d", 9 - back)] = "rain" }
        let wet = Aggregator.combine([SourceForecast(source: "a", current: HourPoint(time: d9, temp: 5, condition: .rain), hourly: [], daily: [day(today0, 6, 3, .rain, prob: 90)])], statuses: [], now: d9)!
        check(Diary.badges(wet, tz: stoz, place: "x", file: &rainy, now: d9).contains { $0.id.hasPrefix("rainStreak") }, "diary: five rainy days")
        let tbl = History.table(times: ["2001-06-10", "2002-06-10", "2001-06-11", "2001-06-12", "2001-12-31", "2002-01-02"],
                                highs: [10, 20, 30, nil, 0, 4])
        check(tbl["06-10"] == 15 && tbl["06-11"] == 30 && tbl["06-12"] == nil, "normals table")
        check(History.normal(tbl, month: 6, day: 10) == 22.5, "normal widens to the neighbouring days")
        check(History.normal(tbl, month: 1, day: 1) == 2, "normal wraps over New Year")
        check(History.normal(tbl, month: 3, day: 1) == nil, "no data, no normal")
        check(History.line(today: 5, History(yesterdayHigh: 2, normalHigh: 1), fahrenheit: false) == "3° warmer than yesterday · 4° above normal", "history line")
        check(History.line(today: 1, History(yesterdayHigh: 1.2, normalHigh: 4), fahrenheit: false) == "Same as yesterday · 3° below normal", "history line, same and below")
        check(History.line(today: 1, History(yesterdayHigh: nil, normalHigh: nil), fahrenheit: true) == nil, "history line without data")
        check(Ensemble.percentile([1, 2, 3, 4, 5], 0.5) == 3 && Ensemble.percentile([0, 10], 0.1) == 1 && Ensemble.percentile([7], 0.9) == 7, "percentile")
        let ens = Ensemble.parse(json("""
            {"hourly":{"time":["2026-12-09T12:00"],"temperature_2m":[1],"temperature_2m_member01":[2],"temperature_2m_member02":[3],
            "temperature_2m_member03":[4],"temperature_2m_member04":[5],"precipitation":[0],"precipitation_member01":[0.5],
            "precipitation_member02":[0.2],"precipitation_member03":[0.1],"precipitation_member04":[null]}}
            """) as! [String: Any])
        check(ens?.members == 5 && ens?.hours.first?.mid == 3 && abs((ens?.hours.first?.rainShare ?? 0) - 0.5) < 1e-9, "ensemble parse")
        check(Ensemble.parse(["hourly": ["time": ["2026-12-09T12:00"], "temperature_2m": [1]]]) == nil, "too few runs, no band")
        let trackTimes = (0..<72).map { String(format: "2026-12-0%d", 2 + $0 / 24) + String(format: "T%02d:00", $0 % 24) }
        func col(_ v: Double) -> [Double] { Array(repeating: v, count: 72) }
        let trackJSON: [String: Any] = ["hourly": ["time": trackTimes, "temperature_2m": col(10), "temperature_2m_previous_day1": col(11),
                                                    "temperature_2m_previous_day2": col(8), "temperature_2m_previous_day3": col(13)]]
        let rec = TrackRecord.parse(trackJSON, now: d9)
        check(rec?.error[1] == 1 && rec?.error[2] == 2 && rec?.error[3] == 3, "track record error by lead day")
        check(rec?.line(fahrenheit: false) == "Last 7 days here: off by 1.0° a day ahead, 3.0° three days ahead", "track record line")
        check(TrackRecord.parse(trackJSON, now: d9.addingTimeInterval(-6 * 86400)) == nil, "too little history, no record")
        func marineJSON(lat: Double, lon: Double, wave: String) -> [String: Any] {
            json("""
            {"latitude":\(lat),"longitude":\(lon),"hourly":{"time":["2026-12-09T11:00","2026-12-09T12:00","2026-12-09T13:00","2026-12-09T18:00"],
            "wave_height":\(wave),"wave_period":[3.0,3.6,3.5,4.0],"sea_surface_temperature":[3.3,3.4,3.4,3.5]}}
            """) as! [String: Any]
        }
        let sea = Marine.parse(marineJSON(lat: 59.125, lon: 18.208, wave: "[0.1,0.2,0.3,0.8]"), lat: 59.33, lon: 18.07, now: d9)
        check(sea?.waveHeight == 0.2 && sea?.peakHeight == 0.8 && sea?.seaTemp == 3.4 && (sea?.distanceKm ?? 0) > 20 && (sea?.distanceKm ?? 99) < 26, "marine parse")
        check(Marine.parse(marineJSON(lat: 52.54, lon: 13.37, wave: "[null,null,null,null]"), lat: 52.52, lon: 13.4, now: d9) == nil, "inland has no sea card")
        check(Marine.parse(marineJSON(lat: 58.0, lon: 18.2, wave: "[0.1,0.2,0.3,0.8]"), lat: 59.33, lon: 18.07, now: d9) == nil, "sea point too far away")
        let tripF = Aggregator.combine([SourceForecast(source: "a", current: HourPoint(time: d9, temp: 0, condition: .clear),
                                                       hourly: [HourPoint(time: d9.addingTimeInterval(3600), temp: 1, condition: .clear),
                                                                HourPoint(time: d9.addingTimeInterval(7 * 3600), temp: 7, condition: .rain)], daily: [])], statuses: [], now: d9)!
        check(Trip.hour(in: tripF, near: d9.addingTimeInterval(6 * 3600))?.temp.mean == 7, "trip picks the nearest hour")
        check(Trip.hour(in: tripF, near: d9.addingTimeInterval(20 * 3600)) == nil, "trip beyond the forecast has no answer")
        func pl(_ lat: Double, _ lon: Double) -> Place { Place(name: "x", region: "", lat: lat, lon: lon) }
        check(Radar.covers(pl(59.33, 18.07)) && Radar.covers(pl(59.91, 10.75)) && Radar.covers(pl(60.17, 24.94)), "radar covers Stockholm, Oslo, Helsinki")
        check(!Radar.covers(pl(48.86, 2.35)) && !Radar.covers(pl(64.1, -21.9)), "radar does not cover Paris or Reykjavik")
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
            print("  warnings: \(r.warnings.map { "\($0.level.label) \($0.title) [\($0.source)]" })")
            print("  history: \(r.history.map { "yesterday high \($0.yesterdayHigh.map { String(format: "%.1f", $0) } ?? "–"), normal high \($0.normalHigh.map { String(format: "%.1f", $0) } ?? "–")" } ?? "none"); \(r.history.flatMap { History.line(today: r.forecast.daily.first?.high.mean ?? 0, $0, fahrenheit: false) } ?? "")")
            print("  ensemble: \(r.ensemble.map { "\($0.members) runs, \($0.hours.count) h, first hour \(String(format: "%.1f", $0.hours[0].low))..\(String(format: "%.1f", $0.hours[0].high))°, rain share \($0.hours[0].rainShare)" } ?? "none")")
            print("  track: \(r.track?.line(fahrenheit: false) ?? "none")")
            print("  marine: \(r.marine.map { String(format: "waves %.1f m, peak %.1f m, sea %@, %.0f km away", $0.waveHeight, $0.peakHeight, $0.seaTemp.map { String(format: "%.1f°", $0) } ?? "–", $0.distanceKm) } ?? "none")")
            print("  nowcast: \(r.nowcast.map { "\($0.source), \($0.steps.count) steps, \($0.line(Date()) ?? "dry")" } ?? "none")")
            for s in f.sources { print("  \(s.name): \(s.currentTemp.map { String(format: "%.1f°", $0) } ?? s.note ?? "-")") }
        }
    }
}
