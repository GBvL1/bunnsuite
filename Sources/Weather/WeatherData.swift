import Foundation
import BunnSDK

/// Bunnweather's own settings and saved data (domain app.bunnsuite.weather). `static let` so the one-time copy runs before the first read.
enum WeatherData {
    static let store = Bunn.defaults(for: "weather", adopting: [
        "rainNudges", "morningBriefing", "briefingMinutes", "eveningNote", "eveningMinutes", "labelSymbol", "menuFirst", "menuMore",
        "menuPlace", "widgetPlace", "comfortOffset", "comfortVote", "places", "selected", "compareA", "compareB", "hourlyView",
        "factsOrder", "factsHidden", "radarOpen", "bestActivity", "disabledSources", "nudged", "nudgedWarnings", "normals|"])
    /// Device and view state: never synced.
    static let local: Set<String> = ["nudged", "nudgedWarnings", "normals|", "menuPlace", "widgetPlace", "compareA", "compareB",
                                     "radarOpen", "bestActivity", "hourlyView", "factsOrder", "factsHidden"]
}
