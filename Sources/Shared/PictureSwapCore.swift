import Foundation
import ImageIO
import UniformTypeIdentifiers
import CryptoKit
import CommonCrypto

public enum PictureSwapConfig {
    public static let serverURL = "https://jlaldpxjshmgtozhxcnx.supabase.co/functions/v1/pictureswap"
}

/// The pairing code and which side of it this Mac is. Stored in `pictureswap.json` in Application Support/Bunnsuite
/// (no app group with ad-hoc signing), where the widget reads it through its home-relative entitlement.
public enum Pairing {
    // No 0/O, 1/I/L so codes are easy to read out loud. 31^10 ≈ 8×10^14 possible codes.
    public static let alphabet = Array("ABCDEFGHJKMNPQRSTUVWXYZ23456789")
    public static let length = 10
    private static var file: URL { WidgetFeed.folder.appendingPathComponent("pictureswap.json") }
    private static func stored() -> [String: String] {
        (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode([String: String].self, from: $0) } ?? [:]
    }

    /// nil when not paired, or when a code from an older version is stored.
    public static var code: String? { stored()["code"].flatMap(normalize) }
    /// "a" made the code, "b" typed it in.
    public static var me: String? { stored()["me"] }
    /// The name this Mac sends with its photos.
    public static var myName: String {
        get { stored()["name"] ?? "" }
        set { merge(["name": String(newValue.prefix(SharedPhoto.maxName))]); NotificationCenter.default.post(name: nameChanged, object: nil) }
    }
    /// The name the partner sent with their latest photo.
    /// Their time zone, sent inside each encrypted photo, so the Clock can show their local time.
    public static var partnerZone: String? {
        get { stored()["partnerZone"].flatMap { $0.isEmpty ? nil : $0 } }
        set { merge(["partnerZone": newValue ?? ""]) }
    }
    public static var partnerName: String? {
        get { stored()["partnerName"].flatMap { $0.isEmpty ? nil : $0 } }
        set { merge(["partnerName": newValue ?? ""]) }
    }
    /// The `sent` time of the newest partner photo the user has looked at; drives the unread dot.
    public static var seenSent: Date? {
        get { stored()["seenSent"].flatMap(Double.init).map(Date.init(timeIntervalSince1970:)) }
        set { merge(["seenSent": newValue.map { String($0.timeIntervalSince1970) } ?? ""]) }
    }
    public static var partner: String? { me.map { $0 == "a" ? "b" : "a" } }

    public static func newCode() -> String {
        var rng = SystemRandomNumberGenerator()
        return String((0..<length).map { _ in alphabet.randomElement(using: &rng)! })
    }

    /// "K7QM4ZP2RX" -> "K7QM4-ZP2RX", easier to read out.
    public static func display(_ code: String) -> String { "\(code.prefix(5))-\(code.suffix(5))" }

    /// Cleans what someone typed ("k7qm4-zp2rx" -> "K7QM4ZP2RX"); nil if it can't be a code.
    public static func normalize(_ typed: String) -> String? {
        let code = typed.uppercased().filter { !$0.isWhitespace && $0 != "-" }
        return code.count == length && code.allSatisfy(alphabet.contains) ? code : nil
    }

    /// What the server knows a pair by, and the key only the two Macs have.
    /// Both come from one deliberately slow PBKDF2 run, so a stolen database can't be used to guess codes.
    public struct Secrets {
        public let room: String       // hex; sent to the server
        public let key: SymmetricKey  // never leaves the Mac
        public init(room: String, key: SymmetricKey) { self.room = room; self.key = key }
    }

    public static func secrets(for code: String) -> Secrets {
        var master = [UInt8](repeating: 0, count: 32)
        let salt = Array("pictureswap-v1".utf8)
        let status = CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), code, code.utf8.count,
                                          salt, salt.count, CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                                          600_000, &master, master.count)
        precondition(status == kCCSuccess, "PBKDF2 failed")
        let masterKey = SymmetricKey(data: master)
        let room = HMAC<SHA256>.authenticationCode(for: Data("room".utf8), using: masterKey)
        let key = HKDF<SHA256>.deriveKey(inputKeyMaterial: masterKey, info: Data("photo-key".utf8), outputByteCount: 32)
        return Secrets(room: room.map { String(format: "%02x", $0) }.joined(), key: key)
    }

    public static func encrypt(_ data: Data, with key: SymmetricKey) throws -> Data {
        try AES.GCM.seal(data, using: key).combined!
    }

    public static func decrypt(_ data: Data, with key: SymmetricKey) throws -> Data {
        try AES.GCM.open(AES.GCM.SealedBox(combined: data), using: key)
    }

    /// The current pair's secrets, saved once so the slow PBKDF2 doesn't rerun on every send and widget refresh.
    public static func current() -> Secrets? {
        let s = stored()
        guard let code = s["code"].flatMap(normalize) else { return nil }
        if s["for"] == code, let room = s["room"], let key = s["key"].flatMap({ Data(base64Encoded: $0) }), key.count == 32 {
            return Secrets(room: room, key: SymmetricKey(data: key))
        }
        let fresh = secrets(for: code)
        cache(fresh, code: code) // the widget may not be allowed to write; then it just derives again next time
        return fresh
    }

    private static func cache(_ secrets: Secrets, code: String) {
        merge(["for": code, "room": secrets.room, "key": secrets.key.withUnsafeBytes { Data($0) }.base64EncodedString()])
    }

    /// Pairs this Mac; keeps the name it already had.
    public static func save(code: String, me: String, secrets: Secrets? = nil) {
        merge(["code": code, "me": me, "partnerName": "", "partnerZone": "", "seenSent": ""])
        if let secrets { cache(secrets, code: code) }
        NotificationCenter.default.post(name: changed, object: nil)
    }

    private static func merge(_ values: [String: String]) {
        try? FileManager.default.createDirectory(at: WidgetFeed.folder, withIntermediateDirectories: true)
        guard let data = try? JSONEncoder().encode(stored().merging(values) { $1 }) else { return }
        try? data.write(to: file, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)   // the code and key are secret
    }

    /// Forgets the pair but keeps this Mac's own name.
    public static func clear() {
        let name = myName
        try? FileManager.default.removeItem(at: file)
        if !name.isEmpty { myName = name }
        NotificationCenter.default.post(name: changed, object: nil)
    }

    /// Posted when this Mac's pairing is made, changed or forgotten (here, in Settings, or by another Mac through the account). Since 1.7.
    public static let changed = Notification.Name("app.bunnsuite.pairingChanged")
    /// Posted when only this Mac's name changed.
    public static let nameChanged = Notification.Name("app.bunnsuite.pairingNameChanged")

    /// Registers (creator) or looks up (joiner) the room on the relay, then saves the pairing. Returns an error to show, nil on success.
    public static func connect(code: String, me: String) async -> String? {
        let secrets = await Task.detached { Pairing.secrets(for: code) }.value
        var req = URLRequest(url: url(room: secrets.room, "action=\(me == "a" ? "create" : "check")"))
        req.httpMethod = me == "a" ? "POST" : "GET"
        do {
            let (body, resp) = try await URLSession.shared.data(for: req)
            switch (resp as? HTTPURLResponse)?.statusCode {
            case 200: save(code: code, me: me, secrets: secrets); return nil
            case 404: return "No one has created that code. Check it for typos."
            default: return String(data: body, encoding: .utf8) ?? "Something went wrong."
            }
        } catch { return "Couldn't reach the server: \(error.localizedDescription)" }
    }

    public enum Fetched { case photo(SharedPhoto), none, offline }

    /// Downloads and opens `who`'s latest photo.
    public static func fetch(who: String) async -> Fetched {
        guard let secrets = current() else { return .none }
        guard let (data, resp) = try? await URLSession.shared.data(from: url(room: secrets.room, "who=\(who)")),
              let status = (resp as? HTTPURLResponse)?.statusCode else { return .offline }
        if status == 404 { return .none }
        guard status == 200, let plain = try? decrypt(data, with: secrets.key), let photo = SharedPhoto.unpack(plain) else { return .offline }
        return .photo(photo)
    }

    public static func url(room: String, _ query: String) -> URL {
        URL(string: "\(PictureSwapConfig.serverURL)?room=\(room)&\(query)")!
    }
}

/// What travels inside the encryption: "BUN1", a 4-byte header length, a JSON header, then the JPEG.
/// Photos from before notes are a bare JPEG and still open.
public struct SharedPhoto: Equatable {
    public static let maxNote = 120, maxName = 30
    private static let magic = Data("BUN1".utf8)
    private struct Header: Codable { var note: String; var name: String; var sent: Date; var zone: String? }

    public var jpeg: Data
    public var note = ""
    public var name = ""
    public var sent: Date?
    public var zone: String?          // the sender's time zone identifier; older photos have none

    public func pack() -> Data {
        let header = Header(note: String(note.prefix(Self.maxNote)), name: String(name.prefix(Self.maxName)), sent: sent ?? .now, zone: zone ?? TimeZone.current.identifier)
        let json = (try? JSONEncoder().encode(header)) ?? Data()
        var count = UInt32(json.count).bigEndian
        return Self.magic + Data(bytes: &count, count: 4) + json + jpeg
    }

    public static func unpack(_ data: Data) -> SharedPhoto? {
        guard data.starts(with: magic) else { return data.isEmpty ? nil : SharedPhoto(jpeg: data) }
        let d = Data(data) // reindex from 0
        guard d.count >= 8 else { return nil }
        let count = Int(d[4..<8].reduce(UInt32(0)) { $0 << 8 | UInt32($1) })
        guard d.count >= 8 + count,
              let header = try? JSONDecoder().decode(Header.self, from: d[8..<(8 + count)]) else { return nil }
        return SharedPhoto(jpeg: d[(8 + count)...], note: String(header.note.prefix(maxNote)),
                           name: String(header.name.prefix(maxName)), sent: header.sent, zone: header.zone)
    }
    public init(jpeg: Data, note: String = "", name: String = "", sent: Date? = nil, zone: String? = nil) {
        self.jpeg = jpeg; self.note = note; self.name = name; self.sent = sent; self.zone = zone
    }
}

public enum ImageError: LocalizedError {
    case unreadable
    public var errorDescription: String? { "That file isn't an image I can read." }
}

/// Decodes any image, applies EXIF rotation and shrinks it so its long side is at most `maxPixels`.
public func downsample(_ source: CGImageSource, maxPixels: Int) -> CGImage? {
    let opts: [CFString: Any] = [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceCreateThumbnailWithTransform: true,
        kCGImageSourceThumbnailMaxPixelSize: maxPixels,
    ]
    return CGImageSourceCreateThumbnailAtIndex(source, 0, opts as CFDictionary)
}

public func jpegData(from url: URL, maxPixels: Int) throws -> Data {
    guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { throw ImageError.unreadable }
    return try jpegData(from: src, maxPixels: maxPixels)
}

public func jpegData(from data: Data, maxPixels: Int) throws -> Data {
    guard let src = CGImageSourceCreateWithData(data as CFData, nil) else { throw ImageError.unreadable }
    return try jpegData(from: src, maxPixels: maxPixels)
}

private func jpegData(from src: CGImageSource, maxPixels: Int) throws -> Data {
    guard let image = downsample(src, maxPixels: maxPixels) else { throw ImageError.unreadable }
    let out = NSMutableData()
    guard let dest = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil) else { throw ImageError.unreadable }
    CGImageDestinationAddImage(dest, image, [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary)
    guard CGImageDestinationFinalize(dest) else { throw ImageError.unreadable }
    return out as Data
}
