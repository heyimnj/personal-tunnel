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
        let pins = Dictionary(pinned.enumerated().map { ($1, $0) }, uniquingKeysWith: min)
        let ranks = Dictionary(manual.enumerated().map { ($1, $0) }, uniquingKeysWith: min)
        let rises = Dictionary(raised.enumerated().map { ($1, $0) }, uniquingKeysWith: min)
        let places = items.enumerated().map { index, item -> Place in
            let own = key(item)
            return Place(index: index, pin: pins[own] ?? .max, isLifted: own == lifted, rise: rises[own] ?? .max,
                         rank: byName ? 0 : ranks[own] ?? .max, name: byName ? name(item) : "")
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
