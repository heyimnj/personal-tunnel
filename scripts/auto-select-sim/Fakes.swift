// Stand-ins for the parts of the app AutoSelect.swift and ConnectionHealth.swift talk to; the network is pretended.
import Foundation
import TunnelCore

enum UIApplication {
    static let didEnterBackgroundNotification = Notification.Name("bg")
    static let willEnterForegroundNotification = Notification.Name("fg")
}
func L(_ s: String) -> String { s }
func Lf(_ s: String, _ a: String...) -> String { var r = s; for x in a { if let q = r.range(of: "%@") { r.replaceSubrange(q, with: x) } }; return r }

let began = Date()
func say(_ s: String) { print(String(format: "%6.1f  ", Date().timeIntervalSince(began)) + s); fflush(stdout) }

enum Prefs {
    static var autoSelect = false
    static var autoChoice = AutoChoice()
    static var autoServer: String?
    static var chains = ServerChains()
}

enum TunnelState { case disconnected, connecting, connected, disconnecting, reasserting }
final class TunnelController { let state = Observable<TunnelState>(.disconnected) }

/// Which servers answer: to the app's own tests, and through the tunnel.
final class Net {
    static let shared = Net()
    private let lock = NSLock()
    private var _offline = false, _dead: Set<String> = [], _deadInTunnel: Set<String> = [], _once: Set<String> = []
    var delays: [String: Int] = [:]
    /// How long a round of the app's own tests takes to begin: its core has to start first.
    var starts = 0.0
    func with<T>(_ f: () -> T) -> T { lock.lock(); defer { lock.unlock() }; return f() }
    var offline: Bool { get { with { _offline } } set { with { _offline = newValue }; say(newValue ? "* the network is gone" : "* the network is back") } }
    func die(_ tags: [String]) { with { _dead.formUnion(tags) }; say("* silent: \(tags.count > 3 ? "\(tags.count) servers" : tags.joined(separator: ", "))") }
    func dieInTunnel(_ tags: [String]) { with { _deadInTunnel.formUnion(tags) }; say("* silent in the tunnel only: \(tags.count) servers") }
    /// Answers the next test of the tunnel, a short one (`Search`'s), then no more.
    func answerOnce(_ tag: String) { with { _ = _once.insert(tag) } }
    func revive(_ tag: String) { with { _dead.remove(tag); _deadInTunnel.remove(tag) }; say("* \(tag) answers again") }
    func ping(_ tag: String) -> Int? { with { _offline || _dead.contains(tag) ? nil : delays[tag] } }
    func inTunnel(_ tag: String, short: Bool) -> Int? {
        with {
            if _offline { return nil }
            if _dead.contains(tag) || _deadInTunnel.contains(tag) {
                if short, _once.remove(tag) != nil { return delays[tag] }
                return nil
            }
            return delays[tag]
        }
    }
    var isOffline: Bool { with { _offline } }
}

struct NetworkProbes {
    func url(tag: String, link _: String, timeoutMs: Int) async -> ProbeResult {
        if let delay = Net.shared.inTunnel(tag, short: timeoutMs < 6000) {
            try? await Task.sleep(nanoseconds: UInt64(delay) * 1_000_000)
            return .delay(delay)
        }
        // No route: at once; a silent server: the whole timeout.
        try? await Task.sleep(nanoseconds: UInt64(Net.shared.isOffline ? 50 : timeoutMs) * 1_000_000)
        return .failed(.timeout)
    }
}

struct LatencyEntry: Equatable { var result: ProbeResult; var date: Date }
struct LatencyProgress: Equatable { var running = false, done = 0, total = 0 }

final class LatencyService {
    var results: [String: LatencyEntry] = [:], last: [String: LatencyEntry] = [:]
    let changed = Observable<Set<String>>([])
    let progress = Observable(LatencyProgress())
    private var generation = 0
    private var left: Set<String> = []
    static func key(_ s: Int64, _ t: String) -> String { "\(s):\(t)" }
    func entry(_ s: Int64, _ t: String) -> LatencyEntry? { results[Self.key(s, t)] }
    func lastDelay(_ s: Int64, _ t: String) -> LatencyEntry? { last[Self.key(s, t)] }
    func isTested(_ s: Int64, _ t: String) -> Bool { entry(s, t) != nil }
    func cancel() {
        generation += 1; left = []
        if progress.value.running { progress.value = LatencyProgress() }
    }
    /// As the real one: a silent server fails after 2.5 s and a second try of 4 s; with no network at once.
    func add(_ items: [(Subscription, ServerNode)]) {
        let token = generation
        if !progress.value.running { progress.value = LatencyProgress(running: true, done: 0, total: 0) }
        for (subscription, node) in items {
            let key = Self.key(subscription.id, node.id)
            guard left.insert(key).inserted else { continue }
            let delay = Net.shared.ping(node.id)
            let wait = delay.map { Double($0) / 1000 + 0.4 } ?? (Net.shared.isOffline ? 1.2 : 6.5)
            DispatchQueue.main.asyncAfter(deadline: .now() + Net.shared.starts + wait) { [weak self] in
                guard let self, token == self.generation else { return }
                let result: ProbeResult = delay.map { .delay($0) } ?? .failed(.timeout)
                self.results[key] = LatencyEntry(result: result, date: Date())
                if delay != nil { self.last[key] = self.results[key] }
                self.left.remove(key)
                self.changed.value = [key]
                if self.left.isEmpty { self.progress.value = LatencyProgress() }
            }
        }
    }
}

final class CoreClient {
    func note(_ text: String, level: Int32 = 4) { say("log: " + text) }
}

final class LibraryStore {
    let library: Observable<Library>
    init(_ l: Library) { library = Observable(l) }
    func update(_ f: (inout Library) -> Void) { var l = library.value; f(&l); library.value = l }
    func label(of node: ServerNode, in _: Subscription) -> (text: String, flag: String) { (node.name, "") }
    var isChained: Bool {
        let current = library.value
        guard let subscription = current.activeSubscription, let node = current.selectedNodeID(in: subscription) else { return false }
        return Prefs.chains[.init(subscription: subscription.id, server: node)] != nil
    }

    var lastPing: (AutoChoice.Key) -> ProbeResult? = { _ in nil }
    private(set) var standbys: AutoStandbys.Given?
    /// Whether the tunnel is given servers to go over to by itself: without, the app's own part is seen alone.
    var givesStandbys = false
    /// The real choice of who stands by, and the configuration it makes.
    func writeActiveConfig() throws {
        standbys = nil
        let current = library.value
        guard givesStandbys, Prefs.autoSelect, !isChained, let subscription = current.activeSubscription, let selected = current.selectedNodeID(in: subscription) else { return }
        var options = TunnelOptions()
        options.standbys = current.standbys(of: Prefs.autoChoice, for: options, rules: [], chains: Prefs.chains, known: lastPing)
        options.standbysFaster = Prefs.autoChoice.switching == .faster
        let running = ConfigBuilder.tunnelSubscription(subscription, selected: selected, options: options)
        standbys = AutoStandbys.given(in: try ConfigBuilder.build(subscription: running, selected: selected, options: options))
    }
}

/// The tunnel with others to go over to, `pt-auto` in the core (`core/bridge/autogroup`), as the app meets it: when the one
/// in use is silent another is in its place some seconds later, whether the app runs or not.
final class Standby {
    private unowned let app: App
    private(set) var given: AutoStandbys.Given?
    private(set) var held: String?
    private var silentSince: Date?
    private(set) var moves: [String] = []

    init(_ app: App) {
        self.app = app
        AppGroup.defaults.removeObject(forKey: SharedKey.autoMoves)
        let timer = Timer(fire: Date().addingTimeInterval(0.5), interval: 0.5, repeats: true) { [weak self] _ in self?.look() }
        RunLoop.main.add(timer, forMode: .common)
    }

    func load(_ given: AutoStandbys.Given?) {
        self.given = given
        held = given?.servers.first
        silentSince = nil
        say("the tunnel may go over to \(max(0, (given?.servers.count ?? 0) - 1)) others")
    }

    /// `rule:1:a1` is the server a1.
    private func name(_ tag: String) -> String { RuleServers.key(ofTag: tag)?.server ?? tag }

    private func look() {
        guard app.tunnel.state.value == .connected, let given, let held, Net.shared.inTunnel(name(held), short: false) == nil else { silentSince = nil; return }
        let since = silentSince ?? Date()
        silentSince = since
        // Some seconds pass before it is suspected, and it is asked once more; then the others are.
        guard Date().timeIntervalSince(since) > 6 else { return }
        let others = given.servers.filter { $0 != held }.compactMap { tag in Net.shared.inTunnel(name(tag), short: false).map { (tag, $0) } }
        guard let next = others.min(by: { $0.1 < $1.1 })?.0, moves.count < 3 else { return }
        silentSince = nil
        var record = AutoMoves.decode(AppGroup.defaults.data(forKey: SharedKey.autoMoves)) ?? AutoMoves([])
        record.add(.init(from: held, to: next, silent: true))
        AppGroup.defaults.set(record.encoded(), forKey: SharedKey.autoMoves)
        self.held = next
        moves.append(name(next))
        say("the tunnel goes over to \(name(next)) by itself")
        app.told()
    }
}

/// «Сервер для каждой сети»: nothing is set for any.
final class NetworkServers {
    let way: NetworkPlan.Way? = nil
    func chosenByHand() -> Bool { false }
    func catchUp() -> Bool { false }
}

final class App {
    static var shared: App!
    let networks = NetworkServers()
    let tunnel = TunnelController(), latency = LatencyService(), core = CoreClient()
    let store: LibraryStore
    private(set) lazy var health = ConnectionHealth(tunnel: tunnel)
    private(set) lazy var auto = AutoSelect(self)
    var reconnecting = false
    /// Whether the app sees the moment the tunnel spends loading the other server.
    var seesChange = true
    var changes: [(at: Double, to: String)] = []
    init(_ library: Library) { store = LibraryStore(library) }
    var library: Library { store.library.value }
    func remember(_: String, in _: Int64) {}
    func wayChanged() {}
    /// With others to go over to inside the tunnel (`Standby`).
    private(set) var standby: Standby?
    var runningStandbys: AutoStandbys.Given?
    var reloads = 0
    func withStandbys() { store.givesStandbys = true; standby = Standby(self) }
    /// A server goes through another one from now on, or by itself again.
    func chain(_ server: String, after first: String?) {
        say(first.map { "\(server) goes through \($0)" } ?? "\(server) goes by itself again")
        Prefs.chains[.init(subscription: 1, server: server)] = first.map { .init(subscription: 2, server: $0) }
        auto.chainsChanged()
    }
    func reloadTunnel() {
        reloads += 1
        say("the tunnel is loaded anew")
        load()
    }
    private func load() {
        try? store.writeActiveConfig()
        runningStandbys = store.standbys
        standby?.load(store.standbys)
    }
    func wentOver(to node: String, in subscription: Int64) {
        store.update { $0.select(node: node, in: subscription) }
        say("taken over: \(node)")
        try? store.writeActiveConfig()
    }
    /// The extension's word, heard once the app runs again.
    var closed = false { didSet { if !closed, untold { untold = false; auto.catchUp() } } }
    private var untold = false
    func told() { if closed { untold = true } else { DispatchQueue.main.async { self.auto.catchUp() } } }
    func ping(more nodes: [(Subscription, ServerNode)]) { say("pings \(nodes.count): \(nodes.prefix(10).map { $0.1.id }.joined(separator: " "))"); latency.add(nodes) }
    func ping(node: ServerNode, in s: Subscription) { ping(more: [(s, node)]) }
    func pingAll() { ping(more: library.subscriptions.flatMap { s in s.nodes.map { (s, $0) } }) }
    func goOver(to node: String, in subscription: Int64) {
        AppGroup.defaults.removeObject(forKey: SharedKey.autoMoves)
        latency.cancel()
        store.update { $0.select(node: node, in: subscription) }
        changes.append((Date().timeIntervalSince(began), node))
        say("==> \(node)")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [self] in
            if seesChange { tunnel.state.set(.reasserting) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [self] in
                if seesChange { tunnel.state.set(.connected) }
                if standby != nil { load() }
                auto.arrived()
            }
        }
    }
    func connect() {
        guard auto.prepare() else { say("none takes part"); return }
        if standby != nil { load() }
        tunnel.state.set(.connecting)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [self] in tunnel.state.set(.connected); say("connected: \(library.activeNode?.id ?? "-")") }
    }
}
