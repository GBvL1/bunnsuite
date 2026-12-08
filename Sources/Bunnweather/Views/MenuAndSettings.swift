import SwiftUI

struct SettingsView: View {
    @AppStorage(Units.tempKey) private var tempUnit = Units.defaultTemp
    @AppStorage(Units.windKey) private var windUnit = Units.defaultWind
    @AppStorage(Nudge.key) private var rainNudges = false

    var body: some View {
        Form {
            Picker("Temperature", selection: $tempUnit) {
                Text("Celsius (°C)").tag("c")
                Text("Fahrenheit (°F)").tag("f")
            }
            Picker("Wind speed", selection: $windUnit) {
                Text("m/s").tag("ms")
                Text("km/h").tag("kmh")
                Text("mph").tag("mph")
            }
            Toggle("Rain nudges", isOn: $rainNudges)
                .onChange(of: rainNudges) { _, on in if on { Nudge.askPermission() } }
        }
        .formStyle(.grouped)
        .frame(width: 340, height: 180)
    }
}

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

    var body: some View {
        let f = (store.here ?? store.selected).flatMap { store.weather[$0.id]?.forecast }
        HStack(spacing: 4) {
            Image(nsImage: menuGlyph)
            Text(f.map { deg($0.current.temp.mean) } ?? "–")
            if f.flatMap({ Outfit.rainSoon($0) }) != nil {
                Image(systemName: "umbrella.fill").accessibilityLabel("Rain soon")
            }
        }
        .id(tempUnit)
    }
}

struct MenuForecast: View {
    @Environment(PlacesStore.self) private var store
    @Environment(\.openWindow) private var openWindow
    @AppStorage(Units.tempKey) private var tempUnit = Units.defaultTemp

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let place = store.here ?? store.selected, let r = store.weather[place.id] {
                let f = r.forecast
                let outfit = Outfit.of(f, tz: r.timezone), sure = Confidence.of(f)
                HStack {
                    BunnyView(breed: .of(place.id), accessory: outfit.accessory, earDroop: sure?.droop ?? 0)
                        .frame(width: 44, height: 53)
                    VStack(alignment: .leading) {
                        Text(place.name).font(.serif(16, .semibold))
                        Text(f.current.condition.label).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(deg(f.current.temp.mean)).font(.serif(32, .light))
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(outfit.verdict).font(.callout)
                    if let sure { Text(sure.line).font(.caption).foregroundStyle(.secondary) }
                }
                HStack {
                    ForEach(f.hourly.prefix(6), id: \.time) { h in
                        VStack(spacing: 5) {
                            Text(clock(h.time, r.timezone, "HH")).font(.caption2)
                            Image(systemName: h.condition.symbol(isDay: true)).frame(height: 16)
                            Text(deg(h.temp.mean)).font(.caption)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
            } else {
                Text("No forecast yet.").foregroundStyle(.secondary)
            }
            if store.here == nil {
                Text("Turn on Location for Bunnweather to see where you are.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Divider()
            HStack {
                Button("Open Bunnweather") {
                    openWindow(id: "main")
                    NSApp.activate(ignoringOtherApps: true)
                }
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
            }
        }
        .id(tempUnit)
        .padding(14)
        .frame(width: 290)
        .onAppear { store.followLocation() }
    }
}
