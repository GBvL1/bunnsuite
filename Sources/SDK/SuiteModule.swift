import SwiftUI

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
}
