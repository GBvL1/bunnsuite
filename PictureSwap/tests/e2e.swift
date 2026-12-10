// Run: ./tests/e2e.sh — plays both partners against the real server.
import Foundation

func call(_ method: String, _ url: URL, _ body: Data? = nil) async throws -> (Int, Data) {
    var req = URLRequest(url: url); req.httpMethod = method; req.httpBody = body
    let (data, resp) = try await URLSession.shared.data(for: req)
    return ((resp as! HTTPURLResponse).statusCode, data)
}

@main struct E2E {
    static func main() async throws {
        let code = Pairing.newCode()
        let s = Pairing.secrets(for: code)
        func check(_ name: String, _ got: Int, _ want: Int) { print(got == want ? "ok  " : "FAIL", name, got); if got != want { exit(1) } }

        check("create room", try await call("POST", Pairing.url(room: s.room, "action=create")).0, 200)
        check("create same room again", try await call("POST", Pairing.url(room: s.room, "action=create")).0, 409)
        check("partner checks code", try await call("GET", Pairing.url(room: s.room, "action=check")).0, 200)

        let jpeg = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
        check("a uploads encrypted photo", try await call("PUT", Pairing.url(room: s.room, "who=a"), try Pairing.encrypt(jpeg, with: s.key)).0, 200)
        let (st, blob) = try await call("GET", Pairing.url(room: s.room, "who=a"))
        check("b downloads it", st, 200)
        check("server copy is not a readable JPEG", blob.prefix(2) == Data([0xFF, 0xD8]) ? 1 : 0, 0)
        check("b decrypts to the exact photo", try Pairing.decrypt(blob, with: s.key) == jpeg ? 1 : 0, 1)
        check("b hasn't sent one yet", try await call("GET", Pairing.url(room: s.room, "who=b")).0, 404)
        let note = SharedPhoto(jpeg: jpeg, note: "first snow!", name: "Anna", sent: .now)
        check("b uploads photo with a note", try await call("PUT", Pairing.url(room: s.room, "who=b"), try Pairing.encrypt(note.pack(), with: s.key)).0, 200)
        let (st2, blob2) = try await call("GET", Pairing.url(room: s.room, "who=b"))
        check("a downloads it", st2, 200)
        let opened = try SharedPhoto.unpack(Pairing.decrypt(blob2, with: s.key))
        check("a reads photo, note and name", opened?.jpeg == jpeg && opened?.note == "first snow!" && opened?.name == "Anna" ? 1 : 0, 1)
        print("room", s.room)
    }
}
