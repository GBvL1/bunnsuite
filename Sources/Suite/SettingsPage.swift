import SwiftUI
import AppKit
import BunnSDK

/// One page with a section per app, plus General. Opened from the pinned rail item and by ⌘,.
struct SettingsPage: View {
    private let pal = Palette.make(.night, .clear)
    @AppStorage(Units.tempKey) private var tempUnit = Units.defaultTemp
    @AppStorage(Units.windKey) private var windUnit = Units.defaultWind
    @AppStorage(Nudge.key) private var rainNudges = false
    @AppStorage(Nudge.briefingKey) private var briefing = false
    @AppStorage(Nudge.briefingTimeKey) private var briefingMinutes = 420
    @AppStorage("labelSymbol") private var labelSymbol = false
    @AppStorage("menuFirst") private var menuFirst = "weather"
    @AppStorage("widgetPlace") private var widgetPlace = ""
    @AppStorage(Outfit.comfortKey) private var comfort = 0.0
    @AppStorage(Nudge.eveningKey) private var evening = false
    @AppStorage(Nudge.eveningTimeKey) private var eveningMinutes = 1200
    @Environment(PlacesStore.self) private var places
    @State private var registry = ModuleRegistry.shared
    @AppStorage(AppStore.autoKey) private var autoUpdate = true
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
                    weather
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

    private var general: some View {
        Card(title: "General", symbol: "gearshape", palette: pal) {
            BunnyToggle(isOn: $autoUpdate, title: "Update apps automatically", subtitle: "Checks once a day and installs new versions of your apps in the background. They take effect the next time Bunnsuite opens.")
                .onChange(of: autoUpdate) { AppStore.shared.scheduleAutoUpdates() }
            note("Removes Bunnsuite, its widgets and its data. Everything goes to the Trash.")
            Button("Uninstall Bunnsuite…") { confirmUninstall = true }.buttonStyle(BunnyButtonStyle(destructive: true))
        }
    }
}
