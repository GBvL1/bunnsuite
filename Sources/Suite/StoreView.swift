import SwiftUI
import BunnSDK

/// Gradient tile standing in for an app icon.
private struct AppTile: View {
    var symbol: String
    var colors: [Color]
    var size: CGFloat = 56
    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.23, style: .continuous)
            .fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
            .frame(width: size, height: size)
            .overlay(Image(systemName: symbol).font(.system(size: size * 0.44)).foregroundStyle(.white.opacity(0.95)))
            .overlay(RoundedRectangle(cornerRadius: size * 0.23, style: .continuous).strokeBorder(.white.opacity(0.18), lineWidth: 0.5))
            .accessibilityHidden(true)
    }
}

private extension CatalogApp {
    var colors: [Color] {
        if let t = tint, t.count == 2, let a = UInt32(t[0], radix: 16), let b = UInt32(t[1], radix: 16) { return [Color(hex: a), Color(hex: b)] }
        let h = Double(id.unicodeScalars.reduce(7) { ($0 &* 31 &+ Int($1.value)) % 360 }) / 360
        return [Color(hue: h, saturation: 0.45, brightness: 0.85), Color(hue: (h + 0.08).truncatingRemainder(dividingBy: 1), saturation: 0.6, brightness: 0.55)]
    }
    var sizeText: String { ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file) }
}

/// Get / progress ring / Open / Update, like the App Store button.
private struct GetButton: View {
    var app: CatalogApp
    var store: AppStore
    var registry: ModuleRegistry

    var body: some View {
        let installed = registry.isInstalled(app.id)
        let needsUpdate = store.updates.contains { $0.id == app.id }
        switch store.state[app.id] ?? .idle {
        case .downloading(let p):
            ProgressView(value: p).progressViewStyle(.circular).controlSize(.small).frame(width: 60, height: 28)
                .accessibilityLabel("Downloading \(app.title)").accessibilityValue("\(Int(p * 100)) percent")
        case .installing:
            Text("Installing…").font(.system(size: 12, weight: .semibold, design: .rounded)).foregroundStyle(.secondary).frame(height: 28)
        case .failed(let why):
            Button("Retry") { Task { await store.get(app) } }.buttonStyle(BunnyButtonStyle(destructive: true)).help(why)
        case .idle:
            if needsUpdate { Button("Update") { Task { await store.get(app) } }.buttonStyle(BunnyButtonStyle(prominent: true)) }
            else if installed { Button("Open") { NSWorkspace.shared.open(URL(string: "bunnsuite://\(app.id)")!) }.buttonStyle(BunnyButtonStyle()) }
            else { Button("Get") { Task { await store.get(app) } }.buttonStyle(BunnyButtonStyle(prominent: true)).accessibilityLabel("Get \(app.title)") }
        }
    }
}

struct StorePage: View {
    private let pal = Palette.make(.night, .clear)
    @State private var store = AppStore.shared
    @State private var registry = ModuleRegistry.shared
    @State private var detail: CatalogApp?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                header
                if store.needsRestart { restartBanner }
                if let hero = store.apps.first(where: { !registry.isInstalled($0.id) }) ?? store.apps.first(where: { !registry.isStandard($0.id) }) { featured(hero) }
                if !store.updates.isEmpty { updates }
                includedRow
                otherMac
                more
            }
            .padding(.horizontal, 28).padding(.top, 34).padding(.bottom, 28)
            .frame(maxWidth: 980, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.never)
        .background(LinearGradient(colors: [pal.top, pal.bottom], startPoint: .top, endPoint: .bottom))
        .foregroundStyle(pal.ink)
        .sheet(item: $detail) { app in DetailSheet(app: app, store: store, registry: registry, pal: pal) }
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
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Store").font(.serif(34, .semibold))
                Text("Pick the bunnies you want. Leave the rest.").foregroundStyle(pal.inkSoft)
            }
            Spacer()
            if store.loading { ProgressView().controlSize(.small) }
            else { Button { store.refreshIfStale(force: true) } label: { Image(systemName: "arrow.clockwise") }.buttonStyle(BunnyButtonStyle()).help("Check for new apps").accessibilityLabel("Refresh") }
        }
    }

    private var restartBanner: some View {
        HStack {
            Label("Relaunch Bunnsuite to finish updating.", systemImage: "arrow.triangle.2.circlepath")
            Spacer()
            Button("Relaunch") { store.relaunch() }.buttonStyle(BunnyButtonStyle(prominent: true))
        }
        .padding(14).background(pal.glass, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func featured(_ a: CatalogApp) -> some View {
        HStack(spacing: 20) {
            AppTile(symbol: a.symbol, colors: a.colors, size: 84)
            VStack(alignment: .leading, spacing: 6) {
                Text(registry.isInstalled(a.id) ? "INSTALLED" : "FEATURED").font(.caption.weight(.bold)).tracking(1.2).foregroundStyle(.white.opacity(0.75))
                Text(a.title).font(.serif(30, .semibold))
                Text(a.subtitle).foregroundStyle(.white.opacity(0.85)).lineLimit(2)
            }
            Spacer(minLength: 12)
            GetButton(app: a, store: store, registry: registry)
        }
        .foregroundStyle(.white)
        .padding(24)
        .background(LinearGradient(colors: a.colors, startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(.white.opacity(0.15), lineWidth: 0.5))
        .contentShape(Rectangle()).onTapGesture { detail = a }
        .accessibilityElement(children: .contain)
    }

    private var updates: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("Updates")
            ForEach(store.updates) { a in
                HStack(spacing: 12) {
                    AppTile(symbol: a.symbol, colors: a.colors, size: 40)
                    VStack(alignment: .leading) { Text(a.title).font(.headline); Text("Version \(a.version)").font(.caption).foregroundStyle(pal.inkSoft) }
                    Spacer()
                    GetButton(app: a, store: store, registry: registry)
                }
            }
        }
    }

    private var includedRow: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("Included with Bunnsuite")
            HStack(spacing: 12) {
                ForEach(Suite.builtIn, id: \.self) { id in
                    HStack(spacing: 12) {
                        AppTile(symbol: Suite.symbol(id), colors: [Color(hex: 0x3C5A9A), Color(hex: 0x1F2D52)], size: 44)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(Suite.title(id)).font(.headline)
                            Text(registry.loadedVersion[id].map { "Included · version \($0)" } ?? "Included").font(.caption).foregroundStyle(pal.inkSoft)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(12).frame(maxWidth: .infinity)
                    .background(pal.glass, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    /// Apps installed on the user's other Macs (from sync) that this Mac does not have yet; one click installs.
    @ViewBuilder private var otherMac: some View {
        let missing = store.apps.filter { SyncEngine.shared.otherMacApps.contains($0.id) && !registry.isInstalled($0.id) }
        if !missing.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                sectionTitle("On your other Mac")
                ForEach(missing) { a in
                    HStack(spacing: 12) {
                        Text(a.title).font(.headline)
                        Spacer(minLength: 0)
                        GetButton(app: a, store: store, registry: registry)
                    }
                    .padding(12).background(pal.glass, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
            }
        }
    }

    private var more: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("More bunnies")
            if store.apps.isEmpty && store.unavailable.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: store.offline ? "wifi.slash" : "tray").font(.system(size: 28)).foregroundStyle(pal.inkSoft)
                    Text(store.offline ? "Couldn't reach the store" : store.loading ? "Looking for bunnies…" : "Nothing new yet").font(.headline)
                    if store.offline { Text("Check your connection and try again.").font(.callout).foregroundStyle(pal.inkSoft) }
                }
                .frame(maxWidth: .infinity).padding(.vertical, 40)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 14, alignment: .top)], spacing: 14) {
                    ForEach(store.apps.filter { !registry.isStandard($0.id) }) { a in
                        HStack(spacing: 14) {
                            AppTile(symbol: a.symbol, colors: a.colors)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(a.title).font(.headline)
                                Text(a.subtitle).font(.callout).foregroundStyle(pal.inkSoft).lineLimit(2)
                            }
                            Spacer(minLength: 8)
                            GetButton(app: a, store: store, registry: registry)
                        }
                        .padding(14)
                        .background(pal.glass, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .contentShape(Rectangle()).onTapGesture { detail = a }
                    }
                    ForEach(store.unavailable) { a in
                        HStack(spacing: 14) {
                            AppTile(symbol: a.symbol, colors: a.colors).opacity(0.5)
                            VStack(alignment: .leading, spacing: 2) { Text(a.title).font(.headline); Text("Not available for this version yet").font(.callout).foregroundStyle(pal.inkSoft) }
                            Spacer(minLength: 0)
                        }
                        .padding(14).background(pal.glass, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    }
                }
            }
        }
    }

    private func sectionTitle(_ t: String) -> some View { Text(t).font(.serif(20, .semibold)) }
}

private struct DetailSheet: View {
    var app: CatalogApp
    var store: AppStore
    var registry: ModuleRegistry
    var pal: Palette
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 16) {
                AppTile(symbol: app.symbol, colors: app.colors, size: 72)
                VStack(alignment: .leading, spacing: 3) {
                    Text(app.title).font(.serif(26, .semibold))
                    Text(app.subtitle).foregroundStyle(pal.inkSoft)
                }
                Spacer()
                GetButton(app: app, store: store, registry: registry)
            }
            Hairline(color: pal.ink)
            Text(app.about).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 28) {
                fact("Version", app.version); fact("Size", app.sizeText); fact("Price", "Free")
            }
            if case .failed(let why) = store.state[app.id] { Text(why).font(.callout).foregroundStyle(Color(hex: 0xFF9C94)) }
            HStack {
                if registry.isInstalled(app.id) && !registry.isStandard(app.id) { Button("Remove") { store.remove(app.id) }.buttonStyle(BunnyButtonStyle(destructive: true)) }
                Spacer()
                Button("Done") { dismiss() }.buttonStyle(BunnyButtonStyle()).keyboardShortcut(.defaultAction)
            }
            if registry.isInstalled(app.id) && !registry.isStandard(app.id) { Text("Removing keeps your data, so getting it again brings everything back.").font(.caption).foregroundStyle(pal.inkSoft) }
        }
        .padding(26).frame(width: 520)
        .background(LinearGradient(colors: [pal.top, pal.bottom], startPoint: .top, endPoint: .bottom))
        .foregroundStyle(pal.ink).preferredColorScheme(.dark)
    }

    private func fact(_ k: String, _ v: String) -> some View {
        VStack(alignment: .leading, spacing: 2) { Text(k.uppercased()).font(.caption2.weight(.bold)).foregroundStyle(pal.inkSoft); Text(v).font(.callout.weight(.medium)) }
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
            VStack(alignment: .leading, spacing: 4) {
                Text("Welcome to Bunnsuite").font(.serif(28, .semibold))
                Text("Weather, Planner and Clock come with it. Pick any extras you'd like; you can change this any time in the Store.").foregroundStyle(pal.inkSoft)
            }
            VStack(spacing: 8) {
                ForEach(Suite.builtIn, id: \.self) { id in row(symbol: Suite.symbol(id), title: Suite.title(id), sub: "Included", colors: [Color(hex: 0x3C5A9A), Color(hex: 0x1F2D52)], on: .constant(true), locked: true) }
                ForEach(store.apps.filter { !ModuleRegistry.shared.isStandard($0.id) }) { a in
                    row(symbol: a.symbol, title: a.title, sub: a.subtitle, colors: a.colors,
                        on: Binding(get: { picks.contains(a.id) }, set: { if $0 { picks.insert(a.id) } else { picks.remove(a.id) } }), locked: false)
                }
                if store.apps.isEmpty { Text(store.loading ? "Looking for extra bunnies…" : "Extras couldn't be loaded. You can add them later from the Store.").font(.callout).foregroundStyle(pal.inkSoft).padding(.vertical, 8) }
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

    private func row(symbol: String, title: String, sub: String, colors: [Color], on: Binding<Bool>, locked: Bool) -> some View {
        HStack(spacing: 12) {
            AppTile(symbol: symbol, colors: colors, size: 40)
            VStack(alignment: .leading, spacing: 1) { Text(title).font(.headline); Text(sub).font(.caption).foregroundStyle(pal.inkSoft).lineLimit(1) }
            Spacer()
            Toggle("", isOn: on).labelsHidden().toggleStyle(.switch).disabled(locked).accessibilityLabel(title)
        }
        .padding(10).background(pal.glass, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}
