import WidgetKit
import SwiftUI

/// Bunnsky on the desktop: the moon (computed from the entry date, so it stays right while Bunnsuite is closed) and tonight's sky.
/// Redraws just after midnight.
struct SkyEntry: TimelineEntry { let date: Date; let feed: SkyFeed? }

struct SkyProvider: TimelineProvider {
    private static var sample: SkyFeed {
        SkyFeed(updated: .now, place: "Stockholm", verdict: "Clear and dark: look up tonight", good: true,
                sunset: Calendar.current.date(bySettingHour: 15, minute: 45, second: 0, of: .now),
                goldenStart: Calendar.current.date(bySettingHour: 14, minute: 45, second: 0, of: .now),
                shower: "Geminids peak in 3 days")
    }
    func placeholder(in context: Context) -> SkyEntry { SkyEntry(date: .now, feed: Self.sample) }
    func getSnapshot(in context: Context, completion: @escaping (SkyEntry) -> Void) { completion(SkyEntry(date: .now, feed: SkyFeed.load() ?? Self.sample)) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<SkyEntry>) -> Void) {
        let midnight = Calendar.current.startOfDay(for: .now).addingTimeInterval(86400 + 300)
        completion(Timeline(entries: [SkyEntry(date: .now, feed: SkyFeed.load())], policy: .after(midnight)))
    }
}

struct SkyWidgetView: View {
    var entry: SkyEntry
    @Environment(\.widgetFamily) private var family
    private var phase: Double { SkyMoon.phase(entry.date) }
    private var fresh: SkyFeed? { entry.feed.flatMap { entry.date.timeIntervalSince($0.updated) < 2 * 86400 ? $0 : nil } }

    private var moon: some View {
        Image(systemName: SkyMoon.symbol(phase)).font(.system(size: 44))
            .symbolRenderingMode(.hierarchical).shadow(color: .white.opacity(0.35), radius: 10)
    }
    private func moonName(_ align: HorizontalAlignment) -> some View {
        VStack(alignment: align, spacing: 1) {
            Text(SkyMoon.name(phase)).font(.system(size: 12, weight: .semibold, design: .rounded))
            Text("\(Int((SkyMoon.illumination(phase) * 100).rounded()))% lit").font(.system(size: 11, design: .rounded)).foregroundStyle(.white.opacity(0.7))
        }
    }

    var body: some View {
        Group {
            if entry.feed == nil {
                VStack(spacing: 6) {
                    Image(systemName: "moon.stars.fill").font(.title)
                    Text("Get Bunnsky in the Bunnsuite store").font(.system(size: 12, design: .rounded)).multilineTextAlignment(.center)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if family == .systemSmall {
                VStack(alignment: .leading, spacing: 4) {
                    moon
                    moonName(.leading)
                    Spacer(minLength: 0)
                    if let f = fresh {
                        Text(f.verdict).font(.system(size: 11, design: .rounded)).foregroundStyle(.white.opacity(0.85)).lineLimit(2)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            } else {
                HStack(spacing: 16) {
                    VStack(spacing: 6) { moon; moonName(.center) }.frame(maxHeight: .infinity)
                    if let f = fresh {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(f.verdict).font(.system(size: 15, design: .serif)).lineLimit(2)
                            if let s = f.sunset { (Text("Sunset ") + Text(s, style: .time)).font(.system(size: 12, design: .rounded)) }
                            if let g = f.goldenStart { (Text("Golden hour from ") + Text(g, style: .time)).font(.system(size: 12, design: .rounded)) }
                            if let sh = f.shower { Text(sh).font(.system(size: 12, design: .rounded)).foregroundStyle(.white.opacity(0.75)).lineLimit(1) }
                            Spacer(minLength: 0)
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    } else { Spacer(minLength: 0) }
                }
            }
        }
        .foregroundStyle(.white)
        .containerBackground(for: .widget) {
            LinearGradient(colors: [Color(red: 0.08, green: 0.11, blue: 0.25), Color(red: 0.18, green: 0.14, blue: 0.34)], startPoint: .top, endPoint: .bottom)
        }
    }
}

struct SkyWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "app.bunnsuite.sky", provider: SkyProvider()) { SkyWidgetView(entry: $0).widgetURL(URL(string: "bunnsuite://sky")) }
            .configurationDisplayName("Bunnsky")
            .description("The moon and tonight's sky.")
            .supportedFamilies([.systemSmall, .systemMedium])
    }
}
