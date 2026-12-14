import UserNotifications
import BunnSDK

/// The app's one notification delegate. Every app's categories are merged here (macOS keeps a single set) and a tap goes to
/// the apps in turn until one handles it. Replaces Bunnclock being the delegate for everyone.
final class NoteRouter: NSObject, UNUserNotificationCenterDelegate {
    @MainActor static let shared = NoteRouter()
    @MainActor private var categories = Set<UNNotificationCategory>()
    // The bare .build binary has no bundle, and UNUserNotificationCenter crashes without one.
    private static var center: UNUserNotificationCenter? { Bundle.main.bundleIdentifier == nil ? nil : .current() }

    @MainActor func install() { Self.center?.delegate = self }

    @MainActor func register(_ more: Set<UNNotificationCategory>) {
        categories.formUnion(more)
        Self.center?.setNotificationCategories(categories)
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler done: @escaping () -> Void) {
        let info = response.notification.request.content.userInfo, action = response.actionIdentifier
        Task { @MainActor in
            for m in ModuleRegistry.shared.modules where m.notificationTapped(info, action: action) { break }
            done()
        }
    }
}
