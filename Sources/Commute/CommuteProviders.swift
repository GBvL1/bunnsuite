import Foundation
@testable import BunnKit

// MARK: - Model

enum CommuteProviderID: String, Codable { case sl, entur, swiss, transitous, irail, tfl }

enum CommuteMode: String, Codable {
    case bus, tram, train, metro, ferry, walk, other
    var symbol: String {
        switch self {
        case .bus: "bus.fill"
        case .tram: "tram.fill"
        case .train: "train.side.front.car"
        case .metro: "tram.fill.tunnel"
        case .ferry: "ferry.fill"
        case .walk: "figure.walk"
        case .other: "arrow.triangle.swap"
        }
    }

    /// Maps the different vocabularies (SL, Entur, SBB categories, MOTIS) to one.
    static func of(_ raw: String?) -> CommuteMode {
        switch (raw ?? "").uppercased() {
        case "BUS", "COACH", "B", "NFB", "NFO", "TROLLEYBUS": .bus
        case "TRAM", "T", "NFT", "DLR", "CABLE-CAR": .tram
        case "METRO", "SUBWAY", "M", "TUBE": .metro
        case "SHIP", "WATER", "FERRY", "BAT", "FAE", "RIVER-BUS", "RIVER-TOUR": .ferry
        case "FOOT", "WALK", "WALKING": .walk
        case "TRAIN", "RAIL", "REGIONAL_RAIL", "HIGHSPEED_RAIL", "LONG_DISTANCE", "NIGHT_RAIL", "SUBURBAN", "S", "IC", "IR", "RE", "EC", "ICE", "RJ", "R", "TGV", "OVERGROUND", "ELIZABETH-LINE", "NATIONAL-RAIL", "TFLRAIL": .train
        default: .other
        }
    }
}

struct CommuteStop: Codable, Identifiable, Hashable {
    var provider: CommuteProviderID
    var sid: String
    var name: String
    var detail: String?
    var lat: Double?
    var lon: Double?
    var id: String { "\(provider.rawValue):\(sid)" }
}

struct Departure: Codable, Identifiable, Hashable {
    var id: String
    var line: String
    var mode: CommuteMode
    var to: String
    var scheduled: Date
    var expected: Date?
    var platform: String?
    var cancelled = false
    var best: Date { expected ?? scheduled }
    var delayMin: Int { Int((best.timeIntervalSince(scheduled) / 60).rounded()) }
}

/// `start`/`end` are the leg's own times (nil when a provider doesn't send them); `Codable` ignores them in old caches.
struct TripLeg: Codable, Hashable {
    var mode: CommuteMode; var line: String?; var from: String; var to: String
    var start: Date? = nil, end: Date? = nil
    var minutes: Int? { guard let start, let end else { return nil }; return Int((end.timeIntervalSince(start) / 60).rounded()) }
}

struct CommuteTrip: Codable, Identifiable, Hashable {
    var start: Date, end: Date
    var expStart: Date?, expEnd: Date?
    var legs: [TripLeg]
    var id: String { "\(Int(start.timeIntervalSince1970))-\(Int(end.timeIntervalSince1970))" }
    var bestStart: Date { expStart ?? start }
    var bestEnd: Date { expEnd ?? end }
    var delayMin: Int { Int((bestStart.timeIntervalSince(start) / 60).rounded()) }
}

protocol TransitProvider {
    var id: CommuteProviderID { get }
    func searchStops(_ query: String) async throws -> [CommuteStop]
    func departures(_ stop: CommuteStop) async throws -> [Departure]
    func trips(from: CommuteStop, to: CommuteStop) async throws -> [CommuteTrip]
}

// MARK: - Helpers

enum CT {
    private static let isoFrac: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f
    }()
    private static func fmt(_ pattern: String, _ tz: String?) -> DateFormatter {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = pattern
        if let tz { f.timeZone = TimeZone(identifier: tz) }
        return f
    }
    private static let stockholm = fmt("yyyy-MM-dd'T'HH:mm:ss", "Europe/Stockholm")
    private static let offsetNoColon = fmt("yyyy-MM-dd'T'HH:mm:ssZ", nil)

    /// ISO 8601 with offset or Z, with or without fractional seconds.
    static func iso(_ s: String?) -> Date? {
        guard let s else { return nil }
        return HTTP.iso.date(from: s) ?? isoFrac.date(from: s)
    }
    /// SL sends local Stockholm time with no offset.
    static func sl(_ s: String?) -> Date? { s.flatMap { stockholm.date(from: String($0.prefix(19))) } }
    /// opendata.ch sends "+0100" without a colon.
    static func swiss(_ s: String?) -> Date? { s.flatMap { offsetNoColon.date(from: $0) } }

    /// Lowercased, diacritics stripped: "Malmö" matches "malmo".
    static func fold(_ s: String) -> String { s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil) }
    static func str(_ v: Any?) -> String? { v as? String }
    static func dict(_ v: Any?) -> [String: Any] { v as? [String: Any] ?? [:] }
    static func arr(_ v: Any?) -> [[String: Any]] { v as? [[String: Any]] ?? [] }

    static func get(_ url: String, _ items: [(String, String)] = []) async throws -> [String: Any] {
        var c = URLComponents(string: url)!
        if !items.isEmpty { c.queryItems = items.map { URLQueryItem(name: $0.0, value: $0.1) } }
        return try await HTTP.json(c.url!)
    }
}

// MARK: - SL (Stockholm), keyless, https://transport.integration.sl.se

struct SLProvider: TransitProvider {
    let id = CommuteProviderID.sl
    private static let base = "https://transport.integration.sl.se/v1/sites"

    struct Site: Codable { var id: Int; var name: String; var note: String?; var lat: Double?; var lon: Double? }

    static func parseSites(_ json: Any) -> [Site] {
        (json as? [[String: Any]] ?? []).compactMap { d in
            guard let id = d["id"] as? Int, let name = d["name"] as? String else { return nil }
            // Sites that stopped being valid are dropped.
            if let to = CT.str(CT.dict(d["valid"])["to"]), let end = CT.sl(to), end < Date() { return nil }
            return Site(id: id, name: name, note: d["note"] as? String, lat: d["lat"] as? Double, lon: d["lon"] as? Double)
        }
    }

    /// Ranked: names starting with the query first, then word starts, then substrings.
    static func filter(_ sites: [Site], _ query: String, limit: Int = 8) -> [CommuteStop] {
        let q = CT.fold(query).trimmingCharacters(in: .whitespaces)
        guard q.count >= 2 else { return [] }
        let scored: [(Int, Site)] = sites.compactMap { s in
            let n = CT.fold(s.name)
            if n.hasPrefix(q) { return (0, s) }
            if n.contains(" " + q) { return (1, s) }
            return n.contains(q) ? (2, s) : nil
        }
        return scored.sorted { ($0.0, $0.1.name.count) < ($1.0, $1.1.name.count) }.prefix(limit).map {
            CommuteStop(provider: .sl, sid: String($0.1.id), name: $0.1.name, detail: $0.1.note ?? "Stockholm", lat: $0.1.lat, lon: $0.1.lon)
        }
    }

    static func parseDepartures(_ json: [String: Any]) -> [Departure] {
        CT.arr(json["departures"]).compactMap { d in
            guard let sched = CT.sl(CT.str(d["scheduled"])) else { return nil }
            let line = CT.dict(d["line"])
            let cancelled = CT.str(d["state"]) == "CANCELLED"
            return Departure(id: "sl-\(CT.dict(d["journey"])["id"] ?? sched.timeIntervalSince1970)-\(CT.str(CT.dict(d["stop_point"])["designation"]) ?? "")",
                             line: CT.str(line["designation"]) ?? "?", mode: .of(CT.str(line["transport_mode"])),
                             to: CT.str(d["destination"]) ?? "", scheduled: sched, expected: CT.sl(CT.str(d["expected"])),
                             platform: CT.str(CT.dict(d["stop_point"])["designation"]), cancelled: cancelled)
        }.sorted { $0.best < $1.best }
    }

    // The sites list is big and rarely changes: keep it a week in Caches.
    private static var cacheURL: URL {
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("Bunnsuite", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("sl-sites.json")
    }
    private static let memory = SitesMemory()
    actor SitesMemory { var sites: [Site]?; func set(_ s: [Site]) { sites = s } }

    static func sites() async throws -> [Site] {
        if let s = await memory.sites { return s }
        let url = cacheURL
        let age = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate).flatMap { $0 }.map { -$0.timeIntervalSinceNow }
        if let age, age < 7 * 86400, let data = try? Data(contentsOf: url), let s = try? JSONDecoder().decode([Site].self, from: data) {
            await memory.set(s); return s
        }
        do {
            let raw = try JSONSerialization.jsonObject(with: try await HTTP.data(URL(string: base)!))
            let s = parseSites(raw)
            if let data = try? JSONEncoder().encode(s) { try? data.write(to: url) }
            await memory.set(s); return s
        } catch {
            // Stale cache beats nothing when offline.
            if let data = try? Data(contentsOf: url), let s = try? JSONDecoder().decode([Site].self, from: data) { await memory.set(s); return s }
            throw error
        }
    }

    func searchStops(_ query: String) async throws -> [CommuteStop] { Self.filter(try await Self.sites(), query) }

    func departures(_ stop: CommuteStop) async throws -> [Departure] {
        // Two hours ahead, so rarer lines (Pendeltåg, some metro lines) show up even when buses fill the next hour.
        let url = "\(Self.base)/\(stop.sid)/departures?forecast=120"
        do { return Self.parseDepartures(try await CT.get(url)) }
        catch ProviderError.badResponse(429) { // rate limited: one polite retry
            try await Task.sleep(for: .seconds(2))
            return Self.parseDepartures(try await CT.get(url))
        }
    }

    /// SL has no keyless trip planner; Transitous plans by coordinates.
    func trips(from: CommuteStop, to: CommuteStop) async throws -> [CommuteTrip] {
        try await TransitousProvider().trips(from: from, to: to)
    }
}

// MARK: - Entur (Norway), keyless but needs ET-Client-Name

struct EnturProvider: TransitProvider {
    let id = CommuteProviderID.entur
    private static let gql = URL(string: "https://api.entur.io/journey-planner/v3/graphql")!
    static let clientName = "bunnsuite-app"

    static func parseStops(_ json: [String: Any]) -> [CommuteStop] {
        CT.arr(json["features"]).compactMap { f in
            let p = CT.dict(f["properties"])
            guard let sid = CT.str(p["id"]), sid.hasPrefix("NSR:StopPlace:"), let name = CT.str(p["name"]) else { return nil }
            let xy = CT.dict(f["geometry"])["coordinates"] as? [Double] // GeoJSON: lon, lat
            return CommuteStop(provider: .entur, sid: sid, name: name, detail: CT.str(p["locality"]) ?? CT.str(p["county"]),
                               lat: xy?.last, lon: xy?.first)
        }
    }

    static func parseDepartures(_ json: [String: Any]) -> [Departure] {
        let calls = CT.arr(CT.dict(CT.dict(json["data"])["stopPlace"])["estimatedCalls"])
        return calls.compactMap { c in
            guard let sched = CT.iso(CT.str(c["aimedDepartureTime"])) else { return nil }
            let line = CT.dict(CT.dict(c["serviceJourney"])["line"])
            let q = CT.str(CT.dict(c["quay"])["publicCode"])
            return Departure(id: "en-\(Int(sched.timeIntervalSince1970))-\(CT.str(line["publicCode"]) ?? "")-\(q ?? "")",
                             line: CT.str(line["publicCode"]) ?? "?", mode: .of(CT.str(line["transportMode"])),
                             to: CT.str(CT.dict(c["destinationDisplay"])["frontText"]) ?? "",
                             scheduled: sched, expected: CT.iso(CT.str(c["expectedDepartureTime"])), platform: q,
                             cancelled: c["cancellation"] as? Bool ?? false)
        }.sorted { $0.best < $1.best }
    }

    static func parseTrips(_ json: [String: Any]) -> [CommuteTrip] {
        CT.arr(CT.dict(CT.dict(json["data"])["trip"])["tripPatterns"]).compactMap { t in
            guard let s = CT.iso(CT.str(t["aimedStartTime"])), let e = CT.iso(CT.str(t["aimedEndTime"])) else { return nil }
            let legs = CT.arr(t["legs"]).map {
                TripLeg(mode: .of(CT.str($0["mode"])), line: CT.str(CT.dict($0["line"])["publicCode"]),
                        from: CT.str(CT.dict($0["fromPlace"])["name"]) ?? "", to: CT.str(CT.dict($0["toPlace"])["name"]) ?? "",
                        start: CT.iso(CT.str($0["expectedStartTime"]) ?? CT.str($0["aimedStartTime"])),
                        end: CT.iso(CT.str($0["expectedEndTime"]) ?? CT.str($0["aimedEndTime"])))
            }
            return CommuteTrip(start: s, end: e, expStart: CT.iso(CT.str(t["expectedStartTime"])), expEnd: CT.iso(CT.str(t["expectedEndTime"])), legs: legs)
        }
    }

    private func query(_ q: String, _ vars: [String: Any]) async throws -> [String: Any] {
        var req = URLRequest(url: Self.gql, timeoutInterval: 15)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(Self.clientName, forHTTPHeaderField: "ET-Client-Name")
        req.setValue("Bunnsuite/0.6", forHTTPHeaderField: "User-Agent")
        req.httpBody = try JSONSerialization.data(withJSONObject: ["query": q, "variables": vars])
        let (data, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else { throw ProviderError.badResponse(code) }
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any], obj["errors"] == nil else { throw ProviderError.badData }
        return obj
    }

    func searchStops(_ query: String) async throws -> [CommuteStop] {
        var c = URLComponents(string: "https://api.entur.io/geocoder/v1/autocomplete")!
        c.queryItems = [.init(name: "text", value: query), .init(name: "size", value: "8"), .init(name: "layers", value: "venue")]
        var req = URLRequest(url: c.url!, timeoutInterval: 15)
        req.setValue(Self.clientName, forHTTPHeaderField: "ET-Client-Name")
        req.setValue("Bunnsuite/0.6", forHTTPHeaderField: "User-Agent")
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard (resp as? HTTPURLResponse)?.statusCode == 200, let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw ProviderError.badData }
        return Self.parseStops(obj)
    }

    func departures(_ stop: CommuteStop) async throws -> [Departure] {
        let q = """
        query($id:String!){stopPlace(id:$id){estimatedCalls(numberOfDepartures:12){realtime cancellation aimedDepartureTime expectedDepartureTime \
        destinationDisplay{frontText} serviceJourney{line{publicCode transportMode}} quay{publicCode}}}}
        """
        return Self.parseDepartures(try await query(q, ["id": stop.sid]))
    }

    func trips(from: CommuteStop, to: CommuteStop) async throws -> [CommuteTrip] {
        let q = """
        query($f:String!,$t:String!){trip(from:{place:$f},to:{place:$t},numTripPatterns:5){tripPatterns{aimedStartTime expectedStartTime aimedEndTime \
        expectedEndTime legs{mode aimedStartTime expectedStartTime aimedEndTime expectedEndTime line{publicCode} fromPlace{name} toPlace{name}}}}}
        """
        return Self.parseTrips(try await query(q, ["f": from.sid, "t": to.sid]))
    }
}

// MARK: - transport.opendata.ch (Switzerland)

struct SwissProvider: TransitProvider {
    let id = CommuteProviderID.swiss
    private static let base = "https://transport.opendata.ch/v1"

    static func parseStops(_ json: [String: Any]) -> [CommuteStop] {
        CT.arr(json["stations"]).compactMap { s in
            guard let sid = CT.str(s["id"]), let name = CT.str(s["name"]) else { return nil }
            let c = CT.dict(s["coordinate"]) // x = latitude, y = longitude (swapped on purpose by the API)
            return CommuteStop(provider: .swiss, sid: sid, name: name, detail: CT.str(s["icon"]).map { $0.capitalized } ?? "Switzerland",
                               lat: c["x"] as? Double, lon: c["y"] as? Double)
        }
    }

    static func parseDepartures(_ json: [String: Any]) -> [Departure] {
        CT.arr(json["stationboard"]).compactMap { b in
            let stop = CT.dict(b["stop"])
            guard let ts = stop["departureTimestamp"] as? Double else { return nil }
            let sched = Date(timeIntervalSince1970: ts)
            let cat = CT.str(b["category"]) ?? "", num = CT.str(b["number"]) ?? ""
            let mode = CommuteMode.of(cat)
            // Trains read "S11" or "IC 1", buses and trams just "31".
            let line = (mode == .bus || mode == .tram) ? (num.isEmpty ? cat : num) : (cat + num)
            let exp = CT.swiss(CT.str(CT.dict(stop["prognosis"])["departure"]))
            return Departure(id: "ch-\(Int(ts))-\(line)-\(CT.str(b["to"]) ?? "")", line: line.isEmpty ? "?" : line, mode: mode,
                             to: CT.str(b["to"]) ?? "", scheduled: sched, expected: exp, platform: CT.str(stop["platform"]))
        }.sorted { $0.best < $1.best }
    }

    static func parseTrips(_ json: [String: Any]) -> [CommuteTrip] {
        CT.arr(json["connections"]).compactMap { c in
            let from = CT.dict(c["from"]), to = CT.dict(c["to"])
            guard let s = (from["departureTimestamp"] as? Double).map({ Date(timeIntervalSince1970: $0) }),
                  let e = (to["arrivalTimestamp"] as? Double).map({ Date(timeIntervalSince1970: $0) }) else { return nil }
            let legs = CT.arr(c["sections"]).map { sec -> TripLeg in
                let j = CT.dict(sec["journey"])
                let cat = CT.str(j["category"]) ?? "", num = CT.str(j["number"]) ?? ""
                let mode: CommuteMode = sec["journey"] is NSNull || j.isEmpty ? .walk : .of(cat)
                let line = j.isEmpty ? nil : ((mode == .bus || mode == .tram) ? num : cat + num)
                return TripLeg(mode: mode, line: line,
                               from: CT.str(CT.dict(CT.dict(sec["departure"])["station"])["name"]) ?? "",
                               to: CT.str(CT.dict(CT.dict(sec["arrival"])["station"])["name"]) ?? "",
                               start: (CT.dict(sec["departure"])["departureTimestamp"] as? Double).map { Date(timeIntervalSince1970: $0) },
                               end: (CT.dict(sec["arrival"])["arrivalTimestamp"] as? Double).map { Date(timeIntervalSince1970: $0) })
            }
            return CommuteTrip(start: s, end: e, expStart: CT.swiss(CT.str(CT.dict(from["prognosis"])["departure"])),
                               expEnd: CT.swiss(CT.str(CT.dict(to["prognosis"])["arrival"])), legs: legs)
        }
    }

    func searchStops(_ query: String) async throws -> [CommuteStop] {
        Self.parseStops(try await CT.get("\(Self.base)/locations", [("query", query), ("type", "station")])).prefix(8).map { $0 }
    }

    func departures(_ stop: CommuteStop) async throws -> [Departure] {
        Self.parseDepartures(try await CT.get("\(Self.base)/stationboard", [("id", stop.sid), ("limit", "12"),
            ("fields[]", "stationboard/category"), ("fields[]", "stationboard/number"), ("fields[]", "stationboard/to"),
            ("fields[]", "stationboard/stop/departureTimestamp"), ("fields[]", "stationboard/stop/platform"),
            ("fields[]", "stationboard/stop/prognosis/departure")]))
    }

    func trips(from: CommuteStop, to: CommuteStop) async throws -> [CommuteTrip] {
        Self.parseTrips(try await CT.get("\(Self.base)/connections", [("from", from.sid), ("to", to.sid), ("limit", "5")]))
    }
}

// MARK: - Transitous / MOTIS 2 (Europe-wide)

struct TransitousProvider: TransitProvider {
    let id = CommuteProviderID.transitous
    static let base = "https://api.transitous.org/api/v1"

    /// Norway, Switzerland and Belgium have full native coverage, London has TfL; Stockholm county has SL. Hiding Transitous duplicates there.
    /// shortcut: Stockholm is a rough bounding box, fine until another Swedish region gets a native provider.
    static func isDuplicate(country: String?, lat: Double?, lon: Double?) -> Bool {
        if country == "NO" || country == "CH" || country == "BE" { return true }
        if country == "GB", let lat, let lon { return TflProvider.contains(lat: lat, lon: lon) }
        if country == "SE", let lat, let lon { return (58.6...60.2).contains(lat) && (17.0...19.5).contains(lon) }
        return false
    }

    static func parseStops(_ json: Any) -> [CommuteStop] {
        (json as? [[String: Any]] ?? []).compactMap { s in
            guard CT.str(s["type"]) == "STOP", let sid = CT.str(s["id"]), let name = CT.str(s["name"]) else { return nil }
            let lat = s["lat"] as? Double, lon = s["lon"] as? Double
            if isDuplicate(country: CT.str(s["country"]), lat: lat, lon: lon) { return nil }
            let areas = CT.arr(s["areas"])
            let place = (areas.first { $0["default"] as? Bool == true } ?? areas.last).flatMap { CT.str($0["name"]) }
            return CommuteStop(provider: .transitous, sid: sid, name: name,
                               detail: [place, CT.str(s["country"])].compactMap { $0 }.joined(separator: ", "), lat: lat, lon: lon)
        }
    }

    static func getArray(_ url: String, _ items: [(String, String)]) async throws -> [[String: Any]] {
        var c = URLComponents(string: url)!
        c.queryItems = items.map { URLQueryItem(name: $0.0, value: $0.1) }
        return try JSONSerialization.jsonObject(with: try await HTTP.data(c.url!)) as? [[String: Any]] ?? []
    }

    /// `map/stops` entries (stopId, name, lat, lon, modes) nearest first, one per name.
    static func parseNearby(_ json: [[String: Any]], lat: Double, lon: Double, limit: Int) -> [CommuteStop] {
        var seen = Set<String>()
        let byDistance = json.compactMap { s -> (Double, CommuteStop)? in
            guard let sid = CT.str(s["stopId"]), let name = CT.str(s["name"]), let la = s["lat"] as? Double, let lo = s["lon"] as? Double else { return nil }
            let modes = (s["modes"] as? [String] ?? []).map { CommuteMode.of($0).rawValue }
            return ((la - lat) * (la - lat) + (lo - lon) * (lo - lon) * cos(lat * .pi / 180) * cos(lat * .pi / 180),
                    CommuteStop(provider: .transitous, sid: sid, name: name, detail: Array(Set(modes)).sorted().joined(separator: ", "), lat: la, lon: lo))
        }.sorted { $0.0 < $1.0 }
        return byDistance.map(\.1).filter { seen.insert($0.name).inserted }.prefix(limit).map { $0 }
    }

    static func parseDepartures(_ json: [String: Any]) -> [Departure] {
        CT.arr(json["stopTimes"]).compactMap { t in
            let p = CT.dict(t["place"])
            guard let sched = CT.iso(CT.str(p["scheduledDeparture"])) ?? CT.iso(CT.str(p["departure"])) else { return nil }
            let line = CT.str(t["routeShortName"]) ?? CT.str(t["displayName"]) ?? "?"
            let rt = t["realTime"] as? Bool ?? false
            return Departure(id: "tr-\(CT.str(t["tripId"]) ?? "")-\(Int(sched.timeIntervalSince1970))", line: line,
                             mode: .of(CT.str(t["mode"])), to: CT.str(t["headsign"]) ?? "", scheduled: sched,
                             expected: rt ? CT.iso(CT.str(p["departure"])) : nil, platform: CT.str(p["track"]),
                             cancelled: (t["cancelled"] as? Bool ?? false) || (t["tripCancelled"] as? Bool ?? false))
        }.sorted { $0.best < $1.best }
    }

    static func parseTrips(_ json: [String: Any]) -> [CommuteTrip] {
        CT.arr(json["itineraries"]).compactMap { it in
            let legs = CT.arr(it["legs"])
            guard let s = CT.iso(CT.str(it["startTime"])), let e = CT.iso(CT.str(it["endTime"])) else { return nil }
            let sched0 = legs.first.flatMap { CT.iso(CT.str($0["scheduledStartTime"])) } ?? s
            let schedN = legs.last.flatMap { CT.iso(CT.str($0["scheduledEndTime"])) } ?? e
            return CommuteTrip(start: sched0, end: schedN, expStart: s, expEnd: e, legs: legs.map {
                TripLeg(mode: .of(CT.str($0["mode"])), line: CT.str($0["routeShortName"]),
                        from: CT.str(CT.dict($0["from"])["name"]) ?? "", to: CT.str(CT.dict($0["to"])["name"]) ?? "",
                        start: CT.iso(CT.str($0["startTime"])), end: CT.iso(CT.str($0["endTime"])))
            })
        }
    }

    func searchStops(_ query: String) async throws -> [CommuteStop] {
        let raw = try JSONSerialization.jsonObject(with: try await HTTP.data(
            URL(string: "\(Self.base)/geocode?type=STOP&text=\(query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "")")!))
        return Self.parseStops(raw).prefix(6).map { $0 }
    }

    func departures(_ stop: CommuteStop) async throws -> [Departure] {
        Self.parseDepartures(try await CT.get("\(Self.base)/stoptimes", [("stopId", stop.sid), ("n", "12")]))
    }

    /// MOTIS takes a stop id or "lat,lon"; other providers' stops go in by coordinate.
    private static func place(_ s: CommuteStop) throws -> String {
        if s.provider == .transitous { return s.sid }
        guard let lat = s.lat, let lon = s.lon else { throw ProviderError.notCovered }
        return "\(lat),\(lon)"
    }

    func trips(from: CommuteStop, to: CommuteStop) async throws -> [CommuteTrip] {
        Self.parseTrips(try await CT.get("\(Self.base)/plan", [("fromPlace", try Self.place(from)), ("toPlace", try Self.place(to)), ("numItineraries", "5")]))
    }
}

// MARK: - iRail (Belgium), keyless, https://docs.irail.be. Limit 3 requests/s; a User-Agent is required.

struct IRailProvider: TransitProvider {
    let id = CommuteProviderID.irail
    private static let base = "https://api.irail.be/v1"
    private static let stations = StationsMemory()
    actor StationsMemory { var list: [CommuteStop]?; func set(_ l: [CommuteStop]) { list = l } }

    static func parseStations(_ json: [String: Any]) -> [CommuteStop] {
        CT.arr(json["station"]).compactMap { s in
            guard let sid = CT.str(s["id"]), let name = CT.str(s["name"]) else { return nil }
            return CommuteStop(provider: .irail, sid: sid, name: name, detail: "Belgium",
                               lat: CT.str(s["locationY"]).flatMap(Double.init), lon: CT.str(s["locationX"]).flatMap(Double.init))
        }
    }

    static func filter(_ all: [CommuteStop], _ query: String, limit: Int = 8) -> [CommuteStop] {
        let q = CT.fold(query)
        guard q.count >= 2 else { return [] }
        let hits = all.filter { CT.fold($0.name).contains(q) }
        return hits.sorted { (CT.fold($0.name).hasPrefix(q) ? 0 : 1, $0.name.count) < (CT.fold($1.name).hasPrefix(q) ? 0 : 1, $1.name.count) }
            .prefix(limit).map { $0 }
    }

    private static func secs(_ v: Any?) -> Date? { CT.str(v).flatMap(Double.init).map { Date(timeIntervalSince1970: $0) } }

    /// `delay` is in seconds; `canceled` is "0"/"1".
    static func parseDepartures(_ json: [String: Any]) -> [Departure] {
        CT.arr(CT.dict(json["departures"])["departure"]).compactMap { d in
            guard let sched = secs(d["time"]) else { return nil }
            let info = CT.dict(d["vehicleinfo"])
            let line = CT.str(info["shortname"]) ?? CT.str(d["vehicle"])?.components(separatedBy: ".").last ?? "?"
            let delay = CT.str(d["delay"]).flatMap(Double.init) ?? 0
            return Departure(id: "be-\(Int(sched.timeIntervalSince1970))-\(line)", line: line, mode: .train,
                             to: CT.str(CT.dict(d["direction"])["name"]) ?? CT.str(d["station"]) ?? "",
                             scheduled: sched, expected: delay != 0 ? sched.addingTimeInterval(delay) : nil,
                             platform: CT.str(d["platform"]).flatMap { $0 == "?" ? nil : $0 },
                             cancelled: CT.str(d["canceled"]) == "1")
        }.sorted { $0.best < $1.best }
    }

    /// A connection is one vehicle plus its transfers ("vias"); a via's vehicle continues from that via.
    static func parseTrips(_ json: [String: Any]) -> [CommuteTrip] {
        CT.arr(json["connection"]).compactMap { c in
            let dep = CT.dict(c["departure"]), arr = CT.dict(c["arrival"])
            guard let s = secs(dep["time"]), let e = secs(arr["time"]) else { return nil }
            let ds = CT.str(dep["delay"]).flatMap(Double.init) ?? 0, ae = CT.str(arr["delay"]).flatMap(Double.init) ?? 0
            func line(_ v: String?) -> String? { v?.components(separatedBy: ".").last }
            var legs: [TripLeg] = []
            var from = CT.str(dep["station"]) ?? "", t0 = s.addingTimeInterval(ds), v = line(CT.str(dep["vehicle"]))
            for via in CT.arr(CT.dict(c["vias"])["via"]) {
                let name = CT.str(via["station"]) ?? "", va = CT.dict(via["arrival"]), vd = CT.dict(via["departure"])
                let a = secs(va["time"]).map { $0.addingTimeInterval(Double(CT.str(va["delay"]) ?? "0") ?? 0) }
                legs.append(TripLeg(mode: .train, line: v, from: from, to: name, start: t0, end: a))
                from = name; t0 = secs(vd["time"]).map { $0.addingTimeInterval(Double(CT.str(vd["delay"]) ?? "0") ?? 0) } ?? t0
                v = line(CT.str(via["vehicle"])) ?? v
            }
            legs.append(TripLeg(mode: .train, line: v, from: from, to: CT.str(arr["station"]) ?? "", start: t0, end: e.addingTimeInterval(ae)))
            return CommuteTrip(start: s, end: e, expStart: ds != 0 ? s.addingTimeInterval(ds) : nil,
                               expEnd: ae != 0 ? e.addingTimeInterval(ae) : nil, legs: legs)
        }
    }

    private static func stationList() async throws -> [CommuteStop] {
        if let l = await stations.list { return l }
        let l = parseStations(try await CT.get("\(base)/stations", [("format", "json"), ("lang", "en")]))
        await stations.set(l)
        return l
    }

    func searchStops(_ query: String) async throws -> [CommuteStop] { Self.filter(try await Self.stationList(), query) }

    func departures(_ stop: CommuteStop) async throws -> [Departure] {
        Self.parseDepartures(try await CT.get("\(Self.base)/liveboard", [("id", stop.sid), ("format", "json"), ("lang", "en")]))
    }

    func trips(from: CommuteStop, to: CommuteStop) async throws -> [CommuteTrip] {
        Self.parseTrips(try await CT.get("\(Self.base)/connections", [("from", from.sid), ("to", to.sid), ("format", "json"), ("lang", "en"), ("results", "5")]))
    }
}

// MARK: - TfL Unified API (London), keyless. Attribution: "Powered by TfL Open Data".

struct TflProvider: TransitProvider {
    let id = CommuteProviderID.tfl
    private static let base = "https://api.tfl.gov.uk"
    private static let london = fmt("yyyy-MM-dd'T'HH:mm:ss", "Europe/London")
    private static func fmt(_ pattern: String, _ tz: String) -> DateFormatter {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = pattern
        f.timeZone = TimeZone(identifier: tz); return f
    }
    /// shortcut: a box around Greater London, fine until TfL's reach changes.
    static func contains(lat: Double, lon: Double) -> Bool { (51.28...51.70).contains(lat) && (-0.52...0.33).contains(lon) }

    static func parseStops(_ json: [String: Any]) -> [CommuteStop] {
        CT.arr(json["matches"]).compactMap { m in
            guard let sid = CT.str(m["id"]), let name = CT.str(m["name"]) else { return nil }
            let modes = (m["modes"] as? [String] ?? []).filter { $0 != "bus" || sid.hasPrefix("HUB") == false }
            return CommuteStop(provider: .tfl, sid: sid, name: name, detail: (modes.isEmpty ? ["London"] : modes.map { $0.replacingOccurrences(of: "-", with: " ") }).joined(separator: ", "),
                               lat: m["lat"] as? Double, lon: m["lon"] as? Double)
        }
    }

    /// Predictions only: TfL has no timetable here, so `scheduled` equals the prediction and no delay is shown.
    static func parseDepartures(_ json: [[String: Any]]) -> [Departure] {
        json.compactMap { a in
            guard let t = CT.iso(CT.str(a["expectedArrival"])) else { return nil }
            let line = CT.str(a["lineName"]) ?? "?"
            return Departure(id: "tfl-\(CT.str(a["id"]) ?? "")-\(Int(t.timeIntervalSince1970))", line: line, mode: .of(CT.str(a["modeName"])),
                             to: (CT.str(a["destinationName"]) ?? CT.str(a["towards"]) ?? "").replacingOccurrences(of: " Underground Station", with: "").replacingOccurrences(of: " Rail Station", with: ""),
                             scheduled: t, expected: nil, platform: CT.str(a["platformName"]).flatMap { $0 == "null" ? nil : $0 })
        }.sorted { $0.best < $1.best }
    }

    static func parseTrips(_ json: [String: Any]) -> [CommuteTrip] {
        CT.arr(json["journeys"]).compactMap { j in
            guard let s = (CT.str(j["startDateTime"])).flatMap({ london.date(from: String($0.prefix(19))) }),
                  let e = (CT.str(j["arrivalDateTime"])).flatMap({ london.date(from: String($0.prefix(19))) }) else { return nil }
            let legs = CT.arr(j["legs"]).map { l -> TripLeg in
                TripLeg(mode: .of(CT.str(CT.dict(l["mode"])["id"])), line: CT.arr(l["routeOptions"]).first.flatMap { CT.str($0["name"]) }.flatMap { $0.isEmpty ? nil : $0 },
                        from: CT.str(CT.dict(l["departurePoint"])["commonName"]) ?? "", to: CT.str(CT.dict(l["arrivalPoint"])["commonName"]) ?? "",
                        start: CT.str(l["departureTime"]).flatMap { london.date(from: String($0.prefix(19))) },
                        end: CT.str(l["arrivalTime"]).flatMap { london.date(from: String($0.prefix(19))) })
            }
            return CommuteTrip(start: s, end: e, legs: legs)
        }
    }

    private static func array(_ url: String) async throws -> [[String: Any]] {
        guard let a = try JSONSerialization.jsonObject(with: try await HTTP.data(URL(string: url)!)) as? [[String: Any]] else { throw ProviderError.badData }
        return a
    }

    /// Interchange "hubs" have no arrivals of their own: swap them for their rail, tube and tram stations.
    func searchStops(_ query: String) async throws -> [CommuteStop] {
        let q = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        let found = Self.parseStops(try await HTTP.json(URL(string: "\(Self.base)/StopPoint/Search?query=\(q)&maxResults=8")!))
        var out: [CommuteStop] = []
        for s in found {
            guard s.sid.hasPrefix("HUB") else { out.append(s); continue }
            let hub = try await HTTP.json(URL(string: "\(Self.base)/StopPoint/\(s.sid)")!)
            for c in CT.arr(hub["children"]) where (c["modes"] as? [String] ?? []).contains(where: { $0 != "bus" }) {
                guard let id = CT.str(c["id"]) else { continue }
                out.append(CommuteStop(provider: .tfl, sid: id, name: CT.str(c["commonName"]) ?? s.name, detail: (c["modes"] as? [String])?.joined(separator: ", "),
                                       lat: c["lat"] as? Double, lon: c["lon"] as? Double))
            }
        }
        return Array(out.prefix(8))
    }

    func departures(_ stop: CommuteStop) async throws -> [Departure] {
        Self.parseDepartures(try await Self.array("\(Self.base)/StopPoint/\(stop.sid)/Arrivals"))
    }

    func trips(from: CommuteStop, to: CommuteStop) async throws -> [CommuteTrip] {
        Self.parseTrips(try await HTTP.json(URL(string: "\(Self.base)/Journey/JourneyResults/\(from.sid)/to/\(to.sid)")!))
    }
}

// MARK: - Routing between providers

enum Transit {
    static let all: [TransitProvider] = [SLProvider(), EnturProvider(), SwissProvider(), IRailProvider(), TflProvider(), TransitousProvider()]
    static func provider(_ id: CommuteProviderID) -> TransitProvider { all.first { $0.id == id }! }

    /// Queries every provider at once and merges; a failing provider just contributes nothing.
    static func search(_ query: String) async -> [CommuteStop] {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard q.count >= 2 else { return [] }
        let groups = await withTaskGroup(of: (Int, [CommuteStop]).self) { g in
            for (i, p) in all.enumerated() { g.addTask { (i, (try? await p.searchStops(q)) ?? []) } }
            var out: [(Int, [CommuteStop])] = []
            for await r in g { out.append(r) }
            return out
        }
        return groups.sorted { $0.0 < $1.0 }.flatMap(\.1)
    }

    /// Same provider on both ends uses its own planner; mixed pairs fall back to Transitous by coordinate.
    static func trips(from: CommuteStop, to: CommuteStop) async throws -> [CommuteTrip] {
        let p = from.provider == to.provider ? provider(from.provider) : provider(.transitous)
        return try await p.trips(from: from, to: to)
    }

    /// Stops within about 400 m, nearest first, one per name. Transitous' map endpoint is keyless and Europe-wide.
    static func nearby(lat: Double, lon: Double, limit: Int = 8) async -> [CommuteStop] {
        let d = 0.0045, dx = d / max(cos(lat * .pi / 180), 0.2)
        let q = [("min", "\(lat - d),\(lon - dx)"), ("max", "\(lat + d),\(lon + dx)")]
        guard let raw = try? await TransitousProvider.getArray("\(TransitousProvider.base)/map/stops", q) else { return [] }
        return TransitousProvider.parseNearby(raw, lat: lat, lon: lon, limit: limit)
    }
}
