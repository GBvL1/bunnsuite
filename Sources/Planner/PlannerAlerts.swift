import Foundation
import UserNotifications
import BunnSDK

/// "Time to leave" notifications for events that have a place. Scheduled with the system, so they still fire when
/// Bunnsuite is quit; re-planned each time the event list or its forecast changes. Off unless switched on in Settings.
@MainActor
enum PlannerAlerts {
    // The bare .build binary has no bundle, and UNUserNotificationCenter crashes without one.
    private static var center: UNUserNotificationCenter? { Bundle.main.bundleIdentifier == nil ? nil : .current() }
    private static var planned = Set<String>()

    static func askPermission() { center?.requestAuthorization(options: [.alert, .sound]) { _, _ in } }

    static func plan(_ events: [PlannerEvent], weather: [String: EventWeather], now: Date = Date()) {
        guard let center else { return }
        let on = UserDefaults.standard.bool(forKey: PlannerSettings.leaveKey)
        let alerts = on ? Planner.leaveAlerts(events, now: now, lead: PlannerSettings.lead) : []
        let ids = Set(alerts.map { "planner.leave.\($0.id)" })
        center.removePendingNotificationRequests(withIdentifiers: Array(planned.subtracting(ids)))
        planned = ids
        for a in alerts {
            let c = UNMutableNotificationContent()
            c.title = "Time to leave for \(a.title)"
            let w = weather[a.id].map { " · \(Int($0.temp.rounded()))°" } ?? ""
            c.body = "\(a.place)\(w). Starts in \(PlannerSettings.lead) min."
            c.sound = .default
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, a.fire.timeIntervalSince(now)), repeats: false)
            center.add(UNNotificationRequest(identifier: "planner.leave.\(a.id)", content: c, trigger: trigger))
        }
    }
}
