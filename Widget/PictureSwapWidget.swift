import SwiftUI
import WidgetKit
import ImageIO

struct PhotoEntry: TimelineEntry {
    let date: Date
    let image: CGImage?
}

struct PhotoProvider: TimelineProvider {
    // Last good download, so the widget keeps showing a photo when offline.
    private var cacheURL: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("partner.jpg")
    }

    func placeholder(in context: Context) -> PhotoEntry { PhotoEntry(date: .now, image: nil) }

    func getSnapshot(in context: Context, completion: @escaping (PhotoEntry) -> Void) {
        completion(PhotoEntry(date: .now, image: load(cacheURL)))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<PhotoEntry>) -> Void) {
        Task {
            await download()
            let entry = PhotoEntry(date: .now, image: load(cacheURL))
            // shortcut: macOS treats .after as a hint; refreshes land roughly hourly, not on the minute.
            completion(Timeline(entries: [entry], policy: .after(.now.addingTimeInterval(3600))))
        }
    }

    private func download() async {
        guard let code = Pairing.code, let partner = Pairing.partner else {
            try? FileManager.default.removeItem(at: cacheURL) // not connected (or disconnected)
            return
        }
        let secrets = Pairing.secrets(for: code)
        guard let (data, resp) = try? await URLSession.shared.data(from: Pairing.url(room: secrets.room, "who=\(partner)")),
              let status = (resp as? HTTPURLResponse)?.statusCode else { return } // offline: keep the cached photo
        if status == 200, let jpeg = try? Pairing.decrypt(data, with: secrets.key) {
            try? jpeg.write(to: cacheURL, options: .atomic)
        } else if status == 404 {
            try? FileManager.default.removeItem(at: cacheURL) // expired, or never sent
        }
    }

    private func load(_ url: URL) -> CGImage? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return downsample(src, maxPixels: 800) // widgets have a small memory limit
    }
}

struct PhotoView: View {
    let entry: PhotoEntry

    var body: some View {
        Group {
            if entry.image == nil {
                Text(Pairing.code == nil ? "Open PictureSwap to connect" : "No photo yet").font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center).padding()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .containerBackground(for: .widget) {
            if let image = entry.image {
                Image(decorative: image, scale: 1).resizable().scaledToFill()
            } else {
                Color.gray.opacity(0.15)
            }
        }
    }
}

struct PartnerPhotoWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "PartnerPhoto", provider: PhotoProvider()) { PhotoView(entry: $0) }
            .configurationDisplayName("Their Photo")
            .description("Your partner's latest photo, refreshed every hour.")
            .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
            .contentMarginsDisabled()
    }
}
