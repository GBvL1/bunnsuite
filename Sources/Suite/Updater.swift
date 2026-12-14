import SwiftUI
import Sparkle

/// Updates Bunnsuite itself (the core, SDK and bundled apps) with Sparkle: a signed appcast on GitHub Pages, the app zip on
/// the GitHub release. Apps from the store update separately (Store.swift). Only an installed .app checks; the bare
/// `.build/Bunnsuite` dev binary has no bundle to replace.
@MainActor final class CoreUpdater {
    static let shared = CoreUpdater()
    private let controller: SPUStandardUpdaterController?

    private init() {
        controller = Bundle.main.bundleURL.pathExtension == "app"
            ? SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil) : nil
    }

    func check() { controller?.checkForUpdates(nil) }
    /// Sparkle's own switch: daily checks, installed at the user's OK.
    var automatic: Bool {
        get { controller?.updater.automaticallyChecksForUpdates ?? false }
        set { controller?.updater.automaticallyChecksForUpdates = newValue }
    }
}
