import SwiftUI
import BunnSDK

private let pal = Palette.make(.dusk, .clear)

/// One line that says what is going on, shared by the page and the menu row.
@MainActor private func status(_ c: AwakeController) -> String {
    guard let u = c.until else { return "Your Mac sleeps as usual" }
    if let app = c.appName { return "Awake until \(app) quits" }
    if u == .distantFuture { return "Awake until you stop it" }
    return "Awake until \(u.formatted(date: .omitted, time: .shortened))"
}

struct AwakeRoot: View {
    @AppStorage(AwakeData.Key.minutes, store: AwakeData.store) private var minutes = 60
    @AppStorage(AwakeData.Key.screen, store: AwakeData.store) private var screen = false
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var apps: [NSRunningApplication] = []
    private var c: AwakeController { AwakeController.shared }

    var body: some View {
        BunnyPage(palette: pal) {
            BunnyHeader("Bunnawake", mascot: AwakeModule.logo, palette: pal) {
                Button { withAnimation(bunnySpring(reduce)) { c.isOn ? c.stop() : c.start(minutes: minutes) } } label: {
                    Label(c.isOn ? "Let it sleep" : "Stay awake", systemImage: c.isOn ? "moon.zzz.fill" : "cup.and.saucer.fill")
                        .contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(BunnyButtonStyle(prominent: true))
            }
        } content: {
            BunnyHero(palette: pal) {
                BunnyView(breed: .brown, pose: c.isOn ? .sit : .sleep, wear: c.isOn ? [.cocoa] : [.nightcap])
                    .bunnyHop(c.isOn)
            } text: {
                Text(c.isOn ? "Wide awake" : "Sleeping").font(.serif(13)).foregroundStyle(pal.inkSoft).contentTransition(.opacity)
                Text(status(c)).font(.serif(26, .semibold)).contentTransition(.opacity).fixedSize(horizontal: false, vertical: true)
                Text(c.isOn ? "Your Mac will not sleep until then." : "Pick how long, then press Stay awake.")
                    .font(.system(size: 12, design: .rounded)).foregroundStyle(pal.inkSoft).contentTransition(.opacity)
            }
            BunnyPair {
                Card(title: "How long", symbol: "clock", palette: pal) {
                    BunnyChips(options: AwakeData.choices, selection: Binding(get: { minutes }, set: { m in
                        minutes = m
                        if c.isOn { c.start(minutes: m) }   // picking a length while on restarts with it
                    }))
                    BunnyToggle(isOn: Binding(get: { screen }, set: { screen = $0; c.screenChanged() }),
                                title: "Keep the screen on too", subtitle: "Otherwise only the Mac stays awake; the screen may dim.")
                }
            } _: {
                Card(title: "Until an app quits", symbol: "app.badge.checkmark", palette: pal) {
                    Text("Good for a long download, an export or a backup.")
                        .font(.system(size: 12, design: .rounded)).foregroundStyle(pal.inkSoft)
                    Menu {
                        ForEach(apps, id: \.processIdentifier) { app in
                            Button(app.localizedName ?? app.bundleIdentifier ?? "App") { c.start(untilQuit: app) }
                        }
                    } label: {
                        Label(c.appName ?? "Choose an app", systemImage: "chevron.up.chevron.down")
                    }
                    .menuStyle(.button).menuIndicator(.hidden).buttonStyle(BunnyButtonStyle())
                    .fixedSize()
                }
            }
        }
        .animation(bunnySpring(reduce), value: c.isOn)
        .onAppear { apps = Self.regularApps() }
    }

    /// Apps in the Dock, without Bunnsuite itself.
    static func regularApps() -> [NSRunningApplication] {
        NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0 != .current && $0.bundleIdentifier != nil }
            .sorted { ($0.localizedName ?? "") < ($1.localizedName ?? "") }
    }
}

/// The row in the suite's menu bar pop-up: open the page, or flip it with the toggle.
struct AwakePeekRow: View {
    var palette: Palette
    @Environment(\.accessibilityReduceMotion) private var reduce
    private var c: AwakeController { AwakeController.shared }

    var body: some View {
        HStack(spacing: 10) {
            Button { NSWorkspace.shared.open(URL(string: "bunnsuite://awake")!) } label: {
                HStack(spacing: 10) {
                    Image(systemName: c.isOn ? "cup.and.saucer.fill" : "moon.zzz.fill").font(.system(size: 13, weight: .bold))
                        .foregroundStyle(c.isOn ? Palette.navy : palette.ink.opacity(0.7))
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(c.isOn ? Palette.gold : palette.ink.opacity(0.11)))
                        .contentTransition(.symbolEffect(.replace))
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Bunnawake").font(.serif(15, .medium))
                        Text(status(c)).font(.system(size: 11, weight: .medium, design: .rounded)).foregroundStyle(palette.inkSoft).lineLimit(1)
                    }
                    Spacer(minLength: 4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle(scale: 0.98))
            .accessibilityLabel("Open Bunnawake")
            BunnyToggle(isOn: Binding(get: { c.isOn }, set: { _ in c.toggle() })).accessibilityLabel("Keep the Mac awake")
        }
        .animation(bunnySpring(reduce), value: c.isOn)
    }
}

/// A small cup next to the menu bar label while the Mac is kept awake, so it is never left on by accident.
struct AwakeMark: View {
    var body: some View {
        if AwakeController.shared.isOn {
            Image(systemName: "cup.and.saucer.fill").accessibilityLabel("Bunnawake is keeping your Mac awake")
        }
    }
}
