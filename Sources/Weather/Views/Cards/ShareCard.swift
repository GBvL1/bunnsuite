import SwiftUI
import BunnSDK

/// A forecast as a picture to share: the bunny in today's outfit, the place, the temperature and the verdict.
struct WeatherShareCard: View, Transferable {
    var place: String, temp: String, label: String, symbol: String, verdict: String, date: String
    var wear: [BunnyAccessory], breed: Breed, night: Bool

    var body: some View {
        let p = Palette.make(night ? .night : .day, .clear)
        ZStack {
            LinearGradient(colors: [p.top, p.bottom], startPoint: .top, endPoint: .bottom)
            HStack(spacing: 36) {
                BunnyView(breed: breed, pose: .sit, wear: wear).frame(width: 190, height: 228)
                VStack(alignment: .leading, spacing: 10) {
                    Text("Bunnweather").font(.serif(20, .medium)).foregroundStyle(Palette.gold)
                    Text(place).font(.serif(46, .semibold)).lineLimit(1).minimumScaleFactor(0.6)
                    HStack(spacing: 14) {
                        Text(temp).font(.serif(72, .light))
                        Label(label, systemImage: symbol).font(.serif(22)).symbolRenderingMode(.multicolor)
                    }
                    Text(verdict).font(.serif(22).italic()).lineLimit(2)
                    Text(date).font(.system(size: 14)).foregroundStyle(p.inkSoft)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 48)
        }
        .frame(width: 900, height: 420)
        .foregroundStyle(p.ink)
        .environment(\.colorScheme, p.isLight ? .light : .dark)
    }

    /// Drawn only when something actually takes the picture (a share target is chosen), not on every redraw.
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .png) { card in
            try await MainActor.run {
                let r = ImageRenderer(content: card)
                r.scale = 2
                guard let cg = r.cgImage, let png = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
                return png
            }
        }
    }
}
