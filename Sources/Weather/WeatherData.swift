import Foundation
import BunnSDK

/// Bunnweather's own settings and saved data (domain app.bunnsuite.weather). `static let` so the one-time copy runs before the first read.
enum WeatherData {
    static let store = Bunn.defaults(for: "weather", adopting: [
        "rainNudges", "morningBriefing", "briefingMinutes", "eveningNote", "eveningMinutes", "labelSymbol", "menuFirst", "menuMore",
        "menuPlace", "widgetPlace", "comfortOffset", "comfortVote", "places", "placesShared", "selected", "compareA", "compareB", "hourlyView",
        "factsOrder", "factsHidden", "radarOpen", "bestActivity", "disabledSources", "nudged", "nudgedWarnings", "normals|"])
    /// Device and view state: never synced.
    /// `places` holds this Mac's own "My Location" entry too, so it stays here; `placesShared` is the same list without it.
    static let local: Set<String> = ["places", "selected", "nudged", "nudgedWarnings", "normals|", "menuPlace", "widgetPlace", "compareA", "compareB",
                                     "radarOpen", "bestActivity", "hourlyView", "factsOrder", "factsHidden"]
}
