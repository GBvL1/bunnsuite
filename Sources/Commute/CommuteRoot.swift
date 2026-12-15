import SwiftUI
import BunnSDK

private let pal = Palette.make(.night, .clear)
private let onTime = Color(hex: 0x8FD3A8), slight = Color(hex: 0xE8C468), late = Color(hex: 0xE87A72)

private func delayColor(_ min: Int, cancelled: Bool = false) -> Color { cancelled || min >= 5 ? late : min >= 1 ? slight : onTime }
private func hhmm(_ d: Date) -> String { clock(d, .current) }
/// Same springs as the other house controls; Reduce Motion drops the bounce.
private func house(_ reduce: Bool) -> Animation { reduce ? .easeOut(duration: 0.12) : .spring(duration: 0.38, bounce: 0.3) }

private enum AddKind: String, Identifiable { case stop, trip; var id: String { rawValue } }

/// Entry view for the Bunntravel tab: one board with an "Up next" hero, then every saved stop and trip as a card.
/// Refreshes every 30 s, and only while this view is on screen and the window is visible.
struct CommuteRoot: View {
    @Environment(SuiteVisibility.self) private var visibility
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var model = CommuteModel.shared
    @State private var adding: AddKind?
    @State private var planning = false
    @State private var showAdd = false

    private var isEmpty: Bool { model.stops.isEmpty && model.trips.isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            if isEmpty { empty } else { board }
        }
        .padding(.horizontal, 24).padding(.top, 34).padding(.bottom, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(LinearGradient(colors: [pal.top, pal.bottom], startPoint: .top, endPoint: .bottom))
        .foregroundStyle(pal.ink)
        .environment(\.colorScheme, .dark)
        .animation(house(reduce), value: isEmpty)
        .sheet(item: $adding) { AddSheet(model: model, trip: $0 == .trip).dismissOnOutsideClick() }
        .sheet(isPresented: $planning, onDismiss: { model.pendingTrip = nil }) { PlanSheet(model: model, request: model.pendingTrip).dismissOnOutsideClick() }
        .onChange(of: model.pendingTrip) { _, r in if r != nil { planning = true } }
        .onAppear { if model.pendingTrip != nil { planning = true } }
        // Id changes with visibility: hidden window cancels the loop, showing it again restarts it.
        .task(id: visibility.visible) { if visibility.visible { await model.loop() } }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 12) {
            BunnyMascot(CommuteModule.logo).frame(width: 34, height: 41)
            Text("Bunntravel").font(.serif(26, .semibold))
            Spacer()
            if model.offline {
                Label("Offline, showing saved", systemImage: "wifi.slash")
                    .font(.system(size: 12, weight: .semibold, design: .rounded)).foregroundStyle(slight)
                    .padding(.horizontal, 10).padding(.vertical, 5).background(Capsule().fill(slight.opacity(0.14)))
            } else if let u = model.updated {
                Text("Updated \(hhmm(u))").font(.system(size: 12, weight: .medium, design: .rounded)).foregroundStyle(pal.inkSoft)
            }
            Button { planning = true } label: { Label("Plan a trip", systemImage: "arrow.triangle.turn.up.right.diamond") }
                .buttonStyle(BunnyButtonStyle())
            addMenu
        }
    }

    /// The one gold action. A popover of two house rows, because a system Menu drops the capsule styling.
    private var addMenu: some View {
        Button { showAdd = true } label: { Label("Add", systemImage: "plus") }
            .buttonStyle(BunnyButtonStyle(prominent: true))
            .popover(isPresented: $showAdd, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 2) {
                    PlateButton { showAdd = false; adding = .stop } label: { Label("Stop", systemImage: "mappin.circle").frame(maxWidth: .infinity, alignment: .leading) }
                    PlateButton { showAdd = false; adding = .trip } label: { Label("Trip", systemImage: "arrow.triangle.turn.up.right.diamond").frame(maxWidth: .infinity, alignment: .leading) }
                }
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .padding(8).frame(width: 150).foregroundStyle(pal.ink).environment(\.colorScheme, .dark)
            }
            .accessibilityLabel("Add a stop or a trip")
    }

    // MARK: Board

    private var board: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                UpNext(model: model).frame(maxWidth: 720, alignment: .leading)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 330), spacing: 14, alignment: .top)], spacing: 14) {
                    ForEach(model.stops) { StopCard(stop: $0, model: model).transition(.scale(scale: 0.97).combined(with: .opacity)) }
                    ForEach(model.trips) { SavedTripCard(trip: $0, model: model).transition(.scale(scale: 0.97).combined(with: .opacity)) }
                }
                .animation(house(reduce), value: model.stops.map(\.id) + model.trips.map(\.id.uuidString))
            }
            .padding(.bottom, 4)
        }
        .scrollIndicators(.never)
    }

    private var empty: some View {
        VStack(spacing: 12) {
            BunnyView(pose: .sit, wear: [.tuxedo]).frame(width: 96, height: 115)
            Text("Where to?").font(.serif(20, .medium))
            Text("Save a stop for its live departures, or a trip like Home → Work for the next connections.")
                .font(.callout).foregroundStyle(pal.inkSoft).multilineTextAlignment(.center).frame(maxWidth: 360)
            HStack(spacing: 8) {
                Button("Add a stop") { adding = .stop }.buttonStyle(BunnyButtonStyle(prominent: true))
                Button("Plan a trip") { planning = true }.buttonStyle(BunnyButtonStyle())
            }.padding(.top, 4)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .transition(.opacity)
    }
}

// MARK: - Up next

/// The pinned stop or trip (or the first saved one) as one big countdown. The bunny reflects the moment:
/// sits, hops when it is time to leave, droops its ears when late or cancelled, sleeps when nothing is near.
private struct UpNext: View {
    var model: CommuteModel
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var hop = false

    var body: some View {
        // Once a minute is enough for a minutes countdown, and the timeline pauses with the window.
        TimelineView(.everyMinute) { ctx in content(now: ctx.date) }
    }

    @ViewBuilder private func content(now: Date) -> some View {
        if let s = model.sections(limit: 3, now: now).first {
            let walk = CommuteSettings.walkMin
            let m = TravelFeed.Moment(section: s, now: now, walkMin: walk)
            let r = m.row, go = m.go, cancelled = m.cancelled, leaveIn = m.leaveIn
            let loading = r == nil && model.fetching
            let text = loading ? "Loading…" : m.text
            Card(title: "Up next · \(s.title)", symbol: model.pinned != nil ? "pin.fill" : "sparkles", palette: pal) {
                HStack(alignment: .center, spacing: 16) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(text)
                            .font(.serif(r == nil ? 26 : 50, .light))
                            .foregroundStyle(r.map { delayColor($0.delay) } ?? pal.inkSoft)
                            .contentTransition(.numericText()).animation(reduce ? nil : .spring(duration: 0.4, bounce: 0.2), value: text)
                            .lineLimit(1).minimumScaleFactor(0.6)
                        if let r {
                            HStack(spacing: 8) {
                                LineBadge(mode: .other, line: r.badge, symbol: r.symbol)
                                Text(r.end.map { "\(hhmm(r.when)) → \(hhmm($0))" } ?? r.title).font(.callout).lineLimit(1)
                                if r.delay > 0 { DelayCapsule(min: r.delay) }
                            }
                            if go {
                                Label("Leave now" + (walk > 0 ? " · \(walk) min walk" : ""), systemImage: "figure.walk")
                                    .font(.system(size: 12, weight: .semibold, design: .rounded)).foregroundStyle(Palette.navy)
                                    .padding(.horizontal, 10).padding(.vertical, 4).background(Capsule().fill(Palette.gold))
                                    .transition(.scale(scale: 0.9).combined(with: .opacity))
                            } else if walk > 0, let li = leaveIn, li > 0, li < 60 {
                                HStack(spacing: 8) {
                                    Text("Leave in \(li) min").font(.system(size: 12, weight: .medium, design: .rounded)).foregroundStyle(pal.inkSoft)
                                    Button("Remind me") { Bunn.host.addTimer(Double(li * 60), label: "Leave for \(s.title)") }
                                        .buttonStyle(.plain).font(.system(size: 12, weight: .semibold, design: .rounded)).foregroundStyle(Palette.gold)
                                        .help("Starts a Bunnclock timer that rings when it is time to walk out.")
                                }
                            }
                            let later = m.later.map { TravelFeed.countdown($0.when, now: now) }
                            if !later.isEmpty {
                                Text("then " + later.joined(separator: " · ")).font(.caption).foregroundStyle(pal.inkSoft)
                            }
                        }
                        if let c = cancelled {
                            Label("\(c.badge) to \(c.title) is cancelled", systemImage: "xmark.circle.fill")
                                .font(.system(size: 12, weight: .medium, design: .rounded)).foregroundStyle(late)
                        }
                    }
                    Spacer(minLength: 8)
                    BunnyView(pose: loading ? .sit : m.pose == .sleep ? .sleep : m.pose == .leap ? .leap : .sit, wear: [.tuxedo],
                              earTwitch: loading ? 1 : 0, earDroop: m.bad ? 1 : 0)
                        .frame(width: 80, height: 96)
                        .offset(y: hop ? -12 : 0)
                        .animation(reduce ? nil : .spring(duration: 0.3, bounce: 0.55), value: hop)
                }
                .animation(house(reduce), value: go)
            }
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Up next, \(s.title): \(text)")
            .task(id: go) {
                guard go, !reduce else { return }
                for _ in 0..<3 {
                    hop = true; try? await Task.sleep(for: .milliseconds(260))
                    hop = false; try? await Task.sleep(for: .milliseconds(260))
                }
            }
        }
    }
}

// MARK: - Small pieces

private struct LineBadge: View {
    var mode: CommuteMode
    var line: String?
    var symbol: String? = nil
    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: symbol ?? mode.symbol).font(.system(size: 10, weight: .semibold))
            if let line, !line.isEmpty { Text(line).font(.system(size: 12, weight: .semibold, design: .rounded)).lineLimit(1) }
        }
        .padding(.horizontal, 8).padding(.vertical, 3)
        .background(Capsule().fill(Color.white.opacity(0.12)))
    }
}

private struct DelayCapsule: View {
    var min: Int
    var body: some View {
        Text("+\(min)").font(.system(size: 11, weight: .semibold, design: .rounded).monospacedDigit())
            .foregroundStyle(delayColor(min)).padding(.horizontal, 6).padding(.vertical, 2)
            .background(Capsule().fill(delayColor(min).opacity(0.18)))
            .accessibilityLabel("\(min) minutes late")
    }
}

/// A tappable row with a soft hover plate, for search results and connections.
private struct PlateButton<Content: View>: View {
    var action: () -> Void
    @ViewBuilder var label: Content
    @State private var hover = false
    var body: some View {
        Button(action: action) { label.padding(.horizontal, 8).padding(.vertical, 6).contentShape(Rectangle()) }
            .buttonStyle(PressStyle(scale: 0.98))
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.white.opacity(hover ? 0.09 : 0)))
            .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hover = h } }
    }
}

// MARK: - Cards

private struct CardMenu<Extra: View>: View {
    var pinned: Bool
    var pin: () -> Void
    var earlier: () -> Void
    var later: () -> Void
    var remove: () -> Void
    @ViewBuilder var extra: Extra
    var body: some View {
        Menu {
            Button(pinned ? "Unpin from menu bar" : "Pin to menu bar and widget", systemImage: pinned ? "pin.slash" : "pin", action: pin)
            extra
            Divider()
            Button("Move earlier", systemImage: "arrow.up", action: earlier)
            Button("Move later", systemImage: "arrow.down", action: later)
            Divider()
            Button("Remove", systemImage: "trash", role: .destructive, action: remove)
        } label: {
            Image(systemName: pinned ? "pin.fill" : "ellipsis")
                .font(.system(size: 12, weight: .semibold)).foregroundStyle(pinned ? Palette.gold : pal.inkSoft)
                .frame(width: 26, height: 26).background(Circle().fill(Color.white.opacity(0.07)))
                .contentTransition(.symbolEffect(.replace))
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        .accessibilityLabel("Options")
    }
}

/// A thin gold ring marks the pinned card.
private struct PinRing: ViewModifier {
    var on: Bool
    func body(content: Content) -> some View {
        content.overlay {
            RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Palette.gold.opacity(on ? 0.7 : 0), lineWidth: 1.5)
                .animation(.easeOut(duration: 0.2), value: on).allowsHitTesting(false)
        }
    }
}

private struct StopCard: View {
    var stop: CommuteStop
    var model: CommuteModel
    @State private var filtering = false

    var body: some View {
        TimelineView(.everyMinute) { ctx in
            let deps = model.upcoming(stop, now: ctx.date).prefix(6)
            let f = model.filter(stop)
            Card(title: stop.name, symbol: (deps.first?.mode ?? .bus).symbol, palette: pal) {
                if f.isOn {
                    Text("Showing " + [f.lines.isEmpty ? nil : "lines " + f.lines.joined(separator: ", "), f.to.map { "towards \($0)" }].compactMap { $0 }.joined(separator: " "))
                        .font(.caption).foregroundStyle(pal.inkSoft).lineLimit(1)
                }
                if deps.isEmpty {
                    Text(model.boards[stop.id] == nil ? "Loading…" : f.isOn ? "Nothing matches your filter right now" : "No departures soon")
                        .font(.callout).foregroundStyle(pal.inkSoft)
                }
                ForEach(Array(deps.enumerated()), id: \.offset) { _, d in DepartureRow(dep: d, now: ctx.date) }
            }
        }
        .modifier(PinRing(on: model.isPinned(stop)))
        .overlay(alignment: .topTrailing) {
            CardMenu(pinned: model.isPinned(stop), pin: { model.togglePin(stop) }, earlier: { model.moveStop(stop, by: -1) },
                     later: { model.moveStop(stop, by: 1) }, remove: { model.remove(stop) }) {
                Button("Filter lines and direction…", systemImage: "line.3.horizontal.decrease") { filtering = true }
            }
            .padding(12)
            .popover(isPresented: $filtering, arrowEdge: .bottom) { FilterPopover(stop: stop, model: model) }
        }
    }
}

private struct FilterPopover: View {
    var stop: CommuteStop
    var model: CommuteModel
    var body: some View {
        let c = model.choices(stop), f = model.filter(stop)
        VStack(alignment: .leading, spacing: 10) {
            Text("Show only…").font(.serif(15, .semibold))
            if c.lines.isEmpty && c.to.isEmpty { Text("Departures haven't loaded yet.").font(.callout).foregroundStyle(pal.inkSoft) }
            if !c.lines.isEmpty {
                Text("Lines").font(.caption).foregroundStyle(pal.inkSoft)
                FlowChips(items: c.lines, selected: Set(f.lines)) { l in
                    var n = f; if let i = n.lines.firstIndex(of: l) { n.lines.remove(at: i) } else { n.lines.append(l) }
                    model.setFilter(n, for: stop)
                }
            }
            if !c.to.isEmpty {
                Text("Towards").font(.caption).foregroundStyle(pal.inkSoft)
                FlowChips(items: c.to, selected: f.to.map { [$0] } ?? []) { d in
                    var n = f; n.to = n.to == d ? nil : d; model.setFilter(n, for: stop)
                }
            }
            if f.isOn { Button("Show everything") { model.setFilter(StopFilter(), for: stop) }.buttonStyle(BunnyButtonStyle()) }
        }
        .padding(16).frame(width: 320)
        .foregroundStyle(pal.ink).environment(\.colorScheme, .dark)
    }
}

/// Wrapping toggle chips in the same gold as `BunnyChips`; the destination list can be long.
private struct FlowChips: View {
    var items: [String]
    var selected: Set<String>
    var toggle: (String) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduce
    var body: some View {
        Wrap(spacing: 6) {
            ForEach(items, id: \.self) { i in
                let on = selected.contains(i)
                Button { withAnimation(house(reduce)) { toggle(i) } } label: {
                    Text(i).font(.system(size: 12, weight: .semibold, design: .rounded)).lineLimit(1)
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(Capsule().fill(on ? Palette.gold : Color.white.opacity(0.1)))
                        .foregroundStyle(on ? Palette.navy : Color.white.opacity(0.85))
                }.buttonStyle(PressStyle(scale: 0.92)).accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }
}

/// One departure on one line: badge, destination, platform, late capsule, countdown.
private struct DepartureRow: View {
    var dep: Departure
    var now: Date
    var body: some View {
        let mins = Int((dep.best.timeIntervalSince(now) / 60).rounded(.down))
        let text = dep.cancelled ? "Cancelled" : TravelFeed.countdown(dep.best, now: now)
        HStack(spacing: 10) {
            LineBadge(mode: dep.mode, line: dep.line).frame(minWidth: 56, alignment: .leading)
            VStack(alignment: .leading, spacing: 1) {
                Text(dep.to).lineLimit(2).fixedSize(horizontal: false, vertical: true).strikethrough(dep.cancelled)
                    .foregroundStyle(dep.cancelled ? pal.inkSoft : pal.ink)
                if let p = dep.platform, p.count <= 4 {
                    let rail = dep.mode == .train || dep.mode == .metro
                    Text((rail ? "Track " : "Stop ") + p).font(.system(size: 11, weight: .medium, design: .rounded)).foregroundStyle(pal.inkSoft)
                        .help(rail ? "Leaves from this track" : "Board at this stop position")
                }
            }
            Spacer(minLength: 6)
            Group { if dep.delayMin > 0 && !dep.cancelled { DelayCapsule(min: dep.delayMin) } else { Color.clear } }
                .frame(width: 34, alignment: .trailing)
            Text(text)
                .font(.system(size: 14, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(delayColor(dep.delayMin, cancelled: dep.cancelled))
                .contentTransition(.numericText()).animation(.spring(duration: 0.4, bounce: 0.2), value: text)
                .frame(minWidth: 50, alignment: .trailing)
        }
        .font(.callout)
        .help("Scheduled \(hhmm(dep.scheduled))")
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(dep.line) to \(dep.to), " + (dep.cancelled ? "cancelled" : mins < 1 ? "now" : "in \(mins) minutes")
                            + (dep.delayMin > 0 && !dep.cancelled ? ", \(dep.delayMin) minutes late" : ""))
    }
}

/// One connection: times, duration and ride badges. Click for the legs.
private struct ConnectionRow: View {
    var t: CommuteTrip
    @State private var open = false
    var body: some View {
        PlateButton { open = true } label: {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 4) {
                        Text(hhmm(t.bestStart)).foregroundStyle(delayColor(t.delayMin))
                        Text("→ \(hhmm(t.bestEnd))")
                        if t.delayMin > 0 { DelayCapsule(min: t.delayMin) }
                    }.font(.system(size: 14, weight: .semibold, design: .rounded).monospacedDigit())
                    Text("\(Int((t.bestEnd.timeIntervalSince(t.bestStart) / 60).rounded())) min"
                         + (t.delayMin != 0 ? " · was \(hhmm(t.start))" : "")).font(.caption).foregroundStyle(pal.inkSoft)
                }
                Spacer(minLength: 6)
                HStack(spacing: 4) {
                    // Walking legs add noise here; the detail view shows them.
                    ForEach(Array(t.legs.filter { $0.mode != .walk }.prefix(4).enumerated()), id: \.offset) { LineBadge(mode: $0.element.mode, line: $0.element.line) }
                }
            }
        }
        .popover(isPresented: $open, arrowEdge: .trailing) { TripDetail(trip: t) }
        .accessibilityHint("Shows the legs of this connection")
    }
}

private struct TripDetail: View {
    var trip: CommuteTrip
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("\(hhmm(trip.bestStart)) → \(hhmm(trip.bestEnd))").font(.serif(17, .semibold))
            let rides = trip.legs.filter { $0.mode != .walk }.count
            Text("\(Int((trip.bestEnd.timeIntervalSince(trip.bestStart) / 60).rounded())) min · "
                 + (rides <= 1 ? "no transfers" : "\(rides - 1) transfer\(rides == 2 ? "" : "s")")).font(.caption).foregroundStyle(pal.inkSoft)
            Hairline(color: pal.ink)
            ForEach(Array(trip.legs.enumerated()), id: \.offset) { i, leg in
                HStack(alignment: .top, spacing: 8) {
                    Text(leg.start.map(hhmm) ?? "").font(.system(size: 12, weight: .medium, design: .rounded).monospacedDigit())
                        .foregroundStyle(pal.inkSoft).frame(width: 40, alignment: .trailing)
                    Image(systemName: leg.mode.symbol).frame(width: 16)
                    VStack(alignment: .leading, spacing: 1) {
                        if leg.mode == .walk {
                            Text("Walk" + (leg.minutes.map { " \($0) min" } ?? "")).font(.callout)
                            if !leg.to.isEmpty { Text("to \(leg.to)").font(.caption).foregroundStyle(pal.inkSoft) }
                        } else {
                            Text("\(leg.line ?? "") \(leg.from)").font(.callout.weight(.medium))
                            Text("to \(leg.to)" + (leg.minutes.map { " · \($0) min" } ?? "")).font(.caption).foregroundStyle(pal.inkSoft)
                        }
                    }
                }
                if i < trip.legs.count - 1, let end = leg.end, let next = trip.legs[i + 1].start, leg.mode != .walk, trip.legs[i + 1].mode != .walk {
                    let wait = Int((next.timeIntervalSince(end) / 60).rounded())
                    if wait > 0 { Text("Change here: \(wait) min").font(.caption).foregroundStyle(pal.inkSoft).padding(.leading, 48) }
                }
            }
        }
        .padding(16).frame(width: 320)
        .foregroundStyle(pal.ink).environment(\.colorScheme, .dark)
    }
}

private struct SavedTripCard: View {
    var trip: SavedTrip
    var model: CommuteModel
    @State private var renaming = false
    @State private var draft = ""
    @State private var dating = false

    var body: some View {
        TimelineView(.everyMinute) { ctx in
            let results = model.upcoming(trip, now: ctx.date).prefix(4)
            Card(title: trip.title, symbol: "arrow.triangle.turn.up.right.diamond", palette: pal) {
                if let d = trip.date {
                    Text(d.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))).font(.system(size: 12, weight: .medium, design: .rounded)).foregroundStyle(pal.inkSoft)
                }
                if results.isEmpty {
                    Text(model.tripResults[trip.id.uuidString] == nil ? "Loading…" : "No connections found").font(.callout).foregroundStyle(pal.inkSoft)
                }
                ForEach(Array(results)) { ConnectionRow(t: $0) }
                if let next = results.first {
                    let secs = TripRequest.leaveIn(next, walkMin: CommuteSettings.walkMin, now: ctx.date), li = Int((secs / 60).rounded(.up))
                    if li > 0, li < 60 {
                        HStack(spacing: 8) {
                            Text("Leave in \(li) min").font(.system(size: 12, weight: .medium, design: .rounded)).foregroundStyle(pal.inkSoft)
                            Button("Remind me") { Bunn.host.addTimer(secs, label: "Leave for \(trip.title)") }
                                .buttonStyle(.plain).font(.system(size: 12, weight: .semibold, design: .rounded)).foregroundStyle(Palette.gold)
                                .help("Starts a Bunnclock timer that rings when it is time to walk out.")
                        }
                    }
                }
            }
        }
        .modifier(PinRing(on: model.isPinned(trip)))
        .overlay(alignment: .topTrailing) {
            CardMenu(pinned: model.isPinned(trip), pin: { model.togglePin(trip) }, earlier: { model.moveTrip(trip, by: -1) },
                     later: { model.moveTrip(trip, by: 1) }, remove: { model.remove(trip) }) {
                Button("Rename…", systemImage: "pencil") { draft = trip.name ?? ""; renaming = true }
                Button("Travel date…", systemImage: "calendar") { dating = true }
                Button("Reverse direction", systemImage: "arrow.left.arrow.right") { model.reverse(trip) }
            }
            .padding(12)
            .popover(isPresented: $dating, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Travel date").font(.serif(15, .semibold))
                    DatePicker("Travel date", selection: Binding(get: { trip.date ?? Date() }, set: { model.setDate(trip, to: $0) }),
                               in: Date()..., displayedComponents: .date).labelsHidden()
                    HStack {
                        if trip.date != nil { Button("Clear") { model.setDate(trip, to: nil); dating = false }.buttonStyle(BunnyButtonStyle()) }
                        Spacer()
                        Button("Done") { if trip.date == nil { model.setDate(trip, to: Date()) }; dating = false }.buttonStyle(BunnyButtonStyle(prominent: true)).keyboardShortcut(.defaultAction)
                    }
                }.padding(16).frame(width: 270).foregroundStyle(pal.ink).environment(\.colorScheme, .dark)
            }
            .popover(isPresented: $renaming, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Name this trip").font(.serif(15, .semibold))
                    BunnyField(placeholder: trip.route, text: $draft, onSubmit: { model.rename(trip, to: draft); renaming = false })
                    HStack { Spacer(); Button("Save") { model.rename(trip, to: draft); renaming = false }.buttonStyle(BunnyButtonStyle(prominent: true)).keyboardShortcut(.defaultAction) }
                }.padding(16).frame(width: 270).foregroundStyle(pal.ink).environment(\.colorScheme, .dark)
            }
        }
    }
}

// MARK: - Adding

private struct StopPicker: View {
    var label: String
    @Binding var pick: CommuteStop?
    var allowHere = false
    @State private var query = ""
    @State private var results: [CommuteStop] = []
    @State private var nearby: [CommuteStop] = []
    @State private var searching = false

    private var here: BunnPlace? { Bunn.host.here }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.serif(13.5, .medium)).foregroundStyle(pal.inkSoft)
            if let s = pick {
                HStack(spacing: 8) {
                    Image(systemName: s.sid.contains(",") && s.provider == .transitous ? "location.fill" : "mappin.circle.fill").foregroundStyle(Palette.gold)
                    Text(s.name).font(.system(size: 13, weight: .semibold, design: .rounded))
                    if let d = s.detail { Text(d).font(.caption).foregroundStyle(pal.inkSoft).lineLimit(1) }
                    Spacer()
                    Button { pick = nil } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(PressStyle(scale: 0.85)).foregroundStyle(pal.inkSoft).accessibilityLabel("Clear")
                }
                .padding(.horizontal, 12).padding(.vertical, 8).background(Capsule().fill(Color.white.opacity(0.09)))
                .transition(.scale(scale: 0.97).combined(with: .opacity))
            } else {
                BunnyField(placeholder: "Search a stop or station", text: $query)
                if searching { ProgressView().controlSize(.small) }
                if query.count < 2 {
                    if allowHere, let h = here {
                        row("My location", "location.fill", nil) { pick = CommuteStop(provider: .transitous, sid: "\(h.lat),\(h.lon)", name: "My location", detail: nil, lat: h.lat, lon: h.lon) }
                    }
                    if !nearby.isEmpty { Text("Near you").font(.caption).foregroundStyle(pal.inkSoft).padding(.top, 2) }
                    ForEach(nearby.prefix(5)) { s in row(s.name, "mappin.circle", s.detail) { pick = s } }
                }
                ForEach(results.prefix(8)) { s in row(s.name, nil, s.detail) { pick = s } }
            }
        }
        // Debounced: a search is one request per provider, so wait until typing pauses.
        .task(id: query) {
            guard query.count >= 2 else { results = []; return }
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            searching = true
            let r = await Transit.search(query)
            if !Task.isCancelled { results = r; searching = false }
        }
        .task(id: here?.id) { if let h = here { nearby = await Transit.nearby(lat: h.lat, lon: h.lon) } }
    }

    private func row(_ name: String, _ symbol: String?, _ detail: String?, _ action: @escaping () -> Void) -> some View {
        PlateButton(action: action) {
            HStack(spacing: 8) {
                if let symbol { Image(systemName: symbol).font(.caption).frame(width: 14).foregroundStyle(pal.inkSoft) }
                Text(name).font(.system(size: 13, weight: .medium, design: .rounded))
                if let d = detail, !d.isEmpty { Text(d).font(.caption).foregroundStyle(pal.inkSoft).lineLimit(1) }
                Spacer()
            }
        }
    }
}

/// Plan once without saving: pick two places, see the connections, optionally save the pair as a trip.
private struct PlanSheet: View {
    var model: CommuteModel
    var request: TripRequest? = nil
    @State private var weather: BunnWeatherPoint?
    @State private var wear: [BunnyAccessory] = [.tuxedo]
    @State private var timerSet = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var from: CommuteStop?
    @State private var to: CommuteStop?
    @State private var results: [CommuteTrip]?
    @State private var busy = false

    private func isHere(_ s: CommuteStop?) -> Bool { s.map { $0.sid.contains(",") && $0.provider == .transitous } ?? false }
    private var saveable: Bool { from != nil && to != nil && !isHere(from) && !isHere(to) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SheetTitle(request.map { "To \($0.title)" } ?? "Plan a trip", symbol: "arrow.triangle.turn.up.right.diamond")
            if let request { destination(request) }
            StopPicker(label: "From", pick: $from, allowHere: true)
            StopPicker(label: "To", pick: $to)
            if busy { ProgressView().controlSize(.small) }
            if let results {
                if results.isEmpty { Text("No connections found.").font(.callout).foregroundStyle(pal.inkSoft) }
                ScrollView { VStack(alignment: .leading, spacing: 4) { ForEach(results.prefix(5)) { ConnectionRow(t: $0) } } }.frame(maxHeight: 220)
                if let request, let t = results.first { leaveTimer(request, t) }
            }
            Spacer(minLength: 0)
            HStack {
                Button("Close") { dismiss() }.buttonStyle(BunnyButtonStyle())
                Spacer()
                if saveable, results != nil { Button("Save trip") { model.add(from: from!, to: to!); dismiss() }.buttonStyle(BunnyButtonStyle()) }
                Button { Task { await search() } } label: {
                    HStack(spacing: 6) {
                        if busy { ProgressView().controlSize(.small).tint(Palette.navy) } else { Image(systemName: "magnifyingglass") }
                        Text(busy ? "Searching…" : "Find connections")
                    }
                }
                .buttonStyle(BunnyButtonStyle(prominent: true)).disabled(from == nil || to == nil || busy)
                .keyboardShortcut(.return, modifiers: .command)
            }
        }
        .padding(22).frame(width: 440, height: 620)
        .background(LinearGradient(colors: [pal.top, pal.bottom], startPoint: .top, endPoint: .bottom))
        .foregroundStyle(pal.ink)
        .environment(\.colorScheme, .dark)
        .animation(house(reduce), value: from)
        .animation(house(reduce), value: to)
        .onChange(of: from) { results = nil }
        .onChange(of: to) { results = nil }
    }

    private func search() async {
        guard let from, let to else { return }
        busy = true; defer { busy = false }
        let all = (await model.plan(from: from, to: to) ?? []).filter { $0.bestStart > Date().addingTimeInterval(-60) }
        results = request == nil ? all : TripRequest.inTime(all, arrive: request?.arrive)
    }

    /// Where you are going: the bunny dressed for the walk there and the forecast for when you arrive.
    private func destination(_ r: TripRequest) -> some View {
        HStack(spacing: 12) {
            BunnyView(pose: .sit, wear: wear).frame(width: 44, height: 53).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(r.name).font(.headline).lineLimit(2)
                if let a = r.arrive { Text("Be there by \(hhmm(a))").font(.caption).foregroundStyle(pal.inkSoft) }
                if let w = weather { Label("\(Int(w.temp.rounded()))° when you arrive", systemImage: w.symbol).font(.caption).foregroundStyle(pal.inkSoft) }
            }
            Spacer(minLength: 0)
        }
        .task {
            from = from ?? Bunn.host.here.map { CommuteStop(provider: .transitous, sid: "\($0.lat),\($0.lon)", name: "My location", detail: nil, lat: $0.lat, lon: $0.lon) }
            to = r.stop
            wear = [.tuxedo] + (await Bunn.host.walkWear(lat: r.lat, lon: r.lon)).filter { $0 != .tuxedo }
            weather = await Bunn.host.weather(lat: r.lat, lon: r.lon, at: r.arrive ?? Date().addingTimeInterval(1800))
            if from != nil { await search() }
        }
    }

    private func leaveTimer(_ r: TripRequest, _ t: CommuteTrip) -> some View {
        let secs = TripRequest.leaveIn(t, walkMin: CommuteSettings.walkMin)
        return Button(timerSet ? "Timer set ✓" : "Remind me to leave (\(hhmm(t.bestStart.addingTimeInterval(-Double(CommuteSettings.walkMin) * 60))))") {
            Bunn.host.addTimer(secs, label: "Leave for \(r.title)"); timerSet = true
        }
        .buttonStyle(BunnyButtonStyle(prominent: true)).disabled(timerSet || secs < 60)
        .help("A Bunnclock timer that rings when it is time to walk to the stop.")
    }
}

private struct SheetTitle: View {
    var text: String, symbol: String
    init(_ text: String, symbol: String) { self.text = text; self.symbol = symbol }
    var body: some View {
        HStack(spacing: 10) {
            BunnyView(wear: [.tuxedo]).frame(width: 24, height: 29)
            Text(text).font(.serif(20, .semibold))
        }
    }
}

private struct AddSheet: View {
    var model: CommuteModel
    var trip: Bool
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var stop: CommuteStop?
    @State private var from: CommuteStop?
    @State private var to: CommuteStop?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            SheetTitle(trip ? "Add a trip" : "Add a stop", symbol: trip ? "arrow.triangle.turn.up.right.diamond" : "mappin.circle")
            if trip {
                StopPicker(label: "From", pick: $from)
                StopPicker(label: "To", pick: $to)
            } else {
                StopPicker(label: "Stop", pick: $stop)
            }
            Spacer(minLength: 0)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.buttonStyle(BunnyButtonStyle()).keyboardShortcut(.cancelAction)
                Button("Save") {
                    if trip, let from, let to { model.add(from: from, to: to) } else if let stop { model.add(stop) }
                    dismiss()
                }
                .buttonStyle(BunnyButtonStyle(prominent: true)).keyboardShortcut(.defaultAction)
                .disabled(trip ? (from == nil || to == nil) : stop == nil)
            }
        }
        .padding(22).frame(width: 420, height: trip ? 460 : 360)
        .background(LinearGradient(colors: [pal.top, pal.bottom], startPoint: .top, endPoint: .bottom))
        .foregroundStyle(pal.ink)
        .environment(\.colorScheme, .dark)
        .animation(house(reduce), value: stop)
        .animation(house(reduce), value: from)
        .animation(house(reduce), value: to)
    }
}

/// Chips at their natural width, wrapping onto new lines like text; nothing gets cut off.
private struct Wrap: Layout {
    var spacing: CGFloat = 6
    private func rows(_ subviews: Subviews, width: CGFloat) -> [[Int]] {
        var out: [[Int]] = [[]], x: CGFloat = 0
        for (i, v) in subviews.enumerated() {
            let w = v.sizeThatFits(.unspecified).width
            if x + w > width, !out[out.count - 1].isEmpty { out.append([]); x = 0 }
            out[out.count - 1].append(i); x += w + spacing
        }
        return out
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 280
        let r = rows(subviews, width: width)
        let h = r.map { $0.map { subviews[$0].sizeThatFits(.unspecified).height }.max() ?? 0 }
        return CGSize(width: width, height: h.reduce(0, +) + spacing * CGFloat(max(0, r.count - 1)))
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(subviews, width: bounds.width) {
            var x = bounds.minX, h: CGFloat = 0
            for i in row {
                let s = subviews[i].sizeThatFits(.unspecified)
                subviews[i].place(at: CGPoint(x: x, y: y), proposal: .init(s)); x += s.width + spacing; h = max(h, s.height)
            }
            y += h + spacing
        }
    }
}
