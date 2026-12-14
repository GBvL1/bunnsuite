import Foundation
import BunnSDK

/// An official weather warning for a place.
struct WeatherWarning: Identifiable, Equatable {
    enum Level: Int, Comparable {
        case message, yellow, orange, red
        static func < (a: Level, b: Level) -> Bool { a.rawValue < b.rawValue }
        var label: String { ["Message", "Yellow warning", "Orange warning", "Red warning"][rawValue] }
    }
    var id: String
    var title: String
    var level: Level
    var start: Date?
    var end: Date?
    var detail: String
    var source: String
}

/// Official warnings: SMHI for Sweden (matched by polygon), MET Norway's MetAlerts for Norway (matched by the API).
/// Nothing elsewhere, so a place outside the Nordics simply has none.
enum Warnings {
    static func fetch(_ p: Place, now: Date = Date()) async -> [WeatherWarning] {
        // Rough Nordic box; saves two requests per refresh for places that cannot have either feed.
        guard (54...72).contains(p.lat), (3...32).contains(p.lon) else { return [] }
        async let met = try? metAlerts(p, now: now)
        async let smhi = try? smhiWarnings(p, now: now)
        return ((await met ?? []) + (await smhi ?? [])).sorted { $0.level > $1.level }
    }

    // MARK: MET Norway

    private static func metAlerts(_ p: Place, now: Date) async throws -> [WeatherWarning] {
        let url = URL(string: String(format: "https://api.met.no/weatherapi/metalerts/2.0/current.json?lat=%.4f&lon=%.4f", p.lat, p.lon))!
        return met(try await HTTP.json(url), now: now)
    }

    static func met(_ j: [String: Any], now: Date) -> [WeatherWarning] {
        let features = j["features"] as? [[String: Any]] ?? []
        return features.compactMap { f in
            guard let props = f["properties"] as? [String: Any] else { return nil }
            // "2; yellow; Moderate"
            let parts = (props["awareness_level"] as? String)?.split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces).lowercased() } ?? []
            let level: WeatherWarning.Level = parts.contains("red") ? .red : parts.contains("orange") ? .orange : .yellow
            let interval = (f["when"] as? [String: Any])?["interval"] as? [String]
            let start = interval?.first.flatMap(HTTP.iso.date(from:))
            let end = interval?.last.flatMap(HTTP.iso.date(from:))
            if let end, end < now { return nil }
            let event = props["event"] as? String ?? "Warning"
            return WeatherWarning(id: "met-\(props["id"] as? String ?? UUID().uuidString)",
                                  title: props["eventAwarenessName"] as? String ?? event.capitalized,
                                  level: level, start: start, end: end,
                                  detail: props["description"] as? String ?? "", source: "MET Norway")
        }
    }

    // MARK: SMHI

    private actor Cache {
        var list: [[String: Any]] = []
        var at = Date.distantPast
        /// All of Sweden's warnings are one 140 kB file: share it between places for ten minutes.
        func get() async throws -> [[String: Any]] {
            if Date().timeIntervalSince(at) < 600 { return list }
            let url = URL(string: "https://opendata-download-warnings.smhi.se/ibww/api/version/1/warning.json")!
            guard let arr = try JSONSerialization.jsonObject(with: try await HTTP.data(url)) as? [[String: Any]] else { throw ProviderError.badData }
            list = arr; at = Date()
            return arr
        }
    }
    private static let cache = Cache()

    private static func smhiWarnings(_ p: Place, now: Date) async throws -> [WeatherWarning] {
        smhi(try await cache.get(), lat: p.lat, lon: p.lon, now: now)
    }

    static func smhi(_ list: [[String: Any]], lat: Double, lon: Double, now: Date) -> [WeatherWarning] {
        let fractional = ISO8601DateFormatter(); fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        func date(_ s: Any?) -> Date? { (s as? String).flatMap { fractional.date(from: $0) ?? HTTP.iso.date(from: $0) } }
        var out: [WeatherWarning] = []
        for w in list {
            for a in w["warningAreas"] as? [[String: Any]] ?? [] {
                guard let geo = (a["area"] as? [String: Any])?["geometry"] as? [String: Any],
                      contains(geo, lat: lat, lon: lon) else { continue }
                let end = date(a["approximateEnd"])
                if let end, end < now { continue }
                let code = (a["warningLevel"] as? [String: Any])?["code"] as? String ?? ""
                let level: WeatherWarning.Level = code == "RED" ? .red : code == "ORANGE" ? .orange : code == "YELLOW" ? .yellow : .message
                let title = ((a["eventDescription"] as? [String: Any])?["en"] as? String) ?? ((w["event"] as? [String: Any])?["en"] as? String) ?? "Warning"
                let texts = a["descriptions"] as? [[String: Any]] ?? []
                let incident = texts.first { ($0["title"] as? [String: Any])?["code"] as? String == "INCIDENT" } ?? texts.first
                out.append(WeatherWarning(id: "smhi-\(a["id"] as? Int ?? 0)", title: title, level: level, start: date(a["approximateStart"]), end: end,
                                          detail: (incident?["text"] as? [String: Any])?["en"] as? String ?? "", source: "SMHI"))
            }
        }
        return out
    }

    /// GeoJSON Polygon / MultiPolygon, [lon, lat]. The first ring is the outline, the rest are holes.
    static func contains(_ geometry: [String: Any], lat: Double, lon: Double) -> Bool {
        func ring(_ any: Any) -> [(Double, Double)] {
            (any as? [[Any]] ?? []).compactMap { pt in
                guard pt.count >= 2, let x = (pt[0] as? NSNumber)?.doubleValue, let y = (pt[1] as? NSNumber)?.doubleValue else { return nil }
                return (x, y)
            }
        }
        func inside(_ r: [(Double, Double)]) -> Bool {   // even-odd ray casting
            var yes = false, j = r.count - 1
            for i in r.indices {
                let (xi, yi) = r[i], (xj, yj) = r[j]
                if (yi > lat) != (yj > lat), lon < (xj - xi) * (lat - yi) / (yj - yi) + xi { yes.toggle() }
                j = i
            }
            return yes
        }
        func poly(_ rings: [Any]) -> Bool {
            guard let outer = rings.first, inside(ring(outer)) else { return false }
            return !rings.dropFirst().contains { inside(ring($0)) }
        }
        switch geometry["type"] as? String {
        case "Polygon": return poly(geometry["coordinates"] as? [Any] ?? [])
        case "MultiPolygon": return (geometry["coordinates"] as? [[Any]] ?? []).contains { poly($0) }
        default: return false
        }
    }
}
