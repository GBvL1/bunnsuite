import SwiftUI
import CoreLocation
import BunnSDK

@Observable
final class PlacesStore: NSObject, CLLocationManagerDelegate {
    static let stockholm = Place(name: "Stockholm", region: "Sweden", lat: 59.3293, lon: 18.0686, timezone: "Europe/Stockholm")

    var places: [Place] { didSet { save() } }
    var selectedID: String? {
        didSet {
            WeatherData.store.set(selectedID, forKey: "selected")
            Task { @MainActor in writeWidget() }
        }
    }
    var weather: [String: WeatherResult] = [:]
    var failed: Set<String> = []
    var locationMessage: String?
    var refreshTick = 0   // bumps on manual refresh so the bunnies can celebrate

    @ObservationIgnored private lazy var locator: CLLocationManager = {
        let m = CLLocationManager(); m.delegate = self; m.desiredAccuracy = kCLLocationAccuracyKilometer; return m
    }()
    @ObservationIgnored private var idle = false   // screen asleep or session locked
    @ObservationIgnored private var wantsLocation = false
    @ObservationIgnored private var quietUpdate = false   // launch refresh: no messages, keep selection

    override init() {
        let saved = WeatherData.store.data(forKey: "places").flatMap { try? JSONDecoder().decode([Place].self, from: $0) }
        places = saved ?? [Self.stockholm]
        selectedID = WeatherData.store.string(forKey: "selected")
        super.init()
        if WeatherData.store.object(forKey: "placesShared") == nil { save() }
        if selected == nil { selectedID = places.first?.id }
        // The menu bar shows where you are, so this asks for permission on first launch.
        followLocation()
        // Lives with the store, not a window, so the menu bar stays fresh when the window is closed.
        Task { @MainActor [weak self] in
            while let self {
                if !self.idle { await self.refreshStale() }
                try? await Task.sleep(for: .seconds(60))
            }
        }
        // No fetching while the screen is asleep or the session is locked; catch up once on wake.
        let ws = NSWorkspace.shared.notificationCenter
        for n in [NSWorkspace.screensDidSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            ws.addObserver(forName: n, object: nil, queue: .main) { [weak self] _ in self?.idle = true }
        }
        for n in [NSWorkspace.screensDidWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
            ws.addObserver(forName: n, object: nil, queue: .main) { [weak self] _ in
                self?.idle = false
                Task { @MainActor in await self?.refreshStale() }
            }
        }
    }

    @MainActor func refreshSelected() async {
        guard let p = selected else { return }
        refreshTick += 1
        await refresh(p)
    }

    var selected: Place? { places.first { $0.id == selectedID } }
    /// "Widget shows" setting: "" = the selected place, "here" = where I am, otherwise a place id.
    var widgetPlace: Place? {
        switch WeatherData.store.string(forKey: "widgetPlace") ?? "" {
        case "": selected
        case "here": here ?? selected
        case let id: places.first { $0.id == id } ?? selected
        }
    }
    @MainActor func writeWidget() { if let p = widgetPlace, let r = weather[p.id] { WidgetWriter.write(r, place: p) } }

    var here: Place? { places.first { $0.isCurrent == true } }

    /// Updates the current location without messages or changing the window's selection.
    func followLocation() {
        guard !wantsLocation else { return }
        switch locator.authorizationStatus {
        case .denied, .restricted: return
        case .notDetermined: locator.requestWhenInUseAuthorization()
        default: locator.requestLocation()
        }
        wantsLocation = true
        quietUpdate = true
    }

    private func save() {
        WeatherData.store.set(try? JSONEncoder().encode(places), forKey: "places")
        WeatherData.store.set(try? JSONEncoder().encode(places.filter { $0.isCurrent != true }), forKey: "placesShared")   // what sync carries
    }

    /// Sync brought another Mac's list: take its places, keep this Mac's own current-location entry.
    func reloadShared() {
        guard let list = WeatherData.store.data(forKey: "placesShared").flatMap({ try? JSONDecoder().decode([Place].self, from: $0) }) else { return }
        let mine = places.filter { $0.isCurrent == true }
        let merged = list.filter { p in !mine.contains { $0.id == p.id } } + mine
        if merged.map(\.id) != places.map(\.id) { places = merged }
        if selected == nil { selectedID = places.first?.id }
    }

    func add(_ p: Place) {
        if !places.contains(where: { $0.id == p.id }) { places.append(p) }
        selectedID = p.id
        Task { await refresh(p) }
    }

    /// Puts the current location in the previous one's slot instead of adding another.
    func setCurrent(_ p: Place, select: Bool) {
        var list = places
        let old = list.firstIndex { $0.isCurrent == true }
        let moved = old.map { list[$0].id != p.id } ?? true
        let wasSelected = old.map { list[$0].id == selectedID } ?? false
        if let old { weather[p.id] = weather[list[old].id]; list[old] = p } else { list.append(p) }
        // The same spot may already be saved by hand; keep only the current-location entry.
        list.removeAll { $0.id == p.id && $0.isCurrent != true }
        places = list
        if select || wasSelected { selectedID = p.id }
        if moved || weather[p.id] == nil { Task { await refresh(p) } }
    }

    /// Puts the place with `id` at index `to` (the slot it was dropped on).
    func move(_ id: String, to: Int) {
        guard let from = places.firstIndex(where: { $0.id == id }), places.indices.contains(to), from != to else { return }
        var list = places
        list.insert(list.remove(at: from), at: to)
        places = list   // one assignment, one save
    }

    func remove(_ p: Place) {
        places.removeAll { $0.id == p.id }
        if selectedID == p.id { selectedID = places.first?.id }
    }

    @MainActor func refresh(_ p: Place) async {
        failed.remove(p.id)
        if let r = await WeatherService.load(p) {
            weather[p.id] = r
            if p.id == selectedID {
                Nudge.rain(r, at: p); Nudge.briefing(r, at: p)
                for e in Diary.record(r, place: p) { Nudge.badge(e) }
            }
            if p.id == widgetPlace?.id { WidgetWriter.write(r, place: p) }
        } else { failed.insert(p.id) }
    }

    /// Refetches after 15 minutes (MET Norway asks clients not to poll needlessly), or 2 if a source failed.
    @MainActor func refreshStale() async {
        for p in places where weather[p.id].map({ Date().timeIntervalSince($0.fetched) > ($0.complete ? 900 : 120) }) ?? true {
            await refresh(p)
        }
    }

    static func search(_ query: String) async -> [Place] {
        var c = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
        c.queryItems = [.init(name: "name", value: query), .init(name: "count", value: "6")]
        guard let j = try? await HTTP.json(c.url!), let rs = j["results"] as? [[String: Any]] else { return [] }
        return rs.compactMap { r in
            guard let name = r["name"] as? String, let lat = r["latitude"] as? Double, let lon = r["longitude"] as? Double else { return nil }
            let region = [r["admin1"] as? String, r["country"] as? String].compactMap { $0 }.joined(separator: ", ")
            return Place(name: name, region: region, lat: lat, lon: lon, timezone: r["timezone"] as? String)
        }
    }

    // MARK: My Location

    func useMyLocation() {
        wantsLocation = true
        quietUpdate = false
        locationMessage = nil
        switch locator.authorizationStatus {
        case .notDetermined:
            // The macOS prompt can open behind the window; say so instead of looking dead.
            locationMessage = "Allow location in the macOS prompt."
            locator.requestWhenInUseAuthorization()
        case .denied, .restricted:
            locationMessage = "Location is off for Bunnsuite (System Settings → Privacy)."
        default: locator.requestLocation()
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        guard wantsLocation, manager.authorizationStatus != .notDetermined else { return }
        if !quietUpdate { useMyLocation() }
        else if [.denied, .restricted].contains(manager.authorizationStatus) { wantsLocation = false }
        else { manager.requestLocation() }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        wantsLocation = false
        if !quietUpdate { locationMessage = "Couldn't find your location." }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard wantsLocation, let l = locations.last else { return }
        wantsLocation = false
        if !quietUpdate { locationMessage = nil }
        let select = !quietUpdate
        CLGeocoder().reverseGeocodeLocation(l) { marks, _ in
            let m = marks?.first
            DispatchQueue.main.async {
                self.setCurrent(Place(name: m?.subLocality ?? m?.locality ?? "My Location", region: m?.country ?? "",
                               lat: (l.coordinate.latitude * 1000).rounded() / 1000,
                               lon: (l.coordinate.longitude * 1000).rounded() / 1000,
                               timezone: m?.timeZone?.identifier, isCurrent: true), select: select)
            }
        }
    }
}
