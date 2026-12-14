import SwiftUI
import AppKit

/// True while a Bunnsuite window can actually be seen. Clock and Commute stop their work when it is false,
/// so a hidden or covered window costs nothing.
@MainActor @Observable
public final class SuiteVisibility {
    public private(set) var visible = true
    @ObservationIgnored private var tokens: [NSObjectProtocol] = []

    public init() {
        let nc = NotificationCenter.default
        for name in [NSWindow.didChangeOcclusionStateNotification, NSWindow.didMiniaturizeNotification,
                     NSWindow.didDeminiaturizeNotification, NSApplication.didHideNotification, NSApplication.didUnhideNotification] {
            tokens.append(nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.update() }
            })
        }
    }

    private func update() {
        // The menu bar popover is a window too; only a window that can be main counts.
        let now = !NSApp.isHidden && NSApp.windows.contains { $0.canBecomeMain && $0.occlusionState.contains(.visible) && !$0.isMiniaturized }
        if now != visible { visible = now }
    }
}
