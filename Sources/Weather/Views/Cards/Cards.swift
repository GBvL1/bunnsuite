import SwiftUI
import Charts
import BunnSDK

func isDaylight(_ t: Date, _ f: Forecast, _ tz: TimeZone) -> Bool {
    var cal = Calendar.current; cal.timeZone = tz
    guard let d = f.daily.first(where: { cal.isDate($0.date, inSameDayAs: t) }), let r = d.sunrise, let s = d.sunset else { return true }
    return t >= r && t < s
}

/// One measure per chart: temperature as a line, rain as bars.
struct HoursChart: View {
    enum Kind { case temperature, rain }
    var hours: [AvgHour]
    var kind: Kind
    var tz: TimeZone
    var palette: Palette
    var selected: Binding<Date?>? = nil
    var band: Ensemble? = nil

    /// The ensemble's spread around our median, so the line always sits inside the band.
    private func spread(_ h: AvgHour, _ f: Bool) -> (lo: Double, hi: Double)? {
        guard kind == .temperature, let e = band?.hours.first(where: { $0.time == h.time }) else { return nil }
        return (Units.temp(h.temp.mean - (e.mid - e.low), fahrenheit: f), Units.temp(h.temp.mean + (e.high - e.mid), fahrenheit: f))
    }

    var body: some View {
        let f = Units.fahrenheit
        let temps = hours.map { Units.temp($0.temp.mean, fahrenheit: f) }
        let bands = hours.compactMap { spread($0, f) }
        let lo = min(temps.min() ?? 0, bands.map(\.lo).min() ?? .infinity) - 2, hi = max(temps.max() ?? 1, bands.map(\.hi).max() ?? -.infinity) + 2
        let wettest = max(1, hours.compactMap { $0.precip?.mean }.max() ?? 0)
        let domain: ClosedRange<Double> = kind == .temperature ? lo...hi : 0...wettest
        Chart(hours, id: \.time) { h in
            if let s = spread(h, f) {
                AreaMark(x: .value("Time", h.time), yStart: .value("Likely low", s.lo), yEnd: .value("Likely high", s.hi), series: .value("Series", "band"))
                    .foregroundStyle(palette.accent.opacity(0.3))
                    .interpolationMethod(.catmullRom)
            }
            if kind == .temperature {
                LineMark(x: .value("Time", h.time), y: .value("Temperature", Units.temp(h.temp.mean, fahrenheit: f)))
                    .foregroundStyle(palette.accent)
                    .lineStyle(.init(lineWidth: 2.2, lineCap: .round))
                    .interpolationMethod(.catmullRom)
                AreaMark(x: .value("Time", h.time), yStart: .value("Base", lo), yEnd: .value("Temperature", Units.temp(h.temp.mean, fahrenheit: f)))
                    .foregroundStyle(LinearGradient(colors: [palette.accent.opacity(0.25), palette.accent.opacity(0)], startPoint: .top, endPoint: .bottom))
                    .interpolationMethod(.catmullRom)
            } else {
                BarMark(x: .value("Time", h.time, unit: .hour), y: .value("Precipitation (mm)", h.precip?.mean ?? 0))
                    .foregroundStyle(palette.accent.opacity(hit(h) ? 1 : (selected?.wrappedValue == nil ? 0.9 : 0.45)))
                    .clipShape(RoundedRectangle(cornerRadius: 2))
            }
            if hit(h) {
                RuleMark(x: .value("Time", h.time)).foregroundStyle(palette.ink.opacity(0.35))
                    .lineStyle(.init(lineWidth: 1, dash: [3, 3]))
                if kind == .temperature {
                    PointMark(x: .value("Time", h.time), y: .value("Temperature", Units.temp(h.temp.mean, fahrenheit: f)))
                        .foregroundStyle(palette.accent).symbolSize(60)
                }
            }
        }
        .chartXSelection(value: selected ?? .constant(nil))
        .chartYScale(domain: domain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(kind == .temperature ? "Temperature chart" : "Precipitation chart")
        .accessibilityValue(summary)
        .chartXAxis {
            AxisMarks(values: .stride(by: .hour, count: 3)) { v in
                AxisGridLine().foregroundStyle(palette.ink.opacity(0.08))
                AxisValueLabel { if let d = v.as(Date.self) { Text(clock(d, tz, "HH")).foregroundStyle(palette.inkSoft) } }
            }
        }
        .chartYAxis {
            AxisMarks { v in
                AxisGridLine().foregroundStyle(palette.ink.opacity(0.1))
                AxisValueLabel {
                    if let n = v.as(Double.self) {
                        Text(kind == .temperature ? "\(Int(n))°" : String(format: "%g mm", n)).foregroundStyle(palette.inkSoft)
                    }
                }
            }
        }
    }

    /// What VoiceOver reads for the whole chart: the range and the extreme hour.
    private var summary: String {
        guard let first = hours.first, let last = hours.last else { return "No data" }
        let span = "\(clock(first.time, tz, "HH")) to \(clock(last.time, tz, "HH"))"
        if kind == .temperature, let lo = hours.min(by: { $0.temp.mean < $1.temp.mean }), let hi = hours.max(by: { $0.temp.mean < $1.temp.mean }) {
            return "\(span). Lowest \(deg(lo.temp.mean)) at \(clock(lo.time, tz, "HH")), highest \(deg(hi.temp.mean)) at \(clock(hi.time, tz, "HH"))."
        }
        let total = hours.compactMap { $0.precip?.mean }.reduce(0, +)
        guard total >= 0.05, let wet = hours.max(by: { ($0.precip?.mean ?? 0) < ($1.precip?.mean ?? 0) }) else { return "\(span). No precipitation." }
        return String(format: "%@. %.1f mm in total, heaviest at %@.", span, total, clock(wet.time, tz, "HH"))
    }

    /// The hovered hour (the selection snaps to the nearest hour).
    private func hit(_ h: AvgHour) -> Bool {
        guard let t = selected?.wrappedValue else { return false }
        return abs(h.time.timeIntervalSince(t)) < 1800
    }
}

struct HourlyCard: View {
    var f: Forecast
    var tz: TimeZone
    var mood: Mood
    var ensemble: Ensemble? = nil
    @AppStorage("hourlyView", store: WeatherData.store) private var view = "hours"
    @State private var picked: Date?

    var body: some View {
        let p = mood.palette
        Card(title: "Next 24 hours", symbol: "clock", palette: p) {
            HStack {
                BunnyChips(options: [("hours", "Hours"), ("temp", "Temperature"), ("rain", "Precipitation")], selection: $view)
                Spacer()
                if let r = readout { Text(r).font(.system(size: 12)).foregroundStyle(p.inkSoft).lineLimit(1) }
            }
            switch view {
            case "temp": HoursChart(hours: f.hourly, kind: .temperature, tz: tz, palette: p, selected: $picked, band: ensemble)
            case "rain": HoursChart(hours: f.hourly, kind: .rain, tz: tz, palette: p, selected: $picked, band: ensemble)
            default:
                ScrollView(.horizontal) {
                    HStack(spacing: 4) {
                        column("Now", f.current, day: mood.isDay, p)
                        ForEach(f.hourly, id: \.time) { h in
                            column(clock(h.time, tz, "HH"), h, day: isDaylight(h.time, f, tz), p)
                        }
                    }
                    .padding(.bottom, 10)
                }
            }
        }
    }

    /// Right of the picker: what the hovered hour says, or how to read the chart.
    private var readout: String? {
        let n = ensemble.map { "\($0.members)" } ?? "50"
        guard view != "hours" else { return nil }
        guard let t = picked, let h = f.hourly.min(by: { abs($0.time.timeIntervalSince(t)) < abs($1.time.timeIntervalSince(t)) }) else {
            guard ensemble != nil else { return nil }
            return view == "temp" ? "Shaded: where most of \(n) runs land" : "Hover to see how many of \(n) runs show rain"
        }
        let time = clock(h.time, tz)
        let e = ensemble?.hour(near: h.time).flatMap { abs($0.time.timeIntervalSince(h.time)) < 1800 ? $0 : nil }
        if view == "temp" {
            guard let e else { return "\(time) · \(deg(h.temp.mean))" }
            return "\(time) · \(deg(h.temp.mean)), likely \(deg(h.temp.mean - (e.mid - e.low))) to \(deg(h.temp.mean + (e.high - e.mid)))"
        }
        let mm = String(format: "%.1f mm", h.precip?.mean ?? 0)
        guard let e else { return "\(time) · \(mm)" }
        let tenths = Int((e.rainShare * 10).rounded())
        return "\(time) · \(mm) · " + (tenths == 0 ? "no runs show rain" : tenths == 10 ? "all runs show rain" : "\(tenths) in 10 runs show rain")
    }

    private func column(_ title: String, _ h: AvgHour, day: Bool, _ p: Palette) -> some View {
        VStack(spacing: 9) {
            Text(title).font(.system(size: 12, weight: .semibold))
            Image(systemName: h.condition.symbol(isDay: day)).font(.system(size: 17)).frame(height: 20)
            Text(deg(h.temp.mean)).font(.serif(16, .medium)).contentTransition(.numericText(value: h.temp.mean))
        }
        .frame(width: 52)
        .foregroundStyle(p.ink)
        .accessibilityElement(children: .combine)
    }
}

struct DailyCard: View {
    var f: Forecast
    var tz: TimeZone
    var palette: Palette
    @Binding var detail: AvgDay?

    var body: some View {
        let lo = f.daily.map(\.low.mean).min() ?? 0
        let hi = f.daily.map(\.high.mean).max() ?? 1
        let span = max(hi - lo, 1)
        Card(title: "\(f.daily.count)-day forecast", symbol: "calendar", palette: palette) {
            VStack(spacing: 0) {
                ForEach(f.daily) { d in
                    Button { detail = d } label: { row(d, lo: lo, span: span) }
                        .buttonStyle(PressStyle(scale: 0.985))
                        .help("Show hours for this day")
                    if d.date != f.daily.last?.date { Hairline(color: palette.ink) }
                }
            }
        }
        .onAppear { if (ProcessInfo.processInfo.environment["BUNN_DAY"] != nil) && f.daily.count > 2 { detail = f.daily[2] } }
    }

    private func row(_ d: AvgDay, lo: Double, span: Double) -> some View {
        var cal = Calendar.current; cal.timeZone = tz
        let today = cal.isDateInToday(d.date)
        return HStack(spacing: 10) {
            Text(today ? "Today" : clock(d.date, tz, "EEE")).font(.serif(14, .medium)).frame(width: 46, alignment: .leading)
            VStack(spacing: 1) {
                Image(systemName: d.condition.symbol(isDay: true))
                if let pp = d.precipProb?.mean, pp >= 20 {
                    Text("\(Int((pp / 5).rounded() * 5))%").font(.system(size: 9.5, weight: .bold)).foregroundStyle(palette.accent)
                }
            }
            .frame(width: 32)
            Text(deg(d.low.mean)).foregroundStyle(palette.inkSoft).frame(width: 34, alignment: .trailing)
            GeometryReader { g in
                let x0 = (d.low.mean - lo) / span * g.size.width
                let x1 = (d.high.mean - lo) / span * g.size.width
                let now = min(max((f.current.temp.mean - lo) / span, 0), 1) * g.size.width
                ZStack(alignment: .leading) {
                    Capsule().fill(palette.ink.opacity(0.1)).frame(height: 4)
                    Capsule().fill(palette.accent).frame(width: max(x1 - x0, 4), height: 4).offset(x: x0)
                    if today {
                        Image(systemName: "hare.fill").font(.system(size: 12)).foregroundStyle(palette.ink).offset(x: now - 7)
                    }
                }
                .frame(height: g.size.height)
            }
            .frame(height: 14)
            Text(deg(d.high.mean)).frame(width: 34, alignment: .trailing)
        }
        .font(.system(size: 13))
        .foregroundStyle(palette.ink)
        .frame(height: 38)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(today ? "Today" : clock(d.date, tz, "EEEE")), \(d.condition.label)")
        .accessibilityValue("Low \(deg(d.low.mean)), high \(deg(d.high.mean))" + (d.precipProb.map { $0.mean >= 20 ? ", \(Int($0.mean.rounded())) percent chance of rain" : "" } ?? ""))
    }
}

/// One day, in the app's own sky and glass. Hover a chart to read any hour; ← → (or the arrows) step through days.
struct DayDetail: View {
    var f: Forecast
    var tz: TimeZone
    var palette: Palette
    var breed: Breed
    @State var day: AvgDay
    var close: () -> Void
    @State private var hovered: Date?
    @FocusState private var focused: Bool

    private var index: Int { f.daily.firstIndex { $0.date == day.date } ?? 0 }

    var body: some View {
        var cal = Calendar.current; cal.timeZone = tz
        let hours = f.allHours.filter { cal.isDate($0.time, inSameDayAs: day.date) }
        let wet = hours.contains { ($0.precip?.mean ?? 0) >= 0.05 }
        let p = palette
        let readout = hovered.flatMap { t in hours.min { abs($0.time.timeIntervalSince(t)) < abs($1.time.timeIntervalSince(t)) } }

        return VStack(alignment: .leading, spacing: 14) {
            header(p)
            HStack(spacing: 10) {
                stat("High", deg(day.high.mean), "\(deg(day.high.min)) to \(deg(day.high.max))", "thermometer.high", p)
                stat("Low", deg(day.low.mean), "\(deg(day.low.min)) to \(deg(day.low.max))", "thermometer.low", p)
                stat(day.condition == .snow ? "Snow" : "Rain", day.precipSum.map { String(format: "%.1f mm", $0.mean) } ?? "–",
                     day.precipProb.map { "\(Int($0.mean.rounded()))% chance" } ?? "", "drop", p)
                stat("UV", day.uvMax.map { String(Int($0.mean.rounded())) } ?? "–", (day.uvMax?.mean ?? 0) < 3 ? "Low" : "Use shade", "sun.max", p)
                stat("Sun", clock(day.sunrise, tz), "to \(clock(day.sunset, tz))", "sunrise", p)
            }
            if hours.count > 1 {
                Card(title: readout.map { "\(clock($0.time, tz))  ·  \(deg($0.temp.mean))  ·  \($0.condition.label)\($0.precip.map { String(format: "  ·  %.1f mm", $0.mean) } ?? "")" } ?? "Temperature",
                     symbol: readout.map { $0.condition.symbol(isDay: true) } ?? "chart.xyaxis.line", palette: p) {
                    HoursChart(hours: hours, kind: .temperature, tz: tz, palette: p, selected: $hovered).frame(minHeight: 130)
                }
                if wet {
                    Card(title: "Precipitation", symbol: "drop", palette: p) {
                        HoursChart(hours: hours, kind: .rain, tz: tz, palette: p, selected: $hovered).frame(minHeight: 80)
                    }
                } else {
                    Label("No precipitation expected this day.", systemImage: "umbrella").font(.system(size: 12)).foregroundStyle(p.inkSoft)
                }
                Text("Hover a chart to read an hour. Ranges under High and Low show how far the \(day.high.count) forecasts differ.")
                    .font(.system(size: 11)).foregroundStyle(p.inkSoft)
            } else {
                Text("No hourly forecast this far ahead.").foregroundStyle(p.inkSoft)
            }
        }
        .foregroundStyle(p.ink)
        .padding(24)
        .frame(minWidth: 600, idealWidth: 720, maxWidth: 900, minHeight: 520)
        .background {
            LinearGradient(colors: [p.top, p.bottom], startPoint: .top, endPoint: .bottom)
            Sky(mood: Mood(time: .day, condition: day.condition)).opacity(p.stars ? 0 : 0.6)
        }
        .environment(\.colorScheme, p.isLight ? .light : .dark)
        .focusable()
        .focusEffectDisabled()
        .focused($focused)
        .onAppear { focused = true }
        .onKeyPress(.leftArrow) { step(-1); return .handled }
        .onKeyPress(.rightArrow) { step(1); return .handled }
        .animation(.easeInOut(duration: 0.2), value: day.date)
        .onAppear { if (ProcessInfo.processInfo.environment["BUNN_DAY"] != nil) { hovered = day.date.addingTimeInterval(14 * 3600) } }  // design check only
    }

    private func header(_ p: Palette) -> some View {
        return HStack(alignment: .center, spacing: 14) {
            BunnyView(breed: breed, wear: Outfit.typical(day.condition)).frame(width: 58, height: 70)
            VStack(alignment: .leading, spacing: 2) {
                Text(clock(day.date, tz, "EEEE d MMMM")).font(.serif(24))
                Label(day.condition.label, systemImage: day.condition.symbol(isDay: true))
                    .font(.serif(14)).foregroundStyle(p.inkSoft)
            }
            Spacer()
            HStack(spacing: 6) {
                roundButton("chevron.left", "Previous day", enabled: index > 0) { step(-1) }
                roundButton("chevron.right", "Next day", enabled: index < f.daily.count - 1) { step(1) }
                roundButton("xmark", "Close", enabled: true) { close() }.keyboardShortcut(.cancelAction)
            }
        }
    }

    private func roundButton(_ symbol: String, _ label: String, enabled: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol) }
            .buttonStyle(BunnyIconStyle(size: 30))
            .disabled(!enabled)
            .help(label).accessibilityLabel(label)
    }

    private func step(_ d: Int) {
        let i = index + d
        guard f.daily.indices.contains(i) else { return }
        hovered = nil
        day = f.daily[i]
    }

    private func stat(_ title: String, _ value: String, _ sub: String, _ symbol: String, _ p: Palette) -> some View {
        Card(title: title, symbol: symbol, palette: p) {
            Text(value).font(.serif(22)).lineLimit(1).minimumScaleFactor(0.6)
            Text(sub).font(.system(size: 11)).foregroundStyle(p.inkSoft).lineLimit(1).minimumScaleFactor(0.8)
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }
}

struct SourcesCard: View {
    var f: Forecast
    var palette: Palette
    var track: TrackRecord? = nil
    var body: some View {
        let t = f.current.temp
        Card(title: t.count == 1 ? "One source" : "Middle of \(t.count) sources", symbol: "square.stack.3d.up", palette: palette) {
            VStack(alignment: .leading, spacing: 9) {
                ForEach(f.sources) { s in
                    HStack {
                        Text(s.name).font(.system(size: 12.5))
                        Spacer()
                        if let v = s.currentTemp {
                            Text(deg1(v)).font(.serif(14, .medium))
                        } else {
                            Text(s.note ?? "Unavailable").font(.system(size: 11))
                        }
                    }
                    .foregroundStyle(s.currentTemp == nil ? palette.inkSoft : palette.ink)
                }
                Hairline(color: palette.ink)
                Text("Lowest \(deg1(t.min)), highest \(deg1(t.max))").font(.system(size: 11.5)).foregroundStyle(palette.inkSoft)
                if let line = track?.line(fahrenheit: Units.fahrenheit) {
                    Text(line).font(.system(size: 11.5)).foregroundStyle(palette.inkSoft).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func deg1(_ c: Double) -> String { String(format: "%.1f°", Units.temp(c, fahrenheit: Units.fahrenheit)) }
}

/// Big value, one line of context.
struct FactCard: View {
    var title: String
    var symbol: String
    var value: String
    var note: String
    var palette: Palette
    var body: some View {
        Card(title: title, symbol: symbol, palette: palette) {
            Text(value).font(.serif(30, .light)).foregroundStyle(palette.ink).lineLimit(1).minimumScaleFactor(0.6)
            Spacer(minLength: 0)
            Text(note).font(.system(size: 12)).foregroundStyle(palette.inkSoft).lineLimit(3)
        }
        .frame(height: 142)
        .accessibilityElement(children: .combine)
    }
}

/// The small cards, in a three-wide grid.
/// "9 h 12 min" from seconds.
private func hm(_ seconds: TimeInterval) -> String {
    let m = Int((seconds / 60).rounded())
    return "\(m / 60) h \(m % 60) min"
}

struct FactsGrid: View {
    var f: Forecast
    var tz: TimeZone
    var palette: Palette
    var air: AirQuality?
    var marine: Marine? = nil

    private struct Fact: Identifiable {
        var id: String { symbol }
        var title: String, symbol: String, value: String, note: String
    }

    private var facts: [Fact] {
        let c = f.current
        var cal = Calendar.current; cal.timeZone = tz
        let today = f.daily.first { cal.isDateInToday($0.date) }
        let feels = c.feelsLike?.mean ?? c.temp.mean
        let diff = feels - c.temp.mean
        let rain24 = f.hourly.compactMap { $0.precip?.mean }.reduce(0, +)
        let nextWet = f.hourly.first { ($0.precip?.mean ?? 0) >= 0.2 || ($0.precipProb?.mean ?? 0) >= 60 }
        let later = f.hourly.dropFirst(2).first?.pressure?.mean
        let trend: Double = c.pressure.flatMap { now in later.map { $0 - now.mean } } ?? 0
        let moon = Moon.phase(Date())
        let toFull = Moon.daysToFull(moon)

        var out: [Fact] = []
        out.append(Fact(title: "Feels like", symbol: "thermometer.medium", value: deg(feels),
                        note: diff < -1.5 ? "Wind makes it feel colder." : diff > 1.5 ? "Humidity or sun makes it feel warmer." : "Close to the actual temperature."))
        out.append(Fact(title: "Precipitation, 24 h", symbol: "drop", value: String(format: "%.1f mm", rain24),
                        note: nextWet.map { "Expected from \(clock($0.time, tz))." } ?? "None expected."))
        out.append(Fact(title: "Sunrise", symbol: "sunrise", value: clock(today?.sunrise, tz),
                        note: "Sunset \(clock(today?.sunset, tz))"))
        if let sun = today?.sunshine, let rise = today?.sunrise, let set = today?.sunset {
            let day = set.timeIntervalSince(rise)
            out.append(Fact(title: "Sunshine", symbol: "sun.min", value: String(format: "%.1f h", sun.mean / 3600),
                            note: day > 0 ? "Of \(hm(day)) of daylight." : ""))
        }
        if let rise = today?.sunrise, let set = today?.sunset {
            let len = set.timeIntervalSince(rise)
            let next = f.daily.dropFirst().first.flatMap { d in d.sunrise.flatMap { r in d.sunset.map { $0.timeIntervalSince(r) } } }
            let delta = next.map { ($0 - len) / 60 }
            out.append(Fact(title: "Daylight", symbol: "sun.horizon", value: hm(len),
                            note: delta.map { abs($0) < 0.5 ? "About the same tomorrow." : "\(Int(abs($0).rounded())) min \($0 > 0 ? "longer" : "shorter") tomorrow." } ?? ""))
        }
        if let fz = c.freezingLevel {
            out.append(Fact(title: "Freezing level", symbol: "thermometer.snowflake", value: fz.mean < 50 ? "Ground" : "\(Int((fz.mean / 10).rounded()) * 10) m",
                            note: fz.mean < 50 ? "It is freezing at the surface." : "Above this height it is below 0°."))
        }
        if let peak = f.hourly.compactMap({ h in h.cape.map { (h.time, $0.mean) } }).max(by: { $0.1 < $1.1 }) {
            let level = peak.1 < 300 ? "Low" : peak.1 < 1000 ? "Some" : "High"
            out.append(Fact(title: "Thunder potential", symbol: "cloud.bolt", value: level,
                            note: peak.1 < 300 ? "Next 24 h look calm." : "Most unstable around \(clock(peak.0, tz))."))
        }
        out.append(Fact(title: "UV index", symbol: "sun.max", value: c.uv.map { String(Int($0.mean.rounded())) } ?? "–",
                        note: today?.uvMax.map { $0.mean < 1 ? "Low all day." : "Peaks at \(Int($0.mean.rounded())) today." } ?? "No UV forecast here."))
        out.append(Fact(title: "Humidity", symbol: "humidity", value: c.humidity.map { "\(Int($0.mean.rounded()))%" } ?? "–",
                        note: c.dewPoint.map { "Dew point \(deg($0.mean))" } ?? ""))
        out.append(Fact(title: "Pressure", symbol: "gauge.medium", value: c.pressure.map { "\(Int($0.mean.rounded())) hPa" } ?? "–",
                        note: trend > 1 ? "Rising" : trend < -1 ? "Falling" : "Steady"))
        out.append(Fact(title: "Visibility", symbol: "eye", value: c.visibility.map { "\(Int(($0.mean / 1000).rounded())) km" } ?? "–",
                        note: c.visibility.map { $0.mean > 10_000 ? "Clear view." : $0.mean > 2_000 ? "Somewhat hazy." : "Poor. Take care." } ?? ""))
        out.append(Fact(title: Moon.name(moon), symbol: "moon", value: "\(Int((Moon.illumination(moon) * 100).rounded()))% lit",
                        note: toFull == 0 ? "Full tonight." : "Full moon in \(toFull) days."))
        if let air {
            out.append(Fact(title: "Air quality", symbol: "aqi.medium", value: air.europeanAQI.map(String.init) ?? "–",
                            note: "\(air.label) on the European index. One model, not averaged."))
            if let top = air.pollen.max(by: { $0.grains < $1.grains }) {
                let present = air.pollen.filter { $0.grains >= 1 }.map { "\($0.name) \(Pollen.level($0.grains).lowercased())" }
                out.append(Fact(title: "Pollen", symbol: "leaf", value: Pollen.level(top.grains),
                                note: present.isEmpty ? "No birch, grass, alder, mugwort or ragweed." : present.joined(separator: ", ")))
            }
        }
        if let m = marine {
            // Two lines is all a fact card has room for.
            let first = [m.seaTemp.map { "Sea \(deg($0))" }, m.peakHeight > m.waveHeight + 0.1 ? String(format: "up to %.1f m at %@", m.peakHeight, clock(m.peakTime, tz)) : m.wavePeriod.map { String(format: "%.0f s waves", $0) }]
                .compactMap { $0 }.joined(separator: " · ")
            let second = m.distanceKm > 5 ? "Sea point \(Int(m.distanceKm.rounded())) km away." : ""
            out.append(Fact(title: "Waves", symbol: "water.waves", value: String(format: "%.1f m", m.waveHeight), note: [first, second].filter { !$0.isEmpty }.joined(separator: "\n")))
        }
        return out
    }

    @AppStorage("factsOrder", store: WeatherData.store) private var orderRaw = ""     // comma-separated fact ids, first = top
    @AppStorage("factsHidden", store: WeatherData.store) private var hiddenRaw = ""
    @State private var customizing = false

    /// Saved order first, facts the user has not placed yet after them in their usual order.
    private var ordered: [Fact] {
        let saved = orderRaw.split(separator: ",").map(String.init)
        let all = facts
        return saved.compactMap { id in all.first { $0.id == id } } + all.filter { !saved.contains($0.id) }
    }

    private func move(_ id: String, by d: Int) {
        var ids = ordered.map(\.id)
        guard let i = ids.firstIndex(of: id), ids.indices.contains(i + d) else { return }
        ids.swapAt(i, i + d)
        orderRaw = ids.joined(separator: ",")
    }

    private func toggle(_ id: String) {
        var hidden = Set(hiddenRaw.split(separator: ",").map(String.init))
        if hidden.contains(id) { hidden.remove(id) } else { hidden.insert(id) }
        hiddenRaw = hidden.sorted().joined(separator: ",")
    }

    var body: some View {
        let hidden = Set(hiddenRaw.split(separator: ",").map(String.init))
        VStack(alignment: .trailing, spacing: 8) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: 3), spacing: 14) {
                WindCard(f: f, palette: palette)
                ForEach(ordered.filter { !hidden.contains($0.id) }) { FactCard(title: $0.title, symbol: $0.symbol, value: $0.value, note: $0.note, palette: palette) }
            }
            Button { customizing.toggle() } label: { Label("Customize facts", systemImage: "slider.horizontal.3") }
                .buttonStyle(BunnyButtonStyle())
                .popover(isPresented: $customizing, arrowEdge: .top) {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(ordered) { fact in
                            HStack(spacing: 8) {
                                Button { toggle(fact.id) } label: { Image(systemName: hidden.contains(fact.id) ? "eye.slash" : "eye") }
                                    .buttonStyle(BunnyIconStyle(size: 26)).accessibilityLabel(hidden.contains(fact.id) ? "Show \(fact.title)" : "Hide \(fact.title)")
                                Text(fact.title).frame(width: 150, alignment: .leading).opacity(hidden.contains(fact.id) ? 0.45 : 1)
                                Button { move(fact.id, by: -1) } label: { Image(systemName: "chevron.up") }.buttonStyle(BunnyIconStyle(size: 26)).accessibilityLabel("Move \(fact.title) up")
                                Button { move(fact.id, by: 1) } label: { Image(systemName: "chevron.down") }.buttonStyle(BunnyIconStyle(size: 26)).accessibilityLabel("Move \(fact.title) down")
                            }
                        }
                        Button("Reset") { orderRaw = ""; hiddenRaw = "" }.buttonStyle(BunnyButtonStyle()).disabled(orderRaw.isEmpty && hiddenRaw.isEmpty)
                    }
                    .foregroundStyle(palette.ink).environment(\.bunnyInk, palette.ink)
                    .padding(14)
                    .background(LinearGradient(colors: [palette.top, palette.bottom], startPoint: .top, endPoint: .bottom))
                }
        }
    }
}

struct WindCard: View {
    var f: Forecast
    var palette: Palette
    var body: some View {
        let c = f.current
        let compass = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
        Card(title: "Wind", symbol: "wind", palette: palette) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(c.wind.map { windText($0.mean) } ?? "–").font(.serif(24, .light)).foregroundStyle(palette.ink)
                        .lineLimit(1).minimumScaleFactor(0.6)
                    Spacer(minLength: 0)
                    Text("Gusts \(c.gust.map { windText($0.mean) } ?? "–")")
                    Text(c.windDir.map { "From \(compass[Int(($0 + 22.5) / 45) % 8])" } ?? "")
                }
                .font(.system(size: 12)).foregroundStyle(palette.inkSoft)
                Spacer(minLength: 4)
                ZStack {
                    Circle().strokeBorder(palette.ink.opacity(0.35), style: .init(lineWidth: 5, dash: [1, 4]))
                    if let dir = c.windDir {
                        // Points where the wind is blowing to.
                        Image(systemName: "location.north.fill").font(.system(size: 18))
                            .rotationEffect(.degrees(dir + 180)).foregroundStyle(palette.accent)
                    }
                }
                .frame(width: 66, height: 66)
                .accessibilityHidden(true)
            }
        }
        .frame(height: 142)
    }
}
