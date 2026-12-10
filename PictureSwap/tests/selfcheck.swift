// Run: ./tests/run.sh — checks code handling and encryption without touching the server.
import Foundation
import CryptoKit

enum Config { static let serverURL = "https://example.invalid"; static let appGroup = "selfcheck.pictureswap" }

@main struct SelfCheck {
    static func main() throws {
        assert(Pairing.normalize("k7qm4-zp2rx") == "K7QM4ZP2RX")
        assert(Pairing.normalize(" K7QM4 ZP2RX ") == "K7QM4ZP2RX")
        assert(Pairing.normalize("K7QM4") == nil, "too short")
        assert(Pairing.normalize("K7QM4ZP2R0") == nil, "0 is not in the alphabet")
        assert(Pairing.display("K7QM4ZP2RX") == "K7QM4-ZP2RX")
        let code = Pairing.newCode()
        assert(Pairing.normalize(code) == code, "new codes are valid")

        let t = Date()
        let a = Pairing.secrets(for: "K7QM4ZP2RX")
        let seconds = Date().timeIntervalSince(t)
        let a2 = Pairing.secrets(for: "K7QM4ZP2RX")
        let b = Pairing.secrets(for: "K7QM4ZP2RY")
        assert(a.room == a2.room, "same code, same room")
        assert(a.room != b.room, "different code, different room")
        assert(a.room.count == 64 && a.room.allSatisfy(\.isHexDigit), "room is 64 hex chars")

        let photo = Data("pretend this is a jpeg".utf8)
        let sealed = try Pairing.encrypt(photo, with: a.key)
        assert(sealed.range(of: photo) == nil, "ciphertext doesn't contain the photo")
        let opened = try Pairing.decrypt(sealed, with: a2.key)
        assert(opened == photo, "round trip")
        assert((try? Pairing.decrypt(sealed, with: b.key)) == nil, "wrong code can't decrypt")

        print("selfcheck ok (key derivation took \(String(format: "%.2f", seconds))s)")
    }
}
