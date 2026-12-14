import SwiftUI
import BunnSDK

/// Three bunnies living on a hill at the foot of the window. Click one to make it hop.
struct BunnyMeadow: View {
    var mood: Mood
    var breed: Breed = .white
    var cold = false
    var outfit: [BunnyAccessory]?   // what to wear today; nil until a forecast arrives
    var earDroop: Double = 0
    @Environment(PlacesStore.self) private var store
    @Environment(\.controlActiveState) private var windowState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var poked: [Int: Date] = [:]

    private func wear(_ i: Int, sleeping: Bool) -> [BunnyAccessory] {
        if sleeping { return [.nightcap] }
        var w = outfit ?? Outfit.typical(mood.condition)
        // No sunglasses, sun hat or ice cream after dark.
        if mood.time == .night { w.removeAll { [.sunglasses, .boater, .iceCream].contains($0) } }
        if cold && !w.contains(.scarf) { w.append(.scarf) }
        // Each bunny holds something different when nothing is already in its paw.
        let holds = w.contains { [.umbrella, .kite, .lantern, .iceCream].contains($0) }
        if !holds {
            if mood.condition == .snow { w.append([.snowball, .cocoa, .snowball][i]) }
            else if cold && i != 0 { w.append(.cocoa) }
        }
        return w
    }

    private var asleep: Bool { mood.time == .night && [.clear, .partlyCloudy, .cloudy].contains(mood.condition) }

    var body: some View {
        let pal = mood.palette   // once per body, not once per frame
        GeometryReader { geo in
            TimelineView(.animation(minimumInterval: 1 / 15, paused: reduceMotion || windowState == .inactive)) { tl in
                ZStack(alignment: .bottomLeading) {
                    hill.fill(pal.top.opacity(0.55))
                    if mood.condition == .snow {
                        HillTop().stroke(.white.opacity(0.85), style: .init(lineWidth: 6, lineCap: .round))
                    }
                    if mood.condition == .rain || mood.condition == .storm { splashes(now: tl.date, width: geo.size.width) }
                    ForEach(0..<3, id: \.self) { i in
                        bunny(i, now: tl.date, width: geo.size.width, ink: pal.ink)
                    }
                }
            }
        }
        .frame(height: 118)
        .onChange(of: store.refreshTick) { for i in 0..<3 { poked[i] = Date() } }
        // Content scrolling underneath fades into the sky instead of showing through the hill.
        .background(alignment: .bottom) {
            LinearGradient(colors: [mood.palette.bottom.opacity(0), mood.palette.bottom.opacity(0.92), mood.palette.bottom],
                           startPoint: .top, endPoint: .bottom).frame(height: 150).allowsHitTesting(false)
        }
    }

    private var hill: some Shape { Hill() }

    /// Little ripples where raindrops hit the hill.
    private func splashes(now: Date, width: CGFloat) -> some View {
        let t = reduceMotion ? 0 : now.timeIntervalSinceReferenceDate
        return Canvas { ctx, size in
            for i in 0..<14 {
                let ph = (t * 1.3 + Double(i) * 0.37).truncatingRemainder(dividingBy: 1)
                let u = (sin(Double(i) * 12.9898) * 43758.5453).truncatingRemainder(dividingBy: 1).magnitude
                let x = u * size.width, y = size.height - 24 + CGFloat(i % 4) * 5
                let r = 2 + CGFloat(ph) * 6
                ctx.stroke(Path(ellipseIn: CGRect(x: x - r, y: y - r / 3, width: r * 2, height: r * 2 / 3)),
                           with: .color(.white.opacity(0.4 * (1 - ph))), lineWidth: 1)
            }
        }
        .allowsHitTesting(false)
    }

    private func bunny(_ i: Int, now: Date, width: CGFloat, ink: Color) -> some View {
        let heights: [CGFloat] = [92, 74, 62]
        let h = heights[i], w = h / 1.2
        let home = width * [0.1, 0.5, 0.74][i]
        let t = reduceMotion ? 0 : now.timeIntervalSinceReferenceDate + Double(i) * 3.7
        let sleeping = asleep && poked[i].map { now.timeIntervalSince($0) > 4 } ?? asleep

        // Each cycle: rest, then three hops out; the next cycle hops back.
        let cycle = 11.0 + Double(i) * 2.3, hopTime = 0.55, hops = 3.0, stride: CGFloat = 38
        let phase = t.truncatingRemainder(dividingBy: cycle)
        let back = Int(t / cycle) % 2 == 1
        let travelled = max(0, min(hops, (phase - (cycle - hops * hopTime)) / hopTime))
        var x = home + stride * CGFloat(back ? hops - travelled : travelled)
        var air = travelled > 0 && travelled < hops ? travelled.truncatingRemainder(dividingBy: 1) : 0
        if sleeping || reduceMotion { x = home; air = 0 }
        x = min(max(x, 0), width - w)
        // Below freezing they shiver.
        if cold && !sleeping && !reduceMotion && air == 0 { x += CGFloat(sin(t * 38)) * 0.9 }
        if let start = poked[i], now.timeIntervalSince(start) < hopTime, !reduceMotion {
            air = now.timeIntervalSince(start) / hopTime
        }
        let lift = CGFloat(sin(air * .pi)) * 30
        let twitch = reduceMotion ? 0 : max(0, sin(t * 9)) * (t.truncatingRemainder(dividingBy: 5.3) < 0.7 ? 1 : 0)

        let breeds = Breed.allCases
        return BunnyView(breed: breeds[(breed.rawValue + [0, 2, 5][i]) % breeds.count],
                         pose: sleeping ? .sleep : (air > 0.05 && air < 0.95 ? .leap : .sit),
                         wear: wear(i, sleeping: sleeping),
                         earTwitch: twitch,
                         stretch: air > 0 ? sin(air * .pi) : (sleeping && !reduceMotion ? sin(t * 1.4) * 0.15 : 0),
                         facingLeft: back || i == 2,
                         earDroop: earDroop)
            .frame(width: w, height: h)
            .overlay(alignment: .topTrailing) {
                if sleeping {
                    Text("z z").font(.serif(13).italic()).foregroundStyle(ink.opacity(0.5 + 0.3 * sin(t)))
                        .offset(x: -w * 0.1, y: h * 0.42)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { poked[i] = Date() }
            .offset(x: x, y: -lift - [4, 14, 8][i])
    }
}

private struct Hill: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: 0, y: r.maxY - 26))
        p.addCurve(to: CGPoint(x: r.maxX, y: r.maxY - 22),
                   control1: CGPoint(x: r.width * 0.3, y: r.maxY - 52), control2: CGPoint(x: r.width * 0.65, y: r.maxY + 2))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        p.addLine(to: CGPoint(x: 0, y: r.maxY))
        p.closeSubpath()
        return p
    }
}

private struct HillTop: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: 0, y: r.maxY - 26))
        p.addCurve(to: CGPoint(x: r.maxX, y: r.maxY - 22),
                   control1: CGPoint(x: r.width * 0.3, y: r.maxY - 52), control2: CGPoint(x: r.width * 0.65, y: r.maxY + 2))
        return p
    }
}
