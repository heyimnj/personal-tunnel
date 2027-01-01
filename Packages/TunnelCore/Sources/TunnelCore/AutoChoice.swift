import Foundation

/// PTLab 3.43 (the owner, 26.12 and 29.12), 5.0 beta 7: «Автовыбор» — which servers take part in it, when it leaves one
/// for another, and the choice itself.
public struct AutoChoice: Codable, Equatable, Sendable {
    public typealias Key = RuleGroup.ServerKey

    /// What takes part of one subscription.
    public struct Part: Codable, Equatable, Sendable {
        public var isOn: Bool
        /// True: all but the marked ones, those that come with a later update included. False: the marked ones only.
        public var whole: Bool
        public var marked: Set<String>

        public init(isOn: Bool = true, whole: Bool = true, marked: Set<String> = []) {
            self.isOn = isOn
            self.whole = whole
            self.marked = marked
        }

        public init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            isOn = try container.decodeIfPresent(Bool.self, forKey: .isOn) ?? true
            whole = try container.decodeIfPresent(Bool.self, forKey: .whole) ?? true
            marked = try container.decodeIfPresent(Set<String>.self, forKey: .marked) ?? []
        }

        /// Whether a server is picked, the subscription itself being on or not.
        public func picks(_ server: String) -> Bool { marked.contains(server) != whole }

        public func has(_ server: String) -> Bool { isOn && picks(server) }
    }

    /// When the server in use gives way to another one.
    public enum Switching: String, Codable, Sendable, CaseIterable {
        /// Only once it does not answer.
        case failure
        /// Also when another one is clearly faster.
        case faster
    }

    /// By subscription. One that is not here takes part whole.
    public private(set) var parts: [Int64: Part]
    public var switching: Switching
    /// PTLab 3.46 (the owner, 01.01.2027): how often a faster one is looked for, in minutes; only with `.faster`.
    public var interval: Int

    /// The same where it matters; nil: a faster one is not looked for.
    public var search: Int? { switching == .faster ? interval : nil }

    /// What the owner named; each search asks some ten servers.
    public static let usualInterval = 10
    public static let intervals = [5, 10, 15, 30, 60, 120]

    public init(parts: [Int64: Part] = [:], switching: Switching = .failure, interval: Int = usualInterval) {
        self.parts = parts
        self.switching = switching
        self.interval = interval
    }

    private enum CodingKeys: String, CodingKey { case parts, switching, interval }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        parts = try container.decodeIfPresent([Int64: Part].self, forKey: .parts) ?? [:]
        // A way of switching a later version knows and this one does not.
        switching = (try? container.decodeIfPresent(Switching.self, forKey: .switching)) ?? .failure
        // Never more often than can be chosen, whatever a copy of the settings says.
        interval = max(Self.intervals[0], (try? container.decodeIfPresent(Int.self, forKey: .interval)) ?? Self.usualInterval)
    }

    // MARK: Who takes part

    public func part(of subscription: Int64) -> Part { parts[subscription] ?? Part() }

    public func has(_ server: String, in subscription: Int64) -> Bool { part(of: subscription).has(server) }

    /// How many of the subscription's servers take part.
    public func count(in subscription: Subscription) -> Int {
        let part = part(of: subscription.id)
        guard part.isOn else { return 0 }
        guard !part.marked.isEmpty else { return part.whole ? subscription.nodes.count : 0 }
        return subscription.nodes.reduce(0) { $0 + (part.picks($1.id) ? 1 : 0) }
    }

    public func count(in subscriptions: [Subscription]) -> Int { subscriptions.reduce(0) { $0 + count(in: $1) } }

    /// The whole subscription, on or off. What was picked in it stays for when it is on again.
    public mutating func set(_ on: Bool, for subscription: Int64) {
        var part = part(of: subscription)
        part.isOn = on
        keep(part, for: subscription)
    }

    /// Servers picked or taken out, one or all that a search found.
    public mutating func pick(_ on: Bool, _ servers: [String], in subscription: Int64) {
        var part = part(of: subscription)
        if on == part.whole { part.marked.subtract(servers) } else { part.marked.formUnion(servers) }
        keep(part, for: subscription)
    }

    /// All of its servers, later ones included, or none.
    public mutating func pickAll(_ on: Bool, in subscription: Int64) {
        var part = part(of: subscription)
        part.whole = on
        part.marked = []
        keep(part, for: subscription)
    }

    /// The picking is over: with every server picked one by one it is the whole subscription; with none it is off, and
    /// whole again once it is turned on.
    public mutating func settle(_ subscription: Subscription) {
        var part = part(of: subscription.id)
        let picked = subscription.nodes.filter { part.picks($0.id) }.count
        guard picked == 0 || picked == subscription.nodes.count else { return }
        if picked == 0 { part.isOn = false }
        part.whole = true
        part.marked = []
        keep(part, for: subscription.id)
    }

    private mutating func keep(_ part: Part, for subscription: Int64) {
        parts[subscription] = part == Part() ? nil : part
    }

    /// Subscriptions that are gone take nothing with them.
    public mutating func forget(allBut subscriptions: [Int64]) {
        let there = Set(subscriptions)
        parts = parts.filter { there.contains($0.key) }
    }

    // MARK: The choice

    /// How far another server has to be ahead of the one in use to take its place: the ping of a good server wanders by
    /// this much by itself.
    public static let lead = 0.3
    public static let leadAtLeast = 50

    /// The best of those that take part. `result`: a server's last ping, nil: never tested. First the fastest that
    /// answered; then, with none tested, the one in use or the first one; those that did not answer never.
    public func best(of subscriptions: [Subscription], but failed: Set<Key> = [], current: Key? = nil, result: (Key) -> ProbeResult?) -> Key? {
        var fastest: (key: Key, delay: Int)?
        var untested: Key?
        for subscription in subscriptions {
            let part = part(of: subscription.id)
            guard part.isOn else { continue }
            for node in subscription.nodes where part.picks(node.id) {
                let key = Key(subscription: subscription.id, server: node.id)
                guard !failed.contains(key) else { continue }
                switch result(key) {
                case let .delay(delay)?:
                    if fastest.map({ delay < $0.delay }) ?? true { fastest = (key, delay) }
                case nil:
                    if untested == nil || key == current { untested = key }
                case .failed?:
                    break
                }
            }
        }
        return fastest?.key ?? untested
    }

    /// Whom to ask once the server in use has stopped answering, `limit` at most. One of each subscription is always among
    /// them, as a provider may be down as a whole (its key has run out, say). The likeliest come first: the fastest by
    /// their last pings, then those nobody has tested, each subscription's in turn, last those that did not answer then.
    public func candidates(of subscriptions: [Subscription], but left: Set<Key> = [], limit: Int, result: (Key) -> ProbeResult?) -> [Key] {
        var answered: [(key: Key, delay: Int)] = []
        var untested: [[Key]] = [], silent: [[Key]] = []
        for subscription in subscriptions {
            let part = part(of: subscription.id)
            guard part.isOn else { continue }
            var new: [Key] = [], mute: [Key] = []
            for node in subscription.nodes where part.picks(node.id) {
                let key = Key(subscription: subscription.id, server: node.id)
                guard !left.contains(key) else { continue }
                switch result(key) {
                case let .delay(delay)?: answered.append((key, delay))
                case nil: new.append(key)
                case .failed?: mute.append(key)
                }
            }
            untested.append(new)
            silent.append(mute)
        }
        let all = answered.sorted { $0.delay < $1.delay }.map(\.key) + Self.inTurn(untested) + Self.inTurn(silent)
        var seen: Set<Int64> = []
        let first = Array(all.filter { seen.insert($0.subscription).inserted }.prefix(limit))
        let taken = Set(first)
        return first + all.lazy.filter { !taken.contains($0) }.prefix(limit - first.count)
    }

    private static func inTurn(_ lists: [[Key]]) -> [Key] {
        (0 ..< (lists.map(\.count).max() ?? 0)).flatMap { row in lists.compactMap { row < $0.count ? $0[row] : nil } }
    }

    /// Whether the server takes part, and is still there.
    public func holds(_ key: Key, in subscriptions: [Subscription]) -> Bool {
        has(key.server, in: key.subscription) && subscriptions.contains { $0.id == key.subscription && $0.node(key.server) != nil }
    }

    /// What to go over to from the server in use; nil: it stays. One that takes no part any more is left at once.
    /// `failed`: did not answer lately, whatever their last ping was.
    public func next(from current: Key, of subscriptions: [Subscription], but failed: Set<Key> = [], result: (Key) -> ProbeResult?) -> Key? {
        let now = result(current)
        var stays = holds(current, in: subscriptions)
        if case .failed? = now { stays = false }
        let others = failed.union([current])
        guard stays, !failed.contains(current) else { return best(of: subscriptions, but: others, result: result) }
        guard switching == .faster, let now = now?.milliseconds, let best = best(of: subscriptions, but: others, result: result),
              let delay = result(best)?.milliseconds else { return nil }
        return now - delay >= max(Self.leadAtLeast, Int(Double(now) * Self.lead)) ? best : nil
    }
}
