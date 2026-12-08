import SwiftUI

/// Gradient sky with stars at night and falling rain or snow.
struct Sky: View {
    var mood: Mood
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.controlActiveState) private var windowState

    var body: some View {
        let p = mood.palette
        ZStack {
            LinearGradient(colors: [p.top, p.bottom], startPoint: .top, endPoint: .bottom)
                .id("\(mood.time)\(mood.condition)")
                .transition(.opacity)
            if p.stars || mood.condition == .rain || mood.condition == .storm || mood.condition == .snow {
                TimelineView(.animation(minimumInterval: 1 / 20, paused: reduceMotion || windowState == .inactive)) { tl in
                    Canvas { ctx, size in
                        let t = reduceMotion ? 0 : tl.date.timeIntervalSinceReferenceDate
                        if p.stars { stars(&ctx, size, t) }
                        switch mood.condition {
                        case .rain, .storm: rain(&ctx, size, t)
                        case .snow: snow(&ctx, size, t)
                        default: break
                        }
                    }
                }
            }
        }
        .animation(.easeInOut(duration: 0.8), value: mood)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// Stable pseudo-random 0…1 per index.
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

    private func rain(_ ctx: inout GraphicsContext, _ size: CGSize, _ t: Double) {
        for i in 0..<160 {
            let y = (r(i, 2) + t * (0.7 + r(i, 3) * 0.4)).truncatingRemainder(dividingBy: 1) * (size.height + 30) - 20
            let x = r(i, 1) * (size.width + 100) - y * 0.12
            var p = Path()
            p.move(to: CGPoint(x: x, y: y))
            p.addLine(to: CGPoint(x: x - 1.8, y: y + 14))
            ctx.stroke(p, with: .color(.white.opacity(0.22)), lineWidth: 1)
        }
    }

    private func snow(_ ctx: inout GraphicsContext, _ size: CGSize, _ t: Double) {
        for i in 0..<120 {
            let y = (r(i, 2) + t * (0.025 + r(i, 3) * 0.035)).truncatingRemainder(dividingBy: 1) * size.height
            let x = r(i, 1) * size.width + sin(t * 0.6 + r(i, 4) * 6) * 12
            let d = 1.5 + r(i, 5) * 3
            ctx.fill(Path(ellipseIn: CGRect(x: x, y: y, width: d, height: d)), with: .color(.white.opacity(0.75)))
        }
    }
}
