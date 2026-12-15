import SwiftUI
import UserNotifications

/// An app the store downloads (Bunntravel, Bunnshare, later ones). Its dylib exports `bunnModule`,
/// a C function returning a retained instance of a class that conforms to this.
/// shortcut: plugins use @testable import BunnKit, upgrade to a public API if third parties ever write apps.
@MainActor public protocol SuiteModule: AnyObject {
    /// Rail id, `bunnsuite://<id>` host and catalog id. Keeps the old SuiteApp raw value so saved data and links still work.
    var id: String { get }
    var title: String { get }
    var symbol: String { get }
    func root() -> AnyView
    /// Row in the menu bar pop-up; nil when the app has nothing to say.
    func peekRow(_ palette: Palette) -> AnyView?
    /// Mark in the menu bar label (a problem on the pinned trip, an unread photo); nil when quiet.
    func labelMark() -> AnyView?
    func settingsCard(_ palette: Palette) -> AnyView?
    /// Once after loading: plan background work, refresh feeds. Never prompts.
    func launch() async
    /// The menu bar pop-up opened.
    func menuOpened()
    /// Removed in the store: stop timers, alerts and network until the next launch.
    func stop()
    func handle(url: URL)
    func runTests(_ check: (Bool, String) -> Void)

    // Since 1.2. All have default implementations.
    /// The menu bar label. Only one app draws it (Bunnweather); the core adds every app's `labelMark` after it.
    func menuLabel() -> AnyView?
    /// The whole menu bar pop-up, for the app that owns its look (Bunnweather's sky). The core supplies the rows of the
    /// other apps and the footer through `extras`; an app that returns nil leaves the pop-up to the core.
    func menuPanel(_ extras: MenuExtras) -> AnyView?
    /// Shown full width under the Settings cards, nil for none.
    func settingsFooter(_ palette: Palette) -> AnyView?
    /// True when the app's page follows the system light/dark setting (Bunnweather's sky); others are dark.
    var followsSystemAppearance: Bool { get }
    /// A notification was tapped or one of its buttons pressed. Return true when this app handled it.
    func notificationTapped(_ info: [AnyHashable: Any], action: String) -> Bool
    /// Keys in this app's `Bunn.defaults(for:)` that stay on this Mac and never sync (caches, de-dupe state, "here"). A key ending
    /// in "|" is a prefix. Since 1.3.
    var localKeys: Set<String> { get }
    /// Sync wrote these keys into this app's `Bunn.defaults(for:)` from another Mac; re-read whatever was loaded once at launch.
    /// `@AppStorage` views update on their own. Since 1.3.
    func dataChanged(_ keys: Set<String>)
    /// The app's logo bunny: the store tile and the header of its page (the rail keeps `symbol`). nil = the plain white bunny. Since 1.5.
    var mascot: Mascot? { get }
}

public extension SuiteModule {
    func menuLabel() -> AnyView? { nil }
    func menuPanel(_ extras: MenuExtras) -> AnyView? { nil }
    func settingsFooter(_ palette: Palette) -> AnyView? { nil }
    var followsSystemAppearance: Bool { false }
    func notificationTapped(_ info: [AnyHashable: Any], action: String) -> Bool { false }
    var localKeys: Set<String> { [] }
    func dataChanged(_ keys: Set<String>) {}
    var mascot: Mascot? { nil }
}

/// What the core hands an app that draws the whole menu bar pop-up. Since 1.2.
public struct MenuExtras {
    /// The peek row of one app (empty when it has nothing to say).
    public var peek: @MainActor (_ app: String, _ palette: Palette) -> AnyView
    /// The peek rows of every app except `app` (the one that has the top of the pop-up).
    public var others: @MainActor (_ except: String, _ palette: Palette) -> AnyView
    /// "Open Bunnsuite", an optional note such as "Updated 14:02", and "Quit".
    public var footer: @MainActor (_ palette: Palette, _ note: String?) -> AnyView
    public init(peek: @escaping @MainActor (String, Palette) -> AnyView, others: @escaping @MainActor (String, Palette) -> AnyView,
                footer: @escaping @MainActor (Palette, String?) -> AnyView) {
        self.peek = peek; self.others = others; self.footer = footer
    }
}
