import Foundation

/// What the app hands the desktop widget: the next hours for the selected place, already averaged.
/// Compiled into both the app and the widget. The widget is sandboxed and only reads this file.
struct WidgetFeed: Codable {
    struct Hour: Codable {
        var time: Date
        var temp: Double        // °C
        var symbol: String      // SF Symbol
        var label: String
        var isDay: Bool
        var high: Double        // that day's high/low, °C
        var low: Double
    }
    var place: String
    var fahrenheit: Bool
    var updated: Date
    var verdict: String
    var hours: [Hour]
    // Newer fields are optional so a feed written by an older app still decodes.
    struct Day: Codable { var date: Date; var symbol: String; var high: Double; var low: Double }
    var days: [Day]? = nil
    var rainFrom: Date? = nil      // when rain is expected to start; the widget hides it once that time has passed
    var warning: Int? = nil        // highest official warning level (1 yellow, 2 orange, 3 red), nil when none

    /// ~/Library/Application Support/Bunnsuite. The real home, not the sandbox container, because the widget
    /// reads it through a home-relative entitlement.
    static var folder: URL {
        let home = getpwuid(getuid()).flatMap { $0.pointee.pw_dir.map { String(cString: $0) } } ?? NSHomeDirectory()
        return URL(fileURLWithPath: home).appendingPathComponent("Library/Application Support/Bunnsuite", isDirectory: true)
    }
    static var file: URL { folder.appendingPathComponent("widget.json") }
    static var bunny: URL { folder.appendingPathComponent("widget-bunny.png") }

    static func load() -> WidgetFeed? {
        guard let d = try? Data(contentsOf: file) else { return nil }
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .secondsSince1970
        return try? dec.decode(WidgetFeed.self, from: d)
    }

    func deg(_ c: Double) -> String { "\(Int((fahrenheit ? c * 9 / 5 + 32 : c).rounded()))°" }
}

/// The next upcoming timed events, for the "Next event" widget and the menu bar line. Same folder as `WidgetFeed`.
struct EventFeed: Codable {
    struct Event: Codable, Equatable {
        var title: String
        var start: Date
        var end: Date
        var location: String?
        var hex: Int            // calendar colour, 0xRRGGBB
        var symbol: String?     // forecast at the start, when the event has a place
        var temp: Double?       // °C
    }
    var fahrenheit: Bool
    var updated: Date
    var events: [Event]
    var allDay: [String]? = nil     // titles of today's all-day events

    static var file: URL { WidgetFeed.folder.appendingPathComponent("next-events.json") }

    static func load() -> EventFeed? {
        guard let d = try? Data(contentsOf: file) else { return nil }
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .secondsSince1970
        return try? dec.decode(EventFeed.self, from: d)
    }

    /// "Standup 09:30": the first event that has not ended yet.
    func nextLine(now: Date = Date()) -> String? {
        events.first { $0.end > now }.map { "\($0.title) \($0.start.formatted(date: .omitted, time: .shortened))" }
    }

    func deg(_ c: Double) -> String { "\(Int((fahrenheit ? c * 9 / 5 + 32 : c).rounded()))°" }
}
