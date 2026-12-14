import SwiftUI
import UserNotifications
import BunnSDK

// MARK: - Pure logic (dates, never ticks)

struct TimerState: Identifiable, Equatable, Codable {
    var id = UUID()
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
    /// Adds time to a running, paused or finished timer (a finished one counts from now).
    mutating func extend(_ s: TimeInterval, now: Date) {
        if let e = endsAt { endsAt = max(e, now).addingTimeInterval(s) } else { pausedLeft = (pausedLeft ?? 0) + s }
    }
}

struct StopwatchState: Equatable, Codable {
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
        var e = TimerState(total: 60); e.start(now: t0); e.extend(60, now: at(10))
        SelfTest.check(e.remaining(now: at(10)) == 110, "extend adds to a running timer")
        e.extend(60, now: at(500))
        SelfTest.check(e.remaining(now: at(500)) == 60 && !e.isFinished(now: at(530)), "extend restarts a finished timer from now")
        let back = try? JSONDecoder().decode(TimerState.self, from: JSONEncoder().encode(t))
        SelfTest.check(back == t, "timer survives a save and load")
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
        let noon = cal.date(from: DateComponents(year: 2026, month: 12, day: 14, hour: 12))!   // a Monday
        var once = AlarmItem(minutes: 7 * 60 + 30)
        SelfTest.check(once.next(after: noon, calendar: cal) == cal.date(from: DateComponents(year: 2026, month: 12, day: 15, hour: 7, minute: 30)), "alarm rings tomorrow morning")
        once.days = [2]   // Mondays
        SelfTest.check(once.next(after: noon, calendar: cal) == cal.date(from: DateComponents(year: 2026, month: 12, day: 21, hour: 7, minute: 30)), "weekday alarm picks the next Monday")
        once.enabled = false
        SelfTest.check(once.next(after: noon, calendar: cal) == nil, "switched-off alarm never rings")
        var f = FocusSession(); f.start(now: t0)
        SelfTest.check(f.remaining(now: at(60)) == 1440 && !f.isDue(now: at(1499)) && f.isDue(now: at(1500)), "focus counts 25 minutes")
        SelfTest.check(f.finish() && f.phase == .rest && !f.isRunning && f.remaining(now: at(2000)) == 0, "work round earns a carrot, then waits")
        f.start(now: at(2000))
        SelfTest.check(!f.finish() && f.phase == .work && f.round == 2, "rest ends into the next round, no carrot")
        SelfTest.check(ClockFeed.isNight(noon, tz: cal.timeZone, bedtime: 22 * 60, wake: 6 * 60) == false
                       && ClockFeed.isNight(noon.addingTimeInterval(11 * 3600), tz: cal.timeZone, bedtime: 22 * 60, wake: 6 * 60), "night runs from bedtime to wake time")
        SelfTest.check(ClockZones.parse("Europe/Oslo|Anna,Asia/Tokyo").map(\.label) == ["Anna", ""], "zone labels parse")
    }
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
struct Ticking<Content: View>: View {
    @Environment(SuiteVisibility.self) private var vis
    var active = true
    @ViewBuilder var content: (Date) -> Content
    var body: some View {
        TimelineView(SecondTick(paused: !vis.visible || !active)) { ctx in content(ctx.date) }
    }
}

