import SwiftUI
import AppKit
import BunnSDK

/// One page with a section per app, plus General. Opened from the pinned rail item and by ⌘,.
struct SettingsPage: View {
    private let pal = Palette.make(.night, .clear)
    @State private var registry = ModuleRegistry.shared
    @AppStorage(AppStore.autoKey, store: Bunn.shared) private var autoUpdate = true
    @State private var coreAuto = CoreUpdater.shared.automatic
    @State private var sync = SyncEngine.shared
    @State private var email = ""
    @State private var password = ""
    @State private var confirmDelete = false
    @State private var confirmUninstall = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Bunnsuite Settings").font(.serif(26, .semibold))
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 330), spacing: 14, alignment: .top)], spacing: 14) {
                    ForEach(registry.modules, id: \.id) { m in m.settingsCard(pal) }
                    account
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

    private var account: some View {
        Card(title: "Account", symbol: "person.crop.circle", palette: pal) {
            if let s = sync.session {
                note("Signed in as \(s.email.isEmpty ? "your account" : s.email). Your settings and saved data sync between your Macs; Bunnshare pairings, widgets and caches never leave this Mac.")
                BunnyToggle(isOn: Binding(get: { sync.enabled }, set: { sync.enabled = $0 }), title: "Sync this Mac")
                HStack {
                    Button("Sync now") { Task { await sync.syncNow() } }.buttonStyle(BunnyButtonStyle()).disabled(!sync.enabled || sync.busy)
                    Button("Sign out") { Task { await sync.signOut() } }.buttonStyle(BunnyButtonStyle())
                }
                Button("Delete account and synced data…") { confirmDelete = true }.buttonStyle(BunnyButtonStyle(destructive: true))
            } else {
                note("Sign in to keep your places, timers, stops and settings in step on all your Macs. Optional; Bunnsuite works the same without it.")
                TextField("Email", text: $email).textFieldStyle(.roundedBorder).textContentType(.username)
                SecureField("Password", text: $password).textFieldStyle(.roundedBorder).textContentType(.password)
                HStack {
                    Button("Sign in") { Task { await sync.signIn(email: email, password: password) } }.buttonStyle(BunnyButtonStyle(prominent: true))
                    Button("Create account") { Task { await sync.signUp(email: email, password: password) } }.buttonStyle(BunnyButtonStyle())
                }.disabled(email.isEmpty || password.count < 6 || sync.busy)
                Button("Continue with Google") { sync.startGoogle() }.buttonStyle(BunnyButtonStyle())
            }
            if !sync.status.isEmpty { note(sync.status) }
            Link("Privacy policy", destination: URL(string: "https://gbvl1.github.io/bunnsuite/privacy.html")!).font(.caption)
        }
        .confirmationDialog("Delete your account?", isPresented: $confirmDelete) {
            Button("Delete account and synced data", role: .destructive) { Task { await sync.deleteAccount() } }
        } message: {
            Text("Removes your account and everything synced to it from the server. The data on your Macs stays. This cannot be undone.")
        }
    }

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
