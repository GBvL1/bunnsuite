import SwiftUI
import BunnSDK

/// The calendar's row in the menu bar panel, built like `ClockPeekRow`. Quiet (one line) until an event is running or
/// under two hours away, then a card with the countdown, the place with its forecast and a Join button. Nothing
/// today, no row. No timers: `Text(date, style: .relative)` counts by itself, and the panel redraws each time it opens.
struct PlannerPeekRow: View {
    var palette: Palette
    @Environment(\.openWindow) private var openWindow
    @AppStorage(Bunn.appKey, store: Bunn.shared) private var app = "weather"
    @AppStorage(PlannerSettings.peekKey, store: PlannerData.store) private var on = true
    @State private var store = CalendarStore.shared

    private func open(add: Bool = false) {
        if add { store.wantsAdd = true }
        app = "planner"
        openWindow(id: "main")
        NSApp.activate(ignoringOtherApps: true)
    }

    var body: some View {
        let now = Date()
        if on, store.access == .granted, let e = store.upcoming.first(where: { $0.end > now }), Calendar.current.isDateInToday(e.start) || e.start <= now {
            let running = e.start <= now, soon = running || e.start.timeIntervalSince(now) <= 7200
            let free = Planner.freeUntil(store.upcoming, now: now), w = store.weather[e.id]
            let place = Planner.shortLocation(e.location)
            HStack(spacing: 8) {
                Button { open() } label: {
                    HStack(spacing: 10) {
                        if soon { BunnyView(pose: .sit, wear: w.map { Planner.wear(symbol: $0.symbol, temp: $0.temp) } ?? [.none]).frame(width: 34, height: 41) }
                        else { Image(systemName: "calendar").foregroundStyle(palette.inkSoft).frame(width: 20) }
                        VStack(alignment: .leading, spacing: 2) {
                            if soon {
                                Label(place.map { "\(e.title) · \($0)" } ?? e.title, systemImage: "calendar")
                                    .font(.system(size: 11, weight: .medium, design: .rounded)).foregroundStyle(palette.inkSoft).lineLimit(1)
                                if running { Text("Now").font(.serif(24, .light)) }
                                else { Text(e.start, style: .relative).font(.serif(24, .light)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7) }
                            } else {
                                if let free {
                                    Text("Free until \(free.formatted(date: .omitted, time: .shortened))").font(.system(size: 11, weight: .medium, design: .rounded)).foregroundStyle(palette.inkSoft)
                                }
                                Text("\(e.title) · \(e.start.formatted(date: .omitted, time: .shortened))").font(.system(size: 13, weight: .semibold, design: .rounded)).lineLimit(1)
                            }
                        }
                        Spacer(minLength: 4)
                        if let w { HStack(spacing: 3) { Image(systemName: w.symbol).symbolRenderingMode(.multicolor); Text(deg(w.temp)).monospacedDigit() }.font(.system(size: 12, weight: .medium, design: .rounded)) }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle(scale: 0.98))
                if soon, let j = Planner.joinURL(e) {
                    Button { NSWorkspace.shared.open(j) } label: { Image(systemName: "video.fill") }
                        .buttonStyle(BunnyIconStyle(size: 26, prominent: true)).accessibilityLabel("Join the call")
                }
                Button { open(add: true) } label: { Image(systemName: "plus") }
                    .buttonStyle(BunnyIconStyle(size: 26)).accessibilityLabel("New event")
            }
            .padding(.horizontal, 10).padding(.vertical, soon ? 8 : 6)
            .background(palette.glass, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .accessibilityElement(children: .contain)
        }
    }
}
