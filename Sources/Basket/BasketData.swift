import Foundation
import BunnSDK

/// One thing to get. Edits win by their time `ts` (ms); a delete stays as a tombstone (`del`) so it reaches the other side.
struct BasketItem: Codable, Equatable, Identifiable {
    var id: String
    var text: String
    var done = false
    var ts: Int
    var del = false
}

/// The list both people edit, as one sealed blob on the relay. Merging is per item, so offline edits on both sides survive.
enum BasketList {
    static let tombstoneDays = 30
    static let maxItems = 300
    static let maxText = 80

    static func now() -> Int { Int(Date().timeIntervalSince1970 * 1000) }

    /// Per item the newer edit wins; on a tie a delete beats a tick beats nothing, so merging is commutative and repeatable.
    static func merge(_ a: [BasketItem], _ b: [BasketItem], now: Int = now()) -> [BasketItem] {
        var by: [String: BasketItem] = [:]
        for i in a + b {
            guard let o = by[i.id] else { by[i.id] = i; continue }
            if i.ts > o.ts || (i.ts == o.ts && rank(i) > rank(o)) { by[i.id] = i }
        }
        let cutoff = now - tombstoneDays * 86_400_000
        return by.values.filter { !$0.del || $0.ts > cutoff }.sorted { ($0.ts, $0.id) < ($1.ts, $1.id) }
    }
    private static func rank(_ i: BasketItem) -> Int { (i.del ? 2 : 0) + (i.done ? 1 : 0) }

    /// What changed from `old` to `new`, for the notification: texts added and how many were ticked.
    static func changes(from old: [BasketItem], to new: [BasketItem]) -> (added: [String], ticked: Int) {
        let was = Dictionary(old.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var added: [String] = [], ticked = 0
        for i in new where !i.del {
            if let o = was[i.id], !o.del { if i.done && !o.done { ticked += 1 } }
            else if !i.done { added.append(i.text) }
        }
        return (added, ticked)
    }

    /// "Alex added milk and eggs, and ticked 2", nil when nothing to say.
    static func summary(name: String, _ c: (added: [String], ticked: Int)) -> String? {
        var parts: [String] = []
        if !c.added.isEmpty {
            let shown = c.added.prefix(3).joined(separator: ", ")
            parts.append("added \(shown)" + (c.added.count > 3 ? " and \(c.added.count - 3) more" : ""))
        }
        if c.ticked > 0 { parts.append("ticked \(c.ticked)") }
        return parts.isEmpty ? nil : "\(name) " + parts.joined(separator: " and ")
    }

    static func live(_ l: [BasketItem]) -> [BasketItem] { l.filter { !$0.del } }
    /// How full the bunny's basket is: ticked / all, 0 for an empty list.
    static func fill(_ l: [BasketItem]) -> Double {
        let v = live(l); return v.isEmpty ? 0 : Double(v.filter(\.done).count) / Double(v.count)
    }

    static func encode(_ l: [BasketItem]) -> Data { (try? JSONEncoder().encode(l)) ?? Data("[]".utf8) }
    static func decode(_ d: Data) -> [BasketItem]? { try? JSONDecoder().decode([BasketItem].self, from: d) }
}

enum BasketData {
    static let store = Bunn.defaults(for: "basket")
    enum Key { static let list = "basket.list", notify = "basket.notify", synced = "basket.synced" }
    /// The list is shared through the relay, not the account, so it stays out of account sync.
    static let local: Set<String> = [Key.list, Key.synced]
}

enum BasketTests {
    static func run(_ check: (Bool, String) -> Void) {
        let t = 1_800_000_000_000
        let milk = BasketItem(id: "m", text: "milk", ts: t)
        let ticked = BasketItem(id: "m", text: "milk", done: true, ts: t + 5)
        let gone = BasketItem(id: "m", text: "milk", ts: t + 9, del: true)
        let eggs = BasketItem(id: "e", text: "eggs", ts: t + 2)
        check(BasketList.merge([milk], [ticked], now: t) == [ticked], "basket: the newer edit wins")
        let ab = BasketList.merge([milk, eggs], [gone], now: t + 10), ba = BasketList.merge([gone], [milk, eggs], now: t + 10)
        check(ab == ba && ab.count == 2 && ab.first(where: { $0.id == "m" })?.del == true, "basket: merge is order-free and a delete sticks")
        check(BasketList.merge(ab, ab, now: t + 10) == ab, "basket: merging twice changes nothing")
        let tie = BasketList.merge([BasketItem(id: "x", text: "x", ts: t)], [BasketItem(id: "x", text: "x", done: true, ts: t)], now: t)
        check(tie.first?.done == true, "basket: on a tie a tick wins")
        let old = BasketItem(id: "o", text: "old", ts: t - 31 * 86_400_000, del: true)
        check(BasketList.merge([old, eggs], [], now: t).map(\.id) == ["e"], "basket: tombstones go after 30 days")
        let c = BasketList.changes(from: [milk], to: [ticked, eggs, BasketItem(id: "b", text: "bread", ts: t + 3)])
        check(c.added == ["eggs", "bread"] && c.ticked == 1, "basket: changes counts additions and ticks")
        check(BasketList.summary(name: "Alex", c) == "Alex added eggs, bread and ticked 1", "basket: summary reads naturally")
        check(BasketList.summary(name: "Alex", (added: [], ticked: 0)) == nil, "basket: nothing changed, nothing to say")
        check(BasketList.summary(name: "A", (added: ["a", "b", "c", "d", "e"], ticked: 0)) == "A added a, b, c and 2 more", "basket: long additions are shortened")
        check(BasketList.fill([ticked, eggs, gone]) == 0.5 && BasketList.fill([]) == 0, "basket: the basket fills with ticks, deleted items do not count")
        check(BasketList.decode(BasketList.encode([ticked])) == [ticked], "basket: the blob round-trips")
    }
}
