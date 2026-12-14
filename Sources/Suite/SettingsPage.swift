import SwiftUI
import AppKit

/// One page with a section per app, plus General. Opened from the pinned rail item and by ⌘,.
struct SettingsPage: View {
    private let pal = Palette.make(.night, .clear)
    @AppStorage(Units.tempKey) private var tempUnit = Units.defaultTemp
    @AppStorage(Units.windKey) private var windUnit = Units.defaultWind
    @AppStorage(Nudge.key) private var rainNudges = false
    @AppStorage(Nudge.briefingKey) private var briefing = false
    @AppStorage(Nudge.briefingTimeKey) private var briefingMinutes = 420
    @AppStorage("clockZones") private var clockZones = ""
    @AppStorage("clockLabelMark") private var clockMark = false
    @AppStorage("labelSymbol") private var labelSymbol = false
    @AppStorage("menuFirst") private var menuFirst = "weather"
    @AppStorage("widgetPlace") private var widgetPlace = ""
    @AppStorage(Outfit.comfortKey) private var comfort = 0.0
    @AppStorage(Nudge.eveningKey) private var evening = false
    @AppStorage(Nudge.eveningTimeKey) private var eveningMinutes = 1200
    @Environment(PlacesStore.self) private var places
    @State private var registry = ModuleRegistry.shared
    @AppStorage(PlannerSettings.sourceKey) private var plannerSource = "apple"
    @State private var googleBusy = false
    @AppStorage(PlannerSettings.peekKey) private var plannerPeek = true
    @AppStorage(PlannerSettings.remindersKey) private var plannerReminders = false
    @AppStorage(PlannerSettings.leaveKey) private var plannerLeave = false
    @AppStorage(PlannerSettings.leadKey) private var plannerLead = 20
    @State private var confirmUninstall = false

    private var eveningTime: Binding<Date> {
        Binding(get: { Calendar.current.date(bySettingHour: eveningMinutes / 60, minute: eveningMinutes % 60, second: 0, of: .now) ?? .now },
                set: { let c = Calendar.current.dateComponents([.hour, .minute], from: $0); eveningMinutes = (c.hour ?? 20) * 60 + (c.minute ?? 0) })
    }

    private var briefingTime: Binding<Date> {
        Binding(get: { Calendar.current.date(bySettingHour: briefingMinutes / 60, minute: briefingMinutes % 60, second: 0, of: .now) ?? .now },
                set: { let c = Calendar.current.dateComponents([.hour, .minute], from: $0); briefingMinutes = (c.hour ?? 7) * 60 + (c.minute ?? 0) })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Bunnsuite Settings").font(.serif(26, .semibold))
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 330), spacing: 14, alignment: .top)], spacing: 14) {
                    weather; planner; clock
                    ForEach(registry.modules, id: \.id) { m in m.settingsCard(pal) }
                    general
                }
                CoverageAtlas(palette: pal).padding(.top, 14)
            }
            .scrollIndicators(.never)
        }
        .animation(.spring(duration: 0.32, bounce: 0.2), value: briefing)
        .animation(.spring(duration: 0.32, bounce: 0.2), value: evening)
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

    private func row<C: View>(_ title: String, @ViewBuilder _ control: () -> C) -> some View { SettingsRow(title: title, control: control) }

    private var weather: some View {
        Card(title: SuiteApp.weather.title, symbol: SuiteApp.weather.symbol, palette: pal) {
            row("Temperature") { BunnyChips(options: [("c", "°C"), ("f", "°F")], selection: $tempUnit) }
            row("Wind") { BunnyChips(options: [("ms", "m/s"), ("kmh", "km/h"), ("mph", "mph")], selection: $windUnit) }
            row("Menu bar icon") { BunnyChips(options: [("bunny", "Bunny"), ("symbol", "Weather")], selection: Binding(get: { labelSymbol ? "symbol" : "bunny" }, set: { labelSymbol = $0 == "symbol" })) }
            row("Pop-up starts with") {
                Picker("", selection: $menuFirst) { ForEach(Suite.available, id: \.self) { Text(Suite.title($0)).tag($0) } }.labelsHidden().fixedSize()
            }
            row("Widget shows") {
                Picker("", selection: $widgetPlace) {
                    Text("Selected place").tag("")
                    if places.here != nil { Text("Where I am").tag("here") }
                    ForEach(places.places.filter { $0.isCurrent != true }) { Text($0.name).tag($0.id) }
                }.labelsHidden().fixedSize()
                .onChange(of: widgetPlace) { places.writeWidget() }
            }
            row("Runs \(comfort < 0 ? "cold" : comfort > 0 ? "warm" : "average") (\(String(format: "%+.1f", comfort))°)") {
                Slider(value: $comfort, in: -5...5, step: 0.5).frame(width: 130)
                Button("Reset") { comfort = 0 }.disabled(comfort == 0)
            }
            BunnyToggle(isOn: $rainNudges, title: "Rain and weather alerts")
                .onChange(of: rainNudges) { _, on in if on { Nudge.askPermission() } }
            BunnyToggle(isOn: $briefing, title: "Morning briefing", subtitle: "Sent for the selected place, even if Bunnsuite is closed.")
                .onChange(of: briefing) { _, on in if on { Nudge.askPermission() }; Nudge.reschedule() }
            BunnyToggle(isOn: $evening, title: "Tomorrow tonight", subtitle: "An evening note: warmer or colder, and what to wear.")
                .onChange(of: evening) { _, on in if on { Nudge.askPermission() }; Nudge.reschedule() }
            if evening {
                row("Evening time") { DatePicker("", selection: eveningTime, displayedComponents: .hourAndMinute).labelsHidden() }
                    .onChange(of: eveningMinutes) { Nudge.reschedule() }
            }
            if briefing {
                row("Briefing time") { DatePicker("", selection: briefingTime, displayedComponents: .hourAndMinute).labelsHidden() }
                    .onChange(of: briefingMinutes) { Nudge.reschedule() }
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    private var planner: some View {
        let store = CalendarStore.shared
        return Card(title: SuiteApp.planner.title, symbol: SuiteApp.planner.symbol, palette: pal) {
            note("Apple Calendar is the default, and shows Google calendars added under Internet Accounts in macOS Calendar. One source is read at a time.")
            if GoogleCalendar.available {
                row("Source") {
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
                if googleBusy { note("Finish signing in in your browser…") }
                if plannerSource == "google", GoogleCalendar.shared.signedIn {
                    HStack {
                        note("Signed in as \(GoogleCalendar.shared.email ?? "your Google account").")
                        Button("Sign out") { GoogleCalendar.shared.signOut(); plannerSource = "apple"; store.setSource("apple") }.buttonStyle(BunnyButtonStyle())
                    }
                }
                if let e = store.googleError { note("Google: \(e)") }
            }
            Button("Open Calendar privacy settings") {
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")!)
            }.buttonStyle(BunnyButtonStyle())
            BunnyToggle(isOn: $plannerPeek, title: "Next event in the menu bar panel", subtitle: "A quiet line, and a card with the countdown when an event is under two hours away.")
            BunnyToggle(isOn: $plannerLeave, title: "Time-to-leave alerts", subtitle: "For events with a place. Sent even if Bunnsuite is closed.")
                .onChange(of: plannerLeave) { _, on in if on { PlannerAlerts.askPermission() }; store.reload() }
            if plannerLeave {
                row("Alert before the start") {
                    Picker("", selection: $plannerLead) { ForEach([10, 20, 30, 45, 60], id: \.self) { Text("\($0) min").tag($0) } }.labelsHidden().fixedSize()
                }
                .onChange(of: plannerLead) { store.reload() }
            }
            BunnyToggle(isOn: $plannerReminders, title: "Reminders due today", subtitle: "From Apple Reminders, shown under the day. Asks for Reminders access.")
                .onChange(of: plannerReminders) { _, on in
                    Task { if on, !(await store.requestReminders()) { plannerReminders = false } else { store.loadReminders() } }
                }
            if !store.calendars.isEmpty {
                note("Calendars shown")
                ForEach(store.calendars, id: \.id) { c in
                    BunnyToggle(isOn: Binding(get: { !PlannerSettings.hidden.contains(c.id) },
                                              set: { on in var h = PlannerSettings.hidden; if on { h.remove(c.id) } else { h.insert(c.id) }; PlannerSettings.hidden = h; store.reload() }),
                                title: c.title)
                }
            }
        }
    }

    private var clock: some View {
        Card(title: SuiteApp.clock.title, symbol: SuiteApp.clock.symbol, palette: pal) {
            note("A timer, focus round or alarm within the hour gets a row in the menu bar panel and the Bunnclock widget.")
            BunnyToggle(isOn: $clockMark, title: "Timer in the menu bar", subtitle: "Shows the minutes left next to the temperature while a timer or focus round runs.")
                .onChange(of: clockMark) { ClockStore.shared.refreshLabel() }
            note(clockZones.isEmpty ? "No extra time zones." : "Extra time zones are shown under the clock.")
            Button("Remove extra time zones") { clockZones = "" }.buttonStyle(BunnyButtonStyle()).disabled(clockZones.isEmpty)
        }
    }

    private var general: some View {
        Card(title: "General", symbol: "gearshape", palette: pal) {
            note("Removes Bunnsuite, its widgets and its data. Everything goes to the Trash.")
            Button("Uninstall Bunnsuite…") { confirmUninstall = true }.buttonStyle(BunnyButtonStyle(destructive: true))
        }
    }
}

/// Small pieces shared with the settings cards of downloaded apps.
struct SettingsNote: View {
    var text: String
    var palette: Palette
    var body: some View { Text(text).font(.callout).foregroundStyle(palette.inkSoft).fixedSize(horizontal: false, vertical: true) }
}

struct SettingsRow<C: View>: View {
    var title: String
    var control: C
    init(title: String, @ViewBuilder control: () -> C) { self.title = title; self.control = control() }
    var body: some View { HStack { Text(title); Spacer(minLength: 12); control } }
}
