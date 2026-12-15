import Foundation
#if canImport(BunnSDK)
import BunnSDK   // the app gets WidgetFeed from the SDK; the widget compiles it in directly
#endif

/// What Bunnbasket hands the desktop widget: the first things still to get. Compiled into both the app and the widget.
struct BasketFeed: Codable, Equatable {
    var updated: Date
    var todo: [String]     // first few unticked, oldest first
    var left: Int          // unticked in all
    var total: Int         // not deleted

    static var file: URL { WidgetFeed.folder.appendingPathComponent("basket.json") }

    static func load() -> BasketFeed? {
        guard let d = try? Data(contentsOf: file) else { return nil }
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .secondsSince1970
        return try? dec.decode(BasketFeed.self, from: d)
    }

    func write() {
        try? FileManager.default.createDirectory(at: WidgetFeed.folder, withIntermediateDirectories: true)
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .secondsSince1970
        if let d = try? enc.encode(self) { try? d.write(to: Self.file, options: .atomic) }
    }
}
