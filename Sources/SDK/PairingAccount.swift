import Foundation

/// Account sync carries the pairing (code, which side, name) through the "partner" defaults domain, so every signed-in Mac has the same
/// partner. The server then holds the code; the Account page says so. The pairing file stays what the widgets and the photo code read.
/// Not in the widget build (no `Bunn` there), so the file code only posts `changed` and this listens. Since 1.7.
public extension Pairing {
    private static var synced: UserDefaults { Bunn.defaults(for: "partner") }

    /// Starts copying every local pairing change into the synced domain. Called once by the app at launch.
    static func startMirroring() {
        for n in [changed, nameChanged] { NotificationCenter.default.addObserver(forName: n, object: nil, queue: .main) { _ in mirror() } }
        // A pairing made before the account carried it: seed the synced copy once, never overwrite one that is already there.
        if code != nil, synced.string(forKey: "code") == nil { mirror() }
    }

    /// File to account domain. Writes only what differs, so nothing is pushed when nothing changed.
    static func mirror() {
        let d = synced
        func put(_ k: String, _ v: String?) {
            if let v, !v.isEmpty { if d.string(forKey: k) != v { d.set(v, forKey: k) } } else if d.object(forKey: k) != nil { d.removeObject(forKey: k) }
        }
        put("code", code); put("me", code == nil ? nil : me); put("name", myName)
    }

    /// Account domain to file, after another Mac changed it: a new code pairs this Mac too, a removed one forgets it.
    static func adoptSynced() {
        let d = synced
        if let c = d.string(forKey: "code").flatMap(normalize), let m = d.string(forKey: "me") {
            if code != c || me != m { save(code: c, me: m) }
        } else if code != nil { clear() }
        if let n = d.string(forKey: "name"), n != myName { myName = n }
    }
}
