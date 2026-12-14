# BunnSDK: how a Bunnsuite app talks to the suite

Downloaded apps link only to **BunnSDK** (`libBunnSDK.dylib`), never to the core (BunnKit). BunnSDK is built with
library evolution (`-enable-library-evolution -emit-module-interface`), so an app built against SDK 1.x keeps loading
after any core update and any SDK 1.y update, with no rebuild. That is what lets every app update on its own.

## Versioning

- `Bunn.sdkVersion` is `"major.minor"`. An app's manifest and catalog entry say which SDK it was built against (`"sdk": "1.0"`).
- The loader accepts an app when the majors match and the app's minor is ≤ the running SDK's minor.
- **Minor bump**: only additions (new types, new members, new protocol requirements *with a default implementation*).
- **Major bump**: anything removed, renamed or changed in a public signature, or a new protocol requirement without a default.
  Avoid; every app must then be rebuilt and republished.
- `sdk/BunnSDK-<major>.swiftinterface` is the committed baseline; `bundle.sh` fails when the built interface drops anything from it.

## What is in the SDK (all `public`)

Moved out of the core into `Sources/SDK/` (the core then imports BunnSDK too, so there is one copy of each):

| Area | Symbols |
|---|---|
| Look | `Palette` (+ `make`, `gold`, `navy`, `creamBase`, `burgundy`, `blush`, fields), `TimeOfDay`, `Condition`, `Color(hex:)`, `Font.serif`, `clock(_:_:_:)` |
| Pieces | `Card`, `Hairline`, `BunnyToggle`, `BunnyButtonStyle`, `BunnyField`, `PressStyle`, `SettingsNote`, `SettingsRow` |
| Bunnies | `BunnyView` (all init parameters), `BunnyPose`, `BunnyAccessory`, `Breed` |
| Suite | `SuiteModule`, `SuiteVisibility`, `Bunn` (below) |
| Network | `HTTP` (`json`, `data`, `iso`), `ProviderError` |
| Feeds | everything in `Sources/Shared/` (`WidgetFeed`, `TravelFeed`, `ClockFeed`, `EventFeed`, `Pairing`, `SharedPhoto`, `ShareUpload`, `jpegData`). These files are still also compiled straight into the widget extension. |

Only what apps need goes public. Everything else in the SDK files stays `internal`.

## Reaching other apps: `Bunn.host`

Apps never touch another app's classes. The core sets `Bunn.host` at launch to an object implementing:

```swift
@MainActor public protocol SuiteHost: AnyObject {
    /// The place the user is at (Location) or has selected, for distances and the walk outfit. Observable: reading it in a view body updates the view.
    var here: BunnPlace? { get }
    /// What the bunny wears for a short walk now, from the current forecast (empty when unknown).
    var walkWear: [BunnyAccessory] { get }
    /// Bunnclock: start a timer.
    func addTimer(_ seconds: TimeInterval, label: String)
    /// Bunnshare learned the partner's time zone: Bunnclock republishes its feed.
    func partnerZoneChanged()
}
public struct BunnPlace: Equatable, Sendable { public var id: String; public var name: String; public var lat: Double; public var lon: Double }
public enum Bunn {
    public static let sdkVersion = "1.0"
    public static let appKey = "suiteApp"            // @AppStorage key of the selected rail app
    @MainActor public static var host: (any SuiteHost)!
    public static var check: (Bool, String) -> Void  // self-test assert, set by the core
}
```

New needs = a new `SuiteHost` member **with a default implementation** in a `public extension SuiteHost` (minor bump).

## Writing an app

1. `Sources/<Dir>/`, every file `import BunnSDK` (never `BunnKit`).
2. A `@MainActor final class XModule: SuiteModule` and
   `@_cdecl("bunnModule") public func bunnModule() -> UnsafeMutableRawPointer`.
3. `scripts/store/<id>.json` with `id`, `dir`, `version`, title, subtitle, about, symbol, tint.
4. `scripts/bundle.sh` builds it, `scripts/publish-apps.sh` publishes it.
