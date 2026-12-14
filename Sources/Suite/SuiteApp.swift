import SwiftUI
import AppKit

/// The apps that ship inside Bunnsuite. Everything else is a downloaded `SuiteModule` (see Modules.swift).
enum SuiteApp: String, CaseIterable, Identifiable {
    case weather, planner, clock
    var id: String { rawValue }
    static let key = "suiteApp"

    var title: String {
        switch self {
        case .weather: "Bunnweather"
        case .planner: "Bunnplanner"
        case .clock: "Bunnclock"
        }
    }
    var symbol: String {
        switch self {
        case .weather: "cloud.sun.fill"
        case .planner: "calendar"
        case .clock: "timer"
        }
    }
    /// `bunnsuite://clock` -> .clock (host compared case-insensitively).
    static func from(url: URL) -> SuiteApp? {
        Suite.host(url).flatMap { h in allCases.first { $0.rawValue.lowercased() == h } }
    }
}

/// Rail ids, titles and links for built-in and downloaded apps alike.
enum Suite {
    static let storeID = "store"
    static var builtIn: [String] { SuiteApp.allCases.map(\.rawValue) }
    /// Built-ins, then installed downloads.
    @MainActor static var available: [String] { builtIn + ModuleRegistry.shared.installed.filter { ModuleRegistry.shared.module($0) != nil } }
    @MainActor static func title(_ id: String) -> String { SuiteApp(rawValue: id)?.title ?? ModuleRegistry.shared.module(id)?.title ?? id }
    @MainActor static func symbol(_ id: String) -> String { SuiteApp(rawValue: id)?.symbol ?? ModuleRegistry.shared.module(id)?.symbol ?? "app" }
    /// The lowercased host of a `bunnsuite://` link, nil for any other URL.
    static func host(_ url: URL) -> String? { url.scheme == "bunnsuite" ? url.host?.lowercased() : nil }
}

/// True while a Bunnsuite window can actually be seen. Clock and Commute stop their work when it is false,
/// so a hidden or covered window costs nothing.
@MainActor @Observable
final class SuiteVisibility {
    private(set) var visible = true
    @ObservationIgnored private var tokens: [NSObjectProtocol] = []

    init() {
        let nc = NotificationCenter.default
        for name in [NSWindow.didChangeOcclusionStateNotification, NSWindow.didMiniaturizeNotification,
                     NSWindow.didDeminiaturizeNotification, NSApplication.didHideNotification, NSApplication.didUnhideNotification] {
            tokens.append(nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.update() }
            })
        }
    }

    private func update() {
        // The menu bar popover is a window too; only a window that can be main counts.
        let now = !NSApp.isHidden && NSApp.windows.contains { $0.canBecomeMain && $0.occlusionState.contains(.visible) && !$0.isMiniaturized }
        if now != visible { visible = now }
    }
}

/// Saved order of the apps in the rail. Unknown or missing apps are dropped or appended, so a new app never vanishes.
enum RailOrder {
    static let key = "suiteOrder"
    static func resolve(_ saved: String, available: [String]) -> [String] {
        var out: [String] = []
        for part in saved.split(separator: ",").map(String.init) where available.contains(part) && !out.contains(part) { out.append(part) }
        return out + available.filter { !out.contains($0) }
    }
    static func encode(_ apps: [String]) -> String { apps.joined(separator: ",") }
    static func move(_ apps: [String], from: Int, to: Int) -> [String] {
        guard apps.indices.contains(from), apps.indices.contains(to), from != to else { return apps }
        var a = apps; a.insert(a.remove(at: from), at: to); return a
    }
}

/// What the page area shows besides an app.
enum SuiteOverlay { case store, settings }

/// Icon rail on the far left: tuxedo bunny, the apps (drag to reorder), Settings pinned at the bottom.
struct SuiteRail: View {
    @Binding var selected: String
    @Binding var overlay: SuiteOverlay?
    var updates = false
    @AppStorage(RailOrder.key) private var saved = ""
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var pill
    @State private var dragID: String?
    @State private var dragY: CGFloat = 0
    @State private var justDropped = false   // the mouse-up that ends a drag must not also select
    @State private var hovered: String?

    private let size: CGFloat = 38, gap: CGFloat = 10
    private var step: CGFloat { size + gap }
    private var spring: Animation? { reduceMotion ? nil : .spring(duration: 0.35, bounce: 0.2) }

    private var apps: [String] { RailOrder.resolve(saved, available: Suite.available) }

    /// The slot the lifted icon would land in right now.
    private func target(_ apps: [String]) -> Int? {
        guard let id = dragID, let from = apps.firstIndex(of: id) else { return nil }
        return min(max(from + Int((dragY / step).rounded()), 0), apps.count - 1)
    }

    /// Icons between the lifted one's slot and its target slide one slot out of the way.
    private func shift(_ i: Int, _ apps: [String]) -> CGFloat {
        guard let id = dragID, let from = apps.firstIndex(of: id), let to = target(apps) else { return 0 }
        if from < to, i > from, i <= to { return -step }
        if from > to, i >= to, i < from { return step }
        return 0
    }

    private func drop(_ apps: [String]) {
        guard let id = dragID, let from = apps.firstIndex(of: id), let to = target(apps) else { dragID = nil; dragY = 0; return }
        justDropped = true
        withAnimation(spring) {
            saved = RailOrder.encode(RailOrder.move(apps, from: from, to: to))
            dragID = nil; dragY = 0
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { justDropped = false }
    }

    private func select(_ app: String) { withAnimation(spring) { selected = app; overlay = nil } }

    private func icon(_ symbol: String, active: Bool, hover: Bool) -> some View {
        Image(systemName: symbol).font(.system(size: 16)).frame(width: size, height: size)
            .foregroundStyle(active ? Color.white : Color.white.opacity(hover ? 0.85 : 0.6))
            .background {
                if active { RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.white.opacity(0.18)).matchedGeometryEffect(id: "pill", in: pill) }
                else if hover { RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.white.opacity(0.07)) }
            }
            .contentShape(Rectangle())
    }

    var body: some View {
        let apps = apps
        VStack(spacing: gap) {
            BunnyView(breed: .white, wear: [.tuxedo]).frame(width: 34, height: 41).padding(.top, 34).accessibilityHidden(true)
            ForEach(Array(apps.enumerated()), id: \.element) { i, app in
                let lifted = dragID == app
                icon(Suite.symbol(app), active: selected == app && overlay == nil, hover: hovered == app && dragID == nil)
                    .scaleEffect(lifted && !reduceMotion ? 1.12 : 1)
                    .shadow(color: .black.opacity(lifted ? 0.45 : 0), radius: lifted ? 10 : 0, y: lifted ? 4 : 0)
                    .offset(y: lifted ? dragY : shift(i, apps))
                    .zIndex(lifted ? 1 : 0)
                    .animation(lifted ? .interactiveSpring(duration: 0.18) : spring, value: dragY)
                    .animation(spring, value: dragID)
                    .onHover { hovered = $0 ? app : (hovered == app ? nil : hovered) }
                    .onTapGesture { if dragID == nil && !justDropped { select(app) } }
                    .gesture(DragGesture(minimumDistance: 6)
                        .onChanged { v in
                            if dragID == nil { dragID = app }
                            if dragID == app { dragY = v.translation.height }
                        }
                        .onEnded { _ in drop(apps) })
                    .help(Suite.title(app))
                    .accessibilityElement().accessibilityLabel(Suite.title(app))
                    .accessibilityAddTraits(selected == app && overlay == nil ? [.isButton, .isSelected] : .isButton)
                    .accessibilityAction { select(app) }
                    .accessibilityAction(named: "Move up") { if i > 0 { withAnimation(spring) { saved = RailOrder.encode(RailOrder.move(apps, from: i, to: i - 1)) } } }
                    .accessibilityAction(named: "Move down") { if i < apps.count - 1 { withAnimation(spring) { saved = RailOrder.encode(RailOrder.move(apps, from: i, to: i + 1)) } } }
            }
            Spacer()
            icon("square.grid.2x2", active: overlay == .store, hover: hovered == "store")
                .overlay(alignment: .topTrailing) { if updates { Circle().fill(Palette.gold).frame(width: 7, height: 7).offset(x: -6, y: 6).accessibilityHidden(true) } }
                .onHover { hovered = $0 ? "store" : (hovered == "store" ? nil : hovered) }
                .onTapGesture { withAnimation(spring) { overlay = .store } }
                .help("App Store")
                .accessibilityElement().accessibilityLabel(updates ? "App Store, updates available" : "App Store").accessibilityAddTraits(overlay == .store ? [.isButton, .isSelected] : .isButton)
                .accessibilityAction { withAnimation(spring) { overlay = .store } }
            icon("gearshape", active: overlay == .settings, hover: hovered == "settings")
                .onHover { hovered = $0 ? "settings" : (hovered == "settings" ? nil : hovered) }
                .onTapGesture { withAnimation(spring) { overlay = .settings } }
                .help("Settings")
                .accessibilityElement().accessibilityLabel("Settings").accessibilityAddTraits(overlay == .settings ? [.isButton, .isSelected] : .isButton)
                .accessibilityAction { withAnimation(spring) { overlay = .settings } }
                .padding(.bottom, 14)
        }
        .frame(width: 58)
        .background(Color.black.opacity(0.35))
    }
}

/// Only the selected app's views exist, so the others cost nothing.
struct SuiteRoot: View {
    // BUNN_APP=clock (or settings, store) picks the page for preview screenshots.
    private static let preview = ProcessInfo.processInfo.environment["BUNN_APP"]
    @AppStorage(SuiteApp.key) private var raw = SuiteRoot.preview.flatMap { SuiteApp(rawValue: $0)?.rawValue } ?? SuiteApp.weather.rawValue
    @State private var overlay: SuiteOverlay? = SuiteRoot.preview == "settings" ? .settings : SuiteRoot.preview == "store" ? .store : nil
    @State private var visibility = SuiteVisibility()
    @State private var upgrade = UpgradeNote()
    @State private var store = AppStore.shared
    @State private var registry = ModuleRegistry.shared
    @AppStorage(AppStore.chosenKey) private var chosen = SuiteRoot.preview != nil   // first-run chooser; never in preview shots
    @Environment(PlacesStore.self) private var places
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // An app that was removed (or fails to load) falls back to the weather page.
        let id = Suite.available.contains(raw) ? raw : SuiteApp.weather.rawValue
        HStack(spacing: 0) {
            SuiteRail(selected: Binding(get: { id }, set: { raw = $0 }), overlay: $overlay, updates: !store.updates.isEmpty || store.needsRestart)
            ZStack {
                switch overlay {
                case .settings: SettingsPage().transition(.opacity)
                case .store: StorePage().transition(.opacity)
                case nil:
                    Group {
                        if let app = SuiteApp(rawValue: id) {
                            switch app {
                            case .weather: WeatherRoot()
                            case .planner: PlannerRoot()
                            case .clock: ClockRoot()
                            }
                        } else if let m = registry.module(id) { m.root() }
                    }
                    .id(id).transition(.opacity)
                }
            }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: overlay == nil ? raw : String(describing: overlay))
        }
        .environment(visibility)
        .onOpenURL { open($0) }
        .onAppear { Snapshot.scheduleIfAsked(); upgrade.runOnce(); store.refreshIfStale() }
        .onChange(of: overlay) { _, o in if o == .store { store.refreshIfStale() } }
        .sheet(isPresented: Binding(get: { !chosen }, set: { chosen = !$0 })) { FirstRunChooser { chosen = true } }
        .overlay(alignment: .top) {
            if let t = upgrade.text {
                Text(t).font(.callout).padding(.horizontal, 14).padding(.vertical, 8)
                    .background(.regularMaterial, in: Capsule()).padding(.top, 12)
                    .task { try? await Task.sleep(for: .seconds(8)); upgrade.text = nil }
                    .onTapGesture { upgrade.text = nil }
            }
        }
        .ignoresSafeArea()
        .background(Color(hex: 0x17213A))
        .preferredColorScheme(id == SuiteApp.weather.rawValue && overlay == nil ? nil : .dark)
    }

    /// `bunnsuite://<app>`: a built-in or installed app opens; any other name is a downloadable one (a widget tap), so the store opens on it.
    private func open(_ url: URL) {
        guard let host = Suite.host(url) else { return }
        if host == Suite.storeID { overlay = .store; return }
        if let app = SuiteApp.from(url: url) {
            raw = app.rawValue; overlay = nil
            if app == .clock { ClockStore.shared.handle(url) }
            if app == .planner { CalendarStore.shared.open(url: url) }
            if app == .weather, let id = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "place" })?.value, places.places.contains(where: { $0.id == id }) { places.selectedID = id }
        } else if let m = registry.modules.first(where: { $0.id.lowercased() == host }) {
            raw = m.id; overlay = nil; m.handle(url: url)
        } else {
            store.focus = host; overlay = .store
        }
    }
}
