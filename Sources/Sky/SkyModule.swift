import SwiftUI
@preconcurrency import UserNotifications
import WidgetKit
import BunnSDK

/// Bunnsky: the moon, the light, what's up tonight and whether it is worth looking up.
@MainActor final class SkyModule: SuiteModule {
    let id = "sky", title = "Bunnsky", symbol = "moon.stars.fill"
    static let logo = Mascot(breed: "blackTan", wear: ["nightcap"])
    var mascot: Mascot? { Self.logo }
    func root() -> AnyView { AnyView(SkyRoot()) }
    /// A row in the menu bar pop-up only on a great night or when a shower peaks tonight.
    func peekRow(_ palette: Palette) -> AnyView? {
        let m = SkyModel.shared
        if m.rating == .great { return AnyView(SkyPeekRow(palette: palette, text: SkyRating.great.verdict)) }
        if let s = m.shower, s.days == 0 { return AnyView(SkyPeekRow(palette: palette, text: SkyShower.line(s))) }
        return nil
    }
    func labelMark() -> AnyView? { nil }
    func settingsCard(_ palette: Palette) -> AnyView? { nil }
    var localKeys: Set<String> { [SkyModel.kpKey, SkyModel.kpAtKey, SkyModel.lastKey] }
    func launch() async { await SkyModel.shared.refresh() }
    func menuOpened() { Task { await SkyModel.shared.refresh() } }
    func stop() { SkyModel.shared.stop() }
    func dataChanged(_ keys: Set<String>) { Task { await SkyModel.shared.refresh(force: true) } }
    func handle(url: URL) {}
    func runTests(_ check: (Bool, String) -> Void) { SkyTests.run(check) }
}

@_cdecl("bunnModule")
public func bunnModule() -> UnsafeMutableRawPointer {
    MainActor.assumeIsolated { Unmanaged.passRetained(SkyModule() as AnyObject).toOpaque() }
}

/// Everything the page shows, read when the app opens or the page appears: no timers. The moon, sun and showers are computed;
/// only tonight's forecast (through Bunnweather) and the aurora index (NOAA, cached 3 hours) use the network.
@MainActor @Observable final class SkyModel {
    static let shared = SkyModel()
    static let notifyKey = "sky.notify", auroraKey = "sky.aurora"
    static let kpKey = "sky.kp", kpAtKey = "sky.kpAt", lastKey = "sky.last"
    private static let kpURL = URL(string: "https://services.swpc.noaa.gov/products/noaa-planetary-k-index-forecast.json")!

    private(set) var place: BunnPlace?
    private(set) var light: SkyLight?
    private(set) var rating: SkyRating?
    private(set) var maxKp: Double?
    private(set) var shower: SkyShower.Next?
    private(set) var loading = false

    @ObservationIgnored private let store = Bunn.defaults(for: "sky")
    // The bare .build binary has no bundle, and UNUserNotificationCenter crashes without one.
    private static var center: UNUserNotificationCenter? { Bundle.main.bundleIdentifier == nil ? nil : .current() }

    var notify: Bool { store.bool(forKey: Self.notifyKey) }
    var aurora: Bool { store.object(forKey: Self.auroraKey) as? Bool ?? true }
    var needed: Int? { place.flatMap { SkyAurora.needed(lat: $0.lat) } }
    var auroraLevel: SkyAurora.Level? {
        guard aurora, let n = needed, let k = maxKp else { return nil }
        return SkyAurora.level(maxKp: k, needed: n)
    }
    var zone: TimeZone { place?.timezone.flatMap(TimeZone.init(identifier:)) ?? .current }

    func setNotify(_ on: Bool) {
        store.set(on, forKey: Self.notifyKey)
        if on { Self.center?.requestAuthorization(options: [.alert, .sound]) { _, _ in } }
        Task { await refresh(force: true) }
    }
    func setAurora(_ on: Bool) { store.set(on, forKey: Self.auroraKey); Task { await refresh(force: true) } }

    func stop() {
        guard let c = Self.center else { return }
        c.getPendingNotificationRequests { reqs in c.removePendingNotificationRequests(withIdentifiers: reqs.map(\.identifier).filter { $0.hasPrefix("sky.") }) }
    }

    /// "Tonight" for the forecast: 23:00 today, or now when it is already later than that or the small hours.
    static func tonight(_ now: Date, tz: TimeZone) -> Date {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = tz
        let h = cal.component(.hour, from: now)
        if h >= 23 || h < 4 { return now }
        return cal.date(bySettingHour: 23, minute: 0, second: 0, of: now) ?? now
    }

    /// Reads the place from Bunnweather and rebuilds everything. Skips the work when it ran in the last 20 minutes, unless forced.
    func refresh(force: Bool = false) async {
        let now = Date()
        if !force, place != nil, now.timeIntervalSince(Date(timeIntervalSince1970: store.double(forKey: Self.lastKey))) < 20 * 60 { return }
        guard !loading else { return }
        guard let p = Bunn.places?.currentPlace ?? Bunn.places?.here else { place = nil; return }
        loading = true; defer { loading = false }
        place = p
        let tz = zone
        light = SkyLight.on(now, tz: tz, lat: p.lat, lon: p.lon)
        shower = SkyShower.next(from: now)

        // tonight and the next two nights, for the rating and the notifications
        var ratings: [(night: Date, rating: SkyRating?)] = []
        for i in 0..<3 {
            let base = now.addingTimeInterval(Double(i) * 86400)
            let t = Self.tonight(base, tz: tz)
            let w = await Bunn.places?.weather(lat: p.lat, lon: p.lon, at: t)
            ratings.append((base, SkyRating.rate(symbol: w?.symbol, illumination: SkyMoon.illumination(SkyMoon.phase(t)))))
        }
        rating = ratings.first?.rating
        maxKp = aurora && needed != nil ? await kp(now) : nil
        store.set(now.timeIntervalSince1970, forKey: Self.lastKey)

        publish(place: p, now: now)
        schedule(ratings, tz: tz, place: p)
    }

    /// The NOAA forecast, from the cache when it is under 3 hours old. Nil when offline and nothing is cached.
    private func kp(_ now: Date) async -> Double? {
        var data = store.data(forKey: Self.kpKey)
        if data == nil || now.timeIntervalSince1970 - store.double(forKey: Self.kpAtKey) > 3 * 3600 {
            var req = URLRequest(url: Self.kpURL, timeoutInterval: 15)
            req.setValue("Bunnsky", forHTTPHeaderField: "User-Agent")
            if let (d, r) = try? await URLSession.shared.data(for: req), (r as? HTTPURLResponse)?.statusCode == 200, SkyAurora.maxKp(d, from: now) != nil {
                data = d; store.set(d, forKey: Self.kpKey); store.set(now.timeIntervalSince1970, forKey: Self.kpAtKey)
            }
        }
        return data.flatMap { SkyAurora.maxKp($0, from: now) }
    }

    /// The widget file, and a widget reload.
    private func publish(place p: BunnPlace, now: Date) {
        SkyFeed(updated: now, place: p.name, verdict: rating?.verdict ?? "Open Bunnsky for tonight's sky", good: rating?.isGood ?? false,
                sunset: light?.sunset, goldenStart: light?.goldenEveningStart, shower: shower.map(SkyShower.line)).write()
        WidgetCenter.shared.reloadTimelines(ofKind: "app.bunnsuite.sky")
    }

    /// One "look up" notification 45 minutes after sunset on each of the next three nights that are good, replacing the old ones.
    private func schedule(_ nights: [(night: Date, rating: SkyRating?)], tz: TimeZone, place p: BunnPlace) {
        guard let c = Self.center else { return }
        var requests: [UNNotificationRequest] = []
        if notify {
            for (i, n) in nights.enumerated() {
                guard let r = n.rating, r.isGood, let l = SkyLight.on(n.night, tz: tz, lat: p.lat, lon: p.lon) else { continue }
                let when = l.sunset.addingTimeInterval(45 * 60)
                guard when > Date() else { continue }
                let content = UNMutableNotificationContent()
                content.title = "🌙 Look up tonight"
                content.body = r.verdict + " · " + SkyMoon.name(SkyMoon.phase(when))
                content.sound = .default
                let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: when)
                requests.append(UNNotificationRequest(identifier: "sky.night.\(i)", content: content, trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)))
            }
        }
        // remove first, then add inside the callback: the removal is asynchronous and must not take the new ones with it
        c.getPendingNotificationRequests { reqs in
            c.removePendingNotificationRequests(withIdentifiers: reqs.map(\.identifier).filter { $0.hasPrefix("sky.") })
            for r in requests { c.add(r) }
        }
    }
}
