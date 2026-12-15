import SwiftUI
import Observation
import WidgetKit
import BunnSDK

struct SavedTrip: Codable, Identifiable, Hashable {
    var id = UUID()
    var from: CommuteStop
    var to: CommuteStop
    var name: String?
    var date: Date?
    var route: String { "\(from.name) → \(to.name)" }
    var title: String { name.flatMap { $0.isEmpty ? nil : $0 } ?? route }
}

/// Which departures a stop card shows: only these lines and/or only this destination. Empty means everything.
struct StopFilter: Codable, Hashable {
    var lines: [String] = []
    var to: String?
    var isOn: Bool { !lines.isEmpty || to != nil }
    func allows(_ d: Departure) -> Bool { (lines.isEmpty || lines.contains(d.line)) && (to == nil || d.to == to) }
}

/// What the menu bar row, widget and alerts follow. Stored as "stop:<id>" or "trip:<uuid>".
enum CommuteSettings {
    static let pinnedKey = "commute.pinned", fromKey = "commute.hourFrom", toKey = "commute.hourTo"
    static let weekdaysKey = "commute.weekdaysOnly", alwaysKey = "commute.always", walkKey = "commute.walkMin"
    static let leaveKey = "commute.notifyLeave", delayKey = "commute.notifyDelay"
    private static var d: UserDefaults { CommuteData.store }

    static var hours: (from: Int, to: Int) {
        (d.object(forKey: fromKey) as? Int ?? 6, d.object(forKey: toKey) as? Int ?? 19)
    }
    static var walkMin: Int { d.object(forKey: walkKey) as? Int ?? 5 }

    /// True while the pinned trip matters: inside the chosen hours (and weekdays), or always when asked.
    static func inWindow(_ now: Date = Date(), cal: Calendar = .current) -> Bool {
        if d.bool(forKey: alwaysKey) { return true }
        let wd = cal.component(.weekday, from: now)
        if (d.object(forKey: weekdaysKey) as? Bool ?? true) && (wd == 1 || wd == 7) { return false }
        let h = cal.component(.hour, from: now), (a, b) = hours
        return a <= b ? (a..<b).contains(h) : (h >= a || h < b)
    }

    /// The next moment `inWindow` turns true, for planning one wake-up instead of polling.
    static func nextWindowStart(after now: Date = Date(), cal: Calendar = .current) -> Date? {
        var t = cal.nextDate(after: now, matching: DateComponents(minute: 0, second: 0), matchingPolicy: .nextTime)
        for _ in 0..<(24 * 8) {
            guard let c = t else { return nil }
            if inWindow(c, cal: cal) { return c }
            t = cal.date(byAdding: .hour, value: 1, to: c)
        }
        return nil
    }
}

/// "Plan the trip" from Bunnplanner: `bunnsuite://commute/trip?lat=&lon=&name=&arrive=<unix>&title=`.
struct TripRequest: Equatable {
    var lat: Double, lon: Double, name: String, title: String
    var arrive: Date?
    var stop: CommuteStop { CommuteStop(provider: .transitous, sid: "\(lat),\(lon)", name: name, detail: nil, lat: lat, lon: lon) }
    static func parse(_ url: URL) -> TripRequest? {
        let q = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func v(_ k: String) -> String? { q.first { $0.name == k }?.value }
        guard let lat = v("lat").flatMap(Double.init), let lon = v("lon").flatMap(Double.init), abs(lat) <= 90, abs(lon) <= 180 else { return nil }
        let name = v("name").flatMap { $0.isEmpty ? nil : String($0.prefix(80)) } ?? "Destination"
        return TripRequest(lat: lat, lon: lon, name: name, title: v("title").map { String($0.prefix(80)) } ?? name,
                           arrive: v("arrive").flatMap(Double.init).map { Date(timeIntervalSince1970: $0) })
    }
    /// Connections that get there in time, the latest departure first (nobody wants to leave earlier than needed).
    static func inTime(_ trips: [CommuteTrip], arrive: Date?) -> [CommuteTrip] {
        trips.filter { arrive == nil || $0.bestEnd <= arrive! }.sorted { $0.bestStart > $1.bestStart }
    }
    /// Seconds from `now` until the walk to the stop has to start.
    static func leaveIn(_ t: CommuteTrip, walkMin: Int, now: Date = Date()) -> TimeInterval { t.bestStart.timeIntervalSince(now) - Double(walkMin) * 60 }
}

/// Saved stops and trips plus their latest results. Refreshing is driven by the view (only while visible),
/// by the menu bar panel opening, and by one coalesced background activity for the pinned item (`CommuteBackground`).
@MainActor @Observable
final class CommuteModel {
    static let shared = CommuteModel()

    var pendingTrip: TripRequest?
    private(set) var stops: [CommuteStop] = []
    private(set) var trips: [SavedTrip] = []
    private(set) var filters: [String: StopFilter] = [:]
    private(set) var boards: [String: [Departure]] = [:]
    private(set) var tripResults: [String: [CommuteTrip]] = [:]
    private(set) var updated: Date?
    private(set) var offline = false
    private(set) var fetching = false
    private var tick = 0

    private static let stopsKey = "commute.stops", tripsKey = "commute.trips", filtersKey = "commute.filters"
    private struct Cache: Codable { var updated: Date; var boards: [String: [Departure]]; var trips: [String: [CommuteTrip]] }
    private static var cacheURL: URL {
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("Bunnsuite", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("commute.json")
    }

    init() { reloadFromStore(); if let c = (try? Data(contentsOf: Self.cacheURL)).flatMap({ try? JSONDecoder().decode(Cache.self, from: $0) }) { boards = c.boards; tripResults = c.trips; updated = c.updated } }

    /// Re-reads stops, trips and filters, after sync changed them in the data domain.
    func reloadFromStore() {
        let d = CommuteData.store
        stops = d.data(forKey: Self.stopsKey).flatMap { try? JSONDecoder().decode([CommuteStop].self, from: $0) } ?? []
        trips = d.data(forKey: Self.tripsKey).flatMap { try? JSONDecoder().decode([SavedTrip].self, from: $0) } ?? []
        filters = d.data(forKey: Self.filtersKey).flatMap { try? JSONDecoder().decode([String: StopFilter].self, from: $0) } ?? [:]
        writeDatedTrips()
    }

    private struct DatedTrip: Codable { var id: String; var title: String; var day: String }

    /// Dated trips (today or later) for Bunncount, as a small file in the shared widget folder; rewritten only when it changed.
    private func writeDatedTrips() {
        let cal = Calendar.current, today = cal.startOfDay(for: Date())
        let list: [DatedTrip] = trips.compactMap { t in
            guard let d = t.date, cal.startOfDay(for: d) >= today else { return nil }
            let c = cal.dateComponents([.year, .month, .day], from: d)
            return DatedTrip(id: t.id.uuidString, title: t.title, day: String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0))
        }
        let enc = JSONEncoder(); enc.outputFormatting = [.sortedKeys]
        let url = WidgetFeed.folder.appendingPathComponent("dated-trips.json")
        guard let data = try? enc.encode(list), data != (try? Data(contentsOf: url)) else { return }
        try? FileManager.default.createDirectory(at: WidgetFeed.folder, withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
        NotificationCenter.default.post(name: Notification.Name("app.bunnsuite.datedTrips"), object: nil)
    }

    private func save() {
        let d = CommuteData.store
        d.set(try? JSONEncoder().encode(stops), forKey: Self.stopsKey)
        d.set(try? JSONEncoder().encode(trips), forKey: Self.tripsKey)
        d.set(try? JSONEncoder().encode(filters.filter { $0.value.isOn }), forKey: Self.filtersKey)
        writeDatedTrips()
    }

    // MARK: Editing

    func add(_ s: CommuteStop) {
        guard !stops.contains(s) else { return }
        stops.append(s); save()
        Task { await refresh() }
    }
    func remove(_ s: CommuteStop) {
        stops.removeAll { $0 == s }; boards[s.id] = nil; filters[s.id] = nil
        if pinned == "stop:\(s.id)" { pinned = nil }
        save()
    }

    func add(from: CommuteStop, to: CommuteStop, name: String? = nil) {
        guard !trips.contains(where: { $0.from == from && $0.to == to }) else { return }
        trips.append(SavedTrip(from: from, to: to, name: name)); save()
        Task { await refresh(tripsToo: true) }
    }
    func remove(_ t: SavedTrip) {
        trips.removeAll { $0.id == t.id }; tripResults[t.id.uuidString] = nil
        if pinned == "trip:\(t.id.uuidString)" { pinned = nil }
        save()
    }

    func rename(_ t: SavedTrip, to name: String) {
        guard let i = trips.firstIndex(where: { $0.id == t.id }) else { return }
        trips[i].name = name.trimmingCharacters(in: .whitespaces); save()
    }

    func setDate(_ t: SavedTrip, to date: Date?) {
        guard let i = trips.firstIndex(where: { $0.id == t.id }) else { return }
        trips[i].date = date; save()
    }

    /// Home → Work becomes Work → Home, name and all (a custom name is kept as typed).
    func reverse(_ t: SavedTrip) {
        guard let i = trips.firstIndex(where: { $0.id == t.id }),
              !trips.contains(where: { $0.from == t.to && $0.to == t.from }) else { return }
        trips[i].from = t.to; trips[i].to = t.from; tripResults[t.id.uuidString] = nil; save()
        Task { await refresh(tripsToo: true) }
    }

    func moveStop(_ s: CommuteStop, by delta: Int) { move(&stops, where: { $0 == s }, by: delta) }
    func moveTrip(_ t: SavedTrip, by delta: Int) { move(&trips, where: { $0.id == t.id }, by: delta) }
    private func move<T>(_ list: inout [T], where match: (T) -> Bool, by delta: Int) {
        guard let i = list.firstIndex(where: match), list.indices.contains(i + delta) else { return }
        list.swapAt(i, i + delta); save()
    }

    func filter(_ s: CommuteStop) -> StopFilter { filters[s.id] ?? StopFilter() }
    func setFilter(_ f: StopFilter, for s: CommuteStop) { filters[s.id] = f; save() }

    // MARK: Pinned

    /// "stop:<id>" or "trip:<uuid>"; kept in UserDefaults so Settings can bind to it.
    var pinned: String? {
        get { CommuteData.store.string(forKey: CommuteSettings.pinnedKey).flatMap { $0.isEmpty ? nil : $0 } }
        set { CommuteData.store.set(newValue ?? "", forKey: CommuteSettings.pinnedKey); CommuteBackground.plan() }
    }
    func isPinned(_ s: CommuteStop) -> Bool { pinned == "stop:\(s.id)" }
    func isPinned(_ t: SavedTrip) -> Bool { pinned == "trip:\(t.id.uuidString)" }
    func togglePin(_ s: CommuteStop) { pinned = isPinned(s) ? nil : "stop:\(s.id)"; publish(); Task { await refreshPinned() } }
    func togglePin(_ t: SavedTrip) { pinned = isPinned(t) ? nil : "trip:\(t.id.uuidString)"; publish(); Task { await refreshPinned() } }

    // MARK: Reading

    /// Upcoming departures that pass the stop's filter (the board holds more than a card shows).
    func upcoming(_ s: CommuteStop, now: Date = Date()) -> [Departure] {
        let f = filter(s)
        return (boards[s.id] ?? []).filter { $0.best > now.addingTimeInterval(-60) && f.allows($0) }
    }
    func upcoming(_ t: SavedTrip, now: Date = Date()) -> [CommuteTrip] {
        (tripResults[t.id.uuidString] ?? []).filter { $0.bestStart > now.addingTimeInterval(-60) }
    }

    /// Lines and destinations the filter sheet can offer, from what the stop's board shows right now.
    func choices(_ s: CommuteStop) -> (lines: [String], to: [String]) {
        let b = boards[s.id] ?? []
        func uniq(_ a: [String]) -> [String] { var seen = Set<String>(); return a.filter { !$0.isEmpty && seen.insert($0).inserted } }
        return (uniq(b.map(\.line)).sorted { $0.localizedStandardCompare($1) == .orderedAscending }, uniq(b.map(\.to)).sorted())
    }

    // MARK: Feed rows (menu bar row, widget, alerts)

    func rows(_ s: CommuteStop, limit: Int, now: Date = Date()) -> [TravelFeed.Row] {
        upcoming(s, now: now).prefix(limit).map {
            .init(badge: $0.line, symbol: $0.mode.symbol, title: $0.to, when: $0.best, end: nil, delay: $0.delayMin, cancelled: $0.cancelled, platform: $0.platform)
        }
    }
    func rows(_ t: SavedTrip, limit: Int, now: Date = Date()) -> [TravelFeed.Row] {
        upcoming(t, now: now).prefix(limit).map { r in
            let rides = r.legs.filter { $0.mode != .walk }
            return .init(badge: rides.compactMap(\.line).prefix(3).joined(separator: " · "), symbol: (rides.first?.mode ?? .other).symbol,
                         title: "", when: r.bestStart, end: r.bestEnd, delay: r.delayMin, cancelled: false, platform: nil)
        }
    }

    /// Keys of what the feed shows: the pinned item (or the first saved one) and the next one after it.
    private func shownKeys() -> [String] {
        let all = stops.map { "stop:\($0.id)" } + trips.map { "trip:\($0.id.uuidString)" }
        guard !all.isEmpty else { return [] }
        let first = all.firstIndex { $0 == pinned } ?? 0
        return [all[first]] + (all.indices.first { $0 != first }.map { [all[$0]] } ?? [])
    }

    func sections(limit: Int = 4, now: Date = Date()) -> [TravelFeed.Section] {
        shownKeys().compactMap { key in
            if let s = stops.first(where: { "stop:\($0.id)" == key }) { return .init(title: s.name, symbol: "tram.fill", rows: rows(s, limit: limit, now: now)) }
            if let t = trips.first(where: { "trip:\($0.id.uuidString)" == key }) { return .init(title: t.title, symbol: "arrow.triangle.turn.up.right.diamond", rows: rows(t, limit: limit, now: now)) }
            return nil
        }
    }

    /// Writes the widget's file and asks WidgetKit to reload; cheap, and only when something changed.
    func publish() {
        writeBunnies()
        let feed = TravelFeed(updated: updated ?? Date(), walkMin: CommuteSettings.walkMin, sections: sections())
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .secondsSince1970
        guard let data = try? enc.encode(feed), (try? Data(contentsOf: TravelFeed.file)) != data else { return }
        try? FileManager.default.createDirectory(at: WidgetFeed.folder, withIntermediateDirectories: true)
        try? data.write(to: TravelFeed.file, options: .atomic)
        WidgetCenter.shared.reloadTimelines(ofKind: "app.bunnsuite.travel")
    }

    /// The widget cannot draw the bunny, so the app saves its four poses once, like the weather widget's outfit picture.
    private func writeBunnies() {
        let poses: [(String, BunnyPose, Double)] = [("sit", .sit, 0), ("leap", .leap, 0), ("sleep", .sleep, 0), ("droop", .sit, 1)]
        for (name, pose, droop) in poses where !FileManager.default.fileExists(atPath: TravelFeed.bunnyURL(name).path) {
            try? FileManager.default.createDirectory(at: WidgetFeed.folder, withIntermediateDirectories: true)
            let r = ImageRenderer(content: BunnyView(pose: pose, wear: [.tuxedo], earDroop: droop).frame(width: 100, height: 120))
            r.scale = 2
            if let cg = r.cgImage, let png = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:]) {
                try? png.write(to: TravelFeed.bunnyURL(name), options: .atomic)
            }
        }
    }

    // MARK: Refreshing

    /// Loops while the Commute tab is on screen and the window is visible; the caller's `.task(id:)` cancels it.
    func loop() async {
        while !Task.isCancelled {
            await refresh(tripsToo: tick % 2 == 0) // trip plans change slowly: every other tick
            tick += 1
            try? await Task.sleep(for: .seconds(30))
        }
    }

    func refresh(tripsToo: Bool = false) async {
        await fetch(stops: stops, trips: tripsToo ? trips : [])
    }

    /// Only the pinned item and the one shown beside it: what the menu bar row, widget and alerts need.
    func refreshPinned() async {
        let keys = Set(shownKeys())
        await fetch(stops: stops.filter { keys.contains("stop:\($0.id)") }, trips: trips.filter { keys.contains("trip:\($0.id.uuidString)") })
        CommuteAlerts.evaluate(self)
    }

    private func fetch(stops: [CommuteStop], trips: [SavedTrip]) async {
        guard !stops.isEmpty || !trips.isEmpty else { return }
        fetching = true; defer { fetching = false }
        var ok = 0, failed = 0
        await withTaskGroup(of: (String, [Departure]?, [CommuteTrip]?).self) { g in
            for s in stops { g.addTask { (s.id, try? await Transit.provider(s.provider).departures(s), nil) } }
            for t in trips { g.addTask { (t.id.uuidString, nil, try? await Transit.trips(from: t.from, to: t.to)) } }
            for await (key, deps, tr) in g {
                if let deps {
                    var seen = Set<String>() // SL repeats a journey; ids must be unique for the list
                    boards[key] = Array(deps.filter { seen.insert($0.id).inserted }.prefix(60)); ok += 1
                }
                else if let tr { tripResults[key] = tr; ok += 1 }
                else { failed += 1 }
            }
        }
        if Task.isCancelled { return }
        offline = ok == 0 && failed > 0
        if ok > 0 {
            updated = Date()
            let c = Cache(updated: updated!, boards: boards, trips: tripResults)
            if let data = try? JSONEncoder().encode(c) { try? data.write(to: Self.cacheURL) }
            publish()
        }
    }

    // MARK: One-off planning

    func plan(from: CommuteStop, to: CommuteStop) async -> [CommuteTrip]? { try? await Transit.trips(from: from, to: to) }
}
