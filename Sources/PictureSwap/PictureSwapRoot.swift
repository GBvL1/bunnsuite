import SwiftUI
import WidgetKit
import UniformTypeIdentifiers

struct PictureSwapUploadError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

// A class instead of @State: SwiftUI's @State macro plugin ships only with full Xcode.
final class PictureSwapModel: ObservableObject {
    @Published var code = Pairing.code
    @Published var typed = ""
    @Published var pairError: String?
    @Published var justCreated = false
    @Published var pairing = false
    @Published var image: NSImage?          // what I last sent
    @Published var status = ""
    @Published var busy = false
    @Published var note = ""
    @Published var picked: Data?            // a photo chosen but not sent yet
    @Published var pickedImage: NSImage?
    @Published var lastSent: Date?
    @Published var name = Pairing.myName { didSet { Pairing.myName = name } }

    /// Looks for a new photo from the partner (through the shared inbox) and, once, mine, to show what I sent.
    @MainActor func refresh(force: Bool = false) async {
        guard code != nil else { return }
        await ShareInbox.shared.refresh(force: force)
        if image == nil, let me = Pairing.me, case .photo(let mine) = await Pairing.fetch(who: me) {
            image = NSImage(data: mine.jpeg); lastSent = mine.sent
        }
    }

    @MainActor func create() async {
        await pair(code: Pairing.newCode(), me: "a", action: "create", method: "POST")
    }

    @MainActor func join() async {
        guard let code = Pairing.normalize(typed) else {
            pairError = "Codes are 10 letters and numbers, like K7QM4-ZP2RX."
            return
        }
        await pair(code: code, me: "b", action: "check", method: "GET")
    }

    @MainActor func disconnect() {
        Pairing.clear()
        code = nil
        image = nil
        justCreated = false
        ShareInbox.shared.reset()
        picked = nil; pickedImage = nil; lastSent = nil
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// Registers (creator) or looks up (joiner) the room on the server, then saves the code.
    @MainActor private func pair(code: String, me: String, action: String, method: String) async {
        pairing = true
        defer { pairing = false }
        pairError = nil
        let secrets = await Task.detached { Pairing.secrets(for: code) }.value
        var req = URLRequest(url: Pairing.url(room: secrets.room, "action=\(action)"))
        req.httpMethod = method
        do {
            let (body, resp) = try await URLSession.shared.data(for: req)
            switch (resp as? HTTPURLResponse)?.statusCode {
            case 200:
                Pairing.save(code: code, me: me, secrets: secrets)
                self.code = code
                justCreated = me == "a"
                typed = ""
                WidgetCenter.shared.reloadAllTimelines() // widget picks up the code right away
            case 404:
                pairError = "No one has created that code. Check it for typos."
            default:
                pairError = String(data: body, encoding: .utf8) ?? "Something went wrong."
            }
        } catch {
            pairError = "Couldn't reach the server: \(error.localizedDescription)"
        }
    }
}

struct PictureSwapRoot: View {
    @StateObject private var model = PictureSwapModel()
    private let inbox = ShareInbox.shared
    @Environment(SuiteVisibility.self) private var visibility
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var confirmDisconnect = false
    @State private var copied = false
    @State private var targeted = false
    @State private var hop = false
    private let pal = Palette.make(.night, .clear)
    private var spring: Animation? { reduce ? .easeOut(duration: 0.12) : .spring(duration: 0.38, bounce: 0.3) }
    private var partnerName: String? { inbox.theirs?.name.nonEmpty ?? Pairing.partnerName }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            if let code = model.code {
                ScrollView { connected(code: code).frame(maxWidth: 900).frame(maxWidth: .infinity) }.scrollIndicators(.never)
            } else {
                pairCard.frame(maxWidth: .infinity)
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, 24).padding(.top, 34).padding(.bottom, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(LinearGradient(colors: [pal.top, pal.bottom], startPoint: .top, endPoint: .bottom))
        .foregroundStyle(pal.ink)
        .environment(\.colorScheme, .dark)
        .animation(spring, value: model.pickedImage != nil)
        .animation(spring, value: model.code != nil)
        // Looks for a new photo whenever the window becomes visible; no timer.
        .task(id: visibility.visible) { if visibility.visible { await model.refresh(); inbox.markSeen() } }
        .onChange(of: inbox.theirs?.sent) { _, _ in if visibility.visible { inbox.markSeen() } }
        .confirmationDialog("Disconnect from \(partnerName ?? "your partner")?", isPresented: $confirmDisconnect) {
            Button("Disconnect", role: .destructive, action: model.disconnect)
        } message: {
            Text("This Mac forgets the code. You'll need the code again to reconnect.")
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 12) {
            BunnyView().frame(width: 28, height: 34)
            Text(SuiteApp.pictureSwap.title).font(.serif(26, .semibold))
            Spacer()
            if model.code != nil {
                HStack(spacing: 6) {
                    Image(systemName: partnerName == nil ? "checkmark.circle.fill" : "heart.fill").foregroundStyle(Palette.gold)
                    Text(partnerName.map { "With \($0)" } ?? "Connected")
                }
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(Capsule().fill(Color.white.opacity(0.09)))
            }
        }
    }

    // MARK: Connected

    private func connected(code: String) -> some View {
        VStack(spacing: 14) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 14) { fromCard.frame(minWidth: 300); sendCard.frame(minWidth: 300) }
                VStack(spacing: 14) { fromCard; sendCard }
            }
            pairCard(code: code)
        }
        .padding(.bottom, 4)
    }

    /// A square that crops its content, used for every photo.
    private func square<C: View>(radius: CGFloat = 14, @ViewBuilder _ content: () -> C) -> some View {
        Color.white.opacity(0.06).aspectRatio(1, contentMode: .fit)
            .overlay { content() }
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }

    private var fromCard: some View {
        Card(title: partnerName.map { "From \($0)" } ?? "From your partner", symbol: "heart", palette: pal) {
            square {
                if let image = inbox.theirImage {
                    Image(nsImage: image).resizable().scaledToFill().transition(.opacity)
                } else {
                    VStack(spacing: 8) {
                        BunnyView(pose: .sit).frame(width: 90, height: 108).opacity(0.85)
                        Text("No photo from \(partnerName ?? "your partner") yet").font(.serif(15)).foregroundStyle(pal.inkSoft)
                    }
                }
            }
            .overlay(alignment: .bottomLeading) { theirCaption }
            .accessibilityLabel("Photo from \(partnerName ?? "your partner")")
            .animation(spring, value: inbox.theirImage != nil)
        }
    }

    @ViewBuilder private var theirCaption: some View {
        if inbox.theirImage != nil, let their = inbox.theirs {
            let who = [partnerName, their.sent.map { $0.formatted(.relative(presentation: .named)) }].compactMap { $0 }.joined(separator: " · ")
            VStack(alignment: .leading, spacing: 2) {
                if !their.note.isEmpty { Text(their.note).font(.serif(17, .medium)).lineLimit(3) }
                if !who.isEmpty { Text(who).font(.system(size: 12, weight: .medium, design: .rounded)).opacity(0.85) }
            }
            .foregroundStyle(.white)
            .padding(14).frame(maxWidth: .infinity, alignment: .leading)
            .background(LinearGradient(colors: [.clear, .black.opacity(0.6)], startPoint: .top, endPoint: .bottom))
        }
    }

    private var sendCard: some View {
        Card(title: "Send a photo", symbol: "paperplane", palette: pal) {
            Group {
                if let preview = model.pickedImage { previewView(preview) } else { dropZone }
            }
            .transition(.opacity.combined(with: .scale(scale: 0.97)))
            if let image = model.image {
                let sent = model.lastSent ?? .now
                HStack(spacing: 10) {
                    Image(nsImage: image).resizable().scaledToFill().frame(width: 40, height: 40)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    VStack(alignment: .leading, spacing: 1) {
                        Text("You sent this \(sent.formatted(.relative(presentation: .named)))").font(.system(size: 12, weight: .medium, design: .rounded))
                        if !model.status.isEmpty { Text(model.status).font(.caption).foregroundStyle(pal.inkSoft) }
                    }
                }
                .transition(.opacity.combined(with: .move(edge: .bottom)))
            } else if !model.status.isEmpty {
                Text(model.status).font(.caption).foregroundStyle(pal.inkSoft)
            }
        }
    }

    private var dropZone: some View {
        square {
            VStack(spacing: 12) {
                BunnyView(pose: .sit, earTwitch: targeted ? 1 : 0).frame(width: 80, height: 96)
                    .offset(y: hop ? -16 : 0)
                    .animation(reduce ? nil : .spring(duration: 0.35, bounce: 0.55), value: hop)
                Text(targeted ? "Let go to pick it" : "Drop a photo here").font(.serif(16, .medium))
                HStack(spacing: 8) {
                    Button("Choose…", action: choose).keyboardShortcut("o")
                    Button("Paste", action: paste).keyboardShortcut("v", modifiers: [.command, .shift])
                }
                .buttonStyle(BunnyButtonStyle())
            }
        }
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(targeted ? Palette.gold : Color.white.opacity(0.18), style: StrokeStyle(lineWidth: targeted ? 2 : 1.5, dash: targeted ? [] : [6, 5]))
        }
        .scaleEffect(targeted && !reduce ? 1.02 : 1)
        .animation(spring, value: targeted)
        .onDrop(of: [.fileURL], isTargeted: $targeted) { providers in
            _ = providers.first?.loadObject(ofClass: URL.self) { url, _ in
                if let url { Task { @MainActor in await pick { try jpegData(from: url, maxPixels: 1200) } } }
            }
            return true
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Drop a photo to send")
    }

    private func previewView(_ image: NSImage) -> some View {
        VStack(spacing: 12) {
            square { Image(nsImage: image).resizable().scaledToFill() }
                .accessibilityLabel("Photo ready to send")
            BunnyField(placeholder: "Add a note (optional)", text: $model.note, onSubmit: { Task { await sendPicked() } })
                .onChange(of: model.note) { _, new in if new.count > SharedPhoto.maxNote { model.note = String(new.prefix(SharedPhoto.maxNote)) } }
            HStack {
                Button("Cancel") { model.picked = nil; model.pickedImage = nil }.buttonStyle(BunnyButtonStyle())
                Spacer()
                Button { Task { await sendPicked() } } label: {
                    HStack(spacing: 6) {
                        if model.busy { ProgressView().controlSize(.small).tint(Palette.navy) } else { Image(systemName: "paperplane.fill") }
                        Text(model.busy ? "Sending…" : "Send")
                    }
                }
                .buttonStyle(BunnyButtonStyle(prominent: true))
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(model.busy)
            }
        }
    }

    // MARK: You & your pair

    private func pairCard(code: String) -> some View {
        Card(title: partnerName.map { "You & \($0)" } ?? "You & your partner", symbol: "person.2", palette: pal) {
            if model.justCreated {
                Text("Send this code to your partner so they can connect.").font(.callout).foregroundStyle(pal.inkSoft)
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) { nameField; Spacer(minLength: 8); codeChip(code); copyButton(code); disconnectButton }
                VStack(alignment: .leading, spacing: 10) { nameField; HStack(spacing: 10) { codeChip(code); copyButton(code); Spacer(); disconnectButton } }
            }
        }
    }

    private var nameField: some View {
        BunnyField(placeholder: "Your name", text: $model.name).frame(width: 190)
            .accessibilityLabel("Your name, shown to your partner")
    }

    private func codeChip(_ code: String) -> some View {
        Text(Pairing.display(code)).font(.system(size: 15, weight: .semibold, design: .monospaced)).textSelection(.enabled)
            .padding(.horizontal, 12).padding(.vertical, 7)
            .background(Capsule().fill(Color.white.opacity(0.07)))
    }

    private func copyButton(_ code: String) -> some View {
        Button {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(Pairing.display(code), forType: .string)
            withAnimation(spring) { copied = true }
            Task { try? await Task.sleep(for: .seconds(2)); withAnimation(spring) { copied = false } }
        } label: {
            Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc").contentTransition(.opacity)
        }
        .buttonStyle(BunnyButtonStyle())
    }

    private var disconnectButton: some View {
        Button("Disconnect") { confirmDisconnect = true }.buttonStyle(BunnyButtonStyle(destructive: true))
    }

    // MARK: Pairing

    private var pairCard: some View {
        Card(title: "Connect with your partner", symbol: "link", palette: pal) {
            VStack(spacing: 14) {
                BunnyView(pose: .sit).frame(width: 70, height: 84).padding(.top, 2)
                BunnyField(placeholder: "Your name (they will see it)", text: $model.name, centered: true)
                Button("Create a code") { Task { await model.create() } }
                    .buttonStyle(BunnyButtonStyle(prominent: true)).disabled(model.pairing)
                Text("Then send the code to your partner.").font(.caption).foregroundStyle(pal.inkSoft)
                HStack { line; Text("or").font(.caption).foregroundStyle(pal.inkSoft); line }
                BunnyField(placeholder: "Enter their code", text: $model.typed, mono: true, centered: true, onSubmit: { Task { await model.join() } })
                Button("Connect") { Task { await model.join() } }
                    .buttonStyle(BunnyButtonStyle())
                    .disabled(model.pairing || model.typed.trimmingCharacters(in: .whitespaces).isEmpty)
                if model.pairing { ProgressView().controlSize(.small) }
                if let error = model.pairError { Text(error).font(.caption).foregroundStyle(Color(hex: 0xFF9C94)).multilineTextAlignment(.center) }
            }
            .frame(maxWidth: .infinity)
        }
        .frame(width: 380)
    }

    private var line: some View { Rectangle().fill(Color.white.opacity(0.14)).frame(height: 1) }

    // MARK: Picking and sending

    private func choose() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        if panel.runModal() == .OK, let url = panel.url {
            Task { await pick { try jpegData(from: url, maxPixels: 1200) } }
        }
    }

    private func paste() {
        let pb = NSPasteboard.general
        if let url = (pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL])?.first {
            Task { await pick { try jpegData(from: url, maxPixels: 1200) } }
        } else if let data = pb.data(forType: .tiff) ?? pb.data(forType: .png) {
            Task { await pick { try jpegData(from: data, maxPixels: 1200) } }
        } else {
            model.status = "No image on the clipboard."
        }
    }

    /// Shows the chosen photo with the note field; nothing is sent until Send.
    @MainActor private func pick(_ makeJPEG: () throws -> Data) async {
        do {
            let jpeg = try makeJPEG()
            model.picked = jpeg
            model.pickedImage = NSImage(data: jpeg)
            model.status = ""
        } catch {
            model.status = "Couldn't open that: \(error.localizedDescription)"
        }
    }

    @MainActor private func sendPicked() async {
        guard let jpeg = model.picked, !model.busy else { return }
        model.busy = true
        defer { model.busy = false }
        do {
            let photo = SharedPhoto(jpeg: jpeg, note: model.note, name: model.name, sent: .now)
            try await upload(photo.pack())
            model.image = NSImage(data: jpeg)
            model.lastSent = .now
            model.picked = nil; model.pickedImage = nil; model.note = ""
            model.status = ""
            WidgetCenter.shared.reloadAllTimelines()
            hop = true
            Task { try? await Task.sleep(for: .milliseconds(350)); hop = false }
        } catch {
            model.status = "Couldn't send: \(error.localizedDescription)"
        }
    }

    private func upload(_ packed: Data) async throws {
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
}

private extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}

enum PictureSwapTests {
    static func run() {
        let c = SelfTest.check
        c(Pairing.normalize("k7qm4-zp2rx") == "K7QM4ZP2RX", "pictureswap code cleanup")
        c(Pairing.normalize(" K7QM4 ZP2RX ") == "K7QM4ZP2RX", "pictureswap code spaces")
        c(Pairing.normalize("K7QM4") == nil, "pictureswap code too short")
        c(Pairing.normalize("K7QM4ZP2R0") == nil, "pictureswap 0 is not in the alphabet")
        c(Pairing.display("K7QM4ZP2RX") == "K7QM4-ZP2RX", "pictureswap code display")
        let code = Pairing.newCode()
        c(Pairing.normalize(code) == code, "pictureswap new codes are valid")
        let a = Pairing.secrets(for: "K7QM4ZP2RX"), a2 = Pairing.secrets(for: "K7QM4ZP2RX"), b = Pairing.secrets(for: "K7QM4ZP2RY")
        c(a.room == a2.room, "pictureswap same code, same room")
        c(a.room != b.room, "pictureswap different code, different room")
        c(a.room.count == 64 && a.room.allSatisfy(\.isHexDigit), "pictureswap room is 64 hex chars")
        let photo = Data("pretend this is a jpeg".utf8)
        guard let sealed = try? Pairing.encrypt(photo, with: a.key) else { c(false, "pictureswap encrypt"); return }
        c(sealed.range(of: photo) == nil, "pictureswap ciphertext hides the photo")
        c((try? Pairing.decrypt(sealed, with: a2.key)) == photo, "pictureswap round trip")
        c((try? Pairing.decrypt(sealed, with: b.key)) == nil, "pictureswap wrong code can't decrypt")
        let when = Date(timeIntervalSince1970: 1_700_000_000)
        let packed = SharedPhoto(jpeg: photo, note: "first snow!", name: "Anna", sent: when).pack()
        let opened = SharedPhoto.unpack(packed)
        c(opened?.jpeg == photo && opened?.note == "first snow!" && opened?.name == "Anna" && opened?.sent == when, "pictureswap photo with note round trip")
        c(SharedPhoto.unpack(photo) == SharedPhoto(jpeg: photo), "pictureswap old bare photo still opens")
        c(SharedPhoto.unpack(Data()) == nil && SharedPhoto.unpack(Data("BUN1".utf8)) == nil, "pictureswap empty or cut-off data is rejected")
        let long = SharedPhoto.unpack(SharedPhoto(jpeg: photo, note: String(repeating: "x", count: 500), name: String(repeating: "y", count: 90)).pack())
        c(SuiteApp.allCases.allSatisfy { SuiteApp.from(url: URL(string: "bunnsuite://\($0.rawValue)")!) == $0 }, "suite links open every app")
        c(SuiteApp.from(url: URL(string: "https://pictureSwap")!) == nil && SuiteApp.from(url: URL(string: "bunnsuite://nope")!) == nil, "suite links ignore other URLs")
        c(long?.note.count == SharedPhoto.maxNote && long?.name.count == SharedPhoto.maxName, "pictureswap note and name are capped")
        pairingFileChecks()
    }

    /// Writes the real pairing file, so it is backed up first and restored afterwards.
    static func pairingFileChecks() {
        let c = SelfTest.check
        let file = WidgetFeed.folder.appendingPathComponent("pictureswap.json")
        let backup = try? Data(contentsOf: file)
        defer {
            if let backup { try? backup.write(to: file); try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path) }
            else { try? FileManager.default.removeItem(at: file) }
        }
        let code = "K7QM4ZP2RX"
        let secrets = Pairing.secrets(for: code)
        Pairing.myName = "Anna"
        Pairing.save(code: code, me: "a", secrets: secrets)
        let saved = Pairing.current()
        c(Pairing.myName == "Anna" && Pairing.code == code, "pictureswap name and code saved")
        c(saved?.room == secrets.room && saved?.key.withUnsafeBytes { Data($0) } == secrets.key.withUnsafeBytes { Data($0) }, "pictureswap saved secrets come back")
        let seen = Date(timeIntervalSince1970: 1_700_000_000)
        Pairing.seenSent = seen
        c(Pairing.seenSent == seen, "pictureswap seen time round trip")
        Pairing.save(code: code, me: "a", secrets: secrets)
        c(Pairing.seenSent == nil, "pictureswap new pair starts unseen")
        Pairing.clear()
        c(Pairing.code == nil && Pairing.current().map { _ in true } == nil && Pairing.myName == "Anna", "pictureswap clear forgets the pair but keeps the name")
    }
}
