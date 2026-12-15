import AppKit
import QuartzCore

/// Pure geometry, so the self-test can check it.
enum FallGeometry {
    /// The parts of a window's top edge (x range at height `y`, in CG coordinates, y down) that no window in front covers.
    static func visibleSpans(_ edge: ClosedRange<CGFloat>, y: CGFloat, over: [CGRect], minWidth: CGFloat = 24) -> [ClosedRange<CGFloat>] {
        var spans = [edge]
        for r in over where r.minY <= y && r.maxY > y {
            spans = spans.flatMap { s -> [ClosedRange<CGFloat>] in
                if r.maxX <= s.lowerBound || r.minX >= s.upperBound { return [s] }
                var out: [ClosedRange<CGFloat>] = []
                if r.minX > s.lowerBound { out.append(s.lowerBound...r.minX) }
                if r.maxX < s.upperBound { out.append(r.maxX...s.upperBound) }
                return out
            }
        }
        return spans.filter { $0.upperBound - $0.lowerBound >= minWidth }
    }

    /// A soft mound of snow along each span, sitting on `baseY` (y up). Tapers at the ends so it reads as a drift, not a bar.
    static func mound(into p: CGMutablePath, spans: [ClosedRange<CGFloat>], baseY: CGFloat, height h: CGFloat, seed: Double) {
        guard h >= 0.5 else { return }
        for s in spans {
            let a = s.lowerBound, b = s.upperBound, taper = h * 2 + 6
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

/// Lets snow settle on the tops of windows. One cheap look at the window list per second (bounds need no permission),
/// and only while something is settling; a quiet desktop is looked at every three seconds.
/// shortcut: window moves are polled because macOS has no move notification without Accessibility; switch to AXObserver if that prompt is ever accepted.
@MainActor final class FallPiles {
    private struct Pile { var rect: CGRect; var h: CGFloat; var spans: [ClosedRange<CGFloat>] }
    private var piles: [Int: Pile] = [:]
    private var bottomH: [CGDirectDisplayID: CGFloat] = [:]
    private var task: Task<Void, Never>?
    private var quiet = 0
    private var canvases: [(id: CGDirectDisplayID, screen: NSScreen, canvas: FallCanvas)] = []
    private var kind = FallKind.snow
    private var s = FallSettings()

    func run(canvases: [(id: CGDirectDisplayID, screen: NSScreen, canvas: FallCanvas)], kind: FallKind, settings: FallSettings) {
        let same = self.kind == kind && self.s.settle == settings.settle && self.s.bottom == settings.bottom && self.s.amount == settings.amount
        self.canvases = canvases; self.kind = kind; self.s = settings
        guard kind.settles, settings.settle || settings.bottom else { stop(); return }
        if !same { reset() }
        if task == nil {
            task = Task { [weak self] in
                while !Task.isCancelled {
                    guard let self else { return }
                    self.tick()
                    try? await Task.sleep(for: .seconds(self.quiet > 10 ? 3 : 1))
                }
            }
        }
    }

    func stop() { task?.cancel(); task = nil; reset() }

    private func reset() {
        piles = [:]; bottomH = [:]; quiet = 0
        for c in canvases { c.canvas.pile.path = nil }
    }

    private var growth: CGFloat { [0.05, 0.12, 0.25, 0.5][s.amount] }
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

    private func tick() {
        var changed = false
        if s.settle {
            let wins = windows()   // front to back
            let ids = Set(wins.map(\.id))
            for (id, p) in piles where !ids.contains(id) { fall(p); piles[id] = nil; changed = true }
            for (i, w) in wins.enumerated() {
                let spans = FallGeometry.visibleSpans(w.rect.minX...w.rect.maxX, y: w.rect.minY, over: wins[..<i].map(\.rect))
                if var p = piles[w.id] {
                    let moved = abs(p.rect.minX - w.rect.minX) > 1 || abs(p.rect.minY - w.rect.minY) > 1 || abs(p.rect.width - w.rect.width) > 1
                    if moved { fall(p); p = Pile(rect: w.rect, h: 0, spans: spans); changed = true }
                    else if p.h < cap { p.h = min(cap, p.h + growth); changed = true }
                    if p.spans != spans { p.spans = spans; changed = true }
                    p.rect = w.rect
                    piles[w.id] = p
                } else { piles[w.id] = Pile(rect: w.rect, h: 0, spans: spans) }
            }
        }
        if s.bottom {
            for c in canvases where (bottomH[c.id] ?? 0) < cap { bottomH[c.id] = min(cap, (bottomH[c.id] ?? 0) + growth); changed = true }
        }
        quiet = changed ? 0 : quiet + 1
        if changed { render() }
    }

    /// Cocoa y of a CG y for this screen's canvas.
    private func local(_ cgY: CGFloat, _ screen: NSScreen) -> CGFloat {
        (NSScreen.screens.first?.frame.height ?? screen.frame.height) - cgY - screen.frame.minY
    }

    private func path(for c: (id: CGDirectDisplayID, screen: NSScreen, canvas: FallCanvas), only: Pile? = nil) -> CGPath {
        let p = CGMutablePath(), f = c.screen.frame
        func add(_ pile: Pile) {
            let y = local(pile.rect.minY, c.screen)
            guard y >= 0, y <= f.height else { return }
            let spans = pile.spans.compactMap { sp -> ClosedRange<CGFloat>? in
                let lo = max(sp.lowerBound - f.minX, 0), hi = min(sp.upperBound - f.minX, f.width)
                return hi - lo >= 24 ? lo...hi : nil
            }
            FallGeometry.mound(into: p, spans: spans, baseY: y, height: pile.h, seed: Double(pile.rect.minX))
        }
        if let only { add(only); return p }
        for pile in piles.values { add(pile) }
        if s.bottom, let h = bottomH[c.id] {
            FallGeometry.mound(into: p, spans: [0...f.width], baseY: c.screen.visibleFrame.minY - f.minY, height: h, seed: 3)
        }
        return p
    }

    private func render() {
        let (r, g, b) = kind.pile
        let color = CGColor(red: r, green: g, blue: b, alpha: 0.96)
        for c in canvases { c.canvas.pile.fillColor = color; c.canvas.pile.path = path(for: c) }
    }

    /// A pile whose window moved or closed slides off and fades.
    private func fall(_ p: Pile) {
        guard p.h >= 1 else { return }
        let (r, g, b) = kind.pile
        for c in canvases {
            let path = path(for: c, only: p)
            guard !path.isEmpty else { continue }
            let l = CAShapeLayer()
            l.frame = c.canvas.bounds; l.path = path; l.fillColor = CGColor(red: r, green: g, blue: b, alpha: 0.96)
            c.canvas.layer?.addSublayer(l)
            CATransaction.begin()
            CATransaction.setCompletionBlock { l.removeFromSuperlayer() }
            let drop = CABasicAnimation(keyPath: "position.y"); drop.byValue = -140
            let fade = CABasicAnimation(keyPath: "opacity"); fade.toValue = 0
            let g = CAAnimationGroup(); g.animations = [drop, fade]; g.duration = 0.7; g.timingFunction = CAMediaTimingFunction(name: .easeIn)
            g.fillMode = .forwards; g.isRemovedOnCompletion = false
            l.add(g, forKey: "fall")
            CATransaction.commit()
        }
    }
}
