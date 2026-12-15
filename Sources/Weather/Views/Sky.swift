import SwiftUI
import BunnSDK

/// Gradient sky with stars at night and falling rain or snow.
struct Sky: View {
    var mood: Mood
    var windy = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.controlActiveState) private var windowState

    var body: some View {
        let p = mood.palette
        ZStack {
            LinearGradient(colors: [p.top, p.bottom], startPoint: .top, endPoint: .bottom)
                .id("\(mood.time)\(mood.condition)")
                .transition(.opacity)
            if !reduceMotion, windowState != .inactive, let look = particleLook {
                ParticleView(look: look)   // Core Animation emitter: the WindowServer animates it, no per-frame drawing here
            }
            if true {
                TimelineView(.animation(minimumInterval: 1 / 20, paused: reduceMotion || windowState == .inactive)) { tl in
                    Canvas { ctx, size in
                        let t = reduceMotion ? 0 : tl.date.timeIntervalSinceReferenceDate
                        if p.stars { stars(&ctx, size, t) }
                        switch mood.condition {
                        case .rain, .snow: break
                        case .storm: lightning(&ctx, size, t)
                        case .fog: fog(&ctx, size, t)
                        case .cloudy: clouds(&ctx, size, t, count: 7, opacity: 0.22)
                        case .partlyCloudy: clouds(&ctx, size, t, count: 3, opacity: 0.18)
                        case .clear: if mood.time != .night { sun(&ctx, size, t) }
                        }
                        if windy { wind(&ctx, size, t) }
                    }
                }
            }
        }
        .animation(.easeInOut(duration: 0.8), value: mood)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// Stable pseudo-random 0…1 per index.
    /// What falls in this sky, drawn by the shared particle engine (SDK 1.6).
    private var particleLook: ParticleLook? {
        switch mood.condition {
        case .rain: ParticleLook(kind: .rain, amount: 1.2, size: 0.9, wind: windy ? 0.45 : 0.15)
        case .storm: ParticleLook(kind: .rain, amount: 2.4, size: 1, wind: 0.5)
        case .snow: ParticleLook(kind: .snow, amount: 1.4, size: 0.7, wind: windy ? 0.5 : 0, sway: 0.5, depth: true)
        case .clear where mood.time == .night: ParticleLook(kind: .fireflies, amount: 1)
        default: nil
        }
    }

    private func r(_ i: Int, _ salt: Double) -> Double {
        let v = sin(Double(i) * 12.9898 + salt * 78.233) * 43758.5453
        return v - v.rounded(.down)
    }

    private func stars(_ ctx: inout GraphicsContext, _ size: CGSize, _ t: Double) {
        for i in 0..<140 {
            let d = 0.8 + r(i, 3) * 1.6
            let twinkle = 0.35 + 0.5 * abs(sin(t * (0.2 + r(i, 4) * 0.6) + r(i, 5) * 6))
            let rect = CGRect(x: r(i, 1) * size.width, y: r(i, 2) * size.height * 0.75, width: d, height: d)
            ctx.fill(Path(ellipseIn: rect), with: .color(Palette.creamBase.opacity(twinkle)))
        }
    }

    /// A bolt and a white flash every ~8 s.
    private func lightning(_ ctx: inout GraphicsContext, _ size: CGSize, _ t: Double) {
        let cycle = 8.0, k = Int(t / cycle), ph = t.truncatingRemainder(dividingBy: cycle)
        guard ph < 0.35 else { return }
        let flash = ph < 0.08 || (ph > 0.16 && ph < 0.22) ? 0.3 : 0.08
        ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.white.opacity(flash)))
        var x = r(k, 7) * size.width * 0.7 + size.width * 0.15, y = 0.0
        var bolt = Path(); bolt.move(to: CGPoint(x: x, y: y))
        for j in 0..<7 { x += (r(k * 10 + j, 8) - 0.5) * 70; y += size.height * 0.1; bolt.addLine(to: CGPoint(x: x, y: y)) }
        ctx.stroke(bolt, with: .color(.white.opacity(0.9)), style: .init(lineWidth: 2, lineJoin: .round))
    }

    private func fog(_ ctx: inout GraphicsContext, _ size: CGSize, _ t: Double) {
        for i in 0..<5 {
            let w = size.width * (0.7 + r(i, 1) * 0.5)
            let x = (r(i, 2) * size.width + t * (6 + r(i, 3) * 8)).truncatingRemainder(dividingBy: size.width + w) - w
            let y = size.height * (0.15 + 0.17 * Double(i))
            var c = ctx; c.addFilter(.blur(radius: 40))
            c.fill(Path(ellipseIn: CGRect(x: x, y: y, width: w, height: size.height * 0.16)), with: .color(.white.opacity(0.14)))
        }
    }

    private func clouds(_ ctx: inout GraphicsContext, _ size: CGSize, _ t: Double, count: Int, opacity: Double) {
        for i in 0..<count {
            let w = 140 + r(i, 1) * 120
            let x = (r(i, 2) * size.width + t * (4 + r(i, 3) * 6)).truncatingRemainder(dividingBy: size.width + w) - w
            let y = 20 + r(i, 4) * size.height * 0.45
            var c = ctx; c.addFilter(.blur(radius: 10))
            for (dx, dy, k) in [(0.0, 0.3, 0.5), (0.25, 0.0, 0.6), (0.5, 0.15, 0.55), (0.7, 0.35, 0.4)] {
                let d = w * k * 0.5
                c.fill(Path(ellipseIn: CGRect(x: x + w * dx, y: y + w * dy * 0.4, width: d * 1.6, height: d)), with: .color(.white.opacity(opacity)))
            }
        }
    }

    private func sun(_ ctx: inout GraphicsContext, _ size: CGSize, _ t: Double) {
        let c = CGPoint(x: size.width * 0.85, y: 30), pulse = 1 + 0.04 * sin(t * 0.7)
        var g = ctx; g.addFilter(.blur(radius: 30))
        g.fill(Path(ellipseIn: CGRect(x: c.x - 150 * pulse, y: c.y - 150 * pulse, width: 300 * pulse, height: 300 * pulse)), with: .color(Color(hex: 0xFFE9B0).opacity(0.3)))
        for i in 0..<8 {
            let a = Double(i) * .pi / 4 + t * 0.03
            var ray = Path(); ray.move(to: CGPoint(x: c.x + cos(a) * 70, y: c.y + sin(a) * 70)); ray.addLine(to: CGPoint(x: c.x + cos(a) * 130, y: c.y + sin(a) * 130))
            ctx.stroke(ray, with: .color(Color(hex: 0xFFE9B0).opacity(0.18)), style: .init(lineWidth: 6, lineCap: .round))
        }
    }

    /// Streaks and tumbling leaves blowing left to right.
    private func wind(_ ctx: inout GraphicsContext, _ size: CGSize, _ t: Double) {
        for i in 0..<14 {
            let x = (r(i, 1) + t * (0.12 + r(i, 2) * 0.1)).truncatingRemainder(dividingBy: 1) * (size.width + 200) - 100
            let y = r(i, 3) * size.height
            var s = Path(); s.move(to: CGPoint(x: x, y: y)); s.addQuadCurve(to: CGPoint(x: x + 70, y: y), control: CGPoint(x: x + 35, y: y - 6))
            ctx.stroke(s, with: .color(.white.opacity(0.18)), style: .init(lineWidth: 1, lineCap: .round))
        }
        for i in 0..<6 {
            let x = (r(i, 6) + t * (0.1 + r(i, 7) * 0.08)).truncatingRemainder(dividingBy: 1) * (size.width + 80) - 40
            let y = r(i, 8) * size.height * 0.8 + sin(t * 2 + Double(i)) * 18
            var c = ctx; c.translateBy(x: x, y: y); c.rotate(by: .radians(t * 2 + Double(i)))
            c.fill(Path(ellipseIn: CGRect(x: -5, y: -2.5, width: 10, height: 5)), with: .color(Color(hex: 0xC98B52).opacity(0.7)))
        }
    }
}
