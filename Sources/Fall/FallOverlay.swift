import AppKit
import BunnSDK

/// Owns the click-through windows, one per display, and decides when to rest.
/// Reacts to notifications only (settings change, screens change, sleep, lock, power mode): no timer of its own except Auto's half-hourly weather look.
@MainActor final class FallController {
    static let shared = FallController()
    private var wins: [CGDirectDisplayID: (window: NSWindow, canvas: FallCanvas)] = [:]
    private let piles = FallPiles()
    private var tokens: [NSObjectProtocol] = []
    private var asleep = false, locked = false
    private var autoKind: FallKind?
    private var autoTask: Task<Void, Never>?
    private var signature = ""
    private(set) var started = false

    func start() {
        guard !started else { return }
        started = true
        let nc = NotificationCenter.default, ws = NSWorkspace.shared.notificationCenter
        func watch(_ c: NotificationCenter, _ n: Notification.Name, object: Any? = nil, _ f: @escaping @MainActor (FallController) -> Void) {
            tokens.append(c.addObserver(forName: n, object: object, queue: .main) { [weak self] _ in MainActor.assumeIsolated { if let self { f(self) } } })
        }
        watch(nc, UserDefaults.didChangeNotification, object: FallData.store) { $0.refresh() }
        watch(nc, NSApplication.didChangeScreenParametersNotification) { $0.signature = ""; $0.refresh() }
        watch(nc, .NSProcessInfoPowerStateDidChange) { $0.signature = ""; $0.refresh() }
        watch(ws, NSWorkspace.screensDidSleepNotification) { $0.asleep = true; $0.refresh() }
        watch(ws, NSWorkspace.screensDidWakeNotification) { $0.asleep = false; $0.refresh() }
        watch(ws, NSWorkspace.sessionDidResignActiveNotification) { $0.locked = true; $0.refresh() }
        watch(ws, NSWorkspace.sessionDidBecomeActiveNotification) { $0.locked = false; $0.refresh() }
        refresh()
    }

    /// Removed in the store, or the app is quitting: nothing stays on the desktop.
    func stop() {
        tokens.forEach { NotificationCenter.default.removeObserver($0); NSWorkspace.shared.notificationCenter.removeObserver($0) }
        tokens = []; started = false
        autoTask?.cancel(); autoTask = nil
        tearDown()
    }

    /// Behind: just above the desktop icons, so every window covers the snow. In front: above everything, the menu bar included.
    static func level(behind: Bool) -> NSWindow.Level {
        behind ? NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1) : .statusBar
    }

    /// What falls right now (nil = at rest).
    func effective(_ s: FallSettings) -> FallKind? { s.kind == .auto ? autoKind : s.kind }

    func refresh() {
        let s = FallSettings.load()
        let live = s.on && !asleep && !locked
        if s.on && s.kind == .auto { startAuto() } else { autoTask?.cancel(); autoTask = nil }
        guard live, let kind = effective(s) else { signature = ""; tearDown(); return }
        let screens = s.allScreens ? NSScreen.screens : Array(NSScreen.screens.prefix(1))
        let sig = "\(s)|\(kind)|\(screens.map(\.frame))"
        guard sig != signature else { return }
        signature = sig
        var keep = Set<CGDirectDisplayID>(), list: [(id: CGDirectDisplayID, screen: NSScreen, canvas: FallCanvas)] = []
        for sc in screens {
            guard let id = sc.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID else { continue }
            keep.insert(id)
            let entry = wins[id] ?? make(for: sc)
            wins[id] = entry
            entry.window.setFrame(sc.frame, display: false)
            entry.window.level = Self.level(behind: s.behind)
            entry.canvas.apply(kind: kind, settings: s)
            entry.window.orderFrontRegardless()
            list.append((id, sc, entry.canvas))
        }
        for (id, e) in wins where !keep.contains(id) { e.window.orderOut(nil); wins[id] = nil }
        piles.run(canvases: list, kind: kind, settings: s)
    }

    private func make(for sc: NSScreen) -> (window: NSWindow, canvas: FallCanvas) {
        let w = NSWindow(contentRect: sc.frame, styleMask: .borderless, backing: .buffered, defer: false)
        w.isOpaque = false; w.backgroundColor = .clear; w.hasShadow = false
        w.ignoresMouseEvents = true                       // clicks and drags go straight through
        w.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        w.isReleasedWhenClosed = false
        let c = FallCanvas(frame: NSRect(origin: .zero, size: sc.frame.size))
        w.contentView = c
        return (w, c)
    }

    private func tearDown() {
        piles.stop()
        for (_, e) in wins { e.canvas.apply(kind: nil, settings: FallSettings()); e.window.orderOut(nil) }
        wins = [:]
    }

    // MARK: Auto

    private func startAuto() {
        guard autoTask == nil else { return }
        autoTask = Task { [weak self] in
            while !Task.isCancelled {
                let pick = await Self.resolveAuto()
                guard let self, !Task.isCancelled else { return }
                if pick != self.autoKind { self.autoKind = pick; self.signature = ""; self.refresh() }
                try? await Task.sleep(for: .seconds(1800))
            }
        }
    }

    static func resolveAuto() async -> FallKind? {
        var symbol: String?, lat = 59.0
        if let p = Bunn.host.here {
            lat = p.lat
            symbol = await Bunn.host.weather(lat: p.lat, lon: p.lon, at: Date())?.symbol
        }
        return FallAuto.pick(symbol: symbol, month: Calendar.current.component(.month, from: Date()), lat: lat)
    }
}
