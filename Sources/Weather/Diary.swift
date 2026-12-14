import Foundation
import BunnSDK

/// The bunny's diary: dated badges for weather firsts and streaks, kept in a small JSON file next to the widget feed.
/// The rules are pure (`Diary.badges`), so they are self-tested; only `record` touches the disk.
struct DiaryEntry: Codable, Identifiable, Equatable {
    var id: String          // one per badge and season/day, so a repeat never adds a second line
    var symbol: String
    var title: String
    var place: String
    var date: Date
    var value: Double? = nil
}

struct DiaryFile: Codable {
    var entries: [DiaryEntry] = []
    var log: [String: String] = [:]     // "yyyy-MM-dd" -> that day's condition, for streaks (last ~14 days)
}

enum Diary {
    static var file: URL { WidgetFeed.folder.appendingPathComponent("diary.json") }

    static func load() -> DiaryFile {
        guard let d = try? Data(contentsOf: file) else { return DiaryFile() }
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .secondsSince1970
        return (try? dec.decode(DiaryFile.self, from: d)) ?? DiaryFile()
    }

    private static func save(_ f: DiaryFile) {
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .secondsSince1970
        try? FileManager.default.createDirectory(at: WidgetFeed.folder, withIntermediateDirectories: true)
        try? enc.encode(f).write(to: file, options: .atomic)
    }

    private static func key(_ d: Date, _ cal: Calendar) -> String {
        let c = cal.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// New entries for today (the daily forecast's first day) given what the diary already holds. Mutates the log.
    static func badges(_ f: Forecast, tz: TimeZone, place: String, file: inout DiaryFile, now: Date) -> [DiaryEntry] {
        var cal = Calendar.current; cal.timeZone = tz
        guard let today = f.daily.first(where: { cal.isDate($0.date, inSameDayAs: now) }) else { return [] }
        let day = key(now, cal)
        let year = cal.component(.year, from: now), month = cal.component(.month, from: now)
        let season = month >= 7 ? year : year - 1          // winter season runs July to June
        file.log[day] = today.condition.rawValue
        for k in file.log.keys.sorted().dropLast(14) { file.log[k] = nil }

        var out: [DiaryEntry] = []
        func add(_ e: DiaryEntry) { if !file.entries.contains(where: { $0.id == e.id }) { out.append(e) } }

        if today.condition == .snow || f.current.condition == .snow {
            add(DiaryEntry(id: "firstSnow-\(season)", symbol: "snowflake", title: "First snow of the winter", place: place, date: now))
        }
        if today.low.mean < 0, (7...12).contains(month) || (1...4).contains(month) {
            add(DiaryEntry(id: "firstFrost-\(season)", symbol: "thermometer.snowflake", title: "First frost", place: place, date: now))
        }
        if today.condition == .storm {
            add(DiaryEntry(id: "storm-\(day)", symbol: "cloud.bolt.rain.fill", title: "A stormy day", place: place, date: now))
        }
        // Records move: the entry for the year is replaced when beaten.
        if today.high.mean >= 20 {
            let id = "warmest-\(year)"
            if let i = file.entries.firstIndex(where: { $0.id == id }) {
                if let old = file.entries[i].value, today.high.mean > old + 0.5 {
                    file.entries[i].value = today.high.mean; file.entries[i].date = now; file.entries[i].place = place
                }
            } else {
                out.append(DiaryEntry(id: id, symbol: "sun.max.fill", title: "Warmest day this year", place: place, date: now, value: today.high.mean))
            }
        }
        for (name, set, symbol, title) in [("rain", Set([Condition.rain, .storm]), "cloud.rain.fill", "Five rainy days in a row"),
                                           ("sun", Set([Condition.clear, .partlyCloudy]), "sun.haze.fill", "Five bright days in a row")] {
            let run = (0..<5).allSatisfy { i in
                cal.date(byAdding: .day, value: -i, to: now).flatMap { file.log[key($0, cal)] }.flatMap(Condition.init(rawValue:)).map(set.contains) ?? false
            }
            if run { add(DiaryEntry(id: "\(name)Streak-\(day)", symbol: symbol, title: title, place: place, date: now)) }
        }
        file.entries += out
        file.entries.sort { $0.date > $1.date }
        return out
    }

    /// Reads, applies today's rules and writes back; returns the badges that are new.
    @MainActor static func record(_ r: WeatherResult, place: Place, now: Date = Date()) -> [DiaryEntry] {
        var f = load()
        let new = badges(r.forecast, tz: r.timezone, place: place.name, file: &f, now: now)
        save(f)
        return new
    }
}
