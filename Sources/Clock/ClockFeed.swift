import Foundation
#if canImport(BunnSDK)
import BunnSDK   // the app gets WidgetFeed from the SDK; the widget compiles it in directly
#endif

/// What Bunnclock hands the desktop widget: what is counting down, the next alarm and the pinned world clocks.
/// Compiled into both the app and the widget. Same folder and rules as `WidgetFeed`.
struct ClockFeed: Codable, Equatable {
    struct Item: Codable, Equatable {
        var kind: String          // "timer", "focus" or "alarm"
        var label: String
        var endsAt: Date?         // nil while paused
        var left: TimeInterval    // what is left when paused
    }
    struct Zone: Codable, Equatable {
        var id: String            // TimeZone identifier
        var name: String
    }
    struct Preset: Codable, Equatable {
        var label: String
        var seconds: TimeInterval
    }
    var updated: Date
    var items: [Item]             // running ones first, soonest first
    var zones: [Zone]
    var bedtime: Int?             // minutes after midnight, nil when off
    var wake: Int
    var presets: [Preset] = []     // the first few saved timers, as chips on the widget

    static var file: URL { WidgetFeed.folder.appendingPathComponent("clock.json") }
    /// The tuxedo bunny, drawn by the app for the widget: awake and asleep.
    static func bunnyURL(_ name: String) -> URL { WidgetFeed.folder.appendingPathComponent("clock-bunny-\(name).png") }

    static func load() -> ClockFeed? {
        guard let d = try? Data(contentsOf: file) else { return nil }
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .secondsSince1970
        return try? dec.decode(ClockFeed.self, from: d)
    }

    /// Day or night at `date`: asleep from bedtime until the wake time. One place so the app and the widget agree.
    static func isNight(_ date: Date, tz: TimeZone = .current, bedtime: Int?, wake: Int) -> Bool {
        var c = Calendar.current; c.timeZone = tz
        let m = c.component(.hour, from: date) * 60 + c.component(.minute, from: date)
        let bed = bedtime ?? 21 * 60
        return bed > wake ? (m >= bed || m < wake) : (m >= bed && m < wake)
    }
}
