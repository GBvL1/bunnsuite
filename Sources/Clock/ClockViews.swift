import SwiftUI
import BunnSDK

// MARK: - Formatting / look

private let cream = Palette.creamBase, gold = Palette.gold
private let pal = Palette.make(.night, .clear)
private let tabSpring = Animation.spring(duration: 0.32, bounce: 0.3)

private func hms(_ s: TimeInterval) -> String {
    let n = Int(s.rounded(.up)); let h = n / 3600, m = n % 3600 / 60, sec = n % 60
    return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%02d:%02d", m, sec)
}
/// 00:12.3, or 1:02:12.3 past the hour.
private func tenths(_ s: TimeInterval) -> String {
    let n = Int(s * 10), h = n / 36000, m = n / 600 % 60, sec = n / 10 % 60, t = n % 10
    return h > 0 ? String(format: "%d:%02d:%02d.%d", h, m, sec, t) : String(format: "%02d:%02d.%d", m, sec, t)
}

// MARK: - House pieces for this app

/// Glass card like the other apps' cards, with an optional serif title.
private struct ClockCard<Content: View>: View {
    var title: String? = nil
    var symbol = "circle"
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let title {
                Label(title, systemImage: symbol).font(.serif(13.5, .medium)).foregroundStyle(pal.inkSoft)
            }
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background {
            let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
            shape.fill(.ultraThinMaterial.opacity(0.35))
            shape.fill(pal.glass)
            shape.strokeBorder(pal.ink.opacity(0.1), lineWidth: 0.5)
        }
    }
}

private typealias RoundIcon = BunnyIconStyle

/// A number with a minus and a plus button. `wrap` rolls over at the ends (hours), otherwise it stops.
private struct TimeStepper: View {
    @Binding var value: Int
    var range: ClosedRange<Int>
    var step = 1
    var wrap = false
    var pad = false
    var unit: String? = nil
    var big = false
    @Environment(\.accessibilityReduceMotion) private var reduce

    private func bump(_ d: Int) {
        let n = value + d * step
        if wrap {
            let span = range.count
            value = range.lowerBound + ((n - range.lowerBound) % span + span) % span
        } else { value = min(range.upperBound, max(range.lowerBound, n)) }
    }

    var body: some View {
        HStack(spacing: big ? 8 : 4) {
            Button { bump(-1) } label: { Image(systemName: "minus") }
                .buttonStyle(RoundIcon(size: big ? 34 : 26)).accessibilityLabel("Less \(unit ?? "")")
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(pad ? String(format: "%02d", value) : "\(value)")
                    .font(.system(size: big ? 36 : 20, weight: .light, design: .serif)).monospacedDigit()
                    .contentTransition(.numericText(value: Double(value)))
                if let unit { Text(unit).font(.serif(12)).foregroundStyle(pal.inkSoft) }
            }
            .frame(minWidth: big ? 56 : 40)
            Button { bump(1) } label: { Image(systemName: "plus") }
                .buttonStyle(RoundIcon(size: big ? 34 : 26)).accessibilityLabel("More \(unit ?? "")")
        }
        .animation(reduce ? nil : .snappy(duration: 0.2), value: value)
    }
}

/// Hours and minutes of a time of day kept as minutes after midnight.
private struct TimeOfDayPicker: View {
    @Binding var minutes: Int
    var big = false
    var body: some View {
        HStack(spacing: big ? 10 : 4) {
            TimeStepper(value: Binding(get: { minutes / 60 }, set: { minutes = $0 * 60 + minutes % 60 }),
                        range: 0...23, wrap: true, pad: true, unit: big ? nil : "h", big: big)
            if big { Text(":").font(.system(size: 30, weight: .light, design: .serif)).foregroundStyle(pal.inkSoft) }
            TimeStepper(value: Binding(get: { minutes % 60 }, set: { minutes = minutes / 60 * 60 + $0 }),
                        range: 0...59, step: big ? 1 : 5, wrap: true, pad: true, unit: big ? nil : "m", big: big)
        }
    }
}

private struct EmptyBunny: View {
    var pose: BunnyPose = .sit
    var wear: [BunnyAccessory] = []
    var title: String
    var hint: String
    var body: some View {
        VStack(spacing: 6) {
            BunnyView(pose: pose, wear: wear).frame(width: 80, height: 96).opacity(0.85)
            Text(title).font(.serif(16, .medium))
            Text(hint).font(.serif(13)).foregroundStyle(pal.inkSoft).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity).padding(.top, 24)
    }
}

/// Shown on the tabs that rely on notifications when macOS has them switched off for Bunnsuite.
private struct NotifyOffNote: View {
    @State private var store = ClockStore.shared
    var body: some View {
        Group { if store.notifyDenied { note } }.onAppear { store.refreshNotifyState() }
    }
    private var note: some View {
        HStack(spacing: 10) {
            Image(systemName: "bell.slash.fill").foregroundStyle(Color(hex: 0xFF9C94))
            Text("Notifications are off for Bunnsuite, so timers and alarms won't ring while the app is closed.").font(.serif(13))
            Spacer(minLength: 8)
            Button("Open Settings") { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension")!) }
                .buttonStyle(BunnyButtonStyle())
        }
        .padding(12).frame(maxWidth: .infinity)
        .background(Color(hex: 0xE5584D).opacity(0.16), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

private enum ClockTab: String, CaseIterable {
    case clock = "Clock", timer = "Timer", stopwatch = "Stopwatch", alarms = "Alarms", focus = "Focus"
    /// The name a `bunnsuite://clock/<name>` link or the store uses.
    static func named(_ n: String) -> ClockTab? { n == "alarm" ? .alarms : allCases.first { $0.rawValue.lowercased() == n } }
}

/// Every tab scrolls inside the same centred column, like Bunnshare.
private struct Column<Content: View>: View {
    var width: CGFloat = 640
    @ViewBuilder var content: Content
    var body: some View {
        ScrollView {
            VStack(spacing: 14) { content }
                .frame(maxWidth: width)
                .padding(.horizontal, 24).padding(.bottom, 16)
                .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.never)
    }
}

// MARK: - Root

struct ClockRoot: View {
    @AppStorage("clockTab") private var tabRaw = ClockTab.clock.rawValue
    @State private var store = ClockStore.shared

    var body: some View {
        let tab = ClockTab(rawValue: tabRaw) ?? .clock
        VStack(alignment: .leading, spacing: 16) {
            header(tab)
            Group {
                switch tab {
                case .clock: ClockFace()
                case .timer: TimersView()
                case .stopwatch: StopwatchView()
                case .alarms: AlarmsView()
                case .focus: FocusView()
                }
            }
            .id(tab).transition(.opacity)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.top, 34)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .animation(.easeOut(duration: 0.18), value: tabRaw)
        .background(LinearGradient(colors: [pal.top, pal.bottom], startPoint: .top, endPoint: .bottom))
        .foregroundStyle(pal.ink)
        .environment(\.colorScheme, .dark)
        .background {   // ⌘1 to ⌘5 switch tabs
            HStack {
                ForEach(Array(ClockTab.allCases.enumerated()), id: \.offset) { i, t in
                    Button(t.rawValue) { tabRaw = t.rawValue }.keyboardShortcut(KeyEquivalent(Character("\(i + 1)")), modifiers: .command)
                }
            }.opacity(0).frame(width: 0, height: 0).accessibilityHidden(true)
        }
        .onAppear { open(store.requestedTab) ; if store.requestedTab == nil { openBusy() } }
        .onChange(of: store.requestedTab) { _, r in open(r) }
    }

    private func header(_ tab: ClockTab) -> some View {
        HStack(spacing: 12) {
            BunnyView().frame(width: 28, height: 34)
            Text(SuiteApp.clock.title).font(.serif(26, .semibold))
            Spacer()
            BunnyChips(options: ClockTab.allCases.map { (id: $0.rawValue, label: $0.rawValue) },
                       selection: Binding(get: { tab.rawValue }, set: { tabRaw = $0 }))
        }
        .padding(.horizontal, 24)
    }

    private func open(_ name: String?) {
        guard let name, let t = ClockTab.named(name) else { return }
        tabRaw = t.rawValue; store.requestedTab = nil
    }
    /// Coming back while something counts down: land on it instead of the plain clock.
    private func openBusy() {
        guard tabRaw == ClockTab.clock.rawValue else { return }
        if !store.runningTimers().isEmpty { tabRaw = ClockTab.timer.rawValue } else if store.focus?.isRunning == true { tabRaw = ClockTab.focus.rawValue }
    }
}

// MARK: - Clock tab

private struct AnalogClock: View {
    var date: Date
    var asleep = false
    var body: some View {
        Canvas { ctx, size in
            let r = min(size.width, size.height) / 2 - 4, c = CGPoint(x: size.width / 2, y: size.height / 2)
            let disc = Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
            ctx.fill(disc, with: .color(Color.white.opacity(0.05)))
            ctx.stroke(disc, with: .color((asleep ? Color(hex: 0x8497D8) : gold).opacity(0.8)), lineWidth: 3)
            func pt(_ a: Double, _ len: CGFloat) -> CGPoint { CGPoint(x: c.x + sin(a) * len, y: c.y - cos(a) * len) }
            for i in 0..<60 {
                let a = Double(i) * .pi / 30, big = i % 5 == 0
                var p = Path(); p.move(to: pt(a, r * (big ? 0.84 : 0.92))); p.addLine(to: pt(a, r * 0.96))
                ctx.stroke(p, with: .color(cream.opacity(big ? 0.8 : 0.28)), style: StrokeStyle(lineWidth: big ? 2.5 : 1, lineCap: .round))
            }
            let cal = Calendar.current
            let h = Double(cal.component(.hour, from: date) % 12), m = Double(cal.component(.minute, from: date)), s = Double(cal.component(.second, from: date))
            func hand(_ a: Double, _ len: CGFloat, _ w: CGFloat, _ col: Color) {
                var p = Path(); p.move(to: c); p.addLine(to: pt(a, len)); ctx.stroke(p, with: .color(col), style: StrokeStyle(lineWidth: w, lineCap: .round))
            }
            hand((h + m / 60) * .pi / 6, r * 0.5, 5.5, cream)
            hand((m + s / 60) * .pi / 30, r * 0.76, 4, cream)
            hand(s * .pi / 30, r * 0.86, 1.5, gold)
            ctx.fill(Path(ellipseIn: CGRect(x: c.x - 5, y: c.y - 5, width: 10, height: 10)), with: .color(gold))
        }
        .accessibilityLabel(Text(date, style: .time))
    }
}

/// The whole day as a bar: daylight in gold, a dot for now.
private struct SunBar: View {
    var now: Date
    var rise: Date
    var set: Date
    private func f(_ d: Date) -> Double { min(1, max(0, d.timeIntervalSince(Calendar.current.startOfDay(for: now)) / 86_400)) }
    var body: some View {
        GeometryReader { g in
            let w = g.size.width
            ZStack(alignment: .leading) {
                Capsule().fill(cream.opacity(0.12))
                Capsule().fill(gold.opacity(0.55)).frame(width: max(2, (f(set) - f(rise)) * w)).offset(x: f(rise) * w)
                Circle().fill(cream).frame(width: 10, height: 10).offset(x: f(now) * w - 5)
            }
        }
        .frame(height: 8).accessibilityHidden(true)
    }
}

private struct ClockFace: View {
    @Environment(PlacesStore.self) private var places
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var store = ClockStore.shared
    @AppStorage("clockZones") private var zonesRaw = ""
    @AppStorage("clockBedtime") private var bed = -1
    @AppStorage("clockWake") private var wake = 7 * 60
    @State private var picking = false
    @State private var filter = ""
    @State private var zoneName = ""
    @State private var planning = false
    @State private var slot = 18.0          // half hours after local midnight
    @State private var event: EventFeed.Event?
    @State private var added: Bool?          // nil = not tried, false = failed
    private var zones: [(id: String, label: String)] { ClockZones.parse(zonesRaw) }
    /// What is shown: your zones plus your partner's, which only Bunnshare can remove.
    private var shown: [(id: String, label: String)] { ClockZones.withPartner(zones) }

    private func night(_ d: Date, _ tz: TimeZone) -> Bool {
        tz == .current ? ClockFeed.isNight(d, bedtime: bed >= 0 ? bed : nil, wake: wake) : ClockFeed.isNight(d, tz: tz, bedtime: nil, wake: 7 * 60)
    }
    private func zoneTitle(_ z: (id: String, label: String)) -> String { z.label.isEmpty ? ClockStore.cityName(z.id) : z.label }
    private func offset(_ tz: TimeZone, _ now: Date) -> String {
        let h = Double(tz.secondsFromGMT(for: now) - TimeZone.current.secondsFromGMT(for: now)) / 3600
        return h == 0 ? "same time" : String(format: "%+g h", h)
    }

    var body: some View {
        Ticking { now in
            Column(width: 900) {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: 14) {
                        mainCard(now).frame(minWidth: 340)
                        side(now).frame(minWidth: 340)
                    }
                    VStack(spacing: 14) { mainCard(now); side(now) }
                }
            }
        }
        .onAppear { event = EventFeed.load()?.events.first { $0.end > Date() } }
        .onChange(of: zonesRaw) { store.publish() }
        .onChange(of: bed) { ClockNote.bedtimeReminder(); store.publish() }
        .onChange(of: wake) { store.publish() }
    }

    // MARK: Left: the dial

    private func mainCard(_ now: Date) -> some View {
        let asleep = night(now, .current)
        return ClockCard {
            ZStack(alignment: .topTrailing) {
                VStack(spacing: 8) {
                    AnalogClock(date: now, asleep: asleep).frame(width: 220, height: 220)
                    Text(now, format: .dateTime.hour().minute().second())
                        .font(.system(size: 46, weight: .light, design: .serif)).monospacedDigit()
                    Text(now, format: .dateTime.weekday(.wide).day().month(.wide)).font(.serif(15)).foregroundStyle(pal.inkSoft)
                    sun(now)
                }
                .frame(maxWidth: .infinity)
                BunnyView(pose: asleep ? .sleep : .sit, wear: asleep ? [.nightcap] : []).frame(width: 52, height: 62)
            }
        }
    }

    // Sunrise, sunset and golden hour for the place you are in.
    @ViewBuilder private func sun(_ now: Date) -> some View {
        if let p = places.here ?? places.selected,
           let t = Sun.times(day: now, tz: TimeZone(identifier: p.timezone ?? "") ?? .current, lat: p.lat, lon: p.lon) {
            VStack(spacing: 6) {
                SunBar(now: now, rise: t.rise, set: t.set).frame(width: 220)
                Label("\(t.rise.formatted(date: .omitted, time: .shortened)) – \(t.set.formatted(date: .omitted, time: .shortened)) · golden hour \(t.set.addingTimeInterval(-3600).formatted(date: .omitted, time: .shortened))",
                      systemImage: "sun.horizon.fill")
                    .font(.serif(12)).foregroundStyle(pal.inkSoft).labelStyle(.titleAndIcon)
            }
            .padding(.top, 6)
        }
    }

    // MARK: Right: cards

    private func side(_ now: Date) -> some View {
        VStack(spacing: 14) {
            nextEvent(now)
            worldClocks(now)
            if planning && !shown.isEmpty { planner(now) }
            bedtime
        }
    }

    // The next calendar event from Bunnplanner, with a timer to a few minutes before it.
    @ViewBuilder private func nextEvent(_ now: Date) -> some View {
        if let e = event, e.end > now {
            ClockCard(title: "Next up", symbol: "calendar") {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(e.title).font(.serif(16, .medium)).lineLimit(2)
                        if e.start > now {
                            (Text("in ") + Text(timerInterval: now...e.start, countsDown: true)).font(.serif(13)).foregroundStyle(pal.inkSoft).monospacedDigit()
                        } else { Text("now").font(.serif(13)).foregroundStyle(pal.inkSoft) }
                    }
                    Spacer(minLength: 8)
                    if e.start.timeIntervalSince(now) > 330 {
                        Button("Remind me") { store.add(e.start.timeIntervalSince(Date()) - 300, label: e.title); store.requestedTab = "timer" }
                            .buttonStyle(BunnyButtonStyle()).help("A timer that ends 5 minutes before it starts")
                    }
                }
            }
        }
    }

    private func worldClocks(_ now: Date) -> some View {
        ClockCard(title: "World clocks", symbol: "globe") {
            if shown.isEmpty {
                Text("Add a place to see its time, and whether your people are awake.").font(.serif(13)).foregroundStyle(pal.inkSoft)
            } else {
                VStack(spacing: 0) {
                    ForEach(shown, id: \.id) { z in
                        if let tz = TimeZone(identifier: z.id) { zoneRow(z, tz, now) }
                    }
                }
            }
            HStack(spacing: 8) {
                Button { picking = true } label: { Label("Add time zone", systemImage: "plus") }
                    .buttonStyle(BunnyButtonStyle()).popover(isPresented: $picking) { picker }
                if !shown.isEmpty {
                    Button(planning ? "Hide planner" : "Plan a meeting") { withAnimation(reduce ? nil : tabSpring) { planning.toggle() } }
                        .buttonStyle(BunnyButtonStyle(prominent: planning))
                }
            }
        }
    }

    private var bedtime: some View {
        ClockCard(title: "Bedtime", symbol: "moon.stars.fill") {
            BunnyToggle(isOn: Binding(get: { bed >= 0 }, set: { bed = $0 ? 22 * 60 + 30 : -1 }),
                        title: "Bunny sleeps at night",
                        subtitle: "A nudge comes 30 minutes before bedtime.")
            if bed >= 0 {
                VStack(spacing: 8) {
                    timeRow("Bedtime", $bed)
                    timeRow("Wake up", $wake)
                }
                .transition(.opacity)
            }
        }
        .animation(reduce ? nil : tabSpring, value: bed >= 0)
    }

    private func timeRow(_ label: String, _ minutes: Binding<Int>) -> some View {
        HStack {
            Text(label).font(.serif(14)).foregroundStyle(pal.inkSoft)
            Spacer()
            TimeOfDayPicker(minutes: minutes)
        }
    }

    private func zoneRow(_ z: (id: String, label: String), _ tz: TimeZone, _ now: Date) -> some View {
        let asleep = night(now, tz)
        return VStack(spacing: 0) {
            HStack(spacing: 10) {
                BunnyView(pose: asleep ? .sleep : .sit, wear: asleep ? [.nightcap] : []).frame(width: 22, height: 27)
                Text(zoneTitle(z)).font(.serif(15))
                Spacer()
                Text(offset(tz, now)).font(.serif(12)).foregroundStyle(pal.inkSoft)
                Text(clock(now, tz, "EEE HH:mm")).monospacedDigit().font(.serif(15, .medium))
                if zones.contains(where: { $0.id == z.id }) {
                    Button { zonesRaw = ClockZones.encode(zones.filter { $0.id != z.id }) } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(PressStyle()).foregroundStyle(pal.inkSoft).accessibilityLabel("Remove \(zoneTitle(z))")
                }
            }
            .padding(.vertical, 8).contentShape(Rectangle())
            .draggable(z.id)
            .dropDestination(for: String.self) { ids, _ in
                guard let from = ids.first, from != z.id, let item = zones.first(where: { $0.id == from }) else { return false }
                var list = zones.filter { $0.id != from }
                list.insert(item, at: list.firstIndex(where: { $0.id == z.id }) ?? list.endIndex)
                zonesRaw = ClockZones.encode(list); return true
            }
            Hairline(color: pal.ink)
        }
    }

    // Slide a time in your own day and see what it is for everyone.
    private func planner(_ now: Date) -> some View {
        let day = Calendar.current.startOfDay(for: now)
        let at = day.addingTimeInterval(slot * 1800)
        let lines = [("You", TimeZone.current)] + shown.compactMap { z in TimeZone(identifier: z.id).map { (zoneTitle(z), $0) } }
        let text = lines.map { "\($0.0): \(clock(at, $0.1, "EEE HH:mm"))" }.joined(separator: "\n")
        return ClockCard(title: "Plan a meeting", symbol: "calendar.badge.clock") {
            Slider(value: $slot, in: 0...47, step: 1).tint(gold).onChange(of: slot) { added = nil }
            ForEach(Array(lines.enumerated()), id: \.offset) { _, l in
                HStack {
                    Text(l.0).font(.serif(14)); Spacer()
                    Text(night(at, l.1) ? "asleep" : "awake").font(.serif(12)).foregroundStyle(night(at, l.1) ? Color(hex: 0xFF9C94) : pal.inkSoft)
                    Text(clock(at, l.1, "EEE HH:mm")).monospacedDigit().font(.serif(14, .medium))
                }
            }
            HStack(spacing: 8) {
                Button("Copy times") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(text, forType: .string) }
                    .buttonStyle(BunnyButtonStyle())
                Button(added == true ? "Added" : "Add to calendar") {
                    Task {
                        if CalendarStore.shared.access != .granted { await CalendarStore.shared.requestAccess() }
                        added = await CalendarStore.shared.add(title: "Meeting", start: at, minutes: 60, notes: text)
                    }
                }
                .buttonStyle(BunnyButtonStyle(prominent: true)).disabled(added == true)
                .help("Saves a one-hour event in your default calendar.")
            }
            if added == false { Text("Couldn't save the event.").font(.serif(12)).foregroundStyle(Color(hex: 0xFF9C94)) }
        }
        .transition(.opacity)
    }

    private var picker: some View {
        let q = filter.replacingOccurrences(of: " ", with: "_")
        let all = TimeZone.knownTimeZoneIdentifiers.filter { id in
            !zones.contains { $0.id == id } && (q.isEmpty || id.localizedCaseInsensitiveContains(q)
                || (TimeZone(identifier: id)?.localizedName(for: .generic, locale: .current) ?? "").localizedCaseInsensitiveContains(filter))
        }
        let mine = Set(places.places.compactMap(\.timezone)).filter { id in !zones.contains { $0.id == id } }.sorted()
        func add(_ id: String) { zonesRaw = ClockZones.encode(zones + [(id, zoneName)]); picking = false; filter = ""; zoneName = "" }
        func row(_ id: String, _ text: String) -> some View {
            Button { add(id) } label: {
                Text(text).font(.system(size: 13, weight: .medium, design: .rounded))
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 6).padding(.horizontal, 10).contentShape(Rectangle())
            }
            .buttonStyle(PressStyle(scale: 0.98))
        }
        return VStack(alignment: .leading, spacing: 8) {
            BunnyField(placeholder: "Search city or country", text: $filter)
            BunnyField(placeholder: "Name it (optional, like Anna)", text: $zoneName)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if filter.isEmpty && !mine.isEmpty {
                        Text("Your places").font(.serif(12)).foregroundStyle(pal.inkSoft).padding(.horizontal, 10).padding(.vertical, 4)
                        ForEach(mine, id: \.self) { id in row(id, ClockStore.cityName(id)) }
                        Hairline(color: pal.ink).padding(.vertical, 4)
                    }
                    ForEach(Array(all.prefix(80)), id: \.self) { id in row(id, id.replacingOccurrences(of: "_", with: " ")) }
                }
            }
            .scrollIndicators(.never)
        }
        .padding(14).frame(width: 310, height: 400)
        .environment(\.colorScheme, .dark)
        .presentationBackground(pal.bottom)
    }
}

// MARK: - Timer tab

private struct TimersView: View {
    @State private var store = ClockStore.shared
    @AppStorage("clockSound") private var sound = "Glass"
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var h = 0
    @State private var m = 5
    @State private var s = 0
    @State private var name = ""
    private let sounds = ["Glass", "Ping", "Hero", "Submarine", "Funk", "Purr", "Tink"]

    var body: some View {
        let anyRunning = store.timers.contains { $0.isRunning }
        Ticking(active: anyRunning) { now in
            Column {
                NotifyOffNote()
                newTimer
                if store.timers.isEmpty {
                    EmptyBunny(title: "No timers yet", hint: "Pick a preset or set a time above.")
                }
                ForEach(store.timers) { t in row(t, now) }
                ClockCard(title: "Alert sound", symbol: "bell.fill") {
                    ScrollView(.horizontal) {
                        BunnyChips(options: sounds.map { (id: $0, label: $0) }, selection: $sound)
                    }
                    .scrollIndicators(.never)
                }
                // Space pauses or resumes the first timer.
                Button("") { if let t = store.timers.first { store.toggle(t.id) } }
                    .keyboardShortcut(.space, modifiers: []).opacity(0).frame(width: 0, height: 0).accessibilityHidden(true)
            }
            .animation(reduce ? nil : tabSpring, value: store.timers.count)
            .onChange(of: sound) { NSSound(named: NSSound.Name(sound))?.play(); store.rebook() }
        }
    }

    private var seconds: TimeInterval { Double(h * 3600 + m * 60 + s) }

    private var newTimer: some View {
        ClockCard(title: "New timer", symbol: "timer") {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { chips }
                VStack(alignment: .leading, spacing: 8) { chips }
            }
            HStack(spacing: 16) {
                Spacer(minLength: 0)
                TimeStepper(value: $h, range: 0...23, unit: "h")
                TimeStepper(value: $m, range: 0...59, unit: "m")
                TimeStepper(value: $s, range: 0...59, step: 5, unit: "s")
                Spacer(minLength: 0)
            }
            .padding(.vertical, 4)
            HStack(spacing: 8) {
                BunnyField(placeholder: "Name (optional)", text: $name)
                Button("Save as preset") { store.addPreset(label: name, seconds: seconds) }
                    .buttonStyle(BunnyButtonStyle()).disabled(seconds == 0)
                Button("Start") { store.add(seconds, label: name); name = "" }
                    .buttonStyle(BunnyButtonStyle(prominent: true)).keyboardShortcut(.defaultAction).disabled(seconds == 0)
            }
        }
    }

    @ViewBuilder private var chips: some View {
        ForEach(store.presets) { p in
            Button(p.label) { store.add(p.seconds, label: p.label == ClockStore.describe(p.seconds) ? "" : p.label) }
                .buttonStyle(BunnyButtonStyle())
                .contextMenu { Button("Remove preset", role: .destructive) { store.removePreset(p.id) } }
        }
    }

    private func row(_ t: TimerState, _ now: Date) -> some View {
        let done = t.isFinished(now: now)
        let left = done ? 0 : t.remaining(now: now)
        return ClockCard {
            HStack(spacing: 12) {
                if done { BunnyView(pose: .leap).frame(width: 44, height: 53) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(done ? "Time's up!" : hms(left)).font(.system(size: 34, weight: .light, design: .serif)).monospacedDigit()
                    HStack(spacing: 6) {
                        TextField("Name", text: Binding(get: { t.label }, set: { store.rename(t.id, $0) })).textFieldStyle(.plain)
                            .font(.system(size: 12, weight: .semibold, design: .rounded)).fixedSize()
                        Text(hms(t.total) + " timer").font(.serif(12)).foregroundStyle(pal.inkSoft)
                    }
                }
                Spacer(minLength: 8)
                if done {
                    Button("+1 min") { store.extend(t.id, by: 60) }.buttonStyle(BunnyButtonStyle())
                    Button("Done") { store.remove(t.id) }.buttonStyle(BunnyButtonStyle(prominent: true))
                } else {
                    Button(t.isRunning ? "Pause" : "Resume") { store.toggle(t.id) }.buttonStyle(BunnyButtonStyle(prominent: true))
                    Button("+1 min") { store.extend(t.id, by: 60) }.buttonStyle(BunnyButtonStyle())
                    Button("Reset") { store.reset(t.id) }.buttonStyle(BunnyButtonStyle())
                    Button { store.remove(t.id) } label: { Image(systemName: "xmark") }
                        .buttonStyle(RoundIcon()).accessibilityLabel("Cancel timer")
                }
            }
            progress(t.total > 0 ? 1 - left / t.total : 1)
        }
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(gold.opacity(done ? 0.7 : 0), lineWidth: 1.5))
    }

    /// Thin gold bar that fills as the time runs out.
    private func progress(_ f: Double) -> some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.1))
                Capsule().fill(gold).frame(width: max(6, g.size.width * min(1, max(0, f))))
            }
        }
        .frame(height: 5).accessibilityHidden(true)
    }
}

// MARK: - Stopwatch tab

private struct StopwatchView: View {
    @Environment(SuiteVisibility.self) private var vis
    @State private var store = ClockStore.shared

    var body: some View {
        let w = store.watch
        Column(width: 560) {
            ClockCard {
                VStack(spacing: 16) {
                    // Tenths need ten redraws a second, only while it runs and you can see it.
                    if w.isRunning && vis.visible {
                        TimelineView(.periodic(from: .now, by: 0.1)) { ctx in big(w.elapsed(now: ctx.date)) }
                    } else {
                        big(w.elapsed(now: Date()))
                    }
                    HStack(spacing: 10) {
                        Button(w.isRunning ? "Pause" : "Start") { store.stopwatch { if $0.isRunning { $0.pause(now: Date()) } else { $0.start(now: Date()) } } }
                            .buttonStyle(BunnyButtonStyle(prominent: true)).keyboardShortcut(.space, modifiers: [])
                        Button("Lap") { store.stopwatch { $0.lap(now: Date()) } }.buttonStyle(BunnyButtonStyle()).disabled(!w.isRunning)
                            .keyboardShortcut("l", modifiers: [])
                        Button("Reset") { store.stopwatch { $0.reset() } }.buttonStyle(BunnyButtonStyle(destructive: true)).disabled(w.isRunning || w.elapsed(now: Date()) == 0)
                    }
                }
                .frame(maxWidth: .infinity)
            }
            let laps = w.lapTimes
            if laps.isEmpty {
                EmptyBunny(pose: .leap, title: "Ready when you are", hint: "Press Lap while it runs to keep your splits.")
            } else {
                lapList(laps)
            }
        }
    }

    private func lapList(_ laps: [TimeInterval]) -> some View {
        let best = laps.min(), worst = laps.max()
        return ClockCard(title: "Laps", symbol: "flag.checkered") {
            VStack(spacing: 0) {
                ForEach(Array(laps.enumerated().reversed()), id: \.offset) { i, l in
                    VStack(spacing: 0) {
                        HStack { Text("Lap \(i + 1)"); Spacer(); Text(tenths(l)).monospacedDigit() }
                            .font(.serif(15, .medium))
                            .foregroundStyle(laps.count < 3 ? pal.ink : l == best ? Color(hex: 0x8FD3A8) : l == worst ? Color(hex: 0xFF9C94) : pal.ink)
                            .padding(.vertical, 8)
                        Hairline(color: pal.ink)
                    }
                }
            }
        }
    }

    private func big(_ e: TimeInterval) -> some View {
        Text(tenths(e)).font(.system(size: 64, weight: .ultraLight, design: .serif)).monospacedDigit()
            .accessibilityLabel("Elapsed \(hms(e))")
    }
}

// MARK: - Alarms tab

private struct AlarmsView: View {
    @State private var store = ClockStore.shared
    @State private var editing: AlarmItem?

    var body: some View {
        Column {
            NotifyOffNote()
            if store.alarms.isEmpty {
                EmptyBunny(pose: .sleep, wear: [.nightcap], title: "No alarms", hint: "Add one and your bunny will wake you, even with the app closed.")
                newButton.padding(.top, 4)
            } else {
                HStack {
                    Text(store.alarms.count == 1 ? "1 alarm" : "\(store.alarms.count) alarms").font(.serif(15, .medium)).foregroundStyle(pal.inkSoft)
                    Spacer()
                    newButton
                }
            }
            ForEach(store.alarms) { a in card(a) }
        }
        .sheet(item: $editing) { a in AlarmEditor(alarm: a) { editing = nil } }
    }

    private var newButton: some View {
        Button { editing = AlarmItem(minutes: 7 * 60) } label: { Label("New alarm", systemImage: "plus") }
            .buttonStyle(BunnyButtonStyle(prominent: true))
    }

    private func card(_ a: AlarmItem) -> some View {
        ClockCard {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(String(format: "%02d:%02d", a.minutes / 60, a.minutes % 60)).font(.system(size: 36, weight: .light, design: .serif)).monospacedDigit()
                    Text((a.label.isEmpty ? "" : a.label + " · ") + Self.days(a)).font(.serif(13)).foregroundStyle(pal.inkSoft)
                }
                Spacer()
                if a.enabled, let at = a.next() { (Text("rings in ") + Text(at, style: .relative)).font(.serif(12)).foregroundStyle(pal.inkSoft) }
                BunnyToggle(isOn: Binding(get: { a.enabled }, set: { var b = a; b.enabled = $0; b.armedFor = nil; store.saveAlarm(b) }))
                    .accessibilityLabel("Alarm on")
                Button { editing = a } label: { Image(systemName: "pencil") }.buttonStyle(RoundIcon()).accessibilityLabel("Edit alarm")
            }
        }
        .opacity(a.enabled ? 1 : 0.6)
    }

    static func days(_ a: AlarmItem) -> String {
        if a.days.isEmpty { return "Once" }
        if a.days.count == 7 { return "Every day" }
        if a.days == [2, 3, 4, 5, 6] { return "Weekdays" }
        let names = Calendar.current.shortWeekdaySymbols
        return a.days.sorted().map { names[$0 - 1] }.joined(separator: " ")
    }
}

private struct AlarmEditor: View {
    @State var alarm: AlarmItem
    var close: () -> Void
    private var order: [Int] { let f = Calendar.current.firstWeekday; return (0..<7).map { (f - 1 + $0) % 7 + 1 } }

    var body: some View {
        VStack(spacing: 18) {
            Text(ClockStore.shared.alarms.contains(where: { $0.id == alarm.id }) ? "Edit alarm" : "New alarm").font(.serif(20, .semibold))
            TimeOfDayPicker(minutes: $alarm.minutes, big: true)
            VStack(spacing: 8) {
                HStack(spacing: 6) { ForEach(order, id: \.self) { d in day(d) } }
                Text(alarm.days.isEmpty ? "Rings once" : "Repeats").font(.serif(12)).foregroundStyle(pal.inkSoft)
            }
            BunnyField(placeholder: "Label", text: $alarm.label)
            HStack {
                if ClockStore.shared.alarms.contains(where: { $0.id == alarm.id }) {
                    Button("Delete") { ClockStore.shared.removeAlarm(alarm.id); close() }.buttonStyle(BunnyButtonStyle(destructive: true))
                }
                Spacer()
                Button("Cancel") { close() }.buttonStyle(BunnyButtonStyle()).keyboardShortcut(.cancelAction)
                Button("Save") { alarm.enabled = true; alarm.armedFor = nil; ClockStore.shared.saveAlarm(alarm); close() }
                    .buttonStyle(BunnyButtonStyle(prominent: true)).keyboardShortcut(.defaultAction)
            }
        }
        .padding(24).frame(width: 380)
        .background(LinearGradient(colors: [pal.top, pal.bottom], startPoint: .top, endPoint: .bottom))
        .foregroundStyle(pal.ink).environment(\.colorScheme, .dark)
    }

    private func day(_ d: Int) -> some View {
        let on = alarm.days.contains(d)
        return Button {
            withAnimation(tabSpring) { if on { alarm.days.remove(d) } else { alarm.days.insert(d) } }
        } label: {
            Text(String(Calendar.current.veryShortWeekdaySymbols[d - 1])).font(.system(size: 13, weight: .semibold, design: .rounded))
                .frame(width: 36, height: 36)
                .foregroundStyle(on ? Palette.navy : Color.white.opacity(0.9))
                .background(Circle().fill(on ? gold : Color.white.opacity(0.11)))
        }
        .buttonStyle(PressStyle(scale: 0.9))
        .accessibilityLabel(Calendar.current.weekdaySymbols[d - 1])
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

// MARK: - Focus tab

private struct FocusView: View {
    @State private var store = ClockStore.shared
    @State private var work = 25
    @State private var rest = 5

    var body: some View {
        let f = store.focus
        let carrots = store.week()
        Ticking(active: f?.isRunning ?? false) { now in
            Column(width: 560) {
                ClockCard {
                    VStack(spacing: 12) {
                        let resting = f?.phase == .rest
                        BunnyView(pose: f?.finished == true ? .leap : resting ? .sleep : .sit, wear: resting ? [.nightcap] : [])
                            .frame(width: 90, height: 108)
                        Text(title(f)).font(.serif(17, .medium)).foregroundStyle(pal.inkSoft)
                        Text(hms(f?.remaining(now: now) ?? Double(work * 60)))
                            .font(.system(size: 64, weight: .ultraLight, design: .serif)).monospacedDigit()
                        HStack(spacing: 10) {
                            Button(startLabel(f)) { if f == nil { store.startFocus(workMin: work, restMin: rest) } else { store.toggleFocus() } }
                                .buttonStyle(BunnyButtonStyle(prominent: true)).keyboardShortcut(.defaultAction)
                            if f != nil { Button("Stop") { store.stopFocus() }.buttonStyle(BunnyButtonStyle(destructive: true)) }
                        }
                        if f == nil {
                            HStack(spacing: 24) {
                                labeled("Focus") { TimeStepper(value: $work, range: 5...90, step: 5, unit: "min") }
                                labeled("Rest") { TimeStepper(value: $rest, range: 1...30, unit: "min") }
                            }
                            .padding(.top, 4)
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
                jar(carrots)
            }
        }
    }

    private func labeled<C: View>(_ text: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(spacing: 4) {
            Text(text).font(.serif(12)).foregroundStyle(pal.inkSoft)
            content()
        }
    }

    private func title(_ f: FocusSession?) -> String {
        guard let f else { return "A calm round of focus, then a rest" }
        if f.finished { return f.phase == .rest ? "Round done. Time to rest." : "Rest is over. Ready?" }
        return (f.phase == .work ? "Focus" : "Rest") + " · round \(f.round)"
    }
    private func startLabel(_ f: FocusSession?) -> String {
        guard let f else { return "Start focus" }
        if f.isRunning { return "Pause" }
        return f.finished ? (f.phase == .rest ? "Start rest" : "Start next round") : "Resume"
    }

    private func jar(_ week: [(day: Date, n: Int)]) -> some View {
        let n = week.reduce(0) { $0 + $1.n }
        return ClockCard(title: "\(n) \(n == 1 ? "carrot" : "carrots") this week", symbol: "leaf.fill") {
            HStack(alignment: .bottom, spacing: 12) {
                Spacer(minLength: 0)
                ForEach(Array(week.enumerated()), id: \.offset) { _, d in
                    VStack(spacing: 2) {
                        Text(d.n == 0 ? " " : String(repeating: "🥕", count: min(d.n, 5)) + (d.n > 5 ? "+" : "")).font(.system(size: 11)).frame(height: 14)
                        Capsule().fill(d.n > 0 ? gold : Color.white.opacity(0.12)).frame(width: 18, height: CGFloat(6 + min(d.n, 8) * 6))
                            .animation(tabSpring, value: d.n)
                        Text(d.day, format: .dateTime.weekday(.narrow)).font(.serif(11)).foregroundStyle(pal.inkSoft)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(d.day.formatted(.dateTime.weekday(.wide))): \(d.n) carrots")
                }
                Spacer(minLength: 0)
            }
        }
    }
}
