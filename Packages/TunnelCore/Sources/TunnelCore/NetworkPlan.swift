import Foundation

/// 5.0 beta 8 (the owner, 29.12): «Сервер для каждой сети» — at home one server, on someone else's Wi-Fi another, on cellular
/// a third, and no changing them by hand.
public struct NetworkPlan: Codable, Equatable, Sendable {
    public typealias Key = RuleGroup.ServerKey

    /// What the VPN does on a network. None: as usual — the server chosen in the panel, or «Автовыбор».
    public enum Way: Codable, Equatable, Hashable, Sendable {
        case server(Key)
        /// Past the VPN, with the real address, though the VPN stays on.
        case direct
    }

    /// Where the iPhone is.
    public enum Network: Equatable, Hashable, Sendable {
        case cellular
        /// Nil: its name cannot be read.
        case wifi(String?)
        /// A cable, or no network at all.
        case other
    }

    /// The line of the plan a network stands under.
    public enum Place: Codable, Equatable, Hashable, Sendable {
        case cellular
        /// Every Wi-Fi without a line of its own.
        case wifi
        case own(String)
    }

    public struct Own: Codable, Equatable, Hashable, Sendable {
        public var name: String
        public var way: Way?

        public init(_ name: String, _ way: Way? = nil) {
            self.name = name
            self.way = way
        }
    }

    public var cellular: Way?
    public var wifi: Way?
    /// Wi-Fi networks by name, in the order they were added.
    public private(set) var own: [Own] = []

    public init() {}

    public func place(of network: Network) -> Place? {
        switch network {
        case .cellular: return .cellular
        case let .wifi(name): return name.flatMap { name in own.contains { $0.name == name } ? .own(name) : nil } ?? .wifi
        case .other: return nil
        }
    }

    /// A network with a line of its own that says «as usual» is as usual, whatever the other Wi-Fi networks do.
    public func way(on network: Network) -> Way? { place(of: network).flatMap { self[$0] } }

    public subscript(_ place: Place) -> Way? {
        get {
            switch place {
            case .cellular: return cellular
            case .wifi: return wifi
            case let .own(name): return own.first { $0.name == name }?.way
            }
        }
        set {
            switch place {
            case .cellular: cellular = newValue
            case .wifi: wifi = newValue
            case let .own(name):
                guard let index = own.firstIndex(where: { $0.name == name }) else { return }
                own[index].way = newValue
            }
        }
    }

    /// False: it is there already, or has no name.
    @discardableResult
    public mutating func add(_ name: String) -> Bool {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !own.contains(where: { $0.name == name }) else { return false }
        own.append(Own(name))
        return true
    }

    public mutating func remove(_ name: String) { own.removeAll { $0.name == name } }

    /// The networks that are not as usual.
    public var set: [Place] {
        [Place.cellular, .wifi].filter { self[$0] != nil } + own.filter { $0.way != nil }.map { .own($0.name) }
    }

    /// The servers it names, each once.
    public var servers: [Key] {
        var seen = Set<Key>()
        return set.compactMap { place in
            guard case let .server(key)? = self[place], seen.insert(key).inserted else { return nil }
            return key
        }
    }
}

/// Which line of the plan is in force, and the server that stood in its place before. The server in use is the library's
/// choice, a network's own one as well: the lists, Home and the tunnel go by it.
public struct NetworkTurn: Codable, Equatable, Sendable {
    public typealias Key = NetworkPlan.Key

    /// The line of the network the iPhone was on last.
    public private(set) var place: NetworkPlan.Place?
    /// Another server was chosen by hand there: the plan waits for the next network.
    public private(set) var byHand = false
    /// The one in use as usual, while a network's own server stands in its place.
    public private(set) var usual: Key?

    public init() {}

    /// What the network the iPhone is on asks for. A server that is gone asks for nothing.
    public func way(_ plan: NetworkPlan, has: (Key) -> Bool) -> NetworkPlan.Way? {
        guard !byHand, let place, let way = plan[place] else { return nil }
        if case let .server(key) = way, !has(key) { return nil }
        return way
    }

    /// The network, the plan or the servers have changed: the server to go over to, when it is another than `current`.
    /// With no network at all everything stays as it is.
    public mutating func settle(_ plan: NetworkPlan, on network: NetworkPlan.Network, current: Key?, has: (Key) -> Bool) -> Key? {
        guard let next = plan.place(of: network) else { return nil }
        if next != place {
            place = next
            byHand = false
        }
        if case let .server(key)? = way(plan, has: has) {
            if usual == nil { usual = current }
            return key == current ? nil : key
        }
        defer { usual = nil }
        return usual.flatMap { $0 != current && has($0) ? $0 : nil }
    }

    /// A server (or «Автовыбор») chosen by hand is the usual one from now on, and stays until the network changes.
    public mutating func choose() {
        byHand = true
        usual = nil
    }

    /// Something has just been set for a line of the plan: in this very network it acts at once, and what was chosen by
    /// hand gives way to it.
    public mutating func plan(for set: NetworkPlan.Place) {
        if place == set { byHand = false }
    }
}
