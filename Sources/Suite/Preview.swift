import SwiftUI
import BunnSDK

/// `--bunnies out.png` renders every breed × pose for design review.
enum BunnySheet {
    @MainActor static func render(to path: String) {
        let poses: [(BunnyPose, [BunnyAccessory])] = [(.sit, []), (.leap, []), (.sleep, [.nightcap]), (.sit, [.umbrella, .boots]), (.sit, [.scarf, .earmuffs, .mittens, .snowball]), (.sit, [.scarf, .beanie, .cocoa]), (.sit, [.rainHat, .boots]), (.sit, [.boater, .sunglasses, .iceCream]), (.sit, [.scarf, .lantern]), (.sit, [.kite]), (.sit, [.santaHat]), (.sit, [.candleCrown]), (.sit, [.partyHat]), (.sit, [.wreath]), (.sit, [.calendar]), (.sit, [.alarmClock]), (.sit, [.ticket]), (.sit, [.loveLetter])]
        let view = VStack(spacing: 4) {
            // App logos from scripts/store/*.json (run from the repo root), at store size and small.
            HStack(spacing: 16) {
                ForEach(storeMascots(), id: \.0) { m in
                    VStack(spacing: 6) { BunnyLogo(m.1, colors: m.2, size: 128); BunnyLogo(m.1, colors: m.2, size: 40); BunnyMascot(m.1).frame(width: 34, height: 41) }
                }
            }.padding(.bottom, 12)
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

    /// `--logos dir` writes each app's store logo as `<id>.png` (256 px), for the README. Run from the repo root.
    @MainActor static func renderLogos(to dir: String) {
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        for m in storeMascots() {
            let r = ImageRenderer(content: BunnyLogo(m.1, colors: m.2, size: 128).padding(4)); r.scale = 2
            guard let t = r.nsImage?.tiffRepresentation, let png = NSBitmapImageRep(data: t)?.representation(using: .png, properties: [:]) else { continue }
            try? png.write(to: URL(fileURLWithPath: dir + "/" + m.0.replacingOccurrences(of: ".json", with: "") + ".png"))
        }
        print("wrote logos to \(dir)")
    }

    private static func storeMascots() -> [(String, Mascot?, [Color])] {
        let dir = URL(fileURLWithPath: "scripts/store")
        let files = ((try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension == "json" }.sorted { $0.path < $1.path }
        return files.compactMap { f in
            guard let d = try? Data(contentsOf: f), let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return nil }
            let mascot = (o["mascot"]).flatMap { try? JSONSerialization.data(withJSONObject: $0) }.flatMap { try? JSONDecoder().decode(Mascot.self, from: $0) }
            let tint = (o["tint"] as? [String])?.compactMap { UInt32($0, radix: 16) }.map { Color(hex: $0) } ?? [.gray, .black]
            return (f.lastPathComponent, mascot, tint)
        }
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
