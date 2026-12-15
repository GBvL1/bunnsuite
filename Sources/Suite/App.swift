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
        if let i = args.firstIndex(of: "--logos"), i + 1 < args.count {
            MainActor.assumeIsolated { BunnySheet.renderLogos(to: args[i + 1]) }; return
        }
        if let i = args.firstIndex(of: "--bunnies"), i + 1 < args.count {
            MainActor.assumeIsolated { BunnySheet.render(to: args[i + 1]) }; return
        }
        BunnsuiteApp.main()
    }
}

struct BunnsuiteApp: App {
    init() {
        // Lets `swift run` behave like a real app (dock icon, focus).
        NSApplication.shared.setActivationPolicy(.regular)
        MainActor.assumeIsolated {
            Bunn.host = CoreHost()                 // before any app loads
            NoteRouter.shared.install()
            SyncEngine.shared.start()              // does nothing until the user signs in
            _ = CoreUpdater.shared                 // starts Sparkle's daily check
            ModuleRegistry.shared.loadInstalled()  // standard and downloaded apps, before the window and the menu bar ask for them
        }
    }

    var body: some Scene {
        Window("Bunnsuite", id: "main") {
            SuiteRoot()
                .frame(minWidth: 940, minHeight: 660)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1180, height: 820)
        .commands {
            CommandGroup(after: .appInfo) { Button("Check for Updates…") { CoreUpdater.shared.check() } }
            CommandGroup(after: .toolbar) {
                Button("Refresh Weather") { Bunn.places?.refresh() }
                    .keyboardShortcut("r")
                // ⌘1–⌘9 jump to the nth place.
                ForEach(0..<9, id: \.self) { i in
                    Button("Place \(i + 1)") { Bunn.places?.select(index: i) }
                        .keyboardShortcut(KeyEquivalent(Character("\(i + 1)")))
                }
            }
        }

        Settings { SettingsPage().frame(width: 640, height: 700).preferredColorScheme(.dark) }

        MenuBarExtra {
            MenuPanel()
        } label: {
            MenuLabel()
        }
        .menuBarExtraStyle(.window)
    }
}
