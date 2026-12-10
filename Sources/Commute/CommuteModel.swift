import Foundation
import Observation

struct SavedTrip: Codable, Identifiable, Hashable {
    var id = UUID()
    var from: CommuteStop
    var to: CommuteStop
    var title: String { "\(from.name) → \(to.name)" }
}

/// Saved stops and trips plus their latest results. Refreshing is driven by the view (only while visible).
@MainActor @Observable
final class CommuteModel {
    private(set) var stops: [CommuteStop] = []
    private(set) var trips: [SavedTrip] = []
    private(set) var boards: [String: [Departure]] = [:]
    private(set) var tripResults: [String: [CommuteTrip]] = [:]
    private(set) var updated: Date?
    private(set) var offline = false
    private var tick = 0

    private static let stopsKey = "commute.stops", tripsKey = "commute.trips"
    private struct Cache: Codable { var updated: Date; var boards: [String: [Departure]]; var trips: [String: [CommuteTrip]] }
    private static var cacheURL: URL {
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("Bunnsuite", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("commute.json")
    }

    init() {
        let d = UserDefaults.standard
        stops = d.data(forKey: Self.stopsKey).flatMap { try? JSONDecoder().decode([CommuteStop].self, from: $0) } ?? []
        trips = d.data(forKey: Self.tripsKey).flatMap { try? JSONDecoder().decode([SavedTrip].self, from: $0) } ?? []
        if let c = (try? Data(contentsOf: Self.cacheURL)).flatMap({ try? JSONDecoder().decode(Cache.self, from: $0) }) {
            boards = c.boards; tripResults = c.trips; updated = c.updated
        }
    }

    private func save() {
        let d = UserDefaults.standard
        d.set(try? JSONEncoder().encode(stops), forKey: Self.stopsKey)
        d.set(try? JSONEncoder().encode(trips), forKey: Self.tripsKey)
    }

    func add(_ s: CommuteStop) {
        guard !stops.contains(s) else { return }
        stops.append(s); save()
        Task { await refresh() }
    }
    func remove(_ s: CommuteStop) { stops.removeAll { $0 == s }; boards[s.id] = nil; save() }

    func add(from: CommuteStop, to: CommuteStop) {
        let t = SavedTrip(from: from, to: to)
        guard !trips.contains(where: { $0.from == from && $0.to == to }) else { return }
        trips.append(t); save()
        Task { await refresh(tripsToo: true) }
    }
    func remove(_ t: SavedTrip) { trips.removeAll { $0.id == t.id }; tripResults[t.id.uuidString] = nil; save() }

    /// Upcoming departures only (the board is only refreshed every 30 s).
    func upcoming(_ s: CommuteStop, now: Date = Date()) -> [Departure] {
        (boards[s.id] ?? []).filter { $0.best > now.addingTimeInterval(-60) }
    }
    func upcoming(_ t: SavedTrip, now: Date = Date()) -> [CommuteTrip] {
        (tripResults[t.id.uuidString] ?? []).filter { $0.bestStart > now.addingTimeInterval(-60) }
    }

    /// Loops while the Commute tab is on screen and the window is visible; the caller's `.task(id:)` cancels it.
    func loop() async {
        while !Task.isCancelled {
            await refresh(tripsToo: tick % 2 == 0) // trip plans change slowly: every other tick
            tick += 1
            try? await Task.sleep(for: .seconds(30))
        }
    }

    func refresh(tripsToo: Bool = false) async {
        let stops = self.stops, trips = tripsToo ? self.trips : []
        guard !stops.isEmpty || !trips.isEmpty else { return }
        var ok = 0, failed = 0
        await withTaskGroup(of: (String, [Departure]?, [CommuteTrip]?).self) { g in
            for s in stops { g.addTask { (s.id, try? await Transit.provider(s.provider).departures(s), nil) } }
            for t in trips { g.addTask { (t.id.uuidString, nil, try? await Transit.trips(from: t.from, to: t.to)) } }
            for await (key, deps, tr) in g {
                if let deps { boards[key] = Array(deps.prefix(15)); ok += 1 }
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
        }
    }
}
