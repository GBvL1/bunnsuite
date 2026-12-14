import SwiftUI
import BunnSDK

/// `--bunnies out.png` renders every breed × pose for design review.
enum BunnySheet {
    @MainActor static func render(to path: String) {
        let poses: [(BunnyPose, [BunnyAccessory])] = [(.sit, []), (.leap, []), (.sleep, [.nightcap]), (.sit, [.umbrella, .boots]), (.sit, [.scarf, .earmuffs, .mittens, .snowball]), (.sit, [.scarf, .beanie, .cocoa]), (.sit, [.rainHat, .boots]), (.sit, [.boater, .sunglasses, .iceCream]), (.sit, [.scarf, .lantern]), (.sit, [.kite]), (.sit, [.santaHat]), (.sit, [.candleCrown]), (.sit, [.partyHat]), (.sit, [.wreath])]
        let view = VStack(spacing: 4) {
            ForEach(Breed.allCases, id: \.self) { b in
                HStack(spacing: 4) {
                    ForEach(0..<poses.count, id: \.self) { i in
                        BunnyView(breed: b, pose: poses[i].0, wear: poses[i].1).frame(width: 150, height: 180)
                    }
                    ForEach([0.5, 1], id: \.self) { d in
                        BunnyView(breed: b, earDroop: d).frame(width: 150, height: 180)
                    }
                }
            }
        }
        .padding(20)
        .background(Color(hex: 0xF6E3DC))
        let r = ImageRenderer(content: view)
        r.scale = 1
        guard let img = r.nsImage, let tiff = img.tiffRepresentation,
              let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { print("render failed"); return }
        try? png.write(to: URL(fileURLWithPath: path))
        print("wrote \(path)")
    }
}

/// `--icon out.png` renders the 1024 px Bunnsuite icon (tuxedo bunny); `--icon-legacy` renders the old
/// Bunnweather one (sunset, scarf). bundle.sh turns the PNG into AppIcon.icns.
enum AppIcon {
    @MainActor static func render(to path: String, legacy: Bool = false) {
        let view = ZStack {
            RoundedRectangle(cornerRadius: 185, style: .continuous)
                .fill(legacy
                      ? LinearGradient(colors: [Color(hex: 0x2A2450), Color(hex: 0xC66F5B), Color(hex: 0xF0C9A0)], startPoint: .top, endPoint: .bottom)
                      : LinearGradient(colors: [Color(hex: 0x17213A), Color(hex: 0x3B3F73), Color(hex: 0x8E7CC3)], startPoint: .top, endPoint: .bottom))
            if legacy {
                Circle().fill(Palette.creamBase.opacity(0.9)).frame(width: 110, height: 110).offset(x: 225, y: -250)
            } else {
                Circle().fill(Palette.gold.opacity(0.9)).frame(width: 96, height: 96).offset(x: 235, y: -250)
            }
            BunnyView(breed: .white, wear: legacy ? [.scarf] : [.tuxedo]).frame(width: 600, height: 720).offset(y: -4)
        }
        .frame(width: 824, height: 824)
        .clipShape(RoundedRectangle(cornerRadius: 185, style: .continuous))
        .frame(width: 1024, height: 1024)
        let r = ImageRenderer(content: view)
        r.scale = 1
        guard let cg = r.cgImage, let png = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:]) else {
            print("icon render failed"); exit(1)
        }
        do { try png.write(to: URL(fileURLWithPath: path)) } catch { print(error); exit(1) }
    }
}

/// `BUNN_SNAPSHOT=out.png` (optional `BUNN_HEIGHT`) saves the window to a PNG and quits. For design checks.
enum Snapshot {
    static let wantsDay = ProcessInfo.processInfo.environment["BUNN_DAY"] != nil

    static func scheduleIfAsked() {
        let env = ProcessInfo.processInfo.environment
        guard let path = env["BUNN_SNAPSHOT"] else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            if let h = env["BUNN_HEIGHT"].flatMap(Double.init), let w = NSApp.windows.first(where: { $0.title == "Bunnsuite" }) {
                w.setContentSize(NSSize(width: 1180, height: h))
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) {
            let main = NSApp.windows.first { $0.title == "Bunnsuite" }
            guard let v = main?.contentView,
                  let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { exit(1) }
            v.cacheDisplay(in: v.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
            exit(0)
        }
    }
}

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
