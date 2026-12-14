import SwiftUI
import BunnSDK

/// Where each connected data source works, from probes run on 2026-12-10 (see docs/coverage-notes.md).
/// Edit here when a provider's reach changes.
struct CoverageRegion: Hashable {
    var flag: String
    var name: String
    var cities: [String] = []
}

struct CoverageSource: Identifiable {
    enum Kind: String { case forecast = "Weather sources", extra = "Extras", transit = "Transit" }
    var id: String
    var name: String
    var symbol: String
    var kind: Kind
    var toggle: SourceID?
    var blurb: String
    var worldwide = false
    var regions: [CoverageRegion] = []
    var cities: [String] = []      // plain city list (skylines)
    var caveat: String?
}

enum Coverage {
    static let world = "Everywhere on Earth"
    static let sources: [CoverageSource] = [
        .init(id: "ecmwf", name: "ECMWF", symbol: "globe.europe.africa.fill", kind: .forecast, toggle: .ecmwf, blurb: "European medium-range model, via Open-Meteo.", worldwide: true),
        .init(id: "gfs", name: "GFS · NOAA", symbol: "globe.americas.fill", kind: .forecast, toggle: .gfs, blurb: "American global model, via Open-Meteo.", worldwide: true),
        .init(id: "icon", name: "ICON · DWD", symbol: "globe.asia.australia.fill", kind: .forecast, toggle: .icon, blurb: "German global model, via Open-Meteo.", worldwide: true,
              caveat: "ICON's horizon is a little shorter than the others."),
        .init(id: "metno", name: "MET Norway", symbol: "cloud.sun.fill", kind: .forecast, toggle: .metno, blurb: "Yr's point forecast.", worldwide: true),
        .init(id: "smhi", name: "SMHI", symbol: "snowflake", kind: .forecast, toggle: .smhi, blurb: "Swedish institute's high-resolution forecast. Outside its area the app just skips it.",
              regions: [
                .init(flag: "🇸🇪", name: "Sweden", cities: ["Stockholm", "Malmö", "Kiruna"]),
                .init(flag: "🇳🇴", name: "Norway", cities: ["Oslo", "Tromsø", "Hammerfest"]),
                .init(flag: "🇫🇮", name: "Finland", cities: ["Helsinki", "Rovaniemi"]),
                .init(flag: "🇩🇰", name: "Denmark", cities: ["Copenhagen", "Aarhus"]),
                .init(flag: "🇪🇪", name: "Estonia", cities: ["Tallinn"]),
                .init(flag: "🇱🇻", name: "Latvia", cities: ["Riga"]),
                .init(flag: "🇱🇹", name: "Lithuania", cities: ["Vilnius"]),
                .init(flag: "🇵🇱", name: "Poland", cities: ["Warsaw", "Gdansk"]),
                .init(flag: "🇩🇪", name: "Germany", cities: ["Berlin", "Hamburg"]),
                .init(flag: "🇳🇱", name: "Netherlands", cities: ["Amsterdam"]),
                .init(flag: "🇬🇧", name: "United Kingdom (part)", cities: ["London", "Aberdeen"]),
                .init(flag: "🇷🇺", name: "Russia (northwest)", cities: ["St Petersburg", "Murmansk"]),
              ], caveat: "The edge is irregular: Edinburgh, Reykjavik and Paris are outside it."),
        .init(id: "radar", name: "Rain radar", symbol: "dot.radiowaves.left.and.right", kind: .extra, toggle: .radar,
              blurb: "Minute-by-minute rain from MET Norway's Nordic radar; elsewhere a model estimate where one exists.",
              regions: [
                .init(flag: "🇳🇴", name: "Norway", cities: ["Oslo", "Tromsø"]),
                .init(flag: "🇸🇪", name: "Sweden", cities: ["Stockholm", "Gothenburg", "Malmö"]),
                .init(flag: "🇫🇮", name: "Finland", cities: ["Helsinki", "Oulu"]),
                .init(flag: "🇩🇰", name: "Denmark (Copenhagen area)", cities: ["Copenhagen"]),
              ], caveat: "Aarhus, Hamburg, the Baltics and Poland fall outside the radar."),
        .init(id: "warnings", name: "Official warnings", symbol: "exclamationmark.triangle.fill", kind: .extra, toggle: .warnings,
              blurb: "Yellow-or-worse warnings from the national weather services.",
              regions: [.init(flag: "🇸🇪", name: "Sweden", cities: ["Stockholm"]), .init(flag: "🇳🇴", name: "Norway", cities: ["Oslo"])],
              caveat: "Other countries simply have none."),
        .init(id: "air", name: "Air quality", symbol: "aqi.medium", kind: .extra, toggle: .air, blurb: "Pollution and pollen model, via Open-Meteo.", worldwide: true,
              caveat: "Model-based at a coarse resolution."),
        .init(id: "marine", name: "Waves and sea", symbol: "water.waves", kind: .extra, toggle: .marine, blurb: "Wave height and sea temperature.", worldwide: true,
              caveat: "Coastal places only. Inland cities and inner fjords have no card."),
        .init(id: "skylines", name: "Bunny skylines", symbol: "building.2.fill", kind: .extra, toggle: nil,
              blurb: "Cities that get their own skyline. Everywhere else gets the generic bunny town.", cities: City.all.map(\.name)),
        .init(id: "sl", name: "SL", symbol: "tram.fill", kind: .transit, toggle: nil, blurb: "Bunntravel departures. Trips come from Transitous.",
              regions: [.init(flag: "🇸🇪", name: "Stockholm county", cities: ["Stockholm"])]),
        .init(id: "entur", name: "Entur", symbol: "train.side.front.car", kind: .transit, toggle: nil, blurb: "Bunntravel departures and trips.",
              regions: [.init(flag: "🇳🇴", name: "Norway", cities: ["Oslo", "Bergen", "Stavanger", "Kirkenes"])]),
        .init(id: "opendata", name: "transport.opendata.ch", symbol: "cablecar.fill", kind: .transit, toggle: nil, blurb: "Bunntravel departures and trips.",
              regions: [.init(flag: "🇨🇭", name: "Switzerland", cities: ["Zürich", "Bern"]),
                        .init(flag: "🔀", name: "Border towns", cities: ["Konstanz", "Lindau", "Bregenz", "Como", "Chiasso", "Strasbourg", "Mulhouse"])]),
        .init(id: "irail", name: "iRail", symbol: "train.side.front.car", kind: .transit, toggle: nil, blurb: "Bunntravel departures and trips. Keyless, run by Open Knowledge Belgium.",
              regions: [.init(flag: "🇧🇪", name: "Belgium", cities: ["Brussels", "Antwerp", "Gent", "Liège"])]),
        .init(id: "tfl", name: "TfL Open Data", symbol: "tram.fill.tunnel", kind: .transit, toggle: nil, blurb: "Bunntravel arrivals and journeys. Powered by TfL Open Data.",
              regions: [.init(flag: "🇬🇧", name: "Greater London", cities: ["London"])], caveat: "Live predictions only, so delays show as the new time."),
        .init(id: "transitous", name: "Transitous", symbol: "bus.fill", kind: .transit, toggle: nil,
              blurb: "Community timetables for much of the world. Fills the gaps the others leave.",
              regions: [
                .init(flag: "🇩🇪", name: "Germany"), .init(flag: "🇸🇪", name: "Sweden", cities: ["Göteborg", "Malmö"]), .init(flag: "🇩🇰", name: "Denmark", cities: ["København", "Aarhus"]),
                .init(flag: "🇫🇮", name: "Finland", cities: ["Helsinki", "Tampere"]), .init(flag: "🇬🇧", name: "United Kingdom", cities: ["London"]),
                .init(flag: "🇫🇷", name: "France"), .init(flag: "🇳🇱", name: "Netherlands"), .init(flag: "🇮🇹", name: "Italy"), .init(flag: "🇪🇸", name: "Spain"),
                .init(flag: "🇵🇱", name: "Poland"), .init(flag: "🇦🇹", name: "Austria"), .init(flag: "🇺🇸", name: "United States", cities: ["New York"]),
                .init(flag: "🇨🇦", name: "Canada"), .init(flag: "🇦🇺", name: "Australia"), .init(flag: "🇯🇵", name: "Japan", cities: ["Tokyo"]),
              ], caveat: "Depends on volunteer-supplied timetables, so quality varies and live delays exist only for some. Stop search can show look-alike names."),
    ]

    /// Lowercase, no accents. ø, æ and ß are letters of their own, not accents, so they are mapped by hand.
    static func fold(_ s: String) -> String {
        s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            .replacingOccurrences(of: "ø", with: "o").replacingOccurrences(of: "æ", with: "ae").replacingOccurrences(of: "ß", with: "ss")
    }

    /// Does `q` name something this source reaches? Worldwide sources match anything non-empty.
    static func matches(_ s: CoverageSource, _ q: String) -> Bool {
        let q = fold(q).trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return true }
        if s.worldwide { return true }
        if s.cities.contains(where: { fold($0).contains(q) }) { return true }
        return s.regions.contains { fold($0.name).contains(q) || $0.cities.contains { fold($0).contains(q) } }
    }

    /// Regions (or cities) of `s` that match, for highlighting.
    static func hit(_ r: CoverageRegion, _ q: String) -> Bool {
        let q = fold(q).trimmingCharacters(in: .whitespaces)
        return !q.isEmpty && (fold(r.name).contains(q) || r.cities.contains { fold($0).contains(q) })
    }
}

/// Wraps chips onto as many lines as needed.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let w = proposal.width ?? 10_000
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0, maxX: CGFloat = 0
        for s in subviews {
            let sz = s.sizeThatFits(.unspecified)
            if x + sz.width > w, x > 0 { x = 0; y += rowH + spacing; rowH = 0 }
            x += sz.width + spacing; rowH = max(rowH, sz.height); maxX = max(maxX, x - spacing)
        }
        return CGSize(width: maxX, height: y + rowH)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowH: CGFloat = 0
        for s in subviews {
            let sz = s.sizeThatFits(.unspecified)
            if x + sz.width > bounds.maxX, x > bounds.minX { x = bounds.minX; y += rowH + spacing; rowH = 0 }
            s.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(sz))
            x += sz.width + spacing; rowH = max(rowH, sz.height)
        }
    }
}

/// "Where it works": every source, where it reaches, and an on/off switch for the weather ones.
struct CoverageAtlas: View {
    var palette: Palette
    @Environment(PlacesStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var query = ""
    @State private var open: Set<String> = []
    @State private var off = SourcePrefs.disabled()

    private var spring: Animation? { reduce ? nil : .spring(duration: 0.35, bounce: 0.2) }

    var body: some View {
        Card(title: "Where it works", symbol: "map.fill", palette: palette) {
            Text("Every data source Bunnsuite talks to, and where it reaches. Switch weather sources off to leave them out of the average.")
                .font(.callout).foregroundStyle(palette.inkSoft).fixedSize(horizontal: false, vertical: true)
            search
            let shown = Coverage.sources.filter { Coverage.matches($0, query) }
            if !query.isEmpty { Text(summary(shown)).font(.callout.weight(.medium)).foregroundStyle(Palette.gold).transition(.opacity) }
            ForEach([CoverageSource.Kind.forecast, .extra, .transit], id: \.self) { kind in
                let rows = shown.filter { $0.kind == kind }
                if !rows.isEmpty {
                    Text(kind.rawValue.uppercased()).font(.system(size: 11, weight: .bold, design: .rounded)).tracking(1.2)
                        .foregroundStyle(palette.inkSoft).padding(.top, 6)
                    ForEach(rows) { row($0) }
                }
            }
        }
        .animation(spring, value: query)
        .animation(spring, value: open)
    }

    private var search: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(palette.inkSoft)
            TextField("Try Oslo, Japan or Tampere", text: $query).textFieldStyle(.plain)
            if !query.isEmpty {
                Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(palette.inkSoft) }.buttonStyle(.plain).accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 9)
        .background(Capsule().fill(Color.white.opacity(0.09)))
    }

    private func summary(_ shown: [CoverageSource]) -> String {
        let weather = shown.filter { $0.kind == .forecast }.count
        let transit = shown.filter { $0.kind == .transit }
        let t = transit.isEmpty ? "no transit source" : transit.map(\.name).joined(separator: ", ")
        return "\(query): \(weather) of 5 weather sources, \(shown.filter { $0.kind == .extra }.count) extras, \(t)."
    }

    private func isOn(_ s: CoverageSource) -> Bool { s.toggle.map { SourcePrefs.isOn($0, in: off) } ?? true }

    private func row(_ s: CoverageSource) -> some View {
        let expanded = open.contains(s.id) || !query.isEmpty
        let on = isOn(s)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Button { if open.contains(s.id) { open.remove(s.id) } else { open.insert(s.id) } } label: {
                    HStack(spacing: 10) {
                        Image(systemName: s.symbol).frame(width: 24).foregroundStyle(on ? Palette.gold : palette.inkSoft)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(s.name).font(.system(size: 14, weight: .semibold, design: .rounded))
                            Text(reach(s)).font(.caption).foregroundStyle(palette.inkSoft)
                        }
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(palette.inkSoft)
                            .rotationEffect(.degrees(expanded ? 90 : 0))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle(scale: 0.985))
                .accessibilityLabel("\(s.name), \(reach(s))")
                .accessibilityValue(expanded ? "Expanded" : "Collapsed")
                if let id = s.toggle {
                    BunnyToggle(isOn: Binding(get: { isOn(s) }, set: { flip(id, $0) }), enabled: SourcePrefs.canSwitchOff(id, off) || !isOn(s))
                        .accessibilityLabel("Use \(s.name)")
                }
            }
            if expanded {
                VStack(alignment: .leading, spacing: 8) {
                    Text(s.blurb).font(.callout).foregroundStyle(palette.inkSoft).fixedSize(horizontal: false, vertical: true)
                    if s.worldwide {
                        chip("🌍", Coverage.world, lit: !query.isEmpty)
                    } else if !s.cities.isEmpty {
                        FlowLayout { ForEach(s.cities, id: \.self) { c in chip("🏙️", c, lit: !query.isEmpty && Coverage.fold(c).contains(Coverage.fold(query))) } }
                    } else {
                        FlowLayout { ForEach(s.regions, id: \.self) { r in chip(r.flag, r.name, lit: Coverage.hit(r, query)) } }
                    }
                    if let c = s.caveat { Label(c, systemImage: "info.circle").font(.caption).foregroundStyle(palette.inkSoft).fixedSize(horizontal: false, vertical: true) }
                    if let id = s.toggle, !SourcePrefs.canSwitchOff(id, off), isOn(s) {
                        Label("Keep at least one weather source on.", systemImage: "hand.raised.fill").font(.caption).foregroundStyle(Palette.gold)
                    }
                }
                .padding(.leading, 34)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(expanded ? 0.07 : 0.04)))
        .opacity(on ? 1 : 0.6)
    }

    private func reach(_ s: CoverageSource) -> String {
        if s.worldwide { return "Worldwide" }
        if !s.cities.isEmpty { return "\(s.cities.count) cities" }
        let n = s.regions.count
        return n == 1 ? s.regions[0].name : "\(n) countries and regions"
    }

    private func chip(_ flag: String, _ text: String, lit: Bool) -> some View {
        HStack(spacing: 5) { Text(flag); Text(text).font(.system(size: 12.5, weight: .medium, design: .rounded)) }
            .padding(.horizontal, 10).padding(.vertical, 5)
            .foregroundStyle(lit ? Palette.navy : palette.ink)
            .background(Capsule().fill(lit ? Palette.gold : Color.white.opacity(0.1)))
    }

    private func flip(_ id: SourceID, _ on: Bool) {
        SourcePrefs.set(id, on: on)
        off = SourcePrefs.disabled()
        // Forecasts are rebuilt from the sources that are left.
        Task { store.weather = [:]; await store.refreshSelected() }
    }
}
