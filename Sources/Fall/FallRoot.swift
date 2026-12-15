import SwiftUI
import BunnSDK

private let pal = Palette.make(.dusk, .clear)

/// The live preview: the same emitter as the desktop, on a small sky. Only built while the window is visible.
private struct FallPreview: NSViewRepresentable {
    var kind: FallKind
    var settings: FallSettings
    func makeNSView(context: Context) -> FallCanvas {
        let c = FallCanvas(frame: .zero); c.boost = 6
        // Rounded on the layer itself: a SwiftUI clip would flatten the emitter into a still picture.
        c.layer?.cornerRadius = 18; c.layer?.cornerCurve = .continuous; c.layer?.masksToBounds = true
        return c
    }
    func updateNSView(_ c: FallCanvas, context: Context) { c.apply(kind: kind, settings: settings) }
}

struct FallRoot: View {
    @Environment(SuiteVisibility.self) private var visibility
    @Environment(\.accessibilityReduceMotion) private var reduce
    @AppStorage(FallData.Key.on, store: FallData.store) private var on = false
    @AppStorage(FallData.Key.kind, store: FallData.store) private var kindRaw = "snow"
    @AppStorage(FallData.Key.amount, store: FallData.store) private var amount = 1
    @AppStorage(FallData.Key.speed, store: FallData.store) private var speed = 1
    @AppStorage(FallData.Key.size, store: FallData.store) private var size = 1
    @AppStorage(FallData.Key.wind, store: FallData.store) private var wind = 0
    @AppStorage(FallData.Key.settle, store: FallData.store) private var settle = true
    @AppStorage(FallData.Key.bottom, store: FallData.store) private var bottom = true
    @AppStorage(FallData.Key.all, store: FallData.store) private var allScreens = true
    @AppStorage(FallData.Key.behind, store: FallData.store) private var behind = false
    @State private var autoNow: FallKind?

    private var kind: FallKind { FallKind(rawValue: kindRaw) ?? .snow }
    private var shown: FallKind? { kind == .auto ? autoNow : kind }
    private var settings: FallSettings { FallSettings(on: true, kind: kind, amount: amount, speed: speed, size: size, wind: wind, settle: settle, bottom: bottom, allScreens: allScreens, behind: behind) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                preview
                Card(title: "What falls", symbol: "snowflake", palette: pal) {
                    BunnyChips(options: [("snow", "Snow"), ("leaves", "Leaves"), ("blossom", "Blossom"), ("rain", "Rain")], selection: $kindRaw)
                    BunnyChips(options: [("carrots", "Carrots"), ("party", "Party"), ("bunnies", "Bunnies"), ("auto", "Auto")], selection: $kindRaw)
                    if kind == .auto {
                        SettingsNote(text: autoNow.map { "Auto follows your weather and the season. Right now: \($0.label.lowercased())." } ?? "Auto follows your weather and the season. Right now nothing falls.", palette: pal)
                    }
                }
                Card(title: "How it falls", symbol: "slider.horizontal.3", palette: pal) {
                    SettingsRow(title: "Amount") { BunnyChips(options: [(0, "Flurry"), (1, "Light"), (2, "Heavy"), (3, "Blizzard")], selection: $amount) }
                    SettingsRow(title: "Speed") { BunnyChips(options: [(0, "Slow"), (1, "Normal"), (2, "Fast")], selection: $speed) }
                    SettingsRow(title: "Size") { BunnyChips(options: [(0, "Small"), (1, "Normal"), (2, "Large")], selection: $size) }
                    SettingsRow(title: "Wind") { BunnyChips(options: [(-2, "◀◀"), (-1, "◀"), (0, "Calm"), (1, "▶"), (2, "▶▶")], selection: $wind) }
                }
                Card(title: "Where", symbol: "macwindow", palette: pal) {
                    SettingsRow(title: "Falls") { BunnyChips(options: [(false, "In front"), (true, "Behind windows")], selection: $behind) }
                    BunnyToggle(isOn: $settle, title: "Settle on windows", subtitle: "Snow, leaves, blossom and carrots pile up on window tops and slide off when you move them.")
                    BunnyToggle(isOn: $bottom, title: "Pile up along the bottom", subtitle: "Just above the Dock.")
                    BunnyToggle(isOn: $allScreens, title: "On every display", subtitle: "Off: only the main display.")
                    SettingsNote(text: "Clicks pass straight through. It rests while the screen sleeps or is locked, and uses fewer flakes in Low Power Mode.", palette: pal)
                }
            }
            .padding(.horizontal, 24).padding(.top, 34).padding(.bottom, 24)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(LinearGradient(colors: [pal.top, pal.bottom], startPoint: .top, endPoint: .bottom))
        .foregroundStyle(pal.ink)
        .environment(\.colorScheme, .dark)
        .animation(bunnySpring(reduce), value: kind)
        .task(id: kindRaw) { autoNow = kind == .auto ? await FallController.resolveAuto() : nil }
    }

    private var header: some View {
        HStack(spacing: 12) {
            BunnyMascot(FallModule.logo).frame(width: 34, height: 41)
            Text("Bunnfall").font(.serif(26, .semibold))
            Spacer()
            Button { on.toggle() } label: { Label(on ? "Stop" : "Let it fall", systemImage: on ? "stop.fill" : "snowflake") }
                .buttonStyle(BunnyButtonStyle(prominent: !on))
        }
    }

    private var preview: some View {
        ZStack {
            LinearGradient(colors: [Color(hex: 0x1B2A55), Color(hex: 0x4B5F93)], startPoint: .top, endPoint: .bottom)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            if visibility.visible { FallPreview(kind: shown ?? .snow, settings: settings).opacity(shown == nil ? 0 : 1) }
            if shown == nil { Text("Nothing falls right now").font(.system(size: 13, design: .rounded)).foregroundStyle(pal.inkSoft) }
        }
        .frame(height: 190)
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(pal.ink.opacity(0.1), lineWidth: 0.5))
        .accessibilityHidden(true)
    }
}

/// One row in the menu bar panel: a quick switch, since the overlay is something you flip on and off.
struct FallPeekRow: View {
    var palette: Palette
    @AppStorage(FallData.Key.on, store: FallData.store) private var on = false
    @AppStorage(FallData.Key.behind, store: FallData.store) private var behind = false
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            BunnyToggle(isOn: $on, title: "Bunnfall", subtitle: on ? (behind ? "Falling behind your windows" : "Falling over your desktop") : "Let it fall")
            if on { BunnyChips(options: [(false, "In front"), (true, "Behind")], selection: $behind) }
        }
    }
}
