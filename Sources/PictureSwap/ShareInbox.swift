import SwiftUI
import WidgetKit

/// The partner's latest photo, shared by the Bunnshare tab and the menu bar (row and unread dot).
/// Checks when something asks (window shown, pop-up opened) and otherwise about hourly through a
/// system-scheduled activity, so macOS can batch it with other work. No timers of its own.
@MainActor @Observable
final class ShareInbox {
    static let shared = ShareInbox()
    private(set) var theirs: SharedPhoto?
    private(set) var theirImage: NSImage?
    private(set) var unread = false
    @ObservationIgnored private var lastFetch = Date.distantPast
    @ObservationIgnored private var scheduler: NSBackgroundActivityScheduler?

    /// Looks for a new photo; at most every 5 minutes unless forced.
    func refresh(force: Bool = false) async {
        guard Pairing.code != nil, let partner = Pairing.partner else { reset(); return }
        startScheduler()
        guard force || Date().timeIntervalSince(lastFetch) > 300 else { return }
        lastFetch = Date()
        switch await Pairing.fetch(who: partner) {
        case .photo(let p):
            let changed = p.sent != theirs?.sent
            theirs = p
            theirImage = NSImage(data: p.jpeg)
            if !p.name.isEmpty { Pairing.partnerName = p.name }
            if let z = p.zone, TimeZone(identifier: z) != nil { Pairing.partnerZone = z; ClockStore.shared.publish() }
            if changed { WidgetCenter.shared.reloadAllTimelines() } // the widget may still show an older one
            unread = p.sent != nil && p.sent != Pairing.seenSent
        case .none:
            theirs = nil; theirImage = nil; unread = false
        case .offline:
            break
        }
    }

    /// Seals `packed` with the pairing key and puts it in my slot on the server, which only ever sees the sealed bytes.
    nonisolated static func upload(_ packed: Data) async throws {
        guard let secrets = await Task.detached(operation: { Pairing.current() }).value, let me = Pairing.me else { throw PictureSwapUploadError(message: "Not connected.") }
        var req = URLRequest(url: Pairing.url(room: secrets.room, "who=\(me)"))
        req.httpMethod = "PUT"
        req.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        let sealed = try Pairing.encrypt(packed, with: secrets.key) // the server only ever sees this
        let (body, resp) = try await URLSession.shared.upload(for: req, from: sealed)
        guard (resp as? HTTPURLResponse)?.statusCode == 200 else {
            throw PictureSwapUploadError(message: String(data: body, encoding: .utf8) ?? "server error")
        }
    }

    /// The user is looking at the photo.
    func markSeen() {
        Pairing.seenSent = theirs?.sent
        unread = false
    }

    func reset() {
        theirs = nil; theirImage = nil; unread = false; lastFetch = .distantPast
        scheduler?.invalidate(); scheduler = nil
    }

    private func startScheduler() {
        guard scheduler == nil else { return }
        let s = NSBackgroundActivityScheduler(identifier: "app.bunnsuite.inbox")
        s.repeats = true
        s.interval = 3600
        s.tolerance = 900
        s.qualityOfService = .utility
        s.schedule { done in
            Task { @MainActor in
                await ShareInbox.shared.refresh(force: true)
                done(.finished)
            }
        }
        scheduler = s
    }
}

/// One quiet row in the shared menu bar pop-up: their latest photo. Click opens the Bunnshare tab.
struct SharePeekRow: View {
    var palette: Palette
    @Environment(\.openWindow) private var openWindow
    @AppStorage(SuiteApp.key) private var app = SuiteApp.weather.rawValue

    var body: some View {
        let inbox = ShareInbox.shared
        if Pairing.code != nil, let image = inbox.theirImage, let their = inbox.theirs {
            Button {
                app = SuiteApp.pictureSwap.rawValue
                openWindow(id: "main")
                NSApp.activate(ignoringOtherApps: true)
                NSWorkspace.shared.open(URL(string: "bunnsuite://pictureSwap")!) // also leaves Settings if it was open
                inbox.markSeen()
            } label: {
                HStack(spacing: 10) {
                    Image(nsImage: image).resizable().scaledToFill().frame(width: 36, height: 36)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    VStack(alignment: .leading, spacing: 1) {
                        let who = [their.name.isEmpty ? nil : their.name, their.sent.map { $0.formatted(.relative(presentation: .named)) }].compactMap { $0 }.joined(separator: " · ")
                        HStack(spacing: 5) {
                            Text(who.isEmpty ? "New photo" : who).font(.callout.weight(.medium))
                            if inbox.unread { Circle().fill(Palette.gold).frame(width: 6, height: 6).accessibilityLabel("New") }
                        }
                        if !their.note.isEmpty { Text(their.note).font(.caption).foregroundStyle(palette.inkSoft).lineLimit(1) }
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.caption2).foregroundStyle(palette.inkSoft)
                }
                .padding(8)
                .background(palette.glass, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Photo from \(their.name.isEmpty ? "your partner" : their.name). Open Bunnshare.")
        }
    }
}
