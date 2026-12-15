import SwiftUI
import UserNotifications
import BunnSDK

/// Bunnweather as a standard app: preinstalled, never removed, updated on its own from the store. Also the one that
/// draws the menu bar label and pop-up, and offers places and forecasts to the other apps (`Bunn.places`).
@MainActor final class WeatherModule: SuiteModule, PlacesService {
    let id = "weather", title = "Bunnweather", symbol = "cloud.sun.fill"
    static let logo = Mascot(breed: "white", wear: ["umbrella", "scarf"])
    var mascot: Mascot? { Self.logo }
    let store = PlacesStore()
    var followsSystemAppearance: Bool { true }
    func dataChanged(_ keys: Set<String>) { if keys.contains("placesShared") { store.reloadShared() } }
    var localKeys: Set<String> { WeatherData.local }
    init() { Bunn.places = self }

    func root() -> AnyView { AnyView(WeatherRoot().environment(store)) }
    func peekRow(_ palette: Palette) -> AnyView? { nil }
    func labelMark() -> AnyView? { nil }
    func menuLabel() -> AnyView? { AnyView(WeatherMenuLabel().environment(store)) }
    func menuPanel(_ extras: MenuExtras) -> AnyView? { AnyView(WeatherMenuPanel(extras: extras).environment(store)) }
    func settingsCard(_ palette: Palette) -> AnyView? { AnyView(WeatherSettingsCard(pal: palette).environment(store)) }
    func settingsFooter(_ palette: Palette) -> AnyView? { AnyView(CoverageAtlas(palette: palette).environment(store)) }

    func launch() async {
        Bunn.host.registerNotificationCategories([UNNotificationCategory(identifier: Nudge.category, actions: [
            UNNotificationAction(identifier: Nudge.openAction, title: "Open forecast", options: [.foreground])], intentIdentifiers: [])])
    }
    func menuOpened() { store.followLocation(); Task { await store.refreshStale() } }
    func stop() {}

    /// `bunnsuite://weather?place=<id>` (a widget or notification tap).
    func handle(url: URL) {
        if let id = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "place" })?.value,
           store.places.contains(where: { $0.id == id }) { store.selectedID = id }
    }

    func notificationTapped(_ info: [AnyHashable: Any], action: String) -> Bool {
        guard let place = info["place"] as? String else { return false }
        if action != UNNotificationDismissActionIdentifier, let url = Nudge.openURL(place: place) {
            NSApp.activate(ignoringOtherApps: true); NSWorkspace.shared.open(url)
        }
        return true
    }

    func runTests(_ check: (Bool, String) -> Void) {
        withoutActuallyEscaping(check) { c in
            WeatherTests.check = c
            WeatherTests.run()
            if ProcessInfo.processInfo.environment["BUNN_LIVE"] != nil {
                var done = false
                Task { await WeatherTests.live(); done = true }
                while !done { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
            }
            WeatherTests.check = Bunn.check
        }
    }

    // MARK: PlacesService

    private var current: Place? { store.here ?? store.selected }
    private static func bunn(_ p: Place) -> BunnPlace { BunnPlace(id: p.id, name: p.name, lat: p.lat, lon: p.lon, timezone: p.timezone) }
    var here: BunnPlace? { store.here.map(Self.bunn) }
    var currentPlace: BunnPlace? { current.map(Self.bunn) }
    var placeZones: [String] { Array(Set(store.places.compactMap(\.timezone))).sorted() }

    var walkWear: [BunnyAccessory] {
        Outfit.walk(current.flatMap { store.weather[$0.id] }.map { Outfit.of($0.forecast, tz: $0.timezone) })
    }

    func dayWeather(on day: Date) -> BunnDayWeather? {
        guard let p = current, let f = store.weather[p.id]?.forecast,
              let d = f.daily.first(where: { Calendar.current.isDate($0.date, inSameDayAs: day) }) else { return nil }
        return BunnDayWeather(symbol: d.condition.symbol(isDay: true), high: d.high.mean, low: d.low.mean)
    }

    /// One Open-Meteo request per ~11 km square per hour, shared by every caller there.
    private var cache: [String: (f: Forecast, tz: TimeZone, at: Date)] = [:]

    private func forecast(lat: Double, lon: Double) async -> (f: Forecast, tz: TimeZone, at: Date)? {
        let key = String(format: "%.1f,%.1f", lat, lon), now = Date()
        var entry = cache[key]
        if entry == nil || now.timeIntervalSince(entry!.at) > 3600 {
            if let r = try? await OpenMeteo.fetch(Place(name: "", region: "", lat: lat, lon: lon)),
               let f = Aggregator.combine(r.sources, statuses: []) {
                entry = (f, r.tz, now); cache[key] = entry
            }
        }
        return entry
    }

    func walkWear(lat: Double, lon: Double) async -> [BunnyAccessory] {
        await forecast(lat: lat, lon: lon).map { Outfit.walk(Outfit.of($0.f, tz: $0.tz)) } ?? []
    }

    func weather(lat: Double, lon: Double, at t: Date) async -> BunnWeatherPoint? {
        guard let e = await forecast(lat: lat, lon: lon),
              let h = e.f.allHours.min(by: { abs($0.time.timeIntervalSince(t)) < abs($1.time.timeIntervalSince(t)) }),
              abs(h.time.timeIntervalSince(t)) <= 1800 else { return nil }
        return BunnWeatherPoint(symbol: h.condition.symbol(isDay: isDaylight(t, e.f, e.tz)), temp: h.temp.mean,
                                wind: h.wind?.mean, windFrom: h.windDir, precip: h.precip?.mean)
    }

    func refresh() { Task { await store.refreshSelected() } }
    func select(index: Int) { if store.places.indices.contains(index) { store.selectedID = store.places[index].id } }
    func rescheduleBriefing() { Nudge.reschedule() }
}

@_cdecl("bunnModule")
public func bunnModule() -> UnsafeMutableRawPointer {
    MainActor.assumeIsolated { Unmanaged.passRetained(WeatherModule() as AnyObject).toOpaque() }
}

/// The Bunnweather card in Settings.
struct WeatherSettingsCard: View {
    var pal: Palette
    @AppStorage(Units.tempKey, store: Bunn.shared) private var tempUnit = Units.defaultTemp
    @AppStorage(Units.windKey, store: Bunn.shared) private var windUnit = Units.defaultWind
    @AppStorage(Nudge.key, store: WeatherData.store) private var rainNudges = false
    @AppStorage(Nudge.briefingKey, store: WeatherData.store) private var briefing = false
    @AppStorage(Nudge.briefingTimeKey, store: WeatherData.store) private var briefingMinutes = 420
    @AppStorage("labelSymbol", store: WeatherData.store) private var labelSymbol = false
    @AppStorage("menuFirst", store: WeatherData.store) private var menuFirst = "weather"
    @AppStorage("widgetPlace", store: WeatherData.store) private var widgetPlace = ""
    @AppStorage(Outfit.comfortKey, store: WeatherData.store) private var comfort = 0.0
    @AppStorage(Nudge.eveningKey, store: WeatherData.store) private var evening = false
    @AppStorage(Nudge.eveningTimeKey, store: WeatherData.store) private var eveningMinutes = 1200
    @Environment(PlacesStore.self) private var places

    private func hhmm(_ m: Int) -> String { String(format: "%d:%02d", m / 60, m % 60) }
    private func row<C: View>(_ title: String, @ViewBuilder _ control: () -> C) -> some View { SettingsRow(title: title, control: control) }
    private var comfortLabel: String { comfort < 0 ? "Runs cold" : comfort > 0 ? "Runs warm" : "Average" }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Card(title: "Units", symbol: "thermometer.medium", palette: pal) {
                row("Temperature") { BunnyChips(options: [("c", "°C"), ("f", "°F")], selection: $tempUnit) }
                row("Wind") { BunnyChips(options: [("ms", "m/s"), ("kmh", "km/h"), ("mph", "mph")], selection: $windUnit) }
            }
            Card(title: "Menu bar and widget", symbol: "menubar.rectangle", palette: pal) {
                row("Menu bar icon") { BunnyChips(options: [("bunny", "Bunny"), ("symbol", "Weather")], selection: Binding(get: { labelSymbol ? "symbol" : "bunny" }, set: { labelSymbol = $0 == "symbol" })) }
                row("Pop-up starts with") { BunnyMenu(options: Bunn.host.appList.map { ($0.id, $0.title) }, selection: $menuFirst) }
                row("Widget shows") {
                    BunnyMenu(options: [("", "Selected place")]
                              + (places.here != nil ? [("here", "Where I am")] : [])
                              + places.places.filter { $0.isCurrent != true }.map { ($0.id, $0.name) }, selection: $widgetPlace)
                        .onChange(of: widgetPlace) { places.writeWidget() }
                }
            }
            Card(title: "Alerts", symbol: "bell.badge", palette: pal) {
                BunnyToggle(isOn: $rainNudges, title: "Rain and weather alerts")
                    .onChange(of: rainNudges) { _, on in if on { Nudge.askPermission() } }
                BunnyToggle(isOn: $briefing, title: "Morning briefing", subtitle: "Sent for the selected place, even if Bunnsuite is closed.")
                    .onChange(of: briefing) { _, on in if on { Nudge.askPermission() }; Nudge.reschedule() }
                if briefing {
                    row("Briefing time") { BunnyStepper(value: $briefingMinutes, in: 0...1425, step: 15, format: hhmm) }
                        .onChange(of: briefingMinutes) { Nudge.reschedule() }
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }
                BunnyToggle(isOn: $evening, title: "Tomorrow tonight", subtitle: "An evening note: warmer or colder, and what to wear.")
                    .onChange(of: evening) { _, on in if on { Nudge.askPermission() }; Nudge.reschedule() }
                if evening {
                    row("Evening time") { BunnyStepper(value: $eveningMinutes, in: 0...1425, step: 15, format: hhmm) }
                        .onChange(of: eveningMinutes) { Nudge.reschedule() }
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
            Card(title: "Comfort", symbol: "figure.walk", palette: pal) {
                row("\(comfortLabel) (\(String(format: "%+.1f", comfort))°)") {
                    BunnyStepper(value: Binding(get: { Int((comfort * 2).rounded()) }, set: { comfort = Double($0) / 2 }), in: -10...10, format: { String(format: "%+.1f°", Double($0) / 2) })
                    Button { comfort = 0 } label: { Image(systemName: "arrow.counterclockwise") }.buttonStyle(BunnyIconStyle(size: 26)).disabled(comfort == 0).accessibilityLabel("Reset")
                }
                SettingsNote(text: "Tells the bunny whether you feel the cold more or less than most people. It shifts outfits, alerts and the best time to go out.", palette: pal)
            }
        }
        .animation(.spring(duration: 0.32, bounce: 0.2), value: briefing)
        .animation(.spring(duration: 0.32, bounce: 0.2), value: evening)
    }
}
