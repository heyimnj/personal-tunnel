import Foundation
import TunnelCore
import UIKit

/// The app's services and the actions screens call. Both interface styles use
/// this and nothing else to reach the core.
final class App {
    static let shared = App()

    let paths: SharedPaths?
    let store: LibraryStore
    let tunnel = TunnelController()
    let core = CoreClient()
    let latency = LatencyService()
    /// 5.0 beta 6: how long the app has been on screen, for the copied log.
    let screen = ScreenWatch()
    /// 3.5: whether traffic really goes through the connected server.
    lazy var health = ConnectionHealth(tunnel: tunnel)
    /// PTLab 3.43: the server chosen by the app itself.
    lazy var auto = AutoSelect(self)
    /// 5.0 beta 8: a server of its own for each network.
    lazy var networks = NetworkServers(self)
    /// Subscriptions being refreshed right now.
    let refreshing = Observable<Set<Int64>>([])
    /// A short message for the user (errors, results of actions).
    let notice = Observable<String?>(nil)
    /// 3.3 beta 3: the order of servers or subscriptions changed because of the
    /// connection (a server rose or went back, a subscription rose).
    let orderChanged = Signal()
    private var lastLifted: String?
    /// PTLab 3.35: the subscription the VPN goes through, and since when — since it connected, or
    /// since a server of this subscription was chosen meanwhile. Another server of the same one is
    /// no new beginning, nor is a restart on it. nil: the VPN is off.
    private(set) var carrier: (subscription: Int64, since: Date)?
    /// The VPN has been seen coming up.
    private var sawStart = false
    /// 3.2.2: an update of the connected subscription changed the server the tunnel
    /// runs: «Конфиг сервера обновлён — переподключиться?» is offered at the top.
    /// The core is not restarted on its own: a call or a download would be cut.
    let serverUpdateOffered = Observable(false)
    /// What the running tunnel was given (`ConfigBuilder.runningFingerprint`).
    private var runningServers: String?
    /// 5.0 beta 8: and whom it may go over to by itself (`AutoStandbys`).
    private(set) var runningStandbys: AutoStandbys.Given?
    /// The update on offer, and the one the owner put off: not offered again.
    private var offeredServers: String?
    private var declinedServers: String?

    /// The server the VPN is connected (or connecting) to: it rises in its
    /// subscription's list under the pinned ones, and goes back when the VPN is off.
    var liftedServer: String? {
        // 3.3 beta 4: it stays up while the VPN restarts on another server (stopping,
        // the beat before the start, starting): it went back and rose again in
        // that time, and the list jerked.
        guard tunnel.state.value != .disconnected || reconnecting, !networks.isDirect, let subscription = library.activeSubscription,
              let node = library.selectedNodeID(in: subscription) else { return nil }
        return Arrangement.server(subscription.id, node)
    }

    private func noteCarrier() {
        let state = tunnel.state.value
        switch state {
        case .connecting:
            sawStart = true
        // 5.0 beta 8: on, and everything goes past it on this network: no server carries it.
        case .connected where networks.isDirect, .reasserting where networks.isDirect:
            carrier = nil
        case .connected, .reasserting:
            // Not connected yet, and another server already: it begins as the VPN connects.
            if carrier == nil, state == .reasserting { return }
            guard let id = library.activeSubscription?.id, carrier?.subscription != id else { return }
            // It came up out of the app's sight: since the system's own time. On already as the app
            // started — after it was unloaded, say: nothing new.
            // Nor is the server the tunnel went over to by itself in the meantime (5.0 beta 8).
            let earlier = tunnel.loaded.value && carrier == nil ? tunnel.connectedSince.value : nil
            carrier = (id, !tunnel.catchingUp && (carrier != nil || sawStart) ? Date() : earlier ?? .distantPast)
        case .disconnecting, .disconnected:
            // Stopped only to start again on another server: it goes on.
            guard !reconnecting else { return }
            carrier = nil
            sawStart = false
        }
    }

    /// Tells the lists when the connected server changed; a connected subscription
    /// rises for good (`Arrangement.raised`).
    private func connectionOrderChanged() {
        noteCarrier()
        var changed = false
        let lifted = liftedServer
        if lifted != lastLifted {
            lastLifted = lifted
            changed = true
        }
        if tunnel.state.value == .connected, let subscription = library.activeSubscription {
            let key = Arrangement.subscription(subscription.id)
            var arrangement = Prefs.arrangement
            if arrangement.raised.first != key {
                arrangement.raise(key)
                Prefs.arrangement = arrangement
                changed = true
            }
        }
        if changed { orderChanged.fire() }
    }

    private init() {
        #if LAB
        // PTLab keeps everything in its own folder: it must never read or write the
        // app's group (a signing tool may hand it the same group as the app).
        paths = LabData.paths
        #elseif canImport(Darwin)
        paths = AppGroup.containerURL.map(SharedPaths.init)
        #else
        paths = nil
        #endif
        // 3.3 (PT-08): before the store marks this install as run.
        Prefs.seedKillSwitch(hasLegacyData: paths.map { FileManager.default.fileExists(atPath: $0.legacyDatabase.path) || FileManager.default.fileExists(atPath: $0.library.path) } ?? false)
        if let paths { LibraryStore.protectStoredData(paths) }
        store = LibraryStore(paths: paths)
        store.onRead = { [weak self] in
            guard let self else { return }
            self.core.note(L("Подписки прочитаны после разблокировки."), level: 4)
            self.connectionOrderChanged()
            if self.tunnel.loaded.value { self.refreshDue() }
        }
        #if LAB
        LabData.seedIfEmpty(store)
        #endif
        if let paths { CoreClient.setUp(paths: paths) }
        store.library.observe(self, fireNow: false) { [weak self] _ in
            self?.routeServers = [:]
            self?.noteCarrier()
        }
        if store.unread { core.note(L("Подписки не прочитаны при запуске (телефон заблокирован): прочитаются после разблокировки."), level: 3) }
        tunnel.state.observe(self) { [weak self] state in
            guard let self else { return }
            self.connectionOrderChanged()
            if self.refreshDueWhenSettled, state == .connected || state == .disconnected {
                self.refreshDueWhenSettled = false
                self.autoRefreshedAt = nil
                DispatchQueue.main.asyncAfter(deadline: .now() + (state == .connected ? 1.5 : 0)) { [weak self] in self?.refreshDue() }
            }
            if self.refreshWhenSettled, state == .connected || state == .disconnected {
                self.refreshWhenSettled = false
                // A moment for the tunnel's routes to settle.
                DispatchQueue.main.asyncAfter(deadline: .now() + (state == .connected ? 1.5 : 0)) { [weak self] in self?.refreshAll(automatic: true) }
            }
            if state == .connected {
                // A tunnel the app did not start itself (On Demand, a launch with
                // the VPN on) runs the stored configuration.
                if self.runningServers == nil {
                    self.runningServers = self.activeFingerprint()
                    self.runningStandbys = self.store.storedStandbys()
                }
                self.core.start()
                self.retryAfterConnecting()
                self.tellRefusedServers()
            } else if state == .disconnected {
                self.core.stop()
                self.latency.cancel()
                if !self.reconnecting {
                    self.runningServers = nil
                    self.runningStandbys = nil
                    self.withdrawServerUpdate()
                }
                if self.reconnecting {
                    // A beat for the system to release the old session. Still
                    // «reconnecting» until then: the connected server keeps its place.
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                        guard let self, self.reconnecting else { return }
                        self.connect()
                        self.connectionOrderChanged()
                    }
                }
            }
        }
        tunnel.loaded.observe(self, fireNow: false) { [weak self] loaded in
            // The automatic update waits for the tunnel's real state.
            guard loaded, let self else { return }
            // 3.1.2: a new build may read subscriptions better (what a server is
            // made of is decided when it is imported): every subscription is
            // fetched again once after an update. 3.3 beta 4: and at every launch
            // while «Автообновление подписок» is on (the owner's choice).
            let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
            let newBuild = Prefs.refreshedForBuild != build
            Prefs.refreshedForBuild = build
            // 3.2.10: otherwise only the subscriptions that are due (every 24 hours,
            // or once a day after the chosen hour), not all of them at every launch.
            if newBuild, self.refreshAutomatically() { return }
            self.refreshDue()
        }
        NotificationCenter.default.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { [weak self] _ in
            self?.core.setInBackground(false)
            self?.latency.refresh()
            self?.returnedToApp()
        }
        // Not before: the iPhone may be locked as iOS gets the app ready.
        NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in ReliabilityStore.readAhead() }
        // 3.2.9: no status stream from the extension while nobody looks at it.
        NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
            self?.core.setInBackground(true)
            BackgroundRefresh.schedule()
        }
        startAutoRefreshClock()
        tunnel.lastError.observe(self, fireNow: false) { [weak self] message in
            if let message { self?.notice.value = message }
        }
        // 5.0: the lists are empty for a reason.
        if LibraryStore.spoiled {
            // Once there is a window to say it in.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                self?.notice.value = L("Файл с подписками повреждён и не прочитался. Добавьте подписки заново или восстановите их из резервной копии.")
            }
        }
        if paths == nil {
            notice.value = Lf("Нет доступа к общей группе приложения (%@). Туннель не запустится: проверьте подпись.", "\(AppGroup.identifier)")
        }
        // It follows the network from the start, whatever is on the screen.
        if Trial.networks { _ = networks }
        // 5.0 beta 8: a namesake may be told apart by its subscription, or need not be any more (`routeServer`).
        auto.changed.observe(self) { [weak self] in self?.routeServers = [:] }
        TunnelNotices.listen()
    }

    var library: Library { store.library.value }

    // MARK: Connection

    func toggleConnection() {
        Haptics.tap()
        switch tunnel.state.value {
        case .disconnected:
            networks.connecting()
            connect()
        // 5.0 beta 8: on, and everything goes past it on this network: the button says «off», and a press asks for the VPN.
        case .connected where networks.isDirect:
            if networks.chosenByHand() { wayChanged() }
        default:
            reconnecting = false
            latency.cancel()
            tunnel.stop()
        }
    }

    // MARK: Servers of rules (5.0 beta 5)

    /// The rules' servers the core refused as it started: it runs without them, and their sites are closed.
    var refusedServers: [RuleGroup.ServerKey] {
        guard tunnel.state.value.isOn else { return [] }
        return RuleServers.refused(in: AppGroup.defaults.string(forKey: SharedKey.refusedServers))
    }

    private var refusedTold: [RuleGroup.ServerKey] = []

    /// Said once for each such list while the app runs; the rules page shows it for as long as it is so.
    private func tellRefusedServers() {
        let refused = refusedServers
        defer { refusedTold = refused }
        guard !refused.isEmpty, refused != refusedTold else { return }
        let names = refused.map { "«\(RuleEditorViewController.serverTitle($0) ?? $0.server)»" }.joined(separator: ", ")
        notice.value = Lf("Сервер из правил не запустился: %@. Сайты его правил закрыты, остальное работает.", names)
    }

    /// The launch after an update found the VPN coming up or going down: the
    /// subscriptions are fetched once it has settled.
    private var refreshWhenSettled = false

    // MARK: Automatic subscription updates (3.3 beta 4)

    /// When subscriptions were last fetched on their own.
    private var autoRefreshedAt: Date?
    private var autoRefreshTimer: Timer?
    /// A return to the app sooner than this after the last automatic update does
    /// not fetch again (switching between apps).
    static let autoRefreshPause: TimeInterval = 5 * 60
    /// Each subscription is fetched again when its last update is this old, also
    /// while the app stays open.
    static let autoRefreshAge: TimeInterval = 24 * 60 * 60

    /// Every remote subscription is fetched, quietly (failures go to the service
    /// log), not while the VPN is coming up or going down: those downloads
    /// started on one network and timed out on the other. False: nothing to fetch.
    @discardableResult
    private func refreshAutomatically() -> Bool {
        guard library.subscriptions.contains(where: \.isRemote) else { return false }
        autoRefreshedAt = Date()
        if tunnel.state.value.isBusy {
            refreshWhenSettled = true
        } else {
            refreshAll(automatic: true)
        }
        return true
    }

    /// Back in the app: the subscriptions that are due (3.2.10: not every one at
    /// every return any more).
    private func returnedToApp() {
        guard tunnel.loaded.value else { return }
        if !refreshDue() { refreshInfoIfOld() }
    }

    /// Subscriptions due by «Время обновления» (`SubscriptionSchedule`): at launch,
    /// on return to the app and every half hour while it is open. A failed update
    /// is tried again no sooner than 5 minutes later. False: nothing was due.
    @discardableResult
    private func refreshDue() -> Bool {
        guard Prefs.autoUpdateSubscriptions else { return false }
        if let last = autoRefreshedAt, Date().timeIntervalSince(last) < Self.autoRefreshPause { return false }
        let hour = Prefs.subscriptionUpdateHour
        let due = library.subscriptions.filter { $0.isRemote && SubscriptionSchedule.isDue(updatedAt: $0.updatedAt, hour: hour) }
        guard !due.isEmpty else { return false }
        autoRefreshedAt = Date()
        if tunnel.state.value.isBusy {
            // Not while the VPN is coming up or going down; once it has settled.
            refreshDueWhenSettled = true
            return true
        }
        for subscription in due { refresh(subscription.id, automatic: true) }
        return true
    }

    private var refreshDueWhenSettled = false

    /// 3.13.1: woken in the background (`BackgroundRefresh`): the subscriptions that are
    /// due are fetched; `done` once they have finished (or 25 s on), true when all did.
    func refreshInBackground(_ done: @escaping (Bool) -> Void) {
        if store.unread { store.readAgain() }
        guard Prefs.autoUpdateSubscriptions, !store.unread else { done(false); return }
        let hour = Prefs.subscriptionUpdateHour
        let due = library.subscriptions.filter { $0.isRemote && SubscriptionSchedule.isDue(updatedAt: $0.updatedAt, hour: hour) }
        guard !due.isEmpty else { done(true); return }
        // What is written for the tunnel's next start begins with the server it has gone over to since.
        auto.catchUp()
        core.note(Lf("Обновление подписок по расписанию в фоне: %@", "\(due.count)"), level: 4)
        autoRefreshedAt = Date()
        for subscription in due { refresh(subscription.id, automatic: true) }
        let ids = Set(due.map(\.id))
        let started = Date()
        func check() {
            if refreshing.value.isDisjoint(with: ids) {
                let updated = due.allSatisfy { (library.subscription($0.id)?.updatedAt ?? .distantPast) > started }
                done(updated)
            } else if Date().timeIntervalSince(started) > 25 {
                done(false)
            } else {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: check)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: check)
    }

    private func refreshStale() {
        if !refreshDue() { refreshInfoIfOld() }
    }

    // MARK: 3.13.1 — the subscription's numbers (traffic used, days left)

    /// The owner: «the data used and the time left are not updated and drift far from
    /// the truth» — they came only with a whole update (once a day). Now, on return to
    /// the app and every half hour while it is open, a subscription whose numbers are
    /// older than this asks its panel again for them alone: the servers stay, nothing
    /// is pinged.
    static let infoAge: TimeInterval = 30 * 60
    private var infoCheckedAt: [Int64: Date] = [:]
    private var infoRefreshing: Set<Int64> = []

    private func refreshInfoIfOld() {
        // 3.13.1 beta 3 (the owner): not with «Автообновление подписок» off.
        guard Prefs.autoUpdateSubscriptions, !tunnel.state.value.isBusy else { return }
        let now = Date()
        for subscription in library.subscriptions where subscription.isRemote {
            let last = max(infoCheckedAt[subscription.id] ?? .distantPast, subscription.updatedAt ?? .distantPast)
            guard now.timeIntervalSince(last) >= Self.infoAge else { continue }
            refreshInfo(subscription.id)
        }
    }

    private func refreshInfo(_ id: Int64) {
        guard let subscription = library.subscription(id), let url = subscription.url,
              !refreshing.value.contains(id), !infoRefreshing.contains(id) else { return }
        infoRefreshing.insert(id)
        infoCheckedAt[id] = Date()
        Task { @MainActor in
            defer { self.infoRefreshing.remove(id) }
            do {
                let device = try subscription.sendsDeviceIdentity ? SubscriptionService.device(hwid: subscription.hwid(device: DeviceIdentity.current())) : nil
                let fetched = try await SubscriptionService.fetch(url: url, device: device)
                self.store.update { library in
                    guard var current = library.subscription(id) else { return }
                    current.info = fetched.info.keepingUsage(of: current.info)
                    current.refusal = nil
                    library.replace(current)
                }
            } catch let refusal as SubscriptionService.Refusal {
                self.keep(refusal, of: id)
                self.core.note("«\(subscription.name)»: \(refusal.reason)", level: 3)
            } catch {
                self.core.note(Lf("«%@»: данные подписки (трафик, срок) не обновились: %@", subscription.name, error.localizedDescription), level: 4)
            }
        }
    }

    /// 5.0 beta 13 (the audit of 02.01): a message instead of servers. Its figures and its reason stay with the subscription,
    /// where it is looked at: an automatic update says nothing on screen. The servers are as they were.
    private func keep(_ refusal: SubscriptionService.Refusal, of id: Int64) {
        store.update { library in
            guard var current = library.subscription(id) else { return }
            current.info = refusal.info.over(current.info)
            current.refusal = refusal.reason
            library.replace(current)
        }
    }

    private func startAutoRefreshClock() {
        autoRefreshTimer?.invalidate()
        let timer = Timer(timeInterval: 30 * 60, repeats: true) { [weak self] _ in self?.refreshStale() }
        timer.tolerance = 5 * 60
        RunLoop.main.add(timer, forMode: .common)
        autoRefreshTimer = timer
    }

    /// Set while the tunnel is stopped to come straight back with another server.
    private(set) var reconnecting = false

    /// Stops the running tunnel and starts it again with the stored configuration:
    /// every connection, the core and Xray begin anew on the chosen server.
    func reconnect() {
        let state = tunnel.state.value
        guard state.isOn || state == .connecting else { return }
        reconnecting = true
        latency.cancel()
        tunnel.stop()
    }

    /// 3.3 (PT-07): another server (or the chosen one changed) with the VPN on:
    /// the running tunnel loads the new configuration (startOrReloadService)
    /// without going down, so nothing leaves around it in between. Only if that
    /// fails does it stop and start again as before. Call after writing the configuration.
    func switchServer() {
        guard tunnel.state.value.isOn else {
            reconnect()
            return
        }
        latency.cancel()
        let session = tunnel.connectedSince.value
        let target = activeFingerprint(), standbys = store.standbys
        withdrawServerUpdate()
        tunnel.reload { [weak self] error in
            guard let self else { return }
            guard let error else {
                self.runningServers = target
                self.runningStandbys = standbys
                self.core.note(L("Сервер сменён без перезапуска VPN."))
                self.auto.arrived()
                return
            }
            // 3.3 beta 4: the tunnel has started again meanwhile (iOS brings it back
            // after a fall) with the stored configuration: already on this server.
            if self.tunnel.connectedSince.value != session, self.tunnel.state.value != .disconnected {
                self.core.note(Lf("Сервер не сменился без перезапуска (%@), но VPN уже запустился заново на нём.", error), level: 3)
                return
            }
            self.core.note(Lf("Сервер не сменился без перезапуска (%@): VPN перезапускается.", error), level: 3)
            self.reconnect()
        }
    }

    func connect() {
        reconnecting = false
        guard auto.prepare() else {
            notice.value = L("В автовыборе не участвует ни один сервер. Отметьте серверы в настройках автовыбора.")
            return
        }
        do {
            let config = try store.writeActiveConfig()
            runningServers = activeFingerprint()
            runningStandbys = store.standbys
            withdrawServerUpdate()
            tunnel.start(config: networks.isKnown ? config : nil)
        } catch {
            notice.value = error.localizedDescription
        }
    }

    /// Picks a server. With the VPN on (or coming up) the tunnel reconnects at once
    /// on the new server, so nothing keeps running on the previous one.
    func select(node: String, in subscription: Int64) { choose(node, in: subscription, byHand: true) }

    /// The same for «Автовыбор», which stays on.
    func goOver(to node: String, in subscription: Int64) { choose(node, in: subscription, byHand: false) }

    private func choose(_ node: String, in subscription: Int64, byHand: Bool) {
        // 5.0 beta 8: the tunnel may have gone over to another network's server this very moment.
        if byHand { auto.catchUp() }
        let current = library.activeSubscription
        let previousNode: String? = current.flatMap { library.selectedNodeID(in: $0) }
        let wasAuto = Prefs.autoSelect
        // 5.0: the one chosen before is gone, and the tunnel may still run it: the one in its place is a choice too.
        let wasLost = current.map { library.lostNode(in: $0) != nil } ?? false
        var changed = current?.id != subscription || previousNode != node || wasLost
        // 5.0 beta 8: the network's own server, in use already: the usual one is not lost by a tap on it.
        if byHand, !changed, case .server? = networks.way { return }
        if byHand {
            Prefs.autoSelect = false
            if networks.chosenByHand() { changed = true }
            // 5.0 beta 8: the very server in use, for good: the tunnel must not go over to another any more.
            if wasAuto, runningStandbys != nil { changed = true }
        }
        // 5.0 beta 8: where the tunnel had gone over to before that is over.
        AppGroup.defaults.removeObject(forKey: SharedKey.autoMoves)
        latency.cancel()
        if !pendingSwitch { held = current.flatMap { subscription in previousNode.map { .init(subscription: subscription.id, server: $0) } } }
        store.update { $0.select(node: node, in: subscription) }
        if byHand, wasAuto {
            auto.told.set(nil)
            auto.changed.fire()
        }
        remember(node, in: subscription)
        // PTLab 2.98 (the owner: the chosen server changed about a second after the tap): the
        // core's configuration was written in the same moment as the list showed the choice,
        // and the list waited for it. Now the list shows it first; the configuration and the
        // switch follow a frame later — one for quick taps in a row, the last one's.
        pendingSwitch = pendingSwitch || changed
        selectGeneration += 1
        let generation = selectGeneration
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) { [weak self] in
            guard let self, generation == self.selectGeneration else { return }
            let changed = self.pendingSwitch
            self.pendingSwitch = false
            self.applySelection(changed: changed)
        }
    }

    /// 5.0 beta 8: the tunnel has gone over to this server by itself (`AutoSelect.catchUp`): it is the choice now. It runs
    /// already, so nothing is loaded; the stored configuration begins with it from now on.
    func wentOver(to node: String, in subscription: Int64) {
        store.update { $0.select(node: node, in: subscription) }
        remember(node, in: subscription)
        wentOver()
    }

    /// The same to what another network asks for (`NetworkServers.catchUp`): to a server, if it is another than before, or past
    /// them. `standbys`: whom it may go over to there.
    func wentOver(to server: RuleGroup.ServerKey?, standbys: AutoStandbys.Given?) {
        latency.cancel()
        if let server { wentOver(to: server.server, in: server.subscription) } else { wentOver() }
        runningStandbys = standbys
        health.startOver()
    }

    private func wentOver() {
        _ = try? store.writeActiveConfig()
        withdrawServerUpdate()
        if runningServers != nil { runningServers = activeFingerprint() }
        connectionOrderChanged()
    }

    /// 5.0 beta 8: the network lets everything past the VPN, or through it again (`NetworkServers`): the same server, another
    /// configuration.
    func wayChanged() { applySelection(changed: true) }

    /// Used last: first among those that are not pinned.
    func remember(_ node: String, in subscription: Int64) {
        var arrangement = Prefs.arrangement
        arrangement.remember(Arrangement.server(subscription, node))
        Prefs.arrangement = arrangement
    }

    private var pendingSwitch = false
    private var selectGeneration = 0
    /// The server in use while another one is being chosen.
    private var held: RuleGroup.ServerKey?

    private func applySelection(changed: Bool) {
        guard tunnel.state.value.isOn || tunnel.state.value == .connecting else {
            _ = try? store.writeActiveConfig()
            return
        }
        do {
            try store.writeActiveConfig()
        } catch {
            notice.value = error.localizedDescription
            // 5.0 beta 8: no configuration can be made of the one chosen (the first server of its chain is gone, say). The VPN
            // goes on through the one it had, and the lists must not say otherwise.
            if let held { store.update { $0.select(node: held.server, in: held.subscription) } }
            held = nil
            auto.stay()
            networks.stay()
            return
        }
        held = nil
        if changed { switchServer() }
        connectionOrderChanged()
    }

    /// 3.3 (PT-16): «Подробный журнал для диагностики» — the core logs at «info»
    /// (every connection) for 30 minutes, then goes back to «warn» by itself.
    func setDiagnosticLog(_ on: Bool) {
        Prefs.diagnosticLogUntil = on ? Date().addingTimeInterval(ConfigBuilder.diagnosticLogDuration) : nil
        reloadTunnel()
        if on {
            DispatchQueue.main.asyncAfter(deadline: .now() + ConfigBuilder.diagnosticLogDuration + 1) { [weak self] in self?.endDiagnosticLogIfDue() }
        }
    }

    /// The half hour is over: the setting goes (the extension has switched the
    /// level itself if it was running).
    func endDiagnosticLogIfDue() {
        guard let until = Prefs.diagnosticLogUntil, until <= Date() else { return }
        Prefs.diagnosticLogUntil = nil
        reloadTunnel()
    }

    func reloadTunnel() {
        // 4.1: stored with the VPN off as well: iOS may start it by itself (On Demand).
        _ = try? store.writeActiveConfig()
        guard tunnel.state.value.isOn else { return }
        let target = activeFingerprint(), standbys = store.standbys
        // 3.3 beta 3: a reload that did not take effect leaves the old configuration
        // running; the tunnel is restarted then, as when the server changes.
        tunnel.reload { [weak self] error in
            guard let self else { return }
            guard let error else {
                // The latest stored configuration runs now, an update on offer included.
                self.runningServers = target
                self.runningStandbys = standbys
                self.withdrawServerUpdate()
                return
            }
            self.core.note(Lf("Настройки не применились без перезапуска (%@): VPN перезапускается.", error), level: 3)
            self.reconnect()
        }
    }

    /// Routing switches changed: rewrite the configuration and apply it.
    func networkSettingsChanged() {
        tunnel.applySettings()
        // 3.7 beta 7: the core reloads a second after the last change, not on every
        // tap — four reloads in thirteen seconds ended in a crash of the core (30.11).
        pendingReload?.cancel()
        let reload = DispatchWorkItem { [weak self] in
            self?.reloadTunnel()
            // 5.0 beta 8: by «Режим трафика» nothing may go through the server any more, or all of it again.
            self?.connectionOrderChanged()
        }
        pendingReload = reload
        DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: reload)
    }

    private var pendingReload: DispatchWorkItem?

    // MARK: Subscriptions

    /// Adds what the import confirmation showed (PT-14). `sendsDeviceData`: the
    /// switch on that screen for a subscription address.
    func add(text: String, sendsDeviceData: Bool = Prefs.deviceDataForNewSubscriptions, completion: @escaping (String?) -> Void) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let url = URL(string: trimmed), let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https", !trimmed.contains("\n") {
            Task { @MainActor in
                do {
                    // 3.3: a new subscription's panel gets an HWID of its own (HMAC with its host).
                    let probe = Subscription(id: 0, name: "", url: trimmed, hwidPerHost: true)
                    let device = try sendsDeviceData ? SubscriptionService.device(hwid: probe.hwid(device: DeviceIdentity.current())) : nil
                    let fetched = try await SubscriptionService.fetch(url: trimmed, device: device)
                    self.logImport(fetched, name: fetched.title ?? SubscriptionHeaders.fallbackName(url: trimmed))
                    let wasEmpty = self.library.activeSubscription == nil
                    self.store.update { library in
                        let id = library.allocateID()
                        library.subscriptions.append(Subscription(id: id, name: fetched.title ?? SubscriptionHeaders.fallbackName(url: trimmed), url: trimmed,
                                                                  nodes: fetched.nodes, updatedAt: Date(), info: fetched.info,
                                                                  sendsDeviceIdentity: sendsDeviceData, hwidPerHost: true))
                        if library.activeSubscriptionID == nil { library.activeSubscriptionID = id }
                    }
                    if wasEmpty { self.firstServersCame() }
                    completion(App.joined(fetched.summary, CertificateCheck.summary(fetched.nodes)))
                } catch {
                    completion(error.localizedDescription)
                }
            }
            return
        }
        do {
            let result = try ContentImporter.parse(trimmed)
            let nodes = NodeAssembler.assemble(result.nodes)
            let wasEmpty = library.activeSubscription == nil
            store.update { library in
                let id = library.allocateID()
                let name = result.suggestedName ?? nodes.first?.name ?? L("Серверы")
                library.subscriptions.append(Subscription(id: id, name: nodes.count == 1 ? name : Lf("Серверы (%@)", "\(nodes.count)"), nodes: nodes, updatedAt: Date()))
                if library.activeSubscriptionID == nil { library.activeSubscriptionID = id }
            }
            if wasEmpty { firstServersCame() }
            completion(App.joined(result.summary, CertificateCheck.summary(nodes)))
        } catch {
            completion(error.localizedDescription)
        }
    }

    /// 5.0: there is something for iOS to start the VPN on again (`TunnelController.startsItself`).
    private func firstServersCame() {
        _ = try? store.writeActiveConfig()
        if Prefs.autoConnect { tunnel.applySettings() }
    }

    /// Messages of an import, one after another (nil when there are none).
    static func joined(_ parts: String?...) -> String? {
        let present = parts.compactMap { $0 }.filter { !$0.isEmpty }
        return present.isEmpty ? nil : present.joined(separator: " ")
    }

    /// A server typed in by hand: a subscription of its own, like a pasted link.
    func addManual(_ outbound: JSONValue, name: String) {
        let nodes = NodeAssembler.assemble([ParsedNode(name: name, outbound: outbound)])
        store.update { library in
            let id = library.allocateID()
            library.subscriptions.append(Subscription(id: id, name: name, nodes: nodes, updatedAt: Date()))
            if library.activeSubscriptionID == nil { library.activeSubscriptionID = id }
        }
        notice.value = Lf("Сервер «%@» добавлен.", name)
    }

    /// A server changed in the editor: same tag, new fields.
    func replace(node tag: String, in id: Int64, outbound: JSONValue, name: String) {
        store.update { library in
            guard var subscription = library.subscription(id), let index = subscription.nodes.firstIndex(where: { $0.id == tag }) else { return }
            var object = outbound
            object["tag"] = .string(tag)
            subscription.nodes[index].outbound = object
            subscription.nodes[index].members = []
            subscription.nodes[index].name = name
            // The provider's link no longer describes the server.
            subscription.nodes[index].link = nil
            library.replace(subscription)
        }
        // The server in use changed: the tunnel comes back on its new settings.
        if let active = library.activeSubscription, active.id == id, library.selectedNodeID(in: active) == tag {
            _ = try? store.writeActiveConfig()
            switchServer()
        } else if tunnelUses(id) {
            reloadTunnel()
        } else {
            storeForNextStart()
        }
    }

    /// 3.1.6: a server edited with what it is made of (a group's servers, an Xray
    /// server's outbounds) kept.
    func update(node tag: String, in id: Int64, outbound: JSONValue, members: [JSONValue], name: String) {
        store.update { library in
            guard var subscription = library.subscription(id), let index = subscription.nodes.firstIndex(where: { $0.id == tag }) else { return }
            var object = outbound
            object["tag"] = .string(tag)
            subscription.nodes[index].outbound = object
            subscription.nodes[index].members = members
            if !name.isEmpty { subscription.nodes[index].name = name }
            subscription.nodes[index].link = nil
            library.replace(subscription)
        }
        if let active = library.activeSubscription, active.id == id, library.selectedNodeID(in: active) == tag {
            _ = try? store.writeActiveConfig()
            switchServer()
        } else if tunnelUses(id) {
            reloadTunnel()
        } else {
            storeForNextStart()
        }
    }

    /// `attempt`: 1 for the quiet second try after a network error with the VPN on.
    /// `automatic`: not asked for (launch, return, a day old): its problems go to
    /// the service log, not on screen.
    func refresh(_ id: Int64, attempt: Int = 0, automatic: Bool = false) {
        guard let subscription = library.subscription(id), let url = subscription.url, !refreshing.value.contains(id) else { return }
        let say = { [weak self] (text: String, level: Int32) in
            guard let self else { return }
            if automatic { self.core.note(text, level: level) } else { self.notice.value = text }
        }
        refreshing.value.insert(id)
        Task { @MainActor in
            defer { self.refreshing.value.remove(id) }
            do {
                let device = try subscription.sendsDeviceIdentity ? SubscriptionService.device(hwid: subscription.hwid(device: DeviceIdentity.current())) : nil
                let fetched = try await SubscriptionService.fetch(url: url, device: device)
                self.logImport(fetched, name: subscription.name)
                let running = self.tunnelUses(id)
                let previous = running ? self.activeFingerprint() : nil
                // On a network with a server of its own the usual one takes its place by itself.
                var byNetwork = false
                if case .server? = self.networks.way { byNetwork = true }
                self.store.update { library in
                    guard var current = library.subscription(id) else { return }
                    current.nodes = fetched.nodes
                    current.info = fetched.info.keepingUsage(of: current.info)
                    current.updatedAt = Date()
                    current.warnings = fetched.summary.map { [$0] } ?? []
                    current.refusal = nil
                    library.replace(current)
                }
                if running { self.activeSubscriptionUpdated(id, previous: previous) } else { self.storeForNextStart() }
                if let summary = App.joined(fetched.summary, CertificateCheck.summary(fetched.nodes)) { say(summary, 3) }
                self.noteLostRuleServer(before: subscription)
                self.noteLostFirstServer(before: subscription)
                if !byNetwork { self.noteLostServer(before: subscription) }
            } catch let error as URLError where self.tunnel.state.value == .connecting {
                // 3.3 beta 4: the VPN is coming up under the download: again once it is up.
                self.retryThroughTunnel.insert(id)
                self.core.note(Lf("«%@»: сервер подписки не ответил (%@), пока VPN подключался: повтор после подключения.", subscription.name, error.localizedDescription), level: 4)
            } catch let error as URLError where self.tunnel.state.value.isOn && attempt == 0 {
                // 3.3 beta 4: the network changed under the download (the VPN came up
                // or was restarted): one more try a moment later, without a message.
                self.core.note(Lf("«%@»: сервер подписки не ответил (%@): ещё одна попытка.", subscription.name, error.localizedDescription), level: 4)
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.refresh(id, attempt: 1, automatic: automatic) }
            } catch let error as URLError where !self.tunnel.state.value.isOn {
                // Without the VPN the subscription server may be out of reach (blocked
                // networks): try again through the tunnel once it is up.
                self.retryThroughTunnel.insert(id)
                // 3.2.1: an automatic update notes this as information: it is
                // expected on a network that blocks the panel, and taken care of.
                say(Lf("«%@»: сервер подписки не ответил (%@). Без VPN он может быть недоступен: подписка обновится сама после подключения.", subscription.name, error.localizedDescription), 4)
            } catch {
                if let refusal = error as? SubscriptionService.Refusal { self.keep(refusal, of: id) }
                // 3.2.5: with the device's data off, a panel's refusal most often asks
                // for exactly that: the way to turn it on is named.
                let hint = subscription.sendsDeviceIdentity ? "" : " " + L("Передача данных устройства для этой подписки выключена: многие панели без HWID не дают серверы. Включить: Конфиденциальность → «Передавать данные устройства провайдеру».")
                say("«\(subscription.name)»: \(error.localizedDescription)" + hint, 3)
            }
        }
    }

    // MARK: Updated servers of the running tunnel (3.2.2)

    /// The server the core counts traffic under as `tag`. 4.0.5 (the owner: «Эстония · 1»,
    /// «Эстония · 2»): a provider's balancer is one server in the lists, and the core knows
    /// it by its members — their traffic is the balancer's.
    struct RouteServer {
        /// What its traffic is added up by: its own tag, or (4.1) the one it runs under
        /// for a rule.
        let tag: String
        /// Its whole name, as the provider gave it.
        let name: String
        /// As the list shows it.
        let title: String
    }

    func routeServer(_ tag: String) -> RouteServer {
        if let known = routeServers[tag] { return known }
        let key = RuleServers.key(ofTag: tag)
        var server = RouteServer(tag: tag, name: key?.server ?? tag, title: key?.server ?? tag)
        if let (subscription, node) = library.server(ofRoute: tag) {
            let title = store.label(of: node, in: subscription).text
            // Told apart by its subscription from a namesake: of the connection's own, of a rule, or (5.0 beta 8) of those
            // «Автовыбор» may go over to.
            var rivals = Set(RuleGroup.servers(Prefs.ruleGroups).filter { $0.server == node.id }.map(\.subscription))
            if let active = library.activeSubscription, active.node(node.id) != nil { rivals.insert(active.id) }
            if auto.isOn {
                let all = auto.subscriptions, choice = auto.choice
                rivals.formUnion(all.filter { $0.node(node.id) != nil && choice.holds(.init(subscription: $0.id, server: node.id), in: all) }.map(\.id))
            }
            let origin = rivals.contains { $0 != subscription.id } ? " · " + subscription.name : ""
            // One and the same server, whether it ran under its own tag or a rule's: with «Автовыбор» turned on or off
            // meanwhile it has run under both.
            server = RouteServer(tag: RuleServers.tag(.init(subscription: subscription.id, server: node.id)), name: node.id + origin, title: title + origin)
        }
        routeServers[tag] = server
        return server
    }

    /// Asked for every row once a second while analytics is open; forgotten when the library changes.
    private var routeServers: [String: RouteServer] = [:]

    /// What the tunnel would run with the stored servers and settings.
    private func activeFingerprint() -> String? {
        guard let subscription = library.activeSubscription else { return nil }
        return ConfigBuilder.runningFingerprint(subscription, selected: library.selectedNodeID(in: subscription), options: store.tunnelOptions(on: subscription))
    }

    /// Whether the tunnel runs anything of a subscription: it is the connected one, or
    /// (4.1) a rule of this connection goes through a server of it, or (5.0 beta 8) one of
    /// these servers goes through a server of it first.
    private func tunnelUses(_ id: Int64) -> Bool {
        guard let active = library.activeSubscription else { return false }
        return active.id == id || runningKeys(on: active).contains { $0.subscription == id || Prefs.chains[$0]?.subscription == id }
    }

    /// The servers sites go through: the one in use, and those of the rules of this connection.
    private func runningKeys(on active: Subscription) -> [ServerChains.Key] {
        (library.selectedNodeID(in: active).map { [.init(subscription: active.id, server: $0)] } ?? []) + store.tunnelOptions(on: active).rules.compactMap(\.via)
    }

    // MARK: What is set for a server beside its subscription (`ServerOwnForm`)

    /// The server it goes through first (5.0 beta 8, `ServerChains`), and the fingerprint of its own (beta 9,
    /// `OwnFingerprints`); nil: by itself, and as all. A tunnel that runs it goes over at once; `edited`: the server itself is
    /// being changed too, and that will do it.
    func set(first: ServerChains.Key?, fingerprint: String?, of node: String, in id: Int64, edited: Bool = false) {
        let key = ServerChains.Key(subscription: id, server: node)
        let moved = Prefs.chains[key] != first
        guard moved || Prefs.ownFingerprints[key] != fingerprint else { return }
        Prefs.ownFingerprints[key] = fingerprint
        if moved {
            Prefs.chains[key] = first
            chainsChanged.fire()
        }
        if !edited, let active = library.activeSubscription {
            if active.id == id, library.selectedNodeID(in: active) == node {
                applySelection(changed: true)
            } else if runningKeys(on: active).contains(where: { $0 == key || Prefs.chains[$0] == key }) {
                reloadTunnel()
            } else {
                storeForNextStart()
            }
        }
        // «Автовыбор» rests on a server behind another one, and passes it by.
        if moved { auto.chainsChanged() }
        // Its last ping was of another way. The next one waits for the tunnel to be on this one.
        latency.forget(id, node)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            guard let self, let subscription = self.library.subscription(id), let server = subscription.node(node) else { return }
            self.ping(node: server, in: subscription)
        }
    }

    /// Some server has a first one now, another, or none any more: the lists and Home show it.
    let chainsChanged = Signal()

    /// The first server of a chain is gone: the server behind it stays shut, as going without the first one would show it
    /// the iPhone's address. Said on screen when the VPN goes, or would go, by it.
    private func noteLostFirstServer(before: Subscription) {
        guard let active = library.activeSubscription, let node = library.activeNode else { return }
        let now = library.subscription(before.id)
        guard let first = Prefs.chains[.init(subscription: active.id, server: node.id)], first.subscription == before.id,
              before.node(first.server) != nil, now?.node(first.server) == nil else { return }
        let text = ServerChains.Problem.gone.error(store.label(of: node, in: active).text).message
        core.note(Redactor.redact(text), level: 3)
        notice.value = text
    }

    /// 5.0: an update took away the very server in use. Another one is in its place, and that is said on screen; not for a
    /// server that went through another one first (`Library.lostChained`): there the owner chooses, and nothing goes till then.
    private func noteLostServer(before: Subscription) {
        guard let active = library.activeSubscription, active.id == before.id,
              let lost = library.lostNode(in: active), let was = before.node(lost), let now = library.activeNode else { return }
        let name = store.label(of: was, in: before).text
        let text: String
        if library.lostChained(in: active, by: Prefs.chains) != nil {
            text = Lf("Сервера «%@» больше нет, а он шёл через другой сервер. Выберите в списке, через какой подключаться.", name)
        } else if Prefs.autoSelect {
            // «Автовыбор» chooses, and shows whom.
            return
        } else if tunnel.state.value.isOn {
            text = Lf("Сервера «%@» больше нет в подписке. После переподключения VPN пойдёт через «%@».", name, store.label(of: now, in: active).text)
        } else {
            text = Lf("Сервера «%@» больше нет в подписке. Вместо него выбран «%@».", name, store.label(of: now, in: active).text)
        }
        core.note(Redactor.redact(text), level: 3)
        notice.value = text
    }

    /// 5.0 beta 8: or knows a server of it to go over to by itself.
    private func tunnelKnows(_ id: Int64) -> Bool {
        tunnelUses(id) || runningStandbys?.servers.contains { RuleServers.key(ofTag: $0)?.subscription == id } == true
    }

    /// 4.1: a server a rule goes through is gone (an update took it away, or the owner
    /// deleted it), and the rule's sites stay shut until another is chosen: said on screen,
    /// after an automatic update too.
    private func noteLostRuleServer(before: Subscription) {
        let now = library.subscription(before.id)
        guard let lost = RuleGroup.servers(Prefs.ruleGroups).first(where: { $0.subscription == before.id && before.node($0.server) != nil && now?.node($0.server) == nil }) else { return }
        let text = Lf("Сервера «%@» из правил больше нет: сайты этих правил не откроются, пока в них не выбран другой.", lost.server)
        core.note(Redactor.redact(text), level: 3)
        notice.value = text
    }

    /// A subscription the tunnel runs a server of (`tunnelUses`) was updated. The new
    /// configuration is stored at once (the next connection takes it); the running core
    /// is left alone when the servers it runs did not change (new names, other servers),
    /// and otherwise restarted only when the owner agrees (`applyServerUpdate`).
    private func activeSubscriptionUpdated(_ id: Int64, previous: String?) {
        let state = tunnel.state.value
        guard state.isOn || state == .connecting else {
            _ = try? store.writeActiveConfig()
            return
        }
        // 5.0: nothing can be made until the owner has chosen a server; the VPN goes on as it is.
        if let active = library.activeSubscription, library.lostChained(in: active, by: Prefs.chains) != nil { return withdrawServerUpdate() }
        guard let now = activeFingerprint() else { return }
        if now == (runningServers ?? previous) {
            if offeredServers != nil { withdrawServerUpdate() }
            storeForNextStart()
            return
        }
        // Written for a start by the system (On Demand) or the next connection;
        // the running tunnel reads it only when it is reloaded.
        _ = try? store.writeActiveConfig()
        guard now != declinedServers, now != offeredServers else { return }
        core.note(library.activeSubscription?.id == id ? L("Подписка обновлена: параметры текущего сервера изменились. Новые применятся после переподключения.")
            : L("Подписка обновлена: параметры сервера из правил изменились. Новые применятся после переподключения."), level: 4)
        offeredServers = now
        serverUpdateOffered.set(true)
    }

    /// 5.0 beta 8: servers of any subscription may stand by in the tunnel (`AutoStandbys`), or be another network's own: it
    /// takes the updated ones as it starts next, or goes over to them, and is not disturbed for them now.
    private func storeForNextStart() {
        if auto.isOn || store.hasWays { _ = try? store.writeActiveConfig() }
    }

    /// «Переподключиться»: the tunnel loads the updated server.
    func applyServerUpdate() {
        withdrawServerUpdate()
        do {
            try store.writeActiveConfig()
        } catch {
            notice.value = error.localizedDescription
            return
        }
        switchServer()
    }

    /// «Позже»: this update is not offered again; the next connection takes it.
    func declineServerUpdate() {
        declinedServers = offeredServers
        withdrawServerUpdate()
    }

    private func withdrawServerUpdate() {
        offeredServers = nil
        if serverUpdateOffered.value { serverUpdateOffered.set(false) }
    }

    /// What the subscription served, and every server that was skipped with why
    /// (names only: never addresses or keys).
    private func logImport(_ fetched: SubscriptionService.Fetched, name: String) {
        core.note(Redactor.redact(Lf("Подписка «%@»: %@ (User-Agent %@), серверов %@, пропущено %@.", name, fetched.format, fetched.agent, "\(fetched.nodes.count)", "\(fetched.issues.count)")), level: 4)
        if fetched.added > 0 {
            core.note(Lf("Подписка «%@»: ещё %@ серверов есть только в обычном списке ссылок — добавлены.", name, "\(fetched.added)"), level: 4)
        }
        for issue in fetched.issues {
            core.note(Redactor.redact(Lf("Пропущен «%@»: %@", issue.name, issue.reason)), level: 3)
        }
    }

    /// Subscriptions whose download failed without the VPN; refreshed once it connects.
    private var retryThroughTunnel: Set<Int64> = []

    private func retryAfterConnecting() {
        let ids = retryThroughTunnel
        retryThroughTunnel = []
        guard !ids.isEmpty else { return }
        // A moment for the tunnel's routes to settle.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            // 3.2.1: quietly; the first failure has already been reported.
            for id in ids { self?.refresh(id, automatic: true) }
        }
    }

    func refreshAll(automatic: Bool = false) {
        for subscription in library.subscriptions where subscription.isRemote { refresh(subscription.id, automatic: automatic) }
    }

    /// «Удалить все данные» (3.2.1): the VPN is stopped and its configuration
    /// removed, then subscriptions and servers, statistics, results, logs, crash
    /// reports and the HWID are erased. Interface and network settings stay.
    func eraseAllData(_ done: @escaping () -> Void) {
        reconnecting = false
        retryThroughTunnel = []
        latency.clearResults()
        tunnel.removeConfiguration { [weak self] in
            guard let self else { done(); return }
            self.core.stop()
            self.core.clearLogs()
            self.core.resetStatistics()
            DeviceIdentity.erase()
            Prefs.eraseServerData()
            self.screen.erase()
            let group = AppGroup.defaults
            // 3.13.1 beta 3 (the owner): the traffic over time and the last session's total go too.
            let keys = [SharedKey.lastTunnelError, SharedKey.tunnelStartedAt, SharedKey.tunnelMemory, SharedKey.diagnosticLogUntil,
                        SharedKey.trafficTimeline, SharedKey.lastSession, SharedKey.trafficCarry, SharedKey.refusedServers, SharedKey.autoMoves,
                        SharedKey.networkTurn, SharedKey.networkNames]
            for key in keys { group.removeObject(forKey: key) }
            // 3.3: a link the app copied may still be on the clipboard (two minutes at most).
            Clipboard.clearOwn()
            // A beat for the extension to finish writing its last lines before they go.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                for key in keys { group.removeObject(forKey: key) }
                self.store.eraseAll {
                    self.tunnel.crash.value = nil
                    self.tunnel.lastError.value = nil
                    self.notice.value = L("Все данные удалены.")
                    done()
                }
            }
        }
    }

    func delete(subscription id: Int64) {
        // 5.0 beta 8: with a network's own server the usual one takes its place, and the VPN goes on.
        let wasActive = library.activeSubscription?.id == id && (networks.usual.map { $0.subscription == id } ?? true)
        let before = library.subscription(id), knew = tunnelKnows(id)
        store.update { $0.remove(subscription: id) }
        forgetOwn { $0.subscription == id }
        networks.serversChanged()
        // 5.0: what is stored for iOS to start by itself must not hold the servers deleted.
        if library.activeSubscription == nil {
            store.removeActiveConfig()
        } else if wasActive, (try? store.writeActiveConfig()) == nil {
            store.removeActiveConfig()
        }
        if wasActive, tunnel.state.value.isOn {
            tunnel.stop()
        } else if library.activeSubscription == nil {
            if Prefs.autoConnect { tunnel.applySettings() }
        } else if knew { reloadTunnel() } else { storeForNextStart() }
        if let before {
            noteLostRuleServer(before: before)
            noteLostFirstServer(before: before)
        }
    }

    /// What was set for servers their owner has deleted goes with them; a chain whose first server is gone does not.
    private func forgetOwn(_ gone: (ServerChains.Key) -> Bool) {
        var chains = Prefs.chains, fingerprints = Prefs.ownFingerprints
        fingerprints.forget(gone)
        if fingerprints != Prefs.ownFingerprints { Prefs.ownFingerprints = fingerprints }
        chains.forget(gone)
        guard chains != Prefs.chains else { return }
        Prefs.chains = chains
        chainsChanged.fire()
    }

    func delete(node tag: String, in id: Int64) {
        guard let before = library.subscription(id) else { return }
        var subscription = before
        subscription.nodes.removeAll { $0.id == tag }
        if subscription.nodes.isEmpty { delete(subscription: id); return }
        store.update { $0.replace(subscription) }
        forgetOwn { $0 == .init(subscription: id, server: tag) }
        networks.serversChanged()
        if tunnelKnows(id) { reloadTunnel() } else { storeForNextStart() }
        noteLostRuleServer(before: before)
        noteLostFirstServer(before: before)
    }

    func rename(node tag: String, in id: Int64, to name: String) {
        store.update { library in
            guard var subscription = library.subscription(id), let index = subscription.nodes.firstIndex(where: { $0.id == tag }) else { return }
            subscription.nodes[index].name = name
            library.replace(subscription)
        }
    }

    func rename(subscription id: Int64, to name: String) {
        store.update { library in
            guard var subscription = library.subscription(id), !name.isEmpty else { return }
            subscription.name = name
            library.replace(subscription)
        }
    }

    // MARK: Latency

    /// The subscription whose servers can be URL-tested: the one in the running tunnel.
    var tunnelSubscription: Int64? { tunnel.state.value == .connected ? library.activeSubscription?.id : nil }

    func ping(_ subscriptions: [Subscription]) {
        let items = subscriptions.flatMap { subscription in subscription.nodes.map { (subscription: subscription, node: $0) } }
        latency.test(items, tunnelSubscription: tunnelSubscription, tunnelUp: tunnel.state.value != .disconnected)
    }

    func ping(nodes: [(Subscription, ServerNode)]) {
        guard !nodes.isEmpty else { return }
        latency.test(nodes.map { (subscription: $0.0, node: $0.1) }, tunnelSubscription: tunnelSubscription, tunnelUp: tunnel.state.value != .disconnected)
    }

    /// One server's ping: joins a running test instead of stopping it.
    func ping(node: ServerNode, in subscription: Subscription) { ping(more: [(subscription, node)]) }

    func ping(more nodes: [(Subscription, ServerNode)]) {
        latency.add(nodes.map { (subscription: $0.0, node: $0.1) }, tunnelSubscription: tunnelSubscription, tunnelUp: tunnel.state.value != .disconnected)
    }
}

enum Haptics {
    private static let light = UIImpactFeedbackGenerator(style: .light)
    private static let softGenerator = UIImpactFeedbackGenerator(style: .soft)
    private static let picker = UISelectionFeedbackGenerator()

    static func tap() { if Prefs.hapticsEnabled { light.impactOccurred() } }
    /// Wakes the haptic engine before a gesture that will tap (3.1.7): the first
    /// tap of a cold engine cost the main thread a few frames mid-swipe.
    static func prepare() {
        guard Prefs.hapticsEnabled else { return }
        light.prepare()
        softGenerator.prepare()
    }
    /// 3.5.14 (the owner): servers, subscriptions and the tab bar — lighter than
    /// the settings' `tap`, yet clearly felt (3.5.13's soft 0.3 was barely there).
    static func item() { if Prefs.hapticsEnabled { light.impactOccurred(intensity: 0.65) } }
    static func soft(_ intensity: CGFloat = 0.6) { if Prefs.hapticsEnabled { softGenerator.impactOccurred(intensity: intensity) } }
    /// 3.8.5 (the owner): a held subscription — crisper; a held server — softer.
    private static let rigid = UIImpactFeedbackGenerator(style: .rigid)
    /// PTLab 2.93 (the owner: the bar's tick «quicker, ringing, shorter»): a crisp rigid click.
    static func click() { if Prefs.hapticsEnabled { rigid.impactOccurred(intensity: 0.6) } }
    static func holdSubscription() { if Prefs.hapticsEnabled { rigid.impactOccurred(intensity: 0.85) } }
    static func holdServer() { if Prefs.hapticsEnabled { softGenerator.impactOccurred(intensity: 0.75) } }
    static func selection() { if Prefs.hapticsEnabled { picker.selectionChanged() } }
    static func result(_ ok: Bool) {
        guard Prefs.hapticsEnabled else { return }
        UINotificationFeedbackGenerator().notificationOccurred(ok ? .success : .error)
    }
}
