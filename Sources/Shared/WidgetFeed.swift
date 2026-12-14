import Foundation

/// What the app hands the desktop widget: the next hours for the selected place, already averaged.
/// Compiled into both the app and the widget. The widget is sandboxed and only reads this file.
public struct WidgetFeed: Codable {
    public struct Hour: Codable {
        public var time: Date
        public var temp: Double        // °C
        public var symbol: String      // SF Symbol
        public var label: String
        public var isDay: Bool
        public var high: Double        // that day's high/low, °C
        public var low: Double
        public init(time: Date, temp: Double, symbol: String, label: String, isDay: Bool, high: Double, low: Double) { self.time = time; self.temp = temp; self.symbol = symbol; self.label = label; self.isDay = isDay; self.high = high; self.low = low }
    }
    public var place: String
    public var fahrenheit: Bool
    public var updated: Date
    public var verdict: String
    public var hours: [Hour]
    // Newer fields are optional so a feed written by an older app still decodes.
    public struct Day: Codable {
        public var date: Date; public var symbol: String; public var high: Double; public var low: Double
        public init(date: Date, symbol: String, high: Double, low: Double) { self.date = date; self.symbol = symbol; self.high = high; self.low = low }
    }
    public var days: [Day]? = nil
    public var rainFrom: Date? = nil      // when rain is expected to start; the widget hides it once that time has passed
    public var warning: Int? = nil        // highest official warning level (1 yellow, 2 orange, 3 red), nil when none

    /// ~/Library/Application Support/Bunnsuite. The real home, not the sandbox container, because the widget
    /// reads it through a home-relative entitlement.
    public static var folder: URL {
        let home = getpwuid(getuid()).flatMap { $0.pointee.pw_dir.map { String(cString: $0) } } ?? NSHomeDirectory()
        return URL(fileURLWithPath: home).appendingPathComponent("Library/Application Support/Bunnsuite", isDirectory: true)
    }
    public static var file: URL { folder.appendingPathComponent("widget.json") }
    public static var bunny: URL { folder.appendingPathComponent("widget-bunny.png") }

    public static func load() -> WidgetFeed? {
        guard let d = try? Data(contentsOf: file) else { return nil }
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .secondsSince1970
        return try? dec.decode(WidgetFeed.self, from: d)
    }

    public func deg(_ c: Double) -> String { "\(Int((fahrenheit ? c * 9 / 5 + 32 : c).rounded()))°" }
    public init(place: String, fahrenheit: Bool, updated: Date, verdict: String, hours: [Hour], days: [Day]? = nil, rainFrom: Date? = nil, warning: Int? = nil) { self.place = place; self.fahrenheit = fahrenheit; self.updated = updated; self.verdict = verdict; self.hours = hours; self.days = days; self.rainFrom = rainFrom; self.warning = warning }
}

/// The next upcoming timed events, for the "Next event" widget and the menu bar line. Same folder as `WidgetFeed`.
public struct EventFeed: Codable {
    public struct Event: Codable, Equatable {
        public var title: String
        public var start: Date
        public var end: Date
        public var location: String?
        public var hex: Int            // calendar colour, 0xRRGGBB
        public var symbol: String?     // forecast at the start, when the event has a place
        public var temp: Double?       // °C
        public init(title: String, start: Date, end: Date, location: String? = nil, hex: Int, symbol: String? = nil, temp: Double? = nil) { self.title = title; self.start = start; self.end = end; self.location = location; self.hex = hex; self.symbol = symbol; self.temp = temp }
    }
    public var fahrenheit: Bool
    public var updated: Date
    public var events: [Event]
    public var allDay: [String]? = nil     // titles of today's all-day events

    public static var file: URL { WidgetFeed.folder.appendingPathComponent("next-events.json") }

    public static func load() -> EventFeed? {
        guard let d = try? Data(contentsOf: file) else { return nil }
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .secondsSince1970
        return try? dec.decode(EventFeed.self, from: d)
    }

    /// "Standup 09:30": the first event that has not ended yet.
    public func nextLine(now: Date = Date()) -> String? {
        events.first { $0.end > now }.map { "\($0.title) \($0.start.formatted(date: .omitted, time: .shortened))" }
    }

    public func deg(_ c: Double) -> String { "\(Int((fahrenheit ? c * 9 / 5 + 32 : c).rounded()))°" }
    public init(fahrenheit: Bool, updated: Date, events: [Event], allDay: [String]? = nil) { self.fahrenheit = fahrenheit; self.updated = updated; self.events = events; self.allDay = allDay }
}
