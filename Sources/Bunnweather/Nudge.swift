import Foundation
import UserNotifications

/// Opt-in "rain is coming" notification for the selected place.
enum Nudge {
    static let key = "rainNudges"
    // The bare .build binary has no bundle, and UNUserNotificationCenter crashes without one.
    private static var center: UNUserNotificationCenter? {
        Bundle.main.bundleIdentifier == nil ? nil : .current()
    }

    static func askPermission() {
        center?.requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    static func rain(_ r: WeatherResult, at p: Place) {
        guard UserDefaults.standard.bool(forKey: key), let center else { return }
        stopsSoon(r, at: p, center)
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
        center.add(UNNotificationRequest(identifier: p.id, content: content, trigger: nil))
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
        center.add(UNNotificationRequest(identifier: k, content: content, trigger: nil))
    }
}
