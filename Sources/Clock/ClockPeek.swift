import SwiftUI
import BunnSDK

/// One row in the menu bar panel while something counts down: a timer, a focus round, or an alarm within the hour.
/// It shows nothing otherwise, never polls (`Text(timerInterval:)` counts by itself), and a click opens its tab.
struct ClockPeekRow: View {
    var palette: Palette
    @Environment(\.openWindow) private var openWindow
    @AppStorage(SuiteApp.key) private var app = SuiteApp.weather.rawValue
    @State private var store = ClockStore.shared

    private struct Line {
        var symbol: String, title: String, end: Date
        var tab: String
        var resting = false
        var timer: UUID?
    }

    private func line(_ now: Date) -> Line? {
        _ = store.ringed
        if let t = store.runningTimers(now: now).first, let end = t.endsAt {
            return Line(symbol: "timer", title: t.label.isEmpty ? "Timer" : t.label, end: end, tab: "timer", timer: t.id)
        }
        if let f = store.focus, let end = f.endsAt, end > now {
            return Line(symbol: "brain.head.profile", title: f.phase == .work ? "Focus · round \(f.round)" : "Rest", end: end, tab: "focus", resting: f.phase == .rest)
        }
        if let a = store.nextAlarm(now: now), a.at.timeIntervalSince(now) < 3600 {
            return Line(symbol: "alarm.fill", title: a.alarm.label.isEmpty ? "Alarm" : a.alarm.label, end: a.at, tab: "alarm", resting: true)
        }
        return nil
    }

    var body: some View {
        let now = Date()
        if let l = line(now) {
            HStack(spacing: 8) {
                Button {
                    store.requestedTab = l.tab; app = SuiteApp.clock.rawValue
                    openWindow(id: "main")
                    NSApp.activate(ignoringOtherApps: true)
                    NSWorkspace.shared.open(URL(string: "bunnsuite://clock")!)
                } label: {
                    HStack(spacing: 10) {
                        BunnyView(pose: l.resting ? .sleep : .sit, wear: [.tuxedo]).frame(width: 34, height: 41)
                        VStack(alignment: .leading, spacing: 2) {
                            Label(l.title, systemImage: l.symbol).font(.system(size: 11, weight: .medium, design: .rounded))
                                .foregroundStyle(palette.inkSoft).lineLimit(1)
                            Text(timerInterval: now...l.end, countsDown: true).font(.serif(24, .light)).monospacedDigit()
                        }
                        Spacer(minLength: 4)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle(scale: 0.98))
                if let id = l.timer {
                    Button { store.toggle(id) } label: { Image(systemName: "pause.fill") }.accessibilityLabel("Pause timer")
                    Button("+1") { store.extend(id, by: 60) }.accessibilityLabel("Add one minute")
                } else if l.tab == "focus" {
                    Button { store.toggleFocus() } label: { Image(systemName: "pause.fill") }.accessibilityLabel("Pause focus")
                }
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 10).padding(.vertical, 8)
            .background(palette.glass, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .accessibilityElement(children: .contain)
        }
    }
}

/// Minutes left for the menu bar label's timer mark. Off unless asked for in Settings. The label is flattened to a
/// picture, so `MenuLabel` draws a plain Image and Text from this itself, and it redraws once a minute via `minuteTick`.
enum ClockMark {
    @MainActor static func minutes(on: Bool) -> Int? {
        let store = ClockStore.shared, now = Date()
        _ = store.ringed; _ = store.minuteTick
        guard on, let end = [store.runningTimers(now: now).first?.endsAt, store.focus?.endsAt].compactMap({ $0 }).filter({ $0 > now }).min() else { return nil }
        let m = Int((end.timeIntervalSince(now) / 60).rounded(.up))
        return m > 0 ? m : nil
    }
}
