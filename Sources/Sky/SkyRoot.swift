import SwiftUI
import BunnSDK

private let pal = Palette.make(.night, .clear)

struct SkyRoot: View {
    @Environment(\.accessibilityReduceMotion) private var reduce
    private var m: SkyModel { SkyModel.shared }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            if m.place == nil { empty } else { content }
        }
        .padding(.top, 34)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(LinearGradient(colors: [pal.top, pal.bottom], startPoint: .top, endPoint: .bottom))
        .foregroundStyle(pal.ink)
        .environment(\.colorScheme, .dark)
        .task { await m.refresh() }
    }

    private var header: some View {
        HStack(spacing: 12) {
            BunnyMascot(SkyModule.logo).frame(width: 34, height: 41)
            Text("Bunnsky").font(.serif(26, .semibold))
            Spacer()
            if let p = m.place {
                Label(p.name, systemImage: "location.fill").font(.system(size: 12, weight: .medium, design: .rounded)).foregroundStyle(pal.inkSoft)
            }
        }
        .padding(.horizontal, 24)
    }

    private var empty: some View {
        VStack(spacing: 14) {
            BunnyView(breed: .blackTan, pose: .sleep, wear: [.nightcap]).frame(width: 120, height: 144)
            Text("Which sky?").font(.serif(19, .medium))
            Text("Bunnsky looks at the sky over your place in Bunnweather. Open Bunnweather and add or allow a place, then come back.")
                .font(.system(size: 13, design: .rounded)).foregroundStyle(pal.inkSoft).multilineTextAlignment(.center).frame(maxWidth: 380)
            Button { Task { await m.refresh(force: true) } } label: { Label("Try again", systemImage: "arrow.clockwise") }
                .buttonStyle(BunnyButtonStyle(prominent: true))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity).padding(.bottom, 60)
    }

    // MARK: With a place

    private var content: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                banner
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 14, alignment: .top)], spacing: 14) {
                    lightCard
                    moonCard
                    if let s = m.shower { showerCard(s) }
                    if let level = m.auroraLevel { auroraCard(level) }
                    settingsCard
                }
            }
            .padding(.horizontal, 24).padding(.bottom, 24)
        }
    }

    private var banner: some View {
        let phase = SkyMoon.phase(.now), rating = m.rating
        return ZStack(alignment: .leading) {
            SkyCanvas(phase: phase).clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            VStack(alignment: .leading, spacing: 6) {
                Text("Tonight").font(.serif(14)).foregroundStyle(pal.inkSoft)
                Text(rating?.verdict ?? "Checking the sky…").font(.serif(26, .semibold)).fixedSize(horizontal: false, vertical: true)
                Text("\(SkyMoon.name(phase)) · \(Int((SkyMoon.illumination(phase) * 100).rounded()))% lit")
                    .font(.system(size: 12, weight: .medium, design: .rounded)).foregroundStyle(pal.inkSoft)
            }
            .padding(24).frame(maxWidth: 420, alignment: .leading)
        }
        .frame(height: 190)
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(pal.ink.opacity(0.1), lineWidth: 0.5))
        .accessibilityElement(children: .combine)
    }

    private func time(_ d: Date) -> String {
        var f = Date.FormatStyle(date: .omitted, time: .shortened); f.timeZone = m.zone
        return d.formatted(f)
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack { Text(label).foregroundStyle(pal.inkSoft); Spacer(minLength: 8); Text(value).fontWeight(.semibold) }
            .font(.system(size: 13, design: .rounded))
    }

    private var lightCard: some View {
        Card(title: "Light", symbol: "sunset.fill", palette: pal) {
            if let l = m.light {
                row("Sunrise", time(l.sunrise))
                row("Golden hour", "\(time(l.goldenEveningStart)) to \(time(l.sunset))")
                row("Sunset", time(l.sunset))
                row("Blue hour", "\(time(l.sunset)) to \(time(l.blueEveningEnd))")
            } else {
                Text("The sun does not rise or set here today.").font(.system(size: 13, design: .rounded)).foregroundStyle(pal.inkSoft)
            }
        }
    }

    private var moonCard: some View {
        let now = Date(), p = SkyMoon.phase(now)
        func day(_ d: Date) -> String { d.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)) }
        return Card(title: "Moon", symbol: SkyMoon.symbol(p), palette: pal) {
            row("Phase", SkyMoon.name(p))
            row("Lit", "\(Int((SkyMoon.illumination(p) * 100).rounded()))%")
            row("Next full moon", day(SkyMoon.next(0.5, after: now)))
            row("Next new moon", day(SkyMoon.next(0, after: now)))
        }
    }

    private func showerCard(_ s: SkyShower.Next) -> some View {
        Card(title: "Meteor showers", symbol: "sparkles", palette: pal) {
            Text(SkyShower.line(s)).font(.serif(17, .medium))
            Text("Up to \(s.shower.rate) an hour under a dark sky" + (s.active ? " · active now" : ""))
                .font(.system(size: 12, design: .rounded)).foregroundStyle(pal.inkSoft)
            if let note = SkyShower.moonNote(s) { Text(note).font(.system(size: 12, design: .rounded)).foregroundStyle(pal.inkSoft) }
        }
    }

    private func auroraCard(_ level: SkyAurora.Level) -> some View {
        Card(title: "Aurora", symbol: "wand.and.stars", palette: pal) {
            Text(level == .likely ? "Likely tonight" : level == .possible ? "Possible tonight" : "Quiet tonight").font(.serif(17, .medium))
            Text("A rough guide from NOAA's Kp forecast (\(String(format: "%.1f", m.maxKp ?? 0)) in the next hours; about \(m.needed ?? 0) is needed this far \(m.place.map { $0.lat >= 0 ? "north" : "south" } ?? "north")). Look away from city lights.")
                .font(.system(size: 12, design: .rounded)).foregroundStyle(pal.inkSoft)
        }
    }

    private var settingsCard: some View {
        Card(title: "Tell me", symbol: "bell", palette: pal) {
            BunnyToggle(isOn: Binding(get: { m.notify }, set: { m.setNotify($0) }), title: "Look up tonight",
                        subtitle: "One notification after sunset on clear nights.")
            if m.needed != nil {
                BunnyToggle(isOn: Binding(get: { m.aurora }, set: { m.setAurora($0) }), title: "Aurora chance",
                            subtitle: "Fetches NOAA's forecast, at most every 3 hours.")
            }
        }
    }
}

/// The night sky behind the verdict: a gradient, slowly twinkling stars and the moon with its real phase.
/// Redraws about 8 times a second, and not at all while the window is inactive or Reduce Motion is on.
private struct SkyCanvas: View {
    var phase: Double
    @Environment(\.accessibilityReduceMotion) private var reduce
    @Environment(\.controlActiveState) private var windowState

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 8, paused: reduce || windowState == .inactive)) { tl in
            Canvas { ctx, size in
                ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .linearGradient(
                    Gradient(colors: [Color(red: 0.05, green: 0.07, blue: 0.18), Color(red: 0.16, green: 0.14, blue: 0.34)]),
                    startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
                let t = reduce ? 0 : tl.date.timeIntervalSinceReferenceDate
                for i in 0..<70 {
                    let h = Double((i &* 2654435761) % 10007) / 10007, v = Double((i &* 40503 &+ 17) % 9973) / 9973
                    let tw = reduce ? 0.7 : 0.45 + 0.4 * sin(t * (0.6 + h) + Double(i))
                    let r = 0.6 + v * 1.3
                    ctx.fill(Path(ellipseIn: CGRect(x: h * size.width, y: v * size.height * 0.9, width: r, height: r)), with: .color(.white.opacity(tw)))
                }
                moon(&ctx, center: CGPoint(x: size.width - 110, y: size.height / 2), radius: 46)
            }
        }
        .accessibilityHidden(true)
    }

    /// A dark disc with the lit part on top: the limb on the lit side, back along the terminator (an ellipse of width cos(2πp)).
    private func moon(_ ctx: inout GraphicsContext, center c: CGPoint, radius r: Double) {
        let glow = Path(ellipseIn: CGRect(x: c.x - r * 1.8, y: c.y - r * 1.8, width: r * 3.6, height: r * 3.6))
        ctx.fill(glow, with: .radialGradient(Gradient(colors: [.white.opacity(0.16), .clear]), center: c, startRadius: r * 0.9, endRadius: r * 1.8))
        ctx.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)), with: .color(Color(red: 0.2, green: 0.22, blue: 0.36)))
        let side = phase < 0.5 ? 1.0 : -1.0, k = cos(2 * .pi * phase)
        var lit = Path()
        let steps = 48
        for i in 0...steps {
            let a = -Double.pi / 2 + Double.pi * Double(i) / Double(steps)
            let p = CGPoint(x: c.x + side * r * cos(a), y: c.y + r * sin(a))
            i == 0 ? lit.move(to: p) : lit.addLine(to: p)
        }
        for i in 0...steps {
            let a = Double.pi / 2 - Double.pi * Double(i) / Double(steps)
            lit.addLine(to: CGPoint(x: c.x + side * r * k * cos(a), y: c.y + r * sin(a)))
        }
        lit.closeSubpath()
        ctx.fill(lit, with: .color(Color(red: 0.97, green: 0.94, blue: 0.84)))
    }
}

/// The menu bar pop-up row on a great night.
struct SkyPeekRow: View {
    var palette: Palette
    var text: String
    var body: some View {
        Button { NSWorkspace.shared.open(URL(string: "bunnsuite://sky")!) } label: {
            HStack(spacing: 10) {
                Image(systemName: "moon.stars.fill").font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Palette.navy).frame(width: 28, height: 28).background(Circle().fill(Palette.gold))
                VStack(alignment: .leading, spacing: 1) {
                    Text("Bunnsky").font(.serif(15, .medium))
                    Text(text).font(.system(size: 11, weight: .medium, design: .rounded)).foregroundStyle(palette.inkSoft).lineLimit(1)
                }
                Spacer(minLength: 4)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(scale: 0.98))
        .accessibilityLabel("\(text). Open Bunnsky")
    }
}
