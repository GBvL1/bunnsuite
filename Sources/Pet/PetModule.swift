import SwiftUI
import BunnSDK

/// Bunnpet: a little bunny that lives on your desktop, hops along the Dock and the tops of your windows, naps when you do.
@MainActor final class PetModule: SuiteModule {
    let id = "pet", title = "Bunnpet", symbol = "pawprint.fill"
    static let logo = Mascot(breed: "lop", wear: ["scarf"])
    var mascot: Mascot? { Self.logo }
    func root() -> AnyView { AnyView(PetRoot()) }
    func peekRow(_ palette: Palette) -> AnyView? { AnyView(PetPeekRow(palette: palette)) }
    func labelMark() -> AnyView? { nil }
    func settingsCard(_ palette: Palette) -> AnyView? { nil }
    var localKeys: Set<String> { PetData.local }
    func launch() async { PetController.shared.start() }
    func menuOpened() {}
    func stop() { PetController.shared.stop() }
    func dataChanged(_ keys: Set<String>) { PetController.shared.refresh() }
    func handle(url: URL) {}
    func runTests(_ check: (Bool, String) -> Void) { PetTests.run(check) }
}

@_cdecl("bunnModule")
public func bunnModule() -> UnsafeMutableRawPointer {
    MainActor.assumeIsolated { Unmanaged.passRetained(PetModule() as AnyObject).toOpaque() }
}
