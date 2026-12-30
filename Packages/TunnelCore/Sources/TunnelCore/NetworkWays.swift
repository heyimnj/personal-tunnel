import Foundation

/// 5.0 beta 8 (the owner, 29.12: «без ручного переключения»): «Сервер для каждой сети» with the app closed. The app stores
/// what the tunnel is to run on each network beforehand, a configuration for every way of the plan. The tunnel sees the
/// networks by itself, and loads the one the network the iPhone is on now asks for.
public struct NetworkWays: Codable, Equatable, Sendable {
    public struct Stored: Codable, Equatable, Sendable {
        /// Nil: as usual.
        public let way: NetworkPlan.Way?
        /// Of its files (`SharedPaths.networkConfig`): by what is in them, so two ways with the same configuration have one.
        public let name: String
    }

    /// The way as the tunnel loads it.
    public struct Run: Equatable, Sendable {
        public let way: NetworkPlan.Way?
        public let name: String
    }

    /// By the traffic's mode already (`NetworkPlan.following`).
    public let plan: NetworkPlan
    public let stored: [Stored]

    /// What to run by this turn. A way with no configuration, its server is gone or cannot be used, is as usual.
    public func run(for turn: NetworkTurn) -> Run? {
        let way = turn.way(plan) { key in stored.contains { $0.way == .server(key) } }
        guard let found = stored.first(where: { $0.way == way }) ?? stored.first(where: { $0.way == nil }) else { return nil }
        return Run(way: found.way, name: found.name)
    }

    // MARK: On disk

    /// A way's configuration, as the tunnel gets it: sing-box's and Xray's.
    public struct Made {
        public let way: NetworkPlan.Way?
        public let config: String
        public let xray: String?

        public init(way: NetworkPlan.Way?, config: String, xray: String?) {
            self.way = way; self.config = config; self.xray = xray
        }

        var name: String {
            // FNV-1a, 64 bits: a name for the content, no secret.
            var hash: UInt64 = 0xCBF2_9CE4_8422_2325
            for byte in [Array(config.utf8), [0], Array((xray ?? "").utf8)].joined() { hash = (hash ^ UInt64(byte)) &* 0x100_0000_01B3 }
            return String(hash, radix: 36)
        }
    }

    /// Stores them all. What has not changed is not written again, and what is over goes once the list no longer names it.
    public static func store(_ made: [Made], for plan: NetworkPlan, in paths: SharedPaths) throws {
        let files = FileManager.default
        try files.createDirectory(at: paths.networks, withIntermediateDirectories: true)
        for item in made {
            for (text, url) in [(item.config, paths.networkConfig(item.name)), (item.xray, paths.networkXray(item.name))] {
                if let text, !files.fileExists(atPath: url.path) { try write(Data(text.utf8), to: url) }
            }
        }
        let next = NetworkWays(plan: plan, stored: made.map { Stored(way: $0.way, name: $0.name) })
        if next != read(from: paths) { try write(try JSONEncoder().encode(next), to: paths.networkWays) }
        let kept = Set(([paths.networkWays] + made.flatMap { [paths.networkConfig($0.name)] + ($0.xray == nil ? [] : [paths.networkXray($0.name)]) }).map(\.lastPathComponent))
        for url in (try? files.contentsOfDirectory(at: paths.networks, includingPropertiesForKeys: nil)) ?? [] where !kept.contains(url.lastPathComponent) {
            try? files.removeItem(at: url)
        }
    }

    /// The plan asks for nothing any more.
    public static func remove(from paths: SharedPaths) {
        try? FileManager.default.removeItem(at: paths.networks)
    }

    public static func exist(in paths: SharedPaths) -> Bool { FileManager.default.fileExists(atPath: paths.networkWays.path) }

    public static func read(from paths: SharedPaths) -> NetworkWays? {
        (try? Data(contentsOf: paths.networkWays)).flatMap { try? JSONDecoder().decode(NetworkWays.self, from: $0) }
    }

    private static func write(_ data: Data, to url: URL) throws {
        try data.write(to: url, options: .atomic)
        #if canImport(Darwin)
        // As the tunnel's own configuration: iOS may start it with the iPhone locked.
        try? FileManager.default.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: url.path)
        #endif
    }
}

public extension SharedPaths {
    /// What the tunnel runs on each network (`NetworkWays`); absent while no network has anything of its own.
    var networks: URL { data.appendingPathComponent("networks", isDirectory: true) }
    var networkWays: URL { networks.appendingPathComponent("ways.json") }
    func networkConfig(_ name: String) -> URL { networks.appendingPathComponent("\(name).json") }
    func networkXray(_ name: String) -> URL { networks.appendingPathComponent("\(name)-xray.json") }
}

/// Which line of the plan is in force, as the app and the tunnel tell one another (`SharedKey.networkTurn`): whoever has seen
/// the network, or was told by the owner, writes it.
public struct NetworkWord: Codable, Equatable, Sendable {
    public let turn: NetworkTurn
    public let date: Date

    public init(_ turn: NetworkTurn, date: Date = Date()) { self.turn = turn; self.date = date }

    public func encoded() -> Data? { try? JSONEncoder().encode(self) }
    public static func decode(_ data: Data?) -> NetworkWord? { data.flatMap { try? JSONDecoder().decode(NetworkWord.self, from: $0) } }
}

/// How the tunnel follows the iPhone from one network to another.
public struct NetworkWalk: Sendable {
    /// The network it has looked at last.
    private var seen: NetworkPlan.Network?
    /// When it has loaded another configuration for one.
    private var changes: [Date] = []

    public init() {}

    /// How long the iPhone's path is to stand still before it is looked at. Networks come and go in steps (Wi-Fi joins while
    /// cellular is still there), and at the edge of one they flap; each change costs the core a start, and several in a row
    /// cost the extension its memory. `isHeld`: what goes past the VPN waits for it (`ConfigBuilder.direct`), so it is not
    /// put off.
    public func pause(isHeld: Bool, now: Date = Date()) -> TimeInterval {
        let lately = changes.filter { now.timeIntervalSince($0) < Self.lately }.count
        return isHeld ? 1 : [2, 5, 15, 30, 60][min(lately, 4)]
    }

    private static let lately: TimeInterval = 5 * 60

    public mutating func changed(now: Date = Date()) {
        changes = changes.filter { now.timeIntervalSince($0) < Self.lately } + [now]
    }

    /// The network the iPhone is on now. Returns the turn as it is from here on, when it is another than before.
    public mutating func look(_ network: NetworkPlan.Network, turn: NetworkTurn, plan: NetworkPlan) -> NetworkTurn? {
        let before = seen
        seen = network
        guard network != before else { return nil }
        // A name that cannot be read here: the app, which reads it, has just started the tunnel on this network, or knows that
        // it is none of those with lines of their own.
        if before == nil, network == .wifi(nil), let place = turn.place, place != .cellular { return nil }
        var turn = turn
        return turn.move(to: network, in: plan) ? turn : nil
    }

    /// The iPhone was asleep, or the tunnel starts without the app: a Wi-Fi with no name may be another one by now.
    public mutating func forget() { seen = .other }

    /// Whether it has to: without the VPN on a network known only by the app's word.
    public func isStale(_ turn: NetworkTurn, plan: NetworkPlan) -> Bool {
        seen == .wifi(nil) && !plan.own.isEmpty && !turn.isGuess && turn.way(plan, has: { _ in true }) == .direct
    }
}
