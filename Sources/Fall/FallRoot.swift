import SwiftUI
import BunnSDK

private let pal = Palette.make(.dusk, .clear)

/// The page: a preview, presets, then cards. The fine controls sit behind "Advanced".
struct FallRoot: View {
    @Environment(SuiteVisibility.self) private var visibility
    @Environment(\.accessibilityReduceMotion) private var reduce
    private let d = FallData.store, K = FallData.Key.self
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
    @AppStorage(FallData.Key.menuBar, store: FallData.store) private var menuBar = false
    @AppStorage(FallData.Key.all, store: FallData.store) private var allScreens = true
    @AppStorage(FallData.Key.behind, store: FallData.store) private var behind = false
    @AppStorage(FallData.Key.schedule, store: FallData.store) private var schedule = 0
    @AppStorage(FallData.Key.from, store: FallData.store) private var from = 18
    @AppStorage(FallData.Key.to, store: FallData.store) private var to = 23
    @AppStorage(FallData.Key.valentine, store: FallData.store) private var valentine = true
    @AppStorage(FallData.Key.halloween, store: FallData.store) private var halloween = true
    @AppStorage(FallData.Key.newYear, store: FallData.store) private var newYear = true
    @AppStorage(FallData.Key.realAmount, store: FallData.store) private var realAmount = true
    @AppStorage(FallData.Key.realWind, store: FallData.store) private var realWind = true
    @AppStorage(FallData.Key.realPiles, store: FallData.store) private var realPiles = true
    @AppStorage(FallData.Key.bunny, store: FallData.store) private var bunny = false
    @AppStorage(FallData.Key.bunnySpeed, store: FallData.store) private var bunnySpeed = 1
    @AppStorage(FallData.Key.bunnyHop, store: FallData.store) private var bunnyHop = true
    @AppStorage(FallData.Key.restCovered, store: FallData.store) private var restCovered = true
    @AppStorage(FallData.Key.pauseFull, store: FallData.store) private var pauseFull = true
    @AppStorage(FallData.Key.battery, store: FallData.store) private var battery = 0
    @AppStorage(FallData.Key.batteryLevel, store: FallData.store) private var batteryLevel = 20
    @AppStorage(FallData.Key.cap, store: FallData.store) private var cap = 1
    @AppStorage(FallData.Key.brush, store: FallData.store) private var brush = false
    @State private var autoNow: FallKind?
    @State private var saved = FallPreset.saved()
    @State private var naming = false
    @State private var newName = ""
    @State private var advanced = false

    private var kind: FallKind { FallKind(rawValue: kindRaw) ?? .snow }
    private var second: Binding<String> { Binding(get: { secondRaw }, set: { secondRaw = $0 == kindRaw ? "" : $0 }) }
    private var shown: ParticleKind? { kind == .auto ? autoNow?.particle : kind.particle }
    private var current: FallSettings { var s = FallSettings.load(); s.on = true; return s }
    private var previewLook: ParticleLook? { shown.map { FallLook.make(current, kind: $0, weather: nil, fewer: false, area: 0) } }
    private var look: FallSettings.Look { current.look }
    private var tiles: [FallKind] { FallKind.allCases }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                preview
                presets
                Card(title: "What falls", symbol: "snowflake", palette: pal) {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 92), spacing: 8)], spacing: 8) {
                        ForEach(tiles) { k in tile(k, selected: kindRaw == k.rawValue) { kindRaw = k.rawValue; if secondRaw == k.rawValue { secondRaw = "" } } }
                    }
                    if kind == .auto {
                        SettingsNote(text: autoNow.map { "Auto follows your weather, the season and holidays. Right now: \($0.label.lowercased())." } ?? "Auto follows your weather, the season and holidays. Right now nothing falls.", palette: pal)
                    } else {
                        SettingsRow(title: "Mix in") {
                            BunnyMenu(options: [("", "Nothing")] + FallKind.allCases.filter { $0 != .auto && $0.rawValue != kindRaw }.map { ($0.rawValue, $0.label) }, selection: second)
                        }
                    }
                }
                Card(title: "How it falls", symbol: "slider.horizontal.3", palette: pal) {
                    SettingsRow(title: "Amount") { BunnyChips(options: [(0, "Flurry"), (1, "Light"), (2, "Heavy"), (3, "Blizzard")], selection: $amount) }
                    SettingsRow(title: "Speed") { BunnyChips(options: [(0, "Slow"), (1, "Normal"), (2, "Fast")], selection: $speed) }
                    SettingsRow(title: "Size") { BunnyChips(options: [(0, "Small"), (1, "Normal"), (2, "Large")], selection: $size) }
                    SettingsRow(title: "Wind") { BunnyChips(options: [(-2, "◀◀"), (-1, "◀"), (0, "Calm"), (1, "▶"), (2, "▶▶")], selection: $wind) }
                    advancedHeader
                    if advanced {
                        SettingsRow(title: "Gusts") { BunnyChips(options: [(0, "Off"), (1, "Soft"), (2, "Medium"), (3, "Strong")], selection: $gust) }
                        SettingsRow(title: "Sway") { BunnyChips(options: [(0, "Off"), (1, "Soft"), (2, "Medium"), (3, "Lots")], selection: $sway) }
                        BunnyToggle(isOn: $depth, title: "Depth", subtitle: "Near flakes big and quick, far ones small, slow and faint.")
                    }
                }
                Card(title: "Where", symbol: "macwindow", palette: pal) {
                    SettingsRow(title: "Falls") { BunnyChips(options: [(false, "In front"), (true, "Behind windows")], selection: $behind) }
                    BunnyToggle(isOn: $settle, title: "Settle on windows", subtitle: "Snow, leaves, blossom, carrots and hearts pile up on window tops and slide off when you move them.")
                    BunnyToggle(isOn: $bottom, title: "Pile up along the bottom", subtitle: "Just above the Dock.")
                    if !behind { BunnyToggle(isOn: $menuBar, title: "A drift under the menu bar", subtitle: "Hangs from the bar. Only in front of windows.") }
                    BunnyToggle(isOn: $allScreens, title: "On every display", subtitle: "Off: only the main display.")
                    BunnyToggle(isOn: $brush, title: "Brush it off", subtitle: "A quick sideways drag along a pile sweeps it away.")
                }
                Card(title: "When", symbol: "clock", palette: pal) {
                    SettingsRow(title: "Falls") { BunnyChips(options: [(0, "Always"), (1, "Hours"), (2, "Weekends"), (3, "When it snows")], selection: $schedule) }
                    if schedule == 1 {
                        SettingsRow(title: "From") { BunnyStepper(value: $from, in: 0...23, format: hour) }
                        SettingsRow(title: "To") { BunnyStepper(value: $to, in: 0...23, format: hour) }
                    }
                    if schedule == 3 { SettingsNote(text: "Uses the weather where you are; it rests when it isn't snowing outside.", palette: pal) }
                    if kind == .auto {
                        BunnyToggle(isOn: $valentine, title: "Hearts on Valentine's Day", subtitle: nil)
                        BunnyToggle(isOn: $halloween, title: "Bats and pumpkins on Halloween", subtitle: nil)
                        BunnyToggle(isOn: $newYear, title: "Party on New Year's Eve", subtitle: nil)
                    }
                }
                if kind == .auto {
                    Card(title: "Real weather", symbol: "cloud.sun", palette: pal) {
                        BunnyToggle(isOn: $realAmount, title: "Amount follows the rain or snow outside", subtitle: nil)
                        BunnyToggle(isOn: $realWind, title: "Wind follows the real wind", subtitle: nil)
                        BunnyToggle(isOn: $realPiles, title: "Piles grow only while it snows, and melt above freezing", subtitle: nil)
                    }
                }
                Card(title: "Bunny", symbol: "hare", palette: pal) {
                    BunnyToggle(isOn: $bunny, title: "A bunny on your desktop", subtitle: "Builds a snow bunny while it snows. Click it to knock a snowball off. With carrots, a bunny hops by now and then.")
                    if bunny {
                        SettingsRow(title: "Builds") { BunnyChips(options: [(0, "Slowly"), (1, "Steadily"), (2, "Quickly")], selection: $bunnySpeed) }
                        BunnyToggle(isOn: $bunnyHop, title: "Carrot hop", subtitle: nil)
                    }
                }
                Card(title: "Calm and energy", symbol: "leaf", palette: pal) {
                    BunnyToggle(isOn: $restCovered, title: "Rest when windows cover the desktop", subtitle: "Behind mode: nothing is drawn while you can't see it.")
                    BunnyToggle(isOn: $pauseFull, title: "Rest in full screen", subtitle: "In front mode, so video and presentations stay clean.")
                    SettingsRow(title: "On battery") { BunnyChips(options: [(0, "Ignore"), (1, "Fewer flakes"), (2, "Stop")], selection: $battery) }
                    if battery > 0 { SettingsRow(title: "Below") { BunnyStepper(value: $batteryLevel, in: 5...50, step: 5, format: { "\($0) %" }) } }
                    SettingsRow(title: "Big displays") { BunnyChips(options: [(0, "No cap"), (1, "Capped"), (2, "Lean")], selection: $cap) }
                    SettingsNote(text: "Clicks pass straight through. It also rests while the screen sleeps or is locked, and uses fewer flakes in Low Power Mode.", palette: pal)
                }
            }
            .padding(.horizontal, 24).padding(.top, 34).padding(.bottom, 24)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(LinearGradient(colors: [pal.top, pal.bottom], startPoint: .top, endPoint: .bottom))
        .foregroundStyle(pal.ink)
        .environment(\.colorScheme, .dark)
        .animation(bunnySpring(reduce), value: kindRaw)
        .animation(bunnySpring(reduce), value: advanced)
        .animation(bunnySpring(reduce), value: schedule)
        .task(id: kindRaw) { autoNow = kind == .auto ? await FallController.resolveAuto() : nil }
        .sheet(isPresented: $naming) { nameSheet }
    }

    private func hour(_ h: Int) -> String { String(format: "%02d:00", h) }

    // MARK: Pieces

    private func tile(_ k: FallKind, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Image(systemName: k.symbol).font(.system(size: 18, weight: .semibold))
                Text(k.label).font(.system(size: 12, weight: .semibold, design: .rounded))
            }
            .frame(maxWidth: .infinity).padding(.vertical, 10)
            .foregroundStyle(selected ? Color(hex: 0x1B2340) : pal.ink)
            .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(selected ? Palette.gold : pal.ink.opacity(0.09)))
            .contentShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
        }
        .buttonStyle(PressStyle(scale: 0.95))
        .accessibilityLabel(k.label).accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var advancedHeader: some View {
        Button { advanced.toggle() } label: {
            HStack(spacing: 6) {
                Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold)).rotationEffect(.degrees(advanced ? 90 : 0))
                Text("Advanced").font(.system(size: 13, weight: .semibold, design: .rounded))
                Spacer()
            }
            .foregroundStyle(pal.inkSoft).contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(scale: 0.98))
        .accessibilityValue(advanced ? "Expanded" : "Collapsed")
    }

    private var presets: some View {
        Card(title: "Presets", symbol: "square.stack", palette: pal) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(FallPreset.builtIn + saved) { p in
                        Button { FallSettings.apply(p.look) } label: {
                            HStack(spacing: 6) {
                                Image(systemName: p.look.kind.symbol)
                                Text(p.name)
                            }
                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                            .padding(.horizontal, 12).padding(.vertical, 7)
                            .background(Capsule().fill(p.look == look ? Palette.gold.opacity(0.9) : pal.ink.opacity(0.11)))
                            .foregroundStyle(p.look == look ? Color(hex: 0x1B2340) : pal.ink)
                        }
                        .buttonStyle(PressStyle(scale: 0.95))
                        .contextMenu { if saved.contains(where: { $0.name == p.name }) { Button("Delete", role: .destructive) { saved.removeAll { $0.name == p.name }; FallPreset.save(saved) } } }
                    }
                    Button { newName = ""; naming = true } label: { Label("Save this look", systemImage: "plus") }
                        .buttonStyle(BunnyButtonStyle())
                }
                .padding(.vertical, 2)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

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

    private var header: some View {
        HStack(spacing: 12) {
            BunnyMascot(Mascot(breed: "white", wear: wear)).frame(width: 34, height: 41)
            VStack(alignment: .leading, spacing: 2) {
                Text("Bunnfall").font(.serif(26, .semibold))
                Text(FallController.shared.status).font(.system(size: 12, design: .rounded)).foregroundStyle(pal.inkSoft)
            }
            Spacer()
            Button { on.toggle() } label: { Label(on ? "Stop" : "Let it fall", systemImage: on ? "stop.fill" : "snowflake") }
                .buttonStyle(BunnyButtonStyle(prominent: !on))
        }
    }

    /// The header bunny dresses for what falls.
    private var wear: [String] {
        switch shown ?? .snow {
        case .snow: ["earmuffs", "scarf"]; case .leaves: ["scarf"]; case .blossom: ["boater"]; case .rain: ["rainHat", "umbrella"]
        case .carrots: ["boater"]; case .party: ["partyHat"]; case .bunnies: ["beanie"]; case .fireflies: ["nightcap", "lantern"]
        case .dandelion: ["kite"]; case .bubbles: ["sunglasses"]; case .hearts: ["loveLetter"]; case .halloween: ["candleCrown"]
        }
    }

    /// A little sky with a window and, when it settles, a pile on it, so front/behind and settling are easy to see.
    private var preview: some View {
        ZStack(alignment: .bottom) {
            LinearGradient(colors: [Color(hex: 0x1B2A55), Color(hex: 0x4B5F93)], startPoint: .top, endPoint: .bottom)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            if behind { miniWindow }
            if visibility.visible { ParticleView(look: previewLook, boost: 6, cornerRadius: 18).opacity(shown == nil ? 0 : 1) }
            if !behind { miniWindow }
            if shown == nil { Text("Nothing falls right now").font(.system(size: 13, design: .rounded)).foregroundStyle(pal.inkSoft).frame(maxHeight: .infinity) }
        }
        .frame(height: 190)
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(pal.ink.opacity(0.1), lineWidth: 0.5))
        .accessibilityHidden(true)
    }

    private var miniWindow: some View {
        ZStack(alignment: .top) {
            RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color(hex: 0x232B45)).frame(width: 150, height: 54)
                .overlay(alignment: .topLeading) { HStack(spacing: 3) { ForEach(0..<3, id: \.self) { _ in Circle().fill(pal.ink.opacity(0.35)).frame(width: 5, height: 5) } }.padding(7) }
            if settle, shown?.settles ?? false {
                Capsule().fill(Color(hex: 0xF4F8FF)).frame(width: 140, height: 6).offset(y: -3)
            }
        }
        .padding(.bottom, 16)
    }
}

/// One row in the menu bar panel: what falls, with the switch and where it falls.
struct FallPeekRow: View {
    var palette: Palette
    @AppStorage(FallData.Key.on, store: FallData.store) private var on = false
    @AppStorage(FallData.Key.kind, store: FallData.store) private var kindRaw = "snow"
    @AppStorage(FallData.Key.behind, store: FallData.store) private var behind = false
    private var kind: FallKind { FallKind(rawValue: kindRaw) ?? .snow }
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            BunnyToggle(isOn: $on, title: "Bunnfall · \(kind.label)", subtitle: on ? FallController.shared.status + (behind ? ", behind windows" : ", in front") : "Let it fall")
            if on { BunnyChips(options: [(false, "In front"), (true, "Behind")], selection: $behind) }
        }
    }
}
