import AppKit
import BunnSDK

@MainActor enum FallTests {
    static func run(_ check: (Bool, String) -> Void) {
        // Auto: weather first, then season, mirrored in the south.
        check(FallAuto.pick(symbol: "cloud.snow.fill", month: 7, lat: 50) == .snow, "fall: snow weather gives snow")
        check(FallAuto.pick(symbol: "cloud.bolt.rain.fill", month: 1, lat: 50) == .rain, "fall: rain weather gives rain")
        check(FallAuto.pick(symbol: "sun.max.fill", month: 10, lat: 59) == .leaves && FallAuto.pick(symbol: nil, month: 4, lat: 59) == .blossom, "fall: autumn leaves, spring blossom")
        check(FallAuto.pick(symbol: nil, month: 7, lat: 59) == nil && FallAuto.pick(symbol: nil, month: 7, lat: -33) == .snow, "fall: summer rests, southern winter snows")

        // Window tops: what a window in front hides is cut out.
        let spans = FallGeometry.visibleSpans(0...100, y: 50, over: [CGRect(x: 40, y: 0, width: 20, height: 100)])
        check(spans == [0...40, 60...100], "fall: a window in front cuts the pile")
        check(FallGeometry.visibleSpans(0...100, y: 50, over: [CGRect(x: 0, y: 60, width: 100, height: 40)]) == [0...100], "fall: a window below does not")
        check(FallGeometry.visibleSpans(0...100, y: 50, over: [CGRect(x: 10, y: 0, width: 90, height: 100)]).isEmpty, "fall: narrow leftovers are dropped")

        // Behind sits under normal windows, in front sits over them; the setting round-trips.
        check(FallController.level(behind: true) < .normal && FallController.level(behind: false) > .normal, "fall: behind is under windows, in front is over them")
        let bd = FallData.store, oldB = bd.object(forKey: FallData.Key.behind)
        bd.set(true, forKey: FallData.Key.behind)
        check(FallSettings.load().behind, "fall: behind setting is read")
        if let oldB { bd.set(oldB, forKey: FallData.Key.behind) } else { bd.removeObject(forKey: FallData.Key.behind) }

        // Emitter: every kind except Auto makes cells, and Auto and a missing kind make none.
        let e = CAEmitterLayer()
        for k in FallKind.allCases where k != .auto {
            FallEmitter.configure(e, size: CGSize(width: 800, height: 500), kind: k, s: FallSettings())
            check((e.emitterCells?.count ?? 0) > 0, "fall: \(k.label) has particles")
        }
        FallEmitter.configure(e, size: CGSize(width: 800, height: 500), kind: nil, s: FallSettings())
        check(e.emitterCells == nil, "fall: rest has no particles")

        // Settings: stored values come back clamped.
        let d = FallData.store, old = d.object(forKey: FallData.Key.amount)
        d.set(99, forKey: FallData.Key.amount)
        check(FallSettings.load().amount == 3, "fall: settings are clamped")
        if let old { d.set(old, forKey: FallData.Key.amount) } else { d.removeObject(forKey: FallData.Key.amount) }
    }
}
