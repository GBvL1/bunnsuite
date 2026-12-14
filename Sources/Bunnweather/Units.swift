import Foundation
import BunnSDK

/// Display units. Data is always °C and m/s; conversion happens only at the edge.
enum Units {
    static let tempKey = "tempUnit", windKey = "windUnit"
    static var defaultTemp: String { Locale.current.measurementSystem == .us ? "f" : "c" }
    static var defaultWind: String { Locale.current.measurementSystem == .us ? "mph" : "ms" }

    static var fahrenheit: Bool { (UserDefaults.standard.string(forKey: tempKey) ?? defaultTemp) == "f" }
    static var windUnit: String { UserDefaults.standard.string(forKey: windKey) ?? defaultWind }

    static func temp(_ c: Double, fahrenheit: Bool) -> Double { fahrenheit ? c * 9 / 5 + 32 : c }
    static func wind(_ ms: Double, unit: String) -> Double {
        switch unit {
        case "kmh": ms * 3.6
        case "mph": ms * 2.236936
        default: ms
        }
    }
}

func deg(_ celsius: Double) -> String { "\(Int(Units.temp(celsius, fahrenheit: Units.fahrenheit).rounded()))°" }   // Int() drops the sign of -0

func windText(_ ms: Double) -> String {
    let unit = Units.windUnit
    return "\(Int(Units.wind(ms, unit: unit).rounded())) \(["kmh": "km/h", "mph": "mph"][unit] ?? "m/s")"
}
