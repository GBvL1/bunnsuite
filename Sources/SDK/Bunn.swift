import SwiftUI

/// A place, as apps see it (the core's own `Place` has more).
public struct BunnPlace: Equatable, Sendable {
    public var id: String
    public var name: String
    public var lat: Double
    public var lon: Double
    public init(id: String, name: String, lat: Double, lon: Double) { self.id = id; self.name = name; self.lat = lat; self.lon = lon }
}

/// What the core offers apps, so an app never touches another app's classes. The core sets `Bunn.host` at launch.
/// New members must come with a default implementation in the extension below (a minor SDK bump).
@MainActor public protocol SuiteHost: AnyObject {
    /// Where the user is (Location) or the place they picked. Observable: reading it in a view body keeps the view current.
    var here: BunnPlace? { get }
    /// What the bunny wears for a short walk right now, from the current forecast. Empty when unknown.
    var walkWear: [BunnyAccessory] { get }
    /// Bunnclock: start a timer.
    func addTimer(_ seconds: TimeInterval, label: String)
    /// The partner's time zone changed: Bunnclock republishes its feed.
    func partnerZoneChanged()
}

public enum Bunn {
    /// "major.minor". Same major and an app minor not above this = the app loads. See docs/sdk.md.
    public static let sdkVersion = "1.0"
    /// `@AppStorage` key of the app selected in the rail.
    public static let appKey = "suiteApp"
    @MainActor public static var host: (any SuiteHost)!
    /// Self-test assert; the core points it at its own. Defaults to exiting on failure.
    public nonisolated(unsafe) static var check: (Bool, String) -> Void = { ok, what in
        if !ok { print("FAIL: \(what)"); exit(1) }
    }
}
