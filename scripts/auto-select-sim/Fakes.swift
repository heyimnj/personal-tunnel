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
}

/// «Сервер для каждой сети»: nothing is set for any.
final class NetworkServers {
    let way: NetworkPlan.Way? = nil
    func chosenByHand() -> Bool { false }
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
    func ping(more nodes: [(Subscription, ServerNode)]) { say("pings \(nodes.count): \(nodes.prefix(10).map { $0.1.id }.joined(separator: " "))"); latency.add(nodes) }
    func ping(node: ServerNode, in s: Subscription) { ping(more: [(s, node)]) }
    func pingAll() { ping(more: library.subscriptions.flatMap { s in s.nodes.map { (s, $0) } }) }
    func goOver(to node: String, in subscription: Int64) {
        latency.cancel()
        store.update { $0.select(node: node, in: subscription) }
        changes.append((Date().timeIntervalSince(began), node))
        say("==> \(node)")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [self] in
            if seesChange { tunnel.state.set(.reasserting) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [self] in
                if seesChange { tunnel.state.set(.connected) }
                auto.arrived()
            }
        }
    }
    func connect() {
        guard auto.prepare() else { say("none takes part"); return }
        tunnel.state.set(.connecting)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [self] in tunnel.state.set(.connected); say("connected: \(library.activeNode?.id ?? "-")") }
    }
}
