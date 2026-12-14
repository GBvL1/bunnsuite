import Foundation
import UserNotifications
@testable import BunnKit

/// "Leave now" and delay alerts for the pinned stop or trip. The leave alert is scheduled with the system, so it still
/// fires if Bunnsuite is quit; the text comes from the last refresh.
@MainActor
enum CommuteAlerts {
    // The bare .build binary has no bundle, and UNUserNotificationCenter crashes without one.
    private static var center: UNUserNotificationCenter? { Bundle.main.bundleIdentifier == nil ? nil : .current() }
    private static let lastKey = "commute.lastAlert"

    /// The app was removed in the store: nothing more may fire.
    static func cancelAll() { center?.removePendingNotificationRequests(withIdentifiers: ["commute.leave", "commute.delay"]) }

    static func askPermission() { center?.requestAuthorization(options: [.alert, .sound]) { _, _ in } }

    static func evaluate(_ model: CommuteModel, now: Date = Date()) {
        guard let center else { return }
        let d = UserDefaults.standard
        center.removePendingNotificationRequests(withIdentifiers: ["commute.leave"])
        guard CommuteSettings.inWindow(now), let section = model.sections(limit: 3, now: now).first else { return }
        let walk = Double(CommuteSettings.walkMin) * 60
        let live = section.rows.filter { !$0.cancelled }

        if d.bool(forKey: CommuteSettings.leaveKey), let next = live.first(where: { $0.when.addingTimeInterval(-walk) > now.addingTimeInterval(5) }) {
            let c = UNMutableNotificationContent()
            c.title = "Leave now · \(section.title)"
            c.body = body(next) + (CommuteSettings.walkMin > 0 ? " (\(CommuteSettings.walkMin) min walk)" : "")
                + (WidgetFeed.load().map { wetAround($0, next.when.addingTimeInterval(-walk)) } == true ? " · take an umbrella" : "")
            c.sound = .default
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, next.when.addingTimeInterval(-walk).timeIntervalSince(now)), repeats: false)
            center.add(UNNotificationRequest(identifier: "commute.leave", content: c, trigger: trigger))
        }

        // Delay alert: the first departure you could still catch, once per departure and state.
        if d.bool(forKey: CommuteSettings.delayKey), let r = section.rows.first(where: { $0.when.addingTimeInterval(-walk) > now }),
           r.cancelled || r.delay >= 5 {
            let key = "\(Int(r.when.timeIntervalSince1970 - Double(r.delay) * 60))-\(r.badge)-\(r.cancelled)-\(r.delay >= 10 ? 10 : 5)"
            guard d.string(forKey: lastKey) != key else { return }
            d.set(key, forKey: lastKey)
            let c = UNMutableNotificationContent()
            c.title = r.cancelled ? "Cancelled · \(section.title)" : "Running late · \(section.title)"
            c.body = r.cancelled ? "\(body(r)) is cancelled." : "\(body(r)) is \(r.delay) min late."
            c.sound = .default
            center.add(UNNotificationRequest(identifier: "commute.delay", content: c, trigger: nil))
        }
    }

    /// Whether the widget feed's hour at `t` (or the next one) is rain, snow or thunder: the walk to the stop will be wet.
    nonisolated static func wetAround(_ feed: WidgetFeed, _ t: Date) -> Bool {
        feed.hours.filter { $0.time > t.addingTimeInterval(-3600) && $0.time <= t.addingTimeInterval(3600) }
            .contains { h in ["rain", "snow", "bolt", "drizzle"].contains { h.symbol.contains($0) } }
    }

    private static func body(_ r: TravelFeed.Row) -> String {
        let when = r.when.formatted(date: .omitted, time: .shortened)
        if let end = r.end { return "\(when) → \(end.formatted(date: .omitted, time: .shortened))" + (r.badge.isEmpty ? "" : " on \(r.badge)") }
        return "\(r.badge) \(r.title.isEmpty ? "" : "to \(r.title) ")at \(when)".trimmingCharacters(in: .whitespaces)
    }
}

/// One coalesced system activity for the pinned item: every ~3 min inside the commute window, and a single wake-up
/// to the next window start outside it. Nothing runs when nothing is pinned.
@MainActor
enum CommuteBackground {
    private static var activity: NSBackgroundActivityScheduler?

    static func cancel() { activity?.invalidate(); activity = nil }

    static func plan(now: Date = Date()) {
        activity?.invalidate(); activity = nil
        guard Bundle.main.bundleIdentifier != nil, CommuteModel.shared.pinned != nil else { return }
        let a = NSBackgroundActivityScheduler(identifier: "app.bunnsuite.commute")
        if CommuteSettings.inWindow(now) { a.interval = 180; a.tolerance = 60 }
        else if let next = CommuteSettings.nextWindowStart(after: now) { a.interval = max(60, next.timeIntervalSince(now)); a.tolerance = 60 }
        else { return }
        a.repeats = false
        a.qualityOfService = .utility
        a.schedule { done in
            Task { @MainActor in
                if CommuteSettings.inWindow() { await CommuteModel.shared.refreshPinned() }
                plan()
                done(.finished)
            }
        }
        activity = a
    }
}
