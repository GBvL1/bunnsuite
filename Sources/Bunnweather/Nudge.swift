import Foundation
import UserNotifications
import BunnSDK

/// Opt-in "rain is coming" notification for the selected place.
enum Nudge {
    static let key = "rainNudges"
    // The bare .build binary has no bundle, and UNUserNotificationCenter crashes without one.
    private static var center: UNUserNotificationCenter? {
        Bundle.main.bundleIdentifier == nil ? nil : .current()
    }

    static let briefingKey = "morningBriefing"
    static let briefingTimeKey = "briefingMinutes"   // minutes after midnight, default 07:00
    static let eveningKey = "eveningNote", eveningTimeKey = "eveningMinutes"   // default 20:00
    static let category = "bunnweather.forecast", openAction = "bunnweather.open"
    private static var last: (r: WeatherResult, place: Place)?

    /// A notification that opens this place's forecast: tapping it or its "Open forecast" button.
    private static func tag(_ c: UNMutableNotificationContent, _ p: Place) {
        c.userInfo = ["place": p.id]; c.categoryIdentifier = category
    }
    static func openURL(place id: String) -> URL? {
        var u = URLComponents(); u.scheme = "bunnsuite"; u.host = "weather"; u.queryItems = [.init(name: "place", value: id)]
        return u.url
    }

    /// Remembers the newest forecast and (re)plans tomorrow's briefing. The system delivers it even if the app has quit,
    /// with the text from the last refresh.
    static func briefing(_ r: WeatherResult, at p: Place) { last = (r, p); schedule() }
    static func reschedule() { schedule() }

    private static func schedule() {
        guard let center else { return }
        center.removePendingNotificationRequests(withIdentifiers: ["briefing", "evening"])
        scheduleEvening(center)
        guard UserDefaults.standard.bool(forKey: briefingKey), let l = last else { return }
        let minutes = UserDefaults.standard.object(forKey: briefingTimeKey) as? Int ?? 420
        let cal = Calendar.current
        guard let fire = cal.nextDate(after: Date(), matching: DateComponents(hour: minutes / 60, minute: minutes % 60), matchingPolicy: .nextTime),
              let text = briefingText(l.r.forecast, tz: l.r.timezone, place: l.place.name, fire: fire) else { return }
        let content = UNMutableNotificationContent()
        let events = MainActor.assumeIsolated { CalendarStore.shared.briefingLine(on: fire) }   // always called on the main thread
        content.title = text.title; content.body = text.body + (events.map { " \($0)" } ?? ""); content.sound = .default
        tag(content, l.place)
        let trigger = UNCalendarNotificationTrigger(dateMatching: cal.dateComponents([.year, .month, .day, .hour, .minute], from: fire), repeats: false)
        center.add(UNNotificationRequest(identifier: "briefing", content: content, trigger: trigger))
    }

    private static func scheduleEvening(_ center: UNUserNotificationCenter) {
        guard UserDefaults.standard.bool(forKey: eveningKey), let l = last else { return }
        let minutes = UserDefaults.standard.object(forKey: eveningTimeKey) as? Int ?? 1200
        let cal = Calendar.current
        guard let fire = cal.nextDate(after: Date(), matching: DateComponents(hour: minutes / 60, minute: minutes % 60), matchingPolicy: .nextTime),
              let text = eveningText(l.r.forecast, tz: l.r.timezone, place: l.place.name, fire: fire, fahrenheit: Units.fahrenheit) else { return }
        let content = UNMutableNotificationContent()
        content.title = text.title; content.body = text.body; content.sound = .default
        tag(content, l.place)
        let trigger = UNCalendarNotificationTrigger(dateMatching: cal.dateComponents([.year, .month, .day, .hour, .minute], from: fire), repeats: false)
        center.add(UNNotificationRequest(identifier: "evening", content: content, trigger: trigger))
    }

    /// "Tomorrow: 8° colder, rain" built from the day after `fire` against the day of `fire`; nil without both days.
    static func eveningText(_ f: Forecast, tz: TimeZone, place: String, fire: Date, fahrenheit: Bool) -> (title: String, body: String)? {
        var cal = Calendar.current; cal.timeZone = tz
        guard let i = f.daily.firstIndex(where: { cal.isDate($0.date, inSameDayAs: fire) }), f.daily.indices.contains(i + 1) else { return nil }
        let today = f.daily[i], d = f.daily[i + 1]
        let diff = (d.high.mean - today.high.mean) * (fahrenheit ? 1.8 : 1)
        var parts = [abs(diff) < 1.5 ? "About the same as today" : "\(Int(abs(diff).rounded()))° \(diff > 0 ? "warmer" : "colder")"]
        parts.append("\(d.condition.label.lowercased()), \(deg(d.high.mean)) / \(deg(d.low.mean))")
        switch d.condition {
        case .rain, .storm: parts.append("take an umbrella")
        case .snow: parts.append("boots and a warm scarf")
        default: if d.low.mean < 2 { parts.append("wear a scarf") } else if diff < -4 { parts.append("take a jacket") }
        }
        return ("Tomorrow · \(place)", parts.joined(separator: " · "))
    }

    /// One short paragraph for the day the notification lands on, from the daily forecast.
    static func briefingText(_ f: Forecast, tz: TimeZone, place: String, fire: Date) -> (title: String, body: String)? {
        var cal = Calendar.current; cal.timeZone = tz
        guard let d = f.daily.first(where: { cal.isDate($0.date, inSameDayAs: fire) }) else { return nil }
        var parts = ["\(d.condition.label), \(deg(d.high.mean)) / \(deg(d.low.mean))."]
        if let p = d.precipProb?.mean, p >= 50 { parts.append("\(Int(p.rounded()))% chance of \(d.condition == .snow ? "snow" : "rain").") }
        switch d.condition {
        case .rain, .storm: parts.append("Bring an umbrella.")
        case .snow: parts.append("Boots and a warm scarf.")
        case .fog: parts.append("Foggy, wear something bright.")
        default: parts.append(d.low.mean + Outfit.comfort < 2 ? "Scarf weather." : d.high.mean + Outfit.comfort >= 22 ? "Light clothes." : "A jacket will do.")
        }
        return ("Good morning · \(place)", parts.joined(separator: " "))
    }

    static func askPermission() {
        center?.requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    static func rain(_ r: WeatherResult, at p: Place) {
        guard UserDefaults.standard.bool(forKey: key), let center else { return }
        stopsSoon(r, at: p, center)
        warn(r, at: p, center)
        // The radar nowcast knows better than the hourly forecast when it is there.
        guard let when = r.nowcast.map({ $0.rainStart(Date()) }) ?? Outfit.rainSoon(r.forecast) else { return }
        // Once per rain: a forecast that slides by an hour or two must not nag again.
        var sent = UserDefaults.standard.dictionary(forKey: "nudged") as? [String: Double] ?? [:]
        if let last = sent[p.id], abs(when.timeIntervalSince1970 - last) < 3 * 3600 { return }
        sent[p.id] = when.timeIntervalSince1970
        UserDefaults.standard.set(sent, forKey: "nudged")
        let content = UNMutableNotificationContent()
        content.title = "Rain around \(clock(when, r.timezone)) in \(p.name)"
        content.body = "Bunny says take the umbrella ☂️"
        content.sound = .default
        tag(content, p)
        center.add(UNNotificationRequest(identifier: p.id, content: content, trigger: nil))
    }

    /// A new diary badge, only for people who already switched weather alerts on.
    static func badge(_ e: DiaryEntry) {
        guard UserDefaults.standard.bool(forKey: key), let center else { return }
        let c = UNMutableNotificationContent()
        c.title = "Bunny's diary: \(e.title)"; c.body = e.place; c.sound = .default
        center.add(UNNotificationRequest(identifier: "diary-\(e.id)", content: c, trigger: nil))
    }

    /// A yellow-or-worse warning that is active or starts within a day, once each.
    private static func warn(_ r: WeatherResult, at p: Place, _ center: UNUserNotificationCenter) {
        let now = Date()
        var seen = UserDefaults.standard.stringArray(forKey: "nudgedWarnings") ?? []
        for w in r.warnings where w.level >= .yellow && !seen.contains(w.id) && (w.start ?? now) <= now.addingTimeInterval(24 * 3600) {
            seen.append(w.id)
            let content = UNMutableNotificationContent()
            content.title = "\(w.level.label): \(w.title) in \(p.name)"
            content.body = w.detail.isEmpty ? "From \(w.source)." : String(w.detail.prefix(160))
            content.sound = .default
            tag(content, p)
            center.add(UNNotificationRequest(identifier: w.id, content: content, trigger: nil))
        }
        UserDefaults.standard.set(Array(seen.suffix(200)), forKey: "nudgedWarnings")
    }

    /// "Rain stops" within the hour, once per rain.
    private static func stopsSoon(_ r: WeatherResult, at p: Place, _ center: UNUserNotificationCenter) {
        let now = Date()
        guard let stop = r.nowcast?.rainStop(now), stop.timeIntervalSince(now) <= 3600 else { return }
        var sent = UserDefaults.standard.dictionary(forKey: "nudged") as? [String: Double] ?? [:]
        let k = p.id + "|stop"
        if let last = sent[k], abs(stop.timeIntervalSince1970 - last) < 3 * 3600 { return }
        sent[k] = stop.timeIntervalSince1970
        UserDefaults.standard.set(sent, forKey: "nudged")
        let content = UNMutableNotificationContent()
        content.title = "Rain stops around \(clock(stop, r.timezone)) in \(p.name)"
        content.body = "Bunny is waiting by the door 🐰"
        content.sound = .default
        tag(content, p)
        center.add(UNNotificationRequest(identifier: k, content: content, trigger: nil))
    }
}
