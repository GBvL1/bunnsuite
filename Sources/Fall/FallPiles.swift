import AppKit
import QuartzCore
import BunnSDK

/// Pure geometry, so the self-test can check it.
enum FallGeometry {
    /// Width of one snow column in points.
    static let colW: CGFloat = 6

    /// Which window catches snow at each x: the one whose top edge is highest among those crossing it (the frontmost wins a tie).
    /// -1 means no window crosses, so the snow reaches the ground. Windows are CG rects, front to back.
    static func landing(xs: [CGFloat], windows: [CGRect]) -> [Int] {
        xs.map { x in
            var best = -1, top = CGFloat.infinity
            for (i, r) in windows.enumerated() where r.minX <= x && x < r.maxX && r.minY < top { best = i; top = r.minY }
            return best
        }
    }

    /// A stable pseudo-random 0…1 per column, so a pile has lasting drifts instead of flickering.
    static func jitter(_ i: Int, seed: Int) -> CGFloat {
        CGFloat(abs(sin(Double(i) * 12.9898 + Double(seed) * 78.233) * 43758.5453).truncatingRemainder(dividingBy: 1))
    }

    /// One step of a pile profile: columns that catch snow grow at their own pace (0.6…1.4 ×`rate`), melting (negative rate) takes
    /// from every column, a column can't stand much higher than its lower neighbour (edges fall off), and nothing passes `cap`.
    /// Returns whether anything changed.
    @discardableResult
    static func settle(_ h: inout [CGFloat], catching: [Bool], rate: CGFloat, cap: CGFloat, seed: Int) -> Bool {
        let before = h
        for i in h.indices where rate < 0 || (rate > 0 && i < catching.count && catching[i]) {
            h[i] = min(cap, max(0, h[i] + rate * (0.6 + 0.8 * jitter(i, seed: seed))))
        }
        let prev = h
        for i in h.indices {
            let m = min(i > 0 ? prev[i - 1] : 0, i + 1 < prev.count ? prev[i + 1] : 0)
            h[i] = min(h[i], 1.5 * m + 3)
        }
        return h != before
    }

    /// A smooth snow profile over columns of `colW` starting at `x0` (y up). Only columns marked in `show` are drawn.
    static func profile(into p: CGMutablePath, x0: CGFloat, heights: [CGFloat], show: [Bool], baseY: CGFloat) {
        var i = 0
        while i < heights.count {
            guard i < show.count, show[i] else { i += 1; continue }
            var j = i
            while j < heights.count, j < show.count, show[j] { j += 1 }
            let run = Array(heights[i..<j])
            if (run.max() ?? 0) >= 0.5 {
                let pts = run.enumerated().map { CGPoint(x: x0 + (CGFloat(i + $0.offset) + 0.5) * colW, y: baseY + $0.element) }
                p.move(to: CGPoint(x: x0 + CGFloat(i) * colW, y: baseY))
                p.addLine(to: pts[0])
                for k in 1..<pts.count { p.addQuadCurve(to: CGPoint(x: (pts[k - 1].x + pts[k].x) / 2, y: (pts[k - 1].y + pts[k].y) / 2), control: pts[k - 1]) }
                p.addLine(to: pts[pts.count - 1])
                p.addLine(to: CGPoint(x: x0 + CGFloat(j) * colW, y: baseY))
                p.closeSubpath()
            }
            i = j
        }
    }

    /// A soft mound of snow along each span, sitting on `baseY` (y up). A negative height hangs down (the menu bar drift).
    static func mound(into p: CGMutablePath, spans: [ClosedRange<CGFloat>], baseY: CGFloat, height h: CGFloat, seed: Double) {
        guard abs(h) >= 0.5 else { return }
        for s in spans {
            let a = s.lowerBound, b = s.upperBound, taper = abs(h) * 2 + 6
            p.move(to: CGPoint(x: a, y: baseY))
            var x = a
            while x < b {
                let edge = min(1, min(x - a, b - x) / taper)
                let lump = 0.86 + 0.14 * sin(Double(x) * 0.17 + seed)
                p.addLine(to: CGPoint(x: x, y: baseY + h * edge * CGFloat(lump)))
                x += 4
            }
            p.addLine(to: CGPoint(x: b, y: baseY))
            p.closeSubpath()
        }
    }
}

/// A quick sideways drag along a pile knocks it off.
enum FallBrush {
    static func hits(point: CGPoint, speed: CGFloat, edgeY: CGFloat, height: CGFloat, xs: ClosedRange<CGFloat>) -> Bool {
        speed > 450 && xs.contains(point.x) && abs(point.y - edgeY) <= max(height, 4) + 12
    }
}

/// One screen's overlay: the window, the particle view and the pile layer.
@MainActor final class FallScreen {
    let id: CGDirectDisplayID
    var screen: NSScreen
    let window: NSWindow
    let canvas: ParticleCanvas
    let pile = CAShapeLayer()
    var covered = false
    init(id: CGDirectDisplayID, screen: NSScreen, window: NSWindow, canvas: ParticleCanvas) {
        self.id = id; self.screen = screen; self.window = window; self.canvas = canvas
        pile.actions = ["path": NSNull(), "fillColor": NSNull(), "frame": NSNull()]
        canvas.overlay.addSublayer(pile)
    }
}

/// Watches the windows: snow settles on their tops, a covered desktop rests, a quick drag brushes a pile off. One cheap look at the
/// window list per second (bounds need no permission); every 5 s when nothing changed, and no look at all after a quiet minute until
/// something wakes it (a mouse up, another app in front, a new space or a settings change).
/// shortcut: window moves are polled because macOS has no move notification without Accessibility; switch to AXObserver if that prompt is ever accepted.
@MainActor final class FallPiles {
    private struct Pile { var rect: CGRect; var heights: [CGFloat]; var show: [Bool]; var h: CGFloat { heights.max() ?? 0 } }
    private var piles: [Int: Pile] = [:]
    private var ground: [CGDirectDisplayID: (heights: [CGFloat], show: [Bool])] = [:]
    private var menuH: [CGDirectDisplayID: CGFloat] = [:]
    private var task: Task<Void, Never>?
    private var quiet = 0
    private var screens: [FallScreen] = []
    private var kind: ParticleKind?
    private var s = FallSettings()
    private var grow: CGFloat = 1
    private var eventMonitors: [Any] = []
    private var observers: [NSObjectProtocol] = []
    private var last: (p: CGPoint, t: TimeInterval)?
    var onCover: ((Set<CGDirectDisplayID>) -> Void)?

    private var needsWatch: Bool {
        (s.settle && (kind?.settles ?? false)) || (s.behind && s.restCovered) || (!s.behind && s.pauseFull) || s.brush
    }

    /// `grow` 1 normal, 0 nothing grows (not snowing outside), negative melts.
    func run(screens: [FallScreen], kind: ParticleKind?, settings: FallSettings, grow: CGFloat) {
        let same = self.kind == kind && self.s.settle == settings.settle && self.s.bottom == settings.bottom && self.s.menuBar == settings.menuBar
            && self.s.amount == settings.amount && self.s.size == settings.size
        self.screens = screens; self.kind = kind; self.s = settings; self.grow = grow
        guard needsWatch || settings.bottom || settings.menuBar else { stop(); return }
        if !same { reset() }
        installMonitors()
        wake()
    }

    func stop() { task?.cancel(); task = nil; reset(); removeMonitors() }

    /// Look again soon (and keep looking while things change).
    func wake() {
        quiet = 0
        guard task == nil, !screens.isEmpty else { return }
        task = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                self.tick()
                if self.quiet > 30 { self.task = nil; return }
                try? await Task.sleep(for: .seconds(self.quiet > 10 ? 5 : 1))
            }
        }
    }

    private func reset() {
        piles = [:]; ground = [:]; menuH = [:]; quiet = 0
        for c in screens { c.pile.path = nil; c.canvas.blockers = [] }
    }

    private func installMonitors() {
        guard eventMonitors.isEmpty else { return }
        let up = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp) { [weak self] _ in MainActor.assumeIsolated { self?.last = nil; self?.wake() } }
        let drag = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDragged) { [weak self] e in
            let p = NSEvent.mouseLocation, t = e.timestamp
            MainActor.assumeIsolated { self?.dragged(to: p, at: t) }
        }
        let ws = NSWorkspace.shared.notificationCenter
        let a = ws.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.wake() } }
        let sp = ws.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.wake() } }
        eventMonitors = [up, drag].compactMap { $0 }; observers = [a, sp]
    }

    private func removeMonitors() {
        eventMonitors.forEach { NSEvent.removeMonitor($0) }
        observers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
        eventMonitors = []; observers = []
    }

    // MARK: Brush

    private var primaryH: CGFloat { NSScreen.screens.first?.frame.height ?? 0 }

    private func dragged(to p: CGPoint, at t: TimeInterval) {
        defer { last = (p, t) }
        guard s.brush, s.settle, let l = last, t > l.t else { return }
        let speed = abs(p.x - l.p.x) / CGFloat(t - l.t)
        for (id, pile) in piles where pile.h >= 1 {
            let edgeY = primaryH - pile.rect.minY
            if FallBrush.hits(point: p, speed: speed, edgeY: edgeY, height: pile.h, xs: pile.rect.minX...pile.rect.maxX) {
                fall(pile); piles[id]?.heights = pile.heights.map { _ in 0 }; render()
            }
        }
    }

    // MARK: Look

    private var growth: CGFloat { [0.05, 0.12, 0.25, 0.5][s.amount] * grow }
    private var cap: CGFloat { [5, 9, 13, 18][s.amount] * [0.8, 1, 1.3][s.size] }

    private func windows() -> [(id: Int, rect: CGRect)] {
        guard let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return [] }
        return info.compactMap { w in
            guard (w[kCGWindowLayer as String] as? Int) == 0, (w[kCGWindowAlpha as String] as? Double ?? 1) > 0.1,
                  let id = w[kCGWindowNumber as String] as? Int,
                  let b = w[kCGWindowBounds as String] as? NSDictionary, let r = CGRect(dictionaryRepresentation: b),
                  r.width >= 120, r.height >= 60 else { return nil }
            return (id, r)
        }
    }

    private func cgRect(_ r: NSRect) -> CGRect { CGRect(x: r.minX, y: primaryH - r.maxY, width: r.width, height: r.height) }

    private func tick() {
        var changed = false
        let wins = windows()   // front to back

        // Rest while the desktop can't be seen (behind) or in full screen (in front).
        var cover = Set<CGDirectDisplayID>()
        if (s.behind && s.restCovered) || (!s.behind && s.pauseFull) {
            for sc in screens {
                let area = cgRect(s.behind ? sc.screen.visibleFrame : sc.screen.frame).insetBy(dx: 3, dy: 3)
                if wins.contains(where: { $0.rect.contains(area) }) { cover.insert(sc.id) }
            }
        }
        if cover != Set(screens.filter(\.covered).map(\.id)) { onCover?(cover); changed = true }

        if s.settle, kind?.settles ?? false {
            let ids = Set(wins.map(\.id)), rects = wins.map(\.rect)
            for (id, p) in piles where !ids.contains(id) { fall(p); piles[id] = nil; changed = true }
            for (i, w) in wins.enumerated() {
                let n = max(1, Int((w.rect.width / FallGeometry.colW).rounded(.up)))
                let xs = (0..<n).map { w.rect.minX + (CGFloat($0) + 0.5) * FallGeometry.colW }
                let catching = FallGeometry.landing(xs: xs, windows: rects).map { $0 == i }
                var p = piles[w.id] ?? Pile(rect: w.rect, heights: Array(repeating: 0, count: n), show: catching)
                let moved = abs(p.rect.minX - w.rect.minX) > 1 || abs(p.rect.minY - w.rect.minY) > 1 || abs(p.rect.width - w.rect.width) > 1
                if moved { fall(p); p = Pile(rect: w.rect, heights: Array(repeating: 0, count: n), show: catching); changed = true }
                if FallGeometry.settle(&p.heights, catching: catching, rate: growth, cap: cap, seed: w.id) { changed = true }
                if p.show != catching { p.show = catching; changed = true }
                p.rect = w.rect
                piles[w.id] = p
            }
            // Flakes stop at a window's top: its rectangle is cut out of the falling snow.
            for c in screens {
                let f = c.screen.frame
                let blockers = rects.map { CGRect(x: $0.minX - f.minX, y: local($0.maxY, c.screen), width: $0.width, height: $0.height) }
                if c.canvas.blockers != blockers { c.canvas.blockers = blockers }
            }
        } else {
            if !piles.isEmpty { piles = [:]; changed = true }
            for c in screens where !c.canvas.blockers.isEmpty { c.canvas.blockers = [] }
        }

        let blockRects = s.settle && (kind?.settles ?? false) ? wins.map(\.rect) : []
        // The ground (above the Dock) only gets snow where no window is in the way.
        for c in screens {
            guard s.bottom, kind?.settles ?? false else { if ground[c.id] != nil { ground[c.id] = nil; changed = true }; continue }
            let f = c.screen.frame, n = Int((f.width / FallGeometry.colW).rounded(.up))
            let catching = FallGeometry.landing(xs: (0..<n).map { f.minX + (CGFloat($0) + 0.5) * FallGeometry.colW }, windows: blockRects).map { $0 < 0 }
            var g = ground[c.id] ?? (heights: Array(repeating: 0, count: n), show: catching)
            if FallGeometry.settle(&g.heights, catching: catching, rate: growth, cap: cap, seed: Int(c.id)) { changed = true }
            if g.show != catching { g.show = catching; changed = true }
            ground[c.id] = g
        }
        for c in screens {
            if s.menuBar, !s.behind, kind?.settles ?? false { step(&menuH, c.id, &changed) } else if menuH[c.id] != nil { menuH[c.id] = nil; changed = true }
        }
        quiet = changed ? 0 : quiet + 1
        if changed { render() }
    }

    private func step(_ d: inout [CGDirectDisplayID: CGFloat], _ id: CGDirectDisplayID, _ changed: inout Bool) {
        let h = d[id] ?? 0
        guard grow > 0 ? h < cap : (grow < 0 && h > 0) else { return }
        d[id] = min(cap, max(0, h + growth)); changed = true
    }

    /// Cocoa y of a CG y for this screen's canvas.
    private func local(_ cgY: CGFloat, _ screen: NSScreen) -> CGFloat { primaryH - cgY - screen.frame.minY }

    private func path(for c: FallScreen, only: Pile? = nil) -> CGPath {
        let p = CGMutablePath(), f = c.screen.frame
        func add(_ pile: Pile, all: Bool) {
            let y = local(pile.rect.minY, c.screen)
            guard y >= 0, y <= f.height else { return }
            FallGeometry.profile(into: p, x0: pile.rect.minX - f.minX, heights: pile.heights, show: all ? pile.show.map { _ in true } : pile.show, baseY: y)
        }
        if let only { add(only, all: true); return p }
        for pile in piles.values { add(pile, all: false) }
        if let g = ground[c.id] { FallGeometry.profile(into: p, x0: 0, heights: g.heights, show: g.show, baseY: c.screen.visibleFrame.minY - f.minY) }
        if let h = menuH[c.id], f.maxY - c.screen.visibleFrame.maxY >= 10 {
            FallGeometry.mound(into: p, spans: [0...f.width], baseY: c.screen.visibleFrame.maxY - f.minY, height: -h * 0.6, seed: 7)
        }
        return p
    }

    private func render() {
        guard let k = kind else { return }
        let color = Self.fill(k)
        for c in screens { c.pile.fillColor = color; c.pile.path = path(for: c) }
    }

    /// Snow piles are white; leaves, petals, carrots and hearts pile up as a heap of themselves (a repeating picture).
    static func fill(_ k: ParticleKind) -> CGColor {
        let (r, g, b) = k.pileRGB
        guard k != .snow, let tile = BunnParticles.pileTile(k) else { return CGColor(red: r, green: g, blue: b, alpha: 0.96) }
        return NSColor(patternImage: NSImage(cgImage: tile, size: NSSize(width: 64, height: 40))).cgColor
    }

    /// A pile whose window moved, closed or was brushed slides off in a puff of its own particles.
    private func fall(_ p: Pile) {
        guard p.h >= 1, let k = kind else { return }
        for c in screens {
            let path = path(for: c, only: p)
            guard !path.isEmpty, let host = c.canvas.layer else { continue }
            let l = CAShapeLayer()
            l.frame = host.bounds; l.path = path; l.fillColor = Self.fill(k)
            host.addSublayer(l)
            CATransaction.begin()
            CATransaction.setCompletionBlock { l.removeFromSuperlayer() }
            let drop = CABasicAnimation(keyPath: "position.y"); drop.byValue = -90
            let fade = CABasicAnimation(keyPath: "opacity"); fade.toValue = 0
            let grp = CAAnimationGroup(); grp.animations = [drop, fade]; grp.duration = 0.45; grp.timingFunction = CAMediaTimingFunction(name: .easeIn)
            grp.fillMode = .forwards; grp.isRemovedOnCompletion = false
            l.add(grp, forKey: "fall")
            CATransaction.commit()
            let bb = path.boundingBox
            if !bb.isEmpty { BunnParticles.burst(in: host, kind: k, along: bb, count: min(60, Int(bb.width / 8))) }
        }
    }
}
