import SwiftUI

/// The theme a place should wear right now. `BUNN_PREVIEW=night-snow` forces one for design checks.
struct Mood: Equatable {
    var time: TimeOfDay
    var condition: Condition

    static let preview: Mood? = {
        let parts = (ProcessInfo.processInfo.environment["BUNN_PREVIEW"] ?? "").split(separator: "-").map(String.init)
        guard parts.count == 2, let t = TimeOfDay(rawValue: parts[0]), let c = Condition(rawValue: parts[1]) else { return nil }
        return Mood(time: t, condition: c)
    }()

    static func of(_ r: WeatherResult?) -> Mood {
        if let preview { return preview }
        guard let f = r?.forecast else { return Mood(time: TimeOfDay.at(Date(), sunrise: nil, sunset: nil), condition: .partlyCloudy) }
        var cal = Calendar.current; cal.timeZone = r!.timezone
        let today = f.daily.first { cal.isDateInToday($0.date) }
        return Mood(time: TimeOfDay.at(Date(), sunrise: today?.sunrise, sunset: today?.sunset), condition: f.current.condition)
    }

    var palette: Palette { .make(time, condition) }
    var isDay: Bool { time != .night }
}

func clock(_ d: Date?, _ tz: TimeZone, _ format: String = "HH:mm") -> String {
    guard let d else { return "–" }
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.timeZone = tz
    f.dateFormat = format
    return f.string(from: d)
}

extension Font {
    static func serif(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .serif)
    }
}

struct Hairline: View {
    var color: Color
    var body: some View { Rectangle().fill(color.opacity(0.14)).frame(height: 0.5) }
}

/// Glass card with a plain serif title.
struct Card<Content: View>: View {
    var title: String
    var symbol: String
    var palette: Palette
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(title, systemImage: symbol)
                .lineLimit(1).minimumScaleFactor(0.75)
                .font(.serif(13.5, .medium))
                .foregroundStyle(palette.inkSoft)
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background {
            let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
            shape.fill(.ultraThinMaterial.opacity(0.35))
            shape.fill(palette.glass)
            shape.strokeBorder(palette.ink.opacity(0.1), lineWidth: 0.5)
        }
        .environment(\.colorScheme, palette.isLight ? .light : .dark)
    }
}

/// The label for a pop-up menu, drawn as one of the suite's soft glass pills (the system menu button is a bare square).
struct BunnyMenuLabel: View {
    var text: String
    @Environment(\.bunnyInk) private var ink
    var body: some View {
        HStack(spacing: 6) {
            Text(text).lineLimit(1)
            Image(systemName: "chevron.up.chevron.down").font(.system(size: 8.5, weight: .bold)).opacity(0.7)
        }
        .font(.system(size: 13, weight: .semibold, design: .rounded))
        .foregroundStyle(ink.opacity(0.92))
        .padding(.horizontal, 12).padding(.vertical, 6)
        .background(Capsule().fill(ink.opacity(0.11)))
        .contentShape(Capsule())
    }
}
