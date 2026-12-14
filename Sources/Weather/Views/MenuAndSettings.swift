import SwiftUI
import BunnSDK

struct WeatherMenuLabel: View {
    @Environment(PlacesStore.self) private var store
    @AppStorage(Units.tempKey, store: Bunn.shared) private var tempUnit = Units.defaultTemp
    @AppStorage("clockLabelMark", store: Bunn.defaults(for: "clock")) private var clockMark = false   // Bunnclock's Settings switch
    @AppStorage("labelSymbol", store: WeatherData.store) private var symbolIcon = false

    var body: some View {
        let result = (store.here ?? store.selected).flatMap { store.weather[$0.id] }
        let f = result?.forecast
        HStack(spacing: 4) {
            if symbolIcon, let f, let r = result {
                Image(systemName: f.current.condition.symbol(isDay: isDaylight(f.current.time, f, r.timezone)))
            } else {
                Image(nsImage: bunnMenuGlyph)
            }
            // The timer minutes go in the same Text: the label is flattened to a picture and plain text is what always survives.
            Text((f.map { deg($0.current.temp.mean) } ?? "–") + ((clockMark ? Bunn.timers?.labelMinutes : nil).map { " · \($0 >= 60 ? "\($0 / 60)h" : "\($0)m")" } ?? ""))
            if f.flatMap({ Outfit.rainSoon($0) }) != nil {
                Image(systemName: "umbrella.fill").accessibilityLabel("Rain soon")
            }
            // The label is drawn as a template image, so colour is lost: orange and red get the filled triangle.
            if let w = result?.warnings.map(\.level).max(), w >= .yellow {
                Image(systemName: w >= .orange ? "exclamationmark.triangle.fill" : "exclamationmark.triangle").accessibilityLabel(w.label)
            }
        }
        .id(tempUnit)
    }
}

struct WeatherMenuPanel: View {
    var extras: MenuExtras
    @Environment(PlacesStore.self) private var store
    @AppStorage(Units.tempKey, store: Bunn.shared) private var tempUnit = Units.defaultTemp
    @AppStorage("menuPlace", store: WeatherData.store) private var menuPlaceID = ""
    @AppStorage("menuMore", store: WeatherData.store) private var more = false
    @AppStorage("menuFirst", store: WeatherData.store) private var first = "weather"   // the app that gets the top of the pop-up

    var body: some View {
        let place = store.places.first { $0.id == menuPlaceID } ?? store.here ?? store.selected
        let r = place.flatMap { store.weather[$0.id] }
        let mood = Mood.of(r), p = mood.palette
        let compact = first != "weather"
        VStack(alignment: .leading, spacing: 12) {
            if compact { extras.peek(first, p) }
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
                            BunnyMenuLabel(text: place.name)
                        }
                        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                        Text(f.current.condition.label).font(.caption).foregroundStyle(p.inkSoft)
                    }
                    Spacer()
                    Text(deg(f.current.temp.mean)).font(.serif(32, .light)).contentTransition(.numericText(value: f.current.temp.mean))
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
                if !compact {
                HStack(spacing: 12) {
                    Label(deg(f.current.feelsLike?.mean ?? f.current.temp.mean), systemImage: "thermometer.medium")
                    if let w = f.current.wind { Label(windText(w.mean), systemImage: "wind") }
                    if let t = f.daily.first { Text("H \(deg(t.high.mean)) L \(deg(t.low.mean))") }
                }
                .font(.caption).foregroundStyle(p.inkSoft)
                }
                if !compact {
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
                }
                if !compact {
                Button { withAnimation(.spring(duration: 0.3, bounce: 0.2)) { more.toggle() } } label: {
                    Label(more ? "Less" : "More days", systemImage: more ? "chevron.up" : "chevron.down")
                }.buttonStyle(BunnyButtonStyle())
                }
                if !compact && more {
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
                }
            } else {
                Text("No forecast yet.").foregroundStyle(p.inkSoft)
            }
            if store.here == nil {
                Text("Turn on Location for Bunnsuite to see where you are.")
                    .font(.caption).foregroundStyle(p.inkSoft)
            }
            extras.others(first, p)
            extras.footer(p, r.map { "Updated \(clock($0.fetched, .current))" })
        }
        .foregroundStyle(p.ink)
        .environment(\.bunnyInk, p.ink)
        .id(tempUnit)
        .padding(14)
        .frame(width: 300)
        .background { if r != nil { Sky(mood: mood) } }
        .environment(\.colorScheme, p.isLight ? .light : .dark)
    }

    private func cal(_ tz: TimeZone) -> Calendar { var c = Calendar.current; c.timeZone = tz; return c }
}
