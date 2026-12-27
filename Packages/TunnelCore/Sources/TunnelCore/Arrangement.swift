import Foundation

/// Order of subscriptions and servers in lists. Same JSON as 1.x
/// (`personal.serverArrangement`), so pins and manual order carry over.
public struct Arrangement: Codable, Equatable, Sendable {
    public static let defaultsKey = "personal.serverArrangement"
    public var pinned: [String] = []
    public var manual: [String] = []
    public var recent: [String] = []
    public var byName = false
    /// 3.3 beta 3: subscriptions the VPN connected to, the latest first. A
    /// connected subscription rises to the top (under the pinned ones) and stays
    /// there after disconnecting, until another one is connected or the order is
    /// set by hand. Not in 1.x's JSON: missing means none.
    public var raised: [String] = []

    public init() {}

    private enum CodingKeys: String, CodingKey { case pinned, manual, recent, byName, raised }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        pinned = try container.decodeIfPresent([String].self, forKey: .pinned) ?? []
        manual = try container.decodeIfPresent([String].self, forKey: .manual) ?? []
        recent = try container.decodeIfPresent([String].self, forKey: .recent) ?? []
        byName = try container.decodeIfPresent(Bool.self, forKey: .byName) ?? false
        raised = try container.decodeIfPresent([String].self, forKey: .raised) ?? []
    }

    /// The VPN connected to this subscription: it goes to the top of the raised ones.
    public mutating func raise(_ key: String) {
        raised.removeAll { $0 == key }
        raised.insert(key, at: 0)
        raised = Array(raised.prefix(100))
    }

    public static func subscription(_ id: Int64) -> String { "subscription:\(id)" }
    public static func server(_ id: Int64, _ tag: String) -> String { "server:\(id):\(tag)" }

    public static func decode(_ text: String?) -> Arrangement {
        guard let text, let value = try? JSONDecoder().decode(Arrangement.self, from: Data(text.utf8)) else { return Arrangement() }
        return value
    }

    public var encoded: String { String(data: (try? JSONEncoder().encode(self)) ?? Data(), encoding: .utf8) ?? "" }

    public func isPinned(_ key: String) -> Bool { pinned.contains(key) }

    public mutating func togglePin(_ key: String) {
        if pinned.contains(key) { pinned.removeAll { $0 == key } } else { pinned.append(key) }
    }

    public mutating func remember(_ key: String) {
        recent.removeAll { $0 == key }
        recent.insert(key, at: 0)
        recent = Array(recent.prefix(100))
    }

    /// Dragging switches to manual order.
    public mutating func setManualOrder(_ keys: [String], replacing old: [String]) {
        let dropped = Set(old)
        manual = manual.filter { !dropped.contains($0) } + keys
        // The order set by hand wins over the order of connecting.
        raised.removeAll { dropped.contains($0) }
        byName = false
        // Pinned ones are listed in the order of `pinned`: those among `keys` take their new
        // order there, in the same places (3.30: a pinned one moved among the pinned went back).
        let pins = Set(pinned), group = Set(keys)
        var next = keys.filter(pins.contains).makeIterator()
        pinned = pinned.map { group.contains($0) ? (next.next() ?? $0) : $0 }
    }

    /// Pinned first (in pin order); then `lifted` (3.3 beta 3: the server the VPN
    /// is connected to, only while it is); then the raised subscriptions (latest
    /// connection first); then by name or by manual rank; then as given.
    public func sorted<T>(_ items: [T], key: (T) -> String, name: (T) -> String, lifted: String? = nil) -> [T] {
        // 5.0: one look-up for each item, not one in every list: a key's normal form is worked out for each.
        var told: [String: Rank] = [:]
        for (index, own) in pinned.enumerated().reversed() { told[own, default: Rank()].pin = index }
        for (index, own) in raised.enumerated().reversed() { told[own, default: Rank()].rise = index }
        if !byName { for (index, own) in manual.enumerated().reversed() { told[own, default: Rank()].hand = index } }
        let places = items.enumerated().map { index, item -> Place in
            let own = key(item), rank = told[own] ?? Rank()
            return Place(index: index, pin: rank.pin, isLifted: own == lifted, rise: rank.rise,
                         rank: byName ? 0 : rank.hand, name: byName ? name(item) : "")
        }
        return places.sorted { left, right in
            if left.pin != right.pin { return left.pin < right.pin }
            if left.isLifted != right.isLifted { return left.isLifted }
            if left.rise != right.rise { return left.rise < right.rise }
            if byName {
                let order = left.name.localizedStandardCompare(right.name)
                if order != .orderedSame { return order == .orderedAscending }
            }
            if left.rank != right.rank { return left.rank < right.rank }
            return left.index < right.index
        }.map { items[$0.index] }
    }

    /// What `sorted` gave, now by a figure (a delay, how long ago each was chosen), worked out once for each; those that
    /// have none keep their order after the others. 5.0 beta 4 (the owner: once pinned, they do not change places, whichever
    /// the VPN is connected to): the pinned ones stay first and as they stood, whatever their figures; then `lifted`.
    public func ordered<T>(_ sorted: [T], key: (T) -> String, lifted: String? = nil, by figure: (_ key: String, _ item: T) -> Int?) -> [T] {
        let pins = Set(pinned)
        let places = sorted.enumerated().map { index, item in
            let own = key(item)
            return (index: index, pinned: pins.contains(own), lifted: own == lifted, figure: figure(own, item) ?? Int.max)
        }
        return places.sorted { left, right in
            if left.pinned || right.pinned { return left.pinned == right.pinned ? left.index < right.index : left.pinned }
            if left.lifted != right.lifted { return left.lifted }
            return left.figure != right.figure ? left.figure < right.figure : left.index < right.index
        }.map { sorted[$0.index] }
    }

    /// The same items in another order. 5.0 (PTLab 3.40's log): choosing a server turned both lists of all the
    /// subscriptions' servers into sets, a normal form worked out for every name with an emoji in it. What is the
    /// same at both ends is left out (one server on its way up leaves little between them), and the rest is told by its bytes.
    public static func isReordered(_ old: [String], _ new: [String]) -> Bool {
        guard old.count == new.count, let first = old.indices.first(where: { old[$0] != new[$0] }),
              let last = old.indices.last(where: { old[$0] != new[$0] }) else { return false }
        var many: [Bytes: Int] = [:]
        many.reserveCapacity(last - first + 1)
        for item in old[first ... last] { many[Bytes(text: item), default: 0] += 1 }
        for item in new[first ... last] {
            guard let left = many[Bytes(text: item)], left > 0 else { return false }
            many[Bytes(text: item)] = left - 1
        }
        return true
    }

    /// Text looked up by its bytes, not by its normal form.
    private struct Bytes: Hashable {
        let text: String

        static func == (left: Bytes, right: Bytes) -> Bool {
            left.text.utf8.count == right.text.utf8.count && left.text.utf8.elementsEqual(right.text.utf8)
        }

        func hash(into hasher: inout Hasher) {
            var text = text
            text.withUTF8 { hasher.combine(bytes: UnsafeRawBufferPointer($0)) }
        }
    }

    /// A key's places in the three lists, where it is in them.
    private struct Rank {
        var pin = Int.max
        var rise = Int.max
        var hand = Int.max
    }

    /// What an item's place is told by. 4.1: worked out once for each, not at every comparison: some thousand
    /// keys were put together and looked up to sort seven hundred servers.
    private struct Place {
        let index: Int
        let pin: Int
        let isLifted: Bool
        let rise: Int
        let rank: Int
        let name: String
    }
}
