import Foundation
import BunnSDK

/// Bunntravel's own settings and data domain. `static let`, so the one-time copy from the old shared domain runs before the first read.
enum CommuteData {
    static let store = Bunn.defaults(for: "commute", adopting: ["commute."])
    /// Stays on this Mac (not synced).
    static let local: Set<String> = ["commute.lastAlert"]
}
