import Foundation
#if canImport(BunnSDK)
import BunnSDK   // the app gets WidgetFeed from the SDK; the widget compiles it in directly
#endif

/// What Bunnfall hands the desktop widget and the Control Center control. Compiled into both the app and the widget.
struct FallFeed: Codable, Equatable {
    var updated: Date
    var on: Bool
    var kind: String          // "snow", "leaves", ...
    var label: String         // "Snow", "Leaves"
    var reason: String?       // "Autumn in Stockholm" when Auto chose it
    var behind: Bool          // falls behind windows instead of in front

    static var file: URL { WidgetFeed.folder.appendingPathComponent("fall.json") }
    /// The bunny for the snow globe, drawn by the app.
    static var bunnyURL: URL { WidgetFeed.folder.appendingPathComponent("fall-bunny.png") }

    static func load() -> FallFeed? {
        guard let d = try? Data(contentsOf: file) else { return nil }
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .secondsSince1970
        return try? dec.decode(FallFeed.self, from: d)
    }

    func write() {
        try? FileManager.default.createDirectory(at: WidgetFeed.folder, withIntermediateDirectories: true)
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .secondsSince1970
        if let d = try? enc.encode(self) { try? d.write(to: Self.file, options: .atomic) }
    }
}
