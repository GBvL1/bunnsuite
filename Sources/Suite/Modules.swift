import SwiftUI
import Darwin
import BunnSDK

/// What sits next to a plugin's dylib. Written by scripts/apps.sh.
struct ModuleManifest: Codable, Equatable {
    var id: String
    var version: String
    /// "sdk<major>"; kept so a 0.7 app, whose decoder requires the field, can still read the file.
    var coreBuild: String
    /// BunnSDK version the dylib was built against ("1.0"). Nil = built against a specific core (0.7 era): can't load.
    var sdk: String?
}

/// Which SDK versions this Bunnsuite runs: same major, and the app's minor not above ours. See docs/sdk.md.
enum SDKVersion {
    static func accepts(_ app: String?, running: String = Bunn.sdkVersion) -> Bool {
        guard let app, let a = parts(app), let r = parts(running) else { return false }
        return a.0 == r.0 && a.1 <= r.1
    }
    private static func parts(_ v: String) -> (Int, Int)? {
        let p = v.split(separator: ".").compactMap { Int($0) }
        return p.count == 2 ? (p[0], p[1]) : nil
    }
}

enum ModuleError: LocalizedError {
    case wrongCore, openFailed(String), noEntry, notAModule
    var errorDescription: String? {
        switch self {
        case .wrongCore: "Needs a newer or older Bunnsuite."
        case .openFailed(let s): "Could not open it: \(s)"
        case .noEntry, .notAModule: "This isn't a Bunnsuite app."
        }
    }
}

enum ModuleLoader {
    static let dylib = "module.dylib", manifest = "manifest.json"

    nonisolated static func manifest(in dir: URL) -> ModuleManifest? {
        (try? Data(contentsOf: dir.appending(path: manifest))).flatMap { try? JSONDecoder().decode(ModuleManifest.self, from: $0) }
    }

    /// Checks the core build before dlopen: a mismatched dylib must never be mapped.
    @MainActor static func load(dir: URL) throws -> any SuiteModule {
        guard let m = manifest(in: dir), SDKVersion.accepts(m.sdk) else { throw ModuleError.wrongCore }
        guard let h = dlopen(dir.appending(path: dylib).path, RTLD_NOW | RTLD_LOCAL) else {
            throw ModuleError.openFailed(dlerror().map { String(cString: $0) } ?? "unknown")
        }
        guard let sym = dlsym(h, "bunnModule") else { throw ModuleError.noEntry }
        typealias Make = @convention(c) () -> UnsafeMutableRawPointer
        let obj = Unmanaged<AnyObject>.fromOpaque(unsafeBitCast(sym, to: Make.self)()).takeRetainedValue()
        guard let module = obj as? any SuiteModule, module.id == m.id else { throw ModuleError.notAModule }
        return module   // never dlclose: Swift metadata from it may still be referenced
    }
}

/// Installed and loaded apps: standard ones (Weather, Planner, Clock: shipped inside Bunnsuite, never removed) and downloaded ones.
@MainActor @Observable
final class ModuleRegistry {
    static let shared = ModuleRegistry()
    static let installedKey = "installedApps"

    nonisolated static var appsDir: URL {
        if let d = ProcessInfo.processInfo.environment["BUNN_APPS_DIR"] { return URL(fileURLWithPath: d) }   // self-test sandbox
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appending(path: "Bunnsuite/Apps")
    }
    nonisolated static func dir(_ id: String) -> URL { appsDir.appending(path: id) }

    /// Where the standard apps ship: Contents/Resources/Apps in the app, `standard/` next to a dev build (.build/Bunnsuite).
    nonisolated static var bundledDir: URL {
        if let d = ProcessInfo.processInfo.environment["BUNN_STANDARD_DIR"] { return URL(fileURLWithPath: d) }
        if Bundle.main.bundleURL.pathExtension == "app", let r = Bundle.main.resourceURL { return r.appending(path: "Apps") }
        return Bundle.main.executableURL!.deletingLastPathComponent().appending(path: "standard")
    }
    nonisolated static func bundled(_ id: String) -> URL { bundledDir.appending(path: id) }
    private static let order = ["weather", "planner", "clock"]

    /// Standard apps found in the bundle, in rail order.
    let standard: [String] = ((try? FileManager.default.contentsOfDirectory(atPath: ModuleRegistry.bundledDir.path)) ?? [])
        .filter { ModuleLoader.manifest(in: ModuleRegistry.bundled($0)) != nil }
        .sorted { (order.firstIndex(of: $0) ?? 99, $0) < (order.firstIndex(of: $1) ?? 99, $1) }
    func isStandard(_ id: String) -> Bool { standard.contains(id) }

    /// Downloaded ids, in install order. Empty for everyone after the store arrives: they pick their extras.
    private(set) var downloaded: [String] = UserDefaults.standard.string(forKey: installedKey)?.split(separator: ",").map(String.init) ?? []
    /// Standard apps, then downloads.
    var installed: [String] { standard + downloaded.filter { !standard.contains($0) } }

    /// The copy of `id` to load: a downloaded one when this SDK runs it and it is not older than the bundled one, else the bundled one.
    nonisolated static func copies(_ id: String) -> [URL] { copies(download: dir(id), bundled: bundled(id)) }
    nonisolated static func copies(download dl: URL, bundled b: URL) -> [URL] {
        guard let bm = ModuleLoader.manifest(in: b) else { return [dl] }
        if let dm = ModuleLoader.manifest(in: dl), SDKVersion.accepts(dm.sdk), dm.version.compare(bm.version, options: .numeric) != .orderedAscending {
            return [dl, b]
        }
        return [b]
    }
    /// The manifest of the copy that loads (or would load) for `id`.
    nonisolated static func current(_ id: String) -> ModuleManifest? { copies(id).lazy.compactMap { ModuleLoader.manifest(in: $0) }.first }
    private var loaded: [String: any SuiteModule] = [:]
    /// Installed but not loadable (wrong core build, damaged). The store offers to fetch them again.
    private(set) var broken: [String: String] = [:]

    var modules: [any SuiteModule] { installed.compactMap { loaded[$0] } }
    func module(_ id: String) -> (any SuiteModule)? { installed.contains(id) ? loaded[id] : nil }
    func isInstalled(_ id: String) -> Bool { installed.contains(id) }

    /// At launch: delete what was removed last session, then load and start the rest.
    func loadInstalled() {
        let fm = FileManager.default
        let keep = installed
        for dir in (try? fm.contentsOfDirectory(at: Self.appsDir, includingPropertiesForKeys: nil)) ?? [] where !keep.contains(dir.lastPathComponent) {
            try? fm.removeItem(at: dir)
        }
        for id in installed { start(id) }
    }

    /// After the store unpacked `id` into its folder.
    func didInstall(_ id: String) {
        if !installed.contains(id) { downloaded.append(id); save() }
        start(id)
    }

    func remove(_ id: String) {
        guard !isStandard(id) else { return }
        loaded[id]?.stop()
        downloaded.removeAll { $0 == id }; broken[id] = nil; save()
        // The folder goes at the next launch; the dylib stays mapped until then. Data in UserDefaults is kept.
    }

    private func start(_ id: String) {
        if loaded[id] != nil { Task { await loaded[id]?.launch() }; return }   // reinstall in the same session
        var why = ""
        for d in Self.copies(id) {   // a broken update falls back to the bundled copy
            do {
                let m = try ModuleLoader.load(dir: d)
                loaded[id] = m; broken[id] = nil; loadedVersion[id] = ModuleLoader.manifest(in: d)?.version
                Task { await m.launch() }
                return
            } catch { why = error.localizedDescription }
        }
        broken[id] = why
    }

    /// Version of the dylib that is mapped in this session (an update waits for a relaunch).
    private(set) var loadedVersion: [String: String] = [:]

    /// Self-test: every installed app, plus any unpacked in a folder named by BUNN_PLUGINS.
    func runAllTests() {
        var mods = modules
        for id in standard where !mods.contains(where: { $0.id == id }) {
            if let m = Self.copies(id).lazy.compactMap({ try? ModuleLoader.load(dir: $0) }).first { mods.append(m) }
        }
        if let dir = ProcessInfo.processInfo.environment["BUNN_PLUGINS"] {
            for d in (try? FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: dir), includingPropertiesForKeys: nil)) ?? [] {
                if let m = try? ModuleLoader.load(dir: d), !mods.contains(where: { $0.id == m.id }) { mods.append(m) }
            }
        }
        for m in mods { m.runTests { SelfTest.check($0, "\(m.id): \($1)") } }
        print("module tests: \(mods.map(\.id).sorted().joined(separator: ", ").nilIfEmpty ?? "none installed")")
    }

    private func save() { UserDefaults.standard.set(downloaded.joined(separator: ","), forKey: Self.installedKey) }
}

private extension String { var nilIfEmpty: String? { isEmpty ? nil : self } }
