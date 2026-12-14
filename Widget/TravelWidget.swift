import SwiftUI
import WidgetKit

struct TravelEntry: TimelineEntry {
    let date: Date
    let feed: TravelFeed?
    /// Rows still ahead at `date`, per section.
    var sections: [TravelFeed.Section] {
        (feed?.sections ?? []).map { s in var s = s; s.rows = s.rows.filter { $0.when > date.addingTimeInterval(-60) }; return s }
    }
}

struct TravelProvider: TimelineProvider {
    private static let sample = TravelFeed(updated: .now, walkMin: 5, sections: [
        .init(title: "Home → Work", symbol: "tram.fill", rows: [
            .init(badge: "4", symbol: "bus.fill", title: "Central", when: .now.addingTimeInterval(420), end: nil, delay: 0, cancelled: false, platform: nil),
            .init(badge: "4", symbol: "bus.fill", title: "Central", when: .now.addingTimeInterval(1020), end: nil, delay: 2, cancelled: false, platform: nil)])])

    func placeholder(in context: Context) -> TravelEntry { TravelEntry(date: .now, feed: Self.sample) }
    func getSnapshot(in context: Context, completion: @escaping (TravelEntry) -> Void) { completion(TravelEntry(date: .now, feed: TravelFeed.load() ?? Self.sample)) }

    /// One entry a minute for half an hour, so countdowns, "Leave now" and the bunny's pose change without the app.
    /// The app reloads us when it has fresh data.
    func getTimeline(in context: Context, completion: @escaping (Timeline<TravelEntry>) -> Void) {
        let feed = TravelFeed.load(), now = Date()
        let start = Calendar.current.date(bySetting: .second, value: 0, of: now) ?? now
        completion(Timeline(entries: (0..<30).map { TravelEntry(date: start.addingTimeInterval(Double($0) * 60), feed: feed) },
                            policy: .after(start.addingTimeInterval(1800))))
    }
}

/// Same look as the app's "Up next": serif countdown, rounded capsules, a gold Leave-now pill, the tuxedo bunny.
struct TravelView: View {
    var entry: TravelEntry
    @Environment(\.widgetFamily) private var family
    private let onTime = Color(red: 0.56, green: 0.83, blue: 0.66), slight = Color(red: 0.91, green: 0.77, blue: 0.41), late = Color(red: 0.91, green: 0.48, blue: 0.45)
    private let gold = Color(red: 0.788, green: 0.663, blue: 0.420), navy = Color(red: 0.09, green: 0.13, blue: 0.227)

    private func tint(_ delay: Int, cancelled: Bool = false) -> Color { cancelled || delay >= 5 ? late : delay >= 1 ? slight : onTime }
    /// A minutes-and-seconds countdown the widget runs by itself in the last hour, the plain text otherwise.
    @ViewBuilder private func count(_ when: Date) -> some View {
        let left = when.timeIntervalSince(entry.date)
        if left >= 60 && left < 3600 {
            Text(timerInterval: entry.date...when, countsDown: true).multilineTextAlignment(.trailing).frame(maxWidth: 56, alignment: .trailing)
        } else {
            Text(TravelFeed.countdown(when, now: entry.date))
        }
    }
    private func time(_ d: Date) -> String { d.formatted(date: .omitted, time: .shortened) }

    var body: some View {
        let sections = entry.sections
        Group {
            if entry.feed == nil || sections.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "tram.fill").font(.title)
                    Text("Save a stop or trip in Bunntravel to see it here").font(.system(size: 12, design: .rounded)).multilineTextAlignment(.center)
                }
            } else {
                let m = TravelFeed.Moment(section: sections[0], now: entry.date, walkMin: entry.feed?.walkMin ?? 5)
                switch family {
                case .systemSmall: small(sections[0], m)
                case .systemMedium: medium(sections[0], m)
                default: large(sections, m)
                }
            }
        }
        .foregroundStyle(.white)
        .containerBackground(for: .widget) {
            LinearGradient(colors: [Color(red: 0.09, green: 0.13, blue: 0.23), Color(red: 0.20, green: 0.22, blue: 0.40)], startPoint: .top, endPoint: .bottom)
        }
    }

    // MARK: Pieces

    private func capsule(_ r: TravelFeed.Row) -> some View {
        HStack(spacing: 3) {
            Image(systemName: r.symbol).font(.system(size: 9, weight: .semibold))
            if !r.badge.isEmpty { Text(r.badge).font(.system(size: 11, weight: .semibold, design: .rounded)).lineLimit(1) }
        }
        .padding(.horizontal, 7).padding(.vertical, 3).background(Capsule().fill(.white.opacity(0.14)))
    }

    private func bunny(_ m: TravelFeed.Moment, height: CGFloat) -> some View {
        Group {
            if let img = NSImage(contentsOf: TravelFeed.bunnyURL(m.bunnyName)) {
                Image(nsImage: img).resizable().scaledToFit()
            } else {
                Image(systemName: "hare.fill").resizable().scaledToFit().foregroundStyle(.white.opacity(0.5)).padding(6)
            }
        }
        .frame(height: height)
    }

    private func leavePill(_ walk: Int) -> some View {
        Label("Leave now", systemImage: "figure.walk").font(.system(size: 11, weight: .semibold, design: .rounded))
            .foregroundStyle(navy).padding(.horizontal, 9).padding(.vertical, 3).background(Capsule().fill(gold))
    }

    /// Countdown, ride and the leave hint: the same block in every size.
    private func hero(_ s: TravelFeed.Section, _ m: TravelFeed.Moment, big: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(s.title, systemImage: s.symbol).font(.system(size: 11, weight: .medium, design: .serif)).lineLimit(1).opacity(0.85)
            Text(m.text).font(.system(size: m.row == nil ? 18 : big, weight: .light, design: .serif))
                .foregroundStyle(m.row.map { tint($0.delay) } ?? .white.opacity(0.7)).minimumScaleFactor(0.6).lineLimit(1)
            if let r = m.row {
                HStack(spacing: 5) {
                    capsule(r)
                    Text(r.end.map { "→ \(time($0))" } ?? r.title).font(.system(size: 12, design: .rounded)).lineLimit(1)
                    if r.delay > 0 { Text("+\(r.delay)").font(.system(size: 10, weight: .semibold, design: .rounded).monospacedDigit()).foregroundStyle(tint(r.delay)) }
                }
                if m.go { leavePill(entry.feed?.walkMin ?? 0) }
                else if let li = m.leaveIn, li > 0, li < 60, (entry.feed?.walkMin ?? 0) > 0 {
                    Text("Leave in \(li) min").font(.system(size: 11, weight: .medium, design: .rounded)).opacity(0.75)
                }
            }
            if let c = m.cancelled {
                Label("\(c.badge) cancelled", systemImage: "xmark.circle.fill").font(.system(size: 11, weight: .medium, design: .rounded)).foregroundStyle(late)
            }
        }
    }

    private func laterRows(_ m: TravelFeed.Moment, max: Int) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            ForEach(Array(m.later.prefix(max).enumerated()), id: \.offset) { _, r in
                HStack(spacing: 6) {
                    capsule(r)
                    Text(r.end.map { "→ \(time($0))" } ?? r.title).font(.system(size: 11, design: .rounded)).lineLimit(1).opacity(0.85)
                    Spacer(minLength: 2)
                    count(r.when).font(.system(size: 12, weight: .semibold, design: .rounded).monospacedDigit()).foregroundStyle(tint(r.delay))
                }
            }
        }
    }

    // MARK: Sizes

    private func small(_ s: TravelFeed.Section, _ m: TravelFeed.Moment) -> some View {
        hero(s, m, big: 34)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .overlay(alignment: .bottomTrailing) { bunny(m, height: 40) }
    }

    private func medium(_ s: TravelFeed.Section, _ m: TravelFeed.Moment) -> some View {
        HStack(alignment: .top, spacing: 14) {
            hero(s, m, big: 40).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            VStack(alignment: .trailing, spacing: 6) {
                bunny(m, height: 46)
                Spacer(minLength: 0)
                if !m.later.isEmpty { laterRows(m, max: 2) }
            }
            .frame(width: 150).frame(maxHeight: .infinity, alignment: .top)
        }
    }

    private func large(_ sections: [TravelFeed.Section], _ m: TravelFeed.Moment) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                hero(sections[0], m, big: 44)
                Spacer(minLength: 8)
                bunny(m, height: 60)
            }
            if !m.later.isEmpty { laterRows(m, max: 2) }
            if sections.count > 1 {
                Rectangle().fill(.white.opacity(0.14)).frame(height: 0.5)
                Label(sections[1].title, systemImage: sections[1].symbol).font(.system(size: 11, weight: .medium, design: .serif)).lineLimit(1).opacity(0.85)
                if sections[1].rows.isEmpty { Text("Nothing soon").font(.system(size: 12, design: .rounded)).opacity(0.7) }
                ForEach(Array(sections[1].rows.prefix(3).enumerated()), id: \.offset) { _, r in
                    HStack(spacing: 8) {
                        capsule(r)
                        Text(r.end.map { "\(time(r.when)) → \(time($0))" } ?? r.title).font(.system(size: 12, weight: .medium, design: .rounded)).lineLimit(1).strikethrough(r.cancelled)
                        Spacer(minLength: 4)
                        Group { if r.cancelled { Text("Cancelled") } else { count(r.when) } }
                            .font(.system(size: 13, weight: .semibold, design: .rounded).monospacedDigit()).foregroundStyle(tint(r.delay, cancelled: r.cancelled))
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

struct TravelWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "app.bunnsuite.travel", provider: TravelProvider()) { TravelView(entry: $0).widgetURL(URL(string: "bunnsuite://commute")) }
            .configurationDisplayName("Bunntravel")
            .description("Your pinned stop or trip: a live countdown, when to leave, and the bunny.")
            .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}
