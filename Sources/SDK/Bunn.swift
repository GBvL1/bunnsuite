import SwiftUI
import UserNotifications

/// A place, as apps see it (the core's own `Place` has more).
public struct BunnPlace: Equatable, Sendable {
    public var id: String
    public var name: String
    public var lat: Double
    public var lon: Double
    /// TimeZone identifier, nil when unknown. Since 1.1.
    public var timezone: String? = nil
    public init(id: String, name: String, lat: Double, lon: Double) { self.id = id; self.name = name; self.lat = lat; self.lon = lon }
    public init(id: String, name: String, lat: Double, lon: Double, timezone: String?) {
        self.id = id; self.name = name; self.lat = lat; self.lon = lon; self.timezone = timezone
    }
}

/// An installed app, for pickers in other apps' settings. Since 1.2.
public struct BunnAppInfo: Equatable, Sendable, Identifiable {
    public var id: String
    public var title: String
    public init(id: String, title: String) { self.id = id; self.title = title }
}

/// A day of the forecast for the user's place. Since 1.1.
public struct BunnDayWeather: Equatable, Sendable {
    public var symbol: String   // SF Symbol
    public var high: Double     // °C
    public var low: Double      // °C
    public init(symbol: String, high: Double, low: Double) { self.symbol = symbol; self.high = high; self.low = low }
}

/// The weather at one place and moment. Since 1.1.
public struct BunnWeatherPoint: Equatable, Sendable {
    public var symbol: String   // SF Symbol, day or night variant
    public var temp: Double     // °C
    /// Since 1.6, nil when the provider has none: wind in m/s, the direction it blows from in degrees, precipitation in mm/h.
    public var wind: Double? = nil
    public var windFrom: Double? = nil
    public var precip: Double? = nil
    public init(symbol: String, temp: Double) { self.symbol = symbol; self.temp = temp }
    public init(symbol: String, temp: Double, wind: Double?, windFrom: Double?, precip: Double?) {
        self.symbol = symbol; self.temp = temp; self.wind = wind; self.windFrom = windFrom; self.precip = precip
    }
}

/// What the core offers apps, so an app never touches another app's classes. The core sets `Bunn.host` at launch.
/// New members must come with a default implementation in the extension below (a minor SDK bump).
@MainActor public protocol SuiteHost: AnyObject {
    /// Where the user is (Location), nil when location is off. Observable: reading it in a view body keeps the view current.
    var here: BunnPlace? { get }
    /// What the bunny wears for a short walk right now, from the current forecast. Empty when unknown.
    var walkWear: [BunnyAccessory] { get }
    /// Bunnclock: start a timer.
    func addTimer(_ seconds: TimeInterval, label: String)
    /// The partner's time zone changed: Bunnclock republishes its feed.
    func partnerZoneChanged()

    // Since 1.1
    /// `here`, or else the place the user picked in Bunnweather. Observable.
    var currentPlace: BunnPlace? { get }
    /// Time zones of the user's saved places, without duplicates.
    var placeZones: [String] { get }
    /// The forecast for `day` at `here`; nil when unknown. Observable like `here`.
    func dayWeather(on day: Date) -> BunnDayWeather?
    /// The forecast nearest `at` (within 30 min) at a coordinate. Cached by the host; nil when unknown.
    func weather(lat: Double, lon: Double, at: Date) async -> BunnWeatherPoint?
    /// Whether the app with this id is installed and loaded.
    func isInstalled(_ id: String) -> Bool
    /// Bunnplanner's events changed: the morning briefing, which lists them, is planned again.
    func calendarChanged()
    /// The apps that are installed and loaded, in rail order. Since 1.2.
    var appList: [BunnAppInfo] { get }
    /// Adds notification categories (macOS keeps one set, so the core merges every app's). Since 1.2.
    func registerNotificationCategories(_ categories: Set<UNNotificationCategory>)
    /// What the bunny wears for a short walk at a coordinate, from that place's forecast (cached by the host). Empty when unknown. Since 1.4.
    func walkWear(lat: Double, lon: Double) async -> [BunnyAccessory]
}

public extension SuiteHost {
    var currentPlace: BunnPlace? { here }
    var placeZones: [String] { [] }
    func dayWeather(on day: Date) -> BunnDayWeather? { nil }
    func weather(lat: Double, lon: Double, at: Date) async -> BunnWeatherPoint? { nil }
    func isInstalled(_ id: String) -> Bool { false }
    func calendarChanged() {}
    var appList: [BunnAppInfo] { [] }
    func registerNotificationCategories(_ categories: Set<UNNotificationCategory>) {}
    func walkWear(lat: Double, lon: Double) async -> [BunnyAccessory] { [] }
}

/// Offered by Bunnweather once it loads (`Bunn.places`). The core's `SuiteHost` place and forecast calls forward to it. Since 1.2.
@MainActor public protocol PlacesService: AnyObject {
    var here: BunnPlace? { get }
    var currentPlace: BunnPlace? { get }
    var placeZones: [String] { get }
    func dayWeather(on day: Date) -> BunnDayWeather?
    func weather(lat: Double, lon: Double, at: Date) async -> BunnWeatherPoint?
    var walkWear: [BunnyAccessory] { get }
    /// Same as `walkWear` for any coordinate. Since 1.4.
    func walkWear(lat: Double, lon: Double) async -> [BunnyAccessory]
    /// ⌘R: fetch the selected place again.
    func refresh()
    /// ⌘1 to ⌘9: show the nth saved place. Out of range does nothing.
    func select(index: Int)
    /// Bunnplanner's events changed: plan the morning briefing again.
    func rescheduleBriefing()
}

/// Offered by Bunnclock once it loads (`Bunn.timers`). Since 1.1.
@MainActor public protocol TimerService: AnyObject {
    func addTimer(_ seconds: TimeInterval, label: String)
    /// Re-publish the clock feed (another app changed something it shows).
    func refresh()
    /// Minutes until the soonest running timer or focus round ends, for the menu bar label. Observable.
    var labelMinutes: Int? { get }
}

/// Offered by Bunnplanner once it loads (`Bunn.calendar`). Since 1.1.
@MainActor public protocol CalendarService: AnyObject {
    /// Saves an event in the default calendar, asking for access first when needed.
    func saveEvent(title: String, start: Date, minutes: Int, notes: String) async -> Bool
    /// One line about the day's events for the morning nudge, nil when there is nothing to say.
    func briefingLine(on day: Date) -> String?
}

public enum Bunn {
    /// "major.minor". Same major and an app minor not above this = the app loads. See docs/sdk.md.
    public static let sdkVersion = "1.7"
    /// `@AppStorage` key of the app selected in the rail.
    public static let appKey = "suiteApp"
    /// Where an app keeps its settings and saved data: `~/Library/Preferences/app.bunnsuite.<app>.plist` ("suite" holds what every
    /// app shares: units, the selected app, rail order, installed apps). `adopting` lists keys (a trailing "|" means a prefix) that older
    /// versions kept in the shared standard domain; each is copied over once, the original is left alone so a downgrade still works.
    /// Create the store once (a `static let` per app) so the copy happens before the first read. Since 1.3.
    /// "app.bunnsuite." normally; the bare dev binary (no bundle) uses "app.bunnsuite.dev." so self-tests never touch the installed app's
    /// data, and BUNN_PREFS=<name> gives a test instance its own domains. Since 1.3.
    public static var domainPrefix: String {
        if let n = ProcessInfo.processInfo.environment["BUNN_PREFS"] { return "app.bunnsuite.\(n)." }
        return Bundle.main.bundleIdentifier == nil ? "app.bunnsuite.dev." : "app.bunnsuite."
    }
    public static func defaults(for app: String, adopting keys: [String] = []) -> UserDefaults {
        let store = UserDefaults(suiteName: domainPrefix + app) ?? .standard
        guard store !== UserDefaults.standard else { return store }
        let old = UserDefaults.standard.dictionaryRepresentation()
        for (k, v) in old where store.object(forKey: k) == nil && keys.contains(where: { $0.hasSuffix("|") ? k.hasPrefix($0) : k == $0 }) {
            store.set(v, forKey: k)
        }
        return store
    }
    /// Shared across apps: units, the selected app and the rail order. Since 1.3.
    public static let shared = defaults(for: "suite", adopting: ["tempUnit", "windUnit", "suiteApp", "suiteOrder", "installedApps", "storeChosen", "autoUpdateApps", "upgradedFromOldApps"])
    @MainActor public static var host: (any SuiteHost)!
    /// Set by the app that provides them; nil while it is missing or not loaded yet. Since 1.1.
    @MainActor public static var places: (any PlacesService)?
    @MainActor public static var timers: (any TimerService)?
    @MainActor public static var calendar: (any CalendarService)?
    /// Self-test assert; the core points it at its own. Defaults to exiting on failure.
    public nonisolated(unsafe) static var check: (Bool, String) -> Void = { ok, what in
        if !ok { print("FAIL: \(what)"); exit(1) }
    }
}

public extension PlacesService {
    func walkWear(lat: Double, lon: Double) async -> [BunnyAccessory] { [] }
}
