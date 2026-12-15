import Foundation
import BunnSDK

/// The shared list on Bunnshare's relay: one sealed blob per pairing room, found next to the photos (`who=list`).
/// The server only ever sees the sealed bytes.
/// shortcut: no compare-and-set on the relay, so two people saving in the same second can lose one edit; use an ETag if that ever bites.
enum BasketSync {
    enum Result { case list([BasketItem]), none, notLive, offline }

    /// Whether this Mac is paired (Bunnshare's code), so the list can be shared.
    static var paired: Bool { Pairing.code != nil && Pairing.me != nil }

    private static func secrets() async -> Pairing.Secrets? { await Task.detached { Pairing.current() }.value }

    static func get() async -> Result {
        guard let s = await secrets() else { return .none }
        guard let (data, resp) = try? await URLSession.shared.data(from: Pairing.url(room: s.room, "who=list")),
              let code = (resp as? HTTPURLResponse)?.statusCode else { return .offline }
        if code == 404 { return .none }
        if code == 400 { return .notLive }                       // the relay has not been updated for lists yet
        guard code == 200, let plain = try? Pairing.decrypt(data, with: s.key), let list = BasketList.decode(plain) else { return .offline }
        return .list(list)
    }

    /// True when the relay took it.
    static func put(_ list: [BasketItem]) async -> Bool {
        guard let s = await secrets(), let sealed = try? Pairing.encrypt(BasketList.encode(list), with: s.key) else { return false }
        var req = URLRequest(url: Pairing.url(room: s.room, "who=list"))
        req.httpMethod = "PUT"
        req.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        guard let (_, resp) = try? await URLSession.shared.upload(for: req, from: sealed) else { return false }
        return (resp as? HTTPURLResponse)?.statusCode == 200
    }
}
