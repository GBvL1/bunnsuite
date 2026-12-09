import WidgetKit
import SwiftUI
import AppKit

struct Entry: TimelineEntry {
    var date: Date
    var feed: WidgetFeed?
    var hour: WidgetFeed.Hour?
    var bunny: NSImage?
}

struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Entry { Entry(date: .now) }

    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) { completion(entries().first ?? Entry(date: .now)) }

    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        let e = entries()
        // After the last hour there is nothing newer to show until the app writes again (it asks for a reload).
        completion(Timeline(entries: e.isEmpty ? [Entry(date: .now)] : e, policy: .never))
    }

    /// One entry per forecast hour from now on.
    private func entries() -> [Entry] {
        guard let feed = WidgetFeed.load() else { return [] }
        let bunny = NSImage(contentsOf: WidgetFeed.bunny)
        let now = Date()
        let current = feed.hours.lastIndex { $0.time <= now } ?? 0
        return feed.hours[current...].enumerated().map { i, h in
            Entry(date: i == 0 ? now : h.time, feed: feed, hour: h, bunny: bunny)
        }
    }
}

struct WidgetView: View {
    var entry: Entry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        Group {
            if let feed = entry.feed, let h = entry.hour {
                if family == .systemMedium { medium(feed, h) } else { small(feed, h) }
            } else {
                VStack(spacing: 6) {
                    Image(systemName: "cloud.sun.fill").font(.title)
                    Text("Open Bunnweather to show your weather here").font(.caption).multilineTextAlignment(.center)
                }
            }
        }
        .foregroundStyle(.white)
        .containerBackground(for: .widget) { sky(entry.hour?.isDay ?? true) }
    }

    private func small(_ feed: WidgetFeed, _ h: WidgetFeed.Hour) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(feed.place).font(.system(size: 14, weight: .semibold)).lineLimit(1)
            Text(feed.deg(h.temp)).font(.system(size: 38, weight: .light, design: .serif))
            Spacer(minLength: 0)
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 2) {
                    Image(systemName: h.symbol).symbolRenderingMode(.multicolor).font(.system(size: 15))
                    Text(h.label).font(.system(size: 11, weight: .medium)).lineLimit(1)
                    Text("H:\(feed.deg(h.high)) L:\(feed.deg(h.low))").font(.system(size: 11)).opacity(0.85)
                }
                Spacer(minLength: 0)
                bunny(44)
            }
            stale(feed)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func medium(_ feed: WidgetFeed, _ h: WidgetFeed.Hour) -> some View {
        let next = feed.hours.filter { $0.time > h.time }.prefix(5)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(feed.place).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                    Text(feed.deg(h.temp)).font(.system(size: 34, weight: .light, design: .serif))
                    Text("\(h.label) · H:\(feed.deg(h.high)) L:\(feed.deg(h.low))").font(.system(size: 11)).opacity(0.85).lineLimit(1)
                }
                Spacer(minLength: 0)
                bunny(56)
            }
            Spacer(minLength: 0)
            HStack {
                ForEach(Array(next), id: \.time) { n in
                    VStack(spacing: 3) {
                        Text(n.time, format: .dateTime.hour(.twoDigits(amPM: .omitted))).font(.system(size: 10)).opacity(0.8)
                        Image(systemName: n.symbol).symbolRenderingMode(.multicolor).font(.system(size: 13)).frame(height: 16)
                        Text(feed.deg(n.temp)).font(.system(size: 12, weight: .medium))
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            stale(feed)
        }
    }

    @ViewBuilder private func bunny(_ size: CGFloat) -> some View {
        if let b = entry.bunny {
            Image(nsImage: b).resizable().scaledToFit().frame(width: size, height: size * 1.2).accessibilityHidden(true)
        }
    }

    /// The app has not refreshed for a while (it is probably closed): say how old the data is.
    @ViewBuilder private func stale(_ feed: WidgetFeed) -> some View {
        if entry.date.timeIntervalSince(feed.updated) > 3 * 3600 {
            Text("Updated \(feed.updated.formatted(date: .omitted, time: .shortened))").font(.system(size: 9)).opacity(0.7)
        }
    }

    private func sky(_ day: Bool) -> LinearGradient {
        day ? LinearGradient(colors: [Color(red: 0.36, green: 0.55, blue: 0.80), Color(red: 0.55, green: 0.70, blue: 0.88)], startPoint: .top, endPoint: .bottom)
            : LinearGradient(colors: [Color(red: 0.09, green: 0.13, blue: 0.23), Color(red: 0.20, green: 0.22, blue: 0.40)], startPoint: .top, endPoint: .bottom)
    }
}

struct BunnweatherWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "app.bunnweather.now", provider: Provider()) { WidgetView(entry: $0) }
            .configurationDisplayName("Bunnweather")
            .description("The weather for your selected place, with the bunny's outfit.")
            .supportedFamilies([.systemSmall, .systemMedium])
    }
}

@main struct BunnweatherWidgets: WidgetBundle {
    var body: some Widget { BunnweatherWidget() }
}
