import SwiftUI
import AppKit

/// The apps in the suite, in rail order.
enum SuiteApp: String, CaseIterable, Identifiable {
    case weather, planner, clock, commute, pictureSwap
    var id: String { rawValue }
    static let key = "suiteApp"

    var title: String {
        switch self {
        case .weather: "Bunnweather"
        case .planner: "Bunnplanner"
        case .clock: "Bunnclock"
        case .commute: "Bunntravel"
        case .pictureSwap: "Bunnshare"
        }
    }
    /// `bunnsuite://pictureSwap` -> .pictureSwap (host compared case-insensitively).
    static func from(url: URL) -> SuiteApp? {
        guard url.scheme == "bunnsuite", let host = url.host?.lowercased() else { return nil }
        return allCases.first { $0.rawValue.lowercased() == host }
    }
    var symbol: String {
        switch self {
        case .weather: "cloud.sun.fill"
        case .planner: "calendar"
        case .clock: "timer"
        case .commute: "tram.fill"
        case .pictureSwap: "photo.on.rectangle.angled"
        }
    }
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
    static func resolve(_ saved: String) -> [SuiteApp] {
        var out: [SuiteApp] = []
        for part in saved.split(separator: ",") { if let a = SuiteApp(rawValue: String(part)), !out.contains(a) { out.append(a) } }
        return out + SuiteApp.allCases.filter { !out.contains($0) }
    }
    static func encode(_ apps: [SuiteApp]) -> String { apps.map(\.rawValue).joined(separator: ",") }
    static func move(_ apps: [SuiteApp], from: Int, to: Int) -> [SuiteApp] {
        guard apps.indices.contains(from), apps.indices.contains(to), from != to else { return apps }
        var a = apps; a.insert(a.remove(at: from), at: to); return a
    }
}

/// Icon rail on the far left: tuxedo bunny, the apps (drag to reorder), Settings pinned at the bottom.
struct SuiteRail: View {
    @Binding var selected: SuiteApp
    @Binding var settingsShown: Bool
    @AppStorage(RailOrder.key) private var saved = ""
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var pill
    @State private var dragID: SuiteApp?
    @State private var dragY: CGFloat = 0
    @State private var justDropped = false   // the mouse-up that ends a drag must not also select
    @State private var hovered: String?

    private let size: CGFloat = 38, gap: CGFloat = 10
    private var step: CGFloat { size + gap }
    private var spring: Animation? { reduceMotion ? nil : .spring(duration: 0.35, bounce: 0.2) }

    private var apps: [SuiteApp] { RailOrder.resolve(saved) }

    /// The slot the lifted icon would land in right now.
    private func target(_ apps: [SuiteApp]) -> Int? {
        guard let id = dragID, let from = apps.firstIndex(of: id) else { return nil }
        return min(max(from + Int((dragY / step).rounded()), 0), apps.count - 1)
    }

    /// Icons between the lifted one's slot and its target slide one slot out of the way.
    private func shift(_ i: Int, _ apps: [SuiteApp]) -> CGFloat {
        guard let id = dragID, let from = apps.firstIndex(of: id), let to = target(apps) else { return 0 }
        if from < to, i > from, i <= to { return -step }
        if from > to, i >= to, i < from { return step }
        return 0
    }

    private func drop(_ apps: [SuiteApp]) {
        guard let id = dragID, let from = apps.firstIndex(of: id), let to = target(apps) else { dragID = nil; dragY = 0; return }
        justDropped = true
        withAnimation(spring) {
            saved = RailOrder.encode(RailOrder.move(apps, from: from, to: to))
            dragID = nil; dragY = 0
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { justDropped = false }
    }

    private func select(_ app: SuiteApp) { withAnimation(spring) { selected = app; settingsShown = false } }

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
                icon(app.symbol, active: selected == app && !settingsShown, hover: hovered == app.id && dragID == nil)
                    .scaleEffect(lifted && !reduceMotion ? 1.12 : 1)
                    .shadow(color: .black.opacity(lifted ? 0.45 : 0), radius: lifted ? 10 : 0, y: lifted ? 4 : 0)
                    .offset(y: lifted ? dragY : shift(i, apps))
                    .zIndex(lifted ? 1 : 0)
                    .animation(lifted ? .interactiveSpring(duration: 0.18) : spring, value: dragY)
                    .animation(spring, value: dragID)
                    .onHover { hovered = $0 ? app.id : (hovered == app.id ? nil : hovered) }
                    .onTapGesture { if dragID == nil && !justDropped { select(app) } }
                    .gesture(DragGesture(minimumDistance: 6)
                        .onChanged { v in
                            if dragID == nil { dragID = app }
                            if dragID == app { dragY = v.translation.height }
                        }
                        .onEnded { _ in drop(apps) })
                    .help(app.title)
                    .accessibilityElement().accessibilityLabel(app.title)
                    .accessibilityAddTraits(selected == app && !settingsShown ? [.isButton, .isSelected] : .isButton)
                    .accessibilityAction { select(app) }
                    .accessibilityAction(named: "Move up") { if i > 0 { withAnimation(spring) { saved = RailOrder.encode(RailOrder.move(apps, from: i, to: i - 1)) } } }
                    .accessibilityAction(named: "Move down") { if i < apps.count - 1 { withAnimation(spring) { saved = RailOrder.encode(RailOrder.move(apps, from: i, to: i + 1)) } } }
            }
            Spacer()
            icon("gearshape", active: settingsShown, hover: hovered == "settings")
                .onHover { hovered = $0 ? "settings" : (hovered == "settings" ? nil : hovered) }
                .onTapGesture { withAnimation(spring) { settingsShown = true } }
                .help("Settings")
                .accessibilityElement().accessibilityLabel("Settings").accessibilityAddTraits(settingsShown ? [.isButton, .isSelected] : .isButton)
                .accessibilityAction { withAnimation(spring) { settingsShown = true } }
                .padding(.bottom, 14)
        }
        .frame(width: 58)
        .background(Color.black.opacity(0.35))
    }
}

/// Only the selected app's views exist, so the others cost nothing.
struct SuiteRoot: View {
    // BUNN_APP=clock (or settings) picks the page for preview screenshots.
    private static let preview = ProcessInfo.processInfo.environment["BUNN_APP"]
    @AppStorage(SuiteApp.key) private var raw = SuiteRoot.preview.flatMap { SuiteApp(rawValue: $0)?.rawValue } ?? SuiteApp.weather.rawValue
    @State private var showSettings = SuiteRoot.preview == "settings"
    @State private var visibility = SuiteVisibility()
    @State private var upgrade = UpgradeNote()
    @Environment(PlacesStore.self) private var places
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let app = SuiteApp(rawValue: raw) ?? .weather
        HStack(spacing: 0) {
            SuiteRail(selected: Binding(get: { app }, set: { raw = $0.rawValue }), settingsShown: $showSettings)
            ZStack {
                if showSettings { SettingsPage().transition(.opacity) }
                else {
                    Group {
                        switch app {
                        case .weather: WeatherRoot()
                        case .planner: PlannerRoot()
                        case .clock: ClockRoot()
                        case .commute: CommuteRoot()
                        case .pictureSwap: PictureSwapRoot()
                        }
                    }
                    .id(app).transition(.opacity)
                }
            }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: showSettings ? "settings" : raw)
        }
        .environment(visibility)
        .onOpenURL { if let app = SuiteApp.from(url: $0) { raw = app.rawValue; showSettings = false; if app == .clock { ClockStore.shared.handle($0) }; if app == .planner { CalendarStore.shared.open(url: $0) }
            if app == .weather, let id = URLComponents(url: $0, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "place" })?.value, places.places.contains(where: { $0.id == id }) { places.selectedID = id } } }
        .onAppear { Snapshot.scheduleIfAsked(); upgrade.runOnce() }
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
        .preferredColorScheme(app == .weather && !showSettings ? nil : .dark)
    }
}

struct ComingSoon: View {
    var app: SuiteApp
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: app.symbol).font(.system(size: 36))
            Text(app.title).font(.title2.bold())
            Text("Hopping over soon.").foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
