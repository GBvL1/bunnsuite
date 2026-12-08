import SwiftUI
import AppKit

enum TimeOfDay: String, CaseIterable {
    case dawn, day, dusk, night

    static func at(_ now: Date, sunrise: Date?, sunset: Date?) -> TimeOfDay {
        guard let rise = sunrise, let set = sunset else {
            let h = Calendar.current.component(.hour, from: now)
            return (7..<19).contains(h) ? .day : .night
        }
        let t = now.timeIntervalSince1970, r = rise.timeIntervalSince1970, s = set.timeIntervalSince1970
        if t >= r - 45*60 && t < r + 60*60 { return .dawn }
        if t >= s - 60*60 && t < s + 45*60 { return .dusk }
        return (t >= r && t < s) ? .day : .night
    }
}

/// Everything the UI needs to colour itself. Derived from weather × time of day, never fixed.
struct Palette: Equatable {
    var top: Color
    var bottom: Color
    var ink: Color          // primary text
    var inkSoft: Color      // labels
    var glass: Color        // card tint over material
    var accent: Color       // bars, highlights
    var cream: Color        // bunnies, hairlines
    var stars: Bool
    var isLight: Bool

    // House colours: the refined "outfitter" set, constant across themes.
    static let creamBase = Color(hex: 0xF4ECDC)
    static let navy = Color(hex: 0x17213A)
    static let burgundy = Color(hex: 0x7A2531)
    static let gold = Color(hex: 0xC9A96B)
    static let blush = Color(hex: 0xE7A9A0)

    static func make(_ time: TimeOfDay, _ cond: Condition) -> Palette {
        // Clear-sky base per time of day.
        let base: (NSColor, NSColor) = switch time {
        case .dawn:  (.hex(0x2F3C6B), .hex(0xE6A58F))
        case .day:   (.hex(0x3C78C2), .hex(0xA6CDEE))
        case .dusk:  (.hex(0x2A2450), .hex(0xC66F5B))
        case .night: (.hex(0x0A0F25), .hex(0x262F57))
        }
        // Weather pulls the sky toward a tone; night keeps it dark.
        let dark = time == .night
        let (tone, amount): (NSColor, CGFloat) = switch cond {
        case .clear:        (.hex(0x000000), 0)
        case .partlyCloudy: (dark ? .hex(0x2B3142) : .hex(0x8E9AAB), 0.22)
        case .cloudy:       (dark ? .hex(0x252A36) : .hex(0x6F7B8C), 0.6)
        case .rain:         (dark ? .hex(0x1C2530) : .hex(0x4C5D70), 0.7)
        case .snow:         (dark ? .hex(0x2E3647) : .hex(0xCBD5E0), 0.6)
        case .fog:          (dark ? .hex(0x30343B) : .hex(0xAEB3B8), 0.75)
        case .storm:        (.hex(0x1B1E27), 0.78)
        }
        let top = base.0.mix(tone, amount)
        let bottom = base.1.mix(tone, amount * 0.9)
        let lum = (top.luminance + bottom.luminance) / 2
        let light = lum > 0.52
        let ink: Color = light ? navy : creamBase.opacity(0.98)
        return Palette(
            top: Color(nsColor: top),
            bottom: Color(nsColor: bottom),
            ink: ink,
            inkSoft: light ? navy.opacity(0.62) : creamBase.opacity(0.62),
            glass: light ? Color.white.opacity(0.18) : Color(nsColor: top).opacity(0.28),
            accent: time == .night || cond == .storm ? gold : (light ? burgundy : Color(hex: 0xF2D9A8)),
            cream: light ? navy.opacity(0.85) : creamBase,
            stars: time == .night && (cond == .clear || cond == .partlyCloudy),
            isLight: light
        )
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(nsColor: .hex(hex))
    }
}

extension NSColor {
    static func hex(_ v: UInt32) -> NSColor {
        NSColor(srgbRed: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255,
                blue: CGFloat(v & 0xFF) / 255, alpha: 1)
    }
    func mix(_ o: NSColor, _ t: CGFloat) -> NSColor {
        let a = usingColorSpace(.sRGB)!, b = o.usingColorSpace(.sRGB)!
        return NSColor(srgbRed: a.redComponent + (b.redComponent - a.redComponent) * t,
                       green: a.greenComponent + (b.greenComponent - a.greenComponent) * t,
                       blue: a.blueComponent + (b.blueComponent - a.blueComponent) * t, alpha: 1)
    }
    var luminance: CGFloat {
        let c = usingColorSpace(.sRGB)!
        return 0.2126 * c.redComponent + 0.7152 * c.greenComponent + 0.0722 * c.blueComponent
    }
}
