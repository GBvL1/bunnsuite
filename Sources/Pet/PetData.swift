import Foundation
import CoreGraphics
import BunnSDK

/// Bunnpet's settings. Whether it is out and which display it lives on stay on this Mac; the look syncs.
enum PetData {
    static let store = Bunn.defaults(for: "pet")
    static let local: Set<String> = [Key.on, Key.display]
    enum Key {
        static let on = "pet.on", display = "pet.display", breed = "pet.breed", size = "pet.size", weather = "pet.weather", nap = "pet.nap"
    }
    /// Sprite widths in points.
    static let widths: [CGFloat] = [40, 56, 80]
    static let sizeLabels = ["Small", "Medium", "Large"]

    struct Settings: Equatable {
        var on = false
        var display = 0            // CGDirectDisplayID, 0 = the main display
        var breed = Breed.lop
        var size = 1
        var weather = true         // wear what Bunnweather would put on for a walk
        var nap = true
        static func load() -> Settings {
            let d = PetData.store
            var s = Settings()
            s.on = d.bool(forKey: Key.on)
            s.display = d.integer(forKey: Key.display)
            s.breed = Breed(rawValue: d.object(forKey: Key.breed) as? Int ?? Breed.lop.rawValue) ?? .lop
            s.size = min(2, max(0, d.object(forKey: Key.size) as? Int ?? 1))
            s.weather = d.object(forKey: Key.weather) as? Bool ?? true
            s.nap = d.object(forKey: Key.nap) as? Bool ?? true
            return s
        }
    }
}

// MARK: Planner

/// Somewhere the bunny can stand: a horizontal segment at height `y` (feet), in the overlay's coordinates (origin bottom left, y up).
/// Surface 0 is the Dock top (or the bottom of the screen); the others are window tops, keyed by window number.
struct PetSurface: Equatable {
    var id: Int
    var y: CGFloat
    var x0: CGFloat
    var x1: CGFloat
    var length: CGFloat { x1 - x0 }
}

struct PetSpot: Equatable {
    var surface: Int
    var x: CGFloat
    var y: CGFloat
}

/// What to do next. Pure, so it can be tested with fixed windows and a seeded generator.
enum PetPlanner {
    static let edge: CGFloat = 26          // stay this far in from the end of a surface
    static let minLength: CGFloat = 90     // shorter tops are not worth hopping onto
    static let reachX: CGFloat = 220       // widest gap it will jump
    static let reachUp: CGFloat = 280      // highest it will jump up
    static let reachDown: CGFloat = 520    // furthest it will hop down
    static let walk: CGFloat = 280         // how far along a surface one move goes
    static let napAfter: Double = 240      // seconds without keyboard or mouse

    /// The Dock top plus every window top it could stand on. `windows` are front to back, in overlay coordinates (NS orientation).
    /// A top is dropped when it is too short, too close to the top of the screen for the bunny to fit, below the Dock, or covered by a window in front.
    static func surfaces(windows: [(id: Int, rect: CGRect)], floorY: CGFloat, width: CGFloat, ceiling: CGFloat, bunnyHeight: CGFloat) -> [PetSurface] {
        var out = [PetSurface(id: 0, y: floorY, x0: 0, x1: width)]
        for (i, w) in windows.enumerated() {
            let top = w.rect.maxY
            let x0 = max(0, w.rect.minX), x1 = min(width, w.rect.maxX)
            guard x1 - x0 >= minLength, top > floorY + 24, top + bunnyHeight <= ceiling else { continue }
            let probe = CGPoint(x: (x0 + x1) / 2, y: top - 2)
            if windows[..<i].contains(where: { $0.rect.contains(probe) }) { continue }
            out.append(PetSurface(id: w.id, y: top, x0: x0, x1: x1))
        }
        return out
    }

    static func clamp(_ x: CGFloat, to s: PetSurface) -> CGFloat {
        s.length <= 2 * edge ? (s.x0 + s.x1) / 2 : min(s.x1 - edge, max(s.x0 + edge, x))
    }

    /// Where a surface can be reached from `from`: the x on it nearest the bunny when the jump is within reach, else nil.
    static func landing(from: PetSpot, on s: PetSurface) -> CGFloat? {
        guard s.id != from.surface, s.length >= minLength else { return nil }
        let dy = s.y - from.y
        guard dy <= reachUp, -dy <= reachDown else { return nil }
        let nearest = clamp(from.x, to: s)
        guard abs(nearest - from.x) <= reachX else { return nil }
        return nearest
    }

    /// The next place to hop to, or nil to stay put. A carrot on the floor wins; otherwise it mostly strolls along where it is and
    /// sometimes hops to a neighbouring top (up or down).
    static func next<G: RandomNumberGenerator>(from spot: PetSpot, surfaces: [PetSurface], carrotX: CGFloat?, rng: inout G) -> PetSpot? {
        if let cx = carrotX, let floor = surfaces.first(where: { $0.id == 0 }) {
            let x = clamp(cx - 18, to: floor)
            return spot.surface == 0 && abs(spot.x - x) < 6 ? nil : PetSpot(surface: 0, x: x, y: floor.y)
        }
        let here = surfaces.first(where: { $0.id == spot.surface })
        let others = surfaces.compactMap { s -> PetSpot? in
            guard let x = landing(from: spot, on: s) else { return nil }
            return PetSpot(surface: s.id, x: min(s.x1 - edge, max(s.x0 + edge, x + CGFloat.random(in: -40...40, using: &rng))), y: s.y)
        }
        if !others.isEmpty, here == nil || Double.random(in: 0..<1, using: &rng) < 0.4 { return others.randomElement(using: &rng) }
        guard let here, here.length > 2 * edge + 40 else { return nil }
        let lo = max(here.x0 + edge, spot.x - walk), hi = min(here.x1 - edge, spot.x + walk)
        guard hi - lo > 30 else { return nil }
        var x = CGFloat.random(in: lo...hi, using: &rng)
        if abs(x - spot.x) < 40 { x = x < (lo + hi) / 2 ? min(hi, spot.x + 60) : max(lo, spot.x - 60) }
        return PetSpot(surface: here.id, x: x, y: here.y)
    }

    /// Where the bunny is after the windows changed: on the same top (moved along with it), or back on the Dock when that window
    /// is gone or no longer a place to stand. `fell` when it ends up lower.
    static func follow(_ spot: PetSpot, surfaces: [PetSurface]) -> (spot: PetSpot, fell: Bool, moved: Bool) {
        let target = surfaces.first(where: { $0.id == spot.surface }) ?? surfaces.first(where: { $0.id == 0 })
        guard let t = target else { return (spot, false, false) }
        let new = PetSpot(surface: t.id, x: clamp(spot.x, to: t), y: t.y)
        return (new, new.y < spot.y - 4, abs(new.x - spot.x) > 2 || abs(new.y - spot.y) > 2)
    }

    static func pause<G: RandomNumberGenerator>(_ rng: inout G) -> Double { Double.random(in: 15...60, using: &rng) }
    static func shouldNap(idle: Double, enabled: Bool) -> Bool { enabled && idle >= napAfter }
    static func carrotAlive(born: Date, now: Date) -> Bool { now.timeIntervalSince(born) < 120 }
}

// MARK: Tests

struct PetSeeded: RandomNumberGenerator {
    var s: UInt64
    mutating func next() -> UInt64 {
        s &+= 0x9E3779B97F4A7C15
        var z = s
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}

enum PetTests {
    static func run(_ check: (Bool, String) -> Void) {
        let wins: [(id: Int, rect: CGRect)] = [
            (11, CGRect(x: 300, y: 200, width: 500, height: 300)),     // front: top at 500
            (12, CGRect(x: 200, y: 100, width: 800, height: 300)),     // behind it: top at 400, its top edge's middle is under window 11
            (13, CGRect(x: 1000, y: 60, width: 400, height: 200)),     // top at 260, beside
            (14, CGRect(x: 0, y: 0, width: 1440, height: 870)),        // maximised: no room above it
            (15, CGRect(x: 1200, y: 700, width: 60, height: 100)),     // too narrow
        ]
        let s = PetPlanner.surfaces(windows: wins, floorY: 70, width: 1440, ceiling: 900, bunnyHeight: 67)
        check(s.map(\.id) == [0, 11, 13], "pet: surfaces are the Dock, the free window tops, not covered, maximised or tiny ones")
        check(s[1].y == 500 && s[1].x0 == 300 && s[1].x1 == 800, "pet: a window top is its upper edge")

        var rng = PetSeeded(s: 7)
        let onDock = PetSpot(surface: 0, x: 900, y: 70)
        var onlyValid = true, sawHop = false, sawWalk = false
        for _ in 0..<300 {
            guard let n = PetPlanner.next(from: onDock, surfaces: s, carrotX: nil, rng: &rng), let t = s.first(where: { $0.id == n.surface }) else { continue }
            if n.y != t.y || n.x < t.x0 || n.x > t.x1 { onlyValid = false }
            if n.surface != 0 { sawHop = true; if abs(n.x - 900) > PetPlanner.reachX + 60 || n.y - 70 > PetPlanner.reachUp { onlyValid = false } } else { sawWalk = true }
        }
        check(onlyValid, "pet: every move lands on a real surface within reach")
        check(sawHop && sawWalk, "pet: it both strolls and hops to a neighbouring top")
        check(PetPlanner.landing(from: onDock, on: s[1]) == nil, "pet: a top 430 pt up is out of reach")
        check(PetPlanner.landing(from: PetSpot(surface: 0, x: 1000, y: 70), on: s[2]) != nil, "pet: a top 190 pt up is reachable")

        let carrot = PetPlanner.next(from: onDock, surfaces: s, carrotX: 500, rng: &rng)
        check(carrot?.surface == 0 && carrot.map({ abs($0.x - 482) < 1 }) == true, "pet: a carrot sends it to the Dock, just beside the carrot")
        check(PetPlanner.next(from: PetSpot(surface: 0, x: 482, y: 70), surfaces: s, carrotX: 500, rng: &rng) == nil, "pet: already at the carrot, stay")

        let perched = PetSpot(surface: 13, x: 1100, y: 260)
        let gone = PetPlanner.follow(perched, surfaces: Array(s.prefix(2)))
        check(gone.spot.surface == 0 && gone.spot.y == 70 && gone.fell, "pet: when its window closes it falls back to the Dock")
        var moved = s; moved[2].x0 += 100; moved[2].x1 += 100; moved[2].y += 50
        let rose = PetPlanner.follow(perched, surfaces: moved)
        check(rose.spot.surface == 13 && rose.spot.y == 310 && rose.moved && !rose.fell, "pet: when its window moves it goes along")
        var shrunk = s; shrunk[2].x1 = 1150
        check(PetPlanner.follow(perched, surfaces: shrunk).spot.x <= 1150 - PetPlanner.edge, "pet: a shrinking window keeps it on the top")

        check(PetPlanner.shouldNap(idle: 300, enabled: true) && !PetPlanner.shouldNap(idle: 300, enabled: false) && !PetPlanner.shouldNap(idle: 30, enabled: true), "pet: naps after 4 minutes idle, only when allowed")
        let t0 = Date(timeIntervalSince1970: 0)
        check(PetPlanner.carrotAlive(born: t0, now: t0.addingTimeInterval(100)) && !PetPlanner.carrotAlive(born: t0, now: t0.addingTimeInterval(130)), "pet: a carrot goes after 2 minutes")
        var r2 = PetSeeded(s: 3)
        check((0..<50).allSatisfy { _ in (15.0...60.0).contains(PetPlanner.pause(&r2)) }, "pet: pauses last 15 to 60 seconds")
        check(PetData.Settings().breed == .lop && PetData.widths.count == 3, "pet: defaults")
    }
}
