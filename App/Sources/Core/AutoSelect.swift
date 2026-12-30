import Foundation
import TunnelCore
import UIKit

/// PTLab 3.43 (the owner, 29.12), 5.0 beta 7: «Автовыбор» — the app chooses the server by itself among those that take part
/// (`AutoChoice`), and goes over to another one when it does not answer. The server in use is the library's choice, as
/// one chosen by hand is: the lists, Home, the rules and the tunnel all go by it. `Prefs.autoSelect` says who chose it.
///
/// It never tests all the servers by itself: it goes by the last pings the owner asked for. Only when the server in use
/// has fallen are a few of the others asked (`search`).
///
/// 5.0 beta 8: the tunnel does the same by itself, the app being closed too, among the few servers it was given for that
/// (`AutoStandbys`). The app takes over what it has chosen (`catchUp`), and looks further when none of those answered.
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

    init(_ app: App) {
        self.app = app
        // Each after everyone else has heard of it: the server may change there and then.
        app.health.state.observe(self, fireNow: false) { [weak self] state in
            DispatchQueue.main.async { if state == .failing { self?.serverFell() } else if state == .ok { self?.serverAnswers() } }
        }
        app.latency.changed.observe(self, fireNow: false) { [weak self] _ in
            guard let self, self.search != nil else { return }
            DispatchQueue.main.async { self.decide() }
        }
        app.latency.progress.observe(self, fireNow: false) { [weak self] progress in
            guard !progress.running else { return }
            DispatchQueue.main.async {
                self?.decide()
                self?.look()
                self?.storeBetter()
            }
        }
        app.tunnel.state.observe(self, fireNow: false) { [weak self] in self?.follow($0) }
        app.store.library.observe(self, fireNow: false) { [weak self] _ in self?.tidy() }
        app.store.lastPing = { [weak self] key in
            guard let self else { return nil }
            // One left lately for its silence comes last.
            return self.resting.contains(key) ? .failed(.timeout) : self.known(key)
        }
        // Off the screen the app stands still: what it was told before is old news once it is back.
        let center = NotificationCenter.default
        center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in self?.stopSearch() }
        center.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { [weak self] _ in
            // The end of a change may have passed unseen.
            self?.arrived()
            self?.catchUp()
            self?.searchLater(10)
        }
    }

    var isOn: Bool { Prefs.autoSelect }
    /// 5.0 beta 8: it rests on a network that has a server of its own, or none (`NetworkServers`), and while the server in use
    /// goes through another one (`ServerChains`).
    var rests: Bool { isOn && (app.networks.way != nil || app.store.isChained) }
    private var acts: Bool { isOn && !rests }

    // MARK: Who takes part

    var choice: AutoChoice {
        get { Prefs.autoChoice }
        set {
            guard newValue != Prefs.autoChoice else { return }
            Prefs.autoChoice = newValue
            changed.fire()
            lookAgain()
        }
    }

    /// A server goes through another one now, or does not any more: it may rest from now on, or have one less to go over to.
    func chainsChanged() {
        changed.fire()
        if isOn { lookAgain() }
    }

    /// Once they are done choosing: the server in use may be out, or one the tunnel may go over to.
    private func lookAgain(_ wait: TimeInterval = 2) {
        check?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.look()
            self?.tellTunnel()
        }
        check = work
        DispatchQueue.main.asyncAfter(deadline: .now() + wait, execute: work)
    }

    /// The tunnel is given others to go over to when those it has are no longer the right ones.
    private func tellTunnel() {
        // On its way to another server it is given them anyway; a search may end with none.
        guard search == nil, going == nil else {
            lookAgain(5)
            return
        }
        _ = try? app.store.writeActiveConfig()
        guard app.tunnel.state.value == .connected else { return }
        let subscriptions = subscriptions, choice = choice
        if AutoStandbys.Given.isOver(app.runningStandbys, next: app.store.standbys, takesPart: { [unowned self] tag in
            self.key(ofRoute: tag).map { $0 == self.current || choice.holds($0, in: subscriptions) && Prefs.chains[$0] == nil } ?? false
        }) { app.reloadTunnel() }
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
        if app.networks.chosenByHand() { app.wayChanged() }
        fallen = [:]
        // With the VPN on the server stays while it answers. The fastest one is chosen as the VPN connects next.
        if on { look() } else { stopSearch() }
        changed.fire()
        lookAgain()
    }

    /// Before the VPN connects: its server. False: none takes part.
    func prepare() -> Bool {
        guard acts else { return true }
        catchUp()
        let subscriptions = subscriptions, choice = choice
        guard choice.count(in: subscriptions) > 0 else { return false }
        // The one it chose last answers, as far as is known: no change without need. One chosen by hand is not kept.
        if let current, Prefs.autoServer == Self.text(current) {
            if let next = choice.next(from: current, of: subscriptions, but: left, result: known) { take(next) }
            return true
        }
        let best = choice.best(of: subscriptions, but: left, current: current, result: known)
        if let best { take(best) }
        // With no ping to go by it is no choice yet: it is made as the VPN connects next.
        if best.flatMap(known)?.milliseconds == nil { Prefs.autoServer = nil }
        return true
    }

    private func take(_ next: Key) {
        if next != current {
            app.store.update { $0.select(node: next.server, in: next.subscription) }
            app.remember(next.server, in: next.subscription)
        }
        hold()
    }

    /// Whether another server should be in its place: it takes no part any more, it is silent (since before this was turned
    /// on, say), or there is a faster one and that is enough.
    private func look() {
        guard acts, going == nil, search == nil, app.tunnel.state.value == .connected, let current else { return }
        let out = !choice.holds(current, in: subscriptions)
        if out || app.health.state.value == .failing {
            // After a search in vain the next one waits, unless a server has answered a ping since.
            if let again, answering(since: again.since, but: current) == nil { return }
            seek(out ? .out : .silent)
            return
        }
        let result = { [unowned self] (key: Key) -> ProbeResult? in
            let new = self.recent(key, 600)
            // One lost ping of the server in use is no silence: `health` asks twice.
            if key == current, case .failed? = new { return nil }
            return new
        }
        // Compared by the ping that has just ended, not by what a server showed hours ago. It answers, so it rests no more.
        guard let next = choice.next(from: current, of: subscriptions, but: left.subtracting([current]), result: result), result(next) != nil else { return }
        go(to: next, .faster)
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

    // MARK: The server in use is silent

    /// How many of the others are asked at a time.
    private static let asks = 10
    /// The fastest of those that have answered by now is taken; with none, the rest are waited for: all of them have failed
    /// after some 7 s, but the tests themselves may be long in beginning.
    private static let haste: TimeInterval = 4
    private static let patience: TimeInterval = 30

    private struct Search {
        let from: Key
        let why: Reason
        let asked: [Key]
        let began = Date()
        /// Whether the server in use has answered after all; nil: it is still asked.
        var back: Bool?
    }

    private var search: Search?
    /// Asked in vain since it fell: others come next.
    private var inVain: Set<Key> = []
    /// The next search after one in vain, and since when it waits.
    private var again: (work: DispatchWorkItem, since: Date)?
    /// Did not answer in the tunnel, and when: for a while it does not come back to them, whatever their pings say.
    private var fallen: [Key: Date] = [:]
    private static let rest: TimeInterval = 10 * 60
    private var resting: Set<Key> { Set(fallen.filter { $0.value.timeIntervalSinceNow > -Self.rest }.keys) }
    /// 5.0 beta 8: whom it does not go over to: those, and the servers that go through another one — by hand only.
    private var left: Set<Key> { resting.union(Prefs.chains.servers) }
    /// No more changes than this within that time: when one server after another falls silent, it is not the servers.
    private static let most = 3

    func serverFell() { seek(.silent) }

    /// The likeliest of the others are asked first: their last pings may be hours old, and with no network at all none of
    /// them answers either. The server then stays: its address does not change for nothing.
    private func seek(_ why: Reason) {
        guard acts, going == nil, search == nil, app.tunnel.state.value == .connected, let current else { return }
        let falls = fallen.values.filter { $0.timeIntervalSinceNow > -Self.rest }.sorted()
        if why == .silent, falls.count >= Self.most {
            app.core.note(L("Автовыбор: за 10 минут замолчали три сервера подряд — похоже, дело не в них. VPN остаётся на этом."), level: 3)
            searchLater(falls[falls.count - Self.most].timeIntervalSinceNow + Self.rest + 1)
            return
        }
        let subscriptions = subscriptions, choice = choice, left = left.union([current])
        // The tunnel has asked its own by itself by now, and none of them answered: the others come first.
        let own = why == .silent ? Set((app.runningStandbys?.servers ?? []).compactMap(key(ofRoute:))) : []
        var asked = choice.candidates(of: subscriptions, but: left.union(inVain).union(own), limit: Self.asks, result: known)
        if asked.isEmpty, !inVain.union(own).isEmpty {
            // Every one has been asked by now: from the beginning.
            inVain = []
            asked = choice.candidates(of: subscriptions, but: left, limit: Self.asks, result: known)
        }
        let nodes = asked.compactMap { key in subscriptions.first { $0.id == key.subscription }.flatMap { subscription in subscription.node(key.server).map { (subscription, $0) } } }
        guard !nodes.isEmpty else {
            if why == .silent { app.core.note(L("Автовыбор: сервер не отвечает, а других участвующих нет."), level: 3) }
            return
        }
        if why == .silent { app.core.note(Lf("Автовыбор: сервер не отвечает, проверяются другие: %@.", "\(nodes.count)"), level: 3) }
        let search = Search(from: current, why: why, asked: asked)
        self.search = search
        stopWaiting()
        app.ping(more: nodes)
        for wait in [Self.haste, Self.patience] {
            DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in
                if self?.search?.began == search.began { self?.decide() }
            }
        }
        guard why == .silent else { return }
        // And the server itself once more: it may only have been the network, gone for a moment.
        Task { @MainActor [weak self] in
            let probes = NetworkProbes()
            let result = await LatencyRunner.deadline(seconds: 3) { await probes.url(tag: current.server, link: ConfigBuilder.probeURL, timeoutMs: 2500) }
            guard let self, self.search?.began == search.began else { return }
            self.search?.back = result.milliseconds != nil
            self.decide()
        }
    }

    private func decide() {
        guard let search else { return }
        guard acts, going == nil, app.tunnel.state.value == .connected, current == search.from else {
            stopSearch()
            return
        }
        if search.back == true {
            app.core.note(L("Автовыбор: сервер снова отвечает, VPN остаётся на нём."))
            stopSearch()
            app.health.answered()
            return
        }
        let waited = Date().timeIntervalSince(search.began)
        let all = (search.back != nil || search.why != .silent) && search.asked.allSatisfy { recent($0, waited) != nil }
        guard all || waited >= Self.haste else { return }
        // Any server will do: a ping the owner has asked for may be running too. No answer from before: the network may
        // have gone after it.
        let next = answering(since: search.began, but: search.from)
        guard next != nil || all || waited >= Self.patience || !app.latency.progress.value.running else { return }
        self.search = nil
        guard let next else {
            inVain.formUnion(search.asked)
            app.core.note(L("Автовыбор: другие серверы тоже не ответили — похоже, нет интернета. VPN остаётся на прежнем."), level: 3)
            searchLater(30)
            return
        }
        inVain = []
        if search.why == .silent { fallen[search.from] = Date() }
        go(to: next, search.why)
    }

    /// The fastest of the others that have answered since then.
    private func answering(since: Date, but server: Key) -> Key? {
        let age = Date().timeIntervalSince(since)
        return choice.best(of: subscriptions, but: left.union([server])) { recent($0, age) ?? .failed(.timeout) }
    }

    private func stopSearch() {
        search = nil
        inVain = []
        stopWaiting()
    }

    private func stopWaiting() {
        again?.work.cancel()
        again = nil
    }

    private func serverAnswers() {
        guard search?.why != .silent else {
            search?.back = true
            decide()
            return
        }
        inVain = []
        // One that takes no part is left all the same.
        if let current, choice.holds(current, in: subscriptions) { stopWaiting() }
    }

    /// Once more, if there is still a reason by then.
    private func searchLater(_ wait: TimeInterval) {
        guard acts else { return }
        stopWaiting()
        let work = DispatchWorkItem { [weak self] in
            self?.again = nil
            self?.look()
        }
        again = (work, Date())
        DispatchQueue.main.asyncAfter(deadline: .now() + wait, execute: work)
    }

    // MARK: The tunnel

    /// 5.0 beta 8: what the tunnel has done by itself, now or while the app was closed: where the iPhone has gone
    /// (`NetworkServers`) comes first, and then whom it has gone over to there.
    func catchUp() {
        if app.networks.catchUp() { testInUse(app.tunnel.state.value) }
        takeOver()
    }

    /// The tunnel may have gone over to another server. That one is the choice then: the VPN goes through it already.
    /// `isLast`: false — it did so on the network before, and is on something else now.
    func takeOver(isLast: Bool = true) {
        guard acts, going == nil, let current,
              let moves = AutoMoves.decode(AppGroup.defaults.data(forKey: SharedKey.autoMoves))?.moves, let last = moves.last,
              // They begin at the server the app knows of: another one was chosen since otherwise.
              let first = moves.firstIndex(where: { key(ofRoute: $0.from) == current }), let next = key(ofRoute: last.to) else { return }
        for move in moves[first...] where move.silent {
            if let left = key(ofRoute: move.from), left != key(ofRoute: move.to) { fallen[left] = move.date }
        }
        fallen[next] = nil
        // There and back, or from one part of a provider's group to another.
        guard next != current, let subscription = app.library.subscription(next.subscription), let node = subscription.node(next.server) else { return }
        stopSearch()
        let name = app.store.label(of: node, in: subscription).text
        app.core.note(last.silent ? Lf("Автовыбор: сервер не отвечал, VPN перешёл на «%@».", name) : Lf("Автовыбор: VPN перешёл на «%@».", name))
        guard isLast else {
            take(next)
            return
        }
        app.wentOver(to: next.server, in: next.subscription)
        hold()
        guard app.tunnel.state.value == .connected else { return }
        if last.date.timeIntervalSinceNow > -Self.toldFor { tell(last.silent ? .silent : .faster) }
        app.health.startOver()
        testInUse(.connected)
    }

    /// The pings have shown likelier ones to go over to: the tunnel takes them as it starts next, by itself too.
    private func storeBetter() {
        guard acts, search == nil, going == nil else { return }
        _ = try? app.store.writeActiveConfig()
    }

    /// The server the tunnel runs under this tag: a part of a provider's group is that group.
    private func key(ofRoute tag: String) -> Key? {
        app.library.server(ofRoute: tag).map { Key(subscription: $0.subscription.id, server: $0.node.id) }
    }

    /// The server that was gone over to runs, as the core says. Its state alone may say nothing: with a configuration that
    /// runs already nothing is loaded again.
    func arrived() {
        guard going != nil, app.tunnel.state.value == .connected else { return }
        follow(.connected)
        app.health.startOver()
    }

    /// The change came to nothing: the core has got no configuration for that server.
    func stay() { going = nil }

    private func follow(_ state: TunnelState) {
        switch state {
        case .connected:
            if let going {
                self.going = nil
                // Another one may have been chosen by hand on the way.
                if isOn { tell(going) }
            }
            // On since before the app was opened, or loaded anew by the tunnel itself.
            catchUp()
        case .disconnected:
            told.set(nil)
            // Not while the VPN only starts again on the other server.
            if !app.reconnecting {
                going = nil
                stopSearch()
            }
        case .connecting, .disconnecting, .reasserting:
            break
        }
        testInUse(state)
    }

    private func tell(_ reason: Reason) {
        told.set(reason)
        silence?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.told.set(nil) }
        silence = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.toldFor, execute: work)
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

    // MARK: What the pings said

    /// A server's last ping; before the first one since the app started, the last delay of the day.
    private func known(_ key: Key) -> ProbeResult? {
        if let last = app.latency.entry(key.subscription, key.server) ?? app.latency.lastDelay(key.subscription, key.server) { return last.result }
        #if LAB
        return LabPing.steady(key.server)
        #else
        return nil
        #endif
    }

    /// Its last ping, if it is no older than that.
    private func recent(_ key: Key, _ age: TimeInterval) -> ProbeResult? {
        guard let entry = app.latency.entry(key.subscription, key.server), entry.date.timeIntervalSinceNow >= -age else { return nil }
        return entry.result
    }
}
