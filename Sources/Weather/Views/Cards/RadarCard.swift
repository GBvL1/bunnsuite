import SwiftUI
import AppKit
import BunnSDK

enum Radar {
    /// MET Norway's "nordic" map: Scandinavia, Finland, Denmark and the Baltic coast.
    static func covers(_ p: Place) -> Bool { (54...71.5).contains(p.lat) && (3...31).contains(p.lon) }

    /// An animated GIF of the last three hours, or one still for reduced motion.
    static func url(animated: Bool) -> URL {
        URL(string: "https://api.met.no/weatherapi/radar/2.0/?area=nordic&type=5level_reflectivity&content=\(animated ? "animation" : "image")")!
    }
}

/// An NSImageView, because SwiftUI's Image does not animate GIFs. Wrapped so the 659x761 picture
/// does not impose its own size on the layout.
private final class ImageHolder: NSView {
    let imageView = NSImageView()
    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: NSView.noIntrinsicMetric) }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = 10
        layer?.masksToBounds = true
        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.imageAlignment = .alignCenter
        imageView.frame = bounds
        imageView.autoresizingMask = [.width, .height]
        imageView.setContentCompressionResistancePriority(.init(1), for: .horizontal)
        imageView.setContentCompressionResistancePriority(.init(1), for: .vertical)
        addSubview(imageView)
    }
    required init?(coder: NSCoder) { fatalError() }
}

private struct AnimatedImage: NSViewRepresentable {
    var image: NSImage?
    var playing: Bool

    func makeNSView(context: Context) -> ImageHolder { ImageHolder(frame: .zero) }

    func updateNSView(_ v: ImageHolder, context: Context) {
        if v.imageView.image !== image { v.imageView.image = image }
        v.imageView.animates = playing
    }
}

/// Nordic rain radar. Closed until asked for, so nothing is downloaded for people who never look.
struct RadarCard: View {
    var palette: Palette
    @AppStorage("radarOpen", store: WeatherData.store) private var open = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var image: NSImage?
    @State private var failed = false
    @State private var playing = true

    var body: some View {
        Card(title: "Rain radar · Nordic countries", symbol: "dot.radiowaves.left.and.right", palette: palette) {
            if open { shown } else { closed }
        }
        .fixedSize(horizontal: false, vertical: true)
        // Re-fetches every ten minutes while open; MET updates the picture every five.
        .task(id: open) {
            guard open else { return }
            while !Task.isCancelled {
                await load()
                try? await Task.sleep(for: .seconds(600))
            }
        }
    }

    private var closed: some View {
        HStack {
            Text("The last three hours of radar over Scandinavia, from MET Norway.")
                .font(.system(size: 12.5)).foregroundStyle(palette.inkSoft)
            Spacer()
            Button("Show radar") { open = true }.buttonStyle(BunnyButtonStyle(prominent: true))
        }
    }

    private var shown: some View {
        HStack(alignment: .top, spacing: 22) {
            Group {
                if let image {
                    AnimatedImage(image: image, playing: playing && !reduceMotion)
                } else {
                    RoundedRectangle(cornerRadius: 10).fill(palette.ink.opacity(0.06))
                        .overlay { if failed { Text("No radar right now.").font(.system(size: 12)).foregroundStyle(palette.inkSoft) } else { ProgressView() } }
                }
            }
            .frame(width: 300, height: 346)
            .clipped()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Rain radar over the Nordic countries, last three hours")
            .accessibilityAddTraits(.isImage)

            VStack(alignment: .leading, spacing: 10) {
                Text("Light green is light rain, yellow and orange heavier, red heavy. Frames are about five minutes apart and the loop ends with now.")
                    .font(.system(size: 12.5)).foregroundStyle(palette.ink).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 10) {
                    if !reduceMotion {
                        Button(playing ? "Pause" : "Play", systemImage: playing ? "pause.fill" : "play.fill") { playing.toggle() }.buttonStyle(BunnyButtonStyle())
                    }
                    Button("Hide radar") { open = false; image = nil }.buttonStyle(BunnyButtonStyle())
                }
                Spacer(minLength: 0)
                Text("Radar: MET Norway, CC BY 4.0").font(.system(size: 11)).foregroundStyle(palette.inkSoft)
            }
        }
        .foregroundStyle(palette.ink)
    }

    private func load() async {
        do {
            let data = try await HTTP.data(Radar.url(animated: !reduceMotion))
            guard let img = NSImage(data: data) else { throw ProviderError.badData }
            image = img; failed = false
        } catch {
            if image == nil { failed = true }   // keep the old picture if a refresh fails
        }
    }
}
