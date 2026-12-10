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
    @State private var confirmUninstall = false

    private var briefingTime: Binding<Date> {
        Binding(get: { Calendar.current.date(bySettingHour: briefingMinutes / 60, minute: briefingMinutes % 60, second: 0, of: .now) ?? .now },
                set: { let c = Calendar.current.dateComponents([.hour, .minute], from: $0); briefingMinutes = (c.hour ?? 7) * 60 + (c.minute ?? 0) })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Bunnsuite Settings").font(.serif(26, .semibold))
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 330), spacing: 14, alignment: .top)], spacing: 14) {
                    weather; planner; clock; travel; share; general
                }
                CoverageAtlas(palette: pal).padding(.top, 14)
            }
            .scrollIndicators(.never)
        }
        .animation(.spring(duration: 0.32, bounce: 0.2), value: briefing)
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

    private func note(_ text: String) -> some View { Text(text).font(.callout).foregroundStyle(pal.inkSoft).fixedSize(horizontal: false, vertical: true) }

    private func row<C: View>(_ title: String, @ViewBuilder _ control: () -> C) -> some View {
        HStack { Text(title); Spacer(minLength: 12); control() }
    }

    private var weather: some View {
        Card(title: SuiteApp.weather.title, symbol: SuiteApp.weather.symbol, palette: pal) {
            row("Temperature") { BunnyChips(options: [("c", "°C"), ("f", "°F")], selection: $tempUnit) }
            row("Wind") { BunnyChips(options: [("ms", "m/s"), ("kmh", "km/h"), ("mph", "mph")], selection: $windUnit) }
            BunnyToggle(isOn: $rainNudges, title: "Rain and weather alerts")
                .onChange(of: rainNudges) { _, on in if on { Nudge.askPermission() } }
            BunnyToggle(isOn: $briefing, title: "Morning briefing", subtitle: "Sent for the selected place, even if Bunnsuite is closed.")
                .onChange(of: briefing) { _, on in if on { Nudge.askPermission() }; Nudge.reschedule() }
            if briefing {
                row("Briefing time") { DatePicker("", selection: briefingTime, displayedComponents: .hourAndMinute).labelsHidden() }
                    .onChange(of: briefingMinutes) { Nudge.reschedule() }
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    private var planner: some View {
        Card(title: SuiteApp.planner.title, symbol: SuiteApp.planner.symbol, palette: pal) {
            note("Shows the calendars in macOS Calendar. Add Google under Internet Accounts.")
            Button("Open Calendar privacy settings") {
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")!)
            }.buttonStyle(BunnyButtonStyle())
        }
    }

    private var clock: some View {
        Card(title: SuiteApp.clock.title, symbol: SuiteApp.clock.symbol, palette: pal) {
            note(clockZones.isEmpty ? "No extra time zones." : "Extra time zones are shown under the clock.")
            Button("Remove extra time zones") { clockZones = "" }.buttonStyle(BunnyButtonStyle()).disabled(clockZones.isEmpty)
        }
    }

    private var travel: some View {
        Card(title: SuiteApp.commute.title, symbol: SuiteApp.commute.symbol, palette: pal) {
            note("Saved stops and trips live in the Stops and Trips tabs. Departures refresh only while the tab is showing.")
        }
    }

    private var share: some View {
        Card(title: SuiteApp.pictureSwap.title, symbol: SuiteApp.pictureSwap.symbol, palette: pal) {
            note(Pairing.code.map { "Connected\(Pairing.partnerName.map { " with \($0)" } ?? "") with code \(Pairing.display($0)). Disconnect from the Bunnshare tab." } ?? "Not connected yet. Pair from the Bunnshare tab.")
        }
    }

    private var general: some View {
        Card(title: "General", symbol: "gearshape", palette: pal) {
            note("Removes Bunnsuite, its widgets and its data. Everything goes to the Trash.")
            Button("Uninstall Bunnsuite…") { confirmUninstall = true }.buttonStyle(BunnyButtonStyle(destructive: true))
        }
    }
}
