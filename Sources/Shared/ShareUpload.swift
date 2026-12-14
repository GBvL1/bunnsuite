import Foundation

public struct PictureSwapUploadError: LocalizedError {
    public let message: String
    public var errorDescription: String? { message }
    public init(message: String) { self.message = message }
}

/// Sending a photo to the partner. Lives in the core because Planner can share an event even
/// when the Bunnshare app itself is not installed (it is paired by the same code).
public enum ShareUpload {
    /// Seals `packed` with the pairing key and puts it in my slot on the server, which only ever sees the sealed bytes.
    public static func send(_ packed: Data) async throws {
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
