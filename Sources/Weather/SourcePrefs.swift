import Foundation
import BunnSDK

/// Which data sources the user has switched off. Off sources are not fetched, so they also save network.
enum SourceID: String, CaseIterable {
    case ecmwf, gfs, icon, metno, smhi          // forecasts that get averaged
    case warnings, radar, air, marine           // extras

    var isForecast: Bool { [.ecmwf, .gfs, .icon, .metno, .smhi].contains(self) }
    /// The name a source forecast carries (`SourceForecast.source`).
    var forecastName: String? {
        switch self {
        case .ecmwf: "ECMWF"
        case .gfs: "GFS · NOAA"
        case .icon: "ICON · DWD"
        case .metno: MetNorway.name
        case .smhi: SMHI.name
        default: nil
        }
    }
}

enum SourcePrefs {
    static let key = "disabledSources"
    static func disabled() -> Set<String> { Set(UserDefaults.standard.stringArray(forKey: key) ?? []) }
    static func isOn(_ id: SourceID, in off: Set<String> = disabled()) -> Bool { !off.contains(id.rawValue) }

    static func set(_ id: SourceID, on: Bool) {
        var off = disabled()
        if on { off.remove(id.rawValue) } else { guard canSwitchOff(id, off) else { return }; off.insert(id.rawValue) }
        UserDefaults.standard.set(off.sorted(), forKey: key)
    }

    /// At least one forecast source has to stay on, or there is nothing to show.
    static func canSwitchOff(_ id: SourceID, _ off: Set<String> = disabled()) -> Bool {
        guard id.isForecast else { return true }
        return SourceID.allCases.contains { $0.isForecast && $0 != id && !off.contains($0.rawValue) }
    }

    /// True when none of the three Open-Meteo models is wanted, so the request can be skipped.
    static func skipOpenMeteo(_ off: Set<String>) -> Bool { [SourceID.ecmwf, .gfs, .icon].allSatisfy { off.contains($0.rawValue) } }
}
