import SwiftUI
import WidgetKit

struct ClockEntry: TimelineEntry {
    let date: Date
    let feed: ClockFeed?
    /// What is still counting at `date`, soonest first; paused items stay.
    var items: [ClockFeed.Item] { (feed?.items ?? []).filter { $0.endsAt.map { $0 > date } ?? true } }
    var night: Bool { ClockFeed.isNight(date, bedtime: feed?.bedtime, wake: feed?.wake ?? 7 * 60) }
}

struct ClockProvider: TimelineProvider {
    private static let sample = ClockFeed(updated: .now, items: [.init(kind: "timer", label: "Tea", endsAt: .now.addingTimeInterval(240), left: 0)],
                                          zones: [.init(id: "Europe/London", name: "London"), .init(id: "America/New_York", name: "New York"), .init(id: "Asia/Tokyo", name: "Tokyo")],
                                          bedtime: nil, wake: 420, presets: [.init(label: "5 min", seconds: 300), .init(label: "10 min", seconds: 600)])

    func placeholder(in context: Context) -> ClockEntry { ClockEntry(date: .now, feed: Self.sample) }
    func getSnapshot(in context: Context, completion: @escaping (ClockEntry) -> Void) { completion(ClockEntry(date: .now, feed: ClockFeed.load() ?? Self.sample)) }

    /// A timer counts down by itself (`Text(timerInterval:)`); an entry a minute moves the clocks, the bunny and finished items.
    func getTimeline(in context: Context, completion: @escaping (Timeline<ClockEntry>) -> Void) {
        let feed = ClockFeed.load(), now = Date()
        let start = Calendar.current.date(bySetting: .second, value: 0, of: now) ?? now
        completion(Timeline(entries: (0..<60).map { ClockEntry(date: start.addingTimeInterval(Double($0) * 60), feed: feed) },
                            policy: .after(start.addingTimeInterval(3600))))
    }
}

struct ClockView: View {
    var entry: ClockEntry
    @Environment(\.widgetFamily) private var family
    private let gold = Color(red: 0.788, green: 0.663, blue: 0.420), navy = Color(red: 0.09, green: 0.13, blue: 0.227)

    private func zoneTime(_ tz: TimeZone) -> String {
        let f = DateFormatter(); f.timeZone = tz; f.setLocalizedDateFormatFromTemplate("jm"); return f.string(from: entry.date)
    }
    private func hms(_ s: TimeInterval) -> String {
        let n = Int(s.rounded(.up)); return n >= 3600 ? String(format: "%d:%02d:%02d", n / 3600, n % 3600 / 60, n % 60) : String(format: "%02d:%02d", n / 60, n % 60)
    }
    private func symbol(_ kind: String) -> String { kind == "alarm" ? "alarm.fill" : kind == "focus" ? "brain.head.profile" : "timer" }

    private var bunny: some View {
        Group {
            if let img = NSImage(contentsOf: ClockFeed.bunnyURL(entry.night ? "sleep" : "sit")) {
                Image(nsImage: img).resizable().scaledToFit()
            } else {
                Image(systemName: "hare.fill").resizable().scaledToFit().foregroundStyle(.white.opacity(0.5)).padding(6)
            }
        }
    }

    /// The first thing counting, or the plain time.
    private var main: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let item = entry.items.first {
                Label(item.label.isEmpty ? item.kind.capitalized : item.label, systemImage: symbol(item.kind))
                    .font(.system(size: 11, weight: .medium, design: .rounded)).lineLimit(1).foregroundStyle(.white.opacity(0.75))
                if let end = item.endsAt {
                    Text(timerInterval: entry.date...end, countsDown: true).font(.system(size: 34, weight: .light, design: .serif)).monospacedDigit()
                        .minimumScaleFactor(0.6).lineLimit(1)
                    if item.kind == "alarm" { Text(end, style: .time).font(.system(size: 11, design: .rounded)).foregroundStyle(.white.opacity(0.6)) }
                } else {
                    Text(hms(item.left)).font(.system(size: 34, weight: .light, design: .serif)).monospacedDigit().foregroundStyle(.white.opacity(0.6))
                    Text("paused").font(.system(size: 11, design: .rounded)).foregroundStyle(.white.opacity(0.6))
                }
            } else {
                Text(entry.date, style: .time).font(.system(size: 34, weight: .light, design: .serif)).minimumScaleFactor(0.6).lineLimit(1)
                Text(entry.date, format: .dateTime.weekday(.wide).day().month(.abbreviated)).font(.system(size: 12, design: .rounded)).foregroundStyle(.white.opacity(0.7))
            }
        }
    }

    private func chip(_ p: ClockFeed.Preset) -> some View {
        var c = URLComponents(string: "bunnsuite://clock/timer")!
        c.queryItems = [URLQueryItem(name: "m", value: String(p.seconds / 60)), URLQueryItem(name: "label", value: p.label)]
        return Link(destination: c.url ?? URL(string: "bunnsuite://clock")!) {
            Text(p.label).font(.system(size: 11, weight: .semibold, design: .rounded)).lineLimit(1)
                .padding(.horizontal, 8).padding(.vertical, 3).background(Capsule().fill(.white.opacity(0.16)))
        }
    }

    var body: some View {
        Group {
            if family == .systemSmall {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .top) { main; Spacer(minLength: 0); bunny.frame(height: 40) }
                    Spacer(minLength: 0)
                    if entry.items.count > 1, let n = entry.items.dropFirst().first, let end = n.endsAt {
                        HStack(spacing: 4) {
                            Image(systemName: symbol(n.kind)).font(.system(size: 9))
                            Text(timerInterval: entry.date...end, countsDown: true).font(.system(size: 12, design: .rounded)).monospacedDigit()
                        }.foregroundStyle(.white.opacity(0.7))
                    }
                }
            } else {
                HStack(alignment: .top, spacing: 16) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(alignment: .top) { main; Spacer(minLength: 0); bunny.frame(height: 46) }
                        Spacer(minLength: 0)
                        if let presets = entry.feed?.presets, !presets.isEmpty { HStack(spacing: 6) { ForEach(presets, id: \.label) { chip($0) } } }
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        let zones = Array((entry.feed?.zones ?? []).prefix(4))
                        if zones.isEmpty {
                            Text("Add a time zone in Bunnclock").font(.system(size: 11, design: .rounded)).foregroundStyle(.white.opacity(0.6))
                        }
                        ForEach(zones, id: \.id) { z in
                            if let tz = TimeZone(identifier: z.id) {
                                HStack {
                                    Image(systemName: ClockFeed.isNight(entry.date, tz: tz, bedtime: nil, wake: 420) ? "moon.zzz.fill" : "sun.max.fill")
                                        .font(.system(size: 10)).foregroundStyle(.white.opacity(0.6))
                                    Text(z.name).font(.system(size: 12, design: .rounded)).lineLimit(1)
                                    Spacer(minLength: 4)
                                    Text(zoneTime(tz)).font(.system(size: 13, weight: .medium, design: .serif)).monospacedDigit()
                                }
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .containerBackground(for: .widget) {
            LinearGradient(colors: [Color(red: 0.114, green: 0.165, blue: 0.29), navy], startPoint: .top, endPoint: .bottom)
        }
    }
}

struct ClockWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "app.bunnsuite.clock", provider: ClockProvider()) { ClockView(entry: $0).widgetURL(URL(string: "bunnsuite://clock")) }
            .configurationDisplayName("Bunnclock")
            .description("A live timer, alarm or focus countdown, or the time with your world clocks and quick timers.")
            .supportedFamilies([.systemSmall, .systemMedium])
    }
}
