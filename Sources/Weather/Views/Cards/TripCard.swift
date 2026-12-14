import SwiftUI
import BunnSDK

enum Trip {
    /// The forecast hour closest to `t`, if the forecast reaches it (within 3 hours, since later days can be 6-hourly).
    static func hour(in f: Forecast, near t: Date) -> AvgHour? {
        guard let h = f.allHours.min(by: { abs($0.time.timeIntervalSince(t)) < abs($1.time.timeIntervalSince(t)) }),
              abs(h.time.timeIntervalSince(t)) <= 3 * 3600 else { return nil }
        return h
    }
}

/// "What will it be like there when I arrive?" From the forecasts already fetched for your saved places.
struct TripCard: View {
    @Environment(PlacesStore.self) private var store
    var palette: Palette
    @State private var destID: String?
    @State private var when = Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: Date().addingTimeInterval(86400)) ?? Date()

    private var others: [Place] { store.places.filter { $0.id != store.selectedID } }
    private var dest: Place? { others.first { $0.id == destID } ?? others.first }

    var body: some View {
        Card(title: "Trip forecast", symbol: "airplane", palette: palette) {
            if let dest {
                content(dest)
            } else {
                Text("Save another place and pick a day to see what the weather will be like when you get there.")
                    .font(.system(size: 12.5)).foregroundStyle(palette.inkSoft)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private func content(_ dest: Place) -> some View {
        let r = store.weather[dest.id]
        let tz = r?.timezone ?? TimeZone(identifier: dest.timezone ?? "") ?? .current
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Text("Going to").font(.system(size: 12)).foregroundStyle(palette.inkSoft)
                    Menu {
                        ForEach(others) { o in Button(o.name) { destID = o.id } }
                    } label: { BunnyMenuLabel(text: dest.name) }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                }
                HStack(spacing: 8) {
                    Text("Arriving").font(.system(size: 12)).foregroundStyle(palette.inkSoft)
                    // Picked in the destination's own clock, which is how tickets and plans are written.
                    DatePicker("Arrival", selection: $when, in: Date()...Date().addingTimeInterval(9 * 86400), displayedComponents: [.date, .hourAndMinute])
                        .labelsHidden().datePickerStyle(.compact).environment(\.timeZone, tz).fixedSize()
                        .padding(.horizontal, 6).padding(.vertical, 2).background(Capsule().fill(palette.ink.opacity(0.11)))
                }
                Text("Local time in \(dest.name)").font(.system(size: 11)).foregroundStyle(palette.inkSoft)
            }
            result(r, dest, tz)
        }
        .foregroundStyle(palette.ink)
    }

    @ViewBuilder private func result(_ r: WeatherResult?, _ dest: Place, _ tz: TimeZone) -> some View {
        if let r, let h = Trip.hour(in: r.forecast, near: when) {
            HStack(spacing: 14) {
                BunnyView(breed: .of(dest.id), wear: Outfit.typical(h.condition)).frame(width: 58, height: 70)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        Image(systemName: h.condition.symbol(isDay: isDaylight(h.time, r.forecast, tz))).font(.system(size: 20))
                        Text(deg(h.temp.mean)).font(.serif(34, .light))
                    }
                    Text(h.condition.label).font(.serif(15))
                    Text(details(h)).font(.system(size: 12)).foregroundStyle(palette.inkSoft)
                }
            }
            .accessibilityElement(children: .combine)
        } else {
            Text(r == nil ? "Still loading \(dest.name)…" : "The forecast does not reach that far yet.")
                .font(.system(size: 12.5)).foregroundStyle(palette.inkSoft)
        }
    }

    private func details(_ h: AvgHour) -> String {
        var parts: [String] = []
        if let f = h.feelsLike { parts.append("feels like \(deg(f.mean))") }
        if let p = h.precipProb, p.mean >= 20 { parts.append("\(Int(p.mean.rounded()))% rain") }
        if let w = h.wind { parts.append(windText(w.mean)) }
        return parts.joined(separator: " · ")
    }
}
