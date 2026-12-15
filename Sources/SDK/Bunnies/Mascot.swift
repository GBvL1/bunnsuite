import SwiftUI

/// An app's mascot: which bunny and what it wears or holds. Every app has one: it is the app's logo in the store and sits
/// in the app's header (the rail keeps the plain `symbol`). Kept as names so the catalog JSON decodes on any core;
/// a name this core does not know is ignored. Since 1.5.
public struct Mascot: Codable, Hashable, Sendable {
    public var breed: String
    public var wear: [String]
    public init(breed: String = "white", wear: [String] = []) { self.breed = breed; self.wear = wear }

    /// The plain white bunny, for apps that name no mascot.
    public static let plain = Mascot()

    public var bunnyBreed: Breed { Self.breeds[breed] ?? .white }
    public var accessories: [BunnyAccessory] { wear.compactMap { Self.accessories[$0] } }

    private static let breeds: [String: Breed] = ["white": .white, "fawn": .fawn, "dutch": .dutch, "lop": .lop, "grey": .grey, "brown": .brown, "blackTan": .blackTan]
    private static let accessories: [String: BunnyAccessory] = [
        "umbrella": .umbrella, "scarf": .scarf, "boater": .boater, "sunglasses": .sunglasses, "earmuffs": .earmuffs, "beanie": .beanie,
        "mittens": .mittens, "rainHat": .rainHat, "boots": .boots, "snowball": .snowball, "cocoa": .cocoa, "iceCream": .iceCream,
        "lantern": .lantern, "kite": .kite, "tuxedo": .tuxedo, "santaHat": .santaHat, "candleCrown": .candleCrown,
        "partyHat": .partyHat, "wreath": .wreath, "calendar": .calendar, "alarmClock": .alarmClock, "ticket": .ticket, "loveLetter": .loveLetter, "basket": .basket]
}

/// The mascot bunny on its own, for an app's header. 100×120 aspect, like `BunnyView`. Since 1.5.
public struct BunnyMascot: View {
    public var mascot: Mascot
    public init(_ mascot: Mascot?) { self.mascot = mascot ?? .plain }
    public var body: some View { BunnyView(breed: mascot.bunnyBreed, wear: mascot.accessories) }
}

/// The app logo: the mascot on a rounded gradient tile. Since 1.5.
public struct BunnyLogo: View {
    public var mascot: Mascot
    public var colors: [Color]
    public var size: CGFloat
    public init(_ mascot: Mascot?, colors: [Color], size: CGFloat = 56) { self.mascot = mascot ?? .plain; self.colors = colors; self.size = size }
    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.23, style: .continuous)
        shape.fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay(alignment: .bottom) { BunnyMascot(mascot).frame(width: size * 0.9, height: size * 1.06).offset(y: size * 0.07) }
            .clipShape(shape)
            .overlay(shape.strokeBorder(.white.opacity(0.18), lineWidth: 0.5))
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}
