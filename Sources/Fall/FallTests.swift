import AppKit
import QuartzCore
import BunnSDK

@MainActor enum FallTests {
    static func run(_ check: (Bool, String) -> Void) {
        // Auto: weather first, then season, mirrored in the south.
        check(FallAuto.pick(symbol: "cloud.snow.fill", month: 7, lat: 50) == .snow, "fall: snow weather gives snow")
        check(FallAuto.pick(symbol: "cloud.bolt.rain.fill", month: 1, lat: 50) == .rain, "fall: rain weather gives rain")
        check(FallAuto.pick(symbol: "sun.max.fill", month: 10, lat: 59) == .leaves && FallAuto.pick(symbol: nil, month: 4, lat: 59) == .blossom, "fall: autumn leaves, spring blossom")
        check(FallAuto.pick(symbol: nil, month: 7, lat: 59) == .dandelion && FallAuto.pick(symbol: nil, month: 7, lat: -33) == .snow, "fall: summer dandelion, southern winter snows")

        // Piles are made of what falls.
        check(ParticleKind.allCases.filter(\.settles).allSatisfy { BunnParticles.pileTile($0) != nil } && BunnParticles.pileTile(.rain) == nil, "fall: every settling kind has a pile picture")

        // Where snow lands: the window with the highest top over each column, else the ground.
        let wA = CGRect(x: 0, y: 100, width: 100, height: 300), wB = CGRect(x: 50, y: 40, width: 100, height: 100)   // B is higher (smaller y)
        check(FallGeometry.landing(xs: [25, 75, 125, 200], windows: [wA, wB]) == [0, 1, 1, -1], "fall: the highest window catches the snow, else the ground")
        check(FallGeometry.landing(xs: [75], windows: [wA, CGRect(x: 50, y: 100, width: 100, height: 100)]) == [0], "fall: the frontmost wins a tie")
        // Pile profile: only columns that catch grow, edges stay low, nothing passes the cap, melting empties.
        var prof = [CGFloat](repeating: 0, count: 20)
        for _ in 0..<400 { FallGeometry.settle(&prof, catching: (0..<20).map { $0 < 10 }, rate: 0.5, cap: 18, seed: 7) }
        check(prof[5] > 8 && prof[10...].allSatisfy { $0 == 0 }, "fall: only columns that catch snow grow")
        check(prof.max()! <= 18 && prof[0] <= 3.01 && prof[9] <= 3.01, "fall: the edge stays low and the cap holds")
        check(Set(prof[2..<8].map { ($0 * 10).rounded() }).count > 1, "fall: a pile is uneven")
        for _ in 0..<400 { FallGeometry.settle(&prof, catching: [], rate: -0.5, cap: 18, seed: 7) }
        check(prof.allSatisfy { $0 == 0 }, "fall: a pile melts away")
        // Windows block flakes: the mask appears with blockers and goes without.
        let bc = ParticleCanvas(frame: NSRect(x: 0, y: 0, width: 400, height: 300)); bc.show(ParticleLook(kind: .snow)); bc.layout()
        bc.blockers = [CGRect(x: 100, y: 50, width: 100, height: 100)]
        check(bc.layer?.sublayers?.first?.mask != nil, "fall: a window blocks the snow")
        bc.blockers = []
        check(bc.layer?.sublayers?.first?.mask == nil, "fall: no windows, no mask")

        // Behind sits under normal windows, in front sits over them; the setting round-trips.
        check(FallController.level(behind: true) < .normal && FallController.level(behind: false) > .normal, "fall: behind is under windows, in front is over them")
        let bd = FallData.store, oldB = bd.object(forKey: FallData.Key.behind)
        bd.set(true, forKey: FallData.Key.behind)
        check(FallSettings.load().behind, "fall: behind setting is read")
        if let oldB { bd.set(oldB, forKey: FallData.Key.behind) } else { bd.removeObject(forKey: FallData.Key.behind) }

        // Every kind makes cells (the SDK engine); rest makes none; a mix has both kinds' cells; gust adds a push animation.
        let e = CAEmitterLayer()
        for k in ParticleKind.allCases {
            BunnParticles.configure(e, size: CGSize(width: 800, height: 500), look: ParticleLook(kind: k))
            check((e.emitterCells?.count ?? 0) > 0, "fall: \(k.label) has particles")
        }
        BunnParticles.configure(e, size: CGSize(width: 800, height: 500), look: nil)
        check(e.emitterCells == nil, "fall: rest has no particles")
        BunnParticles.configure(e, size: CGSize(width: 800, height: 500), look: ParticleLook(kind: .snow))
        let one = e.emitterCells?.count ?? 0
        BunnParticles.configure(e, size: CGSize(width: 800, height: 500), look: ParticleLook(kind: .snow, second: .leaves, gust: 1))
        check((e.emitterCells?.count ?? 0) > one && e.animationKeys()?.isEmpty == false, "fall: a mix has both, gusts animate")
        BunnParticles.configure(e, size: CGSize(width: 800, height: 500), look: ParticleLook(kind: .snow, depth: true))
        check((e.emitterCells?.count ?? 0) == one * 2, "fall: depth adds a far layer")
        check(BunnParticles.alive(.snow, ParticleLook(kind: .snow, amount: 3, maxAlive: 100), area: 4_000_000) <= 100, "fall: big displays are capped")

        // The snow stops at the Dock: the emitter's clip starts `floor` above the bottom edge.
        let cv = ParticleCanvas(frame: NSRect(x: 0, y: 0, width: 1000, height: 800)); cv.floor = 100; cv.show(ParticleLook(kind: .snow)); cv.layout()
        check(cv.layer?.sublayers?.first?.frame == CGRect(x: 0, y: 100, width: 1000, height: 700), "fall: snow stops at the Dock")

        // Auto: holidays, then weather, then the season; and the summer night.
        check(FallAuto.pick(symbol: nil, month: 2, lat: 50, day: 14) == .hearts && FallAuto.pick(symbol: nil, month: 10, lat: 50, day: 31) == .halloween, "fall: holidays")
        var noHol = FallSettings(); noHol.halloween = false
        check(FallAuto.pick(symbol: nil, month: 10, lat: 50, day: 31, s: noHol) == .leaves, "fall: a holiday can be switched off")
        check(FallAuto.pick(symbol: nil, month: 7, lat: 50, day: 3, hour: 23) == .fireflies && FallAuto.pick(symbol: nil, month: 7, lat: 50, day: 3, hour: 13) == .dandelion, "fall: summer night fireflies, day dandelion")

        // Schedule: hours wrap past midnight, weekends, only when snowing.
        var sc = FallSettings(); sc.schedule = 1; sc.from = 22; sc.to = 6
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
        func at(_ h: Int, day: Int = 2) -> Date { cal.date(from: DateComponents(year: 2026, month: 3, day: day, hour: h))! }   // 2 March 2026 is a Monday
        check(FallSchedule.active(sc, at: at(23), snowing: false, calendar: cal) && FallSchedule.active(sc, at: at(3), snowing: false, calendar: cal) && !FallSchedule.active(sc, at: at(12), snowing: false, calendar: cal), "fall: hours wrap past midnight")
        sc.schedule = 2
        check(!FallSchedule.active(sc, at: at(12), snowing: false, calendar: cal) && FallSchedule.active(sc, at: at(12, day: 7), snowing: false, calendar: cal), "fall: weekends only")
        sc.schedule = 3
        check(FallSchedule.active(sc, at: at(12), snowing: true, calendar: cal) && !FallSchedule.active(sc, at: at(12), snowing: false, calendar: cal), "fall: only while it snows")

        // Battery, brush, weather-true look, bunny stages.
        check(FallBattery.verdict(mode: 2, level: 10, onBattery: true, threshold: 20) == .stop && FallBattery.verdict(mode: 1, level: 10, onBattery: true, threshold: 20) == .fewer
              && FallBattery.verdict(mode: 2, level: 10, onBattery: false, threshold: 20) == .normal && FallBattery.verdict(mode: 2, level: 50, onBattery: true, threshold: 20) == .normal, "fall: battery rule")
        check(FallBrush.hits(point: CGPoint(x: 50, y: 100), speed: 900, edgeY: 104, height: 8, xs: 0...200) && !FallBrush.hits(point: CGPoint(x: 50, y: 100), speed: 100, edgeY: 104, height: 8, xs: 0...200)
              && !FallBrush.hits(point: CGPoint(x: 50, y: 300), speed: 900, edgeY: 104, height: 8, xs: 0...200), "fall: a quick sweep along a pile brushes it off")
        var au = FallSettings(); au.kind = .auto
        let heavy = FallLook.make(au, kind: .rain, weather: FallWeather(symbol: "cloud.rain.fill", temp: 8, wind: 10, windFrom: 270, precip: 5), fewer: false, area: 0)
        check(heavy.amount > 2 && heavy.wind > 0, "fall: Auto follows heavy rain and a westerly wind (blows east)")
        check(FallBunny.stage(minutes: 0, speed: 1) == 0 && FallBunny.stage(minutes: 25, speed: 1) == 2 && FallBunny.stage(minutes: 999, speed: 1) == FallBunny.stages, "fall: the snow bunny is built in stages")

        // Presets: the built-in ones are distinct and a saved one restores every look.
        check(Set(FallPreset.builtIn.map(\.name)).count == FallPreset.builtIn.count, "fall: built-in presets are unique")
        let sd = FallData.store, oldP = sd.object(forKey: FallData.Key.presets)
        FallPreset.save([FallPreset(name: "t", look: FallPreset.builtIn[3].look)])
        check(FallPreset.saved().first?.look == FallPreset.builtIn[3].look, "fall: a saved preset round-trips")
        if let oldP { sd.set(oldP, forKey: FallData.Key.presets) } else { sd.removeObject(forKey: FallData.Key.presets) }

        // Settings: stored values come back clamped.
        let d = FallData.store, old = d.object(forKey: FallData.Key.amount)
        d.set(99, forKey: FallData.Key.amount)
        check(FallSettings.load().amount == 3, "fall: settings are clamped")
        if let old { d.set(old, forKey: FallData.Key.amount) } else { d.removeObject(forKey: FallData.Key.amount) }
    }
}
