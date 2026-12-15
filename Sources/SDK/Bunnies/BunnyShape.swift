import SwiftUI

public enum BunnyPose { case sit, leap, sleep }
public enum BunnyAccessory { case none, umbrella, scarf, boater, sunglasses, earmuffs, beanie, mittens, rainHat, boots, snowball, cocoa, iceCream, lantern, kite, nightcap, tuxedo, santaHat, candleCrown, partyHat, wreath
    // Since 1.5: app mascot props, held in both paws in front of the tummy.
    case calendar, alarmClock, ticket, loveLetter
    // Since 1.7: a wicker basket with greens, held in both paws.
    case basket
}

/// Coats, loosely after real rabbit breeds.
public enum Breed: Int, CaseIterable {
    case white, fawn, dutch, lop, grey, brown, blackTan

    /// Stable per place (String.hashValue changes every launch, so use djb2).
    public static func of(_ id: String) -> Breed {
        let h = id.utf8.reduce(UInt32(5381)) { ($0 &* 33) &+ UInt32($1) }
        return allCases[Int(h % UInt32(allCases.count))]
    }

    public var fur: Color {
        switch self {
        case .white, .dutch, .lop: Color(hex: 0xFBF6EE)
        case .fawn: Color(hex: 0xE8C796)
        case .grey: Color(hex: 0xC4C3C9)
        case .brown: Color(hex: 0x8F6B55)
        case .blackTan: Color(hex: 0x3B3436)
        }
    }
    public var dark: Bool { self == .blackTan || self == .dutch }
}

/// A chibi bunny with a soft hand-drawn outline. Drawn in a 100×120 box: 100×100 bunny, 20 above for an umbrella.
/// `earTwitch` 0…1 flicks one ear; `stretch` −1…1 squashes or stretches from the feet.
public struct BunnyView: View {
    public var breed: Breed = .white
    public var pose: BunnyPose = .sit
    public var wear: [BunnyAccessory] = []
    public var earTwitch: Double = 0
    public var stretch: Double = 0
    public var facingLeft = false
    public var earDroop: Double = 0   // 0 = both up, 0.5 = one flops, 1 = both (sitting only)

    public var body: some View {
        Canvas { ctx, size in
            let s = min(size.width / 100, size.height / 120)
            ctx.translateBy(x: (size.width - 100 * s) / 2, y: (size.height - 120 * s) / 2 + 20 * s)
            ctx.scaleBy(x: s, y: s)
            if facingLeft { ctx.translateBy(x: 100, y: 0); ctx.scaleBy(x: -1, y: 1) }
            let k = CGFloat(stretch) * 0.1
            ctx.translateBy(x: 50, y: 96); ctx.scaleBy(x: 1 - k, y: 1 + k); ctx.translateBy(x: -50, y: -96)
            BunnyArt(breed: breed, pose: pose, wear: wear, twitch: earTwitch, droop: earDroop).draw(&ctx)
        }
        .aspectRatio(100.0 / 120.0, contentMode: .fit)
        .accessibilityHidden(true)
    }
    public init(breed: Breed = .white, pose: BunnyPose = .sit, wear: [BunnyAccessory] = [], earTwitch: Double = 0, stretch: Double = 0, facingLeft: Bool = false, earDroop: Double = 0) { self.breed = breed; self.pose = pose; self.wear = wear; self.earTwitch = earTwitch; self.stretch = stretch; self.facingLeft = facingLeft; self.earDroop = earDroop }
}

private let ink = Color(hex: 0x4A3428)
private let earPink = Color(hex: 0xF2B5B0)
private let blushPink = Color(hex: 0xF39C96)
private let tan = Color(hex: 0xC98B52)

/// A soft, slightly irregular ellipse: smooth quad curves through jittered points, so outlines look hand-drawn.
private func blob(_ cx: CGFloat, _ cy: CGFloat, _ rx: CGFloat, _ ry: CGFloat, rot: Double = 0,
                  seed: Double, wobble: Double = 0.025, waves: Double = 3) -> Path {
    let n = 40
    let pts: [CGPoint] = (0..<n).map { i in
        let t = Double(i) / Double(n) * 2 * .pi
        let r = 1 + wobble * sin(waves * t + seed) + wobble * 0.6 * sin((waves * 2 + 1) * t + seed * 1.7)
        let x = cos(t) * Double(rx) * r, y = sin(t) * Double(ry) * r
        return CGPoint(x: cx + CGFloat(x * cos(rot) - y * sin(rot)), y: cy + CGFloat(x * sin(rot) + y * cos(rot)))
    }
    func mid(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }
    var p = Path()
    p.move(to: mid(pts[n - 1], pts[0]))
    for i in 0..<n { p.addQuadCurve(to: mid(pts[i], pts[(i + 1) % n]), control: pts[i]) }
    p.closeSubpath()
    return p
}

/// Ear from its base along `deg` (0 = right, −90 = up).
private func ear(_ bx: CGFloat, _ by: CGFloat, deg: Double, len: CGFloat, w: CGFloat, seed: Double, scale: CGFloat = 1) -> Path {
    let a = deg * .pi / 180, l = len * scale
    return blob(bx + CGFloat(cos(a)) * l / 2, by + CGFloat(sin(a)) * l / 2, l / 2, w * scale / 2, rot: a, seed: seed)
}

private struct BunnyArt {
    var breed: Breed
    var pose: BunnyPose
    var wear: [BunnyAccessory]
    var twitch: Double
    var plush = false
    var droop: Double = 0

    private func has(_ a: BunnyAccessory) -> Bool { wear.contains(a) }
    private var fur: Color { plush ? Color(hex: 0xC9A685) : breed.fur }
    private var fluffy: Bool { breed == .brown && !plush }

    // Geometry per pose. Ears are (base x, base y, angle).
    private struct Geo {
        var head: (CGFloat, CGFloat, CGFloat, CGFloat)
        var body: (CGFloat, CGFloat, CGFloat, CGFloat, Double)
        var ears: [(CGFloat, CGFloat, Double)]
        var earLen: CGFloat = 32, earW: CGFloat = 14
        var feet: [(CGFloat, CGFloat, CGFloat, CGFloat, Double)] = []
        var paws: [(CGFloat, CGFloat)] = []
        var eyes: [CGPoint]
        var closed = false
        var nose: CGPoint
        var blush: [CGPoint]
        var tail: CGPoint?
    }

    private var geo: Geo {
        let lop = breed == .lop && !plush
        switch pose {
        case .sit:
            let spread: Double = has(.umbrella) ? 26 : 0
            var g = Geo(head: (50, 46, 27, 22), body: (50, 74, 25, 19, 0),
                        ears: [(41, 30, -102 - spread), (59, 30, -78 + spread - twitch * 16)],
                        feet: [(35, 91, 9, 4.5, 0), (65, 91, 9, 4.5, 0)], paws: [(43, 84), (57, 84)],
                        eyes: [CGPoint(x: 40, y: 48), CGPoint(x: 60, y: 48)], nose: CGPoint(x: 50, y: 52.5),
                        blush: [CGPoint(x: 33, y: 54), CGPoint(x: 67, y: 54)])
            // Droopy ears mean the forecasts disagree: first the right one flops, then both.
            g.ears[1].2 += min(1, droop * 2) * 108
            g.ears[0].2 -= max(0, droop * 2 - 1) * 108
            if has(.umbrella) { g.earLen = 26; g.paws[1] = (62, 74) }
            if lop { g.ears = [(30, 36, 104), (70, 36, 76)]; g.earLen = 30; g.earW = 15 }
            return g
        case .leap:
            var g = Geo(head: (72, 46, 19, 17), body: (46, 58, 28, 15, -0.17),
                        ears: [(64, 32, -158), (69, 31, -143 - twitch * 12)], earLen: 28, earW: 12,
                        feet: [(84, 65, 8, 4, 0.5), (16, 67, 11, 4.5, -0.35)],
                        eyes: [CGPoint(x: 79, y: 45)], nose: CGPoint(x: 89.5, y: 48),
                        blush: [CGPoint(x: 80, y: 52)], tail: CGPoint(x: 19, y: 50))
            if lop { g.ears = [(66, 36, 150), (70, 37, 125)]; g.earLen = 26 }
            return g
        case .sleep:
            var g = Geo(head: (46, 60, 24, 19), body: (55, 77, 33, 17, 0),
                        ears: [(50, 45, -22), (57, 48, -6)], earLen: 30, earW: 12,
                        paws: [(40, 84)], eyes: [CGPoint(x: 38, y: 61), CGPoint(x: 54, y: 61)], closed: true,
                        nose: CGPoint(x: 46, y: 65.5), blush: [CGPoint(x: 31, y: 66), CGPoint(x: 61, y: 66)])
            if lop { g.ears = [(30, 52, 110), (60, 52, 70)]; g.earLen = 24 }
            return g
        }
    }

    private func silhouette(_ g: Geo) -> [Path] {
        let wob = fluffy ? 0.06 : 0.025, waves = fluffy ? 11.0 : 3.0
        var ps: [Path] = g.ears.enumerated().map { i, e in ear(e.0, e.1, deg: e.2, len: g.earLen, w: g.earW, seed: Double(i) + 1) }
        ps.append(blob(g.body.0, g.body.1, g.body.2, g.body.3, rot: g.body.4, seed: 5, wobble: wob, waves: waves))
        ps.append(blob(g.head.0, g.head.1, g.head.2, g.head.3, seed: 7, wobble: wob, waves: waves))
        for (i, f) in g.feet.enumerated() { ps.append(blob(f.0, f.1, f.2, f.3, rot: f.4, seed: 9 + Double(i))) }
        if let t = g.tail { ps.append(blob(t.x, t.y, 6.5, 6, seed: 13, wobble: 0.07, waves: 7)) }
        return ps
    }

    func draw(_ ctx: inout GraphicsContext) {
        let g = geo
        let shapes = silhouette(g)
        var whole = Path(); shapes.forEach { whole.addPath($0) }

        if !plush { ctx.fill(blob(50, 96, pose == .leap ? 22 : 30, 3, seed: 2), with: .color(.black.opacity(0.13))) }
        if has(.umbrella) && pose == .sit { umbrella(&ctx) }
        if has(.kite) && pose == .sit { kite(&ctx) }

        // Outline first at double width, then fur on top: only the outer silhouette line stays visible.
        for p in shapes { ctx.stroke(p, with: .color(ink), style: .init(lineWidth: 4.2, lineCap: .round, lineJoin: .round)) }
        for p in shapes { ctx.fill(p, with: .color(fur)) }
        if let t = g.tail { ctx.fill(blob(t.x, t.y, 6.5, 6, seed: 13, wobble: 0.07, waves: 7), with: .color(.white)) }

        markings(&ctx, g, whole)

        // Inner ears
        if !(breed == .lop && !plush) {
            for (i, e) in g.ears.enumerated() {
                ctx.fill(ear(e.0, e.1, deg: e.2, len: g.earLen * 0.85, w: g.earW * 0.42, seed: Double(i) + 20, scale: 1),
                         with: .color(earPink.opacity(breed == .blackTan && !plush ? 0.75 : 0.9)))
            }
        }

        if has(.scarf) && pose != .leap { scarf(&ctx, g) }
        if has(.tuxedo) && pose == .sit { tuxedo(&ctx, g, whole) }
        if has(.boots) { for f in g.feet { boot(&ctx, f) } }

        for p in g.paws { paw(&ctx, p.0, p.1) }
        if has(.mittens) { for p in g.paws { mitten(&ctx, p.0, p.1) } }
        if pose == .sit { held(&ctx); carried(&ctx) }

        face(&ctx, g)
        if plush { stitches(&ctx, g) }
        if has(.sunglasses) && !g.closed { sunglasses(&ctx, g) }
        if pose == .sit {
            if has(.boater) { boater(&ctx) }
            if has(.rainHat) { rainHat(&ctx) }
            if has(.beanie) { beanie(&ctx) }
            if has(.earmuffs) { earmuffs(&ctx) }
            if has(.santaHat) { santaHat(&ctx) }
            if has(.candleCrown) { candleCrown(&ctx) }
            if has(.partyHat) { partyHat(&ctx) }
            if has(.wreath) { wreath(&ctx) }
        }
        if has(.nightcap) && pose == .sleep { nightcap(&ctx) }
        if pose == .sleep && !plush {
            var mini = ctx
            mini.translateBy(x: 6, y: 50); mini.scaleBy(x: 0.42, y: 0.42)
            BunnyArt(breed: .white, pose: .sit, wear: [], twitch: 0, plush: true).draw(&mini)
            ctx.fill(blob(31, 82, 5.5, 4, seed: 40), with: .color(fur))
            paw(&ctx, 31, 82)
        }
    }

    private func markings(_ ctx: inout GraphicsContext, _ g: Geo, _ whole: Path) {
        guard !plush else { return }
        var c = ctx
        c.clip(to: whole)
        let (hx, hy, hrx, hry) = g.head
        let (bx, by, brx, bry, _) = g.body
        let light = Color(hex: 0xFBF4EA)
        switch breed {
        case .white: break
        case .dutch:
            let black = Color(hex: 0x2F2A2C)
            for (i, e) in g.ears.enumerated() { c.fill(ear(e.0, e.1, deg: e.2, len: g.earLen + 2, w: g.earW + 2, seed: Double(i) + 1), with: .color(black)) }
            c.fill(blob(hx, hy, hrx + 2, hry + 2, seed: 7), with: .color(black))
            var blaze = Path()  // white stripe down the face, widening at the muzzle
            blaze.move(to: CGPoint(x: g.nose.x - 1.5, y: hy - hry))
            blaze.addLine(to: CGPoint(x: g.nose.x + 1.5, y: hy - hry))
            blaze.addQuadCurve(to: CGPoint(x: g.nose.x + 9, y: g.nose.y + 12), control: CGPoint(x: g.nose.x + 3, y: g.nose.y - 4))
            blaze.addLine(to: CGPoint(x: g.nose.x - 9, y: g.nose.y + 12))
            blaze.addQuadCurve(to: CGPoint(x: g.nose.x - 1.5, y: hy - hry), control: CGPoint(x: g.nose.x - 3, y: g.nose.y - 4))
            c.fill(blaze, with: .color(breed.fur))
            if pose == .leap { c.fill(blob(bx - brx * 0.55, by, brx * 0.6, bry + 3, seed: 3), with: .color(black)) }
        case .lop:
            let spot = Color(hex: 0xD4A574)
            if let e = g.ears.first { c.fill(ear(e.0, e.1, deg: e.2, len: g.earLen + 2, w: g.earW + 2, seed: 1), with: .color(spot)) }
            if let eye = g.eyes.last { c.fill(blob(eye.x + 1, eye.y - 1, 7.5, 6.5, seed: 4), with: .color(spot)) }
            c.fill(blob(bx - brx * 0.5, by + 3, 6, 5, seed: 6), with: .color(spot.opacity(0.9)))
            c.fill(blob(bx + brx * 0.55, by - 4, 4.5, 4, seed: 8), with: .color(spot.opacity(0.9)))
        case .grey, .fawn, .brown:
            c.fill(blob(bx, by + bry * 0.3, brx * 0.55, bry * 0.7, seed: 11), with: .color(light.opacity(breed == .brown ? 0.35 : 0.6)))
            c.fill(blob(g.nose.x, g.nose.y + 2, 8, 5.5, seed: 12), with: .color(light.opacity(0.55)))
        case .blackTan:
            c.fill(blob(bx, by + bry * 0.3, brx * 0.5, bry * 0.65, seed: 11), with: .color(tan))
            c.fill(blob(g.nose.x, g.nose.y + 2, 7, 5, seed: 12), with: .color(tan))
            for e in g.eyes where !g.closed { c.fill(blob(e.x, e.y, 4.4, 4, seed: 14), with: .color(tan)) }
        }
    }

    /// Front paw as a single soft "∪" stroke with a toe tick, like a pen sketch.
    private func paw(_ ctx: inout GraphicsContext, _ x: CGFloat, _ y: CGFloat) {
        var p = Path()
        p.move(to: CGPoint(x: x - 4.5, y: y - 2))
        p.addQuadCurve(to: CGPoint(x: x + 4.5, y: y - 2), control: CGPoint(x: x, y: y + 5))
        p.move(to: CGPoint(x: x, y: y + 1.2)); p.addLine(to: CGPoint(x: x, y: y - 0.6))
        ctx.stroke(p, with: .color(ink), style: .init(lineWidth: 1.4, lineCap: .round))
    }

    private func face(_ ctx: inout GraphicsContext, _ g: Geo) {
        let s: CGFloat = plush ? 1.25 : 1
        let eyeInk = Color(hex: 0x2A1E18)
        for e in g.eyes {
            if g.closed {
                var lid = Path()
                lid.move(to: CGPoint(x: e.x - 3, y: e.y))
                lid.addQuadCurve(to: CGPoint(x: e.x + 3, y: e.y), control: CGPoint(x: e.x, y: e.y + 3))
                ctx.stroke(lid, with: .color(eyeInk), style: .init(lineWidth: 1.4, lineCap: .round))
            } else {
                if breed == .dutch && !plush { ctx.fill(blob(e.x, e.y, 3.8, 3.8, seed: 15), with: .color(Color(hex: 0x6B5F63))) }
                ctx.fill(blob(e.x, e.y, 2.5 * s, 2.7 * s, seed: 16, wobble: 0), with: .color(eyeInk))
                ctx.fill(blob(e.x + 0.8, e.y - 1, 0.8, 0.8, seed: 17, wobble: 0), with: .color(.white))
            }
        }
        for b in g.blush { ctx.fill(blob(b.x, b.y, 4.6, 2.6, seed: 18), with: .color(blushPink.opacity(0.5))) }
        let n = g.nose
        ctx.fill(blob(n.x, n.y, 1.6, 1.1, seed: 19, wobble: 0), with: .color(Color(hex: 0xD9837F)))
        var mouth = Path()  // tiny "ω"
        mouth.move(to: CGPoint(x: n.x - 2.6, y: n.y + 1.8))
        mouth.addQuadCurve(to: CGPoint(x: n.x, y: n.y + 1.5), control: CGPoint(x: n.x - 1.3, y: n.y + 3.6))
        mouth.addQuadCurve(to: CGPoint(x: n.x + 2.6, y: n.y + 1.8), control: CGPoint(x: n.x + 1.3, y: n.y + 3.6))
        ctx.stroke(mouth, with: .color((breed.dark && !plush) ? Color(hex: 0xE9D9C8) : ink), style: .init(lineWidth: 0.9, lineCap: .round))
    }

    /// Plush toy: dashed seam down the middle.
    private func stitches(_ ctx: inout GraphicsContext, _ g: Geo) {
        var seam = Path()
        seam.move(to: CGPoint(x: 50, y: g.head.1 - g.head.3 + 3))
        seam.addLine(to: CGPoint(x: 50, y: g.nose.y - 4))
        seam.move(to: CGPoint(x: 50, y: g.body.1 - 10)); seam.addLine(to: CGPoint(x: 50, y: g.body.1 + 14))
        ctx.stroke(seam, with: .color(ink.opacity(0.55)), style: .init(lineWidth: 1.8, lineCap: .round, dash: [3, 3]))
    }

    private func scarf(_ ctx: inout GraphicsContext, _ g: Geo) {
        let y = g.head.1 + g.head.3 - 2
        let cx = pose == .sleep ? g.head.0 + 2 : 50
        let band = blob(cx, y, pose == .sleep ? 18 : 22, 4.5, seed: 21, wobble: 0.04)
        let tail = blob(cx + 11, y + 9, 4, 8, rot: -0.3, seed: 22, wobble: 0.04)
        for p in [tail, band] {
            ctx.fill(p, with: .color(Palette.burgundy))
            ctx.stroke(p, with: .color(ink), lineWidth: 1.4)
        }
        var stripe = Path()
        stripe.move(to: CGPoint(x: cx - 18, y: y)); stripe.addLine(to: CGPoint(x: cx + 18, y: y))
        ctx.stroke(stripe, with: .color(Palette.creamBase.opacity(0.7)), style: .init(lineWidth: 1, dash: [4, 2]))
    }

    /// Black jacket with a white shirt front and a bow tie under the chin.
    private func tuxedo(_ ctx: inout GraphicsContext, _ g: Geo, _ whole: Path) {
        let neckY = g.head.1 + g.head.3 - 3
        let black = Color(hex: 0x24232B), white = Color(hex: 0xFFFFFF)
        var c = ctx
        c.clip(to: whole)
        var below = Path()   // shoulders curve down to the neck, so the top edge isn't a ruler line
        below.move(to: CGPoint(x: 0, y: neckY + 9)); below.addQuadCurve(to: CGPoint(x: 50, y: neckY + 3), control: CGPoint(x: 22, y: neckY + 1))
        below.addQuadCurve(to: CGPoint(x: 100, y: neckY + 9), control: CGPoint(x: 78, y: neckY + 1))
        below.addLine(to: CGPoint(x: 100, y: 120)); below.addLine(to: CGPoint(x: 0, y: 120)); below.closeSubpath()
        var jacket = ctx; jacket.clip(to: whole)
        jacket.clipToLayer { $0.fill(below, with: .color(.black)) }
        jacket.fill(Path(CGRect(x: 0, y: 0, width: 100, height: 120)), with: .color(black))
        // Shirt: a V from the neck down to the belly.
        var shirt = Path()
        shirt.move(to: CGPoint(x: 41, y: neckY + 3)); shirt.addLine(to: CGPoint(x: 59, y: neckY + 3))
        shirt.addLine(to: CGPoint(x: 50, y: neckY + 24)); shirt.closeSubpath()
        c.fill(shirt, with: .color(white))
        c.stroke(shirt, with: .color(ink.opacity(0.6)), style: .init(lineWidth: 1, lineJoin: .round))
        for dy in [10.0, 16.0] { c.fill(Path(ellipseIn: CGRect(x: 49, y: neckY + dy, width: 2, height: 2)), with: .color(black)) }
        // Bow tie
        var bow = Path()
        bow.move(to: CGPoint(x: 50, y: neckY + 1))
        bow.addQuadCurve(to: CGPoint(x: 39, y: neckY - 2.5), control: CGPoint(x: 43, y: neckY - 3))
        bow.addQuadCurve(to: CGPoint(x: 39, y: neckY + 5.5), control: CGPoint(x: 41.5, y: neckY + 1.5))
        bow.addQuadCurve(to: CGPoint(x: 50, y: neckY + 1), control: CGPoint(x: 43, y: neckY + 5))
        bow.move(to: CGPoint(x: 50, y: neckY + 1))
        bow.addQuadCurve(to: CGPoint(x: 61, y: neckY - 2.5), control: CGPoint(x: 57, y: neckY - 3))
        bow.addQuadCurve(to: CGPoint(x: 61, y: neckY + 5.5), control: CGPoint(x: 58.5, y: neckY + 1.5))
        bow.addQuadCurve(to: CGPoint(x: 50, y: neckY + 1), control: CGPoint(x: 57, y: neckY + 5))
        ctx.fill(bow, with: .color(Palette.burgundy))
        ctx.stroke(bow, with: .color(ink), style: .init(lineWidth: 1.2, lineJoin: .round))
        ctx.fill(blob(50, neckY + 1.3, 2.4, 2.4, seed: 31, wobble: 0.03), with: .color(Palette.burgundy))
        ctx.stroke(blob(50, neckY + 1.3, 2.4, 2.4, seed: 31, wobble: 0.03), with: .color(ink), lineWidth: 1)
    }

    private func boater(_ ctx: inout GraphicsContext) {
        let straw = Color(hex: 0xEBD39C)
        let crown = blob(50, 20, 12, 6.5, seed: 23, wobble: 0.02)
        let brim = blob(50, 25, 21, 4, seed: 24, wobble: 0.03)
        for p in [brim, crown] {
            ctx.fill(p, with: .color(straw))
            ctx.stroke(p, with: .color(ink), lineWidth: 1.4)
        }
        ctx.fill(Path(CGRect(x: 38.5, y: 21, width: 23, height: 2.6)), with: .color(Palette.navy))
    }

    private func sunglasses(_ ctx: inout GraphicsContext, _ g: Geo) {
        var arm = Path()   // bridge between the lenses (or a side arm in profile)
        let first = g.eyes[0], last = g.eyes[g.eyes.count - 1]
        arm.move(to: CGPoint(x: first.x - (g.eyes.count == 1 ? 14 : 0), y: first.y - 1))
        arm.addLine(to: CGPoint(x: last.x, y: last.y - 1))
        ctx.stroke(arm, with: .color(ink), lineWidth: 1.6)
        for e in g.eyes {
            let lens = blob(e.x, e.y, 6.8, 5.4, seed: 26, wobble: 0.02)
            ctx.fill(lens, with: .color(Color(hex: 0x2A1E18).opacity(0.93)))
            ctx.stroke(lens, with: .color(Palette.gold), lineWidth: 1.2)
            ctx.fill(blob(e.x - 2.2, e.y - 2, 1.6, 1, rot: -0.5, seed: 27, wobble: 0), with: .color(.white.opacity(0.8)))
        }
    }

    /// Small burgundy umbrella held in the raised right paw.
    private func umbrella(_ ctx: inout GraphicsContext) {
        let c = CGPoint(x: 58, y: 6), r: CGFloat = 26
        var canopy = Path()
        canopy.addArc(center: c, radius: r, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
        let n = 4, w = 2 * r / CGFloat(n)
        for i in 0..<n {
            let x0 = c.x + r - CGFloat(i) * w
            canopy.addQuadCurve(to: CGPoint(x: x0 - w, y: c.y), control: CGPoint(x: x0 - w / 2, y: c.y - 5))
        }
        canopy.closeSubpath()
        var shaft = Path()
        shaft.move(to: c); shaft.addLine(to: CGPoint(x: 62, y: 76))
        ctx.stroke(shaft, with: .color(ink), style: .init(lineWidth: 1.6, lineCap: .round))
        ctx.fill(canopy, with: .color(Palette.burgundy))
        ctx.stroke(canopy, with: .color(ink), style: .init(lineWidth: 1.6, lineJoin: .round))
        ctx.fill(blob(c.x, c.y - r - 1.5, 1.8, 2.2, seed: 25), with: .color(Palette.gold))
    }

    private func outlined(_ ctx: inout GraphicsContext, _ p: Path, _ c: Color, _ w: CGFloat = 1.4) {
        ctx.fill(p, with: .color(c)); ctx.stroke(p, with: .color(ink), lineWidth: w)
    }

    private func earmuffs(_ ctx: inout GraphicsContext) {
        var band = Path()
        band.move(to: CGPoint(x: 24, y: 46)); band.addQuadCurve(to: CGPoint(x: 76, y: 46), control: CGPoint(x: 50, y: 10))
        ctx.stroke(band, with: .color(ink), style: .init(lineWidth: 4.2, lineCap: .round))
        ctx.stroke(band, with: .color(Palette.gold), style: .init(lineWidth: 2.2, lineCap: .round))
        for x in [24.0, 76.0] { outlined(&ctx, blob(x, 47, 7, 8, seed: 30, wobble: 0.08, waves: 9), Palette.burgundy) }
    }

    private func beanie(_ ctx: inout GraphicsContext) {
        outlined(&ctx, blob(50, 30, 17, 8, seed: 31, wobble: 0.02), Palette.navy)
        outlined(&ctx, blob(50, 36, 19, 3.2, seed: 32, wobble: 0.03), Palette.creamBase)
        outlined(&ctx, blob(50, 20, 4.5, 4.5, seed: 33, wobble: 0.08, waves: 7), Palette.creamBase)
    }

    private func santaHat(_ ctx: inout GraphicsContext) {
        outlined(&ctx, blob(50, 28, 16, 8, seed: 41, wobble: 0.02), Color(hex: 0xD2443A))
        outlined(&ctx, blob(50, 35, 19, 3.2, seed: 42, wobble: 0.03), Palette.creamBase)
        outlined(&ctx, blob(50, 19, 4.5, 4.5, seed: 43, wobble: 0.08, waves: 7), Palette.creamBase)
    }

    /// Lucia: a green wreath with three little candles.
    private func candleCrown(_ ctx: inout GraphicsContext) {
        for x: CGFloat in [42, 50, 58] {
            outlined(&ctx, Path(CGRect(x: x - 1.5, y: 19, width: 3, height: 10)), Palette.creamBase, 1)
            ctx.fill(blob(x, 16.5, 1.7, 2.6, seed: 44, wobble: 0), with: .color(Palette.gold))
        }
        outlined(&ctx, blob(50, 30, 17, 3.6, seed: 45, wobble: 0.03, waves: 9), Color(hex: 0x4E8B5A))
    }

    private func partyHat(_ ctx: inout GraphicsContext) {
        var cone = Path()
        cone.move(to: CGPoint(x: 50, y: 8)); cone.addLine(to: CGPoint(x: 40, y: 31)); cone.addLine(to: CGPoint(x: 60, y: 31)); cone.closeSubpath()
        outlined(&ctx, cone, Color(hex: 0xE58BB5))
        for (a, b) in [(44.5, 21.0), (50.0, 24.0), (55.5, 21.0)] { ctx.fill(blob(a, b, 1.6, 1.6, seed: 46, wobble: 0), with: .color(Palette.gold)) }
        outlined(&ctx, blob(50, 8, 3.2, 3.2, seed: 47, wobble: 0.08, waves: 7), Palette.gold)
    }

    /// Midsummer: a flower crown.
    private func wreath(_ ctx: inout GraphicsContext) {
        outlined(&ctx, blob(50, 31, 18, 3.2, seed: 48, wobble: 0.03, waves: 9), Color(hex: 0x6FAF6A))
        let cols = [Color(hex: 0xF2C94C), Color(hex: 0xE58BB5), Color.white, Color(hex: 0x7FB2E5), Color(hex: 0xF2C94C)]
        for (i, c) in cols.enumerated() {
            let x = 35 + CGFloat(i) * 7.5
            outlined(&ctx, blob(x, 30.5 + (i % 2 == 0 ? 0 : -1.5), 3.4, 3.4, seed: Double(49 + i), wobble: 0.1, waves: 5), c, 1)
        }
    }

    private func rainHat(_ ctx: inout GraphicsContext) {
        let yellow = Color(hex: 0xF2C94C)
        outlined(&ctx, blob(50, 24, 22, 4.5, seed: 34, wobble: 0.03), yellow)
        outlined(&ctx, blob(50, 20, 13, 8, seed: 35, wobble: 0.02), yellow)
    }

    private func mitten(_ ctx: inout GraphicsContext, _ x: CGFloat, _ y: CGFloat) {
        outlined(&ctx, blob(x, y - 1, 5.5, 5, seed: 36), Palette.burgundy)
    }

    private func boot(_ ctx: inout GraphicsContext, _ f: (CGFloat, CGFloat, CGFloat, CGFloat, Double)) {
        outlined(&ctx, blob(f.0, f.1 - 1.5, f.2 + 1, f.3 + 2.5, rot: f.4, seed: 37), Color(hex: 0xF2C94C))
    }

    private func nightcap(_ ctx: inout GraphicsContext) {
        outlined(&ctx, blob(42, 44, 16, 7, rot: -0.35, seed: 38), Palette.navy)
        outlined(&ctx, blob(58, 50, 4.5, 4.5, seed: 39, wobble: 0.08, waves: 7), Palette.creamBase)
    }

    /// Things held in the right paw, just below the raised-paw spot the umbrella uses.
    private func held(_ ctx: inout GraphicsContext) {
        let x: CGFloat = 63, y: CGFloat = 78
        if has(.snowball) { outlined(&ctx, blob(x, y - 3, 5.5, 5.5, seed: 40), .white) }
        if has(.cocoa) {
            let mug = blob(x, y - 3, 5.5, 5, seed: 41, wobble: 0.02)
            var handle = Path(); handle.addArc(center: CGPoint(x: x + 6, y: y - 3), radius: 2.8, startAngle: .degrees(-90), endAngle: .degrees(90), clockwise: false)
            ctx.stroke(handle, with: .color(ink), lineWidth: 1.4)
            outlined(&ctx, mug, Color(hex: 0xC98B52))
            for dx in [-2.0, 2.0] {
                var steam = Path(); steam.move(to: CGPoint(x: x + dx, y: y - 9))
                steam.addQuadCurve(to: CGPoint(x: x + dx, y: y - 16), control: CGPoint(x: x + dx + 3, y: y - 12))
                ctx.stroke(steam, with: .color(Palette.creamBase.opacity(0.8)), style: .init(lineWidth: 1, lineCap: .round))
            }
        }
        if has(.iceCream) {
            var cone = Path(); cone.move(to: CGPoint(x: x - 4, y: y - 8)); cone.addLine(to: CGPoint(x: x + 4, y: y - 8)); cone.addLine(to: CGPoint(x: x, y: y + 2)); cone.closeSubpath()
            outlined(&ctx, cone, Color(hex: 0xE3B26D))
            outlined(&ctx, blob(x, y - 11, 5.5, 5, seed: 42, wobble: 0.05), Palette.blush)
        }
        if has(.lantern) {
            var handle = Path(); handle.addArc(center: CGPoint(x: x, y: y - 10), radius: 3.5, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
            ctx.stroke(handle, with: .color(ink), lineWidth: 1.2)
            ctx.fill(blob(x, y - 4, 11, 11, seed: 43, wobble: 0), with: .color(Palette.gold.opacity(0.25)))
            outlined(&ctx, blob(x, y - 4, 3.8, 5, seed: 44, wobble: 0.02), Color(hex: 0xF7E3A0))
        }
    }

    /// Mascot props (since 1.5): held in both paws in front of the tummy, paws drawn again over the edges.
    private func carried(_ base: inout GraphicsContext) {
        let c = CGPoint(x: 50, y: 78)
        // A touch larger than life, so the prop still reads on a 40 pt logo.
        var ctx = base
        ctx.translateBy(x: c.x, y: c.y); ctx.scaleBy(x: 1.2, y: 1.2); ctx.translateBy(x: -c.x, y: -c.y)
        var drew = true
        if has(.loveLetter) {
            var t = ctx; t.translateBy(x: c.x, y: c.y); t.rotate(by: .degrees(-6))
            let env = Path(roundedRect: CGRect(x: -13, y: -8.5, width: 26, height: 17), cornerRadius: 1.8)
            outlined(&t, env, Palette.creamBase)
            var flap = Path(); flap.move(to: CGPoint(x: -12.5, y: -8)); flap.addLine(to: CGPoint(x: 0, y: 1.5)); flap.addLine(to: CGPoint(x: 12.5, y: -8))
            t.stroke(flap, with: .color(ink), style: .init(lineWidth: 1.2, lineCap: .round, lineJoin: .round))
            outlined(&t, heart(CGPoint(x: 0, y: 2), 4.6), Color(hex: 0xD2443A), 1.1)
        } else if has(.calendar) {
            let page = Path(roundedRect: CGRect(x: c.x - 11, y: c.y - 10, width: 22, height: 21), cornerRadius: 2.2)
            outlined(&ctx, page, .white)
            var c2 = ctx; c2.clip(to: page)
            c2.fill(Path(CGRect(x: c.x - 11, y: c.y - 10, width: 22, height: 6.5)), with: .color(Color(hex: 0xD2443A)))
            ctx.stroke(page, with: .color(ink), lineWidth: 1.4)
            for dx: CGFloat in [-5.5, 5.5] {
                outlined(&ctx, Path(roundedRect: CGRect(x: c.x + dx - 1.1, y: c.y - 13, width: 2.2, height: 5.5), cornerRadius: 1.1), Palette.gold, 0.9)
            }
            for r in 0..<2 { for col in 0..<3 {
                let x = c.x - 7 + CGFloat(col) * 5.2, y = c.y - 0.5 + CGFloat(r) * 5
                let today = r == 1 && col == 1
                ctx.fill(Path(roundedRect: CGRect(x: x, y: y, width: 3.6, height: 3.2), cornerRadius: 0.8),
                         with: .color(today ? Color(hex: 0xD2443A) : ink.opacity(0.35)))
            } }
        } else if has(.alarmClock) {
            let o = CGPoint(x: c.x, y: c.y - 1)
            for (dx, rot) in [(-7.5, -0.6), (7.5, 0.6)] {
                outlined(&ctx, blob(o.x + dx, o.y - 9, 4.6, 3.4, rot: rot, seed: 60, wobble: 0.02), Palette.gold, 1.2)
            }
            for dx: CGFloat in [-6, 6] {
                var leg = Path(); leg.move(to: CGPoint(x: o.x + dx * 0.9, y: o.y + 8)); leg.addLine(to: CGPoint(x: o.x + dx * 1.2, y: o.y + 12))
                ctx.stroke(leg, with: .color(ink), style: .init(lineWidth: 1.8, lineCap: .round))
            }
            outlined(&ctx, blob(o.x, o.y, 11, 11, seed: 61, wobble: 0.01), Color(hex: 0x3C5A9A))
            outlined(&ctx, blob(o.x, o.y, 8, 8, seed: 62, wobble: 0.01), Palette.creamBase, 1)
            var hands = Path(); hands.move(to: CGPoint(x: o.x, y: o.y - 5.5)); hands.addLine(to: o); hands.addLine(to: CGPoint(x: o.x + 4, y: o.y + 1.5))
            ctx.stroke(hands, with: .color(ink), style: .init(lineWidth: 1.3, lineCap: .round, lineJoin: .round))
            ctx.fill(blob(o.x, o.y, 1.1, 1.1, seed: 63, wobble: 0), with: .color(Color(hex: 0xD2443A)))
        } else if has(.ticket) {
            var t = ctx; t.translateBy(x: c.x, y: c.y); t.rotate(by: .degrees(-8))
            var tk = Path(roundedRect: CGRect(x: -14, y: -8, width: 28, height: 16), cornerRadius: 2)
            for y: CGFloat in [-8, 8] { tk.addEllipse(in: CGRect(x: 4.5, y: y - 2.2, width: 4.4, height: 4.4)) }
            let shape = tk.normalized(eoFill: true)
            t.fill(shape, with: .color(Color(hex: 0xF2C94C)))
            t.stroke(shape, with: .color(ink), lineWidth: 1.4)
            var perf = Path(); perf.move(to: CGPoint(x: 6.7, y: -5)); perf.addLine(to: CGPoint(x: 6.7, y: 5))
            t.stroke(perf, with: .color(ink.opacity(0.7)), style: .init(lineWidth: 1, dash: [1.6, 1.6]))
            // A little tram: body, window, wheels.
            outlined(&t, Path(roundedRect: CGRect(x: -10.5, y: -4.5, width: 12, height: 8), cornerRadius: 2), Color(hex: 0x4FA3A5), 1)
            t.fill(Path(roundedRect: CGRect(x: -8.5, y: -3, width: 8, height: 3), cornerRadius: 0.8), with: .color(.white.opacity(0.9)))
            for x: CGFloat in [-7.5, -1.5] { t.fill(blob(x, 4.2, 1.2, 1.2, seed: 64, wobble: 0), with: .color(ink)) }
        } else if has(.basket) {
            // Greens and a carrot poking out, then the wicker body with its weave and a handle.
            let wicker = Color(hex: 0xC48A4A)
            var handle = Path(); handle.addArc(center: CGPoint(x: c.x, y: c.y - 1), radius: 10, startAngle: .degrees(180), endAngle: .degrees(360), clockwise: false)
            ctx.stroke(handle, with: .color(ink), style: .init(lineWidth: 3.4, lineCap: .round))
            ctx.stroke(handle, with: .color(wicker), style: .init(lineWidth: 1.8, lineCap: .round))
            outlined(&ctx, blob(c.x - 4, c.y - 4, 4.2, 4.6, seed: 70, wobble: 0.03), Color(hex: 0x6FAE4F), 1)
            outlined(&ctx, blob(c.x + 4, c.y - 3.5, 3.6, 4, seed: 71, wobble: 0.03), Color(hex: 0xE8863A), 1)
            let body = Path(roundedRect: CGRect(x: c.x - 12, y: c.y - 1, width: 24, height: 14), cornerRadius: 3.5)
            outlined(&ctx, body, wicker)
            var weave = Path()
            for y: CGFloat in [4.5, 8.5] { weave.move(to: CGPoint(x: c.x - 11, y: c.y + y)); weave.addLine(to: CGPoint(x: c.x + 11, y: c.y + y)) }
            ctx.stroke(weave, with: .color(ink.opacity(0.45)), style: .init(lineWidth: 0.9, lineCap: .round))
        } else { drew = false }
        if drew { for (x, y) in [(c.x - 11, c.y + 4), (c.x + 11, c.y + 4)] { pawFront(&ctx, x, y) } }
    }

    /// A paw seen from the front, wrapped over the edge of something held.
    private func pawFront(_ ctx: inout GraphicsContext, _ x: CGFloat, _ y: CGFloat) {
        outlined(&ctx, blob(x, y, 4.6, 4, seed: 65 + Double(x), wobble: 0.04), fur, 1.3)
        var toes = Path()
        for dx: CGFloat in [-1.4, 1.4] { toes.move(to: CGPoint(x: x + dx, y: y + 0.6)); toes.addLine(to: CGPoint(x: x + dx, y: y + 2.6)) }
        ctx.stroke(toes, with: .color(ink.opacity(0.7)), style: .init(lineWidth: 0.9, lineCap: .round))
    }

    private func heart(_ c: CGPoint, _ r: CGFloat) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: c.x, y: c.y + r))
        p.addCurve(to: CGPoint(x: c.x - r, y: c.y - r * 0.25), control1: CGPoint(x: c.x - r * 0.4, y: c.y + r * 0.6), control2: CGPoint(x: c.x - r, y: c.y + r * 0.3))
        p.addArc(center: CGPoint(x: c.x - r / 2, y: c.y - r * 0.3), radius: r / 2, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
        p.addArc(center: CGPoint(x: c.x + r / 2, y: c.y - r * 0.3), radius: r / 2, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
        p.addCurve(to: CGPoint(x: c.x, y: c.y + r), control1: CGPoint(x: c.x + r, y: c.y + r * 0.3), control2: CGPoint(x: c.x + r * 0.4, y: c.y + r * 0.6))
        p.closeSubpath()
        return p
    }

    /// Kite flying from the raised paw on a string.
    private func kite(_ ctx: inout GraphicsContext) {
        var string = Path(); string.move(to: CGPoint(x: 62, y: 76))
        string.addQuadCurve(to: CGPoint(x: 80, y: 12), control: CGPoint(x: 72, y: 50))
        ctx.stroke(string, with: .color(ink), lineWidth: 0.9)
        var k = Path(); k.move(to: CGPoint(x: 80, y: -2)); k.addLine(to: CGPoint(x: 88, y: 10)); k.addLine(to: CGPoint(x: 80, y: 24)); k.addLine(to: CGPoint(x: 72, y: 10)); k.closeSubpath()
        outlined(&ctx, k, Palette.blush)
        var cross = Path(); cross.move(to: CGPoint(x: 80, y: -2)); cross.addLine(to: CGPoint(x: 80, y: 24)); cross.move(to: CGPoint(x: 72, y: 10)); cross.addLine(to: CGPoint(x: 88, y: 10))
        ctx.stroke(cross, with: .color(ink.opacity(0.6)), lineWidth: 0.8)
    }
}
