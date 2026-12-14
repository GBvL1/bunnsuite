import SwiftUI
import AppKit
import BunnSDK

/// The menu bar item: the label of the app that draws one (Bunnweather), else the bunny head, then every app's mark.
struct MenuLabel: View {
    var body: some View {
        let reg = ModuleRegistry.shared
        HStack(spacing: 4) {
            if let v = reg.modules.lazy.compactMap({ $0.menuLabel() }).first { v } else { Image(nsImage: bunnMenuGlyph) }
            ForEach(reg.modules, id: \.id) { $0.labelMark() }
        }
        .task { AppStore.shared.scheduleAutoUpdates()
            if !ModuleRegistry.shared.broken.isEmpty { AppStore.shared.refreshIfStale() } }   // an installed app needs a build for this SDK
    }
}

/// The pop-up. The app that owns its look (Bunnweather) draws it and asks the core for the other apps' rows and the footer.
struct MenuPanel: View {
    var body: some View {
        let reg = ModuleRegistry.shared
        let extras = MenuExtras(
            peek: { id, p in reg.module(id)?.peekRow(p) ?? AnyView(EmptyView()) },
            others: { except, p in
                let rows = Suite.available.filter { $0 != except }.compactMap { reg.module($0)?.peekRow(p) }
                return AnyView(VStack(alignment: .leading, spacing: 12) { ForEach(rows.indices, id: \.self) { rows[$0] } })
            },
            footer: { p, note in AnyView(MenuFooter(palette: p, note: note)) })
        Group {
            if let v = reg.modules.lazy.compactMap({ $0.menuPanel(extras) }).first { v } else {
                let p = Palette.make(.night, .clear)
                VStack(alignment: .leading, spacing: 12) {
                    extras.others("", p)
                    extras.footer(p, nil)
                }
                .foregroundStyle(p.ink).environment(\.bunnyInk, p.ink).padding(14).frame(width: 300)
                .background(LinearGradient(colors: [p.top, p.bottom], startPoint: .top, endPoint: .bottom))
                .environment(\.colorScheme, .dark)
            }
        }
        .onAppear { reg.modules.forEach { $0.menuOpened() } }
    }
}

struct MenuFooter: View {
    var palette: Palette
    var note: String?
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Hairline(color: palette.ink)
            HStack {
                Button("Open Bunnsuite") {
                    openWindow(id: "main")
                    NSApp.activate(ignoringOtherApps: true)
                }.buttonStyle(BunnyButtonStyle(prominent: true))
                Spacer()
                if let note { Text(note).font(.caption2).foregroundStyle(palette.inkSoft); Spacer() }
                Button("Quit") { NSApp.terminate(nil) }.buttonStyle(BunnyButtonStyle())
            }
        }
    }
}
