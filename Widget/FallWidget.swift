import SwiftUI
import WidgetKit
import AppIntents

struct FallEntry: TimelineEntry { let date: Date; let feed: FallFeed? }

struct FallProvider: TimelineProvider {
    private static let sample = FallFeed(updated: .now, on: true, kind: "snow", label: "Snow", reason: "Winter", behind: false)
    func placeholder(in context: Context) -> FallEntry { FallEntry(date: .now, feed: Self.sample) }
    func getSnapshot(in context: Context, completion: @escaping (FallEntry) -> Void) { completion(FallEntry(date: .now, feed: FallFeed.load() ?? Self.sample)) }
    /// Static picture; the app reloads us when the choice changes.
    func getTimeline(in context: Context, completion: @escaping (Timeline<FallEntry>) -> Void) {
        completion(Timeline(entries: [FallEntry(date: .now, feed: FallFeed.load())], policy: .never))
    }
}

struct FallView: View {
    var entry: FallEntry
    @Environment(\.widgetFamily) private var family
    private let gold = Color(red: 0.788, green: 0.663, blue: 0.420), navy = Color(red: 0.09, green: 0.13, blue: 0.227)

    private func symbol(_ k: String) -> String {
        ["snow": "snowflake", "leaves": "leaf.fill", "rain": "cloud.rain.fill", "blossom": "camera.macro", "carrots": "carrot.fill", "party": "party.popper.fill", "bunnies": "hare.fill"][k] ?? "sparkles"
    }

    private var globe: some View {
        let on = entry.feed?.on ?? false
        return ZStack {
            Circle().fill(LinearGradient(colors: [.white.opacity(on ? 0.28 : 0.12), .white.opacity(0.05)], startPoint: .top, endPoint: .bottom))
            Circle().strokeBorder(.white.opacity(0.35), lineWidth: 1.5)
            if let img = NSImage(contentsOf: FallFeed.bunnyURL) {
                Image(nsImage: img).resizable().scaledToFit().padding(10).opacity(on ? 1 : 0.55)
            } else {
                Image(systemName: "hare.fill").resizable().scaledToFit().padding(18).foregroundStyle(.white.opacity(0.6))
            }
            if on, let k = entry.feed?.kind {
                Image(systemName: symbol(k)).font(.system(size: 14)).foregroundStyle(.white.opacity(0.85)).offset(x: -18, y: -20)
                Image(systemName: symbol(k)).font(.system(size: 9)).foregroundStyle(.white.opacity(0.6)).offset(x: 20, y: -8)
            }
        }
    }

    private var text: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let f = entry.feed {
                Text(f.on ? f.label : "Off").font(.system(size: 22, weight: .light, design: .serif)).lineLimit(1)
                if f.on, let r = f.reason { Text(r).font(.system(size: 11, design: .rounded)).foregroundStyle(.white.opacity(0.7)).lineLimit(2) }
                if !f.on { Text("Nothing falling").font(.system(size: 11, design: .rounded)).foregroundStyle(.white.opacity(0.7)) }
            }
        }
    }

    private var toggle: some View {
        Link(destination: URL(string: "bunnsuite://fall/toggle")!) {
            Text(entry.feed?.on == true ? "Stop" : "Let it fall").font(.system(size: 11, weight: .semibold, design: .rounded))
                .padding(.horizontal, 10).padding(.vertical, 4).background(Capsule().fill(gold)).foregroundStyle(navy)
        }
    }

    var body: some View {
        Group {
            if entry.feed == nil {
                VStack(spacing: 6) {
                    Image(systemName: "snowflake").font(.title)
                    Text("Get Bunnfall in the Bunnsuite store").font(.system(size: 12, design: .rounded)).multilineTextAlignment(.center)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if family == .systemSmall {
                VStack(spacing: 6) { globe.frame(height: 78); text; toggle }.frame(maxWidth: .infinity)
            } else {
                HStack(spacing: 16) {
                    globe.frame(width: 110, height: 110)
                    VStack(alignment: .leading, spacing: 8) { text; toggle }
                    Spacer(minLength: 0)
                }
            }
        }
        .foregroundStyle(.white)
        .containerBackground(for: .widget) {
            LinearGradient(colors: [Color(red: 0.114, green: 0.165, blue: 0.29), navy], startPoint: .top, endPoint: .bottom)
        }
    }
}

struct FallWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "app.bunnsuite.fall", provider: FallProvider()) { FallView(entry: $0).widgetURL(URL(string: "bunnsuite://fall")) }
            .configurationDisplayName("Bunnfall")
            .description("A little snow globe for what is falling on your desktop.")
            .supportedFamilies([.systemSmall, .systemMedium])
    }
}

/// Ad-hoc signing: the extension cannot write the app's settings, so the control opens the app's toggle link.
/// A button, not a toggle: a toggle flips optimistically and nothing reloads it when the app finishes.
@available(macOS 26, *)
struct FallControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "app.bunnsuite.fall.control") {
            ControlWidgetButton(action: OpenURLIntent(URL(string: "bunnsuite://fall/toggle")!)) {
                Label("Let it fall", systemImage: "snowflake")
            }
        }
        .displayName("Let it fall")
        .description("Start or stop Bunnfall.")
    }
}
