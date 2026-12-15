import SwiftUI
import AppKit
import BunnSDK

/// Settings: a sidebar (General, Account, your apps, apps you could get) and one pane at a time.
/// Opened from the pinned rail item and by ⌘,. App-specific settings come from each app's `settingsCard`.
struct SettingsPage: View {
    private let pal = Palette.make(.night, .clear)
    private static let navy = [Color(hex: 0x3C5A9A), Color(hex: 0x1F2D52)]
    @State private var registry = ModuleRegistry.shared
    @State private var store = AppStore.shared
    @State private var sync = SyncEngine.shared
    @AppStorage(AppStore.autoKey, store: Bunn.shared) private var autoUpdate = true
    @State private var coreAuto = CoreUpdater.shared.automatic
    @State private var pane = SettingsPage.preview ?? SettingsPage.requested() ?? "general"
    @State private var partner = PartnerModel.shared
    @State private var confirmChangePartner = false
    @State private var copied = false
    @State private var email = ""
    @State private var password = ""
    @State private var confirmDelete = false
    @State private var confirmUninstall = false
    @Namespace private var ns
    @Environment(\.accessibilityReduceMotion) private var reduce

    /// BUNN_SETTINGS=account|<app id> opens that pane in preview snapshots.
    private static let preview = ProcessInfo.processInfo.environment["BUNN_SETTINGS"]

    /// `bunnsuite://settings/partner` asks for a pane; the key carries it to a Settings page that is about to open.
    static let paneKey = "settingsPane", paneNote = Notification.Name("app.bunnsuite.settingsPane")
    private static func requested() -> String? {
        defer { Bunn.shared.removeObject(forKey: paneKey) }
        return Bunn.shared.string(forKey: paneKey)
    }

    private var spring: Animation? { bunnySpring(reduce) }
    private var more: [CatalogApp] { store.apps.filter { !registry.isInstalled($0.id) } }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Rectangle().fill(pal.ink.opacity(0.1)).frame(width: 0.5).frame(maxHeight: .infinity)
            ScrollView {
                content
                    .frame(maxWidth: 580, alignment: .leading)
                    .padding(.horizontal, 28).padding(.top, 34).padding(.bottom, 24)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .id(pane)
                    .transition(.opacity.combined(with: .offset(y: reduce ? 0 : 8)))
            }
            .scrollIndicators(.never)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(LinearGradient(colors: [pal.top, pal.bottom], startPoint: .top, endPoint: .bottom))
        .foregroundStyle(pal.ink)
        .environment(\.bunnyInk, pal.ink)
        .task { store.refreshIfStale() }
        .onReceive(NotificationCenter.default.publisher(for: Self.paneNote)) { if let p = $0.object as? String, valid(p) { select(p) } }
        .confirmationDialog("Change partner?", isPresented: $confirmChangePartner) {
            Button("Disconnect from \(partner.partnerName ?? "your partner")", role: .destructive) { partner.disconnect() }
        } message: {
            Text("Bunnshare, Bunnbasket, Bunnplanner and Bunnclock stop sharing with them, on every Mac signed in to your account. You can pair with someone new right after.")
        }
        .onChange(of: registry.installed) { if !valid(pane) { pane = "general" } }
        .confirmationDialog("Uninstall Bunnsuite?", isPresented: $confirmUninstall) {
            Button("Move to Trash and Quit", role: .destructive) { Uninstall.run() }
        } message: {
            Text("Removes your settings, saved data and the widgets, moves the app to the Trash and quits. Everything is recoverable from the Trash.")
        }
        .confirmationDialog("Delete your account?", isPresented: $confirmDelete) {
            Button("Delete account and synced data", role: .destructive) { Task { await sync.deleteAccount() } }
        } message: {
            Text("Removes your account and everything synced to it from the server. The data on your Macs stays. This cannot be undone.")
        }
    }

    private func valid(_ id: String) -> Bool { ["general", "account", "partner"].contains(id) || registry.isInstalled(id) || more.contains { $0.id == id } }
    private func select(_ id: String) { withAnimation(spring) { pane = id } }

    // MARK: Sidebar

    private var sidebar: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                Text("Settings").font(.serif(22, .semibold)).padding(.horizontal, 10).padding(.bottom, 10)
                row("general", "General") { Image(systemName: "gearshape.fill").font(.system(size: 13)).frame(width: 24, height: 24) }
                row("account", "Account", mark: sync.session != nil ? "checkmark.circle.fill" : nil) { Image(systemName: "person.crop.circle.fill").font(.system(size: 14)).frame(width: 24, height: 24) }
                row("partner", "Partner", mark: partner.code != nil ? "heart.fill" : nil) { Image(systemName: "person.2.fill").font(.system(size: 13)).frame(width: 24, height: 24) }
                header("Your apps")
                ForEach(registry.modules, id: \.id) { m in
                    row(m.id, m.title) { BunnyLogo(m.mascot, colors: Self.navy, size: 24) }
                }
                if !more.isEmpty {
                    header("More apps")
                    ForEach(more) { a in row(a.id, a.title, mark: "arrow.down.circle") { BunnyLogo(a.mascot, colors: Self.tint(a), size: 24) } }
                }
            }
            .padding(.horizontal, 10).padding(.top, 34).padding(.bottom, 16)
        }
        .scrollIndicators(.never)
        .frame(width: 216)
    }

    private func header(_ t: String) -> some View {
        Text(t.uppercased()).font(.system(size: 11, weight: .bold, design: .rounded)).tracking(1.2)
            .foregroundStyle(pal.inkSoft).padding(.horizontal, 10).padding(.top, 14).padding(.bottom, 4)
    }

    private func row<L: View>(_ id: String, _ title: String, mark: String? = nil, @ViewBuilder _ lead: () -> L) -> some View {
        let on = pane == id
        return Button { select(id) } label: {
            HStack(spacing: 9) {
                lead()
                Text(title).font(.system(size: 14, weight: on ? .semibold : .medium, design: .rounded)).lineLimit(1)
                Spacer(minLength: 2)
                if let mark { Image(systemName: mark).font(.system(size: 12)).foregroundStyle(on ? Palette.navy : Palette.gold) }
            }
            .padding(.horizontal, 10).padding(.vertical, 6)
            .foregroundStyle(on ? Palette.navy : pal.ink)
            .background {
                if on { RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Palette.gold).matchedGeometryEffect(id: "sel", in: ns) }
            }
            .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        }
        .buttonStyle(PressStyle(scale: 0.97))
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }

    private static func tint(_ a: CatalogApp) -> [Color] {
        guard let t = a.tint, t.count == 2, let x = UInt32(t[0], radix: 16), let y = UInt32(t[1], radix: 16) else { return navy }
        return [Color(hex: x), Color(hex: y)]
    }

    // MARK: Panes

    @ViewBuilder private var content: some View {
        switch pane {
        case "general": general
        case "account": account
        case "partner": partnerPane
        default:
            if let m = registry.module(pane) { appPane(m) }
            else if let a = more.first(where: { $0.id == pane }) { notInstalled(a) }
            else { general }
        }
    }

    private func head<T: View>(_ title: String, _ sub: String, @ViewBuilder lead: () -> T, @ViewBuilder trailing: () -> some View = { EmptyView() }) -> some View {
        HStack(spacing: 14) {
            lead()
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.serif(26, .semibold))
                Text(sub).font(.callout).foregroundStyle(pal.inkSoft).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            trailing()
        }
        .padding(.bottom, 4)
    }

    private func symbolHead(_ symbol: String) -> some View {
        Image(systemName: symbol).font(.system(size: 22)).foregroundStyle(Palette.navy)
            .frame(width: 52, height: 52).background(Circle().fill(Palette.gold))
    }

    private func note(_ text: String) -> some View { SettingsNote(text: text, palette: pal) }

    private var general: some View {
        VStack(alignment: .leading, spacing: 14) {
            head("General", "Updates and housekeeping for the whole suite.") { symbolHead("gearshape.fill") }
            Card(title: "Updates", symbol: "arrow.triangle.2.circlepath", palette: pal) {
                BunnyToggle(isOn: $autoUpdate, title: "Update apps automatically", subtitle: "Checks once a day and installs new versions of your apps in the background. They take effect the next time Bunnsuite opens.")
                    .onChange(of: autoUpdate) { AppStore.shared.scheduleAutoUpdates() }
                BunnyToggle(isOn: $coreAuto, title: "Keep Bunnsuite up to date", subtitle: "Checks once a day for a new Bunnsuite and asks before installing it.")
                    .onChange(of: coreAuto) { CoreUpdater.shared.automatic = coreAuto }
                Button("Check for updates now") { CoreUpdater.shared.check() }.buttonStyle(BunnyButtonStyle(prominent: true))
            }
            Card(title: "About", symbol: "info.circle", palette: pal) {
                let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev build"
                SettingsRow(title: "Bunnsuite") { Text("\(v) · SDK \(Bunn.sdkVersion)").foregroundStyle(pal.inkSoft) }
                Link(destination: URL(string: "https://gbvl1.github.io/bunnsuite/privacy.html")!) { Label("Privacy policy", systemImage: "hand.raised") }
                    .buttonStyle(BunnyButtonStyle())
            }
            Card(title: "Uninstall", symbol: "trash", palette: pal) {
                note("Removes Bunnsuite, its widgets and its data. Everything goes to the Trash.")
                Button("Uninstall Bunnsuite…") { confirmUninstall = true }.buttonStyle(BunnyButtonStyle(destructive: true))
            }
        }
    }

    private var account: some View {
        VStack(alignment: .leading, spacing: 14) {
            head("Account", "Optional. Bunnsuite works the same without it.") { symbolHead("person.crop.circle.fill") }
            Card(title: sync.session == nil ? "Sign in" : "Sync", symbol: "icloud", palette: pal) {
                if let s = sync.session {
                    note("Signed in as \(s.email.isEmpty ? "your account" : s.email). Your settings and saved data sync between your Macs; Your partner pairing syncs too (the server holds the code); widgets and caches stay on this Mac.")
                    BunnyToggle(isOn: Binding(get: { sync.enabled }, set: { sync.enabled = $0 }), title: "Sync this Mac")
                    HStack {
                        Button("Sync now") { Task { await sync.syncNow() } }.buttonStyle(BunnyButtonStyle(prominent: true)).disabled(!sync.enabled || sync.busy)
                        Button("Sign out") { Task { await sync.signOut() } }.buttonStyle(BunnyButtonStyle())
                    }
                } else {
                    note("Keep your places, timers, stops and settings in step on all your Macs.")
                    BunnyField(placeholder: "Email", text: $email)
                    BunnySecureField(placeholder: "Password (6 or more)", text: $password) { signIn() }
                    HStack {
                        Button("Sign in") { signIn() }.buttonStyle(BunnyButtonStyle(prominent: true))
                        Button("Create account") { Task { await sync.signUp(email: email, password: password) } }.buttonStyle(BunnyButtonStyle())
                    }.disabled(email.isEmpty || password.count < 6 || sync.busy)
                    Button("Continue with Google") { sync.startGoogle() }.buttonStyle(BunnyButtonStyle())
                }
                if !sync.status.isEmpty { note(sync.status).transition(.opacity) }
            }
            .animation(spring, value: sync.status)
            if sync.session != nil {
                Card(title: "Danger zone", symbol: "exclamationmark.triangle", palette: pal) {
                    note("Removes your account and everything synced to it from the server. The data on your Macs stays.")
                    Button("Delete account and synced data…") { confirmDelete = true }.buttonStyle(BunnyButtonStyle(destructive: true))
                }
            }
            Link(destination: URL(string: "https://gbvl1.github.io/bunnsuite/privacy.html")!) { Label("Privacy policy", systemImage: "hand.raised") }
                .buttonStyle(BunnyButtonStyle())
        }
    }


    // MARK: Partner

    private var partnerPane: some View {
        VStack(alignment: .leading, spacing: 14) {
            head("Partner", "The one you share photos, lists and plans with.") { symbolHead("person.2.fill") }
            if let code = partner.code { paired(code) } else { pairForm }
            Card(title: "Shared in", symbol: "square.grid.2x2", palette: pal) {
                ForEach([("pictureSwap", "Bunnshare", "A private photo a day."), ("basket", "Bunnbasket", "Your shared list."),
                         ("planner", "Bunnplanner", "Events you send each other."), ("clock", "Bunnclock", "Their time of day.")], id: \.0) { id, title, what in
                    SettingsRow(title: title) {
                        if registry.isInstalled(id) { Text(what).foregroundStyle(pal.inkSoft) } else { Text("Not installed").foregroundStyle(pal.inkSoft.opacity(0.6)) }
                    }
                }
                note(sync.session != nil && sync.enabled
                     ? "Follows your account: every Mac you sign in on has this partner."
                     : "Sign in under Account and this partner follows you to your other Macs.")
            }
        }
    }

    private func paired(_ code: String) -> some View {
        Card(title: partner.partnerName.map { "You & \($0)" } ?? "You & your partner", symbol: "heart.fill", palette: pal) {
            if partner.justCreated { note("Send this code to your partner so they can connect.") }
            HStack(spacing: 10) {
                Text(Pairing.display(code)).font(.system(size: 15, weight: .semibold, design: .monospaced)).textSelection(.enabled)
                    .padding(.horizontal, 12).padding(.vertical, 7).background(Capsule().fill(pal.ink.opacity(0.08)))
                Button {
                    NSPasteboard.general.clearContents(); NSPasteboard.general.setString(Pairing.display(code), forType: .string)
                    withAnimation(spring) { copied = true }
                    Task { try? await Task.sleep(for: .seconds(2)); withAnimation(spring) { copied = false } }
                } label: { Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc").contentTransition(.opacity) }
                    .buttonStyle(BunnyButtonStyle())
            }
            BunnyField(placeholder: "Your name (they will see it)", text: $partner.name).accessibilityLabel("Your name, shown to your partner")
            Button("Change partner…") { confirmChangePartner = true }.buttonStyle(BunnyButtonStyle(destructive: true))
        }
    }

    private var pairForm: some View {
        Card(title: "Connect with your partner", symbol: "link", palette: pal) {
            BunnyField(placeholder: "Your name (they will see it)", text: $partner.name)
            Button("Create a code") { Task { await partner.create() } }.buttonStyle(BunnyButtonStyle(prominent: true)).disabled(partner.busy)
            note("Then send the code to your partner. Or, if they sent you one:")
            BunnyField(placeholder: "Enter their code", text: $partner.typed, mono: true, onSubmit: { Task { await partner.join() } })
            HStack {
                Button("Connect") { Task { await partner.join() } }.buttonStyle(BunnyButtonStyle())
                    .disabled(partner.busy || partner.typed.trimmingCharacters(in: .whitespaces).isEmpty)
                if partner.busy { ProgressView().controlSize(.small) }
            }
            if let e = partner.error { Text(e).font(.caption).foregroundStyle(Color(hex: 0xFF9C94)) }
        }
        .animation(spring, value: partner.error)
    }

    private func signIn() { Task { await sync.signIn(email: email, password: password) } }

    private func openButton(_ id: String, _ title: String) -> some View {
        Button { NSWorkspace.shared.open(URL(string: "bunnsuite://\(id)")!) } label: { Label("Open", systemImage: "arrow.up.forward") }
            .buttonStyle(BunnyButtonStyle()).accessibilityLabel("Open \(title)")
    }

    private func appPane(_ m: any SuiteModule) -> some View {
        let sub = store.all.first { $0.id == m.id }?.subtitle ?? "Settings for \(m.title)."
        return VStack(alignment: .leading, spacing: 14) {
            head(m.title, sub) { BunnyLogo(m.mascot, colors: store.all.first { $0.id == m.id }.map(Self.tint) ?? Self.navy, size: 52) } trailing: { openButton(m.id, m.title) }
            if let card = m.settingsCard(pal) { card } else {
                Card(title: m.title, symbol: m.symbol, palette: pal) { note("Nothing to set up here. Everything for \(m.title) is in the app itself.") }
            }
            if let f = m.settingsFooter(pal) { f }
        }
    }

    private func notInstalled(_ a: CatalogApp) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            head(a.title, a.subtitle) { BunnyLogo(a.mascot, colors: Self.tint(a), size: 52) }
            Card(title: "Not installed", symbol: "arrow.down.circle", palette: pal) {
                note(a.about)
                note("Once it is installed, its settings appear here.")
                Button { NSWorkspace.shared.open(URL(string: "bunnsuite://\(a.id)")!) } label: { Label("Get \(a.title)", systemImage: "arrow.down.circle.fill") }
                    .buttonStyle(BunnyButtonStyle(prominent: true))
            }
        }
    }
}
