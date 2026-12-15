import SwiftUI
import BunnSDK

struct WeatherRoot: View {
    @Environment(PlacesStore.self) private var store
    // Reading these here redraws everything when units change.
    @AppStorage(Units.tempKey, store: Bunn.shared) private var tempUnit = Units.defaultTemp
    @AppStorage(Units.windKey, store: Bunn.shared) private var windUnit = Units.defaultWind

    var body: some View {
        let result = store.selected.flatMap { store.weather[$0.id] }
        let mood = Mood.of(result)
        let windy = (result?.forecast.current.gust?.mean ?? 0) >= 11   // m/s
        let p = mood.palette
        HStack(spacing: 0) {
            Sidebar(palette: p)
            MainView(mood: mood)
        }
        .id(tempUnit + windUnit)
        .environment(\.bunnyInk, p.ink)
        .background(Sky(mood: mood, windy: windy))
        .ignoresSafeArea()
        .preferredColorScheme(p.isLight ? .light : .dark)
    }
}

struct MainView: View {
    @Environment(PlacesStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var mood: Mood
    @State private var detail: AvgDay?

    var body: some View {
        let p = mood.palette
        let r = store.selected.flatMap { store.weather[$0.id] }
        ZStack(alignment: .bottom) {
            content(p)
            BunnyMeadow(mood: mood, breed: .of(store.selectedID ?? ""), cold: (r?.forecast.current.temp.mean ?? 1) < 0,
                        outfit: r.map { Outfit.of($0.forecast, tz: $0.timezone).wear },
                        earDroop: r.flatMap { Confidence.of($0.forecast)?.droop } ?? 0)
            dayOverlay(p)
        }
        .animation(reduceMotion ? nil : .spring(duration: 0.3, bounce: 0.12), value: detail == nil)
        .animation(.easeOut(duration: 0.22), value: store.selectedID)
        .animation(reduceMotion ? nil : .spring(duration: 0.4, bounce: 0.1), value: store.weather[store.selectedID ?? ""]?.forecast.current.temp.mean)
        .onChange(of: store.selectedID) { detail = nil }
    }

    /// Not a `.sheet`: macOS sheets can't be dismissed by clicking outside them.
    @ViewBuilder private func dayOverlay(_ p: Palette) -> some View {
        if let day = detail, let id = store.selectedID, let r = store.weather[id] {
            Color.black.opacity(0.3)
                .contentShape(Rectangle())
                .onTapGesture { detail = nil }
                .accessibilityHidden(true)
                .transition(.opacity)
            // The card grows out of the list a touch, rather than just fading.
            ZStack {
                DayDetail(f: r.forecast, tz: r.timezone, palette: p, breed: .of(id), day: day) { detail = nil }
                    .fixedSize(horizontal: false, vertical: true)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .shadow(radius: 30)
                    .padding(24)
                    .accessibilityAddTraits(.isModal)
            }
            .transition(reduceMotion ? .opacity : .scale(scale: 0.94).combined(with: .opacity))
        }
    }

    @ViewBuilder private func content(_ p: Palette) -> some View {
        if let place = store.selected {
            if let r = store.weather[place.id] {
                ScrollView {
                    VStack(spacing: 14) {
                        hero(place, r, p)
                        cards(r, p)
                    }
                    .id(place.id)
                    .transition(.opacity)
                    .frame(maxWidth: 880)
                    .padding(.horizontal, 24)
                    .padding(.bottom, 130)
                    .frame(maxWidth: .infinity)
                }
                .defaultScrollAnchor(ProcessInfo.processInfo.environment["BUNN_SCROLL"] == "bottom" ? .bottom : .top)
            } else if store.failed.contains(place.id) {
                message("No weather right now.", "No source answered. Check your connection.", p) {
                    BunnyView(breed: .of(place.id), pose: .sleep)
                } action: {
                    Button("Try again") { Task { await store.refresh(place) } }.buttonStyle(BunnyButtonStyle(prominent: true))
                }
            } else {
                message("Sniffing the air…", "Asking the forecasts about \(place.name).", p) {
                    TimelineView(.animation(paused: reduceMotion)) { tl in
                        let hop = reduceMotion ? 0 : abs(sin(tl.date.timeIntervalSinceReferenceDate * 4))
                        BunnyView(breed: .of(place.id), stretch: hop * 0.6).offset(y: -hop * 18)
                    }
                } action: { EmptyView() }
            }
        } else {
            message("No places yet.", "Search for a city to begin.", p) {
                BunnyView().overlay(alignment: .bottomTrailing) {
                    Image(systemName: "magnifyingglass").font(.system(size: 34, weight: .medium))
                }
            } action: { EmptyView() }
        }
    }

    private func hero(_ place: Place, _ r: WeatherResult, _ p: Palette) -> some View {
        let f = r.forecast
        return VStack(spacing: 2) {
            Text(place.name).font(.serif(36))
            if !place.region.isEmpty { Text(place.region).font(.system(size: 12)).foregroundStyle(p.inkSoft) }
            Text(deg(f.current.temp.mean)).font(.serif(92, .ultraLight))
                .contentTransition(.numericText(value: f.current.temp.mean))
            Text(f.current.condition.label).font(.serif(18))
            if let today = f.daily.first {
                Text("H:\(deg(today.high.mean))   L:\(deg(today.low.mean))").font(.system(size: 14, weight: .medium))
                if let h = r.history, let line = History.line(today: today.high.mean, h, fahrenheit: Units.fahrenheit) {
                    Text(line).font(.system(size: 12)).foregroundStyle(p.inkSoft).padding(.top, 1)
                }
            }
            Text(Outfit.of(f, tz: r.timezone).verdict).font(.serif(16).italic()).padding(.top, 8)
            if let n = r.nowcast { NowcastLine(nowcast: n, palette: p) }
            // One quiet row of actions under the verdict.
            HStack(spacing: 10) {
                if let c = Confidence.of(f) {
                    HStack(spacing: 5) {
                        BunnyView(breed: .white, earDroop: c.droop).frame(width: 22, height: 26)
                        Text(c.line).font(.system(size: 12, weight: .medium, design: .rounded))
                    }
                    .padding(.horizontal, 10).padding(.vertical, 3)
                    .background(p.ink.opacity(0.11), in: Capsule())
                    .accessibilityElement(children: .combine)
                }
                ComfortVote(palette: p)
                ShareLink(item: WeatherShareCard(place: place.name, temp: deg(f.current.temp.mean), label: f.current.condition.label,
                                             symbol: f.current.condition.symbol(isDay: isDaylight(f.current.time, f, r.timezone)),
                                             verdict: Outfit.of(f, tz: r.timezone).verdict, date: Date().formatted(date: .complete, time: .omitted),
                                             wear: Outfit.of(f, tz: r.timezone).wear, breed: .of(place.id), night: !isDaylight(f.current.time, f, r.timezone)),
                      preview: SharePreview("Forecast for \(place.name)")) {
                Image(systemName: "square.and.arrow.up").accessibilityLabel("Share")
            }
            .buttonStyle(BunnyIconStyle(size: 30)).help("Share this forecast")
            }
            .padding(.top, 6)
        }
        .foregroundStyle(p.ink)
        .padding(.top, 44)
        .padding(.bottom, 14)
        .frame(maxWidth: .infinity)
        .background(alignment: .bottomTrailing) {
            // Off to the side so it never fights the temperature.
            SkylineArt(scene: .near(place), color: p.ink, opacity: 0.3).frame(height: 235).offset(y: 6)
        }
    }

    @ViewBuilder private func cards(_ r: WeatherResult, _ p: Palette) -> some View {
        let f = r.forecast
        if !r.warnings.isEmpty { WarningsBanner(warnings: r.warnings, tz: r.timezone, palette: p) }
        HourlyCard(f: f, tz: r.timezone, mood: mood, ensemble: r.ensemble).frame(height: 188)
        HStack(alignment: .top, spacing: 14) {
            DailyCard(f: f, tz: r.timezone, palette: p, detail: $detail).fixedSize(horizontal: false, vertical: true)
            SourcesCard(f: f, palette: p, track: r.track).fixedSize(horizontal: false, vertical: true).frame(width: 250)
        }
        BestTimeCard(f: f, tz: r.timezone, palette: p)
        FactsGrid(f: f, tz: r.timezone, palette: p, air: r.air, marine: r.marine)
        if let place = store.selected, Radar.covers(place) { RadarCard(palette: p) }
        DiaryCard(palette: p, refreshed: r.fetched)
        Text("Updated \(clock(r.fetched, TimeZone.current)). Data from Open-Meteo, MET Norway and SMHI.")
            .font(.system(size: 10.5)).foregroundStyle(p.inkSoft)
    }

    private func message<B: View, A: View>(_ title: String, _ body: String, _ p: Palette,
                                           @ViewBuilder bunny: () -> B, @ViewBuilder action: () -> A) -> some View {
        VStack(spacing: 10) {
            bunny().frame(width: 100, height: 120)
            Text(title).font(.serif(24))
            Text(body).font(.system(size: 13)).foregroundStyle(p.inkSoft)
            action()
        }
        .foregroundStyle(p.ink)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
