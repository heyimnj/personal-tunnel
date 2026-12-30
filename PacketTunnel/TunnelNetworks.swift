import Foundation
import Network
import NetworkExtension
import TunnelCore

/// 5.0 beta 8 (the owner, 29.12): «Сервер для каждой сети» with the app closed. The app has stored a configuration for each
/// way of the plan (`NetworkWays`); here is which network the iPhone is on, and which of them runs. Everything is on the
/// provider's queue.
final class TunnelNetworks {
    /// The physical network, as the core's path monitor has it.
    struct Path: Equatable {
        let network: NetworkPlan.Network
        let interface: String?

        init(_ path: Network.NWPath) {
            // Interfaces of type `other` are tunnels, this one too.
            let first = path.status == .unsatisfied ? nil : path.availableInterfaces.first { $0.type != .other && $0.type != .loopback }
            interface = first?.name
            switch first?.type {
            case .wifi?: network = .wifi(nil)
            case .cellular?: network = .cellular
            default: network = .other
            }
        }

        /// For the hourly line of the extension's log.
        var kind: NetworkUse.Kind {
            switch network {
            case .wifi: return .wifi
            case .cellular: return .cellular
            case .other: return .neither
            }
        }
    }

    private let paths: SharedPaths
    private let queue: DispatchQueue
    /// Loads what `run` says; false: it runs already.
    private let load: () throws -> Bool
    private let say: (String) -> Void
    /// Nothing could be loaded.
    private let fail: (Error) -> Void

    private var walk = NetworkWalk()
    private var path: Path?
    private var looking: DispatchWorkItem?
    /// Looks in a row that found a Wi-Fi without its name, though names can be read here.
    private var nameless = 0
    private var defaults: UserDefaults { AppGroup.defaults }

    init(paths: SharedPaths, queue: DispatchQueue, load: @escaping () throws -> Bool, say: @escaping (String) -> Void, fail: @escaping (Error) -> Void) {
        self.paths = paths
        self.queue = queue
        self.load = load
        self.say = say
        self.fail = fail
    }

    /// Which line of the plan is in force.
    private var turn: NetworkTurn {
        get { NetworkWord.decode(defaults.data(forKey: SharedKey.networkTurn))?.turn ?? NetworkTurn() }
        set { defaults.set(NetworkWord(newValue).encoded(), forKey: SharedKey.networkTurn) }
    }

    /// What this network asks for; nil: the owner has no plan, and the tunnel runs what the app has stored for it.
    var run: NetworkWays.Run? {
        guard let run = NetworkWays.read(from: paths)?.run(for: turn), FileManager.default.fileExists(atPath: paths.networkConfig(run.name).path) else { return nil }
        return run
    }

    /// What a configuration is loaded for.
    struct Ground: Equatable {
        /// Nil: as usual.
        let way: NetworkPlan.Way?
        /// What goes past the VPN is held to it (`ConfigBuilder.direct`); nil: nothing is.
        let interface: String?
    }

    func ground(of run: NetworkWays.Run?) -> Ground { Ground(way: run?.way, interface: run?.way == .direct ? path?.interface : nil) }

    /// Of the running one.
    var loaded: Ground?

    // MARK: The iPhone's path

    /// Before the core starts. The app has just seen the network by itself; when iOS starts the tunnel (On Demand, Settings)
    /// nobody has, and what is stored for the tunnel may be another network's.
    func begin(byApp: Bool) {
        guard NetworkWays.exist(in: paths) else { return }
        path = Self.glance()
        guard !byApp, let path, let ways = NetworkWays.read(from: paths) else { return }
        walk.forget()
        if let next = walk.look(named(path.network, ways.plan), turn: turn, plan: ways.plan) { turn = next }
    }

    /// The path has changed, or the core has a monitor anew.
    func changed(_ path: Path) {
        // From one Wi-Fi to another it may be the same path: only a look tells.
        let isSame = path == self.path
        self.path = path
        if !isSame || looking == nil { lookSoon() }
    }

    /// The iPhone has slept: a Wi-Fi known by the app's word only may be another one, and nobody goes past the VPN on a guess.
    func woke() {
        guard let ways = NetworkWays.read(from: paths), walk.isStale(turn, plan: ways.plan) else { return }
        walk.forget()
        look()
    }

    func stop() {
        looking?.cancel()
        looking = nil
    }

    private func lookSoon(in wait: TimeInterval? = nil) {
        looking?.cancel()
        looking = nil
        guard NetworkWays.exist(in: paths) else {
            // A plan made later begins with the app's word.
            walk = NetworkWalk()
            return
        }
        let work = DispatchWorkItem { [weak self] in self?.look() }
        looking = work
        // By the clock on the wall: the other one stands still while the iPhone sleeps.
        queue.asyncAfter(wallDeadline: .now() + (wait ?? walk.pause(isHeld: loaded?.interface != nil)), execute: work)
    }

    private func look() {
        looking = nil
        guard let path, let ways = NetworkWays.read(from: paths) else { return }
        let network = named(path.network, ways.plan)
        if network == .wifi(nil), !ways.plan.own.isEmpty, defaults.bool(forKey: SharedKey.networkNames), nameless < 3 {
            // It has only just joined: the name comes a moment later. The server in use goes on until then; without the VPN
            // nothing goes on for long, on what may be somebody else's network.
            nameless += 1
            lookSoon(in: nameless == 1 ? 1 : 2)
            if loaded?.interface == nil || nameless == 1 { return }
        } else {
            nameless = 0
        }
        let next = walk.look(network, turn: turn, plan: ways.plan)
        if let next { turn = next }
        // The same server on another network goes on as it is, whatever the app has stored for the next start meanwhile. The same
        // network by another interface (cellular has several): what is held to the old one is held to this.
        let ground = ground(of: run), isAnother = ground.way != loaded?.way || path.interface != nil && ground.interface != loaded?.interface
        do {
            guard isAnother, try load() else {
                if next != nil { tellApp() }
                return
            }
            say(told)
        } catch {
            say("конфигурация этой сети не загрузилась: \(error.localizedDescription)")
            guard giveUp() else { return fail(error) }
            do { _ = try load() } catch { return fail(error) }
        }
        walk.changed()
        tellApp()
    }

    /// As usual on this network, its own configuration did not load. False: there was none.
    func giveUp() -> Bool {
        guard let run, run.way != nil else { return false }
        var turn = turn
        turn.giveUp()
        self.turn = turn
        return true
    }

    private var told: String {
        switch run?.way {
        case let .server(key)?: return "сеть сменилась: VPN перешёл на сервер этой сети «\(key.server)»"
        case .direct?: return "сеть сменилась: здесь трафик идёт мимо VPN"
        case nil: return "сеть сменилась: VPN вернулся к обычному серверу"
        }
    }

    private func tellApp() {
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), CFNotificationName(TunnelNotice.networkMoved as CFString), nil, nil, true)
    }

    // MARK: The network

    /// A Wi-Fi with its name, when some have lines of their own by name. Whether the extension may read it depends on what
    /// the app was signed with.
    private func named(_ network: NetworkPlan.Network, _ plan: NetworkPlan) -> NetworkPlan.Network {
        guard case .wifi = network, !plan.own.isEmpty else { return network }
        let answer = Answer()
        NEHotspotNetwork.fetchCurrent { network in answer.set(network?.ssid) }
        let name = answer.wait(1.5)
        let could = defaults.object(forKey: SharedKey.networkNames) as? Bool
        // One that was not read once is not all of them.
        if name != nil, could != true {
            defaults.set(true, forKey: SharedKey.networkNames)
            say("названия сетей Wi-Fi расширению видны")
        } else if name == nil, could == nil {
            defaults.set(false, forKey: SharedKey.networkNames)
            say("название сети Wi-Fi расширению не видно: для него это «Другие Wi-Fi»")
        }
        return .wifi(name)
    }

    private final class Answer: @unchecked Sendable {
        private let lock = NSLock(), done = DispatchSemaphore(value: 0)
        private var name: String?

        func set(_ name: String?) {
            let name = name?.trimmingCharacters(in: .whitespacesAndNewlines)
            lock.lock()
            self.name = name?.isEmpty == false ? name : nil
            lock.unlock()
            done.signal()
        }

        func wait(_ seconds: TimeInterval) -> String? {
            _ = done.wait(timeout: .now() + seconds)
            lock.lock()
            defer { lock.unlock() }
            return name
        }
    }

    /// The path at once, while the core has no monitor yet.
    private static func glance() -> Path? {
        let monitor = NWPathMonitor(), first = DispatchSemaphore(value: 0), once = OnceFlag()
        monitor.pathUpdateHandler = { _ in if once.claim() { first.signal() } }
        monitor.start(queue: DispatchQueue(label: "personaltunnel.glance", qos: .userInitiated))
        defer { monitor.cancel() }
        return first.wait(timeout: .now() + 1.5) == .success ? Path(monitor.currentPath) : nil
    }
}
