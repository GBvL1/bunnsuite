import WidgetKit
import SwiftUI

/// Bunncount on the desktop: the next countdown (small) or the next three (medium). Counts the days itself and redraws at midnight,
/// so it stays right while Bunnsuite is closed.
struct CountEntry: TimelineEntry { let date: Date; let feed: CountFeed? }

struct CountProvider: TimelineProvider {
    private static let sample = CountFeed(items: [
        .init(title: "Christmas Eve", emoji: "🎄", day: "2026-12-24", yearly: true),
        .init(title: "Mum's birthday", emoji: "🎂", day: "2026-02-03", yearly: true),
    ])
    func placeholder(in context: Context) -> CountEntry { CountEntry(date: .now, feed: Self.sample) }
    func getSnapshot(in context: Context, completion: @escaping (CountEntry) -> Void) { completion(CountEntry(date: .now, feed: CountFeed.load() ?? Self.sample)) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<CountEntry>) -> Void) {
        let midnight = Calendar.current.startOfDay(for: .now).addingTimeInterval(86400 + 60)
        completion(Timeline(entries: [CountEntry(date: .now, feed: CountFeed.load())], policy: .after(midnight)))
    }
}

struct CountWidgetView: View {
    var entry: CountEntry
    @Environment(\.widgetFamily) private var family
    private var up: [(item: CountFeed.Item, days: Int)] { CountFeed.upcoming(entry.feed?.items ?? [], now: entry.date) }

    private func days(_ d: Int) -> String { d == 0 ? "Today!" : d == 1 ? "Tomorrow" : "\(d) days" }

    var body: some View {
        Group {
            if let first = up.first {
                if family == .systemSmall {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(first.item.emoji).font(.system(size: 30))
                        Spacer(minLength: 0)
                        Text(first.days == 0 ? "Today!" : "\(first.days)").font(.system(size: first.days == 0 ? 26 : 40, weight: .light, design: .serif))
                        Text(first.days == 0 ? first.item.title : "\(first.days == 1 ? "day" : "days") to \(first.item.title)")
                            .font(.system(size: 11, design: .rounded)).foregroundStyle(.white.opacity(0.75)).lineLimit(2)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(up.prefix(3), id: \.item.id) { r in
                            HStack(spacing: 10) {
                                Text(r.item.emoji).font(.system(size: 20)).frame(width: 28)
                                Text(r.item.title).font(.system(size: 14, design: .serif)).lineLimit(1)
                                Spacer(minLength: 4)
                                Text(days(r.days)).font(.system(size: 13, weight: .semibold, design: .rounded))
                            }
                        }
                        Spacer(minLength: 0)
                    }
                }
            } else {
                VStack(spacing: 6) {
                    Image(systemName: "hourglass").font(.title)
                    Text(entry.feed == nil ? "Get Bunncount in the Bunnsuite store" : "Add a countdown in Bunncount")
                        .font(.system(size: 12, design: .rounded)).multilineTextAlignment(.center)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .foregroundStyle(.white)
        .containerBackground(for: .widget) {
            LinearGradient(colors: [Color(red: 0.62, green: 0.42, blue: 0.48), Color(red: 0.27, green: 0.2, blue: 0.36)], startPoint: .top, endPoint: .bottom)
        }
    }
}

struct CountWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "app.bunnsuite.count", provider: CountProvider()) { CountWidgetView(entry: $0).widgetURL(URL(string: "bunnsuite://count")) }
            .configurationDisplayName("Bunncount")
            .description("Days until the things you look forward to.")
            .supportedFamilies([.systemSmall, .systemMedium])
    }
}
