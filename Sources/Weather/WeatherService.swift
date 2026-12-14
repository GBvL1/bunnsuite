import Foundation
import BunnSDK

struct WeatherResult {
    var forecast: Forecast
    var timezone: TimeZone
    var fetched: Date
    var complete = true   // false when a covering source failed → retry sooner
    var air: AirQuality?
    var nowcast: Nowcast?
    var warnings: [WeatherWarning] = []
    var history: History?
    var ensemble: Ensemble?
    var track: TrackRecord?
    var marine: Marine?
}

enum WeatherService {
    /// Fetches every provider; a failing one is dropped from the average and reported in `sources`.
    static func load(_ place: Place) async -> WeatherResult? {
        let off = SourcePrefs.disabled()   // sources the user switched off in Settings are not even fetched
        let om: Result<(sources: [SourceForecast], tz: TimeZone), Error>
        if SourcePrefs.skipOpenMeteo(off) {
            om = .success(([], place.timezone.flatMap(TimeZone.init(identifier:)) ?? .current))
        } else {
            do { om = .success(try await OpenMeteo.fetch(place)) } catch {
                // One quiet retry: Open-Meteo occasionally drops a request.
                try? await Task.sleep(for: .seconds(1.5))
                do { om = .success(try await OpenMeteo.fetch(place)) } catch { om = .failure(error) }
            }
        }
        let tz = (try? om.get().tz) ?? place.timezone.flatMap(TimeZone.init(identifier:)) ?? .current

        async let met = off.contains("metno") ? nil : await attempt { try await MetNorway.fetch(place, tz: tz) }
        async let smhi = off.contains("smhi") ? nil : await attempt { try await SMHI.fetch(place, tz: tz) }
        async let air = off.contains("air") ? nil : try? await AirQuality.fetch(place)
        async let nowcast = off.contains("radar") ? nil : try? await Nowcast.fetch(place)
        async let warnings = off.contains("warnings") ? [] : await Warnings.fetch(place)
        async let history = History.fetch(place, tz: tz)
        async let ensemble = try? Ensemble.fetch(place)
        async let track = try? TrackRecord.fetch(place)
        async let marine = off.contains("marine") ? nil : await Marine.fetch(place)

        var sources: [SourceForecast] = []
        var statuses: [SourceStatus] = []
        switch om {
        case .success(let r):
            for s in r.sources where !SourceID.allCases.contains(where: { $0.forecastName == s.source && off.contains($0.rawValue) }) {
                sources.append(s); statuses.append(.init(name: s.source, currentTemp: s.current.temp))
            }
        case .failure(let e):
            for (id, n) in OpenMeteo.models.map({ ($0.0, $0.1) }) where !off.contains(id.hasPrefix("ecmwf") ? "ecmwf" : id.hasPrefix("gfs") ? "gfs" : "icon") {
                statuses.append(.init(name: n, currentTemp: nil, note: note(e)))
            }
        }
        for (name, result) in await [(MetNorway.name, met), (SMHI.name, smhi)] {
            guard let result else { continue }
            switch result {
            case .success(let s): sources.append(s); statuses.append(.init(name: name, currentTemp: s.current.temp))
            case .failure(let e): statuses.append(.init(name: name, currentTemp: nil, note: note(e)))
            }
        }
        guard var f = Aggregator.combine(sources, statuses: statuses) else { return nil }
        for i in f.daily.indices where f.daily[i].sunrise == nil {
            let t = Sun.times(day: f.daily[i].date, tz: tz, lat: place.lat, lon: place.lon)
            f.daily[i].sunrise = t?.rise
            f.daily[i].sunset = t?.set
        }
        let airResult = await air
        return WeatherResult(forecast: f, timezone: tz, fetched: Date(), complete: statuses.allSatisfy { $0.currentTemp != nil || $0.note == "Not covered here" },
                             air: airResult, nowcast: await nowcast, warnings: await warnings, history: await history, ensemble: await ensemble, track: await track, marine: await marine)
    }

    private static func attempt(_ work: () async throws -> SourceForecast) async -> Result<SourceForecast, Error> {
        do { return .success(try await work()) } catch { return .failure(error) }
    }

    private static func note(_ e: Error) -> String {
        if case ProviderError.notCovered = e { return "Not covered here" }
        return "Unavailable"
    }
}
