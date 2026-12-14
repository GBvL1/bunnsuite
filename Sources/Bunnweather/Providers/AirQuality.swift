import Foundation
import BunnSDK

/// Open-Meteo air quality (Copernicus model). A single source, so it is not averaged. Pollen exists for Europe only.
struct AirQuality {
    var europeanAQI: Int?
    var pollen: [(name: String, grains: Double)]

    var label: String {
        switch europeanAQI ?? -1 {
        case ..<0: "Unknown"
        case ..<20: "Good"
        case ..<40: "Fair"
        case ..<60: "Moderate"
        case ..<80: "Poor"
        case ..<100: "Very poor"
        default: "Extremely poor"
        }
    }

    static func fetch(_ p: Place) async throws -> AirQuality {
        let kinds = [("birch_pollen", "Birch"), ("grass_pollen", "Grass"), ("alder_pollen", "Alder"),
                     ("mugwort_pollen", "Mugwort"), ("ragweed_pollen", "Ragweed")]
        var c = URLComponents(string: "https://air-quality-api.open-meteo.com/v1/air-quality")!
        c.queryItems = [.init(name: "latitude", value: "\(p.lat)"), .init(name: "longitude", value: "\(p.lon)"),
                        .init(name: "current", value: (["european_aqi"] + kinds.map(\.0)).joined(separator: ","))]
        guard let cur = try await HTTP.json(c.url!)["current"] as? [String: Any] else { throw ProviderError.badData }
        func num(_ k: String) -> Double? { (cur[k] as? NSNumber)?.doubleValue }
        return AirQuality(europeanAQI: num("european_aqi").map { Int($0) },
                          pollen: kinds.compactMap { k, n in num(k).map { (n, $0) } })
    }
}

enum Pollen {
    static func level(_ grains: Double) -> String {
        switch grains {
        case ..<1: "None"
        case ..<20: "Low"
        case ..<80: "Moderate"
        default: "High"
        }
    }
}
