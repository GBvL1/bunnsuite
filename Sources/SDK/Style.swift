import SwiftUI

public func clock(_ d: Date?, _ tz: TimeZone, _ format: String = "HH:mm") -> String {
    guard let d else { return "–" }
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.timeZone = tz
    f.dateFormat = format
    return f.string(from: d)
}

extension Font {
    public static func serif(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .serif)
    }
}

public struct Hairline: View {
    public var color: Color
    public var body: some View { Rectangle().fill(color.opacity(0.14)).frame(height: 0.5) }
    public init(color: Color) { self.color = color }
}

/// Glass card with a plain serif title.
public struct Card<Content: View>: View {
    public var title: String
    public var symbol: String
    public var palette: Palette
    public var content: Content

    public var body: some View {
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
    public init(title: String, symbol: String, palette: Palette, @ViewBuilder content: () -> Content) {
        self.title = title; self.symbol = symbol; self.palette = palette; self.content = content()
    }
}
