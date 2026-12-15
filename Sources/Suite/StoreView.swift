import SwiftUI
import BunnSDK

private let navyTint = [Color(hex: 0x3C5A9A), Color(hex: 0x1F2D52)]
private func openApp(_ id: String) { NSWorkspace.shared.open(URL(string: "bunnsuite://\(id)")!) }

private extension CatalogApp {
    var colors: [Color] {
        if let t = tint, t.count == 2, let a = UInt32(t[0], radix: 16), let b = UInt32(t[1], radix: 16) { return [Color(hex: a), Color(hex: b)] }
        let h = Double(id.unicodeScalars.reduce(7) { ($0 &* 31 &+ Int($1.value)) % 360 }) / 360
        return [Color(hue: h, saturation: 0.45, brightness: 0.85), Color(hue: (h + 0.08).truncatingRemainder(dividingBy: 1), saturation: 0.6, brightness: 0.55)]
    }
    var sizeText: String { ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file) }
}

// MARK: Pieces

/// The app's logo: its mascot bunny on a gradient tile. Does a little hop when `installed` turns true.
private struct AppTile: View {
    var mascot: Mascot?
    var colors: [Color]
    var size: CGFloat = 56
    var installed = false
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var hops = 0

    private struct Hop { var y: CGFloat = 0; var sx: CGFloat = 1; var sy: CGFloat = 1 }

    var body: some View {
        BunnyLogo(mascot, colors: colors, size: size)
            .keyframeAnimator(initialValue: Hop(), trigger: hops) { v, h in
                v.scaleEffect(x: h.sx, y: h.sy, anchor: .bottom).offset(y: h.y)
            } keyframes: { _ in
                KeyframeTrack(\.sy) { CubicKeyframe(0.86, duration: 0.1); CubicKeyframe(1.08, duration: 0.18); CubicKeyframe(1, duration: 0.25) }
                KeyframeTrack(\.sx) { CubicKeyframe(1.08, duration: 0.1); CubicKeyframe(0.95, duration: 0.18); CubicKeyframe(1, duration: 0.25) }
                KeyframeTrack(\.y) { CubicKeyframe(0, duration: 0.1); CubicKeyframe(-size * 0.28, duration: 0.18); SpringKeyframe(0, duration: 0.35, spring: .bouncy) }
            }
            .onChange(of: installed) { old, new in if new && !old && !reduce { hops += 1 } }
    }
}

/// Soft glass surface behind a card, hero or banner; the button style of the card's background layer, so the whole card is a real button.
private struct SurfaceStyle: ButtonStyle {
    var pal: Palette
    var radius: CGFloat = 18
    var hover = false
    var gradient: [Color]? = nil
    func makeBody(configuration c: Configuration) -> some View {
        let s = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return Color.clear
            .background {
                if let g = gradient { s.fill(LinearGradient(colors: g, startPoint: .topLeading, endPoint: .bottomTrailing)) }
                else { s.fill(.ultraThinMaterial.opacity(0.35)); s.fill(pal.glass) }
                s.fill(Color.white.opacity(c.isPressed ? 0.09 : hover ? 0.035 : 0))
                s.strokeBorder(Palette.creamBase.opacity(hover || c.isPressed ? 0.26 : 0.1), lineWidth: 0.5)
            }
            .contentShape(s)
            .animation(.easeOut(duration: 0.15), value: c.isPressed)
    }
}

/// Spinning arc for work with no known length.
private struct Spinner: View {
    var size: CGFloat = 22
    @State private var spin = false
    var body: some View {
        Circle().trim(from: 0, to: 0.28).stroke(Palette.gold, style: .init(lineWidth: 2.5, lineCap: .round))
            .frame(width: size, height: size)
            .rotationEffect(.degrees(spin ? 360 : 0))
            .onAppear { withAnimation(.linear(duration: 0.9).repeatForever(autoreverses: false)) { spin = true } }
    }
}

/// Get → ring that fills → spinning arc while installing → Open. One fixed slot, so rows never jump.
private struct GetButton: View {
    var app: CatalogApp
    var store: AppStore
    var registry: ModuleRegistry
    var leading = false   // text-aligned spots (hero, detail) keep the button flush left
    @Environment(\.accessibilityReduceMotion) private var reduce

    private enum Phase: Equatable { case get, update, open, downloading, installing, failed }

    var body: some View {
        let st = store.state[app.id] ?? .idle
        let phase: Phase = {
            switch st {
            case .downloading: return .downloading
            case .installing: return .installing
            case .failed: return .failed
            case .idle: return store.updates.contains { $0.id == app.id } ? .update : registry.isInstalled(app.id) ? .open : .get
            }
        }()
        ZStack(alignment: leading ? .leading : .center) {
            switch phase {
            case .get: Button("Get") { Task { await store.get(app) } }.buttonStyle(BunnyButtonStyle(prominent: true)).accessibilityLabel("Get \(app.title)").transition(swap)
            case .update: Button("Update") { Task { await store.get(app) } }.buttonStyle(BunnyButtonStyle(prominent: true)).accessibilityLabel("Update \(app.title)").transition(swap)
            case .open: Button("Open") { openApp(app.id) }.buttonStyle(BunnyButtonStyle()).accessibilityLabel("Open \(app.title)").transition(swap)
            case .failed:
                Button("Retry") { Task { await store.get(app) } }.buttonStyle(BunnyButtonStyle(destructive: true))
                    .help({ if case .failed(let why) = st { return why } else { return "" } }()).transition(swap)
            case .downloading:
                let p: Double = { if case .downloading(let v) = st { return v } else { return 0 } }()
                ZStack {
                    Circle().stroke(.white.opacity(0.14), lineWidth: 2.5)
                    Circle().trim(from: 0, to: max(0.04, p)).stroke(Palette.gold, style: .init(lineWidth: 2.5, lineCap: .round)).rotationEffect(.degrees(-90))
                    RoundedRectangle(cornerRadius: 2, style: .continuous).fill(Palette.gold).frame(width: 7, height: 7)
                }
                .frame(width: 22, height: 22).transition(swap)
                .animation(.easeOut(duration: 0.2), value: p)
                .accessibilityElement().accessibilityLabel("Downloading \(app.title)").accessibilityValue("\(Int(p * 100)) percent")
            case .installing: Spinner().transition(swap).accessibilityLabel("Installing \(app.title)")
            }
        }
        .frame(width: 76, height: 30, alignment: leading ? .leading : .center)
        .animation(bunnySpring(reduce), value: phase)
    }
    private var swap: AnyTransition { reduce ? .opacity : .scale(scale: 0.6).combined(with: .opacity) }
}

/// One app row: logo, name, line, action. The card itself opens the detail (a real button, so keyboard and VoiceOver reach it).
private struct AppCard<Trailing: View>: View {
    var pal: Palette
    var mascot: Mascot?
    var colors: [Color]
    var title: String
    var subtitle: String
    var installed = false
    var dimmed = false
    var action: (() -> Void)?
    @ViewBuilder var trailing: Trailing
    @State private var hover = false
    @Environment(\.accessibilityReduceMotion) private var reduce

    var body: some View {
        ZStack {
            Button { action?() } label: { Color.clear }
                .buttonStyle(SurfaceStyle(pal: pal, hover: hover))
                .disabled(action == nil).allowsHitTesting(action != nil)
                .accessibilityLabel(title).accessibilityHint(action == nil ? "" : "Shows details").accessibilityHidden(action == nil)
            HStack(spacing: 14) {
                HStack(spacing: 14) {
                    AppTile(mascot: mascot, colors: colors, installed: installed).opacity(dimmed ? 0.5 : 1)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).font(.system(size: 15, weight: .semibold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.85)
                        Text(subtitle).font(.system(size: 13, design: .rounded)).foregroundStyle(pal.inkSoft).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                }.allowsHitTesting(false)
                trailing
            }
            .padding(14)
        }
        .scaleEffect(hover && !reduce && action != nil ? 1.012 : 1)
        .onHover { h in withAnimation(bunnySpring(reduce)) { hover = h } }
    }
}

// MARK: Page

struct StorePage: View {
    private let pal = Palette.make(.night, .clear)
    @State private var store = AppStore.shared
    @State private var registry = ModuleRegistry.shared
    @State private var detail: CatalogApp?
    @State private var spinRefresh = false
    private let columns = [GridItem(.adaptive(minimum: 330), spacing: 14, alignment: .top)]
    private let compact = [GridItem(.adaptive(minimum: 290), spacing: 14, alignment: .top)]

    private var hero: CatalogApp? {
        store.apps.first(where: { !registry.isInstalled($0.id) && !registry.isStandard($0.id) }) ?? store.apps.first(where: { !registry.isStandard($0.id) })
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                header
                if store.needsRestart { restartBanner }
                if let hero { Hero(app: hero, store: store, registry: registry, pal: pal) { detail = hero } }
                if !store.updates.isEmpty { updates }
                includedRow
                otherMac
                more
            }
            .padding(.horizontal, 28).padding(.top, 34).padding(.bottom, 32)
            .frame(maxWidth: 980, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.never)
        .background(LinearGradient(colors: [pal.top, pal.bottom], startPoint: .top, endPoint: .bottom))
        .foregroundStyle(pal.ink)
        .sheet(item: $detail) { app in DetailSheet(app: app, store: store, registry: registry, pal: pal).dismissOnOutsideClick() }
        .onChange(of: store.focus) { _, id in openFocus(id) }
        .onChange(of: store.apps) { _, _ in openFocus(store.focus) }
        .onAppear { openFocus(store.focus) }
        .animation(.spring(duration: 0.35, bounce: 0.2), value: store.apps)
    }

    private func openFocus(_ id: String?) {
        guard let id, let a = store.apps.first(where: { $0.id == id }) else { return }
        detail = a; store.focus = nil
    }

    private var header: some View {
        HStack(spacing: 12) {
            BunnyView(wear: [.tuxedo]).frame(width: 34, height: 41).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("Store").font(.serif(26, .semibold))
                Text("Pick the bunnies you want. Leave the rest.").font(.system(size: 13, design: .rounded)).foregroundStyle(pal.inkSoft)
            }
            Spacer()
            Button { store.refreshIfStale(force: true) } label: {
                Image(systemName: "arrow.clockwise")
                    .rotationEffect(.degrees(spinRefresh ? 360 : 0))
            }
            .buttonStyle(BunnyIconStyle(size: 30)).disabled(store.loading)
            .help("Check for new apps").accessibilityLabel("Refresh")
            .onChange(of: store.loading) { _, on in
                if on { withAnimation(.linear(duration: 0.9).repeatForever(autoreverses: false)) { spinRefresh = true } }
                else { withAnimation(.easeOut(duration: 0.2)) { spinRefresh = false } }
            }
        }
    }

    private var restartBanner: some View {
        HStack(spacing: 12) {
            BunnyView(wear: [.tuxedo]).frame(width: 28, height: 34).accessibilityHidden(true)
            Text("Relaunch Bunnsuite to finish updating.").font(.system(size: 14, weight: .medium, design: .rounded))
            Spacer()
            Button("Relaunch") { store.relaunch() }.buttonStyle(BunnyButtonStyle(prominent: true))
        }
        .padding(14)
        .background {
            let s = RoundedRectangle(cornerRadius: 18, style: .continuous)
            s.fill(.ultraThinMaterial.opacity(0.35)); s.fill(pal.glass); s.strokeBorder(Palette.gold.opacity(0.5), lineWidth: 0.8)
        }
        .transition(.scale(scale: 0.96).combined(with: .opacity))
    }

    private var updates: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                sectionTitle("Updates")
                Spacer()
                if store.updates.count > 1 { Button("Update all") { Task { for a in store.updates { await store.get(a) } } }.buttonStyle(BunnyButtonStyle()) }
            }
            LazyVGrid(columns: columns, spacing: 14) {
                ForEach(store.updates) { a in
                    AppCard(pal: pal, mascot: a.mascot, colors: a.colors, title: a.title, subtitle: "Version \(a.version)", installed: registry.isInstalled(a.id), action: { detail = a }) {
                        GetButton(app: a, store: store, registry: registry)
                    }
                }
            }
        }
    }

    private var includedRow: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("Included with Bunnsuite")
            LazyVGrid(columns: compact, spacing: 14) {
                ForEach(Suite.builtIn, id: \.self) { id in
                    let cat = store.apps.first { $0.id == id }
                    AppCard(pal: pal, mascot: Suite.mascot(id), colors: cat?.colors ?? navyTint, title: Suite.title(id),
                            subtitle: registry.loadedVersion[id].map { "Version \($0)" } ?? "Included", installed: true,
                            action: cat.map { c in { detail = c } }) {
                        Button("Open") { openApp(id) }.buttonStyle(BunnyButtonStyle()).accessibilityLabel("Open \(Suite.title(id))")
                            .frame(width: 76, height: 30)
                    }
                }
            }
        }
    }

    /// Apps installed on the user's other Macs (from sync) that this Mac does not have yet; one click installs.
    @ViewBuilder private var otherMac: some View {
        let missing = store.apps.filter { SyncEngine.shared.otherMacApps.contains($0.id) && !registry.isInstalled($0.id) }
        if !missing.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                sectionTitle("On your other Mac")
                LazyVGrid(columns: columns, spacing: 14) {
                    ForEach(missing) { a in
                        AppCard(pal: pal, mascot: a.mascot, colors: a.colors, title: a.title, subtitle: a.subtitle, installed: registry.isInstalled(a.id), action: { detail = a }) {
                            GetButton(app: a, store: store, registry: registry)
                        }
                    }
                }
            }
        }
    }

    private var more: some View {
        let rest = store.apps.filter { !registry.isStandard($0.id) && $0.id != hero?.id }
        return VStack(alignment: .leading, spacing: 12) {
            if store.apps.isEmpty && store.unavailable.isEmpty {
                sectionTitle("More bunnies")
                emptyState
            } else if !rest.isEmpty || !store.unavailable.isEmpty {
                sectionTitle("More bunnies")
                LazyVGrid(columns: columns, spacing: 14) {
                    ForEach(rest) { a in
                        AppCard(pal: pal, mascot: a.mascot, colors: a.colors, title: a.title, subtitle: a.subtitle, installed: registry.isInstalled(a.id), action: { detail = a }) {
                            GetButton(app: a, store: store, registry: registry)
                        }
                    }
                    ForEach(store.unavailable) { a in
                        AppCard(pal: pal, mascot: a.mascot, colors: a.colors, title: a.title, subtitle: "Not available for this version yet", dimmed: true, action: nil) { EmptyView() }
                    }
                }
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            BunnyView(pose: .sleep, wear: [.nightcap]).frame(width: 110, height: 100).accessibilityHidden(true)
            Text(store.offline ? "Couldn't reach the store" : store.loading ? "Looking for bunnies…" : "Nothing new yet").font(.serif(18, .semibold))
            if store.offline {
                Text("Check your connection and try again.").font(.system(size: 13, design: .rounded)).foregroundStyle(pal.inkSoft)
                Button("Try again") { store.refreshIfStale(force: true) }.buttonStyle(BunnyButtonStyle(prominent: true)).padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity).padding(.vertical, 28)
    }

    private func sectionTitle(_ t: String) -> some View { Text(t).font(.serif(20, .semibold)) }
}

/// The one app up top: its mascot large on its colour, name, line and Get, like a store page header.
private struct Hero: View {
    var app: CatalogApp
    var store: AppStore
    var registry: ModuleRegistry
    var pal: Palette
    var open: () -> Void
    @State private var hover = false
    @Environment(\.accessibilityReduceMotion) private var reduce

    var body: some View {
        let c = app.colors
        let installed = registry.isInstalled(app.id)
        ZStack {
            Button(action: open) { Color.clear }
                .buttonStyle(SurfaceStyle(pal: pal, radius: 24, hover: hover, gradient: [c[0].opacity(0.8), c[1].opacity(0.95)]))
                .accessibilityLabel(app.title).accessibilityHint("Shows details")
            HStack(spacing: 20) {
                VStack(alignment: .leading, spacing: 8) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(installed ? "INSTALLED" : "NEW BUNNY").font(.system(size: 11, weight: .bold, design: .rounded)).tracking(1.4).foregroundStyle(Palette.creamBase.opacity(0.8))
                        Text(app.title).font(.serif(32, .semibold))
                        Text(app.subtitle).font(.system(size: 15, design: .rounded)).foregroundStyle(Palette.creamBase.opacity(0.85)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    }.allowsHitTesting(false)
                    GetButton(app: app, store: store, registry: registry, leading: true).padding(.top, 6)
                }
                Spacer(minLength: 12)
                BunnyView(breed: (app.mascot ?? .plain).bunnyBreed, wear: (app.mascot ?? .plain).accessories)
                    .frame(width: 150, height: 180).scaleEffect(hover && !reduce ? 1.04 : 1, anchor: .bottom)
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
            .padding(.horizontal, 28).padding(.vertical, 22)
            .foregroundStyle(Palette.creamBase)
        }
        .frame(height: 196)
        .onHover { h in withAnimation(bunnySpring(reduce)) { hover = h } }
    }
}

// MARK: Detail

private struct DetailSheet: View {
    var app: CatalogApp
    var store: AppStore
    var registry: ModuleRegistry
    var pal: Palette
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let c = app.colors
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 16) {
                AppTile(mascot: app.mascot, colors: c, size: 84, installed: registry.isInstalled(app.id))
                VStack(alignment: .leading, spacing: 6) {
                    Text(app.title).font(.serif(26, .semibold))
                    Text(app.subtitle).font(.system(size: 14, design: .rounded)).foregroundStyle(Palette.creamBase.opacity(0.85)).fixedSize(horizontal: false, vertical: true)
                    GetButton(app: app, store: store, registry: registry, leading: true).padding(.top, 2)
                }
                Spacer(minLength: 0)
                BunnyView(breed: (app.mascot ?? .plain).bunnyBreed, wear: (app.mascot ?? .plain).accessories).frame(width: 84, height: 101).accessibilityHidden(true)
            }
            .padding(18)
            .background(LinearGradient(colors: [c[0].opacity(0.75), c[1].opacity(0.95)], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Palette.creamBase.opacity(0.14), lineWidth: 0.5))
            Text(app.about).font(.system(size: 14, design: .rounded)).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) { fact("Version", app.version); fact("Size", app.sizeText); fact("Price", "Free") }
            if case .failed(let why) = store.state[app.id] { Text(why).font(.callout).foregroundStyle(Color(hex: 0xFF9C94)) }
            HStack {
                if registry.isInstalled(app.id) && !registry.isStandard(app.id) { Button("Remove") { store.remove(app.id) }.buttonStyle(BunnyButtonStyle(destructive: true)) }
                Spacer()
                Button("Done") { dismiss() }.buttonStyle(BunnyButtonStyle(prominent: true)).keyboardShortcut(.defaultAction)
            }
            if registry.isInstalled(app.id) && !registry.isStandard(app.id) { Text("Removing keeps your data, so getting it again brings everything back.").font(.caption).foregroundStyle(pal.inkSoft) }
        }
        .padding(26).frame(width: 520)
        .background(LinearGradient(colors: [pal.top, pal.bottom], startPoint: .top, endPoint: .bottom))
        .foregroundStyle(pal.ink).preferredColorScheme(.dark)
    }

    private func fact(_ k: String, _ v: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(k.uppercased()).font(.system(size: 10, weight: .bold, design: .rounded)).tracking(0.8).foregroundStyle(pal.inkSoft)
            Text(v).font(.system(size: 14, weight: .semibold, design: .rounded))
        }
        .padding(.horizontal, 14).padding(.vertical, 9)
        .background(Capsule().fill(Color.white.opacity(0.09)))
    }
}

/// First launch: the Creative Cloud-style chooser. The three built-ins are on and locked; extras are toggles.
struct FirstRunChooser: View {
    var done: () -> Void
    private let pal = Palette.make(.night, .clear)
    @State private var store = AppStore.shared
    @State private var picks: Set<String> = []

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 12) {
                BunnyView(wear: [.tuxedo]).frame(width: 34, height: 41).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Welcome to Bunnsuite").font(.serif(26, .semibold))
                    Text("Weather, Planner and Clock come with it. Pick any extras you'd like; you can change this any time in the Store.")
                        .font(.system(size: 13, design: .rounded)).foregroundStyle(pal.inkSoft).fixedSize(horizontal: false, vertical: true)
                }
            }
            VStack(spacing: 8) {
                ForEach(Suite.builtIn, id: \.self) { id in
                    row(mascot: Suite.mascot(id), title: Suite.title(id), sub: "Included", colors: store.apps.first { $0.id == id }?.colors ?? navyTint, on: .constant(true), locked: true)
                }
                ForEach(store.apps.filter { !ModuleRegistry.shared.isStandard($0.id) }) { a in
                    row(mascot: a.mascot, title: a.title, sub: a.subtitle, colors: a.colors,
                        on: Binding(get: { picks.contains(a.id) }, set: { if $0 { picks.insert(a.id) } else { picks.remove(a.id) } }), locked: false)
                }
                if store.apps.isEmpty {
                    Text(store.loading ? "Looking for extra bunnies…" : "Extras couldn't be loaded. You can add them later from the Store.")
                        .font(.system(size: 13, design: .rounded)).foregroundStyle(pal.inkSoft).padding(.vertical, 8)
                }
            }
            HStack {
                Button("Skip") { done() }.buttonStyle(BunnyButtonStyle())
                Spacer()
                Button(picks.isEmpty ? "Continue" : "Get \(picks.count) and continue") {
                    let chosen = store.apps.filter { picks.contains($0.id) }
                    Task { for a in chosen { await store.get(a) } }   // installs in the background; the rail fills in as each lands
                    done()
                }.buttonStyle(BunnyButtonStyle(prominent: true)).keyboardShortcut(.defaultAction)
            }
        }
        .padding(28).frame(width: 540)
        .background(LinearGradient(colors: [pal.top, pal.bottom], startPoint: .top, endPoint: .bottom))
        .foregroundStyle(pal.ink).preferredColorScheme(.dark)
        .onAppear { store.refreshIfStale() }
        .interactiveDismissDisabled()
    }

    private func row(mascot: Mascot?, title: String, sub: String, colors: [Color], on: Binding<Bool>, locked: Bool) -> some View {
        HStack(spacing: 12) {
            AppTile(mascot: mascot, colors: colors, size: 44)
            BunnyToggle(isOn: on, title: title, subtitle: sub, enabled: !locked)
        }
        .padding(10)
        .background {
            let s = RoundedRectangle(cornerRadius: 16, style: .continuous)
            s.fill(.ultraThinMaterial.opacity(0.35)); s.fill(pal.glass); s.strokeBorder(Palette.creamBase.opacity(0.1), lineWidth: 0.5)
        }
    }
}
