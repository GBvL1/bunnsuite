import Foundation
import BunnSDK
import CryptoKit
import Security

/// Talks to the Bunnsuite Supabase project over plain REST (no SDK: the build is plain swiftc). The URL and the publishable key
/// are public by design; Row Level Security on `records` is what keeps a user's data theirs.
struct SyncClient {
    static let url = URL(string: ProcessInfo.processInfo.environment["BUNN_SUPABASE_URL"] ?? "https://gwwuwdssxsjbmpdhggfd.supabase.co")!
    static let key = "sb_publishable_GYxJ1Sl3SpOJMSee7PUbaA_YU03kIZA"

    struct Session: Codable, Equatable { var access: String; var refresh: String; var expires: Date; var userID: String; var email: String }
    struct Row: Codable { var app: String; var key: String; var value: Value; var updated_at: String?; var device: String?; var deleted: Bool? = false }
    struct Value: Codable { var plist: String }
    enum Failure: Error, LocalizedError {
        case http(Int, String), badResponse
        var errorDescription: String? { if case .http(_, let m) = self { return m }; return "Unexpected answer from the server." }
    }

    private func request(_ path: String, method: String = "GET", body: Data? = nil, token: String? = nil, headers: [String: String] = [:]) async throws -> Data {
        var r = URLRequest(url: URL(string: path, relativeTo: Self.url)!.absoluteURL)
        r.httpMethod = method; r.httpBody = body; r.timeoutInterval = 20
        r.setValue(Self.key, forHTTPHeaderField: "apikey")
        r.setValue("Bearer " + (token ?? Self.key), forHTTPHeaderField: "Authorization")
        if body != nil { r.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        for (k, v) in headers { r.setValue(v, forHTTPHeaderField: k) }
        let (data, resp) = try await URLSession.shared.data(for: r)
        guard let http = resp as? HTTPURLResponse else { throw Failure.badResponse }
        guard (200..<300).contains(http.statusCode) else {
            let msg = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]).flatMap { $0["msg"] ?? $0["error_description"] ?? $0["message"] } as? String
            throw Failure.http(http.statusCode, msg ?? "Request failed (\(http.statusCode)).")
        }
        return data
    }

    private func session(from data: Data) throws -> Session {
        guard let j = try JSONSerialization.jsonObject(with: data) as? [String: Any], let a = j["access_token"] as? String, let r = j["refresh_token"] as? String,
              let u = j["user"] as? [String: Any], let id = u["id"] as? String else { throw Failure.badResponse }
        return Session(access: a, refresh: r, expires: Date().addingTimeInterval((j["expires_in"] as? Double) ?? 3600), userID: id, email: (u["email"] as? String) ?? "")
    }

    private func json(_ o: [String: Any]) -> Data { try! JSONSerialization.data(withJSONObject: o) }

    /// nil when the project wants the address confirmed first.
    func signUp(email: String, password: String) async throws -> Session? {
        let d = try await request("/auth/v1/signup", method: "POST", body: json(["email": email, "password": password]))
        return try? session(from: d)
    }
    func signIn(email: String, password: String) async throws -> Session {
        try session(from: try await request("/auth/v1/token?grant_type=password", method: "POST", body: json(["email": email, "password": password])))
    }
    func refresh(_ s: Session) async throws -> Session {
        try session(from: try await request("/auth/v1/token?grant_type=refresh_token", method: "POST", body: json(["refresh_token": s.refresh])))
    }
    func exchange(code: String, verifier: String) async throws -> Session {
        try session(from: try await request("/auth/v1/token?grant_type=pkce", method: "POST", body: json(["auth_code": code, "code_verifier": verifier])))
    }
    func deleteAccount(_ s: Session) async throws { _ = try await request("/functions/v1/delete-account", method: "POST", body: Data("{}".utf8), token: s.access) }
    func signOut(_ s: Session) async { _ = try? await request("/auth/v1/logout?scope=local", method: "POST", token: s.access) }

    /// The Google sign-in page; the app opens it in the browser and gets `bunnsuite://auth?code=…` back (PKCE).
    static func googleURL(challenge: String) -> URL {
        var c = URLComponents(url: url.appendingPathComponent("auth/v1/authorize"), resolvingAgainstBaseURL: false)!
        c.queryItems = [.init(name: "provider", value: "google"), .init(name: "redirect_to", value: "bunnsuite://auth"),
                        .init(name: "code_challenge", value: challenge), .init(name: "code_challenge_method", value: "s256")]
        return c.url!
    }
    static func verifier() -> String { Data((0..<48).map { _ in UInt8.random(in: 0...255) }).base64URL }
    static func challenge(_ v: String) -> String { Data(SHA256.hash(data: Data(v.utf8))).base64URL }

    func pull(_ s: Session, since: String?) async throws -> [Row] {
        var q = "/rest/v1/records?select=app,key,value,updated_at,device,deleted&order=updated_at.asc&limit=1000"
        if let since { q += "&updated_at=gt." + since.addingPercentEncoding(withAllowedCharacters: .alphanumerics)! }
        return try JSONDecoder().decode([Row].self, from: try await request(q, token: s.access))
    }
    func push(_ s: Session, rows: [Row]) async throws {
        guard !rows.isEmpty else { return }
        _ = try await request("/rest/v1/records?on_conflict=user_id,app,key", method: "POST", body: try JSONEncoder().encode(rows), token: s.access,
                              headers: ["Prefer": "resolution=merge-duplicates,return=minimal"])
    }

    // A value travels as a base64 binary plist, so any defaults type (string, number, Data, array, dictionary) round-trips exactly.
    static func encode(_ v: Any) -> Value? {
        (try? PropertyListSerialization.data(fromPropertyList: [v], format: .binary, options: 0)).map { Value(plist: $0.base64EncodedString()) }
    }
    static func decode(_ v: Value) -> Any? {
        guard let d = Data(base64Encoded: v.plist), let a = try? PropertyListSerialization.propertyList(from: d, options: [], format: nil) as? [Any] else { return nil }
        return a.first
    }
}

extension Data {
    var base64URL: String { base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "") }
}

/// The signed-in session, kept in the Keychain (generic password, this app only).
enum SyncKeychain {
    private static let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "app.bunnsuite.sync",
                                           kSecAttrAccount as String: "session" + (ProcessInfo.processInfo.environment["BUNN_PREFS"] ?? "")]
    static func load() -> SyncClient.Session? {
        var out: AnyObject?
        guard SecItemCopyMatching(q.merging([kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]) { $1 } as CFDictionary, &out) == errSecSuccess,
              let d = out as? Data else { return nil }
        return try? JSONDecoder().decode(SyncClient.Session.self, from: d)
    }
    static func save(_ s: SyncClient.Session?) {
        SecItemDelete(q as CFDictionary)
        guard let s, let d = try? JSONEncoder().encode(s) else { return }
        SecItemAdd(q.merging([kSecValueData as String: d]) { $1 } as CFDictionary, nil)
    }
}

/// Live check against the real project with two throwaway users (BUNN_SYNC_TEST=1, BUNN_SYNC_A/B = emails, BUNN_SYNC_PW).
enum SyncTests {
    static func live() async {
        let env = ProcessInfo.processInfo.environment, c = SyncClient(), check = Bunn.check
        guard let a = env["BUNN_SYNC_A"], let b = env["BUNN_SYNC_B"], let pw = env["BUNN_SYNC_PW"] else { return }
        do {
            let sa = try await c.signIn(email: a, password: pw), sb = try await c.signIn(email: b, password: pw)
            check(sa.userID != sb.userID && !sa.access.isEmpty, "sync: two users sign in")
            let key = "k\(Int.random(in: 0..<1_000_000))"
            try await c.push(sa, rows: [.init(app: "test", key: key, value: SyncClient.encode(["x": 1, "d": Data([1, 2])] as [String: Any])!, updated_at: nil, device: "t")])
            let ra = try await c.pull(sa, since: nil).filter { $0.key == key }, rb = try await c.pull(sb, since: nil).filter { $0.key == key }
            let back = ra.first.flatMap { SyncClient.decode($0.value) } as? [String: Any]
            check(ra.count == 1 && back?["x"] as? Int == 1 && back?["d"] as? Data == Data([1, 2]), "sync: a record round-trips through the server")
            check(rb.isEmpty, "sync: another user cannot read it (RLS)")
            try await c.push(sa, rows: [.init(app: "test", key: key, value: SyncClient.encode("second")!, updated_at: nil, device: "t")])
            let ra2 = try await c.pull(sa, since: nil).filter { $0.key == key }
            check(ra2.count == 1 && SyncClient.decode(ra2[0].value) as? String == "second", "sync: a second write replaces the first")
            try await c.push(sa, rows: [.init(app: "test", key: key, value: .init(plist: ""), updated_at: nil, device: "t", deleted: true)])
            check(try await c.pull(sa, since: nil).first { $0.key == key }?.deleted == true, "sync: a deletion travels as a tombstone")
            try await c.push(sa, rows: [.init(app: "test", key: key, value: SyncClient.encode("back")!, updated_at: nil, device: "t")])
            check(try await c.pull(sa, since: nil).first { $0.key == key }?.deleted == false, "sync: setting a deleted key again clears the tombstone")
            let since = try await c.pull(sa, since: nil).compactMap(\.updated_at).max()
            check(try await c.pull(sa, since: since).isEmpty, "sync: pull since the newest stamp returns nothing")
            let sr = try await c.refresh(sa)
            check(!sr.access.isEmpty, "sync: refresh token works")
            do { _ = try await c.signIn(email: a, password: "wrong-password"); check(false, "sync: wrong password refused") } catch { check(true, "sync: wrong password refused") }
        } catch { check(false, "sync live: \(error)") }
    }
}
