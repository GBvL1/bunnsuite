import SwiftUI
import BunnSDK

/// Glass like `Card`'s, for panels that need their own content layout.
private extension View {
    func plannerGlass(_ p: Palette, radius: CGFloat = 18, stroke: Color? = nil) -> some View {
        background {
            let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
            shape.fill(.ultraThinMaterial.opacity(0.35))
            shape.fill(p.glass)
            shape.strokeBorder(stroke ?? p.ink.opacity(0.1), lineWidth: stroke == nil ? 0.5 : 0.75)
        }
    }
}

private let amber = Color(hex: 0xFFB454)

private struct NoticeAction { var title: String; var run: () -> Void }

/// Entry view for the Planner tab: a day or a week of every calendar, the next event on top.
struct PlannerRoot: View {
    private let store = CalendarStore.shared
    private let p = Palette.make(.night, .clear)
    @Environment(\.accessibilityReduceMotion) private var reduce
    @AppStorage("plannerMode", store: PlannerData.store) private var mode = "day"
    @State private var selected: PlannerEvent?
    @State private var adding = false
    @State private var filtering = false
    @State private var pushing = false          // a day/week step slides; a Day/Week switch only fades
    @State private var forward = true
    @State private var hop = false
    @State private var hovered: String?
    @State private var checking = Set<String>()
    @State private var blocked = Set<Date>()
    @Namespace private var stripNS

    private var week: Bool { mode == "week" }
    private var motion: Animation? { reduce ? .easeOut(duration: 0.12) : .spring(duration: 0.38, bounce: 0.25) }
    private var modeBinding: Binding<String> { Binding(get: { mode }, set: { pushing = false; mode = $0 }) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            switch store.access {
            case .granted:
                if let e = store.googleError { Text("Google: \(e)").font(.serif(12)).foregroundStyle(Color(hex: 0xFF9C94)) }
                dayRow
                if !week { dayStrip }
                ZStack {
                    Group { if week { weekBody } else { dayBody } }
                        .id(week ? "w\(weekDays.first ?? store.day)" : "d\(store.day)")
                        .transition(pushing && !reduce ? .asymmetric(insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity), removal: .opacity) : .opacity)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .clipped()
                .animation(motion, value: week ? "w\(weekDays.first ?? store.day)" : "d\(store.day)")
            case .unknown:
                notice(title: "Shall I peek at your calendar?",
                       detail: "Bunnsuite reads your calendars (Apple, and Google once added in macOS Calendar) to show the day and the next event. Nothing leaves your Mac except the weather lookup for event places.",
                       primary: NoticeAction(title: "Use Apple Calendar", run: { Task { await store.requestAccess() } }),
                       secondary: GoogleCalendar.available ? NoticeAction(title: "Connect Google Calendar instead", run: { Task { if await store.connectGoogle() { store.setSource("google") } } }) : nil,
                       footnote: store.googleError.map { "Google: \($0)" } ?? "Apple Calendar is the default. Google calendars added in macOS Calendar show up here already.")
            case .denied:
                notice(title: "The bunny can't see your calendar",
                       detail: "Calendar access is off for Bunnsuite. Turn it on in System Settings, under Privacy and Security, then Calendars.",
                       primary: NoticeAction(title: "Open System Settings", run: { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")!) }),
                       secondary: nil, footnote: nil)
            }
        }
        .padding(.horizontal, 24).padding(.top, 34).padding(.bottom, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .foregroundStyle(p.ink)
        .background(LinearGradient(colors: [p.top, p.bottom], startPoint: .top, endPoint: .bottom))
        .environment(\.colorScheme, .dark)
        .sheet(item: $selected) { EventDetail(event: $0, palette: p, weather: store.weather[$0.id]).dismissOnOutsideClick() }
        .onAppear {
            store.startIfAuthorized()
            if store.wantsAdd { store.wantsAdd = false; adding = true }
        }
        .onChange(of: store.wantsAdd) { _, on in if on { store.wantsAdd = false; adding = true } }
        .onChange(of: store.day) { _, _ in
            guard !reduce else { return }
            hop = true
            Task { try? await Task.sleep(for: .milliseconds(320)); hop = false }
        }
    }

    // MARK: Header (the house header: bunny, serif name, chips)

    private var header: some View {
        HStack(spacing: 12) {
            BunnyMascot(PlannerModule.logo).frame(width: 34, height: 41).accessibilityHidden(true)
            Text("Bunnplanner").font(.serif(26, .semibold))
            Spacer()
            if store.access == .granted { BunnyChips(options: [("day", "Day"), ("week", "Week")], selection: modeBinding) }
        }
    }

    private var dayRow: some View {
        let cal = Calendar.current
        let current = week ? weekDays.contains { cal.isDateInToday($0) } : cal.isDateInToday(store.day)
        return HStack(alignment: .lastTextBaseline, spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(week ? "This week" : cal.isDateInToday(store.day) ? "Today" : store.day.formatted(.dateTime.weekday(.wide))).font(.serif(30, .semibold))
                Text(week ? weekRange : store.day.formatted(.dateTime.day().month(.wide).year())).font(.serif(14)).foregroundStyle(p.inkSoft)
            }
            .contentTransition(.opacity).animation(motion, value: store.day)
            Spacer()
            HStack(spacing: 8) {
                Button { step(-1) } label: { Image(systemName: "chevron.left") }
                    .buttonStyle(BunnyIconStyle()).keyboardShortcut(.leftArrow, modifiers: []).accessibilityLabel("Previous \(week ? "week" : "day")")
                if !current {
                    Button("Today") { go(to: cal.startOfDay(for: Date())) }
                        .buttonStyle(BunnyButtonStyle()).keyboardShortcut("t", modifiers: [])
                        .transition(.scale(scale: 0.8).combined(with: .opacity))
                }
                Button { step(1) } label: { Image(systemName: "chevron.right") }
                    .buttonStyle(BunnyIconStyle()).keyboardShortcut(.rightArrow, modifiers: []).accessibilityLabel("Next \(week ? "week" : "day")")
                Button { filtering = true } label: { Image(systemName: "line.3.horizontal.decrease.circle") }
                    .buttonStyle(BunnyIconStyle()).accessibilityLabel("Choose calendars")
                    .popover(isPresented: $filtering, arrowEdge: .bottom) { CalendarFilter() }
                Button { adding = true } label: { Label("New", systemImage: "plus") }
                    .buttonStyle(BunnyButtonStyle(prominent: true)).accessibilityLabel("New event")
                    .popover(isPresented: $adding, arrowEdge: .bottom) { QuickAdd(palette: p) { adding = false } }
            }
            .animation(motion, value: current)
        }
    }

    private var weekRange: String {
        let a = weekDays.first ?? store.day, b = weekDays.last ?? store.day
        return "\(a.formatted(.dateTime.day().month(.abbreviated))) – \(b.formatted(.dateTime.day().month(.abbreviated).year()))"
    }

    private var weekDays: [Date] {
        let cal = Calendar.current, w0 = cal.dateInterval(of: .weekOfYear, for: store.day)?.start ?? store.day
        return (0..<7).compactMap { cal.date(byAdding: .day, value: $0, to: w0) }
    }

    private func go(to d: Date) {
        forward = d >= store.day; pushing = true
        store.day = d
    }
    private func step(_ by: Int) { go(to: Calendar.current.date(byAdding: .day, value: by * (week ? 7 : 1), to: store.day) ?? store.day) }

    // MARK: Day strip: a gold pill glides to the chosen day

    private var dayStrip: some View {
        let cal = Calendar.current
        return HStack(spacing: 6) {
            ForEach(weekDays, id: \.self) { d in
                let on = cal.isDate(d, inSameDayAs: store.day), today = cal.isDateInToday(d)
                let evs = store.week[d] ?? [], hexes = Array(NSOrderedSet(array: evs.map(\.hex)).array.prefix(3)) as? [Int] ?? []
                Button { go(to: d) } label: {
                    VStack(spacing: 3) {
                        Text(d.formatted(.dateTime.weekday(.abbreviated))).font(.serif(11.5, today ? .semibold : .regular)).foregroundStyle(on ? Palette.navy : today ? Palette.gold : p.inkSoft)
                        Text(d.formatted(.dateTime.day())).font(.serif(18, .semibold)).foregroundStyle(on ? Palette.navy : p.ink)
                        HStack(spacing: 3) {
                            ForEach(hexes, id: \.self) { Circle().fill(on ? Palette.navy.opacity(0.7) : Color(hex: UInt32($0))).frame(width: 5, height: 5) }
                        }
                        .frame(height: 5)
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 8)
                    .background {
                        if on { RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Palette.gold).matchedGeometryEffect(id: "pill", in: stripNS) }
                        else { RoundedRectangle(cornerRadius: 14, style: .continuous).fill(p.ink.opacity(today ? 0.14 : 0.06)) }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle(scale: 0.95))
                .accessibilityLabel("\(d.formatted(.dateTime.weekday(.wide).day().month())), \(evs.count) events")
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .animation(motion, value: store.day)
    }

    // MARK: Notice (first run, denied): one glass card like Bunnshare's pairing card

    private func notice(title: String, detail: String, primary: NoticeAction, secondary: NoticeAction?, footnote: String?) -> some View {
        VStack(spacing: 12) {
            BunnyView(pose: .sit, wear: [.none]).frame(width: 90, height: 108).accessibilityHidden(true)
            Text(title).font(.serif(20, .semibold))
            Text(detail).font(.serif(14)).foregroundStyle(p.inkSoft).multilineTextAlignment(.center)
            HStack(spacing: 8) {
                Button(primary.title, action: primary.run).buttonStyle(BunnyButtonStyle(prominent: true))
                if let secondary { Button(secondary.title, action: secondary.run).buttonStyle(BunnyButtonStyle()) }
            }
            .padding(.top, 4)
            if let footnote { Text(footnote).font(.serif(12)).foregroundStyle(p.inkSoft).multilineTextAlignment(.center) }
        }
        .padding(24).frame(maxWidth: 460)
        .plannerGlass(p)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: Forecast per day (the selected place's daily forecast)

    private func dayWeather(_ d: Date) -> (symbol: String, high: Double)? {
        Bunn.host.dayWeather(on: d).map { ($0.symbol, $0.high) }
    }

    // MARK: Day

    private var dayBody: some View {
        let now = Date(), isToday = Calendar.current.isDateInToday(store.day)
        let next = store.upcoming.first
        let allDay = store.dayEvents.filter(\.allDay), timed = store.dayEvents.filter { !$0.allDay }
        let overlaps = Planner.overlapping(timed)
        let nowBefore = isToday ? timed.first { $0.start > now }?.id : nil
        let gaps = store.day >= Calendar.current.startOfDay(for: now) ? Array(Planner.gaps(timed, day: store.day, now: now).prefix(3)) : []
        return ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let next, isToday { nextCard(next) }
                    if timed.isEmpty && allDay.isEmpty {
                        emptyDay
                    } else {
                        Card(title: "Schedule", symbol: "calendar", palette: p) {
                            VStack(spacing: 0) {
                                ForEach(allDay) { e in allDayRow(e) }
                                ForEach(timed) { e in
                                    if e.id == nowBefore { nowLine }
                                    row(e, isNext: isToday && e.id == next?.id, overlaps: overlaps.contains(e.id))
                                    if e.id != timed.last?.id { Hairline(color: p.ink) }
                                }
                                if isToday && nowBefore == nil && !timed.isEmpty { nowLine }
                                if timed.isEmpty { Text("Nothing timed. A quiet day.").font(.serif(14)).foregroundStyle(p.inkSoft).padding(.vertical, 6) }
                            }
                        }
                    }
                    if !gaps.isEmpty { freeTime(gaps) }
                    if isToday && !store.reminders.isEmpty { reminders }
                }
                .padding(.bottom, 4)
            }
            .scrollIndicators(.never)
            .onAppear { if isToday { proxy.scrollTo("now", anchor: .center) } }
        }
    }

    private var emptyDay: some View {
        VStack(spacing: 10) {
            BunnyView(pose: .sleep).frame(width: 110, height: 100).accessibilityHidden(true)
            Text("Nothing planned. Hop about.").font(.serif(15)).foregroundStyle(p.inkSoft)
            Button("Add an event") { adding = true }.buttonStyle(BunnyButtonStyle())
        }
        .frame(maxWidth: .infinity).padding(.vertical, 26)
        .plannerGlass(p)
    }

    private var nowLine: some View {
        HStack(spacing: 6) {
            Circle().fill(Palette.gold).frame(width: 7, height: 7)
            Text("Now \(Date().formatted(date: .omitted, time: .shortened))").font(.system(size: 11, weight: .semibold, design: .rounded)).foregroundStyle(Palette.gold).monospacedDigit()
            Rectangle().fill(Palette.gold.opacity(0.7)).frame(height: 1)
        }
        .padding(.horizontal, 8).padding(.vertical, 4).id("now").accessibilityHidden(true)
    }

    private func nextCard(_ e: PlannerEvent) -> some View {
        let w = store.weather[e.id]
        return HStack(spacing: 14) {
            BunnyView(pose: .sit, wear: w.map { Planner.wear(symbol: $0.symbol, temp: $0.temp) } ?? [.none]).frame(width: 54, height: 65)
                .offset(y: hop ? -10 : 0).animation(.spring(duration: 0.3, bounce: 0.5), value: hop).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(e.start <= Date() ? "Happening now" : "Next up").font(.serif(12.5, .medium)).foregroundStyle(Palette.gold)
                Text(e.title).font(.serif(20, .semibold)).lineLimit(2)
                HStack(spacing: 6) {
                    Text(timeRange(e)).monospacedDigit()
                    if e.start > Date() { Text("·"); Text(e.start, style: .relative) }
                    if let l = Planner.shortLocation(e.location) { Text("·"); Text(l).lineLimit(1) }
                }
                .font(.serif(13)).foregroundStyle(p.inkSoft)
            }
            Spacer(minLength: 0)
            weatherBadge(e, size: 15)
            if let j = Planner.joinURL(e) { Button("Join") { NSWorkspace.shared.open(j) }.buttonStyle(BunnyButtonStyle(prominent: true)) }
        }
        .padding(14)
        .plannerGlass(p, stroke: Palette.gold.opacity(0.5))
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color(hex: UInt32(e.hex)).opacity(0.12)))
        .contentShape(Rectangle()).onTapGesture { selected = e }
    }

    private func allDayRow(_ e: PlannerEvent) -> some View {
        Button { selected = e } label: {
            HStack(spacing: 8) {
                dot(e.hex)
                Text(e.title).font(.serif(14, .medium)).lineLimit(1)
                Spacer(minLength: 0)
                Text("All day").font(.system(size: 11, weight: .semibold, design: .rounded)).foregroundStyle(p.inkSoft)
                    .padding(.horizontal, 8).padding(.vertical, 3).background(Capsule().fill(p.ink.opacity(0.09)))
            }
            .padding(.horizontal, 10).padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(hex: UInt32(e.hex)).opacity(hovered == e.id ? 0.26 : 0.16)))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(scale: 0.99)).onHover { hovered = $0 ? e.id : nil }
        .padding(.bottom, 6)
        .animation(.easeOut(duration: 0.12), value: hovered)
    }

    private func row(_ e: PlannerEvent, isNext: Bool, overlaps: Bool) -> some View {
        let over = e.end <= Date()
        return Button { selected = e } label: {
            HStack(spacing: 12) {
                VStack(alignment: .trailing, spacing: 1) {
                    Text(e.start.formatted(date: .omitted, time: .shortened)).font(.serif(14, .medium))
                    Text(e.end.formatted(date: .omitted, time: .shortened)).font(.serif(11.5)).foregroundStyle(p.inkSoft)
                }
                .monospacedDigit().frame(width: 62, alignment: .trailing)
                Capsule().fill(Color(hex: UInt32(e.hex))).frame(width: 4)
                VStack(alignment: .leading, spacing: 2) {
                    Text(e.title).font(.serif(15.5, isNext ? .semibold : .regular)).lineLimit(2)
                    HStack(spacing: 5) {
                        Text(e.calendar)
                        if let l = Planner.shortLocation(e.location) { Image(systemName: "mappin.and.ellipse").font(.system(size: 10)); Text(l).lineLimit(1) }
                    }
                    .font(.serif(12)).foregroundStyle(p.inkSoft)
                }
                Spacer(minLength: 0)
                if overlaps {
                    Text("Overlaps").font(.system(size: 11, weight: .semibold, design: .rounded)).foregroundStyle(amber)
                        .padding(.horizontal, 8).padding(.vertical, 3).background(Capsule().fill(amber.opacity(0.18)))
                }
                weatherBadge(e, size: 14)
            }
            .padding(.horizontal, 8).padding(.vertical, 9)
            .background { RoundedRectangle(cornerRadius: 12, style: .continuous).fill(isNext ? Palette.gold.opacity(0.14) : p.ink.opacity(hovered == e.id ? 0.07 : 0)) }
            .opacity(over ? 0.5 : 1)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(scale: 0.99)).onHover { hovered = $0 ? e.id : nil }
        .animation(.easeOut(duration: 0.12), value: hovered)
        .accessibilityElement(children: .combine)
    }

    private func freeTime(_ gaps: [(start: Date, end: Date)]) -> some View {
        Card(title: "Free time", symbol: "leaf", palette: p) {
            ForEach(gaps, id: \.start) { g in
                HStack {
                    Text("\(g.start.formatted(date: .omitted, time: .shortened)) – \(g.end.formatted(date: .omitted, time: .shortened))").font(.serif(15)).monospacedDigit()
                    Text(durationText(g.end.timeIntervalSince(g.start))).font(.serif(12)).foregroundStyle(p.inkSoft)
                    Spacer()
                    Button(blocked.contains(g.start) ? "Blocked ✓" : "Block as Focus") {
                        Task { if await store.add(title: "Focus", start: g.start, minutes: min(120, Int(g.end.timeIntervalSince(g.start) / 60)), notes: "") { withAnimation(motion) { _ = blocked.insert(g.start) } } }
                    }
                    .buttonStyle(BunnyButtonStyle()).disabled(blocked.contains(g.start))
                }
            }
        }
    }

    private func durationText(_ s: TimeInterval) -> String {
        let m = Int(s / 60); return m >= 60 ? "\(m / 60) h\(m % 60 == 0 ? "" : " \(m % 60) min")" : "\(m) min"
    }

    private var reminders: some View {
        Card(title: "Reminders", symbol: "checklist", palette: p) {
            ForEach(store.reminders) { r in
                let done = checking.contains(r.id)
                Button {
                    guard !done else { return }
                    withAnimation(.spring(duration: 0.3, bounce: 0.5)) { _ = checking.insert(r.id) }
                    Task { try? await Task.sleep(for: .milliseconds(500)); withAnimation(motion) { store.complete(r) } }
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: done ? "checkmark.circle.fill" : "circle").font(.system(size: 17)).foregroundStyle(Palette.gold)
                            .scaleEffect(done ? 1.15 : 1)
                        Text(r.title).font(.serif(14.5)).lineLimit(1).strikethrough(done).opacity(done ? 0.5 : 1)
                        Spacer()
                        if let d = r.due { Text(d.formatted(date: .omitted, time: .shortened)).font(.serif(12)).foregroundStyle(p.inkSoft).monospacedDigit() }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle(scale: 0.98)).accessibilityLabel("Mark \(r.title) done")
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    // MARK: Week

    private var weekBody: some View {
        let cal = Calendar.current
        return ScrollView {
            HStack(alignment: .top, spacing: 8) {
                ForEach(weekDays, id: \.self) { d in
                    let evs = store.week[d] ?? [], today = cal.isDateInToday(d)
                    VStack(alignment: .leading, spacing: 8) {
                        Button { mode = "day"; go(to: d) } label: {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(d.formatted(.dateTime.weekday(.abbreviated))).font(.serif(12, today ? .semibold : .regular)).foregroundStyle(today ? Palette.gold : p.inkSoft)
                                HStack(spacing: 4) {
                                    Text(d.formatted(.dateTime.day())).font(.serif(20, .semibold))
                                    Spacer(minLength: 0)
                                    if let w = dayWeather(d) {
                                        Image(systemName: w.symbol).symbolRenderingMode(.multicolor).font(.system(size: 12))
                                        Text(deg(w.high)).font(.serif(12)).monospacedDigit()
                                    }
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(PressStyle(scale: 0.97)).accessibilityLabel("Open \(d.formatted(.dateTime.weekday(.wide).day().month()))")
                        if evs.isEmpty {
                            Text("Free").font(.serif(12)).foregroundStyle(p.inkSoft.opacity(0.7)).padding(.vertical, 4)
                        }
                        ForEach(evs) { e in weekPill(e) }
                    }
                    .padding(10).frame(maxWidth: .infinity, alignment: .topLeading)
                    .plannerGlass(p, radius: 16, stroke: today ? Palette.gold.opacity(0.55) : nil)
                }
            }
            .padding(.bottom, 4)
        }
        .scrollIndicators(.never)
    }

    private func weekPill(_ e: PlannerEvent) -> some View {
        Button { selected = e } label: {
            HStack(spacing: 6) {
                Capsule().fill(Color(hex: UInt32(e.hex))).frame(width: 3)
                VStack(alignment: .leading, spacing: 1) {
                    Text(e.allDay ? "All day" : e.start.formatted(date: .omitted, time: .shortened)).font(.serif(11)).foregroundStyle(p.inkSoft).monospacedDigit()
                    Text(e.title).font(.serif(12.5, .medium)).lineLimit(2).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
            }
            .padding(6).frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color(hex: UInt32(e.hex)).opacity(hovered == e.id ? 0.26 : 0.15)))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(scale: 0.97)).onHover { hovered = $0 ? e.id : nil }
        .animation(.easeOut(duration: 0.12), value: hovered)
    }

    // MARK: Bits

    @ViewBuilder private func weatherBadge(_ e: PlannerEvent, size: CGFloat) -> some View {
        if let w = store.weather[e.id] {
            HStack(spacing: 5) {
                Image(systemName: w.symbol).symbolRenderingMode(.multicolor).font(.system(size: size))
                Text(deg(w.temp)).font(.serif(size, .medium)).monospacedDigit()
            }
            .accessibilityLabel("Forecast \(deg(w.temp))")
        }
    }

    private func dot(_ hex: Int, size: CGFloat = 8) -> some View {
        Circle().fill(Color(hex: UInt32(hex))).frame(width: size, height: size)
    }

    private func timeRange(_ e: PlannerEvent) -> String {
        "\(e.start.formatted(date: .omitted, time: .shortened)) – \(e.end.formatted(date: .omitted, time: .shortened))"
    }
}

/// Type "Lunch Maja tomorrow at 3pm" and press Return: a one-hour event in the active calendar.
struct QuickAdd: View {
    var palette: Palette
    var done: () -> Void
    @State private var text = ""
    @State private var failed = false
    @State private var busy = false
    @Environment(\.accessibilityReduceMotion) private var reduce

    var body: some View {
        let parsed = text.trimmingCharacters(in: .whitespaces).isEmpty ? nil : Planner.parseQuick(text)
        VStack(alignment: .leading, spacing: 12) {
            Label("New event", systemImage: "calendar.badge.plus").font(.serif(13.5, .medium)).foregroundStyle(palette.inkSoft)
            BunnyField(placeholder: "Lunch Maja tomorrow at 3pm", text: $text, autofocus: true) { add(parsed) }
            Group {
                if let parsed {
                    Label("\(parsed.start.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))) · \(parsed.start.formatted(date: .omitted, time: .shortened)) · \(parsed.title)", systemImage: "calendar")
                        .font(.system(size: 12, weight: .semibold, design: .rounded)).lineLimit(1)
                        .padding(.horizontal, 10).padding(.vertical, 5).background(Capsule().fill(Palette.gold.opacity(0.18)))
                        .transition(.scale(scale: 0.9, anchor: .leading).combined(with: .opacity))
                } else {
                    Text("Say what and when. One hour by default.").font(.serif(12)).foregroundStyle(palette.inkSoft)
                }
            }
            .animation(reduce ? nil : .spring(duration: 0.3, bounce: 0.3), value: parsed?.title)
            if failed { Text("Couldn't save the event.").font(.serif(12)).foregroundStyle(Color(hex: 0xFF9C94)) }
            HStack { Spacer(); Button("Add") { add(parsed) }.buttonStyle(BunnyButtonStyle(prominent: true)).disabled(parsed == nil || busy) }
        }
        .padding(16).frame(width: 340)
        .foregroundStyle(palette.ink)
        .background(LinearGradient(colors: [palette.top, palette.bottom], startPoint: .top, endPoint: .bottom))
        .environment(\.colorScheme, .dark)
    }

    private func add(_ p: (title: String, start: Date)?) {
        guard let p, !busy else { return }
        busy = true
        Task {
            if await CalendarStore.shared.add(title: p.title, start: p.start, minutes: 60, notes: "") { done() } else { failed = true; busy = false }
        }
    }
}

/// One event in full: time, place with forecast, notes, people, and the links to the other apps.
struct EventDetail: View {
    var event: PlannerEvent
    var palette: Palette
    var weather: EventWeather?
    @Environment(\.dismiss) private var dismiss
    @AppStorage(Bunn.appKey, store: Bunn.shared) private var app = "weather"
    @State private var timerSet = false
    @State private var confirmSend = false
    @State private var sent: String?

    private func info(_ symbol: String, _ text: String, forecast: EventWeather? = nil) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: symbol).font(.system(size: 12, weight: .semibold)).foregroundStyle(palette.inkSoft).frame(width: 18)
            Text(text).font(.serif(14)).textSelection(.enabled)
            Spacer(minLength: 0)
            if let w = forecast { Image(systemName: w.symbol).symbolRenderingMode(.multicolor); Text(deg(w.temp)).font(.serif(14, .medium)) }
        }
    }

    var body: some View {
        let e = event
        let leave = e.start.timeIntervalSinceNow - Double(PlannerSettings.lead) * 60
        let join = Planner.joinURL(e), place = Planner.shortLocation(e.location)
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                BunnyView(pose: .sit, wear: weather.map { Planner.wear(symbol: $0.symbol, temp: $0.temp) } ?? [.none]).frame(width: 54, height: 65).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(e.title).font(.serif(22, .semibold)).lineLimit(3)
                    HStack(spacing: 6) {
                        Circle().fill(Color(hex: UInt32(e.hex))).frame(width: 8, height: 8)
                        Text(e.calendar).foregroundStyle(palette.inkSoft)
                    }.font(.serif(13))
                }
                Spacer(minLength: 0)
                Button { dismiss() } label: { Image(systemName: "xmark") }
                    .buttonStyle(BunnyIconStyle(size: 26)).keyboardShortcut(.cancelAction).accessibilityLabel("Close")
            }
            VStack(alignment: .leading, spacing: 8) {
                info("clock", e.allDay ? e.start.formatted(date: .complete, time: .omitted)
                     : "\(e.start.formatted(date: .abbreviated, time: .shortened)) – \(e.end.formatted(date: .omitted, time: .shortened))")
                if let place {
                    info("mappin.and.ellipse", place, forecast: weather)
                }
                if !e.attendees.isEmpty { info("person.2", e.attendees.prefix(6).joined(separator: ", ") + (e.attendees.count > 6 ? " +\(e.attendees.count - 6)" : "")) }
                if let n = e.notes?.trimmingCharacters(in: .whitespacesAndNewlines), !n.isEmpty { info("text.alignleft", String(n.prefix(400))) }
            }
            Hairline(color: palette.ink)
            FlowLayout(spacing: 8) {
                if let join { Button("Join") { NSWorkspace.shared.open(join) }.buttonStyle(BunnyButtonStyle(prominent: true)) }
                Button("Open in Calendar") { CalendarStore.shared.openInCalendar(e) }.buttonStyle(BunnyButtonStyle(prominent: join == nil))
                ShareLink(item: Planner.shareText(e)) { Text("Share") }.buttonStyle(BunnyButtonStyle())
                if place != nil, !e.allDay {
                    if Bunn.host.isInstalled("commute") {
                        Button("Plan the trip") {
                            Task {
                                if let c = await CalendarStore.shared.coordinate(e) {   // Bunntravel opens with the place filled in and connections that arrive in time
                                    var u = URLComponents(string: "bunnsuite://commute/trip")!
                                    u.queryItems = [.init(name: "lat", value: "\(c[0])"), .init(name: "lon", value: "\(c[1])"), .init(name: "name", value: place ?? e.title),
                                                    .init(name: "arrive", value: "\(Int(e.start.timeIntervalSince1970))"), .init(name: "title", value: e.title)]
                                    if let url = u.url { NSWorkspace.shared.open(url) }
                                } else { app = "commute" }
                                dismiss()
                            }
                        }.buttonStyle(BunnyButtonStyle())
                    } else {
                        Button("Get Bunntravel to plan the trip") { NSWorkspace.shared.open(URL(string: "bunnsuite://commute")!); dismiss() }.buttonStyle(BunnyButtonStyle())
                    }
                    Button(timerSet ? "Timer set ✓" : "Leave timer") { Bunn.host.addTimer(leave, label: "Leave for \(e.title)"); timerSet = true }
                        .buttonStyle(BunnyButtonStyle()).disabled(timerSet || leave < 60)
                        .help("A Bunnclock timer that rings \(PlannerSettings.lead) minutes before the start.")
                }
                if Pairing.code != nil {
                    Button(sent == "ok" ? "Sent ✓" : "Send to partner") { confirmSend = true }.buttonStyle(BunnyButtonStyle()).disabled(sent == "ok")
                        .help("Sends this event as a card through Bunnshare.")
                }
            }
            if let m = sent, m != "ok" { Text(m).font(.serif(12)).foregroundStyle(Color(hex: 0xFF9C94)) }
        }
        .padding(22).frame(width: 440)
        .foregroundStyle(palette.ink)
        .background(LinearGradient(colors: [palette.top, palette.bottom], startPoint: .top, endPoint: .bottom))
        .environment(\.colorScheme, .dark)
        .confirmationDialog("Send this event to your partner?", isPresented: $confirmSend) {
            Button("Send") {
                Task { do { try await PlannerShare.send(e, weather: weather); sent = "ok" } catch { sent = "Couldn't send: \(error.localizedDescription)" } }
            }
        } message: { Text("It replaces the photo you last sent.") }
    }
}

/// Which calendars the day and week show. Opened from the filter button in the header.
private struct CalendarFilter: View {
    @State private var store = CalendarStore.shared
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Calendars shown").font(.serif(15, .medium))
            if store.calendars.isEmpty { Text("No calendars yet. Allow Calendar access first.").font(.callout).opacity(0.7) }
            ForEach(store.calendars, id: \.id) { c in
                BunnyToggle(isOn: Binding(get: { !PlannerSettings.hidden.contains(c.id) },
                                          set: { on in var h = PlannerSettings.hidden; if on { h.remove(c.id) } else { h.insert(c.id) }; PlannerSettings.hidden = h; store.reload() }),
                            title: c.title)
            }
        }
        .padding(16).frame(minWidth: 260)
        .environment(\.colorScheme, .dark)
    }
}
