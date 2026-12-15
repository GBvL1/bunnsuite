import SwiftUI
import BunnSDK

/// Bunnplanner as a standard app: preinstalled, never removed, updated on its own from the store.
@MainActor final class PlannerModule: SuiteModule {
    let id = "planner", title = "Bunnplanner", symbol = "calendar"
    static let logo = Mascot(breed: "dutch", wear: ["calendar"])
    var mascot: Mascot? { Self.logo }
    init() { Bunn.calendar = CalendarStore.shared }
    func root() -> AnyView { AnyView(PlannerRoot()) }
    func peekRow(_ palette: Palette) -> AnyView? { AnyView(PlannerPeekRow(palette: palette)) }
    func labelMark() -> AnyView? { nil }
    func settingsCard(_ palette: Palette) -> AnyView? { AnyView(PlannerSettingsCard(pal: palette)) }
    func launch() async { CalendarStore.shared.startIfAuthorized() }   // keeps the widget feed fresh, never prompts
    func menuOpened() { CalendarStore.shared.refreshIfStale() }
    var localKeys: Set<String> { PlannerData.local }
    func stop() {}
    func handle(url: URL) { CalendarStore.shared.open(url: url) }
    func runTests(_ check: (Bool, String) -> Void) { PlannerTests.run(); GoogleCalendarTests.run() }
}

extension CalendarStore: CalendarService {
    func saveEvent(title: String, start: Date, minutes: Int, notes: String) async -> Bool {
        if !useGoogle, access != .granted { await requestAccess() }
        return await add(title: title, start: start, minutes: minutes, notes: notes)
    }
}

@_cdecl("bunnModule")
public func bunnModule() -> UnsafeMutableRawPointer {
    MainActor.assumeIsolated { Unmanaged.passRetained(PlannerModule() as AnyObject).toOpaque() }
}

/// The Bunnplanner card in Settings.
struct PlannerSettingsCard: View {
    var pal: Palette
    @AppStorage(PlannerSettings.sourceKey, store: PlannerData.store) private var plannerSource = "apple"
    @State private var googleBusy = false
    @AppStorage(PlannerSettings.peekKey, store: PlannerData.store) private var plannerPeek = true
    @AppStorage(PlannerSettings.remindersKey, store: PlannerData.store) private var plannerReminders = false
    @AppStorage(PlannerSettings.leaveKey, store: PlannerData.store) private var plannerLeave = false
    @AppStorage(PlannerSettings.leadKey, store: PlannerData.store) private var plannerLead = 20

    var body: some View {
        let store = CalendarStore.shared
        Card(title: "Bunnplanner", symbol: "calendar", palette: pal) {
            SettingsNote(text: "Apple Calendar is the default, and shows Google calendars added under Internet Accounts in macOS Calendar. One source is read at a time.", palette: pal)
            if GoogleCalendar.available {
                SettingsRow(title: "Source") {
                    BunnyChips(options: [("apple", "Apple Calendar"), ("google", "Google")], selection: $plannerSource)
                        .disabled(googleBusy)
                }
                .onChange(of: plannerSource) { _, new in
                    guard new != (store.useGoogle ? "google" : "apple") else { return }
                    guard new == "google", !GoogleCalendar.shared.signedIn else { store.setSource(new); return }
                    googleBusy = true
                    Task {
                        if await store.connectGoogle() { store.setSource("google") } else { plannerSource = "apple" }
                        googleBusy = false
                    }
                }
                if googleBusy { SettingsNote(text: "Finish signing in in your browser…", palette: pal) }
                if plannerSource == "google", GoogleCalendar.shared.signedIn {
                    HStack {
                        SettingsNote(text: "Signed in as \(GoogleCalendar.shared.email ?? "your Google account").", palette: pal)
                        Button("Sign out") { GoogleCalendar.shared.signOut(); plannerSource = "apple"; store.setSource("apple") }.buttonStyle(BunnyButtonStyle())
                    }
                }
                if let e = store.googleError { SettingsNote(text: "Google: \(e)", palette: pal) }
            }
            Button("Open Calendar privacy settings") {
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")!)
            }.buttonStyle(BunnyButtonStyle())
            BunnyToggle(isOn: $plannerPeek, title: "Next event in the menu bar panel", subtitle: "A quiet line, and a card with the countdown when an event is under two hours away.")
            BunnyToggle(isOn: $plannerLeave, title: "Time-to-leave alerts", subtitle: "For events with a place. Sent even if Bunnsuite is closed.")
                .onChange(of: plannerLeave) { _, on in if on { PlannerAlerts.askPermission() }; store.reload() }
            if plannerLeave {
                SettingsRow(title: "Alert before the start") {
                    Picker("", selection: $plannerLead) { ForEach([10, 20, 30, 45, 60], id: \.self) { Text("\($0) min").tag($0) } }.labelsHidden().fixedSize()
                }
                .onChange(of: plannerLead) { store.reload() }
            }
            BunnyToggle(isOn: $plannerReminders, title: "Reminders due today", subtitle: "From Apple Reminders, shown under the day. Asks for Reminders access.")
                .onChange(of: plannerReminders) { _, on in
                    Task { if on, !(await store.requestReminders()) { plannerReminders = false } else { store.loadReminders() } }
                }
            if !store.calendars.isEmpty {
                SettingsNote(text: "Calendars shown", palette: pal)
                ForEach(store.calendars, id: \.id) { c in
                    BunnyToggle(isOn: Binding(get: { !PlannerSettings.hidden.contains(c.id) },
                                              set: { on in var h = PlannerSettings.hidden; if on { h.remove(c.id) } else { h.insert(c.id) }; PlannerSettings.hidden = h; store.reload() }),
                                title: c.title)
                }
            }
        }
    }
}
