import SwiftUI
import BunnSDK

/// Two places side by side, behind one icon in the weather sidebar.
struct ComparePanel: View {
    @Environment(PlacesStore.self) private var store
    var palette: Palette
    @AppStorage("compareA", store: WeatherData.store) private var a = ""
    @AppStorage("compareB", store: WeatherData.store) private var b = ""

    var body: some View {
        let ids = store.places.map(\.id)
        let left = ids.contains(a) ? a : ids.first ?? "", right = ids.contains(b) ? b : (ids.dropFirst().first ?? ids.first ?? "")
        HStack(alignment: .top, spacing: 14) {
            column(left, pick: $a)
            Divider()
            column(right, pick: $b)
        }
        .padding(16)
        .frame(width: 620)
        .foregroundStyle(palette.ink)
        .background(LinearGradient(colors: [palette.top, palette.bottom], startPoint: .top, endPoint: .bottom))
        .task { await store.refreshStale() }
    }

    @ViewBuilder private func column(_ id: String, pick: Binding<String>) -> some View {
        VStack(spacing: 8) {
            Menu {
                ForEach(store.places) { q in Button(q.name) { pick.wrappedValue = q.id } }
            } label: { BunnyMenuLabel(text: store.places.first { $0.id == id }?.name ?? "Pick a place") }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            if let place = store.places.first(where: { $0.id == id }), let r = store.weather[id] {
                let f = r.forecast, outfit = Outfit.of(f, tz: r.timezone)
                BunnyView(breed: .of(place.id), wear: outfit.wear).frame(width: 70, height: 84)
                Text(deg(f.current.temp.mean)).font(.serif(44, .light))
                Label(f.current.condition.label, systemImage: f.current.condition.symbol(isDay: isDaylight(f.current.time, f, r.timezone))).symbolRenderingMode(.multicolor).font(.serif(14))
                Text(outfit.verdict).font(.serif(13).italic()).multilineTextAlignment(.center).frame(minHeight: 34)
                HStack {
                    ForEach(Array(f.hourly.enumerated().filter { $0.offset % 3 == 2 }.prefix(4)), id: \.element.time) { _, h in
                        VStack(spacing: 2) {
                            Text(clock(h.time, r.timezone, "HH")).font(.caption2).foregroundStyle(palette.inkSoft)
                            Image(systemName: h.condition.symbol(isDay: isDaylight(h.time, f, r.timezone))).symbolRenderingMode(.multicolor)
                            Text(deg(h.temp.mean)).font(.caption)
                        }.frame(maxWidth: .infinity)
                    }
                }
                VStack(spacing: 4) {
                    ForEach(f.daily.prefix(5)) { d in
                        HStack {
                            Text(clock(d.date, r.timezone, "EEE")).frame(width: 40, alignment: .leading)
                            Image(systemName: d.condition.symbol(isDay: true)).symbolRenderingMode(.multicolor)
                            Spacer()
                            Text(deg(d.low.mean)).foregroundStyle(palette.inkSoft)
                            Text(deg(d.high.mean))
                        }.font(.caption).monospacedDigit()
                    }
                }
            } else {
                Text("No forecast yet.").foregroundStyle(palette.inkSoft).frame(maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .contain)
    }
}
