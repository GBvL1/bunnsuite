import SwiftUI
import UserNotifications
import BunnSDK

/// What apps may ask of the core (see docs/sdk.md). Thin adapters; place and forecast questions go to whichever app offers
/// `Bunn.places` (Bunnweather), so apps keep working when it is missing: they get nothing back.
@MainActor final class CoreHost: SuiteHost {
    var here: BunnPlace? { Bunn.places?.here }
    var currentPlace: BunnPlace? { Bunn.places?.currentPlace }
    var walkWear: [BunnyAccessory] { Bunn.places?.walkWear ?? [] }
    var placeZones: [String] { Bunn.places?.placeZones ?? [] }
    func walkWear(lat: Double, lon: Double) async -> [BunnyAccessory] { await Bunn.places?.walkWear(lat: lat, lon: lon) ?? [] }
    func dayWeather(on day: Date) -> BunnDayWeather? { Bunn.places?.dayWeather(on: day) }
    func weather(lat: Double, lon: Double, at t: Date) async -> BunnWeatherPoint? { await Bunn.places?.weather(lat: lat, lon: lon, at: t) }

    // Bunnclock provides timers once it has loaded; before that (or without it) the request is dropped.
    func addTimer(_ seconds: TimeInterval, label: String) { Bunn.timers?.addTimer(seconds, label: label) }
    func partnerZoneChanged() { Bunn.timers?.refresh() }

    func isInstalled(_ id: String) -> Bool { ModuleRegistry.shared.module(id) != nil }
    var appList: [BunnAppInfo] { Suite.available.map { BunnAppInfo(id: $0, title: Suite.title($0)) } }
    func calendarChanged() { Bunn.places?.rescheduleBriefing() }
    func registerNotificationCategories(_ categories: Set<UNNotificationCategory>) { NoteRouter.shared.register(categories) }
}
