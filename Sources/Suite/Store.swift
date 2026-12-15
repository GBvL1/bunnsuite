import SwiftUI
import CryptoKit
import BunnSDK

/// One downloadable app in the catalog (`apps.json`). Several entries may share an id: one per core build.
struct CatalogApp: Codable, Identifiable, Hashable {
    var id: String
    var title: String
    var subtitle: String
    var about: String
    var symbol: String
    var version: String
    var coreBuild: String   // "sdk<major>"
    var sdk: String?        // BunnSDK version it was built against
    var file: String        // zip, relative to the catalog or absolute
    var size: Int
    var sig: String         // base64 Ed25519 over `StoreCrypto.message`
    var tint: [String]?     // two hex colours for the card art
    var mascot: Mascot?     // the app's logo bunny (SDK 1.5); nil draws the plain white bunny
}
/// `schema` 1 = this format. The published catalog keeps every older entry, so Macs on an older core keep their matching apps.
struct Catalog: Codable { var schema: Int?; var apps: [CatalogApp] }

enum StoreCrypto {
    /// What the signature covers: the app's identity and the exact zip bytes, so a valid zip can't be passed off as another app or version.
    static func message(_ a: CatalogApp, zip: Data) -> Data { Data("\(a.id)|\(a.version)|\(a.sdk ?? a.coreBuild)|".utf8) + zip }

    static func verify(_ a: CatalogApp, zip: Data, key: String = StoreKey.publicKey) -> Bool {
        guard let raw = Data(base64Encoded: key), let sig = Data(base64Encoded: a.sig),
              let pub = try? Curve25519.Signing.PublicKey(rawRepresentation: raw) else { return false }
        return pub.isValidSignature(sig, for: message(a, zip: zip))
    }
}

enum StoreError: LocalizedError {
    case offline, badSignature, badPackage, unavailable
    var errorDescription: String? {
        switch self {
        case .offline: "Couldn't reach the store. Check your connection."
        case .badSignature: "That download didn't pass the safety check, so it wasn't installed."
        case .badPackage: "The download was damaged."
        case .unavailable: "Not available for this version of Bunnsuite yet."
        }
    }
}

enum Install: Equatable { case idle, downloading(Double), installing, failed(String) }

/// The catalog and installs. Fetches when the store opens (at most every 10 minutes), never in the background.
@MainActor @Observable
final class AppStore {
    static let shared = AppStore()
    static let chosenKey = "storeChosen"
    /// BUNN_CATALOG: a folder or apps.json for local testing, or another URL.
    nonisolated static let catalogLocation: String = ProcessInfo.processInfo.environment["BUNN_CATALOG"] ?? "https://gbvl1.github.io/bunnsuite/apps/apps.json"

    private(set) var all: [CatalogApp] = []
    private(set) var loading = false
    private(set) var offline = false
    var state: [String: Install] = [:]
    var focus: String?                 // an app to open the detail sheet on
    private(set) var needsRestart = false
    @ObservationIgnored private var fetched = Date.distantPast

    /// What this core can install: for each app, the entry built for it.
    var apps: [CatalogApp] { Self.newest(all) }

    /// For each app, its newest version this Bunnsuite can run (its SDK is accepted).
    nonisolated static func newest(_ list: [CatalogApp], running: String = Bunn.sdkVersion) -> [CatalogApp] {
        Dictionary(grouping: list.filter { SDKVersion.accepts($0.sdk, running: running) }, by: \.id).values
            .compactMap { $0.max { $0.version.compare($1.version, options: .numeric) == .orderedAscending } }
            .sorted { $0.title < $1.title }
    }
    /// Apps that need a newer Bunnsuite (built for a later SDK).
    var unavailable: [CatalogApp] { Dictionary(grouping: all.filter { $0.sdk != nil && !SDKVersion.accepts($0.sdk) }, by: \.id).values.compactMap(\.first).filter { a in !apps.contains { $0.id == a.id } } }
    var updates: [CatalogApp] {
        apps.filter { a in
            guard ModuleRegistry.shared.isInstalled(a.id) else { return false }
            let m = ModuleRegistry.current(a.id)
            return m.map { a.version.compare($0.version, options: .numeric) == .orderedDescending || !SDKVersion.accepts($0.sdk) } ?? true
        }
    }

    /// Installed apps from the 0.7 era (built for one exact core) can't load on the SDK: fetch their SDK builds quietly.
    private func repairForNewCore() {
        for a in apps where ModuleRegistry.shared.isInstalled(a.id) && !SDKVersion.accepts(ModuleRegistry.current(a.id)?.sdk) {
            Task { await get(a) }
        }
    }

    func refreshIfStale(force: Bool = false) {
        guard !loading, force || Date().timeIntervalSince(fetched) > 600 else { return }
        Task { await refresh() }
    }

    func refresh() async {
        loading = true; defer { loading = false }
        do {
            let data = try await Self.read(Self.catalogLocation)
            all = try JSONDecoder().decode(Catalog.self, from: data).apps
            offline = false; fetched = Date()
            try? data.write(to: Self.cacheFile)
            repairForNewCore()
        } catch {
            if all.isEmpty, let d = try? Data(contentsOf: Self.cacheFile), let c = try? JSONDecoder().decode(Catalog.self, from: d) { all = c.apps }
            offline = true
        }
    }

    func get(_ a: CatalogApp) async {
        switch state[a.id] { case .downloading, .installing: return; default: break }
        state[a.id] = .downloading(0)
        do {
            let zip = try await download(a)
            guard StoreCrypto.verify(a, zip: zip) else { throw StoreError.badSignature }   // never unpack or load unverified code
            state[a.id] = .installing
            try await Self.unpack(zip, for: a)
            let wasLoaded = ModuleRegistry.shared.loadedVersion[a.id]
            ModuleRegistry.shared.didInstall(a.id)
            if let wasLoaded, wasLoaded != a.version { needsRestart = true }
            state[a.id] = .idle
        } catch {
            state[a.id] = .failed((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
        }
    }

    // MARK: automatic updates

    static let autoKey = "autoUpdateApps"
    @ObservationIgnored private var scheduler: NSBackgroundActivityScheduler?

    /// One system-scheduled check a day (the system batches it with other work), no timers. New versions install in the
    /// background and take effect at the next launch. Off in Settings = nothing is scheduled; the Store still shows Update buttons.
    func scheduleAutoUpdates() {
        scheduler?.invalidate(); scheduler = nil
        guard Bundle.main.bundleIdentifier != nil, Bunn.shared.object(forKey: Self.autoKey) as? Bool ?? true else { return }
        let s = NSBackgroundActivityScheduler(identifier: "app.bunnsuite.appupdates")
        s.repeats = true; s.interval = 24 * 3600; s.tolerance = 2 * 3600; s.qualityOfService = .utility
        s.schedule { done in
            Task { @MainActor in await AppStore.shared.updateAll(); done(.finished) }
        }
        scheduler = s
    }

    /// Refresh the catalog and install every newer version of an installed app.
    func updateAll() async {
        await refresh()
        for a in updates { await get(a) }
    }

    func remove(_ id: String) { ModuleRegistry.shared.remove(id); state[id] = .idle }

    /// Reopens the app so an updated plugin replaces the one still mapped from before.
    func relaunch() {
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: .init()) { _, _ in
            DispatchQueue.main.async { NSApp.terminate(nil) }
        }
    }

    // MARK: transport

    nonisolated private static var cacheFile: URL {
        ModuleRegistry.appsDir.deletingLastPathComponent().appending(path: "catalog.json")
    }

    /// A URL, or a local path (a folder is read as <folder>/apps.json).
    nonisolated static func url(_ location: String, relativeTo base: String = AppStore.catalogLocation) -> URL {
        if location.hasPrefix("http") || location.hasPrefix("/") { return location.hasPrefix("/") ? URL(fileURLWithPath: location) : URL(string: location)! }
        if base.hasPrefix("http") { return URL(string: location, relativeTo: URL(string: base))!.absoluteURL }
        var dir = URL(fileURLWithPath: base)
        if dir.pathExtension == "json" { dir.deleteLastPathComponent() }
        return dir.appending(path: location)
    }

    nonisolated static func read(_ location: String) async throws -> Data {
        var u = url(location)
        if !u.isFileURL { return try await fetch(u) }
        if (try? u.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true { u.append(path: "apps.json") }
        return try Data(contentsOf: u)
    }

    nonisolated private static func fetch(_ u: URL) async throws -> Data {
        do {
            let (d, r) = try await URLSession.shared.data(from: u)
            guard (r as? HTTPURLResponse)?.statusCode == 200 else { throw StoreError.offline }
            return d
        } catch { throw StoreError.offline }
    }

    private func download(_ a: CatalogApp) async throws -> Data {
        let u = Self.url(a.file)
        if u.isFileURL { return try Data(contentsOf: u) }
        do {
            let (bytes, resp) = try await URLSession.shared.bytes(from: u)
            guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw StoreError.offline }
            var out = Data(); out.reserveCapacity(a.size)
            let total = Double(max(a.size, Int(resp.expectedContentLength)))
            var n = 0
            for try await b in bytes {
                out.append(b); n += 1
                if n % 32_768 == 0 { state[a.id] = .downloading(min(Double(n) / total, 1)) }
            }
            return out
        } catch let e as StoreError { throw e } catch { throw StoreError.offline }
    }

    /// Unzips into a temporary folder, checks the manifest against the catalog entry, then swaps it into place.
    nonisolated static func unpack(_ zip: Data, for a: CatalogApp) async throws {
        try await Task.detached {
            let fm = FileManager.default
            let tmp = fm.temporaryDirectory.appending(path: "bunn-\(UUID().uuidString)")
            defer { try? fm.removeItem(at: tmp) }
            try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
            let zipFile = tmp.appending(path: "app.zip"), out = tmp.appending(path: "out")
            try zip.write(to: zipFile)
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            p.arguments = ["-x", "-k", zipFile.path, out.path]
            try p.run(); p.waitUntilExit()
            guard p.terminationStatus == 0, let m = ModuleLoader.manifest(in: out), m.id == a.id, m.version == a.version, m.sdk == a.sdk,
                  fm.fileExists(atPath: out.appending(path: ModuleLoader.dylib).path) else { throw StoreError.badPackage }
            let dest = ModuleRegistry.dir(a.id)
            try fm.createDirectory(at: ModuleRegistry.appsDir, withIntermediateDirectories: true)
            try? fm.removeItem(at: dest)   // a mapped dylib keeps its inode; the new folder is a new file
            try fm.moveItem(at: out, to: dest)
        }.value
    }
}

enum StoreTests {
    static func run() {
        let c = SelfTest.check
        let key = Curve25519.Signing.PrivateKey()
        let pub = key.publicKey.rawRepresentation.base64EncodedString()
        let zip = Data("pretend zip".utf8)
        var a = CatalogApp(id: "commute", title: "T", subtitle: "", about: "", symbol: "x", version: "1.0", coreBuild: "sdk1", sdk: "1.0", file: "x.zip", size: 1, sig: "")
        a.sig = (try! key.signature(for: StoreCrypto.message(a, zip: zip))).base64EncodedString()
        c(StoreCrypto.verify(a, zip: zip, key: pub), "store: a good signature is accepted")
        c(!StoreCrypto.verify(a, zip: zip + Data([0]), key: pub), "store: a changed download is refused")
        var other = a; other.version = "1.1"
        c(!StoreCrypto.verify(other, zip: zip, key: pub), "store: a signature can't be moved to another version")
        c(!StoreCrypto.verify(a, zip: zip, key: Curve25519.Signing.PrivateKey().publicKey.rawRepresentation.base64EncodedString()), "store: another key is refused")
        c(!StoreCrypto.verify(a, zip: zip, key: "not base64"), "store: a broken key is refused")
        c(AppStore.url("a.zip", relativeTo: "/tmp/x/apps.json").path == "/tmp/x/a.zip" && AppStore.url("a.zip", relativeTo: "https://h.io/p/apps.json").absoluteString == "https://h.io/p/a.zip", "store: file paths resolve next to the catalog")
        c(ModuleLoader.manifest(in: URL(fileURLWithPath: "/nonexistent")) == nil, "store: no manifest, no module")
        // Which copy of a standard app loads.
        let fm = FileManager.default, t = fm.temporaryDirectory.appending(path: "bunn-std-\(UUID().uuidString)")
        let dl = t.appending(path: "dl"), b = t.appending(path: "b")
        func put(_ d: URL, _ v: String, _ sdk: String) {
            try? fm.createDirectory(at: d, withIntermediateDirectories: true)
            try? JSONEncoder().encode(ModuleManifest(id: "clock", version: v, coreBuild: "sdk1", sdk: sdk)).write(to: d.appending(path: ModuleLoader.manifest))
        }
        put(b, "1.2", "1.0")
        c(ModuleRegistry.copies(download: dl, bundled: b) == [b], "standard: no download, the bundled copy loads")
        put(dl, "1.10", "1.0")
        c(ModuleRegistry.copies(download: dl, bundled: b) == [dl, b], "standard: a newer download loads first, bundled as fallback")
        put(dl, "1.1", "1.0")
        c(ModuleRegistry.copies(download: dl, bundled: b) == [b], "standard: an older download is ignored")
        put(dl, "2.0", "9.0")
        c(ModuleRegistry.copies(download: dl, bundled: b) == [b], "standard: a download for a newer SDK is ignored")
        try? fm.removeItem(at: t)
        var v9 = a; v9.version = "0.9"; var v10 = a; v10.version = "0.10"; var newer = a; newer.version = "9.0"; newer.sdk = "2.0"; var minor = a; minor.version = "0.11"; minor.sdk = "1.1"; var old = a; old.version = "0.1"; old.sdk = nil
        let picked = AppStore.newest([v9, v10, newer, minor, old], running: "1.0")
        c(picked.count == 1 && picked.first?.version == "0.10", "store: newest version the running SDK accepts (0.10 > 0.9; a newer major, a newer minor and a 0.7-era entry are ignored)")
        c(SDKVersion.accepts("1.0", running: "1.2") && !SDKVersion.accepts("1.3", running: "1.2") && !SDKVersion.accepts("2.0", running: "1.9") && !SDKVersion.accepts(nil), "store: SDK compatibility rule (same major, app minor not above ours)")
        c((try? JSONDecoder().decode(Catalog.self, from: Data(#"{"schema":2,"future":true,"apps":[]}"#.utf8)))?.schema == 2, "store: a newer catalog with unknown fields still reads")
        let env = ProcessInfo.processInfo.environment
        if env["BUNN_APPS_DIR"] != nil, env["BUNN_CATALOG"] != nil { MainActor.assumeIsolated { endToEnd() } }
    }

    /// Real install against a local catalog (BUNN_CATALOG) into a sandbox folder (BUNN_APPS_DIR): signed ok, tampered refused, remove.
    @MainActor private static func endToEnd() {
        let c = SelfTest.check, store = AppStore.shared, reg = ModuleRegistry.shared
        func wait(_ work: @escaping @MainActor () async -> Void) {
            var done = false
            Task { await work(); done = true }
            while !done { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
        }
        wait { await store.refresh() }
        guard let a = store.apps.first(where: { $0.id == "commute" }) else { c(false, "store e2e: catalog lists commute for this core build"); return }
        // Tampered copy first: must be refused and must leave nothing behind.
        let fm = FileManager.default
        let bad = fm.temporaryDirectory.appending(path: "bunn-bad-\(UUID().uuidString)")
        try? fm.createDirectory(at: bad, withIntermediateDirectories: true)
        let src = AppStore.url(a.file)
        var zip = (try? Data(contentsOf: src)) ?? Data()
        zip[zip.count / 2] ^= 0xFF
        let badZip = bad.appending(path: "bad.zip"); try? zip.write(to: badZip)
        var evil = a; evil.file = badZip.path
        wait { await store.get(evil) }
        c(!reg.isInstalled("commute") && { if case .failed = store.state["commute"] { true } else { false } }(), "store e2e: a tampered download is refused")
        store.state["commute"] = .idle
        wait { await store.get(a) }
        c(store.state["commute"] == .idle && reg.isInstalled("commute") && reg.module("commute")?.title == "Bunntravel", "store e2e: signed app installs and loads")
        c(Suite.available == Suite.builtIn + ["commute"], "store e2e: it joins the rail")
        reg.module("commute")?.runTests { c($0, "commute (installed): \($1)") }
        store.remove("commute")
        c(!reg.isInstalled("commute") && Suite.available == Suite.builtIn, "store e2e: remove takes it off the rail")
        try? fm.removeItem(at: bad)
        // A standard app: the store copy goes next to the bundled one, a broken one falls back, and it can't be removed.
        if let ck = store.apps.first(where: { $0.id == "clock" }), reg.isStandard("clock") {
            c(!store.updates.contains { $0.id == "clock" }, "standard e2e: the same version as the bundled copy is no update")
            wait { await store.get(ck) }
            c(ModuleRegistry.copies("clock") == [ModuleRegistry.dir("clock"), ModuleRegistry.bundled("clock")], "standard e2e: the store copy loads first")
            try? Data("not a dylib".utf8).write(to: ModuleRegistry.dir("clock").appending(path: ModuleLoader.dylib))
            c(ModuleRegistry.copies("clock").lazy.compactMap { try? ModuleLoader.load(dir: $0) }.first?.id == "clock", "standard e2e: a broken store copy falls back to the bundled one")
            store.remove("clock")
            c(reg.isInstalled("clock") && Suite.builtIn.contains("clock"), "standard e2e: it can't be removed")
        } else { c(false, "standard e2e: catalog lists clock and the bundle has it") }
        print("store e2e ok")
    }
}
