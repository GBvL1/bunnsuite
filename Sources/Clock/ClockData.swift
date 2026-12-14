import Foundation
import BunnSDK

/// Bunnclock's own saved data, in its own defaults domain (copied once from the old shared one).
enum ClockData {
    static let store = Bunn.defaults(for: "clock", adopting: ["clockTimers", "clockWatch", "clockPresets", "clockAlarms", "clockFocus", "clockCarrots", "clockZones", "clockBedtime", "clockWake", "clockSound", "clockTab", "clockLabelMark"])
    /// Never synced: this Mac's tab, running stopwatch and running focus round.
    static let local: Set<String> = ["clockTab", "clockWatch", "clockFocus"]
}
