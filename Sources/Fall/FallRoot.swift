import SwiftUI
import BunnSDK

private let pal = Palette.make(.night, .clear)

enum FallTab: String, CaseIterable { case look = "Look", place = "Where", time = "When", bunny = "Bunny" }

/// Every tab scrolls inside the same centred column, like Bunnclock.
private struct Column<Content: View>: View {
    var width: CGFloat = 900
    @ViewBuilder var content: Content
    var body: some View {
        ScrollView {
            VStack(spacing: 14) { content }
                .frame(maxWidth: width)
                .padding(.horizontal, 24).padding(.bottom, 20)
                .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.never)
    }
}

/// Two cards side by side when there is room, stacked when not.
private struct Pair<A: View, B: View>: View {
    @ViewBuilder var a: A
    @ViewBuilder var b: B
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 14) { a.frame(minWidth: 340); b.frame(minWidth: 340) }
            VStack(spacing: 14) { a; b }
        }
    }
}

/// The page: header with tabs and the one main switch, then Look · Where · When · Bunny.
struct FallRoot: View {
    @AppStorage(FallData.Key.tab, store: FallData.store) private var tabRaw = FallTab.look.rawValue
    @AppStorage(FallData.Key.on, store: FallData.store) private var on = false
    @AppStorage(FallData.Key.kind, store: FallData.store) private var kindRaw = "snow"
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var autoNow: FallKind?

    private var kind: FallKind { FallKind(rawValue: kindRaw) ?? .snow }
    private var shown: ParticleKind? { kind == .auto ? autoNow?.particle : kind.particle }

    var body: some View {
        let tab = FallTab(rawValue: tabRaw) ?? .look
        VStack(alignment: .leading, spacing: 16) {
            header(tab)
            Group {
                switch tab {
                case .look: FallLookTab(shown: shown, autoNow: autoNow)
                case .place: FallPlaceTab()
                case .time: FallTimeTab(auto: kind == .auto)
                case .bunny: FallBunnyTab(shown: shown)
                }
            }
            .id(tab).transition(.opacity)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.top, 34)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .animation(.easeOut(duration: 0.18), value: tabRaw)
        .background(LinearGradient(colors: [pal.top, pal.bottom], startPoint: .top, endPoint: .bottom))
        .foregroundStyle(pal.ink)
        .environment(\.colorScheme, .dark)
        .background {   // ⌘1 to ⌘4 switch tabs
            HStack {
                ForEach(Array(FallTab.allCases.enumerated()), id: \.offset) { i, t in
                    Button(t.rawValue) { tabRaw = t.rawValue }.keyboardShortcut(KeyEquivalent(Character("\(i + 1)")), modifiers: .command)
                }
            }.opacity(0).frame(width: 0, height: 0).accessibilityHidden(true)
        }
        .task(id: kindRaw) { autoNow = kind == .auto ? await FallController.resolveAuto() : nil }
    }

    private func header(_ tab: FallTab) -> some View {
        HStack(spacing: 12) {
            BunnyMascot(Mascot(breed: "white", wear: FallLookTab.wear(shown))).frame(width: 34, height: 41)
                .animation(bunnySpring(reduce), value: kindRaw)
            Text("Bunnfall").font(.serif(26, .semibold))
            Spacer()
            BunnyChips(options: FallTab.allCases.map { (id: $0.rawValue, label: $0.rawValue) },
                       selection: Binding(get: { tab.rawValue }, set: { tabRaw = $0 }))
            Button { withAnimation(bunnySpring(reduce)) { on.toggle() } } label: {
                Label(on ? "Stop" : "Let it fall", systemImage: on ? "stop.fill" : "snowflake")
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(BunnyButtonStyle(prominent: true))
        }
        .padding(.horizontal, 24)
    }
}

// MARK: - Look

private struct FallLookTab: View {
    var shown: ParticleKind?
    var autoNow: FallKind?
    @Environment(SuiteVisibility.self) private var visibility
    @Environment(\.accessibilityReduceMotion) private var reduce
    @AppStorage(FallData.Key.on, store: FallData.store) private var on = false
    @AppStorage(FallData.Key.kind, store: FallData.store) private var kindRaw = "snow"
    @AppStorage(FallData.Key.second, store: FallData.store) private var secondRaw = ""
    @AppStorage(FallData.Key.amount, store: FallData.store) private var amount = 1
    @AppStorage(FallData.Key.speed, store: FallData.store) private var speed = 1
    @AppStorage(FallData.Key.size, store: FallData.store) private var size = 1
    @AppStorage(FallData.Key.wind, store: FallData.store) private var wind = 0
    @AppStorage(FallData.Key.gust, store: FallData.store) private var gust = 1
    @AppStorage(FallData.Key.sway, store: FallData.store) private var sway = 1
    @AppStorage(FallData.Key.depth, store: FallData.store) private var depth = true
    @AppStorage(FallData.Key.settle, store: FallData.store) private var settle = true
    @AppStorage(FallData.Key.bottom, store: FallData.store) private var bottom = true
    @AppStorage(FallData.Key.behind, store: FallData.store) private var behind = false
    @AppStorage(FallData.Key.bunny, store: FallData.store) private var bunny = false
    @AppStorage(FallData.Key.bunnyMinutes, store: FallData.store) private var bunnyMinutes = 0.0
    @AppStorage(FallData.Key.bunnySpeed, store: FallData.store) private var bunnySpeed = 1
    @State private var saved = FallPreset.saved()
    @State private var naming = false
    @State private var newName = ""
    @State private var hoverPreset: String?

    private var kind: FallKind { FallKind(rawValue: kindRaw) ?? .snow }
    private var current: FallSettings { var s = FallSettings.load(); s.on = true; return s }
    private var look: FallSettings.Look { current.look }
    private var previewLook: ParticleLook? { shown.map { FallLook.make(current, kind: $0, weather: nil, fewer: false, area: 0) } }
    private var second: Binding<String> { Binding(get: { secondRaw }, set: { secondRaw = $0 == kindRaw ? "" : $0 }) }
    private var auto: Binding<Bool> {
        Binding(get: { kind == .auto }, set: { kindRaw = $0 ? FallKind.auto.rawValue : (autoNow ?? .snow).rawValue })
    }
    private var windSide: Binding<Int> { Binding(get: { wind.signum() }, set: { wind = $0 * max(1, abs(wind)) }) }
    private var windStrong: Binding<Bool> { Binding(get: { abs(wind) == 2 }, set: { wind = wind.signum() * ($0 ? 2 : 1) }) }

    static let weather: [FallKind] = [.snow, .rain, .leaves, .blossom, .dandelion, .fireflies]
    static let fun: [FallKind] = [.carrots, .party, .bunnies, .bubbles, .hearts, .halloween]

    var body: some View {
        Column {
            VStack(alignment: .leading, spacing: 8) {
                FallDesktop(look: visibility.visible ? previewLook : nil, kind: shown, empty: shown == nil, behind: $behind,
                            settles: settle && (shown?.settles ?? false), dock: bottom && (shown?.settles ?? false),
                            bunnyStage: bunny && shown == .snow ? max(1, FallBunny.stage(minutes: bunnyMinutes, speed: bunnySpeed)) : 0)
                Text(on ? FallController.shared.status : "Off · press Let it fall to start")
                    .font(.serif(13)).foregroundStyle(pal.inkSoft).padding(.leading, 4)
            }
            presets
            Card(title: "What falls", symbol: "snowflake", palette: pal) {
                BunnyToggle(isOn: auto, title: "Auto",
                            subtitle: "Follows your weather, the season and holidays." + (kind == .auto ? " Now: \(autoNow?.label.lowercased() ?? "nothing")." : ""))
                group("Weather", Self.weather)
                group("Just for fun", Self.fun)
                if kind != .auto {
                    SettingsRow(title: "Mix in") {
                        BunnyMenu(options: [("", "Nothing")] + FallKind.allCases.filter { $0 != .auto && $0.rawValue != kindRaw }.map { ($0.rawValue, $0.label) }, selection: second)
                    }
                }
            }
            Card(title: "How it falls", symbol: "wind", palette: pal) {
                SettingsRow(title: "Amount") { BunnyChips(options: [(0, "Flurry"), (1, "Light"), (2, "Heavy"), (3, "Blizzard")], selection: $amount) }
                SettingsRow(title: "Speed") { BunnyChips(options: [(0, "Slow"), (1, "Normal"), (2, "Fast")], selection: $speed) }
                SettingsRow(title: "Size") { BunnyChips(options: [(0, "Small"), (1, "Normal"), (2, "Large")], selection: $size) }
                SettingsRow(title: "Wind") {
                    HStack(spacing: 10) {
                        if wind != 0 {
                            Text("Strong").font(.callout).foregroundStyle(pal.inkSoft)
                            BunnyToggle(isOn: windStrong).accessibilityLabel("Strong wind")
                        }
                        BunnyChips(options: [(-1, "Left"), (0, "Calm"), (1, "Right")], selection: windSide)
                    }
                }
                Hairline(color: pal.ink)
                SettingsRow(title: "Gusts") { BunnyChips(options: [(0, "Off"), (1, "Soft"), (2, "Medium"), (3, "Strong")], selection: $gust) }
                SettingsRow(title: "Sway") { BunnyChips(options: [(0, "Off"), (1, "Soft"), (2, "Medium"), (3, "Lots")], selection: $sway) }
                BunnyToggle(isOn: $depth, title: "Depth", subtitle: "Near flakes big and quick, far ones small and faint.")
            }
        }
        .animation(bunnySpring(reduce), value: kindRaw)
        .animation(bunnySpring(reduce), value: wind)
        .sheet(isPresented: $naming) { nameSheet }
    }

    private func group(_ title: String, _ kinds: [FallKind]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 11, weight: .semibold, design: .rounded)).foregroundStyle(pal.inkSoft).textCase(.uppercase)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 6), spacing: 8) {
                ForEach(kinds) { k in tile(k) }
            }
        }
        .opacity(kind == .auto ? 0.5 : 1)
    }

    private func tile(_ k: FallKind) -> some View {
        let selected = kindRaw == k.rawValue
        return Button { kindRaw = k.rawValue; if secondRaw == k.rawValue { secondRaw = "" } } label: {
            VStack(spacing: 5) {
                Image(systemName: k.symbol).font(.system(size: 18, weight: .semibold)).frame(height: 22)
                    .symbolEffect(.bounce, value: selected)
                Text(k.label).font(.system(size: 12, weight: .semibold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity).padding(.vertical, 11)
            .foregroundStyle(selected ? Palette.navy : pal.ink)
            .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(selected ? Palette.gold : pal.ink.opacity(0.08)))
            .contentShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
        }
        .buttonStyle(PressStyle(scale: 0.94))
        .accessibilityLabel(k.label).accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var presets: some View {
        Card(title: "Presets", symbol: "square.stack", palette: pal) {
            FlowLayout(spacing: 8) {
                ForEach(FallPreset.builtIn + saved) { p in preset(p) }
                Button { newName = ""; naming = true } label: { Image(systemName: "plus") }
                    .buttonStyle(BunnyIconStyle(size: 32)).help("Save this look").accessibilityLabel("Save this look")
            }
        }
    }

    private func preset(_ p: FallPreset) -> some View {
        let active = p.look == look, mine = saved.contains { $0.name == p.name }
        return Button { withAnimation(bunnySpring(reduce)) { FallSettings.apply(p.look) } } label: {
            HStack(spacing: 6) {
                Image(systemName: p.look.kind.symbol)
                Text(p.name)
                if mine && hoverPreset == p.name {
                    Button { remove(p) } label: { Image(systemName: "xmark").font(.system(size: 9, weight: .bold)) }
                        .buttonStyle(BunnyIconStyle(size: 16)).accessibilityLabel("Delete \(p.name)")
                        .transition(.scale.combined(with: .opacity))
                }
            }
            .font(.system(size: 13, weight: .semibold, design: .rounded))
            .padding(.horizontal, 13).padding(.vertical, 7)
            .background(Capsule().fill(active ? Palette.gold : pal.ink.opacity(0.11)))
            .foregroundStyle(active ? Palette.navy : pal.ink)
            .contentShape(Capsule())
        }
        .buttonStyle(PressStyle(scale: 0.95))
        .onHover { h in withAnimation(bunnySpring(reduce)) { hoverPreset = h ? p.name : (hoverPreset == p.name ? nil : hoverPreset) } }
        .contextMenu { if mine { Button("Delete", role: .destructive) { remove(p) } } }
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private func remove(_ p: FallPreset) { withAnimation(bunnySpring(reduce)) { saved.removeAll { $0.name == p.name } }; FallPreset.save(saved) }

    private var nameSheet: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Save this look").font(.serif(20, .semibold))
            BunnyField(placeholder: "Name", text: $newName, autofocus: true, onSubmit: save)
            HStack {
                Spacer()
                Button("Cancel") { naming = false }.buttonStyle(BunnyButtonStyle())
                Button("Save", action: save).buttonStyle(BunnyButtonStyle(prominent: true)).disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(22).frame(width: 340)
        .environment(\.colorScheme, .dark)
        .dismissOnOutsideClick()
    }

    private func save() {
        let n = newName.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty, !FallPreset.builtIn.contains(where: { $0.name == n }) else { return }
        saved.removeAll { $0.name == n }
        saved.append(FallPreset(name: n, look: look)); FallPreset.save(saved)
        naming = false
    }

    /// The header bunny dresses for what falls.
    static func wear(_ k: ParticleKind?) -> [String] {
        switch k ?? .snow {
        case .snow: ["earmuffs", "scarf"]; case .leaves: ["scarf"]; case .blossom: ["boater"]; case .rain: ["rainHat", "umbrella"]
        case .carrots: ["boater"]; case .party: ["partyHat"]; case .bunnies: ["beanie"]; case .fireflies: ["nightcap", "lantern"]
        case .dandelion: ["kite"]; case .bubbles: ["sunglasses"]; case .hearts: ["loveLetter"]; case .halloween: ["candleCrown"]
        }
    }
}

/// A little desktop: two windows, a Dock, the piles and the snow bunny, with the particles in front or behind, so each setting shows.
private struct FallDesktop: View {
    var look: ParticleLook?
    var kind: ParticleKind?
    var empty: Bool
    @Binding var behind: Bool
    var settles: Bool
    var dock: Bool
    var bunnyStage: Int
    @Environment(\.accessibilityReduceMotion) private var reduce
    private let snow = Color(hex: 0xF4F8FF)
    /// Snow is white; other kinds pile up as a heap of themselves.
    private var heap: AnyShapeStyle {
        guard let k = kind, k != .snow, let t = BunnParticles.pileTile(k) else { return AnyShapeStyle(snow) }
        return AnyShapeStyle(ImagePaint(image: Image(decorative: t, scale: 2)))
    }

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(hex: 0x14204A), Color(hex: 0x3A4C86)], startPoint: .top, endPoint: .bottom)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            if behind { particles }
            window(width: 210, height: 96).offset(x: -110, y: -20).opacity(0.85)
            window(width: 240, height: 110).offset(x: 90, y: 6)
            ground
            if !behind { particles }
            if empty { Text("Nothing falls right now").font(.serif(14)).foregroundStyle(pal.inkSoft) }
        }
        .frame(height: 230)
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(pal.ink.opacity(0.1), lineWidth: 0.5))
        .overlay(alignment: .topTrailing) {
            BunnyChips(options: [(false, "In front"), (true, "Behind")], selection: $behind).padding(12)
        }
        .animation(bunnySpring(reduce), value: behind)
        .animation(bunnySpring(reduce), value: settles)
        .animation(bunnySpring(reduce), value: bunnyStage)
    }

    // Never clipped by SwiftUI (that freezes the emitter); it rounds its own layer.
    private var particles: some View { ParticleView(look: look, boost: 5, cornerRadius: 18).allowsHitTesting(false).accessibilityHidden(true) }

    private func window(width: CGFloat, height: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color(hex: 0x222B47))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(pal.ink.opacity(0.12), lineWidth: 0.5))
            .overlay(alignment: .topLeading) {
                HStack(spacing: 4) { ForEach([0xFF6B5E, 0xF5BD4F, 0x61C454], id: \.self) { Circle().fill(Color(hex: UInt32($0))).frame(width: 6, height: 6) } }.padding(8)
            }
            .overlay(alignment: .top) {
                if settles { Mound().fill(heap).frame(width: width - 10, height: 8).offset(y: -7).transition(.scale(scale: 0.2, anchor: .bottom).combined(with: .opacity)) }
            }
            .frame(width: width, height: height)
            .shadow(color: .black.opacity(0.3), radius: 8, y: 4)
            .accessibilityHidden(true)
    }

    private var ground: some View {
        VStack(spacing: 0) {
            Spacer()
            ZStack(alignment: .bottomTrailing) {
                if dock { Mound().fill(heap).frame(height: 9).padding(.horizontal, 2).transition(.opacity) }
                if bunnyStage > 0 { snowBunny.padding(.trailing, 56).offset(y: -2).transition(.scale(scale: 0.3, anchor: .bottom).combined(with: .opacity)) }
            }
            .frame(height: 40, alignment: .bottom)
            HStack(spacing: 6) {
                ForEach([0x5AA9F5, 0xF2A65A, 0x7BD389, 0xE56B8C, 0xB08CF0, 0xF5D76E], id: \.self) {
                    RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Color(hex: UInt32($0))).frame(width: 20, height: 20)
                }
            }
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(.white.opacity(0.16)))
            .padding(.bottom, 8)
        }
        .accessibilityHidden(true)
    }

    /// The desktop snow bunny at its stage, in miniature.
    private var snowBunny: some View {
        VStack(spacing: -3) {
            if bunnyStage >= 3 {
                ZStack(alignment: .bottom) {
                    HStack(spacing: 3) { ForEach(0..<2, id: \.self) { _ in Capsule().fill(snow).frame(width: 3.5, height: 11) } }.offset(y: -8)
                    Circle().fill(snow).frame(width: 11, height: 11)
                }
            }
            if bunnyStage >= 2 { Circle().fill(snow).frame(width: 15, height: 15).overlay(alignment: .top) { if bunnyStage >= 4 { Capsule().fill(Color(hex: 0xC0333F)).frame(width: 15, height: 3) } } }
            Circle().fill(snow).frame(width: 20, height: 20)
        }
        .shadow(color: Color(hex: 0x8CA8C8), radius: 0.6)
    }
}

/// A soft heap of snow: flat bottom, a lumpy rounded top that falls off at both ends.
private struct Mound: Shape {
    func path(in r: CGRect) -> Path {
        Path { p in
            p.move(to: CGPoint(x: r.minX, y: r.maxY))
            p.addCurve(to: CGPoint(x: r.minX + r.width * 0.3, y: r.minY + r.height * 0.15),
                       control1: CGPoint(x: r.minX + r.height * 1.2, y: r.maxY), control2: CGPoint(x: r.minX + r.width * 0.12, y: r.minY))
            p.addQuadCurve(to: CGPoint(x: r.minX + r.width * 0.68, y: r.minY + r.height * 0.05), control: CGPoint(x: r.midX, y: r.minY + r.height * 0.45))
            p.addCurve(to: CGPoint(x: r.maxX, y: r.maxY),
                       control1: CGPoint(x: r.maxX - r.width * 0.1, y: r.minY), control2: CGPoint(x: r.maxX - r.height * 1.2, y: r.maxY))
            p.closeSubpath()
        }
    }
}

// MARK: - Where

private struct FallPlaceTab: View {
    @AppStorage(FallData.Key.behind, store: FallData.store) private var behind = false
    @AppStorage(FallData.Key.all, store: FallData.store) private var allScreens = true
    @AppStorage(FallData.Key.menuBar, store: FallData.store) private var menuBar = false
    @AppStorage(FallData.Key.settle, store: FallData.store) private var settle = true
    @AppStorage(FallData.Key.bottom, store: FallData.store) private var bottom = true
    @AppStorage(FallData.Key.brush, store: FallData.store) private var brush = false
    @Environment(\.accessibilityReduceMotion) private var reduce

    var body: some View {
        Column {
            Pair {
                Card(title: "On screen", symbol: "macwindow.on.rectangle", palette: pal) {
                    SettingsRow(title: "Falls") { BunnyChips(options: [(false, "In front"), (true, "Behind windows")], selection: $behind) }
                    SettingsNote(text: behind ? "Under your windows, over the desktop icons: you see it on the desktop." : "Over everything; clicks still pass straight through.", palette: pal)
                    BunnyToggle(isOn: $allScreens, title: "On every display", subtitle: "Off: only the main display.")
                    BunnyToggle(isOn: $menuBar, title: "A drift under the menu bar", subtitle: "Only in front of windows.", enabled: !behind)
                }
            } b: {
                Card(title: "Piles", symbol: "mountain.2", palette: pal) {
                    BunnyToggle(isOn: $settle, title: "Settle on windows", subtitle: "Windows catch it and it piles on their tops. Move one and its pile slides off.")
                    BunnyToggle(isOn: $bottom, title: "Pile up above the Dock", subtitle: "Only where no window is in the way.")
                    BunnyToggle(isOn: $brush, title: "Brush it off", subtitle: "A quick sideways drag along a pile sweeps it away.")
                    SettingsNote(text: "Snow, leaves, blossom, carrots and hearts pile up; rain and the floaty kinds don't.", palette: pal)
                }
            }
        }
        .animation(bunnySpring(reduce), value: behind)
    }
}

// MARK: - When

private struct FallTimeTab: View {
    var auto: Bool
    @AppStorage(FallData.Key.schedule, store: FallData.store) private var schedule = 0
    @AppStorage(FallData.Key.from, store: FallData.store) private var from = 18
    @AppStorage(FallData.Key.to, store: FallData.store) private var to = 23
    @AppStorage(FallData.Key.valentine, store: FallData.store) private var valentine = true
    @AppStorage(FallData.Key.halloween, store: FallData.store) private var halloween = true
    @AppStorage(FallData.Key.newYear, store: FallData.store) private var newYear = true
    @AppStorage(FallData.Key.realAmount, store: FallData.store) private var realAmount = true
    @AppStorage(FallData.Key.realWind, store: FallData.store) private var realWind = true
    @AppStorage(FallData.Key.realPiles, store: FallData.store) private var realPiles = true
    @AppStorage(FallData.Key.restCovered, store: FallData.store) private var restCovered = true
    @AppStorage(FallData.Key.pauseFull, store: FallData.store) private var pauseFull = true
    @AppStorage(FallData.Key.battery, store: FallData.store) private var battery = 0
    @AppStorage(FallData.Key.batteryLevel, store: FallData.store) private var batteryLevel = 20
    @AppStorage(FallData.Key.cap, store: FallData.store) private var cap = 1
    @Environment(\.accessibilityReduceMotion) private var reduce

    var body: some View {
        Column {
            Pair {
                Card(title: "Schedule", symbol: "clock", palette: pal) {
                    BunnyChips(options: [(0, "Always"), (1, "Hours"), (2, "Weekends"), (3, "When it snows")], selection: $schedule)
                    if schedule == 1 {
                        SettingsRow(title: "From") { BunnyStepper(value: $from, in: 0...23, format: hour) }
                        SettingsRow(title: "To") { BunnyStepper(value: $to, in: 0...23, format: hour) }
                    }
                    SettingsNote(text: ["Falls whenever Bunnfall is on.", "Falls between these hours, also past midnight.", "Falls on Saturdays and Sundays.",
                                        "Uses the weather where you are; rests when it isn't snowing outside."][min(3, max(0, schedule))], palette: pal)
                }
            } b: {
                Card(title: "Holidays", symbol: "gift", palette: pal) {
                    BunnyToggle(isOn: $valentine, title: "Hearts on Valentine's Day")
                    BunnyToggle(isOn: $halloween, title: "Bats and pumpkins on Halloween")
                    BunnyToggle(isOn: $newYear, title: "Party on New Year's Eve")
                    SettingsNote(text: auto ? "Auto switches to these on the day." : "These apply when Auto picks what falls.", palette: pal)
                }
            }
            Pair {
                Card(title: "Real weather", symbol: "cloud.sun", palette: pal) {
                    BunnyToggle(isOn: $realAmount, title: "Amount follows the rain or snow", enabled: auto)
                    BunnyToggle(isOn: $realWind, title: "Wind follows the real wind", enabled: auto)
                    BunnyToggle(isOn: $realPiles, title: "Piles melt above freezing", subtitle: "And only grow while it snows.", enabled: auto)
                    if !auto { SettingsNote(text: "Turn on Auto on the Look tab to follow the real weather.", palette: pal) }
                }
            } b: {
                Card(title: "Calm and energy", symbol: "leaf", palette: pal) {
                    BunnyToggle(isOn: $restCovered, title: "Rest when windows cover the desktop", subtitle: "Behind mode: nothing is drawn while you can't see it.")
                    BunnyToggle(isOn: $pauseFull, title: "Rest in full screen", subtitle: "Videos and slides stay clean.")
                    SettingsRow(title: "On battery") { BunnyChips(options: [(0, "Ignore"), (1, "Fewer"), (2, "Stop")], selection: $battery) }
                    if battery > 0 { SettingsRow(title: "Below") { BunnyStepper(value: $batteryLevel, in: 5...50, step: 5, format: { "\($0) %" }) } }
                    SettingsRow(title: "Big displays") { BunnyChips(options: [(0, "No cap"), (1, "Capped"), (2, "Lean")], selection: $cap) }
                }
            }
            SettingsNote(text: "It always rests while the screen sleeps or is locked, and uses fewer flakes in Low Power Mode.", palette: pal)
        }
        .animation(bunnySpring(reduce), value: schedule)
        .animation(bunnySpring(reduce), value: battery)
    }

    private func hour(_ h: Int) -> String { String(format: "%02d:00", h) }
}

// MARK: - Bunny

private struct FallBunnyTab: View {
    var shown: ParticleKind?
    @AppStorage(FallData.Key.bunny, store: FallData.store) private var bunny = false
    @AppStorage(FallData.Key.bunnySpeed, store: FallData.store) private var bunnySpeed = 1
    @AppStorage(FallData.Key.bunnyHop, store: FallData.store) private var bunnyHop = true
    @AppStorage(FallData.Key.bunnyMinutes, store: FallData.store) private var minutes = 0.0
    @AppStorage(FallData.Key.behind, store: FallData.store) private var behind = false
    @Environment(\.accessibilityReduceMotion) private var reduce

    private var stage: Int { FallBunny.stage(minutes: minutes, speed: bunnySpeed) }

    var body: some View {
        Column(width: 640) {
            Card(title: "Desktop bunny", symbol: "hare", palette: pal) {
                HStack(spacing: 16) {
                    BunnyMascot(Mascot(breed: "white", wear: bunny ? ["earmuffs", "scarf"] : [])).frame(width: 60, height: 72)
                        .opacity(bunny ? 1 : 0.5)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(bunny ? "Snow bunny: \(stage) of \(FallBunny.stages) snowballs" : "No bunny yet").font(.serif(18, .medium))
                        Text(bunny ? (stage >= FallBunny.stages ? "Finished. Click it on your desktop to knock a snowball off." : "Grows while it snows, a snowball every \(FallBunny.minutesPerStage(bunnySpeed)) minutes.")
                             : "Turn it on and a snow bunny builds itself above the Dock while it snows.")
                            .font(.serif(13)).foregroundStyle(pal.inkSoft).fixedSize(horizontal: false, vertical: true)
                        if bunny {
                            HStack(spacing: 6) {
                                ForEach(0..<FallBunny.stages, id: \.self) { i in
                                    Circle().fill(i < stage ? Color(hex: 0xF4F8FF) : pal.ink.opacity(0.12)).frame(width: 12, height: 12)
                                        .overlay(Circle().strokeBorder(pal.ink.opacity(i < stage ? 0 : 0.15), lineWidth: 1))
                                        .scaleEffect(i < stage ? 1 : 0.8)
                                }
                            }
                            .accessibilityElement().accessibilityLabel("\(stage) of \(FallBunny.stages) snowballs")
                        }
                    }
                    Spacer(minLength: 0)
                }
                BunnyToggle(isOn: $bunny, title: "A bunny on your desktop")
                if bunny {
                    SettingsRow(title: "Builds") { BunnyChips(options: [(0, "Slowly"), (1, "Steadily"), (2, "Quickly")], selection: $bunnySpeed) }
                    BunnyToggle(isOn: $bunnyHop, title: "Carrot hop", subtitle: "With carrots falling, a bunny hops along the bottom now and then.")
                    if behind { SettingsNote(text: "Behind mode: it sits under your windows, so it shows on a clear desktop.", palette: pal) }
                    if shown != .snow && shown != .carrots { SettingsNote(text: "It builds with snow and hops with carrots; right now it waits.", palette: pal) }
                }
            }
        }
        .animation(bunnySpring(reduce), value: bunny)
        .animation(bunnySpring(reduce), value: stage)
    }
}

// MARK: - Menu bar row

/// One line in the menu bar panel: what falls, a switch, and front/behind in its context menu. A click opens the page.
struct FallPeekRow: View {
    var palette: Palette
    @AppStorage(FallData.Key.on, store: FallData.store) private var on = false
    @AppStorage(FallData.Key.kind, store: FallData.store) private var kindRaw = "snow"
    @AppStorage(FallData.Key.behind, store: FallData.store) private var behind = false
    @Environment(\.accessibilityReduceMotion) private var reduce
    private var kind: FallKind { FallKind(rawValue: kindRaw) ?? .snow }

    var body: some View {
        HStack(spacing: 10) {
            Button { NSWorkspace.shared.open(URL(string: "bunnsuite://fall")!) } label: {
                HStack(spacing: 10) {
                    Image(systemName: kind.symbol).font(.system(size: 13, weight: .bold))
                        .foregroundStyle(on ? Palette.navy : palette.ink.opacity(0.7))
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(on ? Palette.gold : palette.ink.opacity(0.11)))
                        .symbolEffect(.bounce, value: on)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Bunnfall").font(.serif(15, .medium))
                        Text(on ? FallController.shared.status + (behind ? " · behind" : " · in front") : "\(kind.label) · off")
                            .font(.system(size: 11, weight: .medium, design: .rounded)).foregroundStyle(palette.inkSoft).lineLimit(1)
                    }
                    Spacer(minLength: 4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle(scale: 0.98))
            .accessibilityLabel("Open Bunnfall")
            BunnyToggle(isOn: $on).accessibilityLabel("Bunnfall")
        }
        .animation(bunnySpring(reduce), value: on)
        .contextMenu {
            Button { behind = false } label: { if !behind { Label("In front of windows", systemImage: "checkmark") } else { Text("In front of windows") } }
            Button { behind = true } label: { if behind { Label("Behind windows", systemImage: "checkmark") } else { Text("Behind windows") } }
        }
    }
}
