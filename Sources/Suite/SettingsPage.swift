import SwiftUI
import AppKit
import BunnSDK

/// One page with a section per app, plus General. Opened from the pinned rail item and by ⌘,.
struct SettingsPage: View {
    private let pal = Palette.make(.night, .clear)
    @State private var registry = ModuleRegistry.shared
    @AppStorage(AppStore.autoKey, store: Bunn.shared) private var autoUpdate = true
    @State private var coreAuto = CoreUpdater.shared.automatic
    @State private var confirmUninstall = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Bunnsuite Settings").font(.serif(26, .semibold))
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 330), spacing: 14, alignment: .top)], spacing: 14) {
                    ForEach(registry.modules, id: \.id) { m in m.settingsCard(pal) }
                    general
                }
                ForEach(registry.modules, id: \.id) { m in m.settingsFooter(pal).padding(.top, 14) }
            }
            .scrollIndicators(.never)
        }
        .padding(.horizontal, 24).padding(.top, 34).padding(.bottom, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(LinearGradient(colors: [pal.top, pal.bottom], startPoint: .top, endPoint: .bottom))
        .foregroundStyle(pal.ink)
        .confirmationDialog("Uninstall Bunnsuite?", isPresented: $confirmUninstall) {
            Button("Move to Trash and Quit", role: .destructive) { Uninstall.run() }
        } message: {
            Text("Removes your settings, saved data and the widgets, moves the app to the Trash and quits. Everything is recoverable from the Trash.")
        }
    }

    private func note(_ text: String) -> some View { SettingsNote(text: text, palette: pal) }

    private var general: some View {
        Card(title: "General", symbol: "gearshape", palette: pal) {
            BunnyToggle(isOn: $autoUpdate, title: "Update apps automatically", subtitle: "Checks once a day and installs new versions of your apps in the background. They take effect the next time Bunnsuite opens.")
                .onChange(of: autoUpdate) { AppStore.shared.scheduleAutoUpdates() }
            BunnyToggle(isOn: $coreAuto, title: "Keep Bunnsuite up to date", subtitle: "Checks once a day for a new Bunnsuite and asks before installing it.")
                .onChange(of: coreAuto) { CoreUpdater.shared.automatic = coreAuto }
            Button("Check for updates now") { CoreUpdater.shared.check() }.buttonStyle(BunnyButtonStyle())
            note("Removes Bunnsuite, its widgets and its data. Everything goes to the Trash.")
            Button("Uninstall Bunnsuite…") { confirmUninstall = true }.buttonStyle(BunnyButtonStyle(destructive: true))
        }
    }
}
