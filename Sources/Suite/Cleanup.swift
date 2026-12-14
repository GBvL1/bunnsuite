import SwiftUI
import AppKit
import UserNotifications
import BunnSDK

/// Moving things to the Trash and unregistering widgets, shared by the upgrade cleanup and the uninstaller.
/// Everything goes to the Trash, never `rm`, so it can be put back.
enum Cleanup {
    static var home: URL { URL(fileURLWithPath: NSHomeDirectory()) }
    static func lib(_ path: String) -> URL { home.appendingPathComponent("Library/\(path)") }

    /// Moves to the Trash. Falls back to Finder's own recycle (asks for a password if the app is in /Applications and not ours).
    @discardableResult
    static func trash(_ url: URL) -> Bool {
        guard FileManager.default.fileExists(atPath: url.path) else { return false }
        if (try? FileManager.default.trashItem(at: url, resultingItemURL: nil)) != nil { return true }
        NSWorkspace.shared.recycle([url]) { _, _ in }
        return true
    }

    /// Takes the app's widget extensions out of the widget gallery.
    static func unregisterWidgets(in app: URL) {
        let plugins = app.appendingPathComponent("Contents/PlugIns")
        for appex in (try? FileManager.default.contentsOfDirectory(at: plugins, includingPropertiesForKeys: nil)) ?? [] where appex.pathExtension == "appex" {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/pluginkit")
            p.arguments = ["-r", appex.path]
            try? p.run(); p.waitUntilExit()
        }
    }

    static func quit(bundleID: String) {
        for r in NSRunningApplication.runningApplications(withBundleIdentifier: bundleID) { r.terminate() }
    }

    static func installed(_ bundleID: String) -> [URL] {
        NSWorkspace.shared.urlsForApplications(withBundleIdentifier: bundleID).filter { $0.standardizedFileURL != Bundle.main.bundleURL.standardizedFileURL }
    }
}

/// First launch of Bunnsuite: the old standalone Bunnweather and PictureSwap are replaced by this app.
@MainActor @Observable
final class UpgradeNote {
    static let doneKey = "upgradedFromOldApps"
    nonisolated static let oldApps = ["app.bunnweather": "Bunnweather", "local.pictureswap": "PictureSwap"]
    var text: String?

    func runOnce() {
        guard Bundle.main.bundleIdentifier != nil, !UserDefaults.standard.bool(forKey: Self.doneKey) else { return }
        UserDefaults.standard.set(true, forKey: Self.doneKey)
        var moved: [String] = []
        for (id, name) in Self.oldApps {
            let apps = Cleanup.installed(id)
            if !apps.isEmpty { Cleanup.quit(bundleID: id) }
            for app in apps { Cleanup.unregisterWidgets(in: app); if Cleanup.trash(app) { moved.append(name) } }
        }
        // Old settings and data. Bunnsuite starts fresh (decision: no settings migration).
        let hadPrefs = UserDefaults.standard.persistentDomain(forName: "app.bunnweather") != nil
        UserDefaults.standard.removePersistentDomain(forName: "app.bunnweather")
        for url in [Cleanup.lib("Application Support/Bunnweather"), Cleanup.lib("Group Containers/29M965633W.pictureswap")] where Cleanup.trash(url) {
            if !moved.contains("old data") { moved.append("old data") }
        }
        if hadPrefs && !moved.contains("old data") { moved.append("old data") }
        guard !moved.isEmpty else { return }
        text = "Moved the old \(moved.joined(separator: ", ")) to the Trash. Bunnsuite replaces them."
    }
}

/// "Uninstall Bunnsuite…" in Settings.
enum Uninstall {
    /// Everything the app leaves behind, apart from the app itself.
    static var leftovers: [URL] {
        [Cleanup.lib("Application Support/Bunnsuite"), Cleanup.lib("Caches/app.bunnsuite"),
         Cleanup.lib("Containers/app.bunnsuite.widget"), Cleanup.lib("HTTPStorages/app.bunnsuite"),
         Cleanup.lib("Saved Application State/app.bunnsuite.savedState")]
    }

    @MainActor static func run() {
        guard let id = Bundle.main.bundleIdentifier else { return }   // never from the bare dev binary
        UNUserNotificationCenter.current().removeAllPendingNotificationRequests()
        UNUserNotificationCenter.current().removeAllDeliveredNotifications()
        Cleanup.unregisterWidgets(in: Bundle.main.bundleURL)
        leftovers.forEach { Cleanup.trash($0) }
        Cleanup.trash(Bundle.main.bundleURL)
        // Last, and then exit without a normal quit, which could write the preferences back.
        UserDefaults.standard.removePersistentDomain(forName: id)
        UserDefaults.standard.synchronize()
        Cleanup.trash(Cleanup.lib("Preferences/\(id).plist"))
        // Each app's own settings domain (app.bunnsuite.<app>): its plist is rewritten from memory unless removed first.
        for name in ((try? FileManager.default.contentsOfDirectory(atPath: Cleanup.lib("Preferences").path)) ?? []) where name.hasPrefix("app.bunnsuite.") && name.hasSuffix(".plist") {
            UserDefaults.standard.removePersistentDomain(forName: String(name.dropLast(6)))
            Cleanup.trash(Cleanup.lib("Preferences/\(name)"))
        }
        exit(0)
    }
}
