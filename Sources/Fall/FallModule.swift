import SwiftUI
import BunnSDK

/// Bunnfall as a downloadable app: things falling over the desktop, in click-through windows drawn by Core Animation's emitters.
@MainActor final class FallModule: SuiteModule {
    let id = "fall", title = "Bunnfall", symbol = "snowflake"
    static let logo = Mascot(breed: "white", wear: ["earmuffs", "scarf"])
    var mascot: Mascot? { Self.logo }
    func root() -> AnyView { AnyView(FallRoot()) }
    func peekRow(_ palette: Palette) -> AnyView? { AnyView(FallPeekRow(palette: palette)) }
    func labelMark() -> AnyView? { nil }
    func settingsCard(_ palette: Palette) -> AnyView? { nil }
    var localKeys: Set<String> { FallData.local }
    func launch() async { FallController.shared.start() }
    func menuOpened() {}
    func stop() { FallController.shared.stop() }
    func dataChanged(_ keys: Set<String>) { FallController.shared.refresh() }
    /// `bunnsuite://fall/toggle` (from the widget or Control Center) flips it; `bunnsuite://fall` just opens the page.
    func handle(url: URL) { if url.pathComponents.contains("toggle") { FallData.store.set(!FallData.store.bool(forKey: FallData.Key.on), forKey: FallData.Key.on) } }
    func runTests(_ check: (Bool, String) -> Void) { FallTests.run(check) }
}

@_cdecl("bunnModule")
public func bunnModule() -> UnsafeMutableRawPointer {
    MainActor.assumeIsolated { Unmanaged.passRetained(FallModule() as AnyObject).toOpaque() }
}
