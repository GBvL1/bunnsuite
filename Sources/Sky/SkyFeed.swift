import Foundation
#if canImport(BunnSDK)
import BunnSDK   // the app gets WidgetFeed from the SDK; the widget compiles it in directly
#endif

/// What Bunnsky hands the desktop widget. Compiled into both the app and the widget, so it carries its own moon maths
/// (the widget does not link the SDK) and the widget stays right at midnight without the app running.
struct SkyFeed: Codable, Equatable {
    var updated: Date
    var place: String
    var verdict: String        // "Clear and dark: look up tonight"
    var good: Bool             // great or good for stargazing
    var sunset: Date?
    var goldenStart: Date?     // golden hour before sunset begins
    var shower: String?        // "Geminids peak in 3 days"

    static var file: URL { WidgetFeed.folder.appendingPathComponent("sky.json") }

    static func load() -> SkyFeed? {
        guard let d = try? Data(contentsOf: file) else { return nil }
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .secondsSince1970
        return try? dec.decode(SkyFeed.self, from: d)
    }

    func write() {
        try? FileManager.default.createDirectory(at: WidgetFeed.folder, withIntermediateDirectories: true)
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .secondsSince1970
        if let d = try? enc.encode(self) { try? d.write(to: Self.file, options: .atomic) }
    }
}

/// The moon from the date alone (mean synodic month from the 2000-01-06 new moon; good to about a day).
enum SkyMoon {
    static let month = 29.530588853
    /// 0 = new, 0.5 = full.
    static func phase(_ date: Date) -> Double {
        let jd = date.timeIntervalSince1970 / 86400 + 2440587.5
        let x = (jd - 2451550.26) / month
        return x - x.rounded(.down)
    }
    static func illumination(_ phase: Double) -> Double { (1 - cos(2 * .pi * phase)) / 2 }
    private static let names = ["New moon", "Waxing crescent", "First quarter", "Waxing gibbous", "Full moon", "Waning gibbous", "Last quarter", "Waning crescent"]
    private static let symbols = ["new.moon", "waxing.crescent", "first.quarter", "waxing.gibbous", "full.moon", "waning.gibbous", "last.quarter", "waning.crescent"]
    static func name(_ phase: Double) -> String { names[Int(phase * 8 + 0.5) % 8] }
    static func symbol(_ phase: Double) -> String { "moonphase." + symbols[Int(phase * 8 + 0.5) % 8] }
    /// The next date after `date` when the moon is at `target` (0 new, 0.5 full).
    static func next(_ target: Double, after date: Date) -> Date {
        let p = phase(date)
        let days = ((target - p + 1).truncatingRemainder(dividingBy: 1)) * month
        return date.addingTimeInterval((days < 0.01 ? month : days) * 86400)
    }
}
