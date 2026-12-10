import SwiftUI

private let pal = Palette.make(.night, .clear)
private let onTime = Color(hex: 0x8FD3A8), slight = Color(hex: 0xE8C468), late = Color(hex: 0xE87A72)

private func delayColor(_ min: Int, cancelled: Bool = false) -> Color { cancelled || min >= 5 ? late : min >= 1 ? slight : onTime }
private func hhmm(_ d: Date) -> String { clock(d, .current) }

/// Entry view for the Commute tab. Refreshes every 30 s, and only while this view is on screen and the window is visible.
struct CommuteRoot: View {
    @Environment(SuiteVisibility.self) private var visibility
    @State private var model = CommuteModel()
    @State private var tab = "stops"
    @State private var adding = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            if tab == "stops" {
                if model.stops.isEmpty { empty("No stops yet", "Save a stop to see its live departures.") }
                else { grid { ForEach(model.stops) { StopCard(stop: $0, model: model) } } }
            } else {
                if model.trips.isEmpty { empty("No trips yet", "Save a trip like Home → Work to see the next connections.") }
                else { grid { ForEach(model.trips) { SavedTripCard(trip: $0, model: model) } } }
            }
        }
        .padding(.horizontal, 24).padding(.top, 34).padding(.bottom, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(LinearGradient(colors: [pal.top, pal.bottom], startPoint: .top, endPoint: .bottom))
        .foregroundStyle(pal.ink)
        .sheet(isPresented: $adding) { AddSheet(model: model, trip: tab == "trips") }
        // Id changes with visibility: hidden window cancels the loop, showing it again restarts it.
        .task(id: visibility.visible) { if visibility.visible { await model.loop() } }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Text("Bunntravel").font(.serif(26, .semibold))
            PillPicker(options: [("stops", "Stops"), ("trips", "Trips")], selection: $tab, palette: pal).fixedSize()
            Spacer()
            if model.offline { Label("Offline, showing saved", systemImage: "wifi.slash").font(.caption).foregroundStyle(slight) }
            else if let u = model.updated { Text("updated \(hhmm(u))").font(.caption).foregroundStyle(pal.inkSoft) }
            Button { adding = true } label: { Label(tab == "stops" ? "Add stop" : "Add trip", systemImage: "plus") }
                .buttonStyle(.borderedProminent).tint(Palette.burgundy)
        }
    }

    private func grid<C: View>(@ViewBuilder _ c: () -> C) -> some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 330), spacing: 14, alignment: .top)], spacing: 14) { c() }
        }
    }

    private func empty(_ title: String, _ sub: String) -> some View {
        VStack(spacing: 10) {
            BunnyView(pose: .sit, wear: [.tuxedo]).frame(width: 90, height: 108)
            Text(title).font(.serif(18, .medium))
            Text(sub).font(.callout).foregroundStyle(pal.inkSoft).multilineTextAlignment(.center)
            Button("Add \(tab == "stops" ? "a stop" : "a trip")") { adding = true }.buttonStyle(.bordered)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Cards

private struct RemoveMenu: View {
    var remove: () -> Void
    var body: some View {
        Menu { Button("Remove", role: .destructive, action: remove) } label: { Image(systemName: "ellipsis") }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().foregroundStyle(pal.inkSoft)
    }
}

private struct StopCard: View {
    var stop: CommuteStop
    var model: CommuteModel

    var body: some View {
        let deps = model.upcoming(stop).prefix(6)
        Card(title: stop.name, symbol: (deps.first?.mode ?? .bus).symbol, palette: pal) {
            if deps.isEmpty {
                Text(model.boards[stop.id] == nil ? "Loading…" : "No departures soon").font(.callout).foregroundStyle(pal.inkSoft)
            }
            ForEach(Array(deps)) { DepartureRow(dep: $0) }
        }
        .overlay(alignment: .topTrailing) { RemoveMenu { model.remove(stop) }.padding(14) }
    }
}

private struct LineBadge: View {
    var mode: CommuteMode
    var line: String?
    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: mode.symbol).font(.system(size: 10))
            if let line, !line.isEmpty { Text(line).font(.system(size: 12, weight: .semibold, design: .rounded)) }
        }
        .padding(.horizontal, 6).padding(.vertical, 3)
        .background(pal.cream.opacity(0.16), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
    }
}

private struct DepartureRow: View {
    var dep: Departure
    var body: some View {
        let mins = Int((dep.best.timeIntervalSinceNow / 60).rounded(.down))
        HStack(spacing: 8) {
            LineBadge(mode: dep.mode, line: dep.line).frame(minWidth: 52, alignment: .leading)
            Text(dep.to).lineLimit(1).strikethrough(dep.cancelled)
            Spacer(minLength: 6)
            if let p = dep.platform { Text(p).font(.caption2).foregroundStyle(pal.inkSoft).padding(.horizontal, 4)
                .overlay(RoundedRectangle(cornerRadius: 3).stroke(pal.inkSoft.opacity(0.5), lineWidth: 0.5)) }
            VStack(alignment: .trailing, spacing: 0) {
                Text(dep.cancelled ? "Cancelled" : mins < 1 ? "Now" : mins < 60 ? "\(mins) min" : hhmm(dep.best))
                    .font(.system(size: 13, weight: .semibold).monospacedDigit())
                    .foregroundStyle(delayColor(dep.delayMin, cancelled: dep.cancelled))
                if dep.delayMin != 0 && !dep.cancelled {
                    Text("\(hhmm(dep.scheduled)) \(dep.delayMin > 0 ? "+" : "")\(dep.delayMin)")
                        .font(.system(size: 10).monospacedDigit()).foregroundStyle(pal.inkSoft)
                }
            }
        }
        .font(.callout)
    }
}

private struct SavedTripCard: View {
    var trip: SavedTrip
    var model: CommuteModel

    var body: some View {
        let results = model.upcoming(trip).prefix(4)
        Card(title: trip.title, symbol: "arrow.triangle.turn.up.right.diamond", palette: pal) {
            if results.isEmpty {
                Text(model.tripResults[trip.id.uuidString] == nil ? "Loading…" : "No connections found").font(.callout).foregroundStyle(pal.inkSoft)
            }
            ForEach(Array(results)) { t in
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 4) {
                            Text(hhmm(t.bestStart)).foregroundStyle(delayColor(t.delayMin))
                            Text("→ \(hhmm(t.bestEnd))")
                        }.font(.system(size: 14, weight: .semibold).monospacedDigit())
                        Text("\(Int((t.bestEnd.timeIntervalSince(t.bestStart) / 60).rounded())) min"
                             + (t.delayMin != 0 ? " · was \(hhmm(t.start))" : "")).font(.caption).foregroundStyle(pal.inkSoft)
                    }
                    Spacer(minLength: 6)
                    HStack(spacing: 3) {
                        // Walking legs add noise; show only the rides.
                        ForEach(Array(t.legs.filter { $0.mode != .walk }.prefix(4).enumerated()), id: \.offset) { LineBadge(mode: $0.element.mode, line: $0.element.line) }
                    }
                }
            }
        }
        .overlay(alignment: .topTrailing) { RemoveMenu { model.remove(trip) }.padding(14) }
    }
}

// MARK: - Adding

private struct StopPicker: View {
    var label: String
    @Binding var pick: CommuteStop?
    @State private var query = ""
    @State private var results: [CommuteStop] = []
    @State private var searching = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.serif(13.5, .medium)).foregroundStyle(pal.inkSoft)
            if let s = pick {
                HStack {
                    Image(systemName: "mappin.circle.fill")
                    Text(s.name).font(.callout.weight(.medium))
                    if let d = s.detail { Text(d).font(.caption).foregroundStyle(pal.inkSoft) }
                    Spacer()
                    Button { pick = nil } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.plain).foregroundStyle(pal.inkSoft)
                }.padding(8).background(pal.glass, in: RoundedRectangle(cornerRadius: 8))
            } else {
                TextField("Search a stop or station", text: $query).textFieldStyle(.roundedBorder)
                if searching { ProgressView().controlSize(.small) }
                ForEach(results.prefix(8)) { s in
                    Button { pick = s } label: {
                        HStack {
                            Text(s.name)
                            if let d = s.detail { Text(d).font(.caption).foregroundStyle(pal.inkSoft) }
                            Spacer()
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
            }
        }
        // Debounced: a search is one request per provider, so wait until typing pauses.
        .task(id: query) {
            guard query.count >= 2 else { results = []; return }
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            searching = true
            let r = await Transit.search(query)
            if !Task.isCancelled { results = r; searching = false }
        }
    }
}

private struct AddSheet: View {
    var model: CommuteModel
    var trip: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var stop: CommuteStop?
    @State private var from: CommuteStop?
    @State private var to: CommuteStop?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(trip ? "Add a trip" : "Add a stop").font(.serif(20, .semibold))
            if trip {
                StopPicker(label: "From", pick: $from)
                StopPicker(label: "To", pick: $to)
            } else {
                StopPicker(label: "Stop", pick: $stop)
            }
            Spacer(minLength: 0)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                Button("Save") {
                    if trip, let from, let to { model.add(from: from, to: to) } else if let stop { model.add(stop) }
                    dismiss()
                }
                .buttonStyle(.borderedProminent).tint(Palette.burgundy)
                .disabled(trip ? (from == nil || to == nil) : stop == nil)
            }
        }
        .padding(22).frame(width: 420, height: trip ? 460 : 360)
        .background(LinearGradient(colors: [pal.top, pal.bottom], startPoint: .top, endPoint: .bottom))
        .foregroundStyle(pal.ink)
        .environment(\.colorScheme, .dark)
    }
}
