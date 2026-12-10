import SwiftUI

struct SettingsView: View {
    var app: SuiteApp = .weather
    @AppStorage("clockZones") private var clockZones = ""
    @AppStorage(Units.tempKey) private var tempUnit = Units.defaultTemp
    @AppStorage(Units.windKey) private var windUnit = Units.defaultWind
    @AppStorage(Nudge.key) private var rainNudges = false
    @AppStorage(Nudge.briefingKey) private var briefing = false
    @AppStorage(Nudge.briefingTimeKey) private var briefingMinutes = 420
    @State private var confirmUninstall = false

    private var briefingTime: Binding<Date> {
        Binding(get: { Calendar.current.date(bySettingHour: briefingMinutes / 60, minute: briefingMinutes % 60, second: 0, of: .now) ?? .now },
                set: { let c = Calendar.current.dateComponents([.hour, .minute], from: $0); briefingMinutes = (c.hour ?? 7) * 60 + (c.minute ?? 0) })
    }

    var body: some View {
        Form {
            if app == .weather { weatherSettings }
            else { appSettings }
            Section {
                Button("Uninstall Bunnsuite…", role: .destructive) { confirmUninstall = true }
            }
        }
        .formStyle(.grouped)
        .frame(width: 360, height: app == .weather ? (briefing ? 340 : 270) : 230)
        .confirmationDialog("Uninstall Bunnsuite?", isPresented: $confirmUninstall) {
            Button("Move to Trash and Quit", role: .destructive) { Uninstall.run() }
        } message: {
            Text("Removes your settings, saved data and the widgets, moves the app to the Trash and quits. Everything is recoverable from the Trash.")
        }
    }

    @ViewBuilder private var appSettings: some View {
        Section(app.title) {
            switch app {
            case .planner:
                Text("Bunnplanner shows the calendars in macOS Calendar. Add Google under Internet Accounts.").font(.caption).foregroundStyle(.secondary)
                Button("Open Calendar privacy settings") {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")!)
                }
            case .clock:
                Button("Remove extra time zones") { clockZones = "" }.disabled(clockZones.isEmpty)
            case .commute:
                Text("Saved stops and trips live in the Stops and Trips tabs. Departures refresh only while the tab is showing.").font(.caption).foregroundStyle(.secondary)
            case .pictureSwap:
                Text(Pairing.code.map { "Connected with code \(Pairing.display($0)). Disconnect from the Bunnshare tab." } ?? "Not connected yet. Pair from the Bunnshare tab.")
                    .font(.caption).foregroundStyle(.secondary)
            case .weather: EmptyView()
            }
        }
    }

    @ViewBuilder private var weatherSettings: some View {
            Picker("Temperature", selection: $tempUnit) {
                Text("Celsius (°C)").tag("c")
                Text("Fahrenheit (°F)").tag("f")
            }
            Picker("Wind speed", selection: $windUnit) {
                Text("m/s").tag("ms")
                Text("km/h").tag("kmh")
                Text("mph").tag("mph")
            }
            Toggle("Rain and weather alerts", isOn: $rainNudges)
                .onChange(of: rainNudges) { _, on in if on { Nudge.askPermission() } }
            Toggle("Morning briefing", isOn: $briefing)
                .onChange(of: briefing) { _, on in if on { Nudge.askPermission() }; Nudge.reschedule() }
            if briefing {
                DatePicker("Briefing time", selection: briefingTime, displayedComponents: .hourAndMinute)
                    .onChange(of: briefingMinutes) { Nudge.reschedule() }
                Text("Sent for the selected place from the latest forecast, even if Bunnsuite is closed.")
                    .font(.caption).foregroundStyle(.secondary)
            }
    }
}

/// A bunny head as a template image, so macOS tints it for light and dark menu bars.
private let menuGlyph: NSImage = {
    let img = NSImage(size: NSSize(width: 16, height: 17), flipped: true) { _ in
        NSColor.black.setFill()
        NSBezierPath(ovalIn: NSRect(x: 3.4, y: 0, width: 3.8, height: 10)).fill()
        NSBezierPath(ovalIn: NSRect(x: 8.8, y: 0, width: 3.8, height: 10)).fill()
        NSBezierPath(ovalIn: NSRect(x: 2, y: 6.5, width: 12, height: 10)).fill()
        return true
    }
    img.isTemplate = true
    return img
}()

struct MenuLabel: View {
    @Environment(PlacesStore.self) private var store
    @AppStorage(Units.tempKey) private var tempUnit = Units.defaultTemp

    var body: some View {
        let f = (store.here ?? store.selected).flatMap { store.weather[$0.id]?.forecast }
        HStack(spacing: 4) {
            Image(nsImage: menuGlyph)
            Text(f.map { deg($0.current.temp.mean) } ?? "–")
            if f.flatMap({ Outfit.rainSoon($0) }) != nil {
                Image(systemName: "umbrella.fill").accessibilityLabel("Rain soon")
            }
        }
        .id(tempUnit)
        .task { CalendarStore.shared.startIfAuthorized() }   // at launch: keeps the widget feed fresh, never prompts
    }
}

struct MenuForecast: View {
    @Environment(PlacesStore.self) private var store
    @Environment(\.openWindow) private var openWindow
    @AppStorage(Units.tempKey) private var tempUnit = Units.defaultTemp
    @AppStorage("menuPlace") private var menuPlaceID = ""
    @State private var nextLine: String?

    var body: some View {
        let place = store.places.first { $0.id == menuPlaceID } ?? store.here ?? store.selected
        let r = place.flatMap { store.weather[$0.id] }
        let mood = Mood.of(r), p = mood.palette
        VStack(alignment: .leading, spacing: 12) {
            if let place, let r {
                let f = r.forecast
                let outfit = Outfit.of(f, tz: r.timezone), sure = Confidence.of(f)
                HStack {
                    BunnyView(breed: .of(place.id), wear: outfit.wear, earDroop: sure?.droop ?? 0)
                        .frame(width: 44, height: 53)
                    VStack(alignment: .leading) {
                        Menu {
                            ForEach(store.places) { q in
                                Button { menuPlaceID = q.id } label: {
                                    if q.isCurrent == true { Label(q.name, systemImage: "location.fill") } else { Text(q.name) }
                                }
                            }
                            if store.here != nil {
                                Divider()
                                Button("Where I am") { menuPlaceID = "" }
                            }
                        } label: {
                            HStack(spacing: 3) {
                                Text(place.name).font(.serif(16, .semibold))
                                Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold))
                            }
                        }
                        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                        Text(f.current.condition.label).font(.caption).foregroundStyle(p.inkSoft)
                    }
                    Spacer()
                    Text(deg(f.current.temp.mean)).font(.serif(32, .light))
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(outfit.verdict).font(.callout)
                    if let sure { Text(sure.line).font(.caption).foregroundStyle(p.inkSoft) }
                }
                if let nextLine {
                    Label("Next: \(nextLine)", systemImage: "calendar").font(.caption).lineLimit(1)
                }
                if let d = Outfit.rainSoon(f), !outfit.verdict.contains("Umbrella"), !outfit.verdict.contains("Snow") {
                    HStack(spacing: 5) {
                        Image(systemName: "umbrella.fill")
                        Text("Rain from \(clock(d, r.timezone))")
                    }.font(.caption)
                }
                HStack(spacing: 12) {
                    Label(deg(f.current.feelsLike?.mean ?? f.current.temp.mean), systemImage: "thermometer.medium")
                    if let w = f.current.wind { Label(windText(w.mean), systemImage: "wind") }
                    if let t = f.daily.first { Text("H \(deg(t.high.mean)) L \(deg(t.low.mean))") }
                }
                .font(.caption).foregroundStyle(p.inkSoft)
                HStack {
                    ForEach(Array(f.hourly.prefix(6).enumerated()), id: \.element.time) { i, h in
                        let d = f.daily.first { cal(r.timezone).isDate($0.date, inSameDayAs: h.time) }
                        let pop = Int((h.precipProb?.mean ?? 0).rounded())
                        VStack(spacing: 5) {
                            Text(i == 0 ? "Now" : clock(h.time, r.timezone, "HH")).font(.caption2)
                            Image(systemName: h.condition.symbol(isDay: TimeOfDay.at(h.time, sunrise: d?.sunrise, sunset: d?.sunset) != .night))
                                .symbolRenderingMode(.multicolor).frame(height: 16)
                            Text(deg(h.temp.mean)).font(.caption)
                            Text(pop >= 20 ? "\(pop)%" : " ").font(.caption2).foregroundStyle(.blue)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                VStack(spacing: 6) {
                    ForEach(Array(f.daily.dropFirst().prefix(3))) { d in
                        HStack {
                            Text(clock(d.date, r.timezone, "EEE")).frame(width: 40, alignment: .leading)
                            Image(systemName: d.condition.symbol(isDay: true)).symbolRenderingMode(.multicolor)
                            Spacer()
                            Text(deg(d.low.mean)).foregroundStyle(p.inkSoft)
                            Text(deg(d.high.mean))
                        }
                        .font(.caption).monospacedDigit()
                    }
                }
                .padding(8)
                .background(p.glass, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            } else {
                Text("No forecast yet.").foregroundStyle(p.inkSoft)
            }
            if store.here == nil {
                Text("Turn on Location for Bunnsuite to see where you are.")
                    .font(.caption).foregroundStyle(p.inkSoft)
            }
            Hairline(color: p.ink)
            HStack {
                Button("Open Bunnsuite") {
                    openWindow(id: "main")
                    NSApp.activate(ignoringOtherApps: true)
                }
                Spacer()
                if let r { Text("Updated \(clock(r.fetched, .current))").font(.caption2).foregroundStyle(p.inkSoft); Spacer() }
                Button("Quit") { NSApp.terminate(nil) }
            }
        }
        .foregroundStyle(p.ink)
        .id(tempUnit)
        .padding(14)
        .frame(width: 300)
        .background { if r != nil { Sky(mood: mood) } }
        .environment(\.colorScheme, p.isLight ? .light : .dark)
        .onAppear {
            nextLine = EventFeed.load()?.nextLine()
            store.followLocation(); Task { await store.refreshStale() }
        }
    }

    private func cal(_ tz: TimeZone) -> Calendar { var c = Calendar.current; c.timeZone = tz; return c }
}
