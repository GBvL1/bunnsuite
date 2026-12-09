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

    /// ~/Library/Application Support/Bunnweather. The real home, not the sandbox container, because the widget
    /// reads it through a home-relative entitlement.
    static var folder: URL {
        let home = getpwuid(getuid()).flatMap { $0.pointee.pw_dir.map { String(cString: $0) } } ?? NSHomeDirectory()
        return URL(fileURLWithPath: home).appendingPathComponent("Library/Application Support/Bunnweather", isDirectory: true)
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
