import Foundation
import BunnSDK

/// Everything Bunnplanner keeps in UserDefaults lives in its own domain (a `static let`, so the one-time copy runs before the first read).
enum PlannerData {
    static let store = Bunn.defaults(for: "planner", adopting: ["plannerHidden", "plannerReminders", "plannerLeaveAlerts", "plannerLeaveLead", "plannerPeek", "plannerSource", "plannerMode", "googleEmail"])
    /// Never synced: calendar ids and the Google sign-in differ per Mac.
    static let local: Set<String> = ["plannerHidden", "googleEmail"]
}
