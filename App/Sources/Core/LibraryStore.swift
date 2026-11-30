import Foundation
import TunnelCore

/// The user's subscriptions and servers. One file in the shared container,
/// written off the main thread; views observe `library`.
final class LibraryStore {
    let library: Observable<Library>
    let paths: SharedPaths?
    private let queue = DispatchQueue(label: "personaltunnel.library", qos: .utility)
    private var labelCache: [Int64: (stamp: Int, labels: [String: ServerLabels.Label])] = [:]

    init(paths: SharedPaths?) {
        self.paths = paths
        var loaded = Library()
        if let paths {
            try? paths.prepare()
            if let data = try? Data(contentsOf: paths.library), let value = try? JSONDecoder().decode(Library.self, from: data) {
                loaded = value
            } else if !Prefs.migratedFrom1x, let snapshot = LegacyDatabase.read(paths: paths) {
                loaded = LibraryStore.migrate(snapshot)
            }
        }
        Prefs.migratedFrom1x = true
        library = Observable(loaded)
        if paths != nil, !loaded.subscriptions.isEmpty { save() }
    }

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
        var copy = library.value
        change(&copy)
        guard copy != library.value else { return }
        library.value = copy
        save()
    }

    private func save() {
        guard let paths else { return }
        let snapshot = library.value
        queue.async {
            guard let data = try? JSONEncoder().encode(snapshot) else { return }
            try? data.write(to: paths.library, options: .atomic)
            // 3.3 (PT-15): only the app reads the library, and only while unlocked;
            // the tunnel's own file (tunnel.json) stays readable after the first unlock (On Demand).
            try? FileManager.default.setAttributes([.protectionKey: FileProtectionType.completeUnlessOpen], ofItemAtPath: paths.library.path)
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
            try? files.setAttributes([.protectionKey: FileProtectionType.completeUnlessOpen], ofItemAtPath: paths.library.path)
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

    /// List labels and flags of a subscription, cached until its servers change.
    func labels(for subscription: Subscription) -> [String: ServerLabels.Label] {
        var hasher = Hasher()
        for node in subscription.nodes { hasher.combine(node.id); hasher.combine(node.name) }
        let stamp = hasher.finalize()
        if let cached = labelCache[subscription.id], cached.stamp == stamp { return cached.labels }
        let labels = ServerLabels.make(for: subscription.nodes)
        labelCache[subscription.id] = (stamp, labels)
        return labels
    }

    func label(of node: ServerNode, in subscription: Subscription) -> ServerLabels.Label {
        labels(for: subscription)[node.id] ?? ServerLabels.Label(text: node.name, countryCode: nil)
    }

    /// Writes the configuration the tunnel should run. Returns its text.
    @discardableResult
    func writeActiveConfig() throws -> String {
        let current = library.value
        guard let subscription = current.activeSubscription else {
            throw ImportError(L("Сначала добавьте сервер или подписку."))
        }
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
        let selected = current.selectedNodeID(in: subscription)
        // 3.7 beta 6: the rules for this connection (all, this subscription, this server;
        // with automatic selection a server's rule holds when the server is in it).
        options.rules = RuleGroup.flatten(Prefs.ruleGroups, subscription: subscription.id,
                                          selected: options.autoSelect ? nil : selected, servers: subscription.nodes.map(\.id))
        // 3.1.6: only what the tunnel runs (the chosen server, or all with automatic selection).
        let running = ConfigBuilder.tunnelSubscription(subscription, selected: selected, options: options)
        // 3.2.7: the app's tests leave by a loopback way out of their own while the
        // kill switch is on; the extension drops it when iOS holds the switch off.
        let made = try ConfigBuilder.tunnel(subscription: running, selected: selected, options: options, probeExit: Prefs.probeExit)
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
        }
        return text
    }
}
