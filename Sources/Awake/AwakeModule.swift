import SwiftUI
import IOKit.pwr_mgt
import BunnSDK

/// Bunnawake: a coffee bunny that keeps the Mac awake for a while, until you stop it, or until an app quits.
@MainActor final class AwakeModule: SuiteModule {
    let id = "awake", title = "Bunnawake", symbol = "cup.and.saucer.fill"
    static let logo = Mascot(breed: "brown", wear: ["cocoa"])
    var mascot: Mascot? { Self.logo }
    func root() -> AnyView { AnyView(AwakeRoot()) }
    func peekRow(_ palette: Palette) -> AnyView? { AnyView(AwakePeekRow(palette: palette)) }
    func labelMark() -> AnyView? { AnyView(AwakeMark()) }
    func settingsCard(_ palette: Palette) -> AnyView? { nil }
    var localKeys: Set<String> { AwakeData.local }
    func launch() async { AwakeController.shared.restore() }
    func menuOpened() {}
    /// Quit or uninstall: let go of the hold but keep the end time, so a relaunch picks it up again.
    func stop() { AwakeController.shared.release() }
    func dataChanged(_ keys: Set<String>) {}
    /// `bunnsuite://awake/toggle` flips it; `bunnsuite://awake` just opens the page.
    func handle(url: URL) { if url.pathComponents.contains("toggle") { AwakeController.shared.toggle() } }
    func runTests(_ check: (Bool, String) -> Void) { AwakeController.runTests(check) }
}

@_cdecl("bunnModule")
public func bunnModule() -> UnsafeMutableRawPointer {
    MainActor.assumeIsolated { Unmanaged.passRetained(AwakeModule() as AnyObject).toOpaque() }
}

/// Settings. How long and the screen choice sync; whether this Mac is awake right now stays on it.
enum AwakeData {
    static let store = Bunn.defaults(for: "awake")
    static let local: Set<String> = [Key.until, Key.app, Key.appName]
    enum Key {
        static let minutes = "awake.minutes"   // 0 means until I stop it
        static let screen = "awake.screen"
        static let until = "awake.until", app = "awake.app", appName = "awake.appName"
    }
    static let choices: [(id: Int, label: String)] = [(30, "30 min"), (60, "1 hour"), (180, "3 hours"), (0, "Until I stop")]
}

/// Holds one IOKit power assertion. No timers: a single sleeping task ends it, and app quits arrive as a workspace notification.
@MainActor @Observable final class AwakeController {
    static let shared = AwakeController()
    /// nil when off; `.distantFuture` when it runs until stopped or until `appName` quits.
    private(set) var until: Date?
    private(set) var appName: String?
    var isOn: Bool { until != nil }

    @ObservationIgnored private var assertion: IOPMAssertionID = 0
    @ObservationIgnored private var end: Task<Void, Never>?
    @ObservationIgnored private var quitWatch: NSObjectProtocol?
    private let store = AwakeData.store

    /// At launch: carry on if the last run had not ended yet.
    func restore() {
        let t = store.double(forKey: AwakeData.Key.until)
        guard t > Date().timeIntervalSince1970 else { clearStored(); return }
        begin(until: Date(timeIntervalSince1970: t), appID: store.string(forKey: AwakeData.Key.app), appName: store.string(forKey: AwakeData.Key.appName))
    }

    /// Start with the chosen length (0 = until stopped).
    func start(minutes: Int) {
        begin(until: minutes > 0 ? Date().addingTimeInterval(Double(minutes) * 60) : .distantFuture, appID: nil, appName: nil)
    }

    /// Stay awake until this app quits.
    func start(untilQuit app: NSRunningApplication) {
        guard let bid = app.bundleIdentifier else { return }
        begin(until: .distantFuture, appID: bid, appName: app.localizedName ?? bid)
    }

    func toggle() { isOn ? stop() : start(minutes: store.object(forKey: AwakeData.Key.minutes) as? Int ?? 60) }

    func stop() { release(); until = nil; appName = nil; clearStored() }

    /// The screen choice changed while on: take a new assertion of the other kind, same end.
    func screenChanged() {
        guard let u = until else { return }
        begin(until: u, appID: store.string(forKey: AwakeData.Key.app), appName: appName)
    }

    func release() {
        if assertion != 0 { IOPMAssertionRelease(assertion); assertion = 0 }
        end?.cancel(); end = nil
        if let q = quitWatch { NSWorkspace.shared.notificationCenter.removeObserver(q); quitWatch = nil }
    }

    private func begin(until u: Date, appID: String?, appName name: String?) {
        release()
        if let appID, NSRunningApplication.runningApplications(withBundleIdentifier: appID).isEmpty { stop(); return }   // already gone
        let type = (store.bool(forKey: AwakeData.Key.screen) ? kIOPMAssertPreventUserIdleDisplaySleep : kIOPMAssertPreventUserIdleSystemSleep) as CFString
        guard IOPMAssertionCreateWithName(type, IOPMAssertionLevel(kIOPMAssertionLevelOn), "Bunnawake is keeping your Mac awake" as CFString, &assertion) == kIOReturnSuccess else {
            stop(); return
        }
        until = u; appName = name
        store.set(u.timeIntervalSince1970, forKey: AwakeData.Key.until)
        store.set(appID, forKey: AwakeData.Key.app)
        store.set(name, forKey: AwakeData.Key.appName)
        if u != .distantFuture {
            end = Task { [weak self] in
                try? await Task.sleep(for: .seconds(max(0, u.timeIntervalSinceNow)))   // continuous clock: still ends right after a lid-closed sleep
                if !Task.isCancelled { self?.stop() }
            }
        }
        if let appID {
            quitWatch = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { note in
                let gone = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier
                guard gone == appID else { return }
                MainActor.assumeIsolated { AwakeController.shared.stop() }
            }
        }
    }

    private func clearStored() {
        for k in [AwakeData.Key.until, AwakeData.Key.app, AwakeData.Key.appName] { store.removeObject(forKey: k) }
    }

    /// Self-test: a hold is taken and given back, a stale end time is not restored, an app that is not running ends it at once.
    static func runTests(_ check: (Bool, String) -> Void) {
        let c = AwakeController()
        c.start(minutes: 1)
        check(c.isOn && c.assertion != 0, "awake: start takes a power assertion")
        check(abs((c.until ?? .distantPast).timeIntervalSinceNow - 60) < 5, "awake: 1 minute ends in about 60 s")
        c.stop()
        check(!c.isOn && c.assertion == 0, "awake: stop releases it")
        c.store.set(Date().addingTimeInterval(-10).timeIntervalSince1970, forKey: AwakeData.Key.until)
        c.restore()
        check(!c.isOn && c.store.object(forKey: AwakeData.Key.until) == nil, "awake: a past end time is not restored")
        c.begin(until: .distantFuture, appID: "app.bunnsuite.test.not-running", appName: "Nothing")
        check(!c.isOn && c.assertion == 0, "awake: an app that is not running ends it at once")
    }
}
