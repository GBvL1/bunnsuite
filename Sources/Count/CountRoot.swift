import SwiftUI
import EventKit
import BunnSDK

private let pal = Palette.make(.dawn, .clear)

/// How the bunny feels about it: asleep with nothing ahead, calm far off, ears up within a month, hopping in the last week, a party hat on the day.
struct CountBunny: View {
    var days: Int?
    var body: some View {
        let d = days ?? -1
        BunnyView(breed: .dutch, pose: d < 0 ? .sleep : d < 7 ? .leap : .sit,
                  wear: d == 0 ? [.partyHat] : d < 0 ? [.nightcap] : [],
                  earTwitch: (0..<30).contains(d) ? 0.7 : 0)
    }
}

private func daysText(_ d: Int) -> String { d == 0 ? "Today!" : d == 1 ? "Tomorrow" : "\(d) days" }
private func dateText(_ i: CountItem, short: Bool = false) -> String {
    (i.next() ?? i.date()).map { $0.formatted(short ? .dateTime.weekday(.abbreviated).day().month(.abbreviated) : .dateTime.weekday(.wide).day().month(.wide)) } ?? ""
}

struct CountRoot: View {
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var editing: CountItem?
    @State private var isNew = false
    private var m: CountModel { CountModel.shared }

    var body: some View {
        BunnyPage(palette: pal) {
            BunnyHeader("Bunncount", mascot: CountModule.logo, palette: pal) {
                Button { add() } label: { Label("Add", systemImage: "plus") }
                    .buttonStyle(BunnyButtonStyle(prominent: true)).keyboardShortcut("n", modifiers: .command)
            }
        } content: {
            if m.items.isEmpty { empty } else { list }
        }
        .sheet(item: $editing) { i in CountEditor(item: i, isNew: isNew) { editing = nil }.dismissOnOutsideClick() }
    }

    /// Own countdowns open the editor; birthdays and trips open the app they come from.
    private func tap(_ i: CountItem) {
        if i.id.hasPrefix("contact-") { NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Contacts.app")) }
        else if i.id.hasPrefix("trip-") { NSWorkspace.shared.open(URL(string: "bunnsuite://commute")!) }
        else { isNew = false; editing = i }
    }

    private func add(_ i: CountItem = CountItem(title: "", emoji: "🎉", day: CountItem.dayString(Date().addingTimeInterval(7 * 86400)), yearly: false)) {
        isNew = true; editing = i
    }

    private var empty: some View {
        VStack(spacing: 14) {
            BunnyHero(palette: pal) {
                CountBunny(days: nil)
            } text: {
                Text("Nothing to count down to yet").font(.serif(24, .semibold)).fixedSize(horizontal: false, vertical: true)
                Text("Add a birthday, a trip or a holiday, and the bunny will count the days with you.")
                    .font(.system(size: 13, design: .rounded)).foregroundStyle(pal.inkSoft).fixedSize(horizontal: false, vertical: true)
            }
            Card(title: "One tap", symbol: "sparkles", palette: pal) {
                FlowLayout(spacing: 8) {
                    ForEach(CountFeed.holidays, id: \.title) { h in
                        Button("\(h.emoji) \(h.title)") { withAnimation(bunnySpring(reduce)) { m.save(CountModel.holiday(h)) } }.buttonStyle(BunnyButtonStyle())
                    }
                }
            }
            contactsRow
        }
    }

    private var list: some View {
        let up = m.upcoming
        return VStack(alignment: .leading, spacing: 14) {
            if let first = up.first { hero(first.item, first.days) }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 260), spacing: 12)], spacing: 12) {
                ForEach(up.dropFirst(), id: \.item.id) { row($0.item, $0.days).transition(.scale(scale: 0.96).combined(with: .opacity)) }
                ForEach(m.past) { row($0, nil).transition(.opacity) }
            }
            contactsRow
        }
        .animation(bunnySpring(reduce), value: m.items)
    }

    private func hero(_ i: CountItem, _ days: Int) -> some View {
        Button { tap(i) } label: {
            BunnyHero(palette: pal) {
                CountBunny(days: days).bunnyHop(days)
            } text: {
                Text(days == 0 ? "Today!" : "\(days)").font(.serif(days == 0 ? 44 : 64, .semibold)).contentTransition(.numericText())
                if days > 0 { Text(days == 1 ? "day until" : "days until").font(.serif(15)).foregroundStyle(pal.inkSoft) }
                Text("\(i.emoji) \(i.title)").font(.serif(22, .medium)).lineLimit(2).multilineTextAlignment(.leading)
                Text(dateText(i)).font(.system(size: 12, design: .rounded)).foregroundStyle(pal.inkSoft)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(scale: 0.99))
        .accessibilityLabel("\(i.title), \(daysText(days)). \(CountModel.isLive(i) ? "Open" : "Edit")")
    }

    private func row(_ i: CountItem, _ days: Int?) -> some View {
        Button { tap(i) } label: {
            HStack(spacing: 12) {
                Text(i.emoji).font(.system(size: 26)).frame(width: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(i.title).font(.serif(15, .medium)).lineLimit(1)
                    Text(dateText(i, short: true) + (i.id.hasPrefix("contact-") ? " · Contacts" : i.id.hasPrefix("trip-") ? " · Bunntravel" : i.yearly ? " · yearly" : "")).font(.system(size: 11, design: .rounded)).foregroundStyle(pal.inkSoft).lineLimit(1)
                }
                Spacer(minLength: 4)
                Text(days.map(daysText) ?? "Passed").font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(days == nil ? pal.inkSoft : pal.ink).contentTransition(.numericText())
            }
            .padding(14)
            .bunnyGlass(pal, radius: 16)
            .opacity(days == nil ? 0.6 : 1)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(scale: 0.98))
        .accessibilityLabel("\(i.title), \(days.map(daysText) ?? "passed"). \(CountModel.isLive(i) ? "Open" : "Edit")")
    }

    /// Birthdays from Contacts: read-only, kept up to date, never copied into your own list.
    private var contactsRow: some View {
        BunnyToggle(isOn: Binding(get: { m.contactsOn }, set: { m.setContacts($0) }), title: "Birthdays from Contacts",
                    subtitle: m.contactsDenied ? "Allow Contacts for Bunnsuite in System Settings > Privacy & Security." : "Shows everyone with a birthday. Kept up to date, stays on this Mac.")
            .padding(14).bunnyGlass(pal, radius: 16)
    }
}

/// Add or edit one countdown. New ones get one-tap holidays and a birthday shortcut.
private struct CountEditor: View {
    @State var item: CountItem
    var isNew: Bool
    var close: () -> Void
    @State private var date = Date()

    var body: some View {
        VStack(spacing: 16) {
            Text(isNew ? "New countdown" : "Edit countdown").font(.serif(20, .semibold))
            if isNew {
                FlowLayout(spacing: 6) {
                    Button("🎂 Birthday") { item.emoji = "🎂"; item.yearly = true; if item.title.isEmpty { item.title = "Birthday" } }
                    ForEach(CountFeed.holidays, id: \.title) { h in
                        Button(h.emoji) { let x = CountModel.holiday(h); item.title = x.title; item.emoji = x.emoji; item.yearly = true; item.rule = x.rule; date = x.date() ?? date }
                            .help(h.title)
                    }
                }
                .buttonStyle(BunnyButtonStyle())
                CalendarPicks { t, d in item.title = t; item.emoji = "📅"; item.yearly = false; item.rule = nil; date = d }
            }
            HStack(spacing: 8) {
                BunnyField(placeholder: "🎉", text: $item.emoji, centered: true).frame(width: 56)
                BunnyField(placeholder: "What are you counting down to?", text: $item.title, autofocus: true)
            }
            BunnyDatePicker(selection: $date)
            BunnyToggle(isOn: $item.yearly, title: "Every year", subtitle: "For birthdays and anniversaries.")
            HStack {
                if !isNew {
                    Button("Delete") { CountModel.shared.remove(item.id); close() }.buttonStyle(BunnyButtonStyle(destructive: true))
                }
                Spacer()
                Button("Cancel") { close() }.buttonStyle(BunnyButtonStyle()).keyboardShortcut(.cancelAction)
                Button("Save") {
                    item.day = CountItem.dayString(date)
                    // a moving holiday stays one only while the date is still the one its rule gives
                    if let r = item.rule, item.next().map({ CountItem.dayString($0) }) != item.day, CountFeed.ruleDate(r, year: Calendar.current.component(.year, from: date)).map({ CountItem.dayString($0) }) != item.day { item.rule = nil }
                    item.title = item.title.trimmingCharacters(in: .whitespaces)
                    if item.emoji.isEmpty { item.emoji = "🎉" }
                    CountModel.shared.save(item); close()
                }
                .buttonStyle(BunnyButtonStyle(prominent: true)).keyboardShortcut(.defaultAction)
                .disabled(item.title.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(24).frame(width: 400)
        .background(LinearGradient(colors: [pal.top, pal.bottom], startPoint: .top, endPoint: .bottom))
                .foregroundStyle(pal.ink).environment(\.bunnyInk, pal.ink).environment(\.colorScheme, pal.isLight ? .light : .dark)
        .onAppear { date = item.date() ?? Date() }
    }
}

/// "From your calendar": the next year of events as a menu; picking one fills the form. Asks for calendar access only when tapped.
private struct CalendarPicks: View {
    var pick: (String, Date) -> Void
    @State private var events: [(title: String, start: Date)] = []
    @State private var status = EKEventStore.authorizationStatus(for: .event)
    private let store = EKEventStore()

    var body: some View {
        Group {
            if status == .fullAccess {
                Menu {
                    ForEach(Array(events.enumerated()), id: \.offset) { _, e in
                        Button("\(e.title) · \(e.start.formatted(.dateTime.day().month(.abbreviated)))") { pick(e.title, e.start) }
                    }
                } label: { Label(events.isEmpty ? "No events in the next year" : "From your calendar", systemImage: "calendar") }
                    .menuStyle(.button).buttonStyle(BunnyButtonStyle()).fixedSize().disabled(events.isEmpty)
            } else if status == .notDetermined {
                Button { Task { _ = try? await store.requestFullAccessToEvents(); status = EKEventStore.authorizationStatus(for: .event); load() } } label: {
                    Label("From your calendar", systemImage: "calendar")
                }.buttonStyle(BunnyButtonStyle())
            }
        }
        .onAppear { load() }
    }

    private func load() {
        guard status == .fullAccess else { return }
        let now = Date()
        let p = store.predicateForEvents(withStart: now, end: now.addingTimeInterval(365 * 86400), calendars: nil)
        var seen = Set<String>()
        events = store.events(matching: p).sorted { $0.startDate < $1.startDate }
            .filter { seen.insert(($0.title ?? "") + "\($0.startDate.timeIntervalSince1970)").inserted && !($0.title ?? "").isEmpty }
            .prefix(40).map { ($0.title ?? "", $0.startDate) }
    }
}

/// The menu bar pop-up row, shown only in the last week.
struct CountPeekRow: View {
    var palette: Palette
    var item: CountItem
    var days: Int
    var body: some View {
        Button { NSWorkspace.shared.open(URL(string: "bunnsuite://count")!) } label: {
            HStack(spacing: 10) {
                Text(item.emoji).font(.system(size: 15))
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(days == 0 ? Palette.gold : palette.ink.opacity(0.11)))
                VStack(alignment: .leading, spacing: 1) {
                    Text("Bunncount").font(.serif(15, .medium))
                    Text("\(item.title) · \(daysText(days).lowercased())")
                        .font(.system(size: 11, weight: .medium, design: .rounded)).foregroundStyle(palette.inkSoft).lineLimit(1)
                }
                Spacer(minLength: 4)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(scale: 0.98))
        .accessibilityLabel("\(item.title), \(daysText(days)). Open Bunncount")
    }
}
