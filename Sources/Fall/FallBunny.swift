import AppKit
import QuartzCore
import BunnSDK

/// A tiny window that catches clicks, only over the snow bunny. Everything else on the desktop stays click-through.
private final class ClickSpot: NSView {
    var onClick: () -> Void = {}
    override func mouseDown(with event: NSEvent) { onClick() }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
}

/// The desktop bunny. Over time of snow it builds a snow bunny above the Dock, in stages, and waves now and then; a click knocks a
/// snowball off. With carrots a real bunny hops across the bottom every few minutes. Everything is a rare, scheduled event or a
/// repeating Core Animation keyframe, so it costs nothing while it waits.
@MainActor final class FallBunny {
    static let stages = 4
    /// The bunny is drawn at 80 × 120 and shown a third bigger, so it is easy to spot.
    static let zoom: CGFloat = 1.35
    private let host = CALayer()
    private var spot: NSPanel?
    private var screen: FallScreen?
    private var settings = FallSettings()
    private var snowing = false
    private var runStart: Date?
    private var buildTask: Task<Void, Never>?
    private var hopTask: Task<Void, Never>?
    private var drawnStage = -1
    private let arm = CAShapeLayer()

    /// Minutes of snow per stage.
    static func minutesPerStage(_ speed: Int) -> Int { [30, 10, 3][min(2, max(0, speed))] }
    /// Which stage `minutes` of snow have built. Pure.
    static func stage(minutes: Double, speed: Int) -> Int { min(stages, Int(minutes / Double(minutesPerStage(speed)))) }

    private var minutes: Double {
        get { FallData.store.double(forKey: FallData.Key.bunnyMinutes) }
        set { FallData.store.set(newValue, forKey: FallData.Key.bunnyMinutes) }
    }
    private var liveMinutes: Double { minutes + (runStart.map { Date().timeIntervalSince($0) / 60 } ?? 0) }

    func update(screen: FallScreen?, settings: FallSettings, kind: ParticleKind?) {
        let wantBuild = settings.bunny && kind == .snow && screen != nil
        let wantHop = settings.bunny && settings.bunnyHop && kind == .carrots && screen != nil
        self.screen = screen; self.settings = settings
        // Snow time counts only while it snows and the bunny is on.
        if wantBuild, runStart == nil { runStart = Date() }
        if !wantBuild, let r = runStart { minutes += Date().timeIntervalSince(r) / 60; runStart = nil }
        buildTask?.cancel(); buildTask = nil
        guard settings.bunny, let screen else { tearDown(); stopHop(); return }
        if host.superlayer !== screen.canvas.overlay { host.removeFromSuperlayer(); screen.canvas.overlay.addSublayer(host) }
        draw()
        if wantBuild { scheduleNextStage() }
        wantHop ? startHop() : stopHop()
    }

    func stop() { if let r = runStart { minutes += Date().timeIntervalSince(r) / 60; runStart = nil }; tearDown(); stopHop() }

    private func tearDown() {
        buildTask?.cancel(); buildTask = nil
        host.removeFromSuperlayer(); drawnStage = -1
        spot?.orderOut(nil); spot = nil
    }

    // MARK: Building

    private func scheduleNextStage() {
        let per = Double(Self.minutesPerStage(settings.bunnySpeed))
        let s = Self.stage(minutes: liveMinutes, speed: settings.bunnySpeed)
        guard s < Self.stages else { return }
        let wait = max(1, (Double(s + 1) * per - liveMinutes) * 60)
        buildTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(wait))
            guard !Task.isCancelled, let self else { return }
            self.draw(); self.scheduleNextStage()
        }
    }

    /// Where the bunny stands: on the bottom pile, near the right edge.
    private var base: CGPoint {
        guard let sc = screen else { return .zero }
        let f = sc.screen.frame
        return CGPoint(x: f.width - 250, y: sc.screen.visibleFrame.minY - f.minY + 5)
    }

    /// A soft blue-grey rim and shadow, so a white bunny still shows on a light desktop.
    private func outline(_ l: CAShapeLayer) {
        l.strokeColor = CGColor(red: 0.55, green: 0.66, blue: 0.78, alpha: 1); l.lineWidth = 1.2
        l.shadowOpacity = 0.45; l.shadowRadius = 3; l.shadowOffset = CGSize(width: 0, height: -1)
    }

    private func ball(_ r: CGFloat, at c: CGPoint) -> CAShapeLayer {
        let l = CAShapeLayer()
        l.path = CGPath(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r), transform: nil)
        l.fillColor = CGColor(red: 0.97, green: 0.99, blue: 1, alpha: 1)
        outline(l)
        return l
    }

    private func draw() {
        let s = Self.stage(minutes: liveMinutes, speed: settings.bunnySpeed)
        guard s != drawnStage else { return }
        drawnStage = s
        host.sublayers?.forEach { $0.removeFromSuperlayer() }
        host.anchorPoint = CGPoint(x: 0.5, y: 0); host.bounds = CGRect(x: 0, y: 0, width: 80, height: 120)
        host.position = CGPoint(x: base.x, y: base.y); host.transform = CATransform3DMakeScale(Self.zoom, Self.zoom, 1)
        let cx: CGFloat = 40
        guard s > 0 else { spot?.orderOut(nil); return }
        host.addSublayer(ball(20, at: CGPoint(x: cx, y: 20)))
        if s >= 2 { host.addSublayer(ball(15, at: CGPoint(x: cx, y: 52))) }
        if s >= 3 {
            for dx: CGFloat in [-6, 6] {       // ears first, so the head covers their roots
                let e = CAShapeLayer()
                e.path = CGPath(ellipseIn: CGRect(x: cx + dx - 3.5, y: 78, width: 7, height: 24), transform: nil)
                e.fillColor = CGColor(red: 0.97, green: 0.99, blue: 1, alpha: 1)
                outline(e)
                host.addSublayer(e)
            }
            host.addSublayer(ball(11, at: CGPoint(x: cx, y: 76)))
        }
        if s >= 4 {
            let scarf = CAShapeLayer()
            scarf.path = CGPath(roundedRect: CGRect(x: cx - 13, y: 62, width: 26, height: 6), cornerWidth: 3, cornerHeight: 3, transform: nil)
            scarf.fillColor = CGColor(red: 0.75, green: 0.2, blue: 0.25, alpha: 1)
            host.addSublayer(scarf)
            for dx: CGFloat in [-4, 4] {
                let eye = CAShapeLayer(); eye.path = CGPath(ellipseIn: CGRect(x: cx + dx - 1.3, y: 77, width: 2.6, height: 2.6), transform: nil)
                eye.fillColor = CGColor(gray: 0.1, alpha: 1); host.addSublayer(eye)
            }
            let nose = CAShapeLayer(); nose.path = CGPath(ellipseIn: CGRect(x: cx - 1.5, y: 72, width: 3, height: 3), transform: nil)
            nose.fillColor = CGColor(red: 0.95, green: 0.55, blue: 0.2, alpha: 1); host.addSublayer(nose)
            // A twig arm that waves for a moment every 45 s (one repeating keyframe, nothing runs in between).
            arm.removeFromSuperlayer()
            let p = CGMutablePath(); p.move(to: .zero); p.addLine(to: CGPoint(x: 18, y: 12))
            arm.path = p; arm.strokeColor = CGColor(red: 0.4, green: 0.28, blue: 0.18, alpha: 1); arm.lineWidth = 2; arm.lineCap = .round
            arm.frame = CGRect(x: cx + 14, y: 50, width: 18, height: 12)
            arm.anchorPoint = CGPoint(x: 0, y: 0); arm.position = CGPoint(x: cx + 14, y: 50)
            let wave = CAKeyframeAnimation(keyPath: "transform.rotation.z")
            wave.values = [0, 0.7, 0.1, 0.7, 0.1, 0.7, 0, 0]; wave.keyTimes = [0, 0.012, 0.024, 0.036, 0.048, 0.06, 0.07, 1]
            wave.duration = 45; wave.repeatCount = .infinity
            arm.add(wave, forKey: "wave")
            host.addSublayer(arm)
        }
        placeSpot(height: s >= 3 ? 105 : s >= 2 ? 70 : 42)
    }

    // MARK: The one clickable spot

    private func placeSpot(height: CGFloat) {
        guard let sc = screen else { return }
        let f = sc.screen.frame
        let r = NSRect(x: f.minX + base.x - 32, y: f.minY + base.y, width: 64, height: height * Self.zoom)
        if spot == nil {
            let p = NSPanel(contentRect: r, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = false
            p.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
            p.isReleasedWhenClosed = false; p.becomesKeyOnlyIfNeeded = true
            let v = ClickSpot(frame: NSRect(origin: .zero, size: r.size))
            v.onClick = { [weak self] in self?.knock() }
            p.contentView = v
            spot = p
        }
        spot?.level = sc.window.level
        spot?.setFrame(r, display: false)
        spot?.contentView?.frame = NSRect(origin: .zero, size: r.size)
        spot?.orderFrontRegardless()
    }

    /// A click knocks one snowball off: a stage lower, in a puff of snow.
    func knock() {
        let per = Double(Self.minutesPerStage(settings.bunnySpeed))
        let s = Self.stage(minutes: liveMinutes, speed: settings.bunnySpeed)
        guard s > 0, let sc = screen else { return }
        minutes = Double(s - 1) * per + 0.01
        if runStart != nil { runStart = Date() }
        if let host = sc.canvas.layer {
            BunnParticles.burst(in: host, kind: .snow, along: CGRect(x: base.x - 20, y: base.y + 40 + CGFloat(s) * 12, width: 40, height: 10), count: 30)
        }
        drawnStage = -1
        draw()
        buildTask?.cancel()
        if runStart != nil { scheduleNextStage() }
    }

    // MARK: A bunny hops by (with carrots)

    private func startHop() {
        guard hopTask == nil else { return }
        hopTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(Double.random(in: 150...240)))
                guard !Task.isCancelled, let self else { return }
                self.hop()
            }
        }
    }

    private func stopHop() { hopTask?.cancel(); hopTask = nil }

    private func hop() {
        guard let sc = screen, let host = sc.canvas.layer, let img = BunnParticles.image("bunny"), let carrot = BunnParticles.image("carrot") else { return }
        let w = host.bounds.width, y0 = sc.screen.visibleFrame.minY - sc.screen.frame.minY + 6
        let b = CALayer(); b.contents = img; b.contentsScale = 2; b.bounds = CGRect(x: 0, y: 0, width: 34, height: 41)
        let c = CALayer(); c.contents = carrot; c.contentsScale = 2; c.bounds = CGRect(x: 0, y: 0, width: 8, height: 16); c.position = CGPoint(x: 28, y: 12)
        c.transform = CATransform3DMakeRotation(0.9, 0, 0, 1)
        b.addSublayer(c)
        host.addSublayer(b)
        let hops = 14, travel = w + 120
        let xs = (0...hops * 4).map { -60 + travel * CGFloat($0) / CGFloat(hops * 4) }
        let ys = (0...hops * 4).map { i -> CGFloat in y0 + 20 + (i % 4 == 0 ? -20 : sin(Double(i % 4) / 4 * .pi) * 28) }
        let px = CAKeyframeAnimation(keyPath: "position.x"); px.values = xs
        let py = CAKeyframeAnimation(keyPath: "position.y"); py.values = ys
        let g = CAAnimationGroup(); g.animations = [px, py]; g.duration = 9; g.fillMode = .forwards; g.isRemovedOnCompletion = false
        CATransaction.begin()
        CATransaction.setCompletionBlock { b.removeFromSuperlayer() }
        b.add(g, forKey: "hop")
        CATransaction.commit()
    }
}
