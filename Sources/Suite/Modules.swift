import SwiftUI
import Darwin

/// An app the store downloads (Bunntravel, Bunnshare, later ones). Its dylib exports `bunnModule`,
/// a C function returning a retained instance of a class that conforms to this.
/// shortcut: plugins use @testable import BunnKit, upgrade to a public API if third parties ever write apps.
@MainActor protocol SuiteModule: AnyObject {
    /// Rail id, `bunnsuite://<id>` host and catalog id. Keeps the old SuiteApp raw value so saved data and links still work.
    var id: String { get }
    var title: String { get }
    var symbol: String { get }
    func root() -> AnyView
    /// Row in the menu bar pop-up; nil when the app has nothing to say.
    func peekRow(_ palette: Palette) -> AnyView?
    /// Mark in the menu bar label (a problem on the pinned trip, an unread photo); nil when quiet.
    func labelMark() -> AnyView?
    func settingsCard(_ palette: Palette) -> AnyView?
    /// Once after loading: plan background work, refresh feeds. Never prompts.
    func launch() async
    /// The menu bar pop-up opened.
    func menuOpened()
    /// Removed in the store: stop timers, alerts and network until the next launch.
    func stop()
    func handle(url: URL)
    func runTests(_ check: (Bool, String) -> Void)
}

/// What sits next to a plugin's dylib. Written by scripts/apps.sh.
struct ModuleManifest: Codable, Equatable {
    var id: String
    var version: String
    /// CoreBuild.id of the core the dylib was built against. Any other core would crash it, so it is not loaded.
    var coreBuild: String
}

enum ModuleError: LocalizedError {
    case wrongCore, openFailed(String), noEntry, notAModule
    var errorDescription: String? {
        switch self {
        case .wrongCore: "Built for another Bunnsuite version."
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
        guard let m = manifest(in: dir), m.coreBuild == CoreBuild.id else { throw ModuleError.wrongCore }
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

/// The downloaded apps that are installed and loaded. Built-ins (weather, planner, clock) are not here.
@MainActor @Observable
final class ModuleRegistry {
    static let shared = ModuleRegistry()
    static let installedKey = "installedApps"

    nonisolated static var appsDir: URL {
        if let d = ProcessInfo.processInfo.environment["BUNN_APPS_DIR"] { return URL(fileURLWithPath: d) }   // self-test sandbox
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appending(path: "Bunnsuite/Apps")
    }
    nonisolated static func dir(_ id: String) -> URL { appsDir.appending(path: id) }

    /// Installed ids, in install order. Empty for everyone after the store arrives: they pick their extras.
    private(set) var installed: [String] = UserDefaults.standard.string(forKey: installedKey)?.split(separator: ",").map(String.init) ?? []
    private var loaded: [String: any SuiteModule] = [:]
    /// Installed but not loadable (wrong core build, damaged). The store offers to fetch them again.
    private(set) var broken: [String: String] = [:]

    var modules: [any SuiteModule] { installed.compactMap { loaded[$0] } }
    func module(_ id: String) -> (any SuiteModule)? { installed.contains(id) ? loaded[id] : nil }
    func isInstalled(_ id: String) -> Bool { installed.contains(id) }

    /// At launch: delete what was removed last session, then load and start the rest.
    func loadInstalled() {
        let fm = FileManager.default
        for dir in (try? fm.contentsOfDirectory(at: Self.appsDir, includingPropertiesForKeys: nil)) ?? [] where !installed.contains(dir.lastPathComponent) {
            try? fm.removeItem(at: dir)
        }
        for id in installed { start(id) }
    }

    /// After the store unpacked `id` into its folder.
    func didInstall(_ id: String) {
        if !installed.contains(id) { installed.append(id); save() }
        start(id)
    }

    func remove(_ id: String) {
        loaded[id]?.stop()
        installed.removeAll { $0 == id }; broken[id] = nil; save()
        // The folder goes at the next launch; the dylib stays mapped until then. Data in UserDefaults is kept.
    }

    private func start(_ id: String) {
        if loaded[id] != nil { Task { await loaded[id]?.launch() }; return }   // reinstall in the same session
        do {
            let m = try ModuleLoader.load(dir: Self.dir(id))
            loaded[id] = m; broken[id] = nil; loadedVersion[id] = ModuleLoader.manifest(in: Self.dir(id))?.version
            Task { await m.launch() }
        } catch { broken[id] = error.localizedDescription }
    }

    /// Version of the dylib that is mapped in this session (an update waits for a relaunch).
    private(set) var loadedVersion: [String: String] = [:]

    /// Self-test: every installed app, plus any unpacked in a folder named by BUNN_PLUGINS.
    func runAllTests() {
        var mods = modules
        if let dir = ProcessInfo.processInfo.environment["BUNN_PLUGINS"] {
            for d in (try? FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: dir), includingPropertiesForKeys: nil)) ?? [] {
                if let m = try? ModuleLoader.load(dir: d), !mods.contains(where: { $0.id == m.id }) { mods.append(m) }
            }
        }
        for m in mods { m.runTests { SelfTest.check($0, "\(m.id): \($1)") } }
        print("module tests: \(mods.map(\.id).sorted().joined(separator: ", ").nilIfEmpty ?? "none installed")")
    }

    private func save() { UserDefaults.standard.set(installed.joined(separator: ","), forKey: Self.installedKey) }
}

private extension String { var nilIfEmpty: String? { isEmpty ? nil : self } }
