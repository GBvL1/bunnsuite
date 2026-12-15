import AppKit
import IOKit.ps
import WidgetKit
import BunnSDK

/// Owns the click-through windows, one per display, and decides when to rest.
/// Reacts to notifications only (settings change, screens change, sleep, lock, power mode, battery, a schedule edge): no polling.
/// Auto looks at the weather every half hour, and only while something needs it.
@MainActor final class FallController {
    static let shared = FallController()
    private var screens: [CGDirectDisplayID: FallScreen] = [:]
    private let piles = FallPiles()
    private let bunny = FallBunny()
    private var tokens: [NSObjectProtocol] = []
    private var powerSource: CFRunLoopSource?
    private var asleep = false, locked = false
    private var power = (level: 100, onBattery: false)
    private var weather: FallWeather?
    private var autoKind: FallKind?
    private var autoTask: Task<Void, Never>?
    private var scheduleTask: Task<Void, Never>?
    private var signature = ""
    private(set) var started = false

    /// What the page and the menu row show: what is falling right now, and why not.
    private(set) var status = "Off"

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
        piles.onCover = { [weak self] cover in self?.cover(cover) }
        watchPower()
        refresh()
    }

    /// Removed in the store, or the app is quitting: nothing stays on the desktop.
    func stop() {
        tokens.forEach { NotificationCenter.default.removeObserver($0); NSWorkspace.shared.notificationCenter.removeObserver($0) }
        tokens = []; started = false
        if let src = powerSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), src, .defaultMode); powerSource = nil }
        autoTask?.cancel(); autoTask = nil; scheduleTask?.cancel(); scheduleTask = nil
        tearDown()
    }

    // MARK: Battery (a notification, not a timer)

    private func watchPower() {
        readPower()
        let src = IOPSNotificationCreateRunLoopSource({ _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { FallController.shared.powerChanged() } }
        }, nil).takeRetainedValue()
        CFRunLoopAddSource(CFRunLoopGetMain(), src, .defaultMode)
        powerSource = src
    }

    private func readPower() {
        let info = IOPSCopyPowerSourcesInfo().takeRetainedValue()
        let list = IOPSCopyPowerSourcesList(info).takeRetainedValue() as Array
        for ps in list {
            guard let d = IOPSGetPowerSourceDescription(info, ps)?.takeUnretainedValue() as? [String: Any],
                  let cap = d[kIOPSCurrentCapacityKey] as? Int else { continue }
            power = (cap, (d[kIOPSPowerSourceStateKey] as? String) == kIOPSBatteryPowerValue)
            return
        }
        power = (100, false)   // a desktop Mac: no battery
    }

    private func verdict(_ s: FallSettings) -> FallBattery.Verdict {
        FallBattery.verdict(mode: s.battery, level: power.level, onBattery: power.onBattery, threshold: s.batteryLevel)
    }

    private func powerChanged() {
        let s = FallSettings.load(), before = verdict(s)
        readPower()
        if verdict(s) != before { signature = ""; refresh() }
    }

    // MARK: Window level

    /// Behind: just above the desktop icons, so every window covers the snow. In front: above everything, the menu bar included.
    static func level(behind: Bool) -> NSWindow.Level {
        behind ? NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1) : .statusBar
    }

    // MARK: Deciding

    /// The particle kind now, nil = at rest. `why` is the reason it rests (for the status line).
    func decide(_ s: FallSettings, now: Date = Date()) -> (kind: ParticleKind?, why: String?) {
        guard s.on else { return (nil, "Off") }
        if asleep { return (nil, "Resting while the screen sleeps") }
        if locked { return (nil, "Resting while locked") }
        if !FallSchedule.active(s, at: now, snowing: weather?.snowing ?? false) { return (nil, "Resting by your schedule") }
        if verdict(s) == .stop { return (nil, "Resting, the battery is low") }
        let k = s.kind == .auto ? autoKind : s.kind
        guard let p = k?.particle else { return (nil, s.kind == .auto ? "Auto: nothing falls right now" : "Resting") }
        return (p, nil)
    }

    /// 1 grows piles, 0 none (not snowing outside), negative melts (above freezing). Only Auto with realistic piles follows the weather.
    func pileGrow(_ s: FallSettings) -> CGFloat {
        guard s.kind == .auto, s.realPiles, let w = weather else { return 1 }
        if let t = w.temp, t > 1 { return -0.4 }
        return w.snowing || autoKind != .snow ? 1 : 0
    }

    private func look(_ s: FallSettings, _ kind: ParticleKind, _ e: FallScreen) -> ParticleLook? {
        e.covered ? nil : FallLook.make(s, kind: kind, weather: weather, fewer: verdict(s) == .fewer, area: e.screen.frame.width * e.screen.frame.height)
    }

    func refresh() {
        let s = FallSettings.load()
        let needsWeather = s.on && (s.kind == .auto || s.schedule == 3)
        if needsWeather { startAuto() } else { autoTask?.cancel(); autoTask = nil }
        planSchedule(s)
        let (pk, why) = decide(s)
        writeFeed(s, pk)
        guard let kind = pk else { status = why ?? "Resting"; signature = ""; tearDown(); return }
        let list = s.allScreens ? NSScreen.screens : Array(NSScreen.screens.prefix(1))
        let grow = pileGrow(s)
        let sig = "\(s)|\(kind)|\(list.map(\.frame))|\(list.map(\.visibleFrame))|\(verdict(s))|\(grow)|\(weather?.precip ?? -1)|\(weather?.wind ?? -1)|\(weather?.windFrom ?? -1)"
        guard sig != signature else { return }
        signature = sig
        var keep = Set<CGDirectDisplayID>(), live: [FallScreen] = []
        for sc in list {
            guard let id = sc.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID else { continue }
            keep.insert(id)
            let entry = screens[id] ?? make(for: sc, id: id)
            screens[id] = entry
            entry.screen = sc
            entry.window.setFrame(sc.frame, display: false)
            entry.window.level = Self.level(behind: s.behind)
            entry.canvas.floor = max(0, sc.visibleFrame.minY - sc.frame.minY)   // snow stops at the Dock
            entry.canvas.show(look(s, kind, entry))
            if entry.covered { entry.window.orderOut(nil) } else { entry.window.orderFrontRegardless() }
            live.append(entry)
        }
        for (id, e) in screens where !keep.contains(id) { e.window.orderOut(nil); screens[id] = nil }
        piles.run(screens: live, kind: kind, settings: s, grow: grow)
        bunny.update(screen: live.first, settings: s, kind: kind)
        status = s.kind == .auto ? "Auto: \(kind.label.lowercased())" : kind.label
    }

    /// The widget and Control Center read this; it only changes when what falls changes.
    private var lastFeed = ""
    private func writeFeed(_ s: FallSettings, _ k: ParticleKind?) {
        let sig = "\(s.on)|\(k?.rawValue ?? "")|\(s.behind)"
        guard sig != lastFeed else { return }
        lastFeed = sig
        FallFeed(updated: Date(), on: s.on, kind: k?.rawValue ?? s.kind.rawValue, label: k?.label ?? s.kind.label,
                 reason: s.kind == .auto ? "Auto" : nil, behind: s.behind).write()
        WidgetCenter.shared.reloadTimelines(ofKind: "app.bunnsuite.fall")
    }

    /// A screen is covered (behind: a window fills it) or in full screen: its snow rests until it is free again.
    private func cover(_ ids: Set<CGDirectDisplayID>) {
        let s = FallSettings.load()
        guard let kind = decide(s).kind else { return }
        for (id, e) in screens {
            let was = e.covered
            e.covered = ids.contains(id)
            guard was != e.covered else { continue }
            e.canvas.show(look(s, kind, e))
            if e.covered { e.window.orderOut(nil) } else { e.window.orderFrontRegardless() }
        }
    }

    private func make(for sc: NSScreen, id: CGDirectDisplayID) -> FallScreen {
        let w = NSWindow(contentRect: sc.frame, styleMask: .borderless, backing: .buffered, defer: false)
        w.isOpaque = false; w.backgroundColor = .clear; w.hasShadow = false
        w.ignoresMouseEvents = true                       // clicks and drags go straight through
        w.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        w.isReleasedWhenClosed = false
        let c = ParticleCanvas(frame: NSRect(origin: .zero, size: sc.frame.size))
        w.contentView = c
        return FallScreen(id: id, screen: sc, window: w, canvas: c)
    }

    private func tearDown() {
        piles.stop(); bunny.stop()
        for (_, e) in screens { e.canvas.show(nil); e.pile.path = nil; e.window.orderOut(nil) }
        screens = [:]
    }

    // MARK: Schedule edges (one timer to the next change, none when only the weather decides)

    private func planSchedule(_ s: FallSettings) {
        scheduleTask?.cancel(); scheduleTask = nil
        guard s.on, let next = FallSchedule.nextChange(s, after: Date()) else { return }
        scheduleTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(1, next.timeIntervalSinceNow)))
            guard !Task.isCancelled else { return }
            self?.signature = ""; self?.refresh()
        }
    }

    // MARK: Auto

    private func startAuto() {
        guard autoTask == nil else { return }
        autoTask = Task { [weak self] in
            while !Task.isCancelled {
                let (w, lat) = await Self.readWeather()
                guard let self, !Task.isCancelled else { return }
                let s = FallSettings.load(), cal = Calendar.current, now = Date()
                let pick = FallAuto.pick(symbol: w?.symbol, month: cal.component(.month, from: now), lat: lat, day: cal.component(.day, from: now), hour: cal.component(.hour, from: now), s: s)
                if pick != self.autoKind || w != self.weather { self.autoKind = pick; self.weather = w; self.signature = ""; self.refresh() }
                try? await Task.sleep(for: .seconds(1800))
            }
        }
    }

    static func readWeather() async -> (FallWeather?, Double) {
        guard let p = Bunn.host.here else { return (nil, 59) }
        let w = await Bunn.host.weather(lat: p.lat, lon: p.lon, at: Date())
        return (w.map { FallWeather(symbol: $0.symbol, temp: $0.temp, wind: $0.wind, windFrom: $0.windFrom, precip: $0.precip) }, p.lat)
    }

    /// For the page: what Auto picks now.
    static func resolveAuto() async -> FallKind? {
        let (w, lat) = await readWeather(), cal = Calendar.current, now = Date()
        return FallAuto.pick(symbol: w?.symbol, month: cal.component(.month, from: now), lat: lat, day: cal.component(.day, from: now), hour: cal.component(.hour, from: now), s: FallSettings.load())
    }
}
