import Foundation
import BunnSDK

/// `.build/Bunnsuite --selftest` — no XCTest without Xcode.
enum SelfTest {
    static func check(_ ok: Bool, _ what: String) {
        if !ok { print("FAIL: \(what)"); exit(1) }
    }

    static func run() {
        Bunn.check = check
        check(Uninstall.leftovers.allSatisfy { $0.path.contains("app.bunnsuite") || $0.path.hasSuffix("Application Support/Bunnsuite") }, "uninstall only touches Bunnsuite's own folders")
        check(UpgradeNote.oldApps.keys.allSatisfy { $0 != "app.bunnsuite" }, "upgrade never targets itself")
        let builtIn = ["weather", "planner", "clock"], all = builtIn + ["commute", "pictureSwap"]   // the rail logic is pure; fixed ids keep it independent of what loaded
        check(RailOrder.resolve("", available: all) == all, "default rail order")
        check(RailOrder.resolve("clock,weather,clock,nope", available: all).prefix(2) == ["clock", "weather"] && Set(RailOrder.resolve("clock,weather", available: all)) == Set(all) && RailOrder.resolve("clock,weather,clock", available: all).count == all.count, "saved rail order: no dupes, none lost")
        check(RailOrder.resolve("commute,clock", available: builtIn) == ["clock", "weather", "planner"], "rail drops an app that is no longer installed")
        check(RailOrder.move(all, from: 0, to: 2) == ["planner", "clock", "weather", "commute", "pictureSwap"], "rail move down")
        check(RailOrder.move(all, from: 3, to: 1)[1] == "commute" && RailOrder.move(all, from: 3, to: 1).first == "weather", "rail move up")
        check(Suite.host(URL(string: "bunnsuite://Weather?place=x")!) == "weather", "suite links name the app, any case")
        check(Suite.host(URL(string: "https://store")!) == nil && Suite.host(URL(string: "bunnsuite://Store")!) == "store", "suite links ignore other URLs")
        StoreTests.run()
        // Downloaded apps run their own checks when one is installed or listed in BUNN_PLUGINS (a folder of unpacked apps).
        MainActor.assumeIsolated { ModuleRegistry.shared.runAllTests() }
        print("selftest ok")
    }
}
