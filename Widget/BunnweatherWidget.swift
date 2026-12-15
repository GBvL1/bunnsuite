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
                switch family {
                case .systemLarge: large(feed, h)
                case .systemMedium: medium(feed, h)
                default: small(feed, h)
                }
            } else {
                VStack(spacing: 6) {
                    Image(systemName: "cloud.sun.fill").font(.title)
                    Text("Open Bunnsuite to show your weather here").font(.caption).multilineTextAlignment(.center)
                }
            }
        }
        .foregroundStyle(.white)
        .containerBackground(for: .widget) { sky(entry.hour?.isDay ?? true).overlay(alignment: .top) { warningEdge } }
    }

    /// A coloured strip along the top while an official warning is active.
    @ViewBuilder private var warningEdge: some View {
        if let w = entry.feed?.warning {
            Rectangle().fill(w >= 3 ? Color.red : w == 2 ? Color.orange : Color.yellow).frame(height: 4)
        }
    }

    /// "Rain from 14:20", only while that moment is still ahead.
    @ViewBuilder private func rainLine(_ feed: WidgetFeed) -> some View {
        if let r = feed.rainFrom, r > entry.date {
            Label("Rain from \(r.formatted(date: .omitted, time: .shortened))", systemImage: "umbrella.fill").font(.system(size: 11, weight: .semibold, design: .rounded)).lineLimit(1)
                .padding(.horizontal, 9).padding(.vertical, 3)
                .background(Capsule().fill(Color(red: 0.79, green: 0.66, blue: 0.42).opacity(0.35)))
        }
    }

    private func large(_ feed: WidgetFeed, _ h: WidgetFeed.Hour) -> some View {
        let next = Array(feed.hours.filter { $0.time >= h.time }.prefix(24))
        let temps = next.map(\.temp)
        let lo = (temps.min() ?? 0) - 1, hi = (temps.max() ?? 1) + 1
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(feed.place).font(.system(size: 15, weight: .semibold, design: .rounded)).lineLimit(1)
                    Text(feed.deg(h.temp)).font(.system(size: 42, weight: .light, design: .serif))
                    Text("\(h.label) · H:\(feed.deg(h.high)) L:\(feed.deg(h.low))").font(.system(size: 12, design: .rounded)).opacity(0.85).lineLimit(1)
                }
                Spacer(minLength: 0)
                bunny(70)
            }
            Text(feed.verdict).font(.system(size: 12, weight: .medium, design: .rounded)).lineLimit(2)
            rainLine(feed)
            // The next 24 hours as a plain line; no Charts dependency in the extension.
            GeometryReader { g in
                Path { p in
                    for (i, t) in temps.enumerated() {
                        let pt = CGPoint(x: g.size.width * CGFloat(i) / CGFloat(max(temps.count - 1, 1)), y: g.size.height * CGFloat(1 - (t - lo) / (hi - lo)))
                        i == 0 ? p.move(to: pt) : p.addLine(to: pt)
                    }
                }.stroke(.white, style: .init(lineWidth: 2, lineCap: .round, lineJoin: .round))
            }
            .frame(height: 50)
            .accessibilityHidden(true)
            HStack {
                ForEach(Array(next.enumerated().filter { $0.offset % 4 == 0 }.prefix(6)), id: \.element.time) { _, n in
                    VStack(spacing: 2) {
                        Text(n.time, format: .dateTime.hour(.twoDigits(amPM: .omitted))).font(.system(size: 10, design: .rounded)).opacity(0.8)
                        Image(systemName: n.symbol).symbolRenderingMode(.multicolor).font(.system(size: 13, design: .rounded)).frame(height: 16)
                        Text(feed.deg(n.temp)).font(.system(size: 11, weight: .medium, design: .rounded))
                    }.frame(maxWidth: .infinity)
                }
            }
            Spacer(minLength: 0)
            HStack {
                ForEach(feed.days ?? [], id: \.date) { d in
                    VStack(spacing: 2) {
                        Text(d.date, format: .dateTime.weekday(.abbreviated)).font(.system(size: 10, design: .rounded)).opacity(0.8)
                        Image(systemName: d.symbol).symbolRenderingMode(.multicolor).font(.system(size: 13, design: .rounded)).frame(height: 16)
                        Text("\(feed.deg(d.high))").font(.system(size: 11, weight: .medium, design: .rounded))
                        Text("\(feed.deg(d.low))").font(.system(size: 10, design: .rounded)).opacity(0.7)
                    }.frame(maxWidth: .infinity)
                }
            }
            stale(feed)
        }
    }

    private func small(_ feed: WidgetFeed, _ h: WidgetFeed.Hour) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(feed.place).font(.system(size: 14, weight: .semibold, design: .rounded)).lineLimit(1)
            Text(feed.deg(h.temp)).font(.system(size: 38, weight: .light, design: .serif))
            Spacer(minLength: 0)
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 2) {
                    Image(systemName: h.symbol).symbolRenderingMode(.multicolor).font(.system(size: 15, design: .rounded))
                    Text(h.label).font(.system(size: 11, weight: .medium, design: .rounded)).lineLimit(1)
                    Text("H:\(feed.deg(h.high)) L:\(feed.deg(h.low))").font(.system(size: 11, design: .rounded)).opacity(0.85)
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
                    Text(feed.place).font(.system(size: 14, weight: .semibold, design: .rounded)).lineLimit(1)
                    Text(feed.deg(h.temp)).font(.system(size: 34, weight: .light, design: .serif))
                    Text("\(h.label) · H:\(feed.deg(h.high)) L:\(feed.deg(h.low))").font(.system(size: 11, design: .rounded)).opacity(0.85).lineLimit(1)
                }
                Spacer(minLength: 0)
                bunny(56)
            }
            rainLine(feed)
            Spacer(minLength: 0)
            HStack {
                ForEach(Array(next), id: \.time) { n in
                    VStack(spacing: 3) {
                        Text(n.time, format: .dateTime.hour(.twoDigits(amPM: .omitted))).font(.system(size: 10, design: .rounded)).opacity(0.8)
                        Image(systemName: n.symbol).symbolRenderingMode(.multicolor).font(.system(size: 13, design: .rounded)).frame(height: 16)
                        Text(feed.deg(n.temp)).font(.system(size: 12, weight: .medium, design: .rounded))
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
            Text("Updated \(feed.updated.formatted(date: .omitted, time: .shortened))").font(.system(size: 9, design: .rounded)).opacity(0.7)
        }
    }

    private func sky(_ day: Bool) -> LinearGradient {
        day ? LinearGradient(colors: [Color(red: 0.36, green: 0.55, blue: 0.80), Color(red: 0.55, green: 0.70, blue: 0.88)], startPoint: .top, endPoint: .bottom)
            : LinearGradient(colors: [Color(red: 0.09, green: 0.13, blue: 0.23), Color(red: 0.20, green: 0.22, blue: 0.40)], startPoint: .top, endPoint: .bottom)
    }
}

struct BunnweatherWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "app.bunnweather.now", provider: Provider()) { WidgetView(entry: $0).widgetURL(URL(string: "bunnsuite://weather")) }
            .configurationDisplayName("Bunnweather")
            .description("The weather for your selected place, with the bunny's outfit.")
            .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

// MARK: Next event

struct EventEntry: TimelineEntry {
    var date: Date
    var feed: EventFeed?
    var events: [EventFeed.Event]   // not yet ended at `date`
}

struct EventProvider: TimelineProvider {
    func placeholder(in context: Context) -> EventEntry { EventEntry(date: .now, feed: nil, events: []) }

    func getSnapshot(in context: Context, completion: @escaping (EventEntry) -> Void) { completion(entries().first ?? placeholder(in: context)) }

    func getTimeline(in context: Context, completion: @escaping (Timeline<EventEntry>) -> Void) {
        let e = entries()
        completion(Timeline(entries: e.isEmpty ? [placeholder(in: context)] : e, policy: .never))
    }

    /// One entry now and one each time an event ends, so the widget moves on to the next one by itself.
    private func entries() -> [EventEntry] {
        guard let feed = EventFeed.load() else { return [] }
        let now = Date()
        let marks = feed.events.flatMap { [$0.start, $0.end] }.filter { $0 > now }   // flips "free until" to "now" and on to the next event
        return ([now] + Set(marks).sorted()).map { d in EventEntry(date: d, feed: feed, events: feed.events.filter { $0.end > d }) }
    }
}

struct EventWidgetView: View {
    var entry: EventEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        Group {
            if let feed = entry.feed, let first = entry.events.first {
                switch family {
                case .systemMedium: agenda(feed, limit: 3)
                case .systemLarge: agenda(feed, limit: 7)
                default: small(feed, first)
                }
            } else {
                VStack(spacing: 6) {
                    Image(systemName: "calendar").font(.title)
                    Text(entry.feed == nil ? "Open Bunnsuite to show your next event here" : "Nothing coming up. Hop about.")
                        .font(.caption).multilineTextAlignment(.center)
                }
            }
        }
        .foregroundStyle(.white)
        .containerBackground(for: .widget) {
            LinearGradient(colors: [Color(red: 0.09, green: 0.13, blue: 0.23), Color(red: 0.20, green: 0.22, blue: 0.40)], startPoint: .top, endPoint: .bottom)
        }
    }

    private func color(_ e: EventFeed.Event) -> Color {
        Color(red: Double(e.hex >> 16 & 255) / 255, green: Double(e.hex >> 8 & 255) / 255, blue: Double(e.hex & 255) / 255)
    }

    private func weather(_ feed: EventFeed, _ e: EventFeed.Event) -> some View {
        HStack(spacing: 4) {
            if let s = e.symbol, let t = e.temp {
                Image(systemName: s).symbolRenderingMode(.multicolor).font(.system(size: 13))
                Text(feed.deg(t)).font(.system(size: 12, weight: .medium))
            }
        }
    }

    private func small(_ feed: EventFeed, _ e: EventFeed.Event) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Label(e.start <= entry.date ? "Now" : "Next", systemImage: "calendar").font(.system(size: 11, weight: .medium)).opacity(0.8)
            Text(e.title).font(.system(size: 16, weight: .semibold, design: .serif)).lineLimit(3)
            Text(e.start, format: .dateTime.hour().minute()).font(.system(size: 26, weight: .light, design: .serif))
            Spacer(minLength: 0)
            HStack {
                if let l = e.location { Text(l).font(.system(size: 11)).lineLimit(1).opacity(0.85) }
                Spacer(minLength: 0)
                weather(feed, e)
            }
        }
        .overlay(alignment: .topTrailing) { Circle().fill(color(e)).frame(width: 9, height: 9) }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// Header ("Free until 15:00" when nothing is running), today's all-day events, then the next events; each row opens its day.
    private func agenda(_ feed: EventFeed, limit: Int) -> some View {
        let free = entry.events.first.flatMap { $0.start > entry.date ? $0.start : nil }
        return VStack(alignment: .leading, spacing: 7) {
            Group {
                if let free { Label("Free until \(free.formatted(date: .omitted, time: .shortened))", systemImage: "leaf") }
                else { Label("Coming up", systemImage: "calendar") }
            }
            .font(.system(size: 11, weight: .medium)).opacity(0.8)
            if let a = feed.allDay, !a.isEmpty {
                Text(a.joined(separator: " · ")).font(.system(size: 11)).lineLimit(1).opacity(0.85)
            }
            ForEach(Array(entry.events.prefix(limit)), id: \.start) { e in
                Link(destination: URL(string: "bunnsuite://planner?day=\(Int(e.start.timeIntervalSince1970))")!) {
                    HStack(spacing: 8) {
                        Capsule().fill(color(e)).frame(width: 3, height: 28)
                        VStack(alignment: .trailing, spacing: 0) {
                            Text(e.start, format: .dateTime.hour().minute()).font(.system(size: 13, weight: .medium)).monospacedDigit()
                            if !Calendar.current.isDate(e.start, inSameDayAs: entry.date) { Text(e.start, format: .dateTime.weekday(.abbreviated)).font(.system(size: 10)).opacity(0.7) }
                        }
                        .frame(width: 52, alignment: .leading)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(e.title).font(.system(size: 13, weight: .semibold, design: .serif)).lineLimit(1)
                            if let l = e.location { Text(l).font(.system(size: 10)).lineLimit(1).opacity(0.8) }
                        }
                        Spacer(minLength: 0)
                        weather(feed, e)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

struct NextEventWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "app.bunnweather.next", provider: EventProvider()) { EventWidgetView(entry: $0).widgetURL(URL(string: "bunnsuite://planner")) }
            .configurationDisplayName("Next event")
            .description("Your next calendar events, with the forecast at the place.")
            .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

@main struct BunnweatherWidgets: WidgetBundle {
    var body: some Widget { BunnweatherWidget(); NextEventWidget(); PartnerPhotoWidget(); TravelWidget(); ClockWidget(); FallWidget(); CountWidget(); SkyWidget(); BasketWidget(); if #available(macOS 26, *) { FallControl() } }
}
