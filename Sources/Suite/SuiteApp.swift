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

/// Icon rail on the far left, tuxedo bunny on top.
struct SuiteRail: View {
    @Environment(PlacesStore.self) private var store
    @Binding var selected: SuiteApp
    @State private var showBadges = false
    @State private var showSettings = false

    private func railButton<C: View>(_ symbol: String, _ label: String, _ shown: Binding<Bool>, @ViewBuilder content: @escaping () -> C) -> some View {
        Button { shown.wrappedValue.toggle() } label: {
            Image(systemName: symbol).font(.system(size: 16)).frame(width: 38, height: 38)
                .foregroundStyle(Color.white.opacity(0.6)).contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(label).accessibilityLabel(label)
        .popover(isPresented: shown, arrowEdge: .trailing, content: content)
    }

    var body: some View {
        VStack(spacing: 10) {
            BunnyView(breed: .white, wear: [.tuxedo]).frame(width: 34, height: 41).padding(.top, 34).accessibilityHidden(true)
            ForEach(SuiteApp.allCases) { app in
                Button { selected = app } label: {
                    Image(systemName: app.symbol).font(.system(size: 16))
                        .frame(width: 38, height: 38)
                        .foregroundStyle(selected == app ? Color.white : Color.white.opacity(0.6))
                        .background(selected == app ? Color.white.opacity(0.18) : .clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(app.title)
                .accessibilityLabel(app.title)
                .accessibilityAddTraits(selected == app ? .isSelected : [])
            }
            Spacer()
            // The same two buttons on every tab; settings show the selected app's own.
            let palette = Mood.of(store.selected.flatMap { store.weather[$0.id] }).palette
            railButton("sparkles", "Trips and badges", $showBadges) { ExtrasPanel(palette: palette) }
            railButton("gearshape", "\(selected.title) settings", $showSettings) {
                SettingsView(app: selected).environment(\.colorScheme, selected == .weather && palette.isLight ? .light : .dark)
            }
            .padding(.bottom, 14)
        }
        .frame(width: 58)
        .background(Color.black.opacity(0.35))
    }
}

/// Only the selected app's views exist, so the others cost nothing.
struct SuiteRoot: View {
    // BUNN_APP=clock etc. picks the app for preview screenshots.
    @AppStorage(SuiteApp.key) private var raw = ProcessInfo.processInfo.environment["BUNN_APP"] ?? SuiteApp.weather.rawValue
    @State private var visibility = SuiteVisibility()
    @State private var upgrade = UpgradeNote()

    var body: some View {
        let app = SuiteApp(rawValue: raw) ?? .weather
        HStack(spacing: 0) {
            SuiteRail(selected: Binding(get: { app }, set: { raw = $0.rawValue }))
            Group {
                switch app {
                case .weather: WeatherRoot()
                case .planner: PlannerRoot()
                case .clock: ClockRoot()
                case .commute: CommuteRoot()
                case .pictureSwap: PictureSwapRoot()
                }
            }
        }
        .environment(visibility)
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
        .preferredColorScheme(app == .weather ? nil : .dark)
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
