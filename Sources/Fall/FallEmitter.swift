import SwiftUI
import AppKit
import QuartzCore
import BunnSDK

/// Particle images are drawn once and cached; the WindowServer animates the cells, so Bunnfall runs no per-frame code.
@MainActor enum FallImages {
    private static var cache: [String: CGImage] = [:]

    private static func draw(_ w: Int, _ h: Int, _ body: (CGContext) -> Void) -> CGImage? {
        guard let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        body(c); return c.makeImage()
    }

    static func image(_ key: String) -> CGImage? {
        if let i = cache[key] { return i }
        let img: CGImage?
        switch key {
        case "dot":     // soft round flake
            img = draw(32, 32) { c in
                let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [CGColor(gray: 1, alpha: 1), CGColor(gray: 1, alpha: 0)] as CFArray, locations: [0.3, 1])!
                c.drawRadialGradient(g, startCenter: CGPoint(x: 16, y: 16), startRadius: 0, endCenter: CGPoint(x: 16, y: 16), endRadius: 16, options: [])
            }
        case "petal":
            img = draw(20, 30) { c in c.setFillColor(CGColor(gray: 1, alpha: 1)); c.fillEllipse(in: CGRect(x: 2, y: 2, width: 16, height: 26)) }
        case "streak":
            img = draw(4, 30) { c in
                c.addPath(CGPath(roundedRect: CGRect(x: 0.5, y: 0, width: 3, height: 30), cornerWidth: 1.5, cornerHeight: 1.5, transform: nil))
                c.setFillColor(CGColor(gray: 1, alpha: 1)); c.fillPath()
            }
        case "confetti":
            img = draw(12, 18) { c in c.setFillColor(CGColor(gray: 1, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: 12, height: 18)) }
        case "carrot":
            img = draw(20, 40) { c in
                c.setFillColor(CGColor(red: 0.96, green: 0.52, blue: 0.12, alpha: 1))
                c.move(to: CGPoint(x: 2, y: 28)); c.addLine(to: CGPoint(x: 18, y: 28)); c.addLine(to: CGPoint(x: 10, y: 1)); c.closePath(); c.fillPath()
                c.setFillColor(CGColor(red: 0.35, green: 0.7, blue: 0.3, alpha: 1))
                c.fillEllipse(in: CGRect(x: 3, y: 28, width: 6, height: 11)); c.fillEllipse(in: CGRect(x: 11, y: 28, width: 6, height: 11))
            }
        case "leaf", "star":
            img = symbol(key == "leaf" ? "leaf.fill" : "star.fill", px: 40)
        case "bunny", "bunnyBeanie":
            let wear: [BunnyAccessory] = key == "bunny" ? [] : [.beanie]
            let r = ImageRenderer(content: BunnyView(pose: .sit, wear: wear).frame(width: 34, height: 41))
            r.scale = 2
            img = r.cgImage
        default: img = nil
        }
        if let img { cache[key] = img }
        return img
    }

    /// An SF Symbol painted white, so a cell's `color` tints it.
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
}

/// Turns the settings into the cells of one emitter that runs along the top edge of a screen.
@MainActor enum FallEmitter {
    private struct Spec { var image: String; var color: CGColor; var scale: CGFloat; var spin: CGFloat; var weight: Double }

    private static func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor { CGColor(red: r, green: g, blue: b, alpha: a) }

    private static func specs(_ kind: FallKind) -> [Spec] {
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
        case .auto: return []
        }
    }

    private static func baseSpeed(_ k: FallKind) -> CGFloat {
        switch k { case .snow: 55; case .leaves: 75; case .blossom: 55; case .rain: 750; case .carrots: 95; case .party: 120; case .bunnies: 45; case .auto: 0 }
    }
    private static func density(_ k: FallKind) -> Double {
        switch k { case .snow: 1; case .leaves: 0.35; case .blossom: 0.6; case .rain: 1; case .carrots: 0.15; case .party: 0.4; case .bunnies: 0.04; case .auto: 0 }
    }

    /// Particles on screen at once for this size of screen. Halved in Low Power Mode, one step lower with Reduce Motion.
    static func alive(_ kind: FallKind, _ s: FallSettings, area: CGFloat, calm: Bool) -> Double {
        let table: [Double] = [30, 90, 200, 420]
        var n = table[s.amount] * density(kind) * Double(area / 1_300_000)
        if ProcessInfo.processInfo.isLowPowerModeEnabled { n /= 2 }
        if calm { n *= 0.6 }
        return max(kind == .bunnies ? 1 : 8, n)
    }

    static func configure(_ e: CAEmitterLayer, size: CGSize, kind: FallKind?, s: FallSettings, boost: CGFloat = 1) {
        e.frame = CGRect(origin: .zero, size: size)
        guard let kind, kind != .auto, size.width > 1, size.height > 1 else { e.emitterCells = nil; e.birthRate = 0; return }
        let calm = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let tilt = CGFloat(s.wind) * 0.28
        let shift = tan(tilt) * size.height
        e.emitterShape = .line
        e.emitterSize = CGSize(width: size.width + abs(shift), height: 1)
        e.emitterPosition = CGPoint(x: size.width / 2 - shift / 2, y: size.height + 30)
        e.renderMode = .unordered
        let speedMul: CGFloat = [0.6, 1, 1.7][s.speed] * (calm ? 0.6 : 1)
        let sizeMul: CGFloat = [0.7, 1, 1.5][s.size]
        let v = baseSpeed(kind) * speedMul
        let life = Float((size.height + 80) / (v * 0.7))
        let perSecond = alive(kind, s, area: size.width * size.height * boost, calm: calm) / Double(life)
        e.emitterCells = specs(kind).compactMap { sp in
            guard let img = FallImages.image(sp.image) else { return nil }
            let c = CAEmitterCell()
            c.contents = img
            c.contentsScale = 2
            c.color = sp.color
            c.birthRate = Float(perSecond * sp.weight)
            c.lifetime = life
            c.velocity = v
            c.velocityRange = v * 0.35
            c.emissionLongitude = tilt          // CoreAnimation's longitude 0 points down the y-up layer (measured), positive leans right
            c.emissionRange = kind == .rain ? 0.02 : 0.25
            c.scale = sp.scale * sizeMul
            c.scaleRange = sp.scale * sizeMul * 0.4
            c.spin = calm ? 0 : sp.spin
            c.spinRange = calm ? 0 : sp.spin * 1.5
            c.alphaRange = kind == .snow ? 0.3 : 0
            return c
        }
        e.birthRate = 1
    }
}

/// The layer-backed view of one screen: the emitter and the piles drawn over it. Also used (without piles) for the preview in the page.
@MainActor final class FallCanvas: NSView {
    let emitter = CAEmitterLayer()
    let pile = CAShapeLayer()
    private var kind: FallKind?
    private var settings = FallSettings()
    private var applied = ""
    /// The preview card is small, so it asks for more particles per pixel.
    var boost: CGFloat = 1

    override init(frame: NSRect) {
        super.init(frame: frame)
        layer = CALayer(); wantsLayer = true
        layer?.addSublayer(emitter); layer?.addSublayer(pile)
        pile.actions = ["path": NSNull(), "fillColor": NSNull()]
    }
    required init?(coder: NSCoder) { fatalError() }

    func apply(kind: FallKind?, settings: FallSettings) {
        self.kind = kind; self.settings = settings
        rebuild()
    }

    override func layout() { super.layout(); rebuild() }

    private func rebuild() {
        guard bounds.width > 1, bounds.height > 1 else { return }   // a first layout at zero size would start the emitter dead
        let key = "\(bounds.size)|\(kind?.rawValue ?? "-")|\(settings.amount)\(settings.speed)\(settings.size)\(settings.wind)"
        guard key != applied else { return }
        applied = key
        CATransaction.begin(); CATransaction.setDisableActions(true)
        FallEmitter.configure(emitter, size: bounds.size, kind: kind, s: settings, boost: boost)
        pile.frame = bounds
        CATransaction.commit()
    }
}
