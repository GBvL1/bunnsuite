import SwiftUI
import UserNotifications
import BunnSDK

/// Bunntravel as a downloadable app: everything the core needs from it, behind `SuiteModule`.
@MainActor final class CommuteModule: SuiteModule {
    let id = "commute", title = "Bunntravel", symbol = "tram.fill"
    static let logo = Mascot(breed: "fawn", wear: ["ticket"])
    var mascot: Mascot? { Self.logo }
    func root() -> AnyView { AnyView(CommuteRoot()) }
    func peekRow(_ palette: Palette) -> AnyView? { AnyView(CommutePeekRow(palette: palette)) }
    func labelMark() -> AnyView? {
        CommuteMark.needsAttention ? AnyView(Image(systemName: "tram.fill").accessibilityLabel("Your pinned trip has a problem")) : nil
    }
    func settingsCard(_ palette: Palette) -> AnyView? { AnyView(CommuteSettingsCard(pal: palette)) }
    var localKeys: Set<String> { CommuteData.local }
    func launch() async { CommuteBackground.plan() }
    func menuOpened() { CommutePeekRow.opened() }
    func stop() { CommuteBackground.cancel(); CommuteAlerts.cancelAll() }
    func dataChanged(_ keys: Set<String>) { CommuteModel.shared.reloadFromStore(); CommuteBackground.plan() }
    func handle(url: URL) {
        if url.pathComponents.contains("trip"), let r = TripRequest.parse(url) { CommuteModel.shared.pendingTrip = r }
    }
    func runTests(_ check: (Bool, String) -> Void) {
        // Exercises the SDK across the library boundary (layout of its views and palette), the part an SDK update could break.
        let pal = Palette.make(.night, .clear)
        let img = ImageRenderer(content: Card(title: "x", symbol: "star", palette: pal) { BunnyView(pose: .leap, wear: [.tuxedo]).frame(width: 40, height: 48) }.frame(width: 200, height: 120)).nsImage
        check(img != nil && pal.isLight == false, "\(id): SDK views render")
        CommuteTests.run()
        let today0 = Calendar.current.startOfDay(for: Date())
        func hr(_ h: Int, _ sym: String) -> WidgetFeed.Hour { .init(time: today0.addingTimeInterval(Double(h) * 3600), temp: 5, symbol: sym, label: "", isDay: true, high: 6, low: 2) }
        let wet = WidgetFeed(place: "x", fahrenheit: false, updated: today0, verdict: "", hours: [hr(7, "sun.max.fill"), hr(8, "cloud.rain.fill"), hr(11, "sun.max.fill")])
        check(CommuteAlerts.wetAround(wet, today0.addingTimeInterval(8 * 3600)) && !CommuteAlerts.wetAround(wet, today0.addingTimeInterval(11 * 3600)), "commute: wet walk detected from the feed")
    }
}

@_cdecl("bunnModule")
public func bunnModule() -> UnsafeMutableRawPointer {
    MainActor.assumeIsolated { Unmanaged.passRetained(CommuteModule() as AnyObject).toOpaque() }
}

/// The Bunntravel card in Settings.
struct CommuteSettingsCard: View {
    var pal: Palette
    @AppStorage(CommuteSettings.pinnedKey, store: CommuteData.store) private var pinnedTrip = ""
    @AppStorage(CommuteSettings.fromKey, store: CommuteData.store) private var hourFrom = 6
    @AppStorage(CommuteSettings.toKey, store: CommuteData.store) private var hourTo = 19
    @AppStorage(CommuteSettings.weekdaysKey, store: CommuteData.store) private var weekdaysOnly = true
    @AppStorage(CommuteSettings.alwaysKey, store: CommuteData.store) private var alwaysOn = false
    @AppStorage(CommuteSettings.walkKey, store: CommuteData.store) private var walkMin = 5
    @AppStorage(CommuteSettings.leaveKey, store: CommuteData.store) private var leaveAlert = false
    @AppStorage(CommuteSettings.delayKey, store: CommuteData.store) private var delayAlert = false

    var body: some View {
        let model = CommuteModel.shared
        Card(title: "Bunntravel", symbol: "tram.fill", palette: pal) {
            SettingsNote(text: "The pinned stop or trip gets a row in the menu bar panel, the Bunntravel widget and the alerts below. Departures refresh only while the tab is showing, or in the hours you pick here.", palette: pal)
            let pinnedName = model.stops.first { "stop:\($0.id)" == pinnedTrip }?.name ?? model.trips.first { "trip:\($0.id.uuidString)" == pinnedTrip }?.title
            Label(pinnedName.map { "Pinned: \($0)" } ?? "Nothing pinned. Pin a stop or trip from its card in the Bunntravel tab.", systemImage: pinnedName == nil ? "pin.slash" : "pin.fill")
                .font(.callout.weight(.medium)).foregroundStyle(pinnedName == nil ? pal.inkSoft : Palette.gold)
            if pinnedName != nil {
                BunnyToggle(isOn: $alwaysOn, title: "Follow it all day")
                if !alwaysOn {
                    SettingsRow(title: "From") { BunnyStepper(value: $hourFrom, in: 0...23) { "\($0):00" } }
                    SettingsRow(title: "Until") { BunnyStepper(value: $hourTo, in: 0...23) { "\($0):00" } }
                    BunnyToggle(isOn: $weekdaysOnly, title: "Weekdays only")
                }
                SettingsRow(title: "Walk to the stop") { BunnyStepper(value: $walkMin, in: 0...30) { "\($0) min" } }
                BunnyToggle(isOn: $leaveAlert, title: "“Leave now” alert", subtitle: "Sent even if Bunnsuite is closed.")
                    .onChange(of: leaveAlert) { _, on in if on { CommuteAlerts.askPermission() } }
                BunnyToggle(isOn: $delayAlert, title: "Delay and cancellation alerts", subtitle: "Checked in the background while Bunnsuite is open.")
                    .onChange(of: delayAlert) { _, on in if on { CommuteAlerts.askPermission() } }
            }
        }
        .animation(.spring(duration: 0.32, bounce: 0.2), value: alwaysOn)
        .onChange(of: pinnedTrip) { CommuteBackground.plan(); CommuteModel.shared.publish(); Task { await CommuteModel.shared.refreshPinned() } }
        .onChange(of: hourFrom) { CommuteBackground.plan() }
        .onChange(of: hourTo) { CommuteBackground.plan() }
        .onChange(of: weekdaysOnly) { CommuteBackground.plan() }
        .onChange(of: alwaysOn) { CommuteBackground.plan() }
    }
}
