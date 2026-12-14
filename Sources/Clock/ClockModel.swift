import SwiftUI
import UserNotifications
import WidgetKit
import BunnSDK

// MARK: - Alarms, presets, focus sessions (pure, dates only)

struct AlarmItem: Identifiable, Codable, Equatable {
    var id = UUID()
    var label = ""
    var minutes: Int                 // after midnight
    var days: Set<Int> = []          // Calendar weekdays 1...7; empty rings once
    var enabled = true
    var armedFor: Date?              // a one-off's fire date, so it switches itself off after ringing

    /// The next time it rings after `now`, nil when switched off.
    func next(after now: Date = Date(), calendar cal: Calendar = .current) -> Date? {
        guard enabled else { return nil }
        let base = DateComponents(hour: minutes / 60, minute: minutes % 60, second: 0)
        if days.isEmpty { return cal.nextDate(after: now, matching: base, matchingPolicy: .nextTime) }
        return days.compactMap { d -> Date? in
            var c = base; c.weekday = d
            return cal.nextDate(after: now, matching: c, matchingPolicy: .nextTime)
        }.min()
    }
}

struct Preset: Identifiable, Codable, Equatable {
    var id = UUID()
    var label: String
    var seconds: TimeInterval
}

/// A pomodoro round. It stops at the end of each phase and waits, so a closed app never has to catch up.
struct FocusSession: Codable, Equatable {
    enum Phase: String, Codable { case work, rest }
    var phase = Phase.work
    var workMin = 25
    var restMin = 5
    var round = 1
    private(set) var endsAt: Date?
    private(set) var pausedLeft: TimeInterval?
    private(set) var finished = false     // the phase ended and nobody started the next one

    var total: TimeInterval { Double(phase == .work ? workMin : restMin) * 60 }
    var isRunning: Bool { endsAt != nil }
    func remaining(now: Date) -> TimeInterval { endsAt.map { max(0, $0.timeIntervalSince(now)) } ?? pausedLeft ?? (finished ? 0 : total) }
    func isDue(now: Date) -> Bool { endsAt.map { now >= $0 } ?? false }

    mutating func start(now: Date) {
        guard !isRunning else { return }
        endsAt = now.addingTimeInterval(pausedLeft ?? total); pausedLeft = nil; finished = false
    }
    mutating func pause(now: Date) { if isRunning { pausedLeft = remaining(now: now); endsAt = nil } }
    /// The phase ran out. Returns true when it was a work phase, which earns a carrot.
    mutating func finish() -> Bool {
        let earned = phase == .work
        endsAt = nil; pausedLeft = nil; finished = true
        if phase == .work { phase = .rest } else { phase = .work; round += 1 }
        return earned
    }
}

// MARK: - Store (survives tab switches and quits)

@MainActor @Observable
final class ClockStore {
    static let shared = ClockStore()

    var timers: [TimerState] = []
    var watch = StopwatchState()
    var presets: [Preset] = []
    var alarms: [AlarmItem] = []
    var focus: FocusSession?
    var carrots: [String: Int] = [:]          // "yyyy-MM-dd" -> finished focus rounds
    /// Set by `bunnsuite://clock/timer?m=5` and friends; `ClockRoot` takes it and clears it.
    var requestedTab: String?
    /// Bumped when something finishes, so the menu bar row and mark (which only read dates) redraw.
    private(set) var ringed = 0
    /// macOS has Bunnsuite's notifications switched off, so alarms and timers cannot ring while the app is closed.
    private(set) var notifyDenied = false
    /// Bumped on each whole minute while something counts down and the menu bar mark is on: the label is drawn as a
    /// picture and cannot run a timeline of its own, so it redraws from this.
    private(set) var minuteTick = 0
    @ObservationIgnored private var minuteTimer: Foundation.Timer?

    @ObservationIgnored private var fire: Foundation.Timer?
    @ObservationIgnored private var rang: Set<UUID> = []
    @ObservationIgnored private var launched = false
    @ObservationIgnored private let noteDelegate = ClockNoteDelegate()

    static let defaultPresets = [Preset(label: "1 min", seconds: 60), Preset(label: "5 min", seconds: 300),
                                 Preset(label: "10 min", seconds: 600), Preset(label: "25 min", seconds: 1500)]

    private init() {
        func load<T: Decodable>(_ key: String) -> T? { UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) } }
        timers = load("clockTimers") ?? []
        watch = load("clockWatch") ?? StopwatchState()
        presets = load("clockPresets") ?? Self.defaultPresets
        alarms = load("clockAlarms") ?? []
        focus = load("clockFocus")
        carrots = load("clockCarrots") ?? [:]
    }

    private func save() {
        func put<T: Encodable>(_ v: T, _ key: String) { UserDefaults.standard.set(try? JSONEncoder().encode(v), forKey: key) }
        put(timers, "clockTimers"); put(watch, "clockWatch"); put(presets, "clockPresets")
        put(alarms, "clockAlarms"); put(focus, "clockFocus"); put(carrots, "clockCarrots")
    }

    /// Everything that changes state ends here: save it, re-arm the one wake-up, refresh the widget and menu bar.
    private func changed() {
        save(); settleAlarms(); armNext(); publish()
    }

    /// At launch (menu bar label): notification actions, wake-up for what is already running, a fresh widget feed.
    func launch() {
        guard !launched else { return }
        launched = true
        ClockNote.setUp(delegate: noteDelegate)
        refreshNotifyState()
        for t in timers where t.isFinished(now: Date()) { rang.insert(t.id) }   // finished while closed: the notification rang
        if let f = focus, f.isDue(now: Date()) { endFocusPhase() }
        ClockNote.bedtimeReminder()
        changed()
    }

    // MARK: Timers

    func add(_ seconds: TimeInterval, label: String = "") {
        guard seconds > 0 else { return }
        var t = TimerState(total: seconds, label: label)
        t.start(now: Date()); timers.append(t); ClockNote.schedule(t); changed()
    }
    func toggle(_ id: UUID) {
        guard let i = timers.firstIndex(where: { $0.id == id }) else { return }
        if timers[i].isRunning { timers[i].pause(now: Date()); ClockNote.cancel(id) }
        else { timers[i].start(now: Date()); rang.remove(id); ClockNote.schedule(timers[i]) }
        changed()
    }
    func remove(_ id: UUID) { timers.removeAll { $0.id == id }; ClockNote.cancel(id); changed() }
    func reset(_ id: UUID) {
        guard let i = timers.firstIndex(where: { $0.id == id }) else { return }
        timers[i].reset(); rang.remove(id); ClockNote.cancel(id); changed()
    }
    func extend(_ id: UUID, by seconds: TimeInterval) {
        guard let i = timers.firstIndex(where: { $0.id == id }) else { return }
        timers[i].extend(seconds, now: Date()); rang.remove(id); ClockNote.schedule(timers[i]); changed()
    }
    func restart(_ id: UUID) {
        guard let i = timers.firstIndex(where: { $0.id == id }) else { return }
        timers[i].reset(); timers[i].start(now: Date()); rang.remove(id); ClockNote.schedule(timers[i]); changed()
    }
    func rename(_ id: UUID, _ label: String) {
        guard let i = timers.firstIndex(where: { $0.id == id }) else { return }
        timers[i].label = label; if timers[i].isRunning { ClockNote.schedule(timers[i]) }; changed()
    }

    func refreshNotifyState() {
        ClockNote.status { [weak self] denied in Task { @MainActor in self?.notifyDenied = denied } }
    }

    /// Books everything again, so notifications already waiting pick up a newly chosen sound.
    func rebook() {
        for t in timers where t.isRunning && !t.isFinished(now: Date()) { ClockNote.schedule(t) }
        if let f = focus, f.isRunning { ClockNote.scheduleFocus(f) }
        ClockNote.scheduleAlarms(alarms); ClockNote.bedtimeReminder()
    }

    // MARK: Stopwatch

    func stopwatch(_ edit: (inout StopwatchState) -> Void) { edit(&watch); changed() }

    // MARK: Presets

    func addPreset(label: String, seconds: TimeInterval) {
        guard seconds > 0 else { return }
        presets.append(Preset(label: label.isEmpty ? Self.describe(seconds) : label, seconds: seconds)); changed()
    }
    func removePreset(_ id: UUID) { presets.removeAll { $0.id == id }; changed() }
    static func describe(_ s: TimeInterval) -> String {
        let n = Int(s), h = n / 3600, m = n % 3600 / 60, sec = n % 60
        return [h > 0 ? "\(h) h" : nil, m > 0 ? "\(m) min" : nil, sec > 0 ? "\(sec) s" : nil].compactMap { $0 }.joined(separator: " ")
    }

    // MARK: Alarms

    func saveAlarm(_ a: AlarmItem) {
        if let i = alarms.firstIndex(where: { $0.id == a.id }) { alarms[i] = a } else { alarms.append(a) }
        alarms.sort { $0.minutes < $1.minutes }
        changed()
    }
    func removeAlarm(_ id: UUID) { alarms.removeAll { $0.id == id }; changed() }
    func nextAlarm(now: Date = Date()) -> (alarm: AlarmItem, at: Date)? {
        alarms.compactMap { a in a.next(after: now).map { (a, $0) } }.min { $0.1 < $1.1 }
    }

    /// Re-books every alarm with the system (so they ring with the app closed) and switches off one-offs that rang.
    private func settleAlarms() {
        let now = Date()
        for i in alarms.indices where alarms[i].days.isEmpty {
            if let was = alarms[i].armedFor, was <= now { alarms[i].enabled = false; alarms[i].armedFor = nil }
            alarms[i].armedFor = alarms[i].enabled ? (alarms[i].armedFor ?? alarms[i].next(after: now)) : nil
        }
        ClockNote.scheduleAlarms(alarms)
    }

    // MARK: Focus

    func startFocus(workMin: Int? = nil, restMin: Int? = nil) {
        var f = focus ?? FocusSession()
        if let workMin, let restMin, !f.isRunning { f = FocusSession(phase: .work, workMin: workMin, restMin: restMin, round: f.round) }
        f.start(now: Date()); focus = f; ClockNote.scheduleFocus(f); changed()
    }
    func toggleFocus() {
        guard var f = focus else { return startFocus() }
        if f.isRunning { f.pause(now: Date()); focus = f; ClockNote.cancelFocus() } else { f.start(now: Date()); focus = f; ClockNote.scheduleFocus(f) }
        changed()
    }
    func stopFocus() { focus = nil; ClockNote.cancelFocus(); changed() }

    private func endFocusPhase() {
        guard var f = focus else { return }
        if f.finish() { carrots[Self.dayKey(Date()), default: 0] += 1 }
        focus = f
    }
    static func dayKey(_ d: Date) -> String { d.formatted(.iso8601.year().month().day().dateSeparator(.dash)) }
    /// Rounds per day for the last seven days, oldest first.
    func week(now: Date = Date()) -> [(day: Date, n: Int)] {
        (0..<7).reversed().map { i in
            let d = Calendar.current.date(byAdding: .day, value: -i, to: now) ?? now
            return (d, carrots[Self.dayKey(d)] ?? 0)
        }
    }

    // MARK: What is counting down now (the menu bar row, the label mark, the widget)

    func runningTimers(now: Date = Date()) -> [TimerState] {
        timers.filter { $0.isRunning && !$0.isFinished(now: now) }.sorted { ($0.endsAt ?? .distantFuture) < ($1.endsAt ?? .distantFuture) }
    }
    var hasActivity: Bool { timers.contains { $0.isRunning } || (focus?.isRunning ?? false) }

    // MARK: One wake-up, no polling

    /// A single timer for the nearest deadline. It plays the sound when the app is in front (the system shows no banner
    /// then), moves a focus round on, and arms the next one.
    private func armNext() {
        armMinute()
        fire?.invalidate(); fire = nil
        let now = Date()
        let due = (timers.compactMap { $0.isRunning && !rang.contains($0.id) ? $0.endsAt : nil } + [focus?.endsAt].compactMap { $0 }).min()
        guard let due else { return }
        let t = Foundation.Timer(fireAt: max(due, now.addingTimeInterval(0.2)), interval: 0, target: self, selector: #selector(ring), userInfo: nil, repeats: false)
        t.tolerance = 0.5
        RunLoop.main.add(t, forMode: .common)
        fire = t
    }

    /// Called when the menu bar mark is switched on or off.
    func refreshLabel() { armMinute(); minuteTick += 1 }

    private func armMinute() {
        minuteTimer?.invalidate(); minuteTimer = nil
        guard UserDefaults.standard.bool(forKey: "clockLabelMark"), hasActivity else { return }
        let next = Date(timeIntervalSinceReferenceDate: (Date().timeIntervalSinceReferenceDate / 60).rounded(.down) * 60 + 60)
        let t = Foundation.Timer(fire: next, interval: 0, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.minuteTick += 1; self?.armMinute() }
        }
        t.tolerance = 2
        RunLoop.main.add(t, forMode: .common)
        minuteTimer = t
    }

    @objc private func ring() {
        let now = Date()
        var any = false
        for t in timers where t.isFinished(now: now) && !rang.contains(t.id) { rang.insert(t.id); any = true }
        if let f = focus, f.isDue(now: now) { endFocusPhase(); any = true }
        if any, NSApp.isActive { NSSound(named: NSSound.Name(UserDefaults.standard.string(forKey: "clockSound") ?? "Glass"))?.play() }
        ringed += 1
        changed()
    }

    // MARK: Notification buttons and links

    func noteAction(_ action: String, id: String?) {
        guard let id = id.flatMap(UUID.init) else { return }
        if action == ClockNote.plusOne { extend(id, by: 60) } else if action == ClockNote.again { restart(id) }
    }

    /// `bunnsuite://clock/timer?m=5&label=Tea` starts a timer; `.../focus` starts a focus round; any other path just opens the tab.
    func handle(_ url: URL) {
        let parts = url.pathComponents.filter { $0 != "/" }
        let q = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func v(_ k: String) -> String? { q.first { $0.name == k }?.value }
        switch parts.first {
        case "timer":
            if let m = v("m").flatMap(Double.init), m > 0, m <= 1440 { add(m * 60, label: v("label") ?? "") }
            requestedTab = "timer"
        case "focus": requestedTab = "focus"
        case "alarm": requestedTab = "alarm"
        default: break
        }
    }

    // MARK: Widget feed

    private var bedtime: Int? { UserDefaults.standard.object(forKey: "clockBedtime").flatMap { $0 as? Int }.flatMap { $0 >= 0 ? $0 : nil } }
    private var wake: Int { UserDefaults.standard.object(forKey: "clockWake") as? Int ?? 7 * 60 }

    func publish() {
        let now = Date()
        var items: [ClockFeed.Item] = timers.filter { !$0.isFinished(now: now) }
            .map { .init(kind: "timer", label: $0.label, endsAt: $0.endsAt, left: $0.isRunning ? 0 : $0.remaining(now: now)) }
        if let f = focus, !f.finished || f.isRunning {
            items.append(.init(kind: "focus", label: f.phase == .work ? "Focus" : "Rest", endsAt: f.endsAt, left: f.isRunning ? 0 : f.remaining(now: now)))
        }
        if let a = nextAlarm(now: now), a.at.timeIntervalSince(now) < 86_400 {
            items.append(.init(kind: "alarm", label: a.alarm.label, endsAt: a.at, left: 0))
        }
        items.sort { ($0.endsAt != nil ? 0 : 1, $0.endsAt ?? .distantFuture) < ($1.endsAt != nil ? 0 : 1, $1.endsAt ?? .distantFuture) }
        let zones = ClockZones.withPartner(ClockZones.parse(UserDefaults.standard.string(forKey: "clockZones") ?? ""))
            .map { ClockFeed.Zone(id: $0.id, name: $0.label.isEmpty ? ClockStore.cityName($0.id) : $0.label) }
        var feed = ClockFeed(updated: now, items: items, zones: zones, bedtime: bedtime, wake: wake,
                         presets: presets.prefix(3).map { .init(label: $0.label, seconds: $0.seconds) })
        // `updated` would make every write differ; compare without it.
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .secondsSince1970
        let old = ClockFeed.load()
        if let old, old.items == feed.items, old.zones == feed.zones, old.bedtime == feed.bedtime, old.wake == feed.wake, old.presets == feed.presets { return }
        feed.updated = now
        guard let data = try? enc.encode(feed) else { return }
        try? FileManager.default.createDirectory(at: WidgetFeed.folder, withIntermediateDirectories: true)
        try? data.write(to: ClockFeed.file, options: .atomic)
        writeBunnies()
        WidgetCenter.shared.reloadTimelines(ofKind: "app.bunnsuite.clock")
    }

    static func cityName(_ id: String) -> String {
        id.split(separator: "/").last.map { $0.replacingOccurrences(of: "_", with: " ") } ?? id
    }

    /// The widget cannot draw the bunny, so the app saves two poses once.
    private func writeBunnies() {
        for (name, pose, wear) in [("sit", BunnyPose.sit, [BunnyAccessory.tuxedo]), ("sleep", .sleep, [.tuxedo, .nightcap])]
        where !FileManager.default.fileExists(atPath: ClockFeed.bunnyURL(name).path) {
            let r = ImageRenderer(content: BunnyView(pose: pose, wear: wear).frame(width: 100, height: 120))
            r.scale = 2
            if let cg = r.cgImage, let png = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:]) {
                try? png.write(to: ClockFeed.bunnyURL(name), options: .atomic)
            }
        }
    }
}

/// The saved world clocks: "Europe/Oslo" or "Europe/Oslo|Anna" (a name of your own), comma separated.
enum ClockZones {
    static func parse(_ raw: String) -> [(id: String, label: String)] {
        raw.split(separator: ",").map { part in
            let p = part.split(separator: "|", maxSplits: 1).map(String.init)
            return (p[0], p.count > 1 ? p[1] : "")
        }
    }
    /// The saved zones with your partner's in front, when Bunnshare has seen it.
    static func withPartner(_ saved: [(id: String, label: String)]) -> [(id: String, label: String)] {
        guard let z = Pairing.partnerZone, TimeZone(identifier: z) != nil else { return saved }
        return [(z, Pairing.partnerName ?? "Partner")] + saved.filter { $0.id != z || !$0.label.isEmpty }
    }
    static func encode(_ z: [(id: String, label: String)]) -> String {
        z.map { $0.label.isEmpty ? $0.id : "\($0.id)|\($0.label.replacingOccurrences(of: ",", with: " "))" }.joined(separator: ",")
    }
}

// MARK: - Notifications (alarms, timers, focus, bedtime)

final class ClockNoteDelegate: NSObject, UNUserNotificationCenterDelegate {
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler done: @escaping () -> Void) {
        let action = response.actionIdentifier, id = response.notification.request.content.userInfo["id"] as? String
        // A weather notification (tap or "Open forecast"): show that place.
        if let place = response.notification.request.content.userInfo["place"] as? String, action != UNNotificationDismissActionIdentifier,
           let url = URL(string: "bunnsuite://weather?place=\(place.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "")") {
            Task { @MainActor in NSApp.activate(ignoringOtherApps: true); NSWorkspace.shared.open(url) }
            done(); return
        }
        Task { @MainActor in ClockStore.shared.noteAction(action, id: id) }
        done()
    }
}

enum ClockNote {
    static let plusOne = "bunnclock.plus1", again = "bunnclock.again", category = "bunnclock.timer"
    // The bare .build binary has no bundle, and UNUserNotificationCenter crashes without one.
    private static var center: UNUserNotificationCenter? { Bundle.main.bundleIdentifier == nil ? nil : .current() }
    private static var asked = false

    /// The sound picked in the Timer tab, from the copies bundled into the app; the default sound if one is missing.
    private static var sound: UNNotificationSound {
        let name = UserDefaults.standard.string(forKey: "clockSound") ?? "Glass"
        return Bundle.main.url(forResource: name, withExtension: "aiff") == nil ? .default : UNNotificationSound(named: UNNotificationSoundName("\(name).aiff"))
    }

    /// Calls back with true when the user has switched Bunnsuite's notifications off in System Settings.
    static func status(_ done: @escaping @Sendable (Bool) -> Void) {
        guard let center else { return done(false) }
        center.getNotificationSettings { done($0.authorizationStatus == .denied) }
    }
    static func setUp(delegate: UNUserNotificationCenterDelegate) {
        guard let center else { return }
        center.delegate = delegate
        center.setNotificationCategories([UNNotificationCategory(identifier: category, actions: [
            UNNotificationAction(identifier: plusOne, title: "+1 min"),
            UNNotificationAction(identifier: again, title: "Restart")], intentIdentifiers: []),
            // shortcut: Bunnclock is the app's one notification delegate, so it also routes Bunnweather's (same ids as Nudge);
            // move the delegate into the core when Weather becomes a standard app (0.10).
            UNNotificationCategory(identifier: "bunnweather.forecast", actions: [
                UNNotificationAction(identifier: "bunnweather.open", title: "Open forecast", options: [.foreground])], intentIdentifiers: [])])
    }
    private static func ask() {
        guard let center, !asked else { return }
        asked = true; center.requestAuthorization(options: [.alert, .sound]) { _, _ in Task { @MainActor in ClockStore.shared.refreshNotifyState() } }
    }
    private static func content(_ title: String, _ body: String, id: String? = nil, actions: Bool = false) -> UNMutableNotificationContent {
        let c = UNMutableNotificationContent()
        c.title = title; c.body = body; c.sound = sound
        if let id { c.userInfo = ["id": id] }
        if actions { c.categoryIdentifier = category }
        return c
    }

    static func schedule(_ t: TimerState) {
        guard let center else { return }
        ask()
        let c = content(t.label.isEmpty ? "Timer done" : t.label, "Your bunny says time is up.", id: t.id.uuidString, actions: true)
        center.add(UNNotificationRequest(identifier: "bunnclock.\(t.id)", content: c,
                                         trigger: UNTimeIntervalNotificationTrigger(timeInterval: max(1, t.remaining(now: Date())), repeats: false)))
    }
    static func cancel(_ id: UUID) { center?.removePendingNotificationRequests(withIdentifiers: ["bunnclock.\(id)"]) }

    static func scheduleFocus(_ f: FocusSession) {
        guard let center else { return }
        ask()
        let work = f.phase == .work
        let c = content(work ? "Focus round done" : "Break over", work ? "A carrot for you. Time for a rest." : "Ready for the next round?")
        center.add(UNNotificationRequest(identifier: "bunnclock.focus", content: c,
                                         trigger: UNTimeIntervalNotificationTrigger(timeInterval: max(1, f.remaining(now: Date())), repeats: false)))
    }
    static func cancelFocus() { center?.removePendingNotificationRequests(withIdentifiers: ["bunnclock.focus"]) }

    /// Replaces every alarm request: one per weekday for repeating alarms, one dated request for a one-off.
    static func scheduleAlarms(_ alarms: [AlarmItem]) {
        guard let center else { return }
        center.getPendingNotificationRequests { pending in
            center.removePendingNotificationRequests(withIdentifiers: pending.map(\.identifier).filter { $0.hasPrefix("bunnclock.alarm.") })
            let cal = Calendar.current
            for a in alarms where a.enabled {
                let title = a.label.isEmpty ? "Alarm" : a.label
                if a.days.isEmpty, let at = a.armedFor ?? a.next() {
                    let comps = cal.dateComponents([.year, .month, .day, .hour, .minute], from: at)
                    center.add(UNNotificationRequest(identifier: "bunnclock.alarm.\(a.id).once", content: content(title, "Your bunny is up."),
                                                     trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)))
                } else {
                    for d in a.days {
                        let comps = DateComponents(hour: a.minutes / 60, minute: a.minutes % 60, weekday: d)
                        center.add(UNNotificationRequest(identifier: "bunnclock.alarm.\(a.id).\(d)", content: content(title, "Your bunny is up."),
                                                         trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: true)))
                    }
                }
            }
        }
        if !alarms.isEmpty { ask() }
    }

    /// A daily wind-down nudge 30 minutes before the bedtime set in the Clock tab.
    static func bedtimeReminder() {
        guard let center else { return }
        center.removePendingNotificationRequests(withIdentifiers: ["bunnclock.bedtime"])
        guard let bed = UserDefaults.standard.object(forKey: "clockBedtime") as? Int, bed >= 0 else { return }
        ask()
        let m = (bed - 30 + 1440) % 1440
        center.add(UNNotificationRequest(identifier: "bunnclock.bedtime", content: content("Wind down", "Your bunny is getting sleepy."),
                                         trigger: UNCalendarNotificationTrigger(dateMatching: DateComponents(hour: m / 60, minute: m % 60), repeats: true)))
    }
}
