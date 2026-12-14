import SwiftUI

/// A bunny head as a template image, so macOS tints it for light and dark menu bars.
private let menuGlyph: NSImage = {
    let img = NSImage(size: NSSize(width: 16, height: 17), flipped: true) { _ in
        NSColor.black.setFill()
        NSBezierPath(ovalIn: NSRect(x: 3.4, y: 0, width: 3.8, height: 10)).fill()
        NSBezierPath(ovalIn: NSRect(x: 8.8, y: 0, width: 3.8, height: 10)).fill()
        NSBezierPath(ovalIn: NSRect(x: 2, y: 6.5, width: 12, height: 10)).fill()
        return true
    }
    img.isTemplate = true
    return img
}()

struct MenuLabel: View {
    @Environment(PlacesStore.self) private var store
    @AppStorage(Units.tempKey) private var tempUnit = Units.defaultTemp
    @AppStorage("clockLabelMark") private var clockMark = false

    var body: some View {
        let f = (store.here ?? store.selected).flatMap { store.weather[$0.id]?.forecast }
        HStack(spacing: 4) {
            Image(nsImage: menuGlyph)
            // The timer minutes go in the same Text: the label is flattened to a picture and plain text is what always survives.
            Text((f.map { deg($0.current.temp.mean) } ?? "–") + (ClockMark.minutes(on: clockMark).map { " · \($0 >= 60 ? "\($0 / 60)h" : "\($0)m")" } ?? ""))
            if f.flatMap({ Outfit.rainSoon($0) }) != nil {
                Image(systemName: "umbrella.fill").accessibilityLabel("Rain soon")
            }
            if CommuteMark.needsAttention { Image(systemName: "tram.fill").accessibilityLabel("Your pinned trip has a problem") }
            if ShareInbox.shared.unread { Image(systemName: "circle.fill").font(.system(size: 5)).accessibilityLabel("New photo from your partner") }
        }
        .id(tempUnit)
        .task { CalendarStore.shared.startIfAuthorized(); CommuteBackground.plan(); ClockStore.shared.launch(); await ShareInbox.shared.refresh() }   // at launch: keeps the widget feed fresh, never prompts
    }
}

struct MenuForecast: View {
    @Environment(PlacesStore.self) private var store
    @Environment(\.openWindow) private var openWindow
    @AppStorage(Units.tempKey) private var tempUnit = Units.defaultTemp
    @AppStorage("menuPlace") private var menuPlaceID = ""

    var body: some View {
        let place = store.places.first { $0.id == menuPlaceID } ?? store.here ?? store.selected
        let r = place.flatMap { store.weather[$0.id] }
        let mood = Mood.of(r), p = mood.palette
        VStack(alignment: .leading, spacing: 12) {
            if let place, let r {
                let f = r.forecast
                let outfit = Outfit.of(f, tz: r.timezone), sure = Confidence.of(f)
                HStack {
                    BunnyView(breed: .of(place.id), wear: outfit.wear, earDroop: sure?.droop ?? 0)
                        .frame(width: 44, height: 53)
                    VStack(alignment: .leading) {
                        Menu {
                            ForEach(store.places) { q in
                                Button { menuPlaceID = q.id } label: {
                                    if q.isCurrent == true { Label(q.name, systemImage: "location.fill") } else { Text(q.name) }
                                }
                            }
                            if store.here != nil {
                                Divider()
                                Button("Where I am") { menuPlaceID = "" }
                            }
                        } label: {
                            HStack(spacing: 3) {
                                Text(place.name).font(.serif(16, .semibold))
                                Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold))
                            }
                        }
                        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                        Text(f.current.condition.label).font(.caption).foregroundStyle(p.inkSoft)
                    }
                    Spacer()
                    Text(deg(f.current.temp.mean)).font(.serif(32, .light))
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(outfit.verdict).font(.callout)
                    if let sure { Text(sure.line).font(.caption).foregroundStyle(p.inkSoft) }
                }
                if let d = Outfit.rainSoon(f), !outfit.verdict.contains("Umbrella"), !outfit.verdict.contains("Snow") {
                    HStack(spacing: 5) {
                        Image(systemName: "umbrella.fill")
                        Text("Rain from \(clock(d, r.timezone))")
                    }.font(.caption)
                }
                HStack(spacing: 12) {
                    Label(deg(f.current.feelsLike?.mean ?? f.current.temp.mean), systemImage: "thermometer.medium")
                    if let w = f.current.wind { Label(windText(w.mean), systemImage: "wind") }
                    if let t = f.daily.first { Text("H \(deg(t.high.mean)) L \(deg(t.low.mean))") }
                }
                .font(.caption).foregroundStyle(p.inkSoft)
                HStack {
                    ForEach(Array(f.hourly.prefix(6).enumerated()), id: \.element.time) { i, h in
                        let d = f.daily.first { cal(r.timezone).isDate($0.date, inSameDayAs: h.time) }
                        let pop = Int((h.precipProb?.mean ?? 0).rounded())
                        VStack(spacing: 5) {
                            Text(i == 0 ? "Now" : clock(h.time, r.timezone, "HH")).font(.caption2)
                            Image(systemName: h.condition.symbol(isDay: TimeOfDay.at(h.time, sunrise: d?.sunrise, sunset: d?.sunset) != .night))
                                .symbolRenderingMode(.multicolor).frame(height: 16)
                            Text(deg(h.temp.mean)).font(.caption)
                            Text(pop >= 20 ? "\(pop)%" : " ").font(.caption2).foregroundStyle(.blue)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                VStack(spacing: 6) {
                    ForEach(Array(f.daily.dropFirst().prefix(3))) { d in
                        HStack {
                            Text(clock(d.date, r.timezone, "EEE")).frame(width: 40, alignment: .leading)
                            Image(systemName: d.condition.symbol(isDay: true)).symbolRenderingMode(.multicolor)
                            Spacer()
                            Text(deg(d.low.mean)).foregroundStyle(p.inkSoft)
                            Text(deg(d.high.mean))
                        }
                        .font(.caption).monospacedDigit()
                    }
                }
                .padding(8)
                .background(p.glass, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            } else {
                Text("No forecast yet.").foregroundStyle(p.inkSoft)
            }
            if store.here == nil {
                Text("Turn on Location for Bunnsuite to see where you are.")
                    .font(.caption).foregroundStyle(p.inkSoft)
            }
            PlannerPeekRow(palette: p)
            ClockPeekRow(palette: p)
            CommutePeekRow(palette: p)
            SharePeekRow(palette: p)
            Hairline(color: p.ink)
            HStack {
                Button("Open Bunnsuite") {
                    openWindow(id: "main")
                    NSApp.activate(ignoringOtherApps: true)
                }
                Spacer()
                if let r { Text("Updated \(clock(r.fetched, .current))").font(.caption2).foregroundStyle(p.inkSoft); Spacer() }
                Button("Quit") { NSApp.terminate(nil) }
            }
        }
        .foregroundStyle(p.ink)
        .id(tempUnit)
        .padding(14)
        .frame(width: 300)
        .background { if r != nil { Sky(mood: mood) } }
        .environment(\.colorScheme, p.isLight ? .light : .dark)
        .onAppear {
            CalendarStore.shared.refreshIfStale()
            store.followLocation(); Task { await store.refreshStale() }
            Task { await ShareInbox.shared.refresh() }
            CommutePeekRow.opened()
        }
    }

    private func cal(_ tz: TimeZone) -> Calendar { var c = Calendar.current; c.timeZone = tz; return c }
}
