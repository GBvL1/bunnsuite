import SwiftUI
import BunnSDK

/// Called by the thin executable (scripts/main.swift); the app itself lives in the BunnKit library so downloaded apps can link to it.
public func bunnMain() { Entry.main() }

enum Entry {
    static func main() {
        let args = CommandLine.arguments
        if args.contains("--selftest") { SelfTest.run(); return }
        if let i = args.firstIndex(of: "--icon"), i + 1 < args.count {
            MainActor.assumeIsolated { AppIcon.render(to: args[i + 1]) }; return
        }
        if let i = args.firstIndex(of: "--icon-legacy"), i + 1 < args.count {
            MainActor.assumeIsolated { AppIcon.render(to: args[i + 1], legacy: true) }; return
        }
        if let i = args.firstIndex(of: "--bunnies"), i + 1 < args.count {
            MainActor.assumeIsolated { BunnySheet.render(to: args[i + 1]) }; return
        }
        if let i = args.firstIndex(of: "--planner-parts"), i + 1 < args.count {
            MainActor.assumeIsolated { PlannerShare.renderParts(to: args[i + 1]) }; return
        }
        if let i = args.firstIndex(of: "--skylines"), i + 1 < args.count {
            MainActor.assumeIsolated { SkylineSheet.render(to: args[i + 1]) }; return
        }
        if args.contains("--live") {
            Task { await SelfTest.live(); exit(0) }
            dispatchMain()
        }
        BunnsuiteApp.main()
    }
}

struct BunnsuiteApp: App {
    @State private var store: PlacesStore

    init() {
        // Lets `swift run` behave like a real app (dock icon, focus).
        NSApplication.shared.setActivationPolicy(.regular)
        let places = PlacesStore()
        _store = State(initialValue: places)
        MainActor.assumeIsolated { Bunn.host = CoreHost(places: places) }   // before any downloaded app loads
    }

    var body: some Scene {
        Window("Bunnsuite", id: "main") {
            SuiteRoot()
                .environment(store)
                .frame(minWidth: 940, minHeight: 660)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1180, height: 820)
        .commands {
            CommandGroup(after: .toolbar) {
                Button("Refresh Weather") { Task { await store.refreshSelected() } }
                    .keyboardShortcut("r")
                // ⌘1–⌘9 jump to the nth place.
                ForEach(0..<9, id: \.self) { i in
                    Button("Place \(i + 1)") { if store.places.indices.contains(i) { store.selectedID = store.places[i].id } }
                        .keyboardShortcut(KeyEquivalent(Character("\(i + 1)")))
                }
            }
        }

        Settings { SettingsPage().environment(store).frame(width: 640, height: 700).preferredColorScheme(.dark) }

        MenuBarExtra {
            MenuForecast().environment(store)
        } label: {
            MenuLabel().environment(store)
        }
        .menuBarExtraStyle(.window)
    }
}
