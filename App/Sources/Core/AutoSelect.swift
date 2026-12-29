import Foundation
import TunnelCore

/// PTLab 3.43 (the owner, 29.12): «Автовыбор» — the app chooses the server by itself among those that take part
/// (`AutoChoice`), and goes over to another one when it does not answer. The server in use is the library's choice, as
/// one chosen by hand is: the lists, Home, the rules and the tunnel all go by it. `Prefs.autoSelect` says who chose it.
///
/// In PTLab only so far (`Trial.auto`), where the delays and the failures are pretended.
final class AutoSelect {
    typealias Key = AutoChoice.Key

    /// Why the server changes by itself.
    enum Reason { case silent, faster, out }

    /// Turned on or off, or other servers take part.
    let changed = Signal()
    /// For a few seconds after the server changed by itself.
    let told = Observable<Reason?>(nil)
    private static let toldFor: TimeInterval = 7

    private unowned let app: App
    /// On its way to another server.
    private var going: Reason?
    private var silence: DispatchWorkItem?
    private var check: DispatchWorkItem?
    /// Did not answer since the VPN is on: it does not come back to them.
    private var fallen: Set<Key> = []

    init(_ app: App) {
        self.app = app
        // Each after everyone else has heard of it: the server may change there and then.
        app.health.state.observe(self, fireNow: false) { [weak self] state in
            if state == .failing { DispatchQueue.main.async { self?.serverFell() } }
        }
        app.latency.progress.observe(self, fireNow: false) { [weak self] progress in
            if !progress.running { DispatchQueue.main.async { self?.look() } }
        }
        app.tunnel.state.observe(self, fireNow: false) { [weak self] in self?.follow($0) }
        app.store.library.observe(self, fireNow: false) { [weak self] _ in self?.tidy() }
    }

    var isOn: Bool { Trial.auto && Prefs.autoSelect }

    // MARK: Who takes part

    var choice: AutoChoice {
        get { Prefs.autoChoice }
        set {
            guard newValue != Prefs.autoChoice else { return }
            Prefs.autoChoice = newValue
            changed.fire()
            // Once they are done choosing: the server in use may be out.
            check?.cancel()
            let work = DispatchWorkItem { [weak self] in self?.look() }
            check = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: work)
        }
    }

    /// What was picked in a subscription that is gone goes with it.
    private func tidy() {
        let there = app.library.subscriptions.map(\.id)
        guard !there.isEmpty else { return }
        var next = choice
        next.forget(allBut: there)
        choice = next
    }

    /// The panel's own list: subscriptions with servers in them.
    var subscriptions: [Subscription] { app.library.subscriptions.filter { !$0.nodes.isEmpty } }

    /// How many servers take part, and of how many.
    var count: (taking: Int, all: Int) {
        let subscriptions = subscriptions
        return (choice.count(in: subscriptions), subscriptions.reduce(0) { $0 + $1.nodes.count })
    }

    // MARK: The server

    func turn(_ on: Bool) {
        guard on != Prefs.autoSelect else { return }
        Prefs.autoSelect = on
        Prefs.autoServer = nil
        // With the VPN on the server stays while it answers; otherwise one is chosen as it connects.
        if on, app.tunnel.state.value == .connected {
            hold()
            look()
        }
        changed.fire()
    }

    /// Before the VPN connects: its server. False: none takes part.
    func prepare() -> Bool {
        guard isOn else { return true }
        let subscriptions = subscriptions, choice = choice
        guard choice.count(in: subscriptions) > 0 else { return false }
        fallen = []
        // The one it chose last answers, as far as is known: no change without need.
        let next: Key?
        if let current, Prefs.autoServer == Self.text(current) {
            next = choice.next(from: current, of: subscriptions, result: result)
        } else {
            next = choice.best(of: subscriptions, current: current, result: result)
        }
        if let next, next != current {
            app.store.update { $0.select(node: next.server, in: next.subscription) }
            app.remember(next.server, in: next.subscription)
        }
        hold()
        return true
    }

    /// The server in use does not answer: the best of the others; with none left it stays.
    func serverFell() {
        guard isOn, going == nil, app.tunnel.state.value == .connected, let current else { return }
        fallen.insert(current)
        guard let next = choice.next(from: current, of: subscriptions, but: fallen, result: result) else {
            app.core.note(L("Автовыбор: сервер не отвечает, а других участвующих нет."), level: 3)
            return
        }
        go(to: next, .silent)
    }

    /// Whether another server should be in its place: it takes no part any more, or there is a faster one and that is enough.
    private func look() {
        guard isOn, going == nil, app.tunnel.state.value == .connected, let current else { return }
        // One lost ping of the server in use is no silence: `health` asks twice.
        let result = { [unowned self] (key: Key) -> ProbeResult? in
            let known = self.result(key)
            if key == current, case .failed? = known { return nil }
            return known
        }
        guard let next = choice.next(from: current, of: subscriptions, but: fallen, result: result) else { return }
        go(to: next, choice.has(current.server, in: current.subscription) ? .faster : .out)
    }

    private func go(to next: Key, _ reason: Reason) {
        guard let subscription = app.library.subscription(next.subscription), let node = subscription.node(next.server) else { return }
        let name = app.store.label(of: node, in: subscription).text
        app.core.note(reason == .silent ? Lf("Автовыбор: сервер не отвечает, VPN переходит на «%@».", name) : Lf("Автовыбор: VPN переходит на «%@».", name))
        going = reason
        told.set(nil)
        app.goOver(to: next.server, in: next.subscription)
        hold()
    }

    private func follow(_ state: TunnelState) {
        switch state {
        case .connected:
            guard let going else { return }
            self.going = nil
            told.set(going)
            silence?.cancel()
            let work = DispatchWorkItem { [weak self] in self?.told.set(nil) }
            silence = work
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.toldFor, execute: work)
        case .disconnected:
            told.set(nil)
            // Not while the VPN only starts again on the other server.
            if !app.reconnecting { going = nil }
        case .connecting, .disconnecting, .reasserting:
            break
        }
        testInUse(state)
    }

    /// Its delay is shown beside it, on Home and in the panel.
    private func testInUse(_ state: TunnelState) {
        guard state == .connected, isOn, let current, app.latency.entry(current.subscription, current.server) == nil,
              let subscription = app.library.subscription(current.subscription), let node = subscription.node(current.server) else { return }
        app.ping(node: node, in: subscription)
    }

    private func hold() { Prefs.autoServer = current.map(Self.text) }

    private var current: Key? {
        guard let subscription = app.library.activeSubscription, let node = app.library.selectedNodeID(in: subscription) else { return nil }
        return Key(subscription: subscription.id, server: node)
    }

    private static func text(_ key: Key) -> String { LatencyService.key(key.subscription, key.server) }

    private func result(_ key: Key) -> ProbeResult? {
        if let known = app.latency.entry(key.subscription, key.server)?.result { return known }
        #if LAB
        return LabPing.steady(key.server)
        #else
        return nil
        #endif
    }
}
