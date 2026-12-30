import Foundation
import TunnelCore

extension TrafficMode {
    var title: String {
        switch self {
        case .rules: return L("По правилам")
        case .vpn: return L("Всё через VPN")
        case .direct: return L("Всё напрямую")
        }
    }

    /// Of the mode, wherever it stands (Rules, Home).
    static let sign = "arrow.triangle.swap"
}

/// 5.0 beta 8 (the owner, 29.12): «Сервер для каждой сети» — at home one server, on someone else's Wi-Fi another, on cellular
/// a third. A network's own server becomes the library's choice while the iPhone is there, and the usual one comes back
/// after it; a server chosen by hand stays until the network changes. «Автовыбор» rests where a network has its own.
///
/// With the VPN on it is the tunnel that sees the networks, the app being closed too: it has a configuration for each
/// (`LibraryStore.storeWays`), loads the one asked for and says so (`NetworkWord`), and the app takes that over (`catchUp`).
/// The app looks by itself while the VPN is off, and tells a Wi-Fi by its name where the tunnel may not read it.
final class NetworkServers {
    /// The plan, the network the iPhone is on, or what that asks for; and the traffic's mode.
    let changed = Signal()
    /// For a few seconds after the server changed because of the network.
    let told = Observable(false)
    private static let toldFor: TimeInterval = 7

    private unowned let app: App
    private let watch = NetworkWatch()
    private var telling: DispatchWorkItem?
    /// On its way to what the network asks for.
    private var going = false
    /// The VPN was asked for by hand before the network was made out.
    private var pressed = false

    init(_ app: App) {
        self.app = app
        shown = Shown(way: app.store.way, line: Prefs.networkTurn.place, network: nil, plan: app.store.plan, mode: Prefs.trafficMode)
        watch.needsName = { [weak self] in self.map { $0.isOpen || !$0.plan.own.isEmpty } ?? false }
        // Each after everyone else has heard of it: the server may change there and then.
        watch.looked.observe(self) { [weak self] in self?.settleNext() }
        app.store.library.observe(self, fireNow: false) { [weak self] _ in self?.settleNext() }
        app.tunnel.loaded.observe(self, fireNow: false) { [weak self] _ in self?.settleNext() }
        // A copy restored may have brought another plan, and the classic style has none.
        Prefs.appearanceChanged.observe(self) { [weak self] in self?.settleNext() }
        app.tunnel.state.observe(self, fireNow: false) { [weak self] in self?.follow($0) }
    }

    private func settleNext() { DispatchQueue.main.async { [weak self] in self?.settle() } }

    /// Where the iPhone is, as seen last; nil: not known yet.
    var network: NetworkPlan.Network? { watch.network }

    /// On a Wi-Fi whose name cannot be read.
    var isNameless: Bool { watch.network == .wifi(nil) && watch.hasAsked }

    /// Its page is open: it offers the Wi-Fi the iPhone is on by name.
    var isOpen = false { didSet { if isOpen, !oldValue { watch.look() } } }

    var plan: NetworkPlan {
        get { app.store.plan }
        set {
            guard newValue != plan else { return }
            Prefs.networkPlan = newValue
            settle(told: false)
        }
    }

    /// What a network asks for from now on; on that very network it acts at once.
    func set(_ way: NetworkPlan.Way?, for place: NetworkPlan.Place) {
        var plan = plan
        plan[place] = way
        Prefs.networkPlan = plan
        turn.plan(for: place)
        settle(told: false)
    }

    /// The tunnel goes by it on the network it was started on, and on a Wi-Fi whose name it cannot read.
    private var turn: NetworkTurn {
        get { Prefs.networkTurn }
        set {
            if newValue != Prefs.networkTurn { Prefs.networkTurn = newValue }
            let defaults = AppGroup.defaults
            guard mode != .direct, !plan.set.isEmpty,
                  NetworkWord.decode(defaults.data(forKey: SharedKey.networkTurn))?.turn.agrees(with: newValue) != true else { return }
            defaults.set(NetworkWord(newValue).encoded(), forKey: SharedKey.networkTurn)
        }
    }

    /// 5.0 beta 8 (the owner, 30.12): «Режим трафика», wherever the iPhone is.
    var mode: TrafficMode {
        get { Prefs.trafficMode }
        set {
            guard newValue != Prefs.trafficMode else { return }
            Prefs.trafficMode = newValue
            show {
                $0.way = way
                $0.mode = newValue
            }
        }
    }

    /// What this network, or the mode, asks for; nil: as usual.
    var way: NetworkPlan.Way? { app.store.way }

    /// The line of the plan that is in force; nil: as usual, or by the mode.
    var place: NetworkPlan.Place? { way == nil || mode == .direct ? nil : turn.place }

    /// The line the iPhone stands under now, whatever is set there; nil: not known.
    var here: NetworkPlan.Place? { isTold ? turn.place : network.flatMap(plan.place) }

    /// Another server, or none, was asked for by hand on this network: the plan waits for the next one.
    var isByHand: Bool { turn.byHand }

    /// It may be one of those with lines of their own: its name could not be read.
    var isGuess: Bool { turn.isGuess }

    /// The server in use as usual, while a network's own one stands in its place.
    var usual: NetworkPlan.Key? {
        guard case .server? = way else { return nil }
        return turn.usual.flatMap { app.store.has($0) ? $0 : nil }
    }

    /// The sign of a network, wherever it stands.
    static func sign(_ place: NetworkPlan.Place) -> String { place == .cellular ? "antenna.radiowaves.left.and.right" : "wifi" }

    /// The VPN is on, and lets everything past it here.
    var isDirect: Bool { app.tunnel.state.value != .disconnected && way == .direct }

    /// Until the system tells: as the VPN was left.
    private var isOn: Bool { app.tunnel.loaded.value ? app.tunnel.state.value != .disconnected : app.tunnel.leftOn }

    /// Whether the app can tell the tunnel, as it starts it, what to run: it looks by itself on a network the app has not
    /// made out yet.
    var isKnown: Bool { watch.isCurrent || !app.store.hasWays }

    private var current: NetworkPlan.Key? {
        guard let subscription = app.library.activeSubscription, let node = app.library.selectedNodeID(in: subscription) else { return nil }
        return .init(subscription: subscription.id, server: node)
    }

    /// As the tunnel and the screens were told last.
    private struct Shown: Equatable {
        var way: NetworkPlan.Way?
        /// Of the plan, whether it is in force or not.
        var line: NetworkPlan.Place?
        var network: NetworkPlan.Network?
        var plan: NetworkPlan
        var mode: TrafficMode
    }

    private var shown: Shown

    /// With the VPN on the tunnel tells which kind of network it is, and the app only a Wi-Fi's name.
    private var isTold: Bool { (app.tunnel.state.value != .disconnected || app.reconnecting) && app.store.hasWays }

    /// The network to go by; nil: the one known already.
    private var seen: NetworkPlan.Network? {
        guard watch.isCurrent, let network else { return nil }
        guard isTold else { return network }
        if case .wifi(_?) = network, turn.place != .cellular { return network }
        return nil
    }

    /// The servers have changed, or how they are reached: the one a network asks for may be gone, or there again.
    func serversChanged() { settle(told: false) }

    private func settle(told tells: Bool = true) {
        // Whether the VPN is on must be known by then, and which servers there are. One that is coming up is waited for.
        guard app.tunnel.loaded.value, app.tunnel.state.value != .connecting, !app.store.unread else { return }
        app.auto.catchUp()
        let next: NetworkPlan.Key?
        if let seen {
            next = turn.settle(plan, on: seen, current: current, has: app.store.has)
        } else {
            next = turn.settle(plan, current: current, has: app.store.has)
        }
        if pressed, watch.isCurrent {
            pressed = false
            if mode != .direct, way == .direct { turn.choose() }
        }
        let was = shown, now = Shown(way: way, line: turn.place, network: network, plan: plan, mode: mode)
        shown = now
        // With «Автовыбор» on even the same server is run otherwise: others stand by it, or none.
        let isOther = was.way != now.way && (was.way == .direct || now.way == .direct || app.auto.isOn)
        if next != nil || isOther {
            if app.tunnel.state.value.isOn, tells, was.line != now.line {
                going = true
                note(now.way)
            }
            told.set(false)
            if let next, mode == .direct {
                // Nothing goes through a server: the tunnel is left as it is.
                app.wentOver(to: next.server, in: next.subscription)
            } else if let next {
                app.goOver(to: next.server, in: next.subscription)
            } else {
                app.wayChanged()
            }
        } else if was.plan != now.plan {
            // What is set for other networks: the tunnel finds it there.
            _ = try? app.store.writeActiveConfig()
        }
        // It may have names in it now.
        if was.plan != now.plan { watch.look() }
        if now != was { changed.fire() }
    }

    /// The tunnel has seen another network by itself, now or while the app was closed, and runs already what is set for it.
    /// True: it is on another server since then, or past them, or as usual again.
    @discardableResult
    func catchUp() -> Bool {
        guard isOn, !app.store.unread, app.store.hasWays,
              let word = NetworkWord.decode(AppGroup.defaults.data(forKey: SharedKey.networkTurn)), !word.turn.agrees(with: turn) else { return false }
        var next = turn
        next.follow(word.turn)
        // A Wi-Fi's name may be the app's to tell.
        defer { settleNext() }
        let way = app.store.way(by: next)
        guard way != self.way else {
            turn = next
            show { $0.line = next.place }
            return false
        }
        // Where it had gone over to before that is the usual server now.
        app.auto.takeOver(isLast: false)
        let standbys = app.store.storedStandbys()
        let server = next.settle(plan, current: current, has: app.store.has)
        turn = next
        note(way)
        app.wentOver(to: server, standbys: standbys)
        if word.date.timeIntervalSinceNow > -Self.toldFor { tell() }
        show {
            $0.way = way
            $0.line = next.place
        }
        return true
    }

    /// Told of already; what else has changed meanwhile `settle` still has to see.
    private func show(_ change: (inout Shown) -> Void) {
        let was = shown
        change(&shown)
        if shown != was { changed.fire() }
    }

    private func note(_ way: NetworkPlan.Way?) {
        switch way {
        case .server?: app.core.note(L("Сеть сменилась: VPN на сервере этой сети."))
        case .direct?: app.core.note(L("Сеть сменилась: здесь трафик идёт напрямую, без VPN."))
        case nil: app.core.note(L("Сеть сменилась: VPN на обычном сервере."))
        }
    }

    /// A server, or «Автовыбор», was chosen by hand: the plan waits for the next network, and «Всё напрямую» is over. True:
    /// everything went past the VPN here, and the tunnel needs another configuration, even with the same server.
    @discardableResult
    func chosenByHand() -> Bool {
        catchUp()
        // Whatever it has changed for before, it is not the network now.
        going = false
        told.set(false)
        guard let was = way else { return false }
        // With the VPN off nothing has gone past it yet: the mode waits for it to be on.
        if mode == .direct, app.tunnel.state.value != .disconnected { Prefs.trafficMode = .rules }
        turn.choose()
        show {
            $0.way = way
            $0.mode = mode
        }
        return was == .direct
    }

    /// The VPN is turned on by hand where the plan has none: it is wanted here. The mode is no plan: it was set by hand too.
    func connecting() {
        pressed = !watch.isCurrent
        if mode != .direct, way == .direct { chosenByHand() }
    }

    /// The core has got no configuration for the network's own server: as usual here.
    func stay() {
        guard case .server? = way else { return }
        turn.giveUp()
        going = false
        _ = try? app.store.writeActiveConfig()
        show { $0.way = way }
    }

    private func follow(_ state: TunnelState) {
        switch state {
        case .connected:
            if going {
                going = false
                tell()
            }
            settleNext()
        case .disconnected:
            told.set(false)
            if !app.reconnecting {
                going = false
                pressed = false
                // From now on it is the app that looks.
                settleNext()
            }
        case .connecting, .disconnecting, .reasserting:
            break
        }
    }

    private func tell() {
        told.set(true)
        telling?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.told.set(false) }
        telling = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.toldFor, execute: work)
    }
}
