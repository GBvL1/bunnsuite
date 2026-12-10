import SwiftUI
import UserNotifications

// MARK: - Pure logic (dates, never ticks)

struct TimerState: Identifiable, Equatable {
    let id = UUID()
    var total: TimeInterval
    var label: String
    private(set) var endsAt: Date?
    private(set) var pausedLeft: TimeInterval?

    init(total: TimeInterval, label: String = "") { self.total = total; self.label = label; pausedLeft = total }

    var isRunning: Bool { endsAt != nil }
    func remaining(now: Date) -> TimeInterval { endsAt.map { max(0, $0.timeIntervalSince(now)) } ?? pausedLeft ?? 0 }
    func isFinished(now: Date) -> Bool { endsAt.map { now >= $0 } ?? false }
    mutating func start(now: Date) { if let left = pausedLeft { endsAt = now.addingTimeInterval(left); pausedLeft = nil } }
    mutating func pause(now: Date) { if endsAt != nil { pausedLeft = remaining(now: now); endsAt = nil } }
    mutating func reset() { endsAt = nil; pausedLeft = total }
}

struct StopwatchState: Equatable {
    private(set) var since: Date?
    private(set) var base: TimeInterval = 0
    private(set) var laps: [TimeInterval] = []   // cumulative elapsed at each lap

    var isRunning: Bool { since != nil }
    func elapsed(now: Date) -> TimeInterval { base + (since.map { max(0, now.timeIntervalSince($0)) } ?? 0) }
    mutating func start(now: Date) { if since == nil { since = now } }
    mutating func pause(now: Date) { if since != nil { base = elapsed(now: now); since = nil } }
    mutating func lap(now: Date) { if isRunning { laps.append(elapsed(now: now)) } }
    mutating func reset() { self = StopwatchState() }
    /// Lap durations, oldest first.
    var lapTimes: [TimeInterval] { zip(laps, [0] + laps).map { $0 - $1 } }
}

enum ClockTests {
    static func run() {
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        func at(_ s: Double) -> Date { t0.addingTimeInterval(s) }
        var t = TimerState(total: 60)
        SelfTest.check(t.remaining(now: t0) == 60 && !t.isRunning, "timer idle shows total")
        t.start(now: t0)
        SelfTest.check(t.remaining(now: at(15)) == 45 && !t.isFinished(now: at(59)), "timer counts down from dates")
        t.pause(now: at(20))
        SelfTest.check(t.remaining(now: at(500)) == 40 && !t.isRunning, "paused timer holds its time")
        t.start(now: at(500))
        SelfTest.check(t.isFinished(now: at(540)) && t.remaining(now: at(600)) == 0, "resumed timer finishes")
        t.reset()
        SelfTest.check(t.remaining(now: at(700)) == 60, "timer reset")
        var s = StopwatchState()
        s.lap(now: at(1))
        SelfTest.check(s.laps.isEmpty && s.elapsed(now: at(5)) == 0, "stopwatch idle ignores laps")
        s.start(now: t0); s.lap(now: at(10)); s.lap(now: at(25))
        SelfTest.check(s.lapTimes == [10, 15], "lap durations")
        s.pause(now: at(30)); s.start(now: at(100))
        SelfTest.check(s.elapsed(now: at(110)) == 40, "stopwatch resume adds up")
        s.reset()
        SelfTest.check(s.elapsed(now: at(200)) == 0 && s.laps.isEmpty, "stopwatch reset")
    }
}

// MARK: - State shared across tab switches (the suite only keeps the selected app's views alive)

@MainActor @Observable
final class ClockStore {
    static let shared = ClockStore()
    var timers: [TimerState] = []
    var watch = StopwatchState()

    func add(_ seconds: TimeInterval) {
        guard seconds > 0 else { return }
        var t = TimerState(total: seconds)
        t.start(now: Date()); timers.append(t); TimerNote.schedule(t)
    }
    func toggle(_ id: UUID) {
        guard let i = timers.firstIndex(where: { $0.id == id }) else { return }
        if timers[i].isRunning { timers[i].pause(now: Date()); TimerNote.cancel(id) }
        else { timers[i].start(now: Date()); TimerNote.schedule(timers[i]) }
    }
    func remove(_ id: UUID) { timers.removeAll { $0.id == id }; TimerNote.cancel(id) }
    func reset(_ id: UUID) {
        guard let i = timers.firstIndex(where: { $0.id == id }) else { return }
        timers[i].reset(); TimerNote.cancel(id)
    }
}

enum TimerNote {
    // The bare .build binary has no bundle, and UNUserNotificationCenter crashes without one.
    private static var center: UNUserNotificationCenter? { Bundle.main.bundleIdentifier == nil ? nil : .current() }
    private static var asked = false

    static func schedule(_ t: TimerState) {
        guard let center else { return }
        if !asked { asked = true; center.requestAuthorization(options: [.alert, .sound]) { _, _ in } }
        let c = UNMutableNotificationContent()
        c.title = t.label.isEmpty ? "Timer done" : t.label
        c.body = "Your bunny says time is up."
        c.sound = .default
        let left = max(1, t.remaining(now: Date()))
        center.add(UNNotificationRequest(identifier: "bunnclock.\(t.id)", content: c,
                                         trigger: UNTimeIntervalNotificationTrigger(timeInterval: left, repeats: false)))
    }
    static func cancel(_ id: UUID) { center?.removePendingNotificationRequests(withIdentifiers: ["bunnclock.\(id)"]) }
}

// MARK: - Redraw schedule that costs nothing when paused

/// Ticks on whole seconds; when `paused` it yields one entry and stops, so nothing wakes the app.
struct SecondTick: TimelineSchedule {
    var paused: Bool
    func entries(from start: Date, mode: Mode) -> AnyIterator<Date> {
        var next: Date? = start
        return AnyIterator {
            guard let d = next else { return nil }
            next = paused ? nil : Date(timeIntervalSinceReferenceDate: floor(d.timeIntervalSinceReferenceDate) + 1)
            return d
        }
    }
}

/// Redraws every second while `active` and the suite window is visible.
private struct Ticking<Content: View>: View {
    @Environment(SuiteVisibility.self) private var vis
    var active = true
    @ViewBuilder var content: (Date) -> Content
    var body: some View {
        TimelineView(SecondTick(paused: !vis.visible || !active)) { ctx in content(ctx.date) }
    }
}

// MARK: - Formatting / look

private let cream = Palette.creamBase, gold = Palette.gold

private func hms(_ s: TimeInterval) -> String {
    let n = Int(s.rounded(.up)); let h = n / 3600, m = n % 3600 / 60, sec = n % 60
    return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%02d:%02d", m, sec)
}
private func lapText(_ s: TimeInterval) -> String {
    let n = Int(s * 10); return String(format: "%02d:%02d.%d", n / 600, n / 10 % 60, n % 10)
}
private func isNight(_ d: Date, _ tz: TimeZone = .current) -> Bool {
    var c = Calendar.current; c.timeZone = tz
    let h = c.component(.hour, from: d); return h < 7 || h >= 21
}

private struct Pill: ButtonStyle {
    var strong = false
    func makeBody(configuration c: Configuration) -> some View {
        c.label.font(.serif(14, .medium)).padding(.horizontal, 16).padding(.vertical, 7)
            .foregroundStyle(strong ? Palette.navy : cream)
            .background(strong ? gold : cream.opacity(0.12), in: Capsule())
            .opacity(c.isPressed ? 0.7 : 1)
    }
}

private enum Tab: String, CaseIterable { case clock = "Clock", timer = "Timer", stopwatch = "Stopwatch" }

// MARK: - Root

struct ClockRoot: View {
    @State private var tab = Tab.clock
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Text(SuiteApp.clock.title).font(.serif(26, .semibold)).foregroundStyle(cream)
            HStack(spacing: 4) {
                ForEach(Tab.allCases, id: \.self) { t in
                    Button(t.rawValue) { tab = t }
                        .buttonStyle(.plain).font(.serif(14, .medium))
                        .padding(.horizontal, 14).padding(.vertical, 6)
                        .foregroundStyle(tab == t ? Palette.navy : cream.opacity(0.75))
                        .background(tab == t ? gold : .clear, in: Capsule())
                        .accessibilityAddTraits(tab == t ? .isSelected : [])
                }
            }
            .padding(4).background(cream.opacity(0.08), in: Capsule())
            }
            .padding(.top, 34).padding(.bottom, 14)
            Group {
                switch tab {
                case .clock: ClockFace()
                case .timer: TimersView()
                case .stopwatch: StopwatchView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .foregroundStyle(cream)
        .background(LinearGradient(colors: [Color(hex: 0x1D2A4A), Palette.navy], startPoint: .top, endPoint: .bottom))
    }
}

// MARK: - Clock tab

private struct AnalogClock: View {
    var date: Date
    var body: some View {
        Canvas { ctx, size in
            let r = min(size.width, size.height) / 2 - 4, c = CGPoint(x: size.width / 2, y: size.height / 2)
            ctx.stroke(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)), with: .color(cream.opacity(0.5)), lineWidth: 2)
            func pt(_ a: Double, _ len: CGFloat) -> CGPoint { CGPoint(x: c.x + sin(a) * len, y: c.y - cos(a) * len) }
            for i in 0..<60 {
                let a = Double(i) * .pi / 30, big = i % 5 == 0
                var p = Path(); p.move(to: pt(a, r * (big ? 0.86 : 0.93))); p.addLine(to: pt(a, r * 0.97))
                ctx.stroke(p, with: .color(cream.opacity(big ? 0.8 : 0.3)), lineWidth: big ? 2 : 1)
            }
            let cal = Calendar.current
            let h = Double(cal.component(.hour, from: date) % 12), m = Double(cal.component(.minute, from: date)), s = Double(cal.component(.second, from: date))
            func hand(_ a: Double, _ len: CGFloat, _ w: CGFloat, _ col: Color) {
                var p = Path(); p.move(to: c); p.addLine(to: pt(a, len)); ctx.stroke(p, with: .color(col), style: StrokeStyle(lineWidth: w, lineCap: .round))
            }
            hand((h + m / 60) * .pi / 6, r * 0.5, 5, cream)
            hand((m + s / 60) * .pi / 30, r * 0.75, 3.5, cream)
            hand(s * .pi / 30, r * 0.85, 1.5, gold)
            ctx.fill(Path(ellipseIn: CGRect(x: c.x - 4, y: c.y - 4, width: 8, height: 8)), with: .color(gold))
        }
        .accessibilityLabel(Text(date, style: .time))
    }
}

private struct ClockFace: View {
    @AppStorage("clockZones") private var zonesRaw = ""
    @State private var picking = false
    @State private var filter = ""
    private var zones: [String] { zonesRaw.split(separator: ",").map(String.init) }

    var body: some View {
        Ticking { now in
            ScrollView {
                VStack(spacing: 14) {
                    HStack(spacing: 28) {
                        AnalogClock(date: now).frame(width: 220, height: 220)
                        VStack(spacing: 4) {
                            Text(now, format: .dateTime.hour().minute().second())
                                .font(.system(size: 46, weight: .light, design: .serif)).monospacedDigit()
                            Text(now, format: .dateTime.weekday(.wide).day().month(.wide)).font(.serif(15)).foregroundStyle(cream.opacity(0.7))
                        }
                        BunnyView(pose: isNight(now) ? .sleep : .sit, wear: isNight(now) ? [.nightcap] : []).frame(width: 90, height: 108)
                    }
                    .padding(.top, 6)
                    VStack(spacing: 0) {
                        ForEach(zones, id: \.self) { id in
                            if let tz = TimeZone(identifier: id) {
                                HStack {
                                    Text(id.split(separator: "/").last.map { $0.replacingOccurrences(of: "_", with: " ") } ?? id).font(.serif(15))
                                    Spacer()
                                    Text(isNight(now, tz) ? "night" : "day").font(.serif(12)).foregroundStyle(cream.opacity(0.5))
                                    Text(clock(now, tz, "EEE HH:mm")).monospacedDigit().font(.serif(15, .medium))
                                    Button { zonesRaw = zones.filter { $0 != id }.joined(separator: ",") } label: { Image(systemName: "xmark.circle.fill") }
                                        .buttonStyle(.plain).foregroundStyle(cream.opacity(0.4)).accessibilityLabel("Remove \(id)")
                                }
                                .padding(.vertical, 9)
                                Hairline(color: cream)
                            }
                        }
                    }
                    .frame(maxWidth: 420)
                    Button("Add time zone") { picking = true }.buttonStyle(Pill())
                        .popover(isPresented: $picking) { picker }
                }
                .padding(.horizontal, 24).padding(.bottom, 24).frame(maxWidth: .infinity)
            }
        }
    }

    private var picker: some View {
        let all = TimeZone.knownTimeZoneIdentifiers.filter { !zones.contains($0) && (filter.isEmpty || $0.localizedCaseInsensitiveContains(filter.replacingOccurrences(of: " ", with: "_"))) }
        return VStack {
            TextField("Search city", text: $filter).textFieldStyle(.roundedBorder)
            List(Array(all.prefix(80)), id: \.self) { id in
                Button(id.replacingOccurrences(of: "_", with: " ")) {
                    zonesRaw = (zones + [id]).joined(separator: ","); picking = false; filter = ""
                }.buttonStyle(.plain)
            }
        }
        .padding(12).frame(width: 280, height: 320)
    }
}

// MARK: - Timer tab

private struct TimersView: View {
    @State private var store = ClockStore.shared
    @State private var h = 0
    @State private var m = 5
    @State private var s = 0

    var body: some View {
        let anyRunning = store.timers.contains { $0.isRunning }
        Ticking(active: anyRunning) { now in
            ScrollView {
                VStack(spacing: 16) {
                    HStack(spacing: 8) {
                        ForEach([1, 5, 10, 25], id: \.self) { p in
                            Button("\(p) min") { store.add(Double(p) * 60) }.buttonStyle(Pill())
                        }
                    }
                    HStack(spacing: 6) {
                        field("h", $h, 23); field("m", $m, 59); field("s", $s, 59)
                        Button("Start") { store.add(Double(h * 3600 + m * 60 + s)) }.buttonStyle(Pill(strong: true))
                            .disabled(h + m + s == 0)
                    }
                    if store.timers.isEmpty {
                        BunnyView(pose: .sit).frame(width: 80, height: 96).opacity(0.8).padding(.top, 20)
                        Text("No timers yet").font(.serif(14)).foregroundStyle(cream.opacity(0.6))
                    }
                    ForEach(store.timers) { t in row(t, now) }
                }
                .padding(24).frame(maxWidth: .infinity)
            }
        }
    }

    private func field(_ unit: String, _ v: Binding<Int>, _ top: Int) -> some View {
        HStack(spacing: 2) {
            TextField(unit, value: v, format: .number).textFieldStyle(.roundedBorder).frame(width: 52).multilineTextAlignment(.trailing)
                .onChange(of: v.wrappedValue) { _, n in v.wrappedValue = min(top, max(0, n)) }
            Text(unit).font(.serif(13)).foregroundStyle(cream.opacity(0.6))
        }
    }

    private func row(_ t: TimerState, _ now: Date) -> some View {
        let done = t.isFinished(now: now)
        return HStack(spacing: 14) {
            if done { BunnyView(pose: .leap).frame(width: 44, height: 53) }
            VStack(alignment: .leading, spacing: 2) {
                Text(done ? "Time's up!" : hms(t.remaining(now: now))).font(.system(size: 30, weight: .light, design: .serif)).monospacedDigit()
                Text(hms(t.total) + " timer").font(.serif(12)).foregroundStyle(cream.opacity(0.55))
            }
            Spacer()
            if done {
                Button("Done") { store.remove(t.id) }.buttonStyle(Pill(strong: true))
            } else {
                Button(t.isRunning ? "Pause" : "Resume") { store.toggle(t.id) }.buttonStyle(Pill(strong: true))
                Button("Reset") { store.reset(t.id) }.buttonStyle(Pill())
                Button { store.remove(t.id) } label: { Image(systemName: "xmark") }.buttonStyle(Pill()).accessibilityLabel("Cancel timer")
            }
        }
        .padding(14).frame(maxWidth: 460)
        .background(cream.opacity(done ? 0.2 : 0.08), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .onChange(of: done) { _, d in if d { NSSound(named: "Glass")?.play() } }
    }
}

// MARK: - Stopwatch tab

private struct StopwatchView: View {
    @State private var store = ClockStore.shared

    var body: some View {
        let w = store.watch
        VStack(spacing: 16) {
            Ticking(active: w.isRunning) { now in
                Text(hms(w.elapsed(now: now).rounded(.down)))
                    .font(.system(size: 64, weight: .ultraLight, design: .serif)).monospacedDigit()
                    .accessibilityLabel("Elapsed \(hms(w.elapsed(now: now)))")
            }
            HStack(spacing: 10) {
                Button(w.isRunning ? "Pause" : "Start") { if w.isRunning { store.watch.pause(now: Date()) } else { store.watch.start(now: Date()) } }
                    .buttonStyle(Pill(strong: true))
                Button("Lap") { store.watch.lap(now: Date()) }.buttonStyle(Pill()).disabled(!w.isRunning)
                Button("Reset") { store.watch.reset() }.buttonStyle(Pill()).disabled(w.isRunning || w.elapsed(now: Date()) == 0)
            }
            let laps = w.lapTimes
            if laps.isEmpty {
                BunnyView(pose: .leap).frame(width: 70, height: 84).opacity(0.7)
            } else {
                List {
                    ForEach(Array(laps.enumerated().reversed()), id: \.offset) { i, l in
                        HStack { Text("Lap \(i + 1)"); Spacer(); Text(lapText(l)).monospacedDigit() }
                            .font(.serif(15)).listRowBackground(Color.clear)
                    }
                }
                .scrollContentBackground(.hidden).frame(maxWidth: 380)
            }
            Spacer(minLength: 0)
        }
        .padding(.top, 10)
    }
}
