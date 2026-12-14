import SwiftUI
import BunnSDK

/// What downloaded apps may ask of the core (see docs/sdk.md). Thin adapters over the stores; nothing else leaks out.
@MainActor final class CoreHost: SuiteHost {
    private let places: PlacesStore
    init(places: PlacesStore) { self.places = places }

    var here: BunnPlace? { places.here.map { BunnPlace(id: $0.id, name: $0.name, lat: $0.lat, lon: $0.lon) } }

    var walkWear: [BunnyAccessory] {
        Outfit.walk((places.here ?? places.selected).flatMap { places.weather[$0.id] }.map { Outfit.of($0.forecast, tz: $0.timezone) })
    }

    func addTimer(_ seconds: TimeInterval, label: String) { ClockStore.shared.add(seconds, label: label) }
    func partnerZoneChanged() { ClockStore.shared.publish() }
}
