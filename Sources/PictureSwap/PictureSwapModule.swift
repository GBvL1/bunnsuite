import SwiftUI
import BunnSDK

/// Bunnshare as a downloadable app.
@MainActor final class PictureSwapModule: SuiteModule {
    let id = "pictureSwap", title = "Bunnshare", symbol = "photo.on.rectangle.angled"
    static let logo = Mascot(breed: "lop", wear: ["loveLetter"])
    var mascot: Mascot? { Self.logo }
    func root() -> AnyView { AnyView(PictureSwapRoot()) }
    func peekRow(_ palette: Palette) -> AnyView? { AnyView(SharePeekRow(palette: palette)) }
    func labelMark() -> AnyView? {
        ShareInbox.shared.unread ? AnyView(Image(systemName: "circle.fill").font(.system(size: 5)).accessibilityLabel("New photo from your partner")) : nil
    }
    func settingsCard(_ palette: Palette) -> AnyView? { AnyView(ShareSettingsCard(pal: palette)) }
    func launch() async { await ShareInbox.shared.refresh() }
    func menuOpened() { Task { await ShareInbox.shared.refresh() } }
    func stop() { ShareInbox.shared.reset() }
    func handle(url: URL) {}
    func runTests(_ check: (Bool, String) -> Void) {
        // Exercises the SDK across the library boundary (layout of its views and palette), the part an SDK update could break.
        let pal = Palette.make(.night, .clear)
        let img = ImageRenderer(content: Card(title: "x", symbol: "star", palette: pal) { BunnyView(pose: .leap, wear: [.tuxedo]).frame(width: 40, height: 48) }.frame(width: 200, height: 120)).nsImage
        check(img != nil && pal.isLight == false, "\(id): SDK views render")
        PictureSwapTests.run()
    }
}

@_cdecl("bunnModule")
public func bunnModule() -> UnsafeMutableRawPointer {
    MainActor.assumeIsolated { Unmanaged.passRetained(PictureSwapModule() as AnyObject).toOpaque() }
}

struct ShareSettingsCard: View {
    var pal: Palette
    var body: some View {
        Card(title: "Bunnshare", symbol: "photo.on.rectangle.angled", palette: pal) {
            SettingsNote(text: Pairing.code.map { "Connected\(Pairing.partnerName.map { " with \($0)" } ?? "") with code \(Pairing.display($0)). Disconnect from the Bunnshare tab." } ?? "Not connected yet. Pair from the Bunnshare tab.", palette: pal)
        }
    }
}
