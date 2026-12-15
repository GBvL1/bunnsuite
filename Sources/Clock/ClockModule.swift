import SwiftUI
import BunnSDK

/// Bunnclock as a standard app: preinstalled, never removed, updated on its own from the store.
@MainActor final class ClockModule: SuiteModule {
    let id = "clock", title = "Bunnclock", symbol = "timer"
    static let logo = Mascot(breed: "grey", wear: ["alarmClock"])
    var mascot: Mascot? { Self.logo }
    var localKeys: Set<String> { ClockData.local }
    func dataChanged(_ keys: Set<String>) { ClockStore.shared.reloadFromStore() }
    init() { Bunn.timers = ClockStore.shared }
    func root() -> AnyView { AnyView(ClockRoot()) }
    func peekRow(_ palette: Palette) -> AnyView? { AnyView(ClockPeekRow(palette: palette)) }
    func labelMark() -> AnyView? { nil }   // the minutes join the temperature text through `Bunn.timers.labelMinutes`
    func settingsCard(_ palette: Palette) -> AnyView? { AnyView(ClockSettingsCard(pal: palette)) }
    func launch() async { ClockStore.shared.launch() }
    func menuOpened() {}
    func stop() {}
    func handle(url: URL) { ClockStore.shared.handle(url) }
    func notificationTapped(_ info: [AnyHashable: Any], action: String) -> Bool {
        guard let id = info["id"] as? String, UUID(uuidString: id) != nil else { return false }
        ClockStore.shared.noteAction(action, id: id)
        return true
    }
    func runTests(_ check: (Bool, String) -> Void) { ClockTests.run() }
}

extension ClockStore: TimerService {
    func addTimer(_ seconds: TimeInterval, label: String) { add(seconds, label: label) }
    func refresh() { publish() }
    var labelMinutes: Int? { ClockMark.minutes(on: true) }
}

@_cdecl("bunnModule")
public func bunnModule() -> UnsafeMutableRawPointer {
    MainActor.assumeIsolated { Unmanaged.passRetained(ClockModule() as AnyObject).toOpaque() }
}

/// The Bunnclock card in Settings.
struct ClockSettingsCard: View {
    var pal: Palette
    @AppStorage("clockZones", store: ClockData.store) private var clockZones = ""
    @AppStorage("clockLabelMark", store: ClockData.store) private var clockMark = false

    var body: some View {
        Card(title: "Bunnclock", symbol: "timer", palette: pal) {
            SettingsNote(text: "A timer, focus round or alarm within the hour gets a row in the menu bar panel and the Bunnclock widget.", palette: pal)
            BunnyToggle(isOn: $clockMark, title: "Timer in the menu bar", subtitle: "Shows the minutes left next to the temperature while a timer or focus round runs.")
                .onChange(of: clockMark) { ClockStore.shared.refreshLabel() }
            SettingsNote(text: clockZones.isEmpty ? "No extra time zones." : "Extra time zones are shown under the clock.", palette: pal)
            Button("Remove extra time zones") { clockZones = "" }.buttonStyle(BunnyButtonStyle()).disabled(clockZones.isEmpty)
        }
    }
}
