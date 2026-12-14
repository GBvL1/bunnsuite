import Foundation
import Network
import CryptoKit
import AppKit
import Security
import BunnSDK

/// Direct Google Calendar, an optional source next to Apple Calendar (Settings picks one). OAuth for installed apps:
/// loopback redirect + PKCE, refresh token in the Keychain. The client ID comes from the build (`scripts/google.env`,
/// written into Info.plist by bundle.sh), so it is not in the repo. No polling: CalendarStore asks when it is shown.
@MainActor
final class GoogleCalendar {
    static let shared = GoogleCalendar()

    struct Cal: Equatable { var id: String; var title: String; var hex: Int; var primary: Bool }

    nonisolated static var clientID: String? { (Bundle.main.infoDictionary?["GoogleClientID"] as? String).flatMap { $0.isEmpty ? nil : $0 } }
    nonisolated static var clientSecret: String? { Bundle.main.infoDictionary?["GoogleClientSecret"] as? String }
    nonisolated static var available: Bool { clientID != nil }

    private static let scope = "https://www.googleapis.com/auth/calendar.readonly https://www.googleapis.com/auth/calendar.events"
    private static let emailKey = "googleEmail"
    private var accessToken: (token: String, expires: Date)?

    var signedIn: Bool { Keychain.get(Self.keychainAccount) != nil }
    var email: String? { UserDefaults.standard.string(forKey: Self.emailKey) }
    private static let keychainAccount = "google-refresh-token"

    // MARK: Sign-in

    /// Opens the browser at Google's consent page and waits (up to 5 minutes) for the redirect to a one-shot local listener.
    func signIn() async throws {
        guard let id = Self.clientID else { throw GoogleError("Google isn't set up in this build.") }
        let verifier = Self.verifier(), state = UUID().uuidString
        let listener = try NWListener(using: Self.loopbackParameters())
        let (port, request) = try await Self.waitForRedirect(listener) { port in
            var c = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")!
            c.queryItems = [.init(name: "client_id", value: id), .init(name: "redirect_uri", value: "http://127.0.0.1:\(port)"),
                            .init(name: "response_type", value: "code"), .init(name: "scope", value: Self.scope),
                            .init(name: "code_challenge", value: Self.challenge(verifier)), .init(name: "code_challenge_method", value: "S256"),
                            .init(name: "state", value: state), .init(name: "access_type", value: "offline"), .init(name: "prompt", value: "consent")]
            NSWorkspace.shared.open(c.url!)
        }
        let r = Self.redirect(request)
        guard r.state == state, let code = r.code else { throw GoogleError(r.error.map { "Google said: \($0)" } ?? "Sign-in was cancelled.") }
        let tokens = try await token(["code": code, "code_verifier": verifier, "grant_type": "authorization_code", "redirect_uri": "http://127.0.0.1:\(port)"])
        guard let refresh = tokens["refresh_token"] as? String else { throw GoogleError("Google sent no refresh token.") }
        Keychain.set(refresh, account: Self.keychainAccount)
        if let primary = try? await calendars().first(where: \.primary) { UserDefaults.standard.set(primary.id, forKey: Self.emailKey) }
    }

    func signOut() {
        if let t = Keychain.get(Self.keychainAccount) {   // best effort; the token is gone locally either way
            var req = URLRequest(url: URL(string: "https://oauth2.googleapis.com/revoke?token=\(t.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "")")!)
            req.httpMethod = "POST"
            Task { _ = try? await URLSession.shared.data(for: req) }
        }
        Keychain.delete(Self.keychainAccount)
        UserDefaults.standard.removeObject(forKey: Self.emailKey)
        accessToken = nil
    }

    private static func loopbackParameters() -> NWParameters {
        let p = NWParameters.tcp
        p.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        return p
    }

    /// Starts the listener, calls `ready` with its port, returns the first request line it receives.
    private static func waitForRedirect(_ listener: NWListener, ready: @escaping @MainActor (UInt16) -> Void) async throws -> (UInt16, String) {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<(UInt16, String), Error>) in
            let once = Once()
            func finish(_ r: Result<(UInt16, String), Error>) { if once.take() { listener.cancel(); cont.resume(with: r) } }
            listener.stateUpdateHandler = { s in
                switch s {
                case .ready: if let port = listener.port?.rawValue { Task { @MainActor in ready(port) } }
                case .failed(let e): finish(.failure(e))
                default: break
                }
            }
            listener.newConnectionHandler = { conn in
                conn.start(queue: .main)
                conn.receive(minimumIncompleteLength: 1, maximumLength: 16 * 1024) { data, _, _, _ in
                    let line = data.flatMap { String(data: $0, encoding: .utf8) }?.components(separatedBy: "\r\n").first ?? ""
                    guard line.contains("code=") || line.contains("error=") else { conn.cancel(); return }   // e.g. /favicon.ico
                    let html = "<html><body style=\"font:18px Georgia;text-align:center;padding-top:80px;background:#141a33;color:#f4ecdc\">🐰<br>Signed in. You can close this tab and go back to Bunnsuite.</body></html>"
                    let resp = "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(html.utf8.count)\r\nConnection: close\r\n\r\n\(html)"
                    conn.send(content: resp.data(using: .utf8), completion: .contentProcessed { _ in conn.cancel() })
                    finish(.success((listener.port?.rawValue ?? 0, line)))
                }
            }
            listener.start(queue: .main)
            DispatchQueue.main.asyncAfter(deadline: .now() + 300) { finish(.failure(GoogleError("Sign-in timed out."))) }
        }
    }

    // MARK: Tokens

    private func token(_ fields: [String: String]) async throws -> [String: Any] {
        guard let id = Self.clientID else { throw GoogleError("Google isn't set up in this build.") }
        var all = fields; all["client_id"] = id
        if let s = Self.clientSecret, !s.isEmpty { all["client_secret"] = s }
        var req = URLRequest(url: URL(string: "https://oauth2.googleapis.com/token")!)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.httpBody = Self.form(all).data(using: .utf8)
        let (data, resp) = try await URLSession.shared.data(for: req)
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        guard (resp as? HTTPURLResponse)?.statusCode == 200, let t = json["access_token"] as? String else {
            if json["error"] as? String == "invalid_grant" { signOut() }   // revoked or expired: back to signed out
            throw GoogleError((json["error_description"] ?? json["error"]) as? String ?? "Google sign-in failed.")
        }
        accessToken = (t, Date().addingTimeInterval((json["expires_in"] as? Double ?? 3600) - 60))
        return json
    }

    private func bearer() async throws -> String {
        if let a = accessToken, a.expires > Date() { return a.token }
        guard let refresh = Keychain.get(Self.keychainAccount) else { throw GoogleError("Not signed in to Google.") }
        _ = try await token(["refresh_token": refresh, "grant_type": "refresh_token"])
        return accessToken!.token
    }

    private func get(_ path: String, _ query: [URLQueryItem] = []) async throws -> Data {
        var c = URLComponents(string: "https://www.googleapis.com/calendar/v3/" + path)!
        if !query.isEmpty { c.queryItems = query }
        var req = URLRequest(url: c.url!)
        req.setValue("Bearer \(try await bearer())", forHTTPHeaderField: "Authorization")
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw GoogleError("Google Calendar error (\((resp as? HTTPURLResponse)?.statusCode ?? 0)).") }
        return data
    }

    // MARK: Calendar API

    func calendars() async throws -> [Cal] {
        Self.parseCalendars(try await get("users/me/calendarList"))
    }

    /// Events of every shown calendar between `from` and `to`, recurring ones expanded.
    func events(_ from: Date, _ to: Date, calendars: [Cal]) async throws -> [PlannerEvent] {
        let iso = ISO8601DateFormatter()
        var out: [PlannerEvent] = []
        for c in calendars {
            let data = try await get("calendars/\(Self.pathID(c.id))/events", [
                .init(name: "timeMin", value: iso.string(from: from)), .init(name: "timeMax", value: iso.string(from: to)),
                .init(name: "singleEvents", value: "true"), .init(name: "orderBy", value: "startTime"), .init(name: "maxResults", value: "250")])
            out += Self.parseEvents(data, calendar: c)
        }
        return out
    }

    func insert(title: String, start: Date, minutes: Int, notes: String) async throws {
        let iso = ISO8601DateFormatter()
        var req = URLRequest(url: URL(string: "https://www.googleapis.com/calendar/v3/calendars/primary/events")!)
        req.httpMethod = "POST"
        req.setValue("Bearer \(try await bearer())", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: [
            "summary": title, "description": notes,
            "start": ["dateTime": iso.string(from: start)], "end": ["dateTime": iso.string(from: start.addingTimeInterval(Double(minutes) * 60))]])
        let (_, resp) = try await URLSession.shared.data(for: req)
        guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw GoogleError("Couldn't save to Google Calendar.") }
    }

    // MARK: Pure parts (self-tested)

    nonisolated static func verifier() -> String {
        var b = [UInt8](repeating: 0, count: 48)
        _ = SecRandomCopyBytes(kSecRandomDefault, b.count, &b)
        return base64url(Data(b))
    }

    nonisolated static func challenge(_ verifier: String) -> String { base64url(Data(SHA256.hash(data: Data(verifier.utf8)))) }

    nonisolated static func base64url(_ d: Data) -> String {
        d.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }

    /// "GET /?state=x&code=y HTTP/1.1" -> code, state, error.
    nonisolated static func redirect(_ requestLine: String) -> (code: String?, state: String?, error: String?) {
        let parts = requestLine.split(separator: " ")
        guard parts.count >= 2, let items = URLComponents(string: "http://127.0.0.1" + parts[1])?.queryItems else { return (nil, nil, nil) }
        func v(_ n: String) -> String? { items.first { $0.name == n }?.value }
        return (v("code"), v("state"), v("error"))
    }

    nonisolated static func form(_ f: [String: String]) -> String {
        var allowed = CharacterSet.alphanumerics; allowed.insert(charactersIn: "-._~")
        return f.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")" }.joined(separator: "&")
    }

    nonisolated static func pathID(_ id: String) -> String {
        var allowed = CharacterSet.alphanumerics; allowed.insert(charactersIn: "-._~")
        return id.addingPercentEncoding(withAllowedCharacters: allowed) ?? id
    }

    nonisolated static func hex(_ s: String?) -> Int? {
        guard let s, s.hasPrefix("#"), s.count == 7 else { return nil }
        return Int(s.dropFirst(), radix: 16)
    }

    nonisolated static func parseCalendars(_ data: Data) -> [Cal] {
        let items = ((try? JSONSerialization.jsonObject(with: data)) as? [String: Any])?["items"] as? [[String: Any]] ?? []
        return items.compactMap { c in
            guard let id = c["id"] as? String else { return nil }
            return Cal(id: id, title: c["summaryOverride"] as? String ?? c["summary"] as? String ?? id,
                       hex: hex(c["backgroundColor"] as? String) ?? 0xC9A96B, primary: c["primary"] as? Bool ?? false)
        }
        .sorted { ($0.primary ? 0 : 1, $0.title) < ($1.primary ? 0 : 1, $1.title) }
    }

    /// Google's events JSON -> PlannerEvent. All-day "date" values are local midnights; cancelled instances are skipped.
    /// `ekID` holds the event's web link, which is how CalendarStore opens a Google event.
    nonisolated static func parseEvents(_ data: Data, calendar: Cal) -> [PlannerEvent] {
        let items = ((try? JSONSerialization.jsonObject(with: data)) as? [String: Any])?["items"] as? [[String: Any]] ?? []
        let iso = ISO8601DateFormatter(), day = DateFormatter()
        day.dateFormat = "yyyy-MM-dd"; day.timeZone = .current; day.locale = Locale(identifier: "en_US_POSIX")
        func when(_ o: Any?) -> (Date, Bool)? {
            guard let o = o as? [String: Any] else { return nil }
            if let t = o["dateTime"] as? String, let d = iso.date(from: t) { return (d, false) }
            if let t = o["date"] as? String, let d = day.date(from: t) { return (d, true) }
            return nil
        }
        return items.compactMap { e in
            guard e["status"] as? String != "cancelled", let id = e["id"] as? String, let (s, allDay) = when(e["start"]), let (end, _) = when(e["end"]) else { return nil }
            let people = (e["attendees"] as? [[String: Any]] ?? []).compactMap { ($0["displayName"] ?? $0["email"]) as? String }
            return PlannerEvent(id: "g|\(id)", title: e["summary"] as? String ?? "Untitled", start: s, end: end, allDay: allDay,
                                calendar: calendar.title, hex: calendar.hex, location: e["location"] as? String,
                                notes: e["description"] as? String, url: (e["hangoutLink"] as? String).flatMap(URL.init(string:)),
                                attendees: people, calID: calendar.id, ekID: e["htmlLink"] as? String)
        }
    }
}

struct GoogleError: LocalizedError {
    var message: String
    init(_ m: String) { message = m }
    var errorDescription: String? { message }
}

/// Resumes a continuation at most once across the listener's callbacks (all on the main queue).
private final class Once: @unchecked Sendable {
    private var done = false
    func take() -> Bool { if done { return false }; done = true; return true }
}

/// Generic-password items for Bunnsuite's own secrets.
enum Keychain {
    private static let service = "app.bunnsuite.google"

    static func get(_ account: String) -> String? {
        var out: AnyObject?
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: account, kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }

    static func set(_ value: String, account: String) {
        delete(account)
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: account, kSecValueData as String: Data(value.utf8)]
        SecItemAdd(q as CFDictionary, nil)
    }

    static func delete(_ account: String) {
        SecItemDelete([kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account] as CFDictionary)
    }
}

enum GoogleCalendarTests {
    static func run() {
        let c = SelfTest.check
        // RFC 7636 appendix B test vector.
        c(GoogleCalendar.challenge("dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk") == "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM", "google pkce S256")
        c(GoogleCalendar.verifier().count == 64, "google pkce verifier length")
        let r = GoogleCalendar.redirect("GET /?state=abc&code=4/xyz&scope=s HTTP/1.1")
        c(r.code == "4/xyz" && r.state == "abc" && r.error == nil, "google redirect code")
        c(GoogleCalendar.redirect("GET /?error=access_denied&state=abc HTTP/1.1").error == "access_denied", "google redirect error")
        c(GoogleCalendar.form(["a": "x y", "b": "1/2"]) == "a=x%20y&b=1%2F2", "google form encoding")
        let cals = GoogleCalendar.parseCalendars(Data(##"{"items":[{"id":"work@x","summary":"Work","backgroundColor":"#9fe1e7"},{"id":"me@gmail.com","summary":"Me","primary":true,"backgroundColor":"#ff0000"}]}"##.utf8))
        c(cals.map(\.id) == ["me@gmail.com", "work@x"] && cals[0].hex == 0xFF0000 && cals[0].primary, "google calendar list")
        let json = #"{"items":[{"id":"1","summary":"Standup","start":{"dateTime":"2026-12-14T09:00:00+01:00"},"end":{"dateTime":"2026-12-14T09:30:00+01:00"},"hangoutLink":"https://meet.google.com/abc","htmlLink":"https://calendar.google.com/e/1","attendees":[{"email":"a@x"},{"displayName":"Bo"}]},{"id":"2","summary":"Holiday","start":{"date":"2026-12-24"},"end":{"date":"2026-12-25"}},{"id":"3","status":"cancelled","start":{"date":"2026-12-24"},"end":{"date":"2026-12-25"}}]}"#
        let evs = GoogleCalendar.parseEvents(Data(json.utf8), calendar: cals[0])
        c(evs.count == 2 && evs[0].title == "Standup" && !evs[0].allDay && evs[0].start == ISO8601DateFormatter().date(from: "2026-12-14T08:00:00Z")
          && evs[0].attendees == ["a@x", "Bo"] && Planner.joinURL(evs[0])?.host == "meet.google.com", "google timed event")
        c(evs[1].allDay && Calendar.current.component(.day, from: evs[1].start) == 24 && evs[1].end.timeIntervalSince(evs[1].start) == 86400, "google all-day event")
    }
}
