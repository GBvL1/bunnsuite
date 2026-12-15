import Foundation
import BunnSDK

/// Bunnfall's settings domain. `on` stays on this Mac (a desktop overlay is per machine); the look syncs.
enum FallData {
    static let store = Bunn.defaults(for: "fall")
    static let local: Set<String> = [Key.on]
    enum Key {
        static let on = "fall.on", kind = "fall.kind", amount = "fall.amount", speed = "fall.speed", size = "fall.size"
        static let wind = "fall.wind", settle = "fall.settle", bottom = "fall.bottom", all = "fall.allScreens", behind = "fall.behind"
    }
}

enum FallKind: String, CaseIterable, Identifiable {
    case snow, leaves, blossom, rain, carrots, party, bunnies, auto
    var id: String { rawValue }
    var label: String {
        switch self {
        case .snow: "Snow"; case .leaves: "Leaves"; case .blossom: "Blossom"; case .rain: "Rain"
        case .carrots: "Carrots"; case .party: "Party"; case .bunnies: "Bunnies"; case .auto: "Auto"
        }
    }
    /// Kinds that pile up on window tops.
    var settles: Bool { [.snow, .leaves, .blossom, .carrots].contains(self) }
    /// Pile colour (r, g, b).
    var pile: (CGFloat, CGFloat, CGFloat) {
        switch self {
        case .leaves: (0.80, 0.42, 0.16); case .blossom: (1.0, 0.74, 0.83); case .carrots: (0.95, 0.56, 0.16)
        default: (0.96, 0.98, 1.0)
        }
    }
}

/// Everything the user can adjust, read in one go. Equatable so a change notification that changed nothing does nothing.
struct FallSettings: Equatable {
    var on = false
    var kind = FallKind.snow
    var amount = 1      // 0 flurry … 3 blizzard
    var speed = 1       // 0 slow … 2 fast
    var size = 1        // 0 small … 2 large
    var wind = 0        // -2 … 2, negative blows left
    var settle = true
    var bottom = true
    var allScreens = true
    var behind = false  // true: below every window, above the desktop icons

    static func load() -> FallSettings {
        let d = FallData.store
        func int(_ k: String, _ def: Int, _ r: ClosedRange<Int>) -> Int { d.object(forKey: k) == nil ? def : min(r.upperBound, max(r.lowerBound, d.integer(forKey: k))) }
        func bool(_ k: String, _ def: Bool) -> Bool { d.object(forKey: k) == nil ? def : d.bool(forKey: k) }
        return FallSettings(on: bool(FallData.Key.on, false), kind: FallKind(rawValue: d.string(forKey: FallData.Key.kind) ?? "") ?? .snow,
                            amount: int(FallData.Key.amount, 1, 0...3), speed: int(FallData.Key.speed, 1, 0...2), size: int(FallData.Key.size, 1, 0...2),
                            wind: int(FallData.Key.wind, 0, -2...2), settle: bool(FallData.Key.settle, true), bottom: bool(FallData.Key.bottom, true),
                            allScreens: bool(FallData.Key.all, true), behind: bool(FallData.Key.behind, false))
    }
}

/// Auto: the weather first (snow, rain), otherwise the season. nil = nothing falls (summer).
enum FallAuto {
    static func pick(symbol: String?, month: Int, lat: Double) -> FallKind? {
        if let s = symbol {
            if s.contains("snow") { return .snow }
            if ["rain", "drizzle", "bolt", "hail", "sleet"].contains(where: s.contains) { return .rain }
        }
        let m = lat < 0 ? (month + 5) % 12 + 1 : month   // southern hemisphere: shift by six months
        switch m {
        case 12, 1, 2: return .snow
        case 3, 4, 5: return .blossom
        case 9, 10, 11: return .leaves
        default: return nil
        }
    }
}
