import SwiftUI
@preconcurrency import UserNotifications
import WidgetKit
import BunnSDK

/// Bunnbasket: a shopping list you share with the one you shop with, through the pairing code Bunnshare already made.
@MainActor final class BasketModule: SuiteModule {
    let id = "basket", title = "Bunnbasket", symbol = "basket.fill"
    static let logo = Mascot(breed: "fawn", wear: ["basket"])
    var mascot: Mascot? { Self.logo }
    func root() -> AnyView { AnyView(BasketRoot()) }
    /// A row in the menu bar pop-up only while something is left to get.
    func peekRow(_ palette: Palette) -> AnyView? {
        let left = BasketModel.shared.left
        return left > 0 ? AnyView(BasketPeekRow(palette: palette, left: left)) : nil
    }
    func labelMark() -> AnyView? { nil }
    func settingsCard(_ palette: Palette) -> AnyView? { nil }
    var localKeys: Set<String> { BasketData.local }
    func launch() async { await BasketModel.shared.sync() }
    func menuOpened() { Task { await BasketModel.shared.sync() } }
    func stop() { BasketModel.shared.stop() }
    func dataChanged(_ keys: Set<String>) {}
    func handle(url: URL) {}
    func runTests(_ check: (Bool, String) -> Void) { BasketTests.run(check) }
}

@_cdecl("bunnModule")
public func bunnModule() -> UnsafeMutableRawPointer {
    MainActor.assumeIsolated { Unmanaged.passRetained(BasketModule() as AnyObject).toOpaque() }
}

/// The list on this Mac, the source of truth; it works unpaired and offline. Syncing happens when the app starts, the pop-up or page
/// opens (at most every 5 minutes), and 2 seconds after an edit. No timer runs in between.
@MainActor @Observable final class BasketModel {
    static let shared = BasketModel()
    private(set) var items: [BasketItem] = []
    private(set) var status = ""             // "Shared with Alex", "Not live yet", ""
    private(set) var syncing = false
    @ObservationIgnored private let store = BasketData.store
    @ObservationIgnored private var pending: Task<Void, Never>?
    @ObservationIgnored private var lastSync = Date.distantPast
    private static var center: UNUserNotificationCenter? { Bundle.main.bundleIdentifier == nil ? nil : .current() }

    private(set) var paired = BasketSync.paired

    init() {
        if let d = store.data(forKey: BasketData.Key.list), let l = BasketList.decode(d) { items = l }
        // The partner is chosen in Settings (or by another Mac): follow it, and sync with whoever it is now.
        NotificationCenter.default.addObserver(forName: Pairing.changed, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { BasketModel.shared.pairingChanged() }
        }
    }

    private func pairingChanged() {
        paired = BasketSync.paired
        status = ""
        if paired { Task { await sync(force: true) } }
    }

    var live: [BasketItem] { BasketList.live(items) }
    var todo: [BasketItem] { live.filter { !$0.done } }
    var done: [BasketItem] { live.filter(\.done) }
    var left: Int { todo.count }
    var fill: Double { BasketList.fill(items) }
    var notify: Bool { store.object(forKey: BasketData.Key.notify) as? Bool ?? true }
    func setNotify(_ on: Bool) {
        store.set(on, forKey: BasketData.Key.notify)
        if on { Self.center?.requestAuthorization(options: [.alert, .sound]) { _, _ in } }
    }

    // MARK: Edits

    func add(_ text: String) {
        let t = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(BasketList.maxText))
        guard !t.isEmpty, live.count < BasketList.maxItems else { return }
        change { $0.append(BasketItem(id: UUID().uuidString, text: t, ts: BasketList.now())) }
    }
    func toggle(_ id: String) { edit(id) { $0.done.toggle() } }
    func remove(_ id: String) { edit(id) { $0.del = true } }
    func clearDone() {
        let ts = BasketList.now()
        change { l in for i in l.indices where l[i].done && !l[i].del { l[i].del = true; l[i].ts = ts } }
    }
    private func edit(_ id: String, _ f: (inout BasketItem) -> Void) {
        change { l in if let i = l.firstIndex(where: { $0.id == id }) { f(&l[i]); l[i].ts = max(BasketList.now(), l[i].ts + 1) } }
    }
    private func change(_ f: (inout [BasketItem]) -> Void) {
        var l = items; f(&l); items = l
        save()
        pending?.cancel()
        pending = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { await self?.sync(force: true) }
        }
    }

    private func save() {
        store.set(BasketList.encode(items), forKey: BasketData.Key.list)
        let live = self.live, todo = self.todo
        BasketFeed(updated: .now, todo: Array(todo.prefix(5).map(\.text)), left: todo.count, total: live.count).write()
        WidgetCenter.shared.reloadTimelines(ofKind: "app.bunnsuite.basket")
    }

    // MARK: Sharing

    func stop() { pending?.cancel(); pending = nil }

    /// Fetches the partner's copy, merges, and puts the merged list back when it differs. `force` skips the 5 minute throttle.
    func sync(force: Bool = false) async {
        guard paired else { status = ""; return }
        guard !syncing, force || Date().timeIntervalSince(lastSync) > 300 else { return }
        syncing = true; defer { syncing = false }
        switch await BasketSync.get() {
        case .offline: status = "Offline: your list is saved here"; return
        case .notLive: status = "Sharing is not switched on yet"; return
        case .none:
            if !items.isEmpty { _ = await BasketSync.put(items) }
        case .list(let remote):
            let merged = BasketList.merge(items, remote)
            let c = BasketList.changes(from: items, to: merged)
            if merged != items { items = merged; save() }
            if merged != remote { _ = await BasketSync.put(merged) }
            if notify, let text = BasketList.summary(name: Pairing.partnerName ?? "Your partner", c) { announce(text) }
        }
        lastSync = Date()
        status = "Shared with " + (Pairing.partnerName ?? "your partner")
    }

    /// One notification per sync, never stacked.
    private func announce(_ text: String) {
        guard let c = Self.center else { return }
        let content = UNMutableNotificationContent()
        content.title = "Bunnbasket"; content.body = text; content.sound = .default
        c.add(UNNotificationRequest(identifier: "basket.partner", content: content, trigger: nil))
    }
}
