import SwiftUI
import AppKit
import CryptoKit
import BunnSDK

/// Keeps each app's synced settings and data in step between Macs. Off until the user signs in. Every app's own defaults domain
/// (`Bunn.defaults(for:)`) is mirrored key by key into the `records` table; keys an app lists in `localKeys` never leave the Mac.
/// Push: a debounced look at the domains when anything changes. Pull: at launch, when the app comes to the front, and live over a
/// Realtime socket that is only open while the app is in front (no polling, no idle timer).
@MainActor @Observable final class SyncEngine {
    static let shared = SyncEngine()
    /// Cross-app keys that sync (the rest of the suite domain is this Mac's: installed apps, selected app).
    static let suiteKeys: Set<String> = ["tempUnit", "windUnit", "suiteOrder"]

    private(set) var session: SyncClient.Session? = SyncKeychain.load()
    private(set) var status = ""
    private(set) var busy = false
    var enabled: Bool { didSet { Bunn.shared.set(enabled, forKey: "syncOn"); if enabled { Task { await syncNow() }; connect() } else { disconnect() } } }

    @ObservationIgnored private let client = SyncClient()
    /// Apps installed on the user's other Macs (ids), from their `installed:<device>` rows. Never written into any domain.
    private(set) var remoteApps: [String: [String]] = [:]       // device -> app ids
    var otherMacApps: [String] { Array(Set(remoteApps.values.flatMap { $0 })).sorted() }
    @ObservationIgnored private var sent: [String: String] = [:]     // "app|key" -> base64 plist last pushed or applied
    /// Keys this Mac has pushed or applied, kept across launches: one that later disappears from its domain is pushed as a deletion.
    @ObservationIgnored private var synced: Set<String> = Set(Bunn.shared.stringArray(forKey: "syncedKeys") ?? []) {
        didSet { Bunn.shared.set(Array(synced).sorted(), forKey: "syncedKeys") }
    }
    @ObservationIgnored private var pending: Task<Void, Never>?
    @ObservationIgnored private var verifier: String?
    @ObservationIgnored private var socket: URLSessionWebSocketTask?
    @ObservationIgnored private var heartbeat: Task<Void, Never>?
    @ObservationIgnored private var started = false
    @ObservationIgnored private let device: String = {
        if let d = Bunn.shared.string(forKey: "syncDevice") { return d }
        let d = UUID().uuidString; Bunn.shared.set(d, forKey: "syncDevice"); return d
    }()
    @ObservationIgnored private var since: String? {
        get { UserDefaults.standard.string(forKey: "syncSince") }
        set { Bunn.shared.set(newValue, forKey: "syncSince") }
    }

    private init() { enabled = Bunn.shared.object(forKey: "syncOn") as? Bool ?? true }

    /// Called once at launch. Does nothing for a signed-out user.
    func start() {
        guard !started, Bundle.main.bundleIdentifier != nil else { return }
        started = true
        Pairing.startMirroring()
        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.changed() }
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in guard let self, self.active else { return }; await self.syncNow(); self.connect() }
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in if !Self.always { self?.disconnect() } }
        }
        if let login = ProcessInfo.processInfo.environment["BUNN_SYNC_AUTOLOGIN"], session == nil {   // test instances only
            let p = login.split(separator: ":", maxSplits: 1).map(String.init)
            if p.count == 2 { Task { await signIn(email: p[0], password: p[1]) } }
        } else if active { Task { await syncNow(); if Self.always { connect() } } }
    }

    private static let always = ProcessInfo.processInfo.environment["BUNN_SYNC_ALWAYS"] != nil   // keep the socket open (test instances)
    private var active: Bool { session != nil && enabled }

    // MARK: Accounts

    func signIn(email: String, password: String) async {
        await run("Signing in…") { self.adopt(try await self.client.signIn(email: email, password: password)) }
    }
    func signUp(email: String, password: String) async {
        await run("Creating account…") {
            if let s = try await self.client.signUp(email: email, password: password) { self.adopt(s) }
            else { self.status = "Check your email for a confirmation link, then sign in." }
        }
    }
    func startGoogle() {
        let v = SyncClient.verifier(); verifier = v
        NSWorkspace.shared.open(SyncClient.googleURL(challenge: SyncClient.challenge(v)))
        status = "Finish signing in with Google in your browser…"
    }
    /// `bunnsuite://auth?code=…` from the browser.
    func finishGoogle(_ url: URL) async {
        let q = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        guard let code = q.first(where: { $0.name == "code" })?.value, let v = verifier else {
            status = q.first(where: { $0.name == "error_description" })?.value ?? "Sign-in was cancelled."; return
        }
        verifier = nil
        await run("Signing in…") { self.adopt(try await self.client.exchange(code: code, verifier: v)) }
    }
    func signOut() async {
        if let s = session { await client.signOut(s) }
        forget(); status = ""
    }
    func deleteAccount() async {
        guard let s = try? await fresh() else { return }
        await run("Deleting…") { try await self.client.deleteAccount(s); self.forget(); self.status = "Your account and synced data are deleted." }
    }
    private func forget() { disconnect(); session = nil; SyncKeychain.save(nil); sent = [:]; synced = []; remoteApps = [:]; since = nil }
    private func adopt(_ s: SyncClient.Session) {
        session = s; SyncKeychain.save(s); enabled = true; status = ""
        Task { await syncNow(); connect() }
    }
    private func run(_ message: String, _ work: @escaping () async throws -> Void) async {
        busy = true; status = message
        do { try await work(); if status == message { status = "" } } catch { status = error.localizedDescription }
        busy = false
    }
    private func fresh() async throws -> SyncClient.Session {
        guard var s = session else { throw SyncClient.Failure.badResponse }
        if s.expires.timeIntervalSinceNow < 60 {
            do { s = try await client.refresh(s) } catch SyncClient.Failure.http(let c, _) where c == 400 || c == 401 { forget(); status = "Signed out. Sign in again."; throw SyncClient.Failure.badResponse }
            session = s; SyncKeychain.save(s)
            sendToken(s.access)
        }
        return s
    }

    // MARK: Domains

    private struct Domain { var app: String; var store: UserDefaults; var name: String; var local: Set<String> }
    private var domains: [Domain] {
        let prefix = Bunn.domainPrefix
        var d = ModuleRegistry.shared.modules.map { Domain(app: $0.id, store: Bunn.defaults(for: $0.id), name: prefix + $0.id, local: $0.localKeys) }
        d.append(Domain(app: "suite", store: Bunn.shared, name: prefix + "suite", local: []))
        d.append(Domain(app: "partner", store: Bunn.defaults(for: "partner"), name: prefix + "partner", local: []))   // the pairing, see Pairing.mirror
        return d
    }
    private func syncable(_ d: Domain, _ k: String) -> Bool {
        if d.app == "suite" { return Self.suiteKeys.contains(k) }
        return !d.local.contains { $0.hasSuffix("|") ? k.hasPrefix($0) : k == $0 }
    }

    // MARK: Push and pull

    private func changed() {
        guard active else { return }
        pending?.cancel()
        pending = Task { try? await Task.sleep(for: .seconds(2)); if !Task.isCancelled { await pushChanged() } }
    }

    func syncNow() async {
        guard active, !busy else { return }
        busy = true; defer { busy = false }
        do {
            let s = try await fresh()
            let t = tombstones(domains)   // before pulling, or the server's copy would bring a deleted key back
            if !t.rows.isEmpty { try await client.push(s, rows: t.rows); for id in t.ids { sent[id] = nil }; synced.subtract(t.ids) }
            let rows = try await client.pull(s, since: since)
            apply(rows)
            try await pushChanged(s)
            status = ""
        } catch { status = "Sync paused: \(error.localizedDescription)"; if Self.always { FileHandle.standardError.write(Data("sync: \(error)\n".utf8)) } }
    }

    private func pushChanged() async { if let s = try? await fresh() { do { try await pushChanged(s) } catch { status = "Sync paused: \(error.localizedDescription)" } } }

    /// A key synced before and now missing was removed here: tell the other Macs.
    private func tombstones(_ all: [Domain]) -> (rows: [SyncClient.Row], ids: Set<String>) {
        var rows: [SyncClient.Row] = [], ids: Set<String> = []
        for d in all {
            let present = UserDefaults.standard.persistentDomain(forName: d.name) ?? [:]
            for id in synced where id.hasPrefix(d.app + "|") {
                let k = String(id.dropFirst(d.app.count + 1))
                if present[k] == nil, syncable(d, k) { rows.append(.init(app: d.app, key: k, value: .init(plist: ""), updated_at: nil, device: device, deleted: true)); ids.insert(id) }
            }
        }
        return (rows, ids)
    }

    private func pushChanged(_ s: SyncClient.Session) async throws {
        var rows: [SyncClient.Row] = [], marks: [String: String] = [:], gone: Set<String> = []
        let all = domains
        for d in all {
            let present = UserDefaults.standard.persistentDomain(forName: d.name) ?? [:]
            for (k, v) in present where syncable(d, k) {
                guard let enc = SyncClient.encode(v), sent[d.app + "|" + k] != enc.plist else { continue }
                rows.append(.init(app: d.app, key: k, value: enc, updated_at: nil, device: device)); marks[d.app + "|" + k] = enc.plist
            }
        }
        let t = tombstones(all); rows += t.rows; gone = t.ids
        // This Mac's list of installed apps, one row per Mac so Macs never overwrite each other.
        if let enc = SyncClient.encode(["apps": ModuleRegistry.shared.installed] as [String: Any]), sent["suite|installed:" + device] != enc.plist {
            rows.append(.init(app: "suite", key: "installed:" + device, value: enc, updated_at: nil, device: device)); marks["suite|installed:" + device] = enc.plist
        }
        for chunk in stride(from: 0, to: rows.count, by: 200).map({ Array(rows[$0..<min($0 + 200, rows.count)]) }) { try await client.push(s, rows: chunk) }
        sent.merge(marks) { $1 }
        for id in gone { sent[id] = nil }
        synced = synced.subtracting(gone).union(marks.keys.filter { !$0.hasPrefix("suite|installed:") })
    }

    /// Writes rows from the server into the domains (no echo: `sent` is updated so they are not pushed back).
    func apply(_ rows: [SyncClient.Row]) {
        let all = domains
        var changedKeys: [String: Set<String>] = [:]
        for r in rows {
            if let t = r.updated_at, t > (since ?? "") { since = t }
            if r.app == "suite", r.key.hasPrefix("installed:") {
                if r.key != "installed:" + device, let apps = (SyncClient.decode(r.value) as? [String: Any])?["apps"] as? [String] { remoteApps[r.key] = apps }
                continue
            }
            let id = r.app + "|" + r.key
            if r.deleted == true {
                if let d = all.first(where: { $0.app == r.app }), syncable(d, r.key), d.store.object(forKey: r.key) != nil {
                    d.store.removeObject(forKey: r.key); changedKeys[r.app, default: []].insert(r.key)
                }
                sent[id] = nil; synced.remove(id); continue
            }
            guard let d = all.first(where: { $0.app == r.app }), syncable(d, r.key), let v = SyncClient.decode(r.value) else { continue }
            synced.insert(id)
            if let cur = d.store.object(forKey: r.key).flatMap(SyncClient.encode), cur.plist == r.value.plist { sent[id] = r.value.plist; continue }
            d.store.set(v, forKey: r.key); sent[id] = r.value.plist
            changedKeys[r.app, default: []].insert(r.key)
        }
        for (app, keys) in changedKeys { ModuleRegistry.shared.module(app)?.dataChanged(keys) }
        if changedKeys["partner"] != nil { Pairing.adoptSynced() }
    }

    // MARK: Realtime (only while the app is in front)

    private let topic = "realtime:public:records"
    private func connect() {
        guard active, socket == nil, let s = session else { return }
        var c = URLComponents(url: SyncClient.url.appendingPathComponent("realtime/v1/websocket"), resolvingAgainstBaseURL: false)!
        c.scheme = "wss"; c.queryItems = [.init(name: "apikey", value: SyncClient.key), .init(name: "vsn", value: "1.0.0")]
        let t = URLSession.shared.webSocketTask(with: c.url!); socket = t; t.resume()
        send(["topic": topic, "event": "phx_join", "ref": "1", "payload": ["config": ["broadcast": ["ack": false, "self": false], "presence": ["key": ""],
              "postgres_changes": [["event": "*", "schema": "public", "table": "records", "filter": "user_id=eq.\(s.userID)"]]], "access_token": s.access]])
        listen(t)
        heartbeat = Task { [weak self] in
            while !Task.isCancelled { try? await Task.sleep(for: .seconds(25)); self?.send(["topic": "phoenix", "event": "heartbeat", "payload": [:], "ref": "hb"]) }
        }
    }
    private func disconnect() { heartbeat?.cancel(); heartbeat = nil; socket?.cancel(with: .goingAway, reason: nil); socket = nil }
    private func sendToken(_ jwt: String) { send(["topic": topic, "event": "access_token", "payload": ["access_token": jwt], "ref": "tok"]) }
    private func send(_ m: [String: Any]) {
        guard let t = socket, let d = try? JSONSerialization.data(withJSONObject: m), let s = String(data: d, encoding: .utf8) else { return }
        t.send(.string(s)) { _ in }
    }
    private func listen(_ t: URLSessionWebSocketTask) {
        t.receive { [weak self] result in
            guard case .success(let msg) = result, case .string(let text) = msg else { Task { @MainActor in if self?.socket === t { self?.disconnect() } }; return }
            Task { @MainActor in
                guard let self, self.socket === t else { return }
                self.handle(text); self.listen(t)
            }
        }
    }
    private func handle(_ text: String) {
        guard let j = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any], j["event"] as? String == "postgres_changes",
              let p = j["payload"] as? [String: Any], let data = p["data"] as? [String: Any], let rec = data["record"],
              let d = try? JSONSerialization.data(withJSONObject: rec), let row = try? JSONDecoder().decode(SyncClient.Row.self, from: d) else { return }
        apply([row])
    }
}
