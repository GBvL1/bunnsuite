import WidgetKit
import SwiftUI

/// Bunnbasket on the desktop: what is still to get.
struct BasketEntry: TimelineEntry { let date: Date; let feed: BasketFeed? }

struct BasketProvider: TimelineProvider {
    private static let sample = BasketFeed(updated: .now, todo: ["Milk", "Eggs", "Bread"], left: 3, total: 5)
    func placeholder(in context: Context) -> BasketEntry { BasketEntry(date: .now, feed: Self.sample) }
    func getSnapshot(in context: Context, completion: @escaping (BasketEntry) -> Void) { completion(BasketEntry(date: .now, feed: BasketFeed.load() ?? Self.sample)) }
    // The app reloads this when the list changes; nothing else to refresh.
    func getTimeline(in context: Context, completion: @escaping (Timeline<BasketEntry>) -> Void) {
        completion(Timeline(entries: [BasketEntry(date: .now, feed: BasketFeed.load())], policy: .never))
    }
}

struct BasketWidgetView: View {
    var entry: BasketEntry
    @Environment(\.widgetFamily) private var family
    var body: some View {
        Group {
            if let f = entry.feed {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Image(systemName: "basket.fill")
                        Text(f.left == 0 ? "All done" : "\(f.left) to get").font(.system(size: 14, weight: .semibold, design: .serif))
                    }
                    ForEach(f.todo.prefix(family == .systemSmall ? 3 : 5), id: \.self) { t in
                        Text("· " + t).font(.system(size: 12, design: .rounded)).lineLimit(1)
                    }
                    if f.left > f.todo.count { Text("+ \(f.left - f.todo.count) more").font(.system(size: 11, design: .rounded)).opacity(0.7) }
                    Spacer(minLength: 0)
                }.frame(maxWidth: .infinity, alignment: .leading)
            } else {
                VStack(spacing: 6) {
                    Image(systemName: "basket.fill").font(.title)
                    Text("Get Bunnbasket in the Bunnsuite store").font(.system(size: 12, design: .rounded)).multilineTextAlignment(.center)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .foregroundStyle(Color(red: 0.31, green: 0.2, blue: 0.1))
        .containerBackground(for: .widget) {
            LinearGradient(colors: [Color(red: 0.99, green: 0.93, blue: 0.8), Color(red: 0.96, green: 0.84, blue: 0.64)], startPoint: .top, endPoint: .bottom)
        }
    }
}

struct BasketWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "app.bunnsuite.basket", provider: BasketProvider()) { BasketWidgetView(entry: $0).widgetURL(URL(string: "bunnsuite://basket")) }
            .configurationDisplayName("Bunnbasket")
            .description("What is still to get.")
            .supportedFamilies([.systemSmall, .systemMedium])
    }
}
