import SwiftUI
import BunnSDK

/// Bunny-themed city silhouettes drawn faintly behind the hero: a signature landmark (some cities) over a
/// block of buildings in the local style. Cities live in Cities.swift.
enum Style { case oldTown, modern, domes, mosque, pagoda, colonial, harbour, mountain, classical, burrow }

enum Landmark {
    case paris, london, newYork, tokyo, rome, berlin, stockholm, copenhagen, oslo, amsterdam, sydney, sanFrancisco
    case barcelona, istanbul, moscow, dubai, shanghai, rio, toronto, seattle, singapore, athens
}

struct CityScene {
    var style: Style
    var sig: Landmark?

    /// Closest listed city within 40 km, else the generic bunny town.
    static func near(_ p: Place) -> CityScene {
        let lat = p.lat, lon = p.lon
        // Flat-earth distance in km is plenty for a 40 km cut-off.
        func km(_ c: City) -> Double {
            let dx = (c.lon - lon) * cos(lat * .pi / 180) * 111.3, dy = (c.lat - lat) * 111.3
            return (dx * dx + dy * dy).squareRoot()
        }
        guard let best = City.all.min(by: { km($0) < km($1) }), km(best) < 40 else { return CityScene(style: .burrow, sig: nil) }
        return CityScene(style: best.style, sig: best.sig)
    }
}

/// Shape builder in a 400×200 box, ground at y = 200. `parts` are the silhouette pieces (kept separate so
/// overlaps never cancel out), `l` the see-through details cut into them.
struct Sketch {
    var parts: [Path] = [], l = Path()

    mutating func r(_ x: Double, _ y: Double, _ w: Double, _ h: Double) { parts.append(Path(CGRect(x: x, y: y, width: w, height: h))) }
    mutating func o(_ x: Double, _ y: Double, _ w: Double, _ h: Double, rot: Double = 0) {
        let rc = CGRect(x: x, y: y, width: w, height: h)
        let t = CGAffineTransform(translationX: rc.midX, y: rc.midY).rotated(by: rot).translatedBy(x: -rc.midX, y: -rc.midY)
        parts.append(Path(ellipseIn: rc).applying(t))
    }
    mutating func p(_ pts: [(Double, Double)]) {
        var q = Path()
        q.move(to: CGPoint(x: pts[0].0, y: pts[0].1)); pts.dropFirst().forEach { q.addLine(to: CGPoint(x: $0.0, y: $0.1)) }; q.closeSubpath()
        parts.append(q)
    }
    /// Two bunny ears sticking up from (cx, y).
    mutating func ears(_ cx: Double, _ y: Double, _ k: Double = 1) {
        o(cx - 7 * k, y - 26 * k, 6 * k, 28 * k, rot: -0.2); o(cx + 1 * k, y - 26 * k, 6 * k, 28 * k, rot: 0.2)
    }
    mutating func house(_ x: Double, _ w: Double, _ h: Double, ear: Bool = false) {
        r(x, 200 - h, w, h); p([(x - 3, 200 - h), (x + w / 2, 200 - h - w * 0.45), (x + w + 3, 200 - h)])
        if ear { ears(x + w * 0.75, 200 - h - w * 0.3, 0.45) }
    }
    mutating func onion(_ cx: Double, _ base: Double, _ k: Double = 1) {
        o(cx - 8 * k, base - 20 * k, 16 * k, 22 * k); p([(cx - 3 * k, base - 16 * k), (cx, base - 34 * k), (cx + 3 * k, base - 16 * k)])
    }
    mutating func dome(_ cx: Double, _ base: Double, _ w: Double) { o(cx - w / 2, base - w / 2, w, w); r(cx - w / 2, base, w, 4) }
    mutating func minaret(_ cx: Double, _ h: Double) { r(cx - 3, 200 - h, 6, h); p([(cx - 4, 200 - h), (cx, 200 - h - 16), (cx + 4, 200 - h)]) }
    mutating func pagoda(_ cx: Double, _ base: Double, _ tiers: Int, _ w: Double) {
        for t in 0..<tiers {
            let ww = w - Double(t) * w * 0.16, y = base - Double(t) * 15
            r(cx - ww / 2 + 3, y - 12, ww - 6, 12)
            p([(cx - ww / 2 - 6, y - 10), (cx + ww / 2 + 6, y - 10), (cx + ww / 2 - 2, y - 18), (cx - ww / 2 + 2, y - 18)])
        }
        let top = base - Double(tiers) * 15
        r(cx - 1, top - 20, 2, 20)
    }
}

private func rnd(_ i: Int, _ a: Double) -> Double {
    let v = sin(Double(i) * 12.9898 + a * 78.233) * 43758.5453
    return v - v.rounded(.down)
}

extension Style {
    /// Buildings spread across the whole width.
    func draw(_ k: inout Sketch) {
        switch self {
        case .oldTown:
            for i in 0..<9 { k.house(Double(i) * 44 + rnd(i, 1) * 6, 34 + rnd(i, 2) * 8, 36 + rnd(i, 3) * 40, ear: i % 3 == 1) }
            for x in [70.0, 335] { k.r(x - 5, 80, 10, 120); k.p([(x - 7, 80), (x, 38), (x + 7, 80)]) }
            k.ears(70, 40, 0.6)
        case .modern:
            for i in 0..<14 {
                let x = Double(i) * 29, w = 22 + rnd(i, 1) * 6, h = 40 + rnd(i, 2) * 85
                k.r(x, 200 - h, w, h)
                if i % 4 == 0 { k.r(x + w / 2 - 1, 200 - h - 16, 2, 16) }
                if i % 5 == 2 { k.ears(x + w / 2, 200 - h, 0.5) }
            }
        case .domes:
            for i in 0..<9 {
                let x = Double(i) * 44 + 4, w = 34 + rnd(i, 2) * 8, h = 28 + rnd(i, 3) * 26
                k.r(x, 200 - h, w, h)
                if i % 2 == 0 { k.onion(x + w / 2, 200 - h, 0.9 + rnd(i, 4) * 0.5) }
            }
        case .mosque:
            for i in 0..<9 { k.r(Double(i) * 44 + 4, 200 - (26 + rnd(i, 3) * 20), 38, 26 + rnd(i, 3) * 20) }
            k.dome(120, 150, 70); k.r(85, 150, 70, 50); k.dome(300, 160, 56); k.r(272, 160, 56, 40)
            for x in [70.0, 170, 255, 345] { k.minaret(x, 120 + rnd(Int(x), 5) * 25) }
        case .pagoda:
            for i in 0..<9 { k.house(Double(i) * 44 + 4, 32, 22 + rnd(i, 3) * 14) }
            k.pagoda(100, 190, 5, 44); k.pagoda(310, 190, 3, 36); k.ears(100, 190 - 5 * 15 - 20, 0.7)
        case .colonial:
            for i in 0..<9 { k.r(Double(i) * 44 + 3, 200 - (30 + rnd(i, 3) * 24), 40, 30 + rnd(i, 3) * 24) }
            k.r(280, 90, 70, 110); k.r(270, 70, 20, 130); k.r(340, 70, 20, 130)
            k.p([(268, 70), (280, 44), (292, 70)]); k.p([(338, 70), (350, 44), (362, 70)]); k.ears(315, 90, 0.6)
            k.dome(120, 150, 50); k.r(95, 150, 50, 50)
        case .harbour:
            for i in 0..<10 { k.r(Double(i) * 40 + 4, 200 - (26 + rnd(i, 3) * 40), 34, 26 + rnd(i, 3) * 40) }
            for x in [60.0, 320] { k.r(x, 70, 4, 130); k.r(x - 30, 70, 70, 4); k.r(x + 36, 70, 4, 24) }   // cranes
            for x in [170.0, 230] { k.r(x, 130, 2, 60); k.p([(x + 2, 134), (x + 24, 180), (x + 2, 180)]) }   // masts and sails
            k.ears(250, 170, 0.6)
        case .mountain:
            k.p([(0, 200), (90, 70), (180, 200)]); k.p([(120, 200), (220, 40), (330, 200)]); k.p([(260, 200), (340, 90), (400, 200)])
            for i in 0..<7 { k.house(Double(i) * 56 + 8, 30, 20 + rnd(i, 3) * 12, ear: i % 3 == 0) }
        case .classical:
            for i in 0..<6 {
                let x = Double(i) * 66 + 6
                k.r(x, 150, 56, 50); k.p([(x - 4, 150), (x + 28, 126), (x + 60, 150)])
                for c in 0..<5 { k.l.addRect(CGRect(x: x + 6 + Double(c) * 10, y: 156, width: 3, height: 40)) }
            }
            k.p([(334, 200), (338, 40), (344, 40), (348, 200)]); k.ears(341, 44, 0.5)
        case .burrow:
            k.p([(0, 200), (0, 170), (100, 150), (220, 170), (330, 140), (400, 160), (400, 200)])
            k.house(40, 50, 40, ear: true); k.house(120, 44, 56); k.house(190, 56, 36, ear: true); k.house(270, 46, 50); k.house(340, 40, 34, ear: true)
        }
    }
}

extension Landmark {
    /// The one thing the city is known for, drawn on top of the local buildings.
    func draw(_ k: inout Sketch) {
        switch self {
        case .paris:
            k.p([(170, 200), (190, 200), (196, 150), (204, 150), (210, 200), (230, 200), (212, 110), (206, 50), (194, 50), (188, 110)])
            k.r(178, 118, 44, 6); k.r(186, 62, 28, 5); k.ears(200, 28, 0.9); k.r(197, 28, 6, 24)
            k.p([(130, 200), (160, 200), (170, 175), (230, 175), (240, 200), (270, 200), (240, 160), (160, 160)])
        case .london:
            k.r(170, 70, 44, 130); k.p([(170, 70), (192, 18), (214, 70)]); k.ears(192, 22, 0.8)
            k.r(160, 150, 64, 50)
            k.l.addEllipse(in: CGRect(x: 178, y: 82, width: 28, height: 28)); k.l.addEllipse(in: CGRect(x: 187, y: 91, width: 4, height: 4)); k.l.addEllipse(in: CGRect(x: 194, y: 91, width: 4, height: 4))
        case .newYork:
            k.p([(180, 200), (220, 200), (216, 140), (184, 140)]); k.r(176, 130, 48, 14)
            k.o(190, 96, 20, 36); k.o(196, 104, 8, 8)
            for i in 0..<5 { k.p([(200, 100), (186 + Double(i) * 7, 78), (190 + Double(i) * 7, 80)]) }
            k.r(224, 96, 5, 40); k.o(222, 66, 9, 32, rot: 0.1); k.o(231, 66, 9, 32, rot: -0.1)   // carrot torch
        case .tokyo:
            k.p([(240, 200), (400, 200), (340, 70), (320, 70)]); k.o(333, 40, 7, 34, rot: -0.15); k.o(343, 40, 7, 34, rot: 0.15)
            k.p([(100, 200), (125, 200), (132, 140), (118, 100), (104, 140)]); k.r(112, 60, 12, 40); k.ears(118, 60, 0.7)
            k.r(103, 130, 30, 6); k.r(108, 150, 22, 5)
        case .rome:
            k.r(70, 120, 260, 80)
            for i in 0..<10 { k.l.addEllipse(in: CGRect(x: 82 + Double(i) * 25, y: 134, width: 12, height: 20)); k.l.addEllipse(in: CGRect(x: 82 + Double(i) * 25, y: 168, width: 12, height: 20)) }
            k.o(190, 60, 9, 58, rot: -0.1); k.o(201, 60, 9, 58, rot: 0.1)
        case .berlin:
            k.r(110, 110, 180, 14)
            for i in 0..<6 { k.r(116 + Double(i) * 32, 124, 14, 76) }
            k.r(100, 96, 200, 14); k.r(170, 70, 60, 26)
            k.o(184, 30, 10, 42, rot: -0.15); k.o(206, 30, 10, 42, rot: 0.15); k.o(194, 56, 12, 16)   // bunny-eared quadriga
        case .stockholm:
            k.r(165, 90, 70, 110); k.r(180, 40, 40, 50); k.p([(176, 40), (200, 12), (224, 40)])
            k.ears(200, 12, 0.8); k.ears(172, 90, 0.5); k.ears(228, 90, 0.5)
            k.l.addEllipse(in: CGRect(x: 194, y: 54, width: 12, height: 12))
        case .copenhagen:
            for (i, h) in [70.0, 90, 60, 80, 100, 66, 84].enumerated() {
                let x = 30 + Double(i) * 50
                k.r(x, 200 - h, 44, h); k.p([(x, 200 - h), (x + 22, 200 - h - 20), (x + 44, 200 - h)])
                if i % 3 == 1 { k.ears(x + 22, 200 - h - 14, 0.5) }
            }
        case .oslo:
            k.p([(60, 200), (200, 200), (330, 150), (330, 140), (200, 170)]); k.r(280, 130, 60, 14); k.p([(0, 200), (0, 140), (80, 190), (110, 200)])
            k.p([(320, 200), (400, 200), (400, 110), (370, 150)]); k.ears(335, 135, 0.6)
        case .amsterdam:
            for (i, (w, h)) in [(36.0, 110.0), (30, 80), (40, 120), (32, 90), (38, 100), (30, 76)].enumerated() {
                let x = 20 + Double(i) * 62
                k.r(x, 200 - h, w, h); k.p([(x - 2, 200 - h), (x + w * 0.15, 200 - h - 14), (x + w * 0.5, 200 - h - 8), (x + w * 0.85, 200 - h - 14), (x + w + 2, 200 - h)])
                k.ears(x + w / 2, 200 - h - 8, 0.4)
            }
        case .sydney:
            k.r(0, 186, 400, 14)
            for (i, (x, w, h)) in [(120.0, 80.0, 90.0), (180, 70, 70), (230, 60, 50)].enumerated() {
                k.p([(x, 186), (x + w * 0.2, 186 - h * 0.7), (x + w * 0.55, 186 - h), (x + w, 186)])
                if i < 2 { k.ears(x + w * 0.5, 186 - h + 4, 0.6) }
            }
            k.p([(30, 186), (60, 130), (92, 186)])
        case .sanFrancisco:
            k.r(60, 90, 12, 110); k.r(300, 90, 12, 110); k.r(0, 150, 400, 6)
            var c = Path(); c.move(to: CGPoint(x: 0, y: 150)); c.addQuadCurve(to: CGPoint(x: 66, y: 94), control: CGPoint(x: 30, y: 110))
            c.addQuadCurve(to: CGPoint(x: 306, y: 94), control: CGPoint(x: 186, y: 190)); c.addQuadCurve(to: CGPoint(x: 400, y: 150), control: CGPoint(x: 340, y: 110))
            k.l.addPath(c); k.ears(66, 90, 0.7); k.ears(306, 90, 0.7)
        case .barcelona:   // Sagrada Familia spires
            for (i, h) in [100.0, 140, 160, 140, 100].enumerated() {
                let x = 140 + Double(i) * 28
                k.r(x, 200 - h, 14, h); k.p([(x - 1, 200 - h), (x + 7, 200 - h - 34), (x + 15, 200 - h)])
            }
            k.ears(203, 200 - 160 - 30, 0.7)
        case .istanbul:   // Hagia Sophia and minarets
            k.dome(200, 130, 110); k.r(140, 130, 120, 70); k.dome(150, 150, 40); k.dome(250, 150, 40)
            for x in [112.0, 288] { k.minaret(x, 130) }
            for x in [100.0, 300] { k.ears(x, 70, 0.4) }
        case .moscow:   // St Basil's
            k.r(185, 90, 30, 110); k.onion(200, 90, 1.7)
            for x in [140.0, 170, 230, 260] { k.r(x - 12, 130, 24, 70); k.onion(x, 130, 1.1) }
            k.ears(200, 30, 0.5)
        case .dubai:   // Burj Khalifa
            k.p([(186, 200), (214, 200), (206, 90), (203, 20), (200, 4), (197, 20), (194, 90)]); k.ears(200, 4, 0.5)
            k.r(150, 120, 24, 80); k.r(226, 100, 26, 100)
        case .shanghai:   // Pearl Tower
            k.r(197, 40, 6, 160); k.o(184, 120, 32, 32); k.o(190, 60, 20, 20); k.ears(200, 42, 0.5)
            k.r(130, 90, 26, 110); k.r(240, 70, 30, 130); k.r(276, 110, 24, 90)
        case .rio:   // Christ the Redeemer on the hill
            k.p([(100, 200), (200, 90), (300, 200)]); k.r(197, 50, 6, 44); k.r(172, 56, 56, 6); k.o(192, 36, 16, 16); k.ears(200, 38, 0.45)
        case .toronto:   // CN Tower
            k.r(197, 50, 6, 150); k.o(186, 100, 28, 14); k.r(199, 20, 2, 30); k.ears(200, 22, 0.5)
            k.r(130, 130, 24, 70); k.r(240, 120, 28, 80)
        case .seattle:   // Space Needle
            k.p([(186, 200), (192, 100), (208, 100), (214, 200), (206, 200), (200, 120), (194, 200)]); k.o(172, 78, 56, 14); k.r(199, 40, 2, 38); k.ears(200, 42, 0.5)
        case .singapore:   // Marina Bay Sands
            for x in [140.0, 190, 240] { k.r(x, 80, 20, 120) }
            k.o(120, 66, 160, 14); k.ears(280, 66, 0.5)
        case .athens:   // Parthenon
            k.r(110, 150, 180, 8); k.p([(116, 110), (200, 86), (284, 110)]); k.r(116, 110, 168, 6)
            for i in 0..<8 { k.r(122 + Double(i) * 21, 116, 8, 34) }
            k.ears(200, 86, 0.6)
        }
    }
}

/// The scene as a soft silhouette that fades toward the ground and out toward its left edge (where the
/// hero text is). Fills its frame, anchored to the bottom.
struct SkylineArt: View {
    var scene: CityScene
    var color: Color
    var opacity = 0.22

    var body: some View {
        Canvas { ctx, size in
            let k = size.height / 200, ox = size.width - 400 * k
            var town = Sketch(), star = Sketch()
            scene.style.draw(&town)
            scene.sig?.draw(&star)
            // Landmark at the right; the town repeats (mirrored every other tile) to fill the width to its left.
            var tiles: [(Double, Bool)] = [(ox, false)]
            for i in 1..<4 where ox - Double(i) * 400 * k > -400 * k { tiles.append((ox - Double(i) * 400 * k, i % 2 == 1)) }
            // Next to the landmark, drop whole buildings that would touch it (and anything sitting on them, like
            // rooftop ears), so it stands on its own instead of overlapping or slicing houses in half.
            var front = town
            if !star.parts.isEmpty {
                let bb = star.parts.reduce(CGRect.null) { $0.union($1.boundingRect) }.insetBy(dx: -8, dy: 0)
                let hit = town.parts.map(\.boundingRect).filter { $0.minX < bb.maxX && $0.maxX > bb.minX }
                let zone = hit.reduce(bb) { $0.union($1) }
                front.parts = town.parts.filter { !(zone.minX...zone.maxX).contains($0.boundingRect.midX) && !hit.contains($0.boundingRect) }
            }
            func place(_ c: inout GraphicsContext, _ x: Double, _ flip: Bool) {
                c.translateBy(x: x, y: 0); c.scaleBy(x: k, y: k)
                if flip { c.translateBy(x: 400, y: 0); c.scaleBy(x: -1, y: 1) }
            }
            // Everything in one layer so nothing doubles up: the landmark first, then the town slid in *behind* it
            // (destinationOver), so buildings disappear where the landmark stands instead of showing through it.
            ctx.opacity = opacity
            ctx.drawLayer { layer in
                var st = layer
                place(&st, ox, false)
                for part in star.parts { st.fill(part, with: .color(color)) }
                st.blendMode = .destinationOut
                st.stroke(star.l, with: .color(.black), lineWidth: 1.6)
                for (x, flip) in tiles {
                    var t = layer
                    t.opacity = 0.65
                    t.blendMode = .destinationOver
                    t.drawLayer { tl in
                        place(&tl, x, flip)
                        let sk = x == ox ? front : town
                        for part in sk.parts { tl.fill(part, with: .color(color)) }
                        tl.blendMode = .destinationOut
                        tl.stroke(sk.l, with: .color(.black), lineWidth: 1.6)
                    }
                }
                layer.blendMode = .destinationOut   // fade toward the ground
                layer.fill(Path(CGRect(origin: .zero, size: size)), with: .linearGradient(
                    Gradient(colors: [.black.opacity(0), .black.opacity(0.6)]),
                    startPoint: CGPoint(x: 0, y: size.height - 170 * k), endPoint: CGPoint(x: 0, y: size.height)))
            }
        }
        .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.15)], startPoint: .leading, endPoint: .trailing))
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}
