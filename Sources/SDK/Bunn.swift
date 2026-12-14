import SwiftUI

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
    public init(symbol: String, temp: Double) { self.symbol = symbol; self.temp = temp }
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
}

public extension SuiteHost {
    var currentPlace: BunnPlace? { here }
    var placeZones: [String] { [] }
    func dayWeather(on day: Date) -> BunnDayWeather? { nil }
    func weather(lat: Double, lon: Double, at: Date) async -> BunnWeatherPoint? { nil }
    func isInstalled(_ id: String) -> Bool { false }
    func calendarChanged() {}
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
    public static let sdkVersion = "1.1"
    /// `@AppStorage` key of the app selected in the rail.
    public static let appKey = "suiteApp"
    @MainActor public static var host: (any SuiteHost)!
    /// Set by the app that provides them; nil while it is missing or not loaded yet. Since 1.1.
    @MainActor public static var timers: (any TimerService)?
    @MainActor public static var calendar: (any CalendarService)?
    /// Self-test assert; the core points it at its own. Defaults to exiting on failure.
    public nonisolated(unsafe) static var check: (Bool, String) -> Void = { ok, what in
        if !ok { print("FAIL: \(what)"); exit(1) }
    }
}
