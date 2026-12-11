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
    @Environment(\.widgetFamily) private var family

    var body: some View {
        Group {
            if entry.image == nil { placeholder }
            else if family == .systemMedium { medium }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .bottomLeading) { if family != .systemMedium { caption } }
        .containerBackground(for: .widget) {
            if let image = entry.image, family != .systemMedium {
                Image(decorative: image, scale: 1).resizable().scaledToFill()
            } else {
                LinearGradient(colors: [Color(red: 0.09, green: 0.13, blue: 0.23), Color(red: 0.20, green: 0.22, blue: 0.40)], startPoint: .top, endPoint: .bottom)
            }
        }
    }

    /// The bunny the app saves for the weather widgets, with a line saying what is missing.
    private var placeholder: some View {
        VStack(spacing: 6) {
            if let bunny = NSImage(contentsOf: WidgetFeed.bunny) {
                Image(nsImage: bunny).resizable().scaledToFit().frame(height: 56).accessibilityHidden(true)
            }
            Text(Pairing.code == nil ? "Open Bunnshare to connect" : "No photo yet")
                .font(.system(size: 12, weight: .medium, design: .serif)).foregroundStyle(.white.opacity(0.85)).multilineTextAlignment(.center)
        }
        .padding()
    }

    /// Medium: the photo on the left, who and when (and the note) on the right.
    private var medium: some View {
        HStack(spacing: 14) {
            if let image = entry.image {
                Image(decorative: image, scale: 1).resizable().scaledToFill()
                    .frame(width: 118, height: 118).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            VStack(alignment: .leading, spacing: 4) {
                if !entry.name.isEmpty { Text(entry.name).font(.system(size: 16, weight: .semibold, design: .serif)) }
                sentText.font(.caption).opacity(0.75)
                if !entry.note.isEmpty { Text(entry.note).font(.system(size: 14, design: .serif)).lineLimit(4).padding(.top, 2) }
            }
            .foregroundStyle(.white)
            Spacer(minLength: 0)
        }
        .padding(14)
    }

    @ViewBuilder private var sentText: some View {
        if let sent = entry.sent { Text(sent, style: .relative) + Text(" ago") }
    }

    @ViewBuilder private var caption: some View {
        if entry.image != nil, !entry.name.isEmpty || !entry.note.isEmpty || entry.sent != nil {
            VStack(alignment: .leading, spacing: 1) {
                if !entry.note.isEmpty { Text(entry.note).font(.callout.weight(.medium)).lineLimit(2) }
                HStack(spacing: 0) {
                    if !entry.name.isEmpty { Text(entry.name + (entry.sent == nil ? "" : " · ")) }
                    sentText
                }
                .font(.caption2).opacity(0.85)
            }
            .foregroundStyle(.white)
            .padding(10).frame(maxWidth: .infinity, alignment: .leading)
            .background(LinearGradient(colors: [.clear, .black.opacity(0.55)], startPoint: .top, endPoint: .bottom))
        }
    }
}

struct PartnerPhotoWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "PartnerPhoto", provider: PhotoProvider()) { PhotoView(entry: $0).widgetURL(URL(string: "bunnsuite://pictureSwap")) }
            .configurationDisplayName("Their Photo")
            .description("Your partner's latest photo, refreshed every hour.")
            .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
            .contentMarginsDisabled()
    }
}
