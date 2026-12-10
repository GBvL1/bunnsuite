# Feature ideas: what other weather apps have that Bunnweather doesn't

Compared against Apple Weather, Carrot, Mercury, Hello Weather, Weather Strip, Weawow, Yr, Windy, Flowx, Clime, meteoblue and others.
Checked against the code: Bunnweather has no minutely/nowcast data, radar, official warnings, widgets, history/"vs yesterday", marine, ensemble spread or Live Activity. (`lightning` in `Views/Sky.swift` is only a visual effect.)
Source claims come from a research subagent; items marked (unverified) were not re-checked.

## Quick wins (small, free keyless data, fits the bunny)

1. **"Rain starts in N min" next-hour line.** Apple, Carrot, Mercury, Yr, AccuWeather MinuteCast. Data: MET Norway Nowcast 2.0 (Nordic only, radar-based) or Open-Meteo `minutely_15=precipitation` (true 15-min only in Central Europe and North America, interpolated elsewhere). Extends `Outfit.rainSoon` and `Nudge`, and could also add "rain stops" alerts.
2. **"Compared to yesterday / normal for today".** Apple Weather. Data: Open-Meteo Historical API (ERA5, free). One extra fact card or a line under the temperature.
3. **Official severe-weather warnings.** Apple, Carrot, Clime, Yr. Data: MET Norway MetAlerts and SMHI warnings (endpoint names unverified). Fits the Nordic sources already used.
4. **Daily morning briefing notification.** Carrot, Hello Weather. Local scheduled notification, reuses `Nudge`.
5. **More fact cards from fields Open-Meteo already returns.** Sunshine duration, freezing level, CAPE (thunder risk), daylight change. Cheap additions to `FactsGrid`.
6. **Bunny achievements and weather-event badges.** Carrot has 80+ achievements. Pure local state, strongly on-brand.

## Bigger bets

7. **Ensemble spread / "how sure" bands on the hourly chart.** meteoblue MultiModel, Windy model comparison. Data: Open-Meteo Ensemble API. Builds on the existing `Confidence` and per-source card, which is already Bunnweather's differentiator.
8. **Home-screen / Notification Center widget.** Weather Strip, Carrot, Hello Weather. Needs a WidgetKit extension target and app-group data sharing, so it touches the build scripts. Do it with the 0.5 release in mind.
9. **Past forecasts vs. what actually happened.** "How wrong was the forecast". Data: Open-Meteo Historical Forecast API. Natural fit for a multi-model median app.
10. **Radar map with past and future frames.** Hello Weather, Carrot, Clime, Zoom Earth. Data: SMHI radar (opendata-download-radar.smhi.se, terms not read) or RainViewer. RainViewer's free tier shrank in 2025, is personal-use only and may be unreliable in 2026, so prefer SMHI/MET radar.
11. **Marine / surf / tide card.** Mercury has tides. Data: Open-Meteo Marine API. Only worth it for coastal places.
12. **Trip forecast.** Weather at a destination at arrival time (Mercury, Apple). Data: Open-Meteo hourly for the destination.

## Skip

- Global animated wind/wave map (Windy, Ventusky): no keyless tile source.
- Lightning alerts: Blitzortung forbids this use. SMHI has a lightning API (terms unchecked), Open-Meteo `lightning_potential` is regional only.
- Webcams (Windy): API needs a key.
- Storm-cell tracks, satellite, tropical cyclone tracking: no simple free source.
- Dropped as already done: model comparison, air quality and pollen, outfit advice, sky/skylines, rain nudge, menu bar.

## Suggested order
1 (nowcast line), 2 (vs yesterday), 3 (warnings), then 7 (ensemble bands). Widget (8) when 0.5 is planned.

## Cautions
- Open-Meteo is non-commercial/attribution-bound, and air quality needs a CAMS credit.
- MET Norway requires a descriptive User-Agent, and its terms were revised in Nov 2026 (revised text not read).
- Nowcast is Nordic-only, so outside the Nordics the "rain in N min" line falls back to coarser data.
