import SwiftUI
import BunnSDK

/// `--skylines out.png` renders a few scenes for design review.
enum SkylineSheet {
    @MainActor static func render(to path: String) {
        let scenes: [CityScene] = [CityScene(style: .oldTown, sig: .paris), CityScene(style: .oldTown, sig: .london), CityScene(style: .modern, sig: .newYork), CityScene(style: .domes, sig: .moscow),
                               CityScene(style: .mosque, sig: .istanbul), CityScene(style: .pagoda, sig: nil), CityScene(style: .colonial, sig: nil), CityScene(style: .harbour, sig: .sydney),
                               CityScene(style: .mountain, sig: nil), CityScene(style: .classical, sig: .athens), CityScene(style: .modern, sig: .dubai), CityScene(style: .burrow, sig: nil)]
        let view = LazyVGrid(columns: Array(repeating: GridItem(.fixed(560), spacing: 10), count: 2), spacing: 10) {
            ForEach(0..<scenes.count, id: \.self) { SkylineArt(scene: scenes[$0], color: .white, opacity: 0.8).frame(width: 560, height: 200) }
        }
        .padding(10).background(Color(hex: 0x3C5A8A))
        let r = ImageRenderer(content: view)
        r.scale = 1
        guard let img = r.nsImage, let tiff = img.tiffRepresentation,
              let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { print("render failed"); return }
        try? png.write(to: URL(fileURLWithPath: path))
        print("wrote \(path)")
    }
}
