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
    @Published var image: NSImage?
    @Published var status = "Drop a photo here, or choose one."
    @Published var busy = false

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

    func disconnect() {
        Pairing.clear()
        code = nil
        image = nil
        justCreated = false
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// Registers (creator) or looks up (joiner) the room on the server, then saves the code.
    @MainActor private func pair(code: String, me: String, action: String, method: String) async {
        pairing = true
        defer { pairing = false }
        pairError = nil
        let room = await Task.detached { Pairing.secrets(for: code).room }.value
        var req = URLRequest(url: Pairing.url(room: room, "action=\(action)"))
        req.httpMethod = method
        do {
            let (body, resp) = try await URLSession.shared.data(for: req)
            switch (resp as? HTTPURLResponse)?.statusCode {
            case 200:
                Pairing.save(code: code, me: me)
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

    var body: some View {
        Group {
            if let code = model.code {
                photoView(code: code)
            } else {
                pairView
            }
        }
        .padding(24)
        .frame(width: 330)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: Pairing

    private var pairView: some View {
        VStack(spacing: 18) {
            Text("Connect with your partner").font(.title2.bold())

            VStack(spacing: 6) {
                Button("Create a Code") { Task { await model.create() } }
                    .controlSize(.large)
                    .disabled(model.pairing)
                Text("Then send the code to your partner.").font(.caption).foregroundStyle(.secondary)
            }

            HStack { line; Text("or").foregroundStyle(.secondary); line }

            VStack(spacing: 8) {
                TextField("Enter their code", text: $model.typed)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(.title3, design: .monospaced))
                    .multilineTextAlignment(.center)
                    .onSubmit { Task { await model.join() } }
                Button("Connect") { Task { await model.join() } }
                    .disabled(model.pairing || model.typed.trimmingCharacters(in: .whitespaces).isEmpty)
                if model.pairing { ProgressView().controlSize(.small) }
                if let error = model.pairError {
                    Text(error).font(.caption).foregroundStyle(.red)
                }
            }
        }
    }

    private var line: some View { Rectangle().fill(.quaternary).frame(height: 1) }

    // MARK: Sending photos

    private func photoView(code: String) -> some View {
        VStack(spacing: 14) {
            if model.justCreated {
                VStack(spacing: 4) {
                    Text("Send this code to your partner:").font(.callout)
                    Text(Pairing.display(code)).font(.system(.title, design: .monospaced).bold()).textSelection(.enabled)
                }
                .padding(12)
                .frame(maxWidth: .infinity)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 10))
            }

            ZStack {
                RoundedRectangle(cornerRadius: 14).fill(.quaternary)
                if let image = model.image {
                    Image(nsImage: image).resizable().scaledToFill()
                } else {
                    Image(systemName: "photo.on.rectangle").font(.system(size: 40)).foregroundStyle(.secondary)
                }
            }
            .frame(width: 280, height: 280)
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .onDrop(of: [.fileURL], isTargeted: nil) { providers in
                _ = providers.first?.loadObject(ofClass: URL.self) { url, _ in
                    if let url { Task { @MainActor in await send(url) } }
                }
                return true
            }
            .accessibilityLabel("Your current photo")

            Button("Choose Photo…", action: choose)
                .keyboardShortcut("o")
                .disabled(model.busy)
            Text(model.status).font(.callout).foregroundStyle(.secondary)

            HStack {
                Text("Code \(Pairing.display(code))").font(.caption.monospaced()).foregroundStyle(.secondary)
                Spacer()
                Button("Disconnect", action: model.disconnect).font(.caption).buttonStyle(.link)
            }
        }
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        if panel.runModal() == .OK, let url = panel.url {
            Task { await send(url) }
        }
    }

    @MainActor
    private func send(_ url: URL) async {
        model.busy = true
        defer { model.busy = false }
        model.status = "Sending…"
        do {
            let jpeg = try jpegData(from: url, maxPixels: 1200)
            try await upload(jpeg)
            model.image = NSImage(data: jpeg)
            model.status = "Sent at \(Date().formatted(date: .omitted, time: .shortened))."
        } catch {
            model.status = "Couldn't send: \(error.localizedDescription)"
        }
    }

    private func upload(_ jpeg: Data) async throws {
        guard let code = model.code, let me = Pairing.me else { throw PictureSwapUploadError(message: "Not connected.") }
        let secrets = await Task.detached { Pairing.secrets(for: code) }.value
        var req = URLRequest(url: Pairing.url(room: secrets.room, "who=\(me)"))
        req.httpMethod = "PUT"
        req.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        let sealed = try Pairing.encrypt(jpeg, with: secrets.key) // the server only ever sees this
        let (body, resp) = try await URLSession.shared.upload(for: req, from: sealed)
        guard (resp as? HTTPURLResponse)?.statusCode == 200 else {
            throw PictureSwapUploadError(message: String(data: body, encoding: .utf8) ?? "server error")
        }
    }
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
    }
}
