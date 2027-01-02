import Foundation
import TunnelCore
import UIKit

/// The user's subscriptions and servers. One file in the shared container,
/// written off the main thread; views observe `library`.
final class LibraryStore {
    let library: Observable<Library>
    let paths: SharedPaths?
    private let queue = DispatchQueue(label: "personaltunnel.library", qos: .utility)
    private typealias Labels = (stamp: Int, labels: [String: ServerLabels.Label])
    private var labelCache: [Int64: Labels] = [:]
    private var toldCache: [Int64: Told] = [:]

    /// 3.13.1 (the owner: «subscriptions vanish»): the file is there but could not be
    /// read — iOS started the app (prewarm, the system) while the phone was locked, and
    /// the file was closed until it is unlocked (`completeUnlessOpen`, now after the first unlock). The library then
    /// showed empty («0 серверов») until a relaunch, and any change in between wrote that
    /// empty library over the real one. Now nothing is written until it is read; it is
    /// read again as soon as the phone is unlocked or the app comes forward.
    private(set) var unread = false
    /// 5.0: the file was there and is not a library: kept aside, and the lists begin empty. Said on screen.
    private(set) static var spoiled = false

    init(paths: SharedPaths?) {
        self.paths = paths
        var loaded = Library()
        var unread = false
        if let paths {
            try? paths.prepare()
            switch Self.read(paths) {
            case let .loaded(value):
                loaded = value
            case .unreadable:
                unread = true
            case .missing:
                if !Prefs.migratedFrom1x, let snapshot = LegacyDatabase.read(paths: paths) {
                    loaded = LibraryStore.migrate(snapshot)
                }
            }
        }
        if !unread { Prefs.migratedFrom1x = true }
        self.unread = unread
        library = Observable(loaded)
        if paths != nil, !unread, !loaded.subscriptions.isEmpty { save() }
        if unread {
            for name in [UIApplication.protectedDataDidBecomeAvailableNotification, UIApplication.willEnterForegroundNotification, UIApplication.didBecomeActiveNotification] {
                NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in self?.readAgain() }
            }
        }
    }

    private enum ReadResult {
        case loaded(Library)
        case missing
        /// There, but closed (the phone locked) or not readable now.
        case unreadable
    }

    private static func read(_ paths: SharedPaths) -> ReadResult {
        let files = FileManager.default
        guard files.fileExists(atPath: paths.library.path) else { return .missing }
        guard let data = try? Data(contentsOf: paths.library) else { return .unreadable }
        guard let value = try? JSONDecoder().decode(Library.self, from: data) else {
            // Read, but not a library (cut short): kept aside, not written over.
            let aside = paths.library.deletingLastPathComponent().appendingPathComponent("library-unreadable.json")
            try? files.removeItem(at: aside)
            try? files.moveItem(at: paths.library, to: aside)
            spoiled = true
            return .missing
        }
        return .loaded(value)
    }

    /// The library was not readable at launch: read now (once it is, the changes made in
    /// the meantime — none are saved — give way to it). True when it is read.
    @discardableResult
    func readAgain() -> Bool {
        guard unread, let paths else { return !unread }
        guard case let .loaded(value) = Self.read(paths) else { return false }
        unread = false
        Prefs.migratedFrom1x = true
        labelCache = [:]
        library.value = value
        onRead?()
        return true
    }

    /// Called once a library unreadable at launch has been read.
    var onRead: (() -> Void)?

    private static func migrate(_ snapshot: LegacyDatabase.Snapshot) -> Library {
        let prefs = snapshot.preferences
        let selected = LegacyMigration.decodeInt(prefs["selected_profile_id"])
        let tag = prefs["preferred_outbound_tag"].flatMap { String(data: $0, encoding: .utf8) }
        let library = LegacyMigration.library(from: snapshot.profiles, selectedProfileID: selected, preferredTag: tag)
        // Network switches lived in the database.
        func seed(_ key: String, _ apply: (Bool) -> Void) {
            if let value = LegacyMigration.decodeBool(prefs[key]) { apply(value) }
        }
        seed("ad_blocking_enabled") { Prefs.adBlocking = $0 }
        seed("bypass_russian_sites") { Prefs.bypassRussia = $0 }
        seed("exclude_local_networks") { Prefs.localNetwork = $0 }
        seed("enforce_routes") { Prefs.secureDNS = $0 }
        seed("app_lock_enabled") { Prefs.appLock = $0 }
        let onDemand = LegacyMigration.decodeBool(prefs["on_demand_enabled"]) ?? false
        let alwaysOn = LegacyMigration.decodeBool(prefs["always_on"]) ?? false
        Prefs.autoConnect = onDemand || alwaysOn
        if let mode = prefs["connection_mode"].flatMap({ String(data: $0, encoding: .utf8) }) { Prefs.autoSelect = mode == "Авто" && tag?.isEmpty != false }
        return library
    }

    // MARK: Mutations

    func update(_ change: (inout Library) -> Void) {
        if unread { readAgain() }
        var copy = library.value
        change(&copy)
        guard copy != library.value else { return }
        library.value = copy
        save()
    }

    private func save() {
        guard let paths, !unread else { return }
        let snapshot = library.value
        queue.async {
            guard let data = try? JSONEncoder().encode(snapshot) else { return }
            try? data.write(to: paths.library, options: .atomic)
            // 3.3 (PT-15) closed the library while the phone was locked
            // (`completeUnlessOpen`). 3.13.1: as the tunnel's own file (tunnel.json, the
            // same servers and keys) — open after the first unlock: the scheduled update
            // runs in the background at night, and a launch by iOS on a locked phone
            // showed no subscriptions.
            try? FileManager.default.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: paths.library.path)
        }
    }

    /// 3.3 (PT-15), at every launch: the app's own data (`PersonalTunnel/`) stays
    /// out of iCloud and computer backups; copies of the configuration the core
    /// wrote before 3.3 (the container's `configuration.json` and those in crash,
    /// OOM and power reports) are deleted; crash reports older than 7 days go.
    static func protectStoredData(_ paths: SharedPaths) {
        let files = FileManager.default
        try? paths.prepare()
        // 3.3 beta 2: 1.x data (kept on the device for a way back, as the owner
        // decided) leaves the backups too: it holds 1.x's subscriptions and keys.
        let legacy = [paths.legacyDatabase, paths.legacyConfigs] + ["-wal", "-shm", "-journal"].map { URL(fileURLWithPath: paths.legacyDatabase.path + $0) }
        for url in [paths.data, paths.container.appendingPathComponent("configuration.json")] + legacy where files.fileExists(atPath: url.path) {
            var url = url
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? url.setResourceValues(values)
        }
        try? files.removeItem(at: paths.container.appendingPathComponent("configuration.json"))
        if files.fileExists(atPath: paths.library.path) {
            try? files.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: paths.library.path)
        }
        if let walker = files.enumerator(at: paths.working, includingPropertiesForKeys: nil) {
            for case let url as URL in walker where url.lastPathComponent == "configuration.json" {
                try? files.removeItem(at: url)
            }
        }
        let weekAgo = Date().addingTimeInterval(-7 * 86_400)
        for folder in (try? files.contentsOfDirectory(at: paths.crashReports, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [] {
            let modified = (try? folder.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
            if modified < weekAgo { try? files.removeItem(at: folder) }
        }
    }

    /// «Удалить все данные» (3.2.1): an empty library, and every file the app, the
    /// extension and the core keep in the shared container — 2.x and 1.x data,
    /// the configurations, the core's copies of them, the logs and crash reports.
    /// `done` runs on the main queue once the files are gone.
    func eraseAll(_ done: @escaping () -> Void) {
        unread = false
        labelCache = [:]
        library.value = Library()
        guard let paths else { DispatchQueue.main.async(execute: done); return }
        queue.async {
            let files = FileManager.default
            let container = paths.container
            var targets = [paths.data, paths.temp, paths.legacyDatabase, paths.legacyConfigs,
                           container.appendingPathComponent("configuration.json")]
            for suffix in ["-wal", "-shm", "-journal"] {
                targets.append(URL(fileURLWithPath: paths.legacyDatabase.path + suffix))
            }
            for url in targets { try? files.removeItem(at: url) }
            // The app's own temporary files: backup copies, Xray's measuring logs.
            let temporary = files.temporaryDirectory
            for item in (try? files.contentsOfDirectory(at: temporary, includingPropertiesForKeys: nil)) ?? [] {
                try? files.removeItem(at: item)
            }
            try? paths.prepare()
            DispatchQueue.main.async(execute: done)
        }
    }

    /// PTLab 3.38 (the owner's log: frames came late just as the VPN connected): what the lists tell of a
    /// subscription's servers, worked out once for these very ones. The tags were read out of every server of every
    /// subscription each time the list was put together, and the labels' stamp was counted for each row.
    private struct Told {
        var nodes: [ServerNode]
        /// The tags are in it.
        let language: String
        let labels: [String: ServerLabels.Label]
        let badges: [String: [String]]
        let tags: [String]
    }

    private func told(of subscription: Subscription) -> Told {
        if let known = known(subscription) { return known }
        let (told, labels) = Self.tell(subscription, Language.code, labelCache[subscription.id])
        labelCache[subscription.id] = labels
        toldCache[subscription.id] = told
        return told
    }

    /// What has been told already, if it is of these very servers.
    private func known(_ subscription: Subscription) -> Told? {
        guard let told = toldCache[subscription.id], told.language == Language.code else { return nil }
        let nodes = subscription.nodes
        func start(_ nodes: [ServerNode]) -> UnsafePointer<ServerNode>? { nodes.withUnsafeBufferPointer(\.baseAddress) }
        if told.nodes.count == nodes.count, start(told.nodes) == start(nodes) { return told }
        // An update may bring the same servers once more.
        guard told.nodes == nodes else { return nil }
        toldCache[subscription.id]?.nodes = nodes
        return told
    }

    /// Worked out from nothing but what it is given: on any thread. The labels stay while the servers and their names do.
    private static func tell(_ subscription: Subscription, _ language: String, _ kept: Labels?) -> (Told, Labels) {
        let nodes = subscription.nodes
        var hasher = Hasher()
        for node in nodes { hasher.combine(node.id); hasher.combine(node.name) }
        let stamp = hasher.finalize()
        let labels = kept.flatMap { $0.stamp == stamp ? $0.labels : nil } ?? ServerLabels.make(for: nodes)
        let badges = Dictionary(nodes.map { ($0.id, $0.facts.badges) }, uniquingKeysWith: { first, _ in first })
        let told = Told(nodes: nodes, language: language, labels: labels, badges: badges,
                        tags: subscription.isStandalone || nodes.count < 2 ? [] : tags(nodes.map { badges[$0.id] ?? [] }))
        return (told, (stamp, labels))
    }

    /// 5.0 beta 10 (the owner: a lag once, at a tap on the way from analytics to Home): the same before anyone asks, for the
    /// servers' panel that is got ready meanwhile. A long subscription took some 30 ms of the main thread at once; here another
    /// one works it out, a subscription at a time. False: all of them are told.
    func tellAhead(_ subscriptions: [Subscription]) -> Bool {
        if telling { return true }
        guard let next = subscriptions.first(where: { known($0) == nil }) else { return false }
        telling = true
        let language = Language.code, kept = labelCache[next.id]
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let (told, labels) = Self.tell(next, language, kept)
            DispatchQueue.main.async {
                guard let self else { return }
                self.telling = false
                // Its servers are others by now, or somebody could not wait.
                guard self.library.value.subscription(next.id)?.nodes == next.nodes, self.known(next) == nil else { return }
                self.labelCache[next.id] = labels
                self.toldCache[next.id] = told
            }
        }
        return true
    }

    private var telling = false

    /// List labels and flags of a subscription, cached until its servers change.
    func labels(for subscription: Subscription) -> [String: ServerLabels.Label] { told(of: subscription).labels }

    /// The short tags of its servers, in display order.
    func badges(for subscription: Subscription) -> [String: [String]] { told(of: subscription).badges }

    /// The tags to narrow it by.
    func tags(for subscription: Subscription) -> [String] { told(of: subscription).tags }

    /// The tags a subscription's servers carry, most common first; a bar only
    /// when they differ (one kind of server has nothing to narrow).
    private static func tags(_ servers: [[String]]) -> [String] {
        var counts: [String: Int] = [:]
        var order: [String] = []
        for tag in servers.joined() {
            if counts[tag] == nil { order.append(tag) }
            counts[tag, default: 0] += 1
        }
        // A tag every server has does not narrow anything.
        let useful = order.filter { counts[$0] ?? 0 < servers.count }
        guard !useful.isEmpty else { return [] }
        return useful.enumerated().sorted { (counts[$0.element] ?? 0, -$0.offset) > (counts[$1.element] ?? 0, -$1.offset) }.map(\.element)
    }

    /// 5.0 beta 13 (the audit of 02.01): what hides the servers' addresses and the names, the provider's, in a text on its way
    /// out of the app. Made once for a whole log.
    func forSharing() -> (String) -> String {
        let library = library.value
        let hosts = library.serverHosts, names = SharedNames(library) { labels(for: $0) }
        return { Redactor.forSharing($0, hosts: hosts, names: names) }
    }

    func label(of node: ServerNode, in subscription: Subscription) -> ServerLabels.Label {
        labels(for: subscription)[node.id] ?? ServerLabels.Label(text: node.name, countryCode: nil)
    }

    /// The tunnel's options on the connected subscription: the settings, the rules for
    /// this connection and (4.1) the servers those send their sites through.
    func tunnelOptions(on subscription: Subscription) -> TunnelOptions { tunnelOptions(on: subscription, in: library.value, way: way) }

    /// 5.0 beta 8: the same with any server in use, and on any network (`storeWays`).
    private func tunnelOptions(on subscription: Subscription, in current: Library, way: NetworkPlan.Way?) -> TunnelOptions {
        var options = Prefs.tunnelOptions
        // 3.3 (PT-06): no server's address leaves the tunnel any more (3.1.2 sent
        // every app's traffic to them around it); the app's core is bound to the
        // physical interface for its tests instead.
        // 3.1.6: subscription panels through the VPN. 3.2.1: the ones that are
        // servers too as well — they were left out for the servers' own direct rules,
        // gone since PT-06, so a panel on a server's address followed the Russian
        // bypass outside the tunnel and timed out there (dial en0: i/o timeout).
        options.subscriptionHosts = Array(Set(current.subscriptions.filter(\.isRemote).compactMap { subscription in
            subscription.url.flatMap { URL(string: $0.trimmingCharacters(in: .whitespacesAndNewlines))?.host?.lowercased() }
        })).sorted()
        // 5.0 beta 8: this network goes past the VPN (`NetworkServers`).
        options.direct = way == .direct
        // 3.7 beta 6: the rules for this connection (all, this subscription, this server). 5.0 beta 8: a rule through the
        // server in use keeps to it when the VPN may go over to another by itself.
        options.rules = RuleGroup.flatten(Prefs.ruleGroups, subscription: subscription.id,
                                          selected: current.selectedNodeID(in: subscription), servers: subscription.nodes.map(\.id),
                                          keepsOwn: choosesItself(in: current, way: way))
        options.ruleServers = current.servers(for: options.rules)
        // 5.0 beta 8 (the owner): «Режим трафика» puts the rules aside, and a server may go through another one.
        return current.chained(options.following(Prefs.trafficMode), on: subscription, selected: current.selectedNodeID(in: subscription), by: Prefs.chains)
    }

    /// «Сервер для каждой сети», where there is such a page: the modern style.
    var plan: NetworkPlan { Trial.networks ? Prefs.networkPlan : NetworkPlan() }

    /// What this network asks for by the owner's plan (`NetworkServers`), or the traffic's mode wherever the iPhone is; nil:
    /// as usual.
    var way: NetworkPlan.Way? { way(by: Prefs.networkTurn) }

    func way(by turn: NetworkTurn) -> NetworkPlan.Way? {
        let mode = Prefs.trafficMode
        guard mode != .direct else { return .direct }
        let way = turn.way(plan, has: has)
        return mode == .vpn && way == .direct ? nil : way
    }

    /// Whether a network may ask for this server: it is there, and its first one, if it has any, as well.
    func has(_ server: NetworkPlan.Key) -> Bool {
        let current = library.value
        return current.subscription(server.subscription)?.node(server.server) != nil && current.problem(of: server, by: Prefs.chains) == nil
    }

    /// The server in use goes through another one. «Автовыбор» leaves it then: one in its place would see the address this
    /// one was not to see.
    var isChained: Bool { isChained(in: library.value) }

    private func isChained(in current: Library) -> Bool {
        guard let subscription = current.activeSubscription, let node = current.selectedNodeID(in: subscription) else { return false }
        if current.lostChained(in: subscription, by: Prefs.chains) != nil { return true }
        return Prefs.chains[.init(subscription: subscription.id, server: node)] != nil
    }

    /// The server the iPhone itself connects to: the one in use, or the first of its chain.
    var reached: ServerNode? {
        let current = library.value
        guard let subscription = current.activeSubscription, let node = current.selectedNodeID(in: subscription) else { return nil }
        guard let first = Prefs.chains[.init(subscription: subscription.id, server: node)] else { return subscription.node(node) }
        return current.subscription(first.subscription)?.node(first.server)
    }

    /// 5.0 beta 8: «Автовыбор» is at work: the VPN may go over to another server by itself, inside the tunnel too.
    private func choosesItself(in current: Library, way: NetworkPlan.Way?) -> Bool { Prefs.autoSelect && way == nil && !isChained(in: current) }

    /// 5.0 beta 8: what the app's own core tests a subscription's servers with: each through the first server it has.
    func probeOptions(for subscription: Subscription) -> TunnelOptions {
        library.value.chained(Prefs.tunnelOptions, on: subscription, by: Prefs.chains)
    }

    /// 5.0 beta 8: a server's last ping, as «Автовыбор» knows it (`AutoSelect`). Who stands by in the tunnel goes by that.
    var lastPing: (AutoChoice.Key) -> ProbeResult? = { _ in nil }
    /// Who does, in the configuration stored last.
    private(set) var standbys: AutoStandbys.Given?

    /// The same of the one a tunnel runs that the app has not started itself, or that has changed it with the network.
    func storedStandbys() -> AutoStandbys.Given? {
        guard Prefs.autoSelect, let paths else { return nil }
        let run = NetworkWord.decode(AppGroup.defaults.data(forKey: SharedKey.networkTurn)).flatMap { NetworkWays.read(from: paths)?.run(for: $0.turn) }
        guard let text = try? String(contentsOf: run.map { paths.networkConfig($0.name) } ?? paths.activeConfig, encoding: .utf8), let config = try? JSONValue.parse(text) else { return nil }
        return AutoStandbys.given(in: config)
    }

    /// The configuration the tunnel should run, and the rules in it.
    func makeActiveConfig() throws -> (config: JSONValue, xray: JSONValue?, rules: [RoutingRule]) { try make(library.value, way: way) }

    /// `current`: with the server to use as the one chosen in it.
    private func make(_ current: Library, way: NetworkPlan.Way?) throws -> (config: JSONValue, xray: JSONValue?, rules: [RoutingRule]) {
        guard let subscription = current.activeSubscription else {
            throw ImportError(L("Сначала добавьте сервер или подписку."))
        }
        if way != .direct, let lost = current.lostChained(in: subscription, by: Prefs.chains) {
            throw ImportError(Lf("Сервера «%@» больше нет, а он шёл через другой сервер. Выберите в списке, через какой подключаться.", lost))
        }
        var options = tunnelOptions(on: subscription, in: current, way: way)
        let selected = current.selectedNodeID(in: subscription)
        if choosesItself(in: current, way: way) {
            options.standbys = current.standbys(of: Prefs.autoChoice, for: options, rules: Prefs.ruleGroups, chains: Prefs.chains, known: lastPing)
            options.standbysSearch = Prefs.autoChoice.search
        }
        // 3.1.6: only what the tunnel runs, the chosen server.
        let running = ConfigBuilder.tunnelSubscription(subscription, selected: selected, options: options)
        // 3.2.7: the app's tests leave by a loopback way out of their own while the
        // kill switch is on; the extension drops it when iOS holds the switch off.
        let made = try ConfigBuilder.tunnel(subscription: running, selected: selected, options: options, probeExit: Prefs.probeExit)
        return (made.config, made.xray, options.rules)
    }

    /// 5.0: there is nothing for the tunnel to run any more: iOS must not start it on servers that were deleted.
    func removeActiveConfig() {
        guard let paths else { return }
        for url in [paths.activeConfig, paths.activeXrayConfig] { try? FileManager.default.removeItem(at: url) }
        NetworkWays.remove(from: paths)
    }

    /// Writes it for the tunnel. Returns its text.
    @discardableResult
    func writeActiveConfig() throws -> String {
        if unread, !readAgain() { throw ImportError(L("Подписки ещё не прочитаны: разблокируйте телефон и попробуйте снова.")) }
        let made = try makeActiveConfig()
        standbys = AutoStandbys.given(in: made.config)
        let text = made.config.serialized()
        if let paths {
            try Data(text.utf8).write(to: paths.activeConfig, options: .atomic)
            try? FileManager.default.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: paths.activeConfig.path)
            // Written first and read by the extension before sing-box starts.
            if let xray = made.xray {
                try Data(xray.serialized().utf8).write(to: paths.activeXrayConfig, options: .atomic)
                try? FileManager.default.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: paths.activeXrayConfig.path)
            } else {
                try? FileManager.default.removeItem(at: paths.activeXrayConfig)
            }
            storeWays(.init(way: way, config: text, xray: made.xray?.serialized()), in: paths)
        }
        return text
    }

    // MARK: «Сервер для каждой сети» with the app closed (5.0 beta 8)

    /// The tunnel sees the networks by itself, and has what each of them asks for (`storeWays`).
    var hasWays: Bool { paths.map(NetworkWays.exist) ?? false }

    /// What the tunnel is to run on every network of the plan. `now`: on this one, as has just been stored for its next start.
    private func storeWays(_ now: NetworkWays.Made, in paths: SharedPaths) {
        let mode = Prefs.trafficMode, plan = plan.following(mode)
        // Past the VPN wherever it is: no network asks for anything else.
        guard mode != .direct, !plan.set.isEmpty else {
            if NetworkWays.exist(in: paths) { NetworkWays.remove(from: paths) }
            AppGroup.defaults.removeObject(forKey: SharedKey.networkTurn)
            return
        }
        var made: [NetworkWays.Made] = []
        for way in [nil] + plan.ways {
            let current = library(for: way)
            if way == now.way, current.activeSubscriptionID == library.value.activeSubscriptionID, current.selectedNodes == library.value.selectedNodes {
                made.append(now)
            // One nothing can be made of is as usual there.
            } else if way.map(isUsable) ?? true, let other = try? make(current, way: way) {
                made.append(.init(way: way, config: other.config.serialized(), xray: other.xray?.serialized()))
            }
        }
        try? NetworkWays.store(made, for: plan, in: paths)
        // One that says something else may be the tunnel's, of a network the app has not heard of yet.
        if AppGroup.defaults.data(forKey: SharedKey.networkTurn) == nil {
            AppGroup.defaults.set(NetworkWord(Prefs.networkTurn).encoded(), forKey: SharedKey.networkTurn)
        }
    }

    private func isUsable(_ way: NetworkPlan.Way) -> Bool { if case let .server(key) = way { return has(key) }; return true }

    /// With the server that way goes by as the one in use: its own, or the usual one.
    private func library(for way: NetworkPlan.Way?) -> Library {
        var current = library.value
        if case let .server(key)? = way {
            current.select(node: key.server, in: key.subscription)
        } else if case .server? = self.way, let usual = Prefs.networkTurn.usual, has(usual) {
            current.select(node: usual.server, in: usual.subscription)
        }
        return current
    }
}
