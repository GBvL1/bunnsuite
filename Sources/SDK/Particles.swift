import SwiftUI
import AppKit
import QuartzCore

// Particles drawn by Core Animation's emitter: the WindowServer animates them, so an app runs no per-frame code.
// Used by Bunnfall (over the desktop) and Bunnweather (its sky). Since 1.6.
// Learned the hard way: on macOS `emissionLongitude` 0 points down the y-up layer; never configure at zero size (the
// emitter starts dead); never put a SwiftUI clip over a ParticleView (it flattens it into a still picture), round the layer instead.

/// What can fall (or rise). Since 1.6.
public enum ParticleKind: String, CaseIterable, Codable, Sendable, Identifiable {
    case snow, leaves, blossom, rain, carrots, party, bunnies, fireflies, dandelion, bubbles, hearts, halloween
    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .snow: "Snow"; case .leaves: "Leaves"; case .blossom: "Blossom"; case .rain: "Rain"; case .carrots: "Carrots"
        case .party: "Party"; case .bunnies: "Bunnies"; case .fireflies: "Fireflies"; case .dandelion: "Dandelion"
        case .bubbles: "Bubbles"; case .hearts: "Hearts"; case .halloween: "Halloween"
        }
    }
    /// SF Symbol for a tile or a menu row.
    public var symbol: String {
        switch self {
        case .snow: "snowflake"; case .leaves: "leaf.fill"; case .blossom: "camera.macro"; case .rain: "cloud.rain.fill"
        case .carrots: "carrot.fill"; case .party: "party.popper.fill"; case .bunnies: "hare.fill"; case .fireflies: "sparkles"
        case .dandelion: "aqi.low"; case .bubbles: "bubbles.and.sparkles.fill"; case .hearts: "heart.fill"; case .halloween: "moon.stars.fill"
        }
    }
    /// Comes up from the bottom (or floats) instead of falling.
    public var rises: Bool { [.fireflies, .dandelion, .bubbles].contains(self) }
    /// Piles up on surfaces.
    public var settles: Bool { [.snow, .leaves, .blossom, .carrots, .hearts].contains(self) }
    /// Colour of a pile (r, g, b), for kinds that settle.
    public var pileRGB: (CGFloat, CGFloat, CGFloat) {
        switch self {
        case .leaves: (0.80, 0.42, 0.16); case .blossom: (1.0, 0.74, 0.83); case .carrots: (0.95, 0.56, 0.16); case .hearts: (0.95, 0.45, 0.55)
        default: (0.96, 0.98, 1.0)
        }
    }
}

/// How it falls. Every number is a plain multiplier or level so apps can map their own controls onto it. Since 1.6.
public struct ParticleLook: Equatable, Codable, Sendable {
    public var kind: ParticleKind
    /// A second kind mixed in (each gets half the amount).
    public var second: ParticleKind?
    /// 0 flurry … 3 blizzard; fractions allowed (weather-true amounts).
    public var amount: Double
    /// Multiplier, 1 = normal.
    public var speed: Double
    /// Multiplier, 1 = normal.
    public var size: Double
    /// -1 … 1, negative blows left. Leans the fall.
    public var wind: Double
    /// 0 … 1: gusts that come and go.
    public var gust: Double
    /// 0 … 1: gentle side to side.
    public var sway: Double
    /// Near flakes big and fast, far ones small, slow and faint.
    public var depth: Bool
    /// Cap on particles alive per screen (big displays); nil = no cap.
    public var maxAlive: Double?

    public init(kind: ParticleKind, second: ParticleKind? = nil, amount: Double = 1, speed: Double = 1, size: Double = 1, wind: Double = 0,
                gust: Double = 0, sway: Double = 0, depth: Bool = false, maxAlive: Double? = nil) {
        self.kind = kind; self.second = second; self.amount = amount; self.speed = speed; self.size = size; self.wind = wind
        self.gust = gust; self.sway = sway; self.depth = depth; self.maxAlive = maxAlive
    }
}

@MainActor public enum BunnParticles {
    // MARK: Images, drawn once

    private static var cache: [String: CGImage] = [:]

    private static func draw(_ w: Int, _ h: Int, _ body: (CGContext) -> Void) -> CGImage? {
        guard let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        body(c); return c.makeImage()
    }

    private static func symbol(_ name: String, px: Int) -> CGImage? {
        guard let sym = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: CGFloat(px), weight: .regular)) else { return nil }
        let out = NSImage(size: NSSize(width: px, height: px), flipped: false) { rect in
            let s = sym.size, f = min(rect.width / s.width, rect.height / s.height)
            let r = NSRect(x: (rect.width - s.width * f) / 2, y: (rect.height - s.height * f) / 2, width: s.width * f, height: s.height * f)
            sym.draw(in: r)
            NSColor.white.setFill(); r.fill(using: .sourceAtop)
            return true
        }
        return out.cgImage(forProposedRect: nil, context: nil, hints: nil)
    }

    /// A cached particle picture by name ("dot", "bunny", "carrot", ...). Since 1.6.
    public static func image(_ key: String) -> CGImage? {
        if let i = cache[key] { return i }
        let white = CGColor(gray: 1, alpha: 1)
        let img: CGImage?
        switch key {
        case "dot", "glow":
            img = draw(32, 32) { c in
                let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [white, CGColor(gray: 1, alpha: 0)] as CFArray, locations: [key == "dot" ? 0.3 : 0.05, 1])!
                c.drawRadialGradient(g, startCenter: CGPoint(x: 16, y: 16), startRadius: 0, endCenter: CGPoint(x: 16, y: 16), endRadius: 16, options: [])
            }
        case "petal": img = draw(20, 30) { c in c.setFillColor(white); c.fillEllipse(in: CGRect(x: 2, y: 2, width: 16, height: 26)) }
        case "streak":
            img = draw(4, 30) { c in
                c.addPath(CGPath(roundedRect: CGRect(x: 0.5, y: 0, width: 3, height: 30), cornerWidth: 1.5, cornerHeight: 1.5, transform: nil))
                c.setFillColor(white); c.fillPath()
            }
        case "confetti": img = draw(12, 18) { c in c.setFillColor(white); c.fill(CGRect(x: 0, y: 0, width: 12, height: 18)) }
        case "carrot":
            img = draw(20, 40) { c in
                c.setFillColor(CGColor(red: 0.96, green: 0.52, blue: 0.12, alpha: 1))
                c.move(to: CGPoint(x: 2, y: 28)); c.addLine(to: CGPoint(x: 18, y: 28)); c.addLine(to: CGPoint(x: 10, y: 1)); c.closePath(); c.fillPath()
                c.setFillColor(CGColor(red: 0.35, green: 0.7, blue: 0.3, alpha: 1))
                c.fillEllipse(in: CGRect(x: 3, y: 28, width: 6, height: 11)); c.fillEllipse(in: CGRect(x: 11, y: 28, width: 6, height: 11))
            }
        case "seed":        // dandelion: a stalk with a soft puff
            img = draw(24, 32) { c in
                c.setStrokeColor(CGColor(gray: 1, alpha: 0.8)); c.setLineWidth(1.2)
                c.move(to: CGPoint(x: 12, y: 0)); c.addLine(to: CGPoint(x: 12, y: 18)); c.strokePath()
                for i in 0..<9 { let a = Double(i) / 8 * .pi; c.move(to: CGPoint(x: 12, y: 18)); c.addLine(to: CGPoint(x: 12 + cos(a) * 10, y: 18 + sin(a) * 12)) }
                c.strokePath()
            }
        case "bubble":
            img = draw(32, 32) { c in
                c.setStrokeColor(CGColor(gray: 1, alpha: 0.85)); c.setLineWidth(1.5); c.strokeEllipse(in: CGRect(x: 2, y: 2, width: 28, height: 28))
                c.setFillColor(CGColor(gray: 1, alpha: 0.12)); c.fillEllipse(in: CGRect(x: 2, y: 2, width: 28, height: 28))
                c.setFillColor(CGColor(gray: 1, alpha: 0.8)); c.fillEllipse(in: CGRect(x: 18, y: 18, width: 6, height: 5))
            }
        case "bat":
            img = draw(40, 20) { c in
                c.setFillColor(CGColor(gray: 0.08, alpha: 1))
                c.move(to: CGPoint(x: 20, y: 6)); c.addCurve(to: CGPoint(x: 0, y: 16), control1: CGPoint(x: 12, y: 2), control2: CGPoint(x: 4, y: 8))
                c.addLine(to: CGPoint(x: 6, y: 10)); c.addLine(to: CGPoint(x: 11, y: 13)); c.addLine(to: CGPoint(x: 16, y: 10)); c.addLine(to: CGPoint(x: 20, y: 14))
                c.addLine(to: CGPoint(x: 24, y: 10)); c.addLine(to: CGPoint(x: 29, y: 13)); c.addLine(to: CGPoint(x: 34, y: 10)); c.addLine(to: CGPoint(x: 40, y: 16))
                c.addCurve(to: CGPoint(x: 20, y: 6), control1: CGPoint(x: 36, y: 8), control2: CGPoint(x: 28, y: 2)); c.fillPath()
            }
        case "pumpkin":
            img = draw(30, 30) { c in
                c.setFillColor(CGColor(red: 0.95, green: 0.5, blue: 0.1, alpha: 1))
                c.fillEllipse(in: CGRect(x: 2, y: 2, width: 16, height: 20)); c.fillEllipse(in: CGRect(x: 12, y: 2, width: 16, height: 20)); c.fillEllipse(in: CGRect(x: 7, y: 1, width: 16, height: 22))
                c.setFillColor(CGColor(red: 0.3, green: 0.5, blue: 0.2, alpha: 1)); c.fill(CGRect(x: 13, y: 22, width: 4, height: 6))
            }
        case "leaf", "star", "heart":
            img = symbol(key == "leaf" ? "leaf.fill" : key == "star" ? "star.fill" : "heart.fill", px: 40)
        case "bunny", "bunnyBeanie":
            let r = ImageRenderer(content: BunnyView(pose: .sit, wear: key == "bunny" ? [] : [.beanie]).frame(width: 34, height: 41))
            r.scale = 2
            img = r.cgImage
        default: img = nil
        }
        if let img { cache[key] = img }
        return img
    }

    // MARK: Cells

    /// A seamless tile of the kind lying in a heap (leaves, petals, carrots, hearts), to fill a pile with. nil for kinds that
    /// don't settle; snow is plain. 128 × 80 px, meant for 2× (64 × 40 pt). Since 1.6.
    public static func pileTile(_ kind: ParticleKind) -> CGImage? {
        guard kind.settles else { return nil }
        let key = "pile.\(kind.rawValue)"
        if let i = cache[key] { return i }
        let (r, g, b) = kind.pileRGB
        let w = 128, h = 80
        let tile = draw(w, h) { c in
            let dim: CGFloat = kind == .snow ? 1 : 0.6
            c.setFillColor(CGColor(red: r * dim, green: g * dim, blue: b * dim, alpha: 1))
            c.fill(CGRect(x: 0, y: 0, width: w, height: h))
            guard kind != .snow else { return }
            let sp = specs(kind)
            var seed: UInt64 = 0x9E3779B97F4A7C15
            func rnd() -> CGFloat { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return CGFloat(seed >> 33) / CGFloat(UInt32.max >> 1) }
            for i in 0..<18 {
                let s = sp[i % sp.count]
                guard let img = image(s.image) else { continue }
                let side = CGFloat(kind == .carrots ? 30 : 26) * (0.8 + 0.4 * rnd())
                let ratio = CGFloat(img.height) / CGFloat(img.width)
                let iw = ratio > 1 ? side / ratio : side, ih = iw * ratio   // `side` is the longer edge
                let rect = CGRect(x: -iw / 2, y: -ih / 2, width: iw, height: ih)
                let x = rnd() * CGFloat(w), y = rnd() * CGFloat(h), turn = rnd() * 2 * .pi
                let tint = s.color.components.map { $0.prefix(3).allSatisfy { $0 > 0.99 } } != true
                for dx in [-w, 0, w] { for dy in [-h, 0, h] {     // drawn wrapped, so the tile repeats without seams
                    c.saveGState()
                    c.translateBy(x: x + CGFloat(dx), y: y + CGFloat(dy)); c.rotate(by: turn)
                    c.beginTransparencyLayer(in: rect, auxiliaryInfo: nil)
                    c.draw(img, in: rect)
                    if tint { c.setBlendMode(.sourceAtop); c.setFillColor(s.color.copy(alpha: 1) ?? s.color); c.fill(rect) }
                    c.endTransparencyLayer()
                    c.restoreGState()
                } }
            }
        }
        cache[key] = tile
        return tile
    }

    struct Spec { var image: String; var color: CGColor; var scale: CGFloat; var spin: CGFloat; var weight: Double }
    private static func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor { CGColor(red: r, green: g, blue: b, alpha: a) }

    static func specs(_ kind: ParticleKind) -> [Spec] {
        let white = rgb(1, 1, 1)
        switch kind {
        case .snow: return [Spec(image: "dot", color: white, scale: 0.18, spin: 0, weight: 0.5), Spec(image: "dot", color: white, scale: 0.3, spin: 0, weight: 0.35),
                            Spec(image: "dot", color: white, scale: 0.46, spin: 0, weight: 0.15)]
        case .leaves: return [Spec(image: "leaf", color: rgb(0.82, 0.25, 0.14), scale: 0.5, spin: 1.5, weight: 0.34), Spec(image: "leaf", color: rgb(0.95, 0.55, 0.12), scale: 0.45, spin: 1.2, weight: 0.33),
                              Spec(image: "leaf", color: rgb(0.93, 0.76, 0.2), scale: 0.4, spin: 1.8, weight: 0.33)]
        case .blossom: return [Spec(image: "petal", color: rgb(1, 0.76, 0.85), scale: 0.4, spin: 1, weight: 0.6), Spec(image: "petal", color: rgb(1, 0.88, 0.92), scale: 0.3, spin: 1.4, weight: 0.4)]
        case .rain: return [Spec(image: "streak", color: rgb(0.72, 0.85, 1, 0.55), scale: 0.5, spin: 0, weight: 1)]
        case .carrots: return [Spec(image: "carrot", color: white, scale: 0.7, spin: 2, weight: 1)]
        case .party: return [Spec(image: "confetti", color: rgb(0.95, 0.4, 0.5), scale: 0.5, spin: 4, weight: 0.2), Spec(image: "confetti", color: rgb(0.4, 0.75, 0.95), scale: 0.5, spin: 4, weight: 0.2),
                             Spec(image: "confetti", color: rgb(0.98, 0.84, 0.3), scale: 0.5, spin: 4, weight: 0.2), Spec(image: "confetti", color: rgb(0.5, 0.85, 0.5), scale: 0.5, spin: 4, weight: 0.2),
                             Spec(image: "star", color: rgb(0.98, 0.84, 0.3), scale: 0.35, spin: 2, weight: 0.2)]
        case .bunnies: return [Spec(image: "bunny", color: white, scale: 0.7, spin: 0.6, weight: 0.5), Spec(image: "bunnyBeanie", color: white, scale: 0.7, spin: 0.6, weight: 0.5)]
        case .fireflies: return [Spec(image: "glow", color: rgb(1, 0.92, 0.45), scale: 0.35, spin: 0, weight: 0.7), Spec(image: "glow", color: rgb(0.8, 1, 0.5), scale: 0.25, spin: 0, weight: 0.3)]
        case .dandelion: return [Spec(image: "seed", color: white, scale: 0.6, spin: 0.4, weight: 1)]
        case .bubbles: return [Spec(image: "bubble", color: rgb(0.85, 0.95, 1), scale: 0.6, spin: 0, weight: 0.6), Spec(image: "bubble", color: rgb(1, 0.9, 1), scale: 0.4, spin: 0, weight: 0.4)]
        case .hearts: return [Spec(image: "heart", color: rgb(0.95, 0.35, 0.45), scale: 0.4, spin: 1, weight: 0.6), Spec(image: "heart", color: rgb(1, 0.7, 0.78), scale: 0.3, spin: 1.2, weight: 0.4)]
        case .halloween: return [Spec(image: "bat", color: white, scale: 0.7, spin: 0.3, weight: 0.5), Spec(image: "pumpkin", color: white, scale: 0.6, spin: 1.5, weight: 0.3),
                                 Spec(image: "leaf", color: rgb(0.85, 0.4, 0.1), scale: 0.4, spin: 1.5, weight: 0.2)]
        }
    }

    static func baseSpeed(_ k: ParticleKind) -> CGFloat {
        switch k {
        case .snow: 55; case .leaves: 75; case .blossom: 55; case .rain: 750; case .carrots: 95; case .party: 120; case .bunnies: 45
        case .fireflies: 14; case .dandelion: 30; case .bubbles: 55; case .hearts: 60; case .halloween: 70
        }
    }
    static func density(_ k: ParticleKind) -> Double {
        switch k {
        case .snow: 1; case .leaves: 0.35; case .blossom: 0.6; case .rain: 1; case .carrots: 0.15; case .party: 0.4; case .bunnies: 0.04
        case .fireflies: 0.25; case .dandelion: 0.12; case .bubbles: 0.12; case .hearts: 0.3; case .halloween: 0.15
        }
    }

    /// Particles alive at once for this screen area. Halved in Low Power Mode, lower with Reduce Motion, capped by `maxAlive`.
    public static func alive(_ kind: ParticleKind, _ look: ParticleLook, area: CGFloat) -> Double {
        let table: [Double] = [30, 90, 200, 420]
        let a = min(3, max(0, look.amount)), i = min(2, Int(a))
        var n = (table[i] + (table[i + 1] - table[i]) * (a - Double(i))) * density(kind) * Double(area / 1_300_000)
        if look.second != nil { n /= 2 }
        if ProcessInfo.processInfo.isLowPowerModeEnabled { n /= 2 }
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { n *= 0.6 }
        if let cap = look.maxAlive { n = min(n, cap * density(kind)) }
        return max(kind == .bunnies ? 1 : 6, n)
    }

    /// Zero-mean side push: a slow sway plus gusts that push and then let go, so flakes drift but never run away.
    static func pushes(gust: Double, sway: Double) -> [Double] {
        (0..<48).map { i -> Double in
            let t = Double(i) / 48
            let s = sin(t * 2 * .pi * 6) * 25 * sway
            let phase = (t * 4).truncatingRemainder(dividingBy: 1)   // four gust cycles: push, let go, rest
            let g = phase < 0.2 ? 1.0 : phase < 0.4 ? -1.0 : 0
            return s + g * 70 * gust
        }
    }

    /// Fills `e` with cells for `look`, sized for a screen (or view) of `size`. nil look or zero size: empty.
    public static func configure(_ e: CAEmitterLayer, size: CGSize, look: ParticleLook?, boost: CGFloat = 1) {
        e.frame = CGRect(origin: .zero, size: size)
        e.removeAllAnimations()
        guard let look, size.width > 1, size.height > 1 else { e.emitterCells = nil; e.birthRate = 0; return }
        let calm = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let tilt = CGFloat(look.wind) * 0.56
        let shift = tan(tilt) * size.height
        e.emitterShape = .line
        e.emitterSize = CGSize(width: size.width + abs(shift), height: 1)
        e.renderMode = .unordered
        var cells: [CAEmitterCell] = []
        for kind in [look.kind] + (look.second.map { [$0] } ?? []) {
            cells += makeCells(kind, look, size: size, tilt: tilt, calm: calm, boost: boost)
        }
        // Rising kinds come from below; a mix of rising and falling uses the top (the rising ones float in place).
        let rising = look.kind.rises && (look.second?.rises ?? true)
        e.emitterPosition = CGPoint(x: size.width / 2 - shift / 2, y: rising ? -30 : size.height + 30)
        if look.kind == .fireflies && look.second == nil {   // fireflies glow anywhere, not from an edge
            e.emitterShape = .rectangle; e.emitterMode = .surface
            e.emitterSize = size; e.emitterPosition = CGPoint(x: size.width / 2, y: size.height / 2)
        } else { e.emitterMode = .outline }
        e.emitterCells = cells
        e.birthRate = 1
        if !calm, look.gust > 0 || look.sway > 0 {
            let values = pushes(gust: look.gust, sway: look.sway)
            for c in cells where c.name != nil {
                let a = CAKeyframeAnimation(keyPath: "emitterCells.\(c.name!).xAcceleration")
                a.values = values; a.duration = 24; a.repeatCount = .infinity; a.calculationMode = .cubic
                e.add(a, forKey: "push.\(c.name!)")
            }
        }
    }

    private static func makeCells(_ kind: ParticleKind, _ look: ParticleLook, size: CGSize, tilt: CGFloat, calm: Bool, boost: CGFloat) -> [CAEmitterCell] {
        let v = baseSpeed(kind) * CGFloat(look.speed) * (calm ? 0.6 : 1)
        let rises = kind.rises
        let life = Float(kind == .fireflies ? 7 : (size.height + 80) / (v * 0.7))
        let perSecond = alive(kind, look, area: size.width * size.height * boost) / Double(life)
        var layers: [(scale: CGFloat, speed: CGFloat, alpha: Float, share: Double)] = [(1, 1, 1, 1)]
        if look.depth && kind != .rain && kind != .fireflies { layers = [(0.55, 0.6, 0.55, 0.55), (1.2, 1.25, 1, 0.45)] }
        var out: [CAEmitterCell] = []
        for (i, sp) in specs(kind).enumerated() {
            guard let img = image(sp.image) else { continue }
            for (j, d) in layers.enumerated() {
                let c = CAEmitterCell()
                c.name = "\(kind.rawValue)\(i)x\(j)"
                c.contents = img; c.contentsScale = 2
                c.color = sp.color.copy(alpha: sp.color.alpha * CGFloat(d.alpha))
                c.birthRate = Float(perSecond * sp.weight * d.share)
                c.lifetime = life / Float(d.speed)
                c.velocity = v * d.speed
                c.velocityRange = v * 0.35
                c.emissionLongitude = rises ? .pi - tilt : tilt   // 0 is down, pi is up; positive tilt leans right either way
                c.emissionRange = kind == .rain ? 0.02 : kind == .fireflies ? .pi : 0.25
                c.scale = sp.scale * CGFloat(look.size) * d.scale
                c.scaleRange = c.scale * 0.4
                c.spin = calm ? 0 : sp.spin
                c.spinRange = calm ? 0 : sp.spin * 1.5
                c.alphaRange = kind == .snow ? 0.3 : 0
                if kind == .fireflies { c.alphaSpeed = -0.14; c.alphaRange = 0.5 }
                if kind == .bubbles { c.alphaSpeed = -0.05 }
                out.append(c)
            }
        }
        return out
    }

    /// A short one-shot puff of `kind` along `rect` (a pile sliding off, a snowball knocked over). Removes itself.
    public static func burst(in layer: CALayer, kind: ParticleKind, along rect: CGRect, count: Int = 40) {
        guard let img = image(specs(kind).first?.image ?? "dot") else { return }
        let e = CAEmitterLayer()
        e.frame = layer.bounds
        e.emitterShape = .line; e.emitterMode = .outline
        e.emitterPosition = CGPoint(x: rect.midX, y: rect.midY); e.emitterSize = CGSize(width: rect.width, height: 1)
        let c = CAEmitterCell()
        c.contents = img; c.contentsScale = 2
        let (r, g, b) = kind.pileRGB
        c.color = CGColor(red: r, green: g, blue: b, alpha: 1)
        c.birthRate = Float(count) / 0.15
        c.lifetime = 1.4
        c.velocity = 90; c.velocityRange = 60
        c.emissionLongitude = .pi; c.emissionRange = 1.2   // up, then gravity
        c.yAcceleration = -260            // y-up layer: pull down
        c.scale = specs(kind).first?.scale ?? 0.3; c.scaleRange = c.scale * 0.5
        c.alphaSpeed = -0.6
        e.emitterCells = [c]
        layer.addSublayer(e)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { e.birthRate = 0 }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) { e.removeFromSuperlayer() }
    }
}

/// A layer-hosting view that shows a `ParticleLook`. Changing the look crossfades: the old particles stop being born and
/// finish their fall while the new ones start. `overlay` sits above the particles for an app's own layers (piles). Since 1.6.
@MainActor public final class ParticleCanvas: NSView {
    public let overlay = CALayer()
    /// More particles per pixel, for small previews.
    public var boost: CGFloat = 1
    /// Particles are clipped this many points above the bottom edge (the Dock's top), so they stop there. Since 1.6.
    public var floor: CGFloat = 0 { didSet { if floor != oldValue { rebuild() } } }
    /// Rectangles (view coordinates, y up) the particles can't enter: they vanish at the edge, as if a window caught them. Since 1.6.
    public var blockers: [CGRect] = [] { didSet { if blockers != oldValue { applyMask() } } }
    private let clip = CALayer()
    private let maskLayer = CAShapeLayer()
    private var emitter = CAEmitterLayer()
    private var look: ParticleLook?
    private var applied = ""

    public override init(frame: NSRect) {
        super.init(frame: frame)
        layer = CALayer(); wantsLayer = true
        clip.masksToBounds = true; clip.addSublayer(emitter); layer?.addSublayer(clip); layer?.addSublayer(overlay)
    }
    public required init?(coder: NSCoder) { fatalError() }

    public func show(_ look: ParticleLook?) { self.look = look; rebuild() }

    public override func layout() { super.layout(); rebuild() }

    /// Cuts the blockers out of the clip layer. No blockers, no mask (and no extra rendering pass).
    private func applyMask() {
        guard !blockers.isEmpty, clip.bounds.width > 1 else { clip.mask = nil; return }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        let cut = CGMutablePath()
        for r in blockers { cut.addRect(r.offsetBy(dx: 0, dy: -clip.frame.minY)) }
        maskLayer.frame = clip.bounds
        maskLayer.path = CGPath(rect: clip.bounds, transform: nil).subtracting(cut, using: .winding)
        maskLayer.fillColor = CGColor(gray: 0, alpha: 1)
        if clip.mask !== maskLayer { clip.mask = maskLayer }
        CATransaction.commit()
    }

    private func rebuild() {
        guard bounds.width > 1, bounds.height > 1 else { return }   // a first layout at zero size would start the emitter dead
        let key = "\(bounds.size)|\(floor)|\(String(describing: look))|\(boost)|\(ProcessInfo.processInfo.isLowPowerModeEnabled)"
        guard key != applied else { return }
        let first = applied.isEmpty
        applied = key
        CATransaction.begin(); CATransaction.setDisableActions(true)
        overlay.frame = bounds
        let fl = min(max(0, floor), bounds.height - 2)
        clip.frame = CGRect(x: 0, y: fl, width: bounds.width, height: bounds.height - fl)
        let area = clip.bounds.size
        applyMask()
        if first || emitter.emitterCells == nil {
            BunnParticles.configure(emitter, size: area, look: look, boost: boost)
        } else {
            let old = emitter
            old.birthRate = 0
            let life = TimeInterval(old.emitterCells?.map(\.lifetime).max() ?? 0)
            DispatchQueue.main.asyncAfter(deadline: .now() + min(life, 30)) { old.removeFromSuperlayer() }
            emitter = CAEmitterLayer()
            clip.addSublayer(emitter)
            BunnParticles.configure(emitter, size: area, look: look, boost: boost)
        }
        CATransaction.commit()
    }
}

/// SwiftUI wrapper of `ParticleCanvas`. Round it with `cornerRadius`, never with a SwiftUI clip. Since 1.6.
public struct ParticleView: NSViewRepresentable {
    public var look: ParticleLook?
    public var boost: CGFloat
    public var cornerRadius: CGFloat
    public init(look: ParticleLook?, boost: CGFloat = 1, cornerRadius: CGFloat = 0) { self.look = look; self.boost = boost; self.cornerRadius = cornerRadius }
    public func makeNSView(context: Context) -> ParticleCanvas {
        let c = ParticleCanvas(frame: .zero)
        c.layer?.masksToBounds = cornerRadius > 0
        c.layer?.cornerRadius = cornerRadius; c.layer?.cornerCurve = .continuous
        return c
    }
    public func updateNSView(_ c: ParticleCanvas, context: Context) { c.boost = boost; c.show(look) }
}
