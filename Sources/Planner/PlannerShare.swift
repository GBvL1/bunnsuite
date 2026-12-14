import SwiftUI
import WidgetKit
import BunnSDK

/// An event drawn as a bunny card, sent to the Bunnshare partner as the photo with the details in the note.
struct EventCard: View {
    var event: PlannerEvent
    var weather: EventWeather?
    private let stars: [(CGFloat, CGFloat, CGFloat)] = [(0.08, 0.12, 5), (0.30, 0.82, 4), (0.55, 0.10, 3), (0.88, 0.20, 6), (0.93, 0.78, 4), (0.70, 0.90, 3), (0.62, 0.06, 3)]

    private func capsule(_ symbol: String, _ text: String) -> some View {
        Label(text, systemImage: symbol).font(.system(size: 22, weight: .semibold, design: .rounded)).lineLimit(1)
            .padding(.horizontal, 18).padding(.vertical, 9).background(Capsule().fill(Color.white.opacity(0.11)))
    }

    var body: some View {
        let p = Palette.make(.night, .clear)
        ZStack {
            LinearGradient(colors: [p.top, p.bottom], startPoint: .top, endPoint: .bottom)
            GeometryReader { g in
                ForEach(Array(stars.enumerated()), id: \.offset) { _, s in
                    Image(systemName: "sparkle").font(.system(size: s.2 * 3)).foregroundStyle(Palette.gold.opacity(0.5)).position(x: g.size.width * s.0, y: g.size.height * s.1)
                }
            }
            HStack(spacing: 36) {
                BunnyView(pose: .sit, wear: weather.map { Planner.wear(symbol: $0.symbol, temp: $0.temp) } ?? [.none]).frame(width: 190, height: 228)
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 8) {
                        BunnyView().frame(width: 22, height: 27)
                        Text("Bunnplanner").font(.serif(22, .medium)).foregroundStyle(Palette.gold)
                    }
                    Text(event.title).font(.serif(52, .semibold)).lineLimit(2).minimumScaleFactor(0.6)
                    FlowLayout(spacing: 10) {
                        capsule("calendar", event.start.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                        if !event.allDay { capsule("clock", "\(event.start.formatted(date: .omitted, time: .shortened)) – \(event.end.formatted(date: .omitted, time: .shortened))") }
                        if let l = Planner.shortLocation(event.location) { capsule("mappin.and.ellipse", l) }
                        if let w = weather {
                            HStack(spacing: 8) { Image(systemName: w.symbol).symbolRenderingMode(.multicolor); Text(deg(w.temp)) }
                                .font(.system(size: 22, weight: .semibold, design: .rounded))
                                .padding(.horizontal, 18).padding(.vertical, 9).background(Capsule().fill(Color.white.opacity(0.11)))
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 48)
        }
        .frame(width: 900, height: 420)
        .foregroundStyle(p.ink)
        .environment(\.colorScheme, .dark)
    }
}

enum PlannerShare {
    /// The card as a JPEG, 2x.
    @MainActor static func jpeg(_ e: PlannerEvent, weather: EventWeather?) -> Data? {
        let r = ImageRenderer(content: EventCard(event: e, weather: weather))
        r.scale = 2
        guard let cg = r.cgImage else { return nil }
        return NSBitmapImageRep(cgImage: cg).representation(using: .jpeg, properties: [.compressionFactor: 0.85])
    }

    /// Sends the card in place of my last photo. Throws when not paired or the upload fails.
    @MainActor static func send(_ e: PlannerEvent, weather: EventWeather?) async throws {
        guard Pairing.code != nil, let jpeg = jpeg(e, weather: weather) else { throw PictureSwapUploadError(message: "Not connected.") }
        let when = e.allDay ? e.start.formatted(date: .abbreviated, time: .omitted) : e.start.formatted(date: .abbreviated, time: .shortened)
        try await ShareUpload.send(SharedPhoto(jpeg: jpeg, note: "\(e.title) · \(when)", name: Pairing.myName, sent: .now).pack())
        WidgetCenter.shared.reloadAllTimelines()
    }
}

extension PlannerShare {
    /// `Bunnsuite --planner-parts out.png`: draws the Bunnshare event card and the menu bar row from the demo events,
    /// to check them without a partner or the menu bar. Run with BUNN_PLANNER_DEMO=1.
    @MainActor static func renderParts(to path: String) {
        CalendarStore.shared.startIfAuthorized()
        let p = Palette.make(.night, .clear)
        let ev = CalendarStore.shared.upcoming.first ?? PlannerEvent(id: "x", title: "Evening run", start: .now.addingTimeInterval(3600), end: .now.addingTimeInterval(7200), allDay: false, calendar: "Home", hex: 0x7BC47F, location: "Djurgarden")
        let view = VStack(alignment: .leading, spacing: 16) {
            EventCard(event: ev, weather: EventWeather(symbol: "cloud.rain.fill", temp: 9))
            PlannerPeekRow(palette: p).frame(width: 300).padding(14).background(LinearGradient(colors: [p.top, p.bottom], startPoint: .top, endPoint: .bottom))
        }
        .padding(20).background(Color.black).environment(\.colorScheme, .dark)
        let r = ImageRenderer(content: view)
        r.scale = 2
        guard let cg = r.cgImage, let png = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:]) else { print("render failed"); return }
        try? png.write(to: URL(fileURLWithPath: path))
    }
}
