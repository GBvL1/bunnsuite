import SwiftUI
import WidgetKit
import ImageIO

struct PhotoEntry: TimelineEntry {
    let date: Date
    let image: CGImage?
    var name = ""
    var note = ""
    var sent: Date?
}

struct PhotoProvider: TimelineProvider {
    // Last good download, so the widget keeps showing a photo when offline.
    private var cacheURL: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("partner.bun")
    }

    func placeholder(in context: Context) -> PhotoEntry { PhotoEntry(date: .now, image: nil) }

    func getSnapshot(in context: Context, completion: @escaping (PhotoEntry) -> Void) {
        completion(entry())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<PhotoEntry>) -> Void) {
        Task {
            await download()
            let entry = entry()
            // shortcut: macOS treats .after as a hint; refreshes land roughly hourly, not on the minute.
            completion(Timeline(entries: [entry], policy: .after(.now.addingTimeInterval(3600))))
        }
    }

    private func entry() -> PhotoEntry {
        guard let data = try? Data(contentsOf: cacheURL), let photo = SharedPhoto.unpack(data) else { return PhotoEntry(date: .now, image: nil) }
        return PhotoEntry(date: .now, image: load(photo.jpeg), name: photo.name, note: photo.note, sent: photo.sent)
    }

    private func download() async {
        try? FileManager.default.removeItem(at: cacheURL.deletingLastPathComponent().appendingPathComponent("partner.jpg")) // pre-notes cache
        guard let partner = Pairing.partner, Pairing.code != nil else {
            try? FileManager.default.removeItem(at: cacheURL) // not connected (or disconnected)
            return
        }
        switch await Pairing.fetch(who: partner) {
        case .photo(let photo): try? photo.pack().write(to: cacheURL, options: .atomic)
        case .none: try? FileManager.default.removeItem(at: cacheURL) // expired, or never sent
        case .offline: break // keep the cached photo
        }
    }

    private func load(_ jpeg: Data) -> CGImage? {
        guard let src = CGImageSourceCreateWithData(jpeg as CFData, nil) else { return nil }
        return downsample(src, maxPixels: 800) // widgets have a small memory limit
    }
}

struct PhotoView: View {
    let entry: PhotoEntry

    var body: some View {
        Group {
            if entry.image == nil {
                Text(Pairing.code == nil ? "Open Bunnshare to connect" : "No photo yet").font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center).padding()
            }
        }
        .overlay(alignment: .bottomLeading) { caption }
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

extension PhotoView {
    @ViewBuilder var caption: some View {
        let who = [entry.name, entry.sent.map { $0.formatted(.relative(presentation: .numeric, unitsStyle: .abbreviated)) }].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
        if entry.image != nil, !who.isEmpty || !entry.note.isEmpty {
            VStack(alignment: .leading, spacing: 1) {
                if !entry.note.isEmpty { Text(entry.note).font(.callout.weight(.medium)).lineLimit(2) }
                if !who.isEmpty { Text(who).font(.caption2).opacity(0.85) }
            }
            .foregroundStyle(.white)
            .padding(10).frame(maxWidth: .infinity, alignment: .leading)
            .background(LinearGradient(colors: [.clear, .black.opacity(0.55)], startPoint: .top, endPoint: .bottom))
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
