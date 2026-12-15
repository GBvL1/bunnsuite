import AppKit
import SwiftUI
import QuartzCore
import BunnSDK

/// What the page and the menu row say about the bunny. Kept apart from the controller so only the text is observed.
@MainActor @Observable final class PetStatus {
    static let shared = PetStatus()
    var text = "Off"
}

/// A tiny window that takes clicks, only over the bunny. Everything else on the desktop stays click-through.
private final class PetClickView: NSView {
    var onClick: () -> Void = {}
    override func mouseDown(with event: NSEvent) { onClick() }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
}

/// The bunny on the desktop. One click-through window over one display holds one layer; every move is a Core Animation keyframe
/// that the WindowServer plays, so nothing runs in this process while it hops, sits or sleeps. The only waking up is a short task
/// between moves (15 to 60 s), a 3 second look at its window while it is perched, and a mouse-move listener while it naps.
@MainActor final class PetController {
    static let shared = PetController()

    private var settings = PetData.Settings()
    private var window: NSWindow?
    private let root = CALayer()
    private let sprite = CALayer()
    private var carrotLayer: CALayer?
    private var panel: NSPanel?
    private var screen: NSScreen?
    private var task: Task<Void, Never>?
    private var tokens: [(NotificationCenter, NSObjectProtocol)] = []
    private var wakeMonitor: Any?
    private var cache: [String: CGImage] = [:]
    private var spot = PetSpot(surface: 0, x: 200, y: 0)
    private var carrot: (x: CGFloat, born: Date)?
    private var napping = false, screenAsleep = false, locked = false
    private var rng = SystemRandomNumberGenerator()

    private var width: CGFloat { PetData.widths[settings.size] }
    private var height: CGFloat { width * 1.2 }
    private var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    // MARK: Lifecycle

    func start() {
        guard tokens.isEmpty else { refresh(); return }
        let nc = NotificationCenter.default, ws = NSWorkspace.shared.notificationCenter
        func watch(_ c: NotificationCenter, _ n: Notification.Name, _ f: @escaping @MainActor (PetController) -> Void) {
            tokens.append((c, c.addObserver(forName: n, object: nil, queue: .main) { _ in MainActor.assumeIsolated { f(PetController.shared) } }))
        }
        watch(nc, NSApplication.didChangeScreenParametersNotification) { $0.screen = nil; $0.refresh() }
        watch(nc, .NSProcessInfoPowerStateDidChange) { $0.refresh() }
        watch(ws, NSWorkspace.screensDidSleepNotification) { $0.screenAsleep = true; $0.refresh() }
        watch(ws, NSWorkspace.screensDidWakeNotification) { $0.screenAsleep = false; $0.refresh() }
        watch(ws, NSWorkspace.sessionDidResignActiveNotification) { $0.locked = true; $0.refresh() }
        watch(ws, NSWorkspace.sessionDidBecomeActiveNotification) { $0.locked = false; $0.refresh() }
        refresh()
    }

    func stop() {
        for (c, t) in tokens { c.removeObserver(t) }
        tokens = []
        rest("Off")
        panel?.close(); panel = nil
        window?.close(); window = nil; screen = nil
    }

    /// Settings changed (or the screens did): bring everything in line, and start moving if it should.
    func refresh() {
        let new = PetData.Settings.load()
        let lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        guard new.on, !screenAsleep, !locked, !lowPower, let sc = pickScreen(new.display) else {
            settings = new
            rest(new.on ? "Resting" : "Off")
            return
        }
        let same = new == settings && window != nil && (task != nil || napping)
        settings = new
        if same { return }
        if window == nil || screen !== sc { buildWindow(on: sc) }
        sprite.bounds = CGRect(x: 0, y: 0, width: width, height: height)
        cache = [:]
        showLook(pose: .sit, left: false)
        placeSprite(at: spot)
        window?.orderFrontRegardless()
        if napping { wake() } else { startLoop() }
    }

    /// Everything stops: no task, no listener, no window on screen.
    private func rest(_ text: String) {
        task?.cancel(); task = nil
        removeWakeMonitor(); napping = false
        panel?.orderOut(nil); window?.orderOut(nil)
        PetStatus.shared.text = text
    }

    private func pickScreen(_ id: Int) -> NSScreen? {
        func did(_ s: NSScreen) -> Int { (s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.intValue ?? 0 }
        return NSScreen.screens.first(where: { id != 0 && did($0) == id }) ?? NSScreen.screens.first
    }

    private func buildWindow(on sc: NSScreen) {
        window?.close()
        let w = NSWindow(contentRect: sc.frame, styleMask: .borderless, backing: .buffered, defer: false)
        w.isOpaque = false; w.backgroundColor = .clear; w.hasShadow = false
        w.ignoresMouseEvents = true                  // clicks and drags go straight through
        w.level = .statusBar
        // no .fullScreenAuxiliary: a full-screen app's own Space does not show it
        w.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        w.isReleasedWhenClosed = false
        let v = NSView(frame: NSRect(origin: .zero, size: sc.frame.size))
        root.frame = v.bounds
        v.layer = root; v.wantsLayer = true
        w.contentView = v
        sprite.anchorPoint = CGPoint(x: 0.5, y: 0); sprite.contentsScale = 2
        sprite.removeFromSuperlayer(); root.addSublayer(sprite)
        window = w; screen = sc
        spot = PetSpot(surface: 0, x: CGFloat.random(in: 160...max(200, sc.frame.width - 160)), y: floorY)
    }

    // MARK: Geometry

    private var floorY: CGFloat { screen.map { $0.visibleFrame.minY - $0.frame.minY } ?? 0 }
    private var ceiling: CGFloat { screen.map { $0.visibleFrame.maxY - $0.frame.minY } ?? 900 }

    /// Window tops on this display, front to back, in the overlay's coordinates. Bunnpet's own windows are layers above 0 and never listed.
    private func windowsLocal(_ sc: NSScreen) -> [(id: Int, rect: CGRect)] {
        guard let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return [] }
        let primaryH = NSScreen.screens.first?.frame.height ?? sc.frame.height
        return info.compactMap { w in
            guard (w[kCGWindowLayer as String] as? Int) == 0, (w[kCGWindowAlpha as String] as? Double ?? 1) > 0.1,
                  let id = w[kCGWindowNumber as String] as? Int,
                  let b = w[kCGWindowBounds as String] as? NSDictionary, let r = CGRect(dictionaryRepresentation: b),
                  r.width >= 120, r.height >= 60 else { return nil }
            let ns = CGRect(x: r.minX - sc.frame.minX, y: primaryH - r.maxY - sc.frame.minY, width: r.width, height: r.height)
            return ns.maxX > 0 && ns.minX < sc.frame.width ? (id, ns) : nil
        }
    }

    private func surfaces(_ sc: NSScreen) -> [PetSurface] {
        PetPlanner.surfaces(windows: windowsLocal(sc), floorY: floorY, width: sc.frame.width, ceiling: ceiling, bunnyHeight: height)
    }

    // MARK: Looks

    private func wear() -> [BunnyAccessory] { settings.weather ? (Bunn.places?.walkWear ?? []) : [] }

    private func render(_ pose: BunnyPose, left: Bool, wear: [BunnyAccessory]) -> CGImage? {
        let key = "\(settings.breed.rawValue)|\(wear.map { String(describing: $0) }.joined(separator: ","))|\(pose)|\(left)|\(settings.size)"
        if let i = cache[key] { return i }
        if cache.count > 40 { cache = [:] }
        let r = ImageRenderer(content: BunnyView(breed: settings.breed, pose: pose, wear: wear, facingLeft: left).frame(width: width, height: height))
        r.scale = 2
        let img = r.cgImage
        cache[key] = img
        return img
    }

    private func image(_ pose: BunnyPose, left: Bool) -> CGImage? {
        render(pose, left: left, wear: pose == .sleep ? [.nightcap] : wear())
    }

    private func showLook(pose: BunnyPose, left: Bool) {
        CATransaction.begin(); CATransaction.setDisableActions(true)
        sprite.contents = image(pose, left: left)
        CATransaction.commit()
    }

    private func placeSprite(at s: PetSpot) {
        CATransaction.begin(); CATransaction.setDisableActions(true)
        sprite.position = CGPoint(x: s.x, y: s.y)
        CATransaction.commit()
        placePanel()
    }

    // MARK: The click spot

    private func placePanel() {
        guard let sc = screen else { return }
        let r = NSRect(x: sc.frame.minX + spot.x - width / 2, y: sc.frame.minY + spot.y, width: width, height: height)
        if panel == nil {
            let p = NSPanel(contentRect: r, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = false
            p.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
            p.isReleasedWhenClosed = false; p.becomesKeyOnlyIfNeeded = true
            let v = PetClickView(frame: NSRect(origin: .zero, size: r.size))
            v.onClick = { [weak self] in self?.pet() }
            p.contentView = v
            panel = p
        }
        panel?.level = .statusBar
        panel?.setFrame(r, display: false)
        panel?.contentView?.frame = NSRect(origin: .zero, size: r.size)
        panel?.orderFrontRegardless()
    }

    /// A click: hearts and a wiggle (and a nap is over).
    private func pet() {
        if napping { wake() }
        BunnParticles.burst(in: root, kind: .hearts, along: CGRect(x: spot.x - 16, y: spot.y + height * 0.85, width: 32, height: 8), count: 12)
        guard !reduceMotion else { return }
        let wiggle = CAKeyframeAnimation(keyPath: "transform.rotation.z")
        wiggle.values = [0, 0.14, -0.14, 0.1, -0.1, 0]; wiggle.duration = 0.6
        sprite.add(wiggle, forKey: "wiggle")
    }

    // MARK: The loop

    private func startLoop() {
        task?.cancel()
        task = Task { [weak self] in await self?.run() }
    }

    private func idleSeconds() -> Double {
        CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: UInt32.max)!)
    }

    private func run() async {
        guard let sc = screen else { return }
        while !Task.isCancelled {
            if let c = carrot, !PetPlanner.carrotAlive(born: c.born, now: Date()) { removeCarrot() }
            let surf = surfaces(sc)
            let f = PetPlanner.follow(spot, surfaces: surf)
            if f.moved { await glide(to: f.spot, fell: f.fell) }

            if PetPlanner.shouldNap(idle: idleSeconds(), enabled: settings.nap) {
                if spot.surface != 0, let floor = surf.first(where: { $0.id == 0 }) { await hop(to: PetSpot(surface: 0, x: spot.x, y: floor.y)) }
                nap(); return
            }
            if let n = PetPlanner.next(from: spot, surfaces: surf, carrotX: carrot?.x, rng: &rng) { await hop(to: n) }
            if let c = carrot, spot.surface == 0, abs(spot.x - (c.x - 18)) < 8 { await nibble() }
            PetStatus.shared.text = spot.surface == 0 ? "On the Dock" : "On a window"
            await pause(PetPlanner.pause(&rng), in: sc)
        }
    }

    /// Waits. Perched on a window it looks at the window every 3 seconds and goes with it; on the Dock it just sleeps.
    private func pause(_ seconds: Double, in sc: NSScreen) async {
        var left = seconds
        while left > 0, !Task.isCancelled {
            let step = spot.surface == 0 ? left : min(3, left)
            try? await Task.sleep(for: .seconds(step))
            left -= step
            if spot.surface != 0, !Task.isCancelled {
                let f = PetPlanner.follow(spot, surfaces: surfaces(sc))
                if f.moved { await glide(to: f.spot, fell: f.fell) }
            }
        }
    }

    // MARK: Moving

    /// Hops from where it is to `t`: a short arc per 60 pt, higher when it has to climb. One keyframe animation, played by the WindowServer.
    private func hop(to t: PetSpot) async {
        guard !Task.isCancelled else { return }
        let from = spot, left = t.x < from.x
        panel?.orderOut(nil)
        if reduceMotion {
            showLook(pose: .sit, left: left); spot = t; placeSprite(at: t)
            return
        }
        let dx = t.x - from.x, dy = t.y - from.y
        let hops = max(1, Int((abs(dx) / 60).rounded()))
        let dur = Double(hops) * 0.42 + (abs(dy) > 40 ? 0.25 : 0)
        let steps = hops * 8
        var points: [NSValue] = [], looks: [CGImage] = []
        guard let sit = image(.sit, left: left), let leap = image(.leap, left: left) else { spot = t; placeSprite(at: t); return }
        for i in 0...steps {
            let f = CGFloat(i) / CGFloat(steps), u = CGFloat(i % 8) / 8
            let bounce = sin(.pi * u) * 20
            let climb = dy > 0 ? sin(.pi * f) * dy * 0.35 : 0
            points.append(NSValue(point: CGPoint(x: from.x + dx * f, y: from.y + dy * f + bounce + climb)))
            looks.append(u > 0.12 && u < 0.88 ? leap : sit)
        }
        spot = t
        CATransaction.begin(); CATransaction.setDisableActions(true)
        sprite.position = CGPoint(x: t.x, y: t.y); sprite.contents = sit
        CATransaction.commit()
        let pos = CAKeyframeAnimation(keyPath: "position"); pos.values = points; pos.duration = dur
        let air = CAKeyframeAnimation(keyPath: "contents"); air.values = looks; air.duration = dur; air.calculationMode = .discrete
        sprite.add(pos, forKey: "move"); sprite.add(air, forKey: "air")
        try? await Task.sleep(for: .seconds(dur))
        placePanel()
    }

    /// Follows its window (or falls to the Dock): a plain slide, quick and soft.
    private func glide(to t: PetSpot, fell: Bool) async {
        let from = spot
        panel?.orderOut(nil)
        spot = t
        CATransaction.begin(); CATransaction.setDisableActions(true)
        sprite.position = CGPoint(x: t.x, y: t.y)
        CATransaction.commit()
        if reduceMotion { placePanel(); return }
        let a = CABasicAnimation(keyPath: "position")
        a.fromValue = NSValue(point: CGPoint(x: from.x, y: from.y)); a.toValue = NSValue(point: CGPoint(x: t.x, y: t.y))
        a.duration = fell ? 0.5 : 0.3
        a.timingFunction = CAMediaTimingFunction(name: fell ? .easeIn : .easeInEaseOut)
        sprite.add(a, forKey: "glide")
        try? await Task.sleep(for: .seconds(a.duration))
        placePanel()
    }

    // MARK: Sleeping

    /// Curls up in a nightcap and stops everything. A mouse move (or a click on the bunny) wakes it; until then there is no task and no timer.
    private func nap() {
        napping = true
        PetStatus.shared.text = "Napping"
        showLook(pose: .sleep, left: false)
        wakeMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDown, .scrollWheel]) { [weak self] _ in
            Task { @MainActor in self?.wake() }
        }
        task = nil
    }

    private func removeWakeMonitor() { if let m = wakeMonitor { NSEvent.removeMonitor(m); wakeMonitor = nil } }

    private func wake() {
        guard napping else { return }
        napping = false
        removeWakeMonitor()
        showLook(pose: .sit, left: false)
        startLoop()
    }

    // MARK: Carrot

    /// Drops a carrot on the Dock; the bunny goes over and nibbles it. One at a time.
    func giveCarrot() {
        guard settings.on, let sc = screen, window != nil else { return }
        removeCarrot()
        let x = CGFloat.random(in: 140...max(200, sc.frame.width - 140))
        let l = CALayer()
        l.contents = BunnParticles.image("carrot"); l.contentsScale = 2
        l.bounds = CGRect(x: 0, y: 0, width: 14, height: 28); l.anchorPoint = CGPoint(x: 0.5, y: 0)
        l.position = CGPoint(x: x, y: floorY + 1)
        l.transform = CATransform3DMakeRotation(0.35, 0, 0, 1)
        root.addSublayer(l)
        carrotLayer = l; carrot = (x, Date())
        if napping { wake() } else { startLoop() }
    }

    private func removeCarrot() { carrotLayer?.removeFromSuperlayer(); carrotLayer = nil; carrot = nil }

    private func nibble() async {
        guard let l = carrotLayer else { return }
        let base = CATransform3DMakeRotation(0.35, 0, 0, 1)
        for step in 1...3 {
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            l.transform = CATransform3DScale(base, 1, 1 - CGFloat(step) * 0.3, 1)
        }
        removeCarrot()
        BunnParticles.burst(in: root, kind: .hearts, along: CGRect(x: spot.x - 12, y: spot.y + height * 0.85, width: 24, height: 8), count: 8)
    }
}
