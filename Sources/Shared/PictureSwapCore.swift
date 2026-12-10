import Foundation
import ImageIO
import UniformTypeIdentifiers
import CryptoKit
import CommonCrypto

enum PictureSwapConfig {
    static let serverURL = "https://jlaldpxjshmgtozhxcnx.supabase.co/functions/v1/pictureswap"
}

/// The pairing code and which side of it this Mac is. Stored in `pictureswap.json` in Application Support/Bunnsuite
/// (no app group with ad-hoc signing), where the widget reads it through its home-relative entitlement.
enum Pairing {
    // No 0/O, 1/I/L so codes are easy to read out loud. 31^10 ≈ 8×10^14 possible codes.
    static let alphabet = Array("ABCDEFGHJKMNPQRSTUVWXYZ23456789")
    static let length = 10
    private static var file: URL { WidgetFeed.folder.appendingPathComponent("pictureswap.json") }
    private static func stored() -> [String: String] {
        (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode([String: String].self, from: $0) } ?? [:]
    }

    /// nil when not paired, or when a code from an older version is stored.
    static var code: String? { stored()["code"].flatMap(normalize) }
    /// "a" made the code, "b" typed it in.
    static var me: String? { stored()["me"] }
    static var partner: String? { me.map { $0 == "a" ? "b" : "a" } }

    static func newCode() -> String {
        var rng = SystemRandomNumberGenerator()
        return String((0..<length).map { _ in alphabet.randomElement(using: &rng)! })
    }

    /// "K7QM4ZP2RX" -> "K7QM4-ZP2RX", easier to read out.
    static func display(_ code: String) -> String { "\(code.prefix(5))-\(code.suffix(5))" }

    /// Cleans what someone typed ("k7qm4-zp2rx" -> "K7QM4ZP2RX"); nil if it can't be a code.
    static func normalize(_ typed: String) -> String? {
        let code = typed.uppercased().filter { !$0.isWhitespace && $0 != "-" }
        return code.count == length && code.allSatisfy(alphabet.contains) ? code : nil
    }

    /// What the server knows a pair by, and the key only the two Macs have.
    /// Both come from one deliberately slow PBKDF2 run, so a stolen database can't be used to guess codes.
    struct Secrets {
        let room: String       // hex; sent to the server
        let key: SymmetricKey  // never leaves the Mac
    }

    static func secrets(for code: String) -> Secrets {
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

    static func encrypt(_ data: Data, with key: SymmetricKey) throws -> Data {
        try AES.GCM.seal(data, using: key).combined!
    }

    static func decrypt(_ data: Data, with key: SymmetricKey) throws -> Data {
        try AES.GCM.open(AES.GCM.SealedBox(combined: data), using: key)
    }

    static func save(code: String, me: String) {
        try? FileManager.default.createDirectory(at: WidgetFeed.folder, withIntermediateDirectories: true)
        guard let data = try? JSONEncoder().encode(["code": code, "me": me]) else { return }
        try? data.write(to: file, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)   // the code is a secret
    }

    static func clear() { try? FileManager.default.removeItem(at: file) }

    static func url(room: String, _ query: String) -> URL {
        URL(string: "\(PictureSwapConfig.serverURL)?room=\(room)&\(query)")!
    }
}

enum ImageError: LocalizedError {
    case unreadable
    var errorDescription: String? { "That file isn't an image I can read." }
}

/// Decodes any image, applies EXIF rotation and shrinks it so its long side is at most `maxPixels`.
func downsample(_ source: CGImageSource, maxPixels: Int) -> CGImage? {
    let opts: [CFString: Any] = [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceCreateThumbnailWithTransform: true,
        kCGImageSourceThumbnailMaxPixelSize: maxPixels,
    ]
    return CGImageSourceCreateThumbnailAtIndex(source, 0, opts as CFDictionary)
}

func jpegData(from url: URL, maxPixels: Int) throws -> Data {
    guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
          let image = downsample(src, maxPixels: maxPixels) else { throw ImageError.unreadable }
    let out = NSMutableData()
    guard let dest = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil) else { throw ImageError.unreadable }
    CGImageDestinationAddImage(dest, image, [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary)
    guard CGImageDestinationFinalize(dest) else { throw ImageError.unreadable }
    return out as Data
}
