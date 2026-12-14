import SwiftUI
import WidgetKit
import BunnSDK

/// Writes the selected place's next hours for the desktop widget and asks WidgetKit to reload.
/// The widget walks through these hours on its own, so it stays roughly right while the app is closed.
enum WidgetWriter {
    @MainActor static func write(_ r: WeatherResult, place: Place) {
        let f = r.forecast, tz = r.timezone
        var cal = Calendar.current; cal.timeZone = tz
        let hours: [WidgetFeed.Hour] = ([f.current] + f.allHours.filter { $0.time > f.current.time }).prefix(25).map { h in
            let day = f.daily.first { cal.isDate($0.date, inSameDayAs: h.time) }
            let isDay = isDaylight(h.time, f, tz)
            return .init(time: h.time, temp: h.temp.mean, symbol: h.condition.symbol(isDay: isDay), label: h.condition.label, isDay: isDay,
                         high: day?.high.mean ?? h.temp.mean, low: day?.low.mean ?? h.temp.mean)
        }
        let now = Date()
        let rainFrom = r.nowcast.flatMap { $0.rainStart(now) } ?? Outfit.rainSoon(f, within: 6 * 3600)
        let days = f.daily.prefix(5).map { WidgetFeed.Day(date: $0.date, symbol: $0.condition.symbol(isDay: true), high: $0.high.mean, low: $0.low.mean) }
        let warning = r.warnings.map(\.level.rawValue).max().flatMap { $0 >= 1 ? $0 : nil }
        let feed = WidgetFeed(place: place.name, fahrenheit: Units.fahrenheit, updated: r.fetched,
                              verdict: Outfit.of(f, tz: tz).verdict, hours: hours, days: days, rainFrom: rainFrom, warning: warning)
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .secondsSince1970
        do {
            try FileManager.default.createDirectory(at: WidgetFeed.folder, withIntermediateDirectories: true)
            try enc.encode(feed).write(to: WidgetFeed.file, options: .atomic)
            let r = ImageRenderer(content: BunnyView(wear: Outfit.of(f, tz: tz).wear).frame(width: 100, height: 120))
            r.scale = 2
            if let cg = r.cgImage, let png = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:]) {
                try png.write(to: WidgetFeed.bunny, options: .atomic)
            }
        } catch { return }   // the widget keeps its last data
        WidgetCenter.shared.reloadAllTimelines()
    }
}
