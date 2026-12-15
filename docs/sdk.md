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
| Bunnies | `BunnyView` (all init parameters), `BunnyPose`, `BunnyAccessory`, `Breed`, `Mascot`, `BunnyMascot`, `BunnyLogo` |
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
    public static let sdkVersion = "1.6"
    public static let appKey = "suiteApp"            // @AppStorage key of the selected rail app
    @MainActor public static var host: (any SuiteHost)!
    public static var check: (Bool, String) -> Void  // self-test assert, set by the core
}
```

New needs = a new `SuiteHost` member **with a default implementation** in a `public extension SuiteHost` (minor bump).

## 1.1 additions (0.9)

- `Units`, `deg()`, `windText()`, `Sun`, `Moon` and `FlowLayout` moved into the SDK.
- `BunnPlace.timezone`; `BunnDayWeather`, `BunnWeatherPoint`.
- `SuiteHost`: `currentPlace` (here or the picked place), `placeZones`, `dayWeather(on:)`, `weather(lat:lon:at:)` (cached by the host), `isInstalled(_:)`, `calendarChanged()`. All have default implementations, as the rules above require.
- Services offered by one app to the others: `Bunn.timers` (`TimerService`, set by Bunnclock) and `Bunn.calendar` (`CalendarService`, set by Bunnplanner). Nil while the app is missing.

## Standard apps

Bunnclock and Bunnplanner are plugins like any other, but ship inside the app (`Contents/Resources/Apps/<id>`, from `"standard": true` in `scripts/store/<id>.json`). They are always installed and can't be removed. A store copy in `~/Library/Application Support/Bunnsuite/Apps/<id>` loads instead when this SDK runs it and its version is not lower; if it fails to load, the bundled copy does (`ModuleRegistry.copies`). Weather follows in 0.10.

## Writing an app

1. `Sources/<Dir>/`, every file `import BunnSDK` (never `BunnKit`).
2. A `@MainActor final class XModule: SuiteModule` and
   `@_cdecl("bunnModule") public func bunnModule() -> UnsafeMutableRawPointer`.
3. `scripts/store/<id>.json` with `id`, `dir`, `version`, title, subtitle, about, symbol, tint, mascot (same as the module's `mascot`, see 1.5).
4. `scripts/bundle.sh` builds it, `scripts/publish-apps.sh` publishes it.

## 1.2 (Weather as a standard app)
Additive: `SuiteModule.menuLabel()`, `menuPanel(_: MenuExtras)`, `settingsFooter(_:)`, `followsSystemAppearance`, `notificationTapped(_:action:)`; `Bunn.places` (`PlacesService`); `SuiteHost.registerNotificationCategories(_:)` and `appList`; `bunnMenuGlyph`. All have defaults, so 1.0 and 1.1 apps keep loading.

## 1.3 (data domains and sync)
Additive: `Bunn.defaults(for:adopting:)`, `Bunn.shared`, `Bunn.domainPrefix`, `SuiteModule.localKeys` and `dataChanged(_:)`. An app keeps its settings and saved data in its own defaults domain; keys it lists in `localKeys` never sync; `dataChanged` is called after sync wrote keys (re-read anything loaded once at launch). Old 1.0 to 1.2 apps keep using the standard domain and simply do not sync until rebuilt.

## 1.4 (Bunnsuite 1.2)
- `SuiteHost.walkWear(lat:lon:) async` and `PlacesService.walkWear(lat:lon:)`: the bunny's walk outfit for any coordinate, from the cached forecast of that place (default: empty). Added with defaults, so older Weather and apps keep working.
- Cross-app link: `bunnsuite://commute/trip?lat=&lon=&name=&arrive=<unix>&title=` opens Bunntravel's planner filled in (My location to the place, connections that arrive in time, weather at arrival, walk outfit, leave timer). Bunnplanner's "Plan the trip" sends it.

## 1.6 (particles, weather wind)
- `ParticleKind`, `ParticleLook`, `BunnParticles.configure/alive/image/burst`, `ParticleCanvas`, `ParticleView(look:boost:cornerRadius:)`: Core Animation emitter particles (snow, leaves, blossom, rain, carrots, party, bunnies, fireflies, dandelion, bubbles, hearts, halloween) that the WindowServer animates, so an app runs no per-frame code. Gusts and sway are repeating keyframes on the cells' `xAcceleration`; a changed look crossfades. Bunnweather's sky and Bunnfall use it. Gotchas: `emissionLongitude` 0 points down on macOS; never configure at zero size; round the layer, never clip with SwiftUI (it freezes the emitter).
- `ParticleCanvas.floor` (particles stop that far above the bottom edge, e.g. the Dock) and `ParticleCanvas.blockers` (rects the particles can't enter, e.g. windows; a layer mask, none when empty).
- `BunnParticles.pileTile(_:)`: a seamless picture of a kind lying in a heap (leaves, petals, carrots, hearts) to fill a pile with; nil for kinds that don't settle.
- House controls (`PressStyle`, `BunnyButtonStyle`, `BunnyIconStyle`, so also toggles, chips and steppers) lift slightly under the pointer; none with Reduce Motion.
- `BunnWeatherPoint` gains optional `wind` (m/s), `windFrom` (degrees) and `precip` (mm/h) and a longer init; the old init still works.

## 1.5 (mascots)
- Every app has two looks: `symbol` (SF Symbol, in the left rail) and `mascot` (a bunny that is the app's logo in the App Store and sits in the app's header).
- `Mascot` (Codable): `breed: String` and `wear: [String]`, names of `Breed` and `BunnyAccessory` cases. Unknown names are ignored.
- `BunnyMascot(_ mascot: Mascot?)`: the header bunny. `BunnyLogo(_ mascot: Mascot?, colors:, size:)`: the store tile. `nil` draws a plain white bunny.
- `SuiteModule.mascot: Mascot? { get }` (default `nil`).
- New `BunnyAccessory` cases, held in both paws: `calendar`, `alarmClock`, `ticket`, `loveLetter`. A new app that needs a new prop adds a case on a new `case` line (minor bump).
- `View.dismissOnOutsideClick()`: put it on a sheet's content and a click outside the sheet closes it (the system sheet only beeps). Every sheet in the suite and in every app uses it.
- The store draws an app's logo from `"mascot"` in `scripts/store/<id>.json`, so apps not yet installed show their bunny. Keep it the same as the module's `mascot`.
- House controls for settings: `BunnyStepper(value:in:step:format:)` (− value +, replaces `Stepper`, `Slider` and `DatePicker`), `BunnyMenu(options:selection:)` (a capsule pop-up for long lists), `BunnySecureField(placeholder:text:)`. Settings cards use these, never the system ones.

## 1.7 (basket prop)
- New `BunnyAccessory.basket` (name `"basket"` in `Mascot.wear`): a wicker basket with greens, held in both paws like the 1.5 props. Added on a new `case` line, so older apps keep working.
- Page pieces (`Page.swift`): `BunnyPage(palette:header:content:)` (gradient, ink, `bunnyInk`, centred 900 pt scrolling column), `BunnyHeader(_:mascot:subtitle:palette:trailing:)`, `BunnyPair`, `BunnyHero(palette:bunny:text:)`, `View.bunnyGlass(_:radius:)`, `View.bunnyHop(_:)` (a hop when a value changes; none with Reduce Motion).
- `BunnyDatePicker(selection:)`: a month grid in the house glass and gold that replaces the system graphical `DatePicker`.
