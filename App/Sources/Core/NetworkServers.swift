import Foundation
import TunnelCore

/// 5.0 beta 8 (the owner, 29.12): «Сервер для каждой сети» — at home one server, on someone else's Wi-Fi another, on cellular
/// a third. A network's own server becomes the library's choice while the iPhone is there, and the usual one comes back
/// after it; a server chosen by hand stays until the network changes. «Автовыбор» rests where a network has its own.
final class NetworkServers {
    /// The plan, the network the iPhone is on, or what that asks for.
    let changed = Signal()
    /// For a few seconds after the server changed because of the network.
    let told = Observable(false)
    private static let toldFor: TimeInterval = 7

    private unowned let app: App
    private let watch = NetworkWatch()
    private var telling: DispatchWorkItem?
    /// On its way to what the network asks for.
    private var going = false

    init(_ app: App) {
        self.app = app
        shown = Shown(way: nil, network: nil, plan: Prefs.networkPlan)
        // Each after everyone else has heard of it: the server may change there and then.
        watch.network.observe(self) { [weak self] _ in self?.settleNext() }
        app.store.library.observe(self, fireNow: false) { [weak self] _ in self?.settleNext() }
        app.tunnel.loaded.observe(self, fireNow: false) { [weak self] _ in self?.settleNext() }
        // A copy restored may have brought another plan.
        Prefs.appearanceChanged.observe(self) { [weak self] in self?.settleNext() }
        app.tunnel.state.observe(self, fireNow: false) { [weak self] in self?.follow($0) }
    }

    private func settleNext() { DispatchQueue.main.async { [weak self] in self?.settle() } }

    /// Where the iPhone is; nil: not known yet.
    var network: NetworkPlan.Network? { watch.network.value }

    var plan: NetworkPlan {
        get { Prefs.networkPlan }
        set {
            guard newValue != Prefs.networkPlan else { return }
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

    private var turn: NetworkTurn {
        get { Prefs.networkTurn }
        set { if newValue != Prefs.networkTurn { Prefs.networkTurn = newValue } }
    }

    /// What this network asks for; nil: as usual.
    var way: NetworkPlan.Way? { turn.way(plan, has: has) }

    /// The line of the plan that is in force; nil: as usual.
    var place: NetworkPlan.Place? { way == nil ? nil : turn.place }

    /// The sign of a network, wherever it stands.
    static func sign(_ place: NetworkPlan.Place) -> String { place == .cellular ? "antenna.radiowaves.left.and.right" : "wifi" }

    /// The VPN is on, and lets everything past it here.
    var isDirect: Bool { app.tunnel.state.value != .disconnected && way == .direct }

    private func has(_ key: NetworkPlan.Key) -> Bool { app.library.subscription(key.subscription)?.node(key.server) != nil }

    private var current: NetworkPlan.Key? {
        guard let subscription = app.library.activeSubscription, let node = app.library.selectedNodeID(in: subscription) else { return nil }
        return .init(subscription: subscription.id, server: node)
    }

    /// As the tunnel and the screens were told last.
    private struct Shown: Equatable {
        var way: NetworkPlan.Way?
        var network: NetworkPlan.Network?
        var plan: NetworkPlan
    }

    private var shown: Shown

    private func settle(told tells: Bool = true) {
        // Whether the VPN is on must be known by then.
        guard app.tunnel.loaded.value, let network else { return }
        let next = turn.settle(plan, on: network, current: current, has: has)
        let was = shown, now = Shown(way: way, network: network, plan: plan)
        shown = now
        if next != nil || (was.way == .direct) != (now.way == .direct) {
            if app.tunnel.state.value.isOn {
                going = tells
                note(now.way)
            }
            told.set(false)
            if let next { app.goOver(to: next.server, in: next.subscription) } else { app.wayChanged() }
        }
        if now != was { changed.fire() }
    }

    private func note(_ way: NetworkPlan.Way?) {
        switch way {
        case .server?: app.core.note(L("Сеть сменилась: VPN переходит на сервер этой сети."))
        case .direct?: app.core.note(L("Сеть сменилась: здесь трафик идёт напрямую, без VPN."))
        case nil: app.core.note(L("Сеть сменилась: VPN возвращается к обычному серверу."))
        }
    }

    /// A server, or «Автовыбор», was chosen by hand: the plan waits for the next network. True: everything went past the VPN
    /// here, and the tunnel needs another configuration, even with the same server.
    @discardableResult
    func chosenByHand() -> Bool {
        guard let was = way else { return false }
        turn.choose()
        shown.way = nil
        changed.fire()
        return was == .direct
    }

    /// The VPN is turned on by hand where the plan has none: it is wanted here.
    func connecting() { if way == .direct { chosenByHand() } }

    private func follow(_ state: TunnelState) {
        switch state {
        case .connected:
            guard going else { return }
            going = false
            told.set(true)
            telling?.cancel()
            let work = DispatchWorkItem { [weak self] in self?.told.set(false) }
            telling = work
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.toldFor, execute: work)
        case .disconnected:
            told.set(false)
            if !app.reconnecting { going = false }
        case .connecting, .disconnecting, .reasserting:
            break
        }
    }
}
