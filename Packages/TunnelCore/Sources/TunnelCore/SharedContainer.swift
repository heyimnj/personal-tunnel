import Foundation

/// The App Group shared by the app and the packet tunnel.
public enum AppGroup {
    /// The group the build was made for (`AppGroupIdentifier` in Info.plist).
    /// Beta: when the signature does not grant that group (a signing tool gave the
    /// app one of its own), the first group of the signing profile the app can open.
    public static let identifier: String = resolve()

    static var declared: String {
        let value = Bundle.main.object(forInfoDictionaryKey: "AppGroupIdentifier") as? String
        return (value?.isEmpty == false ? value : nil) ?? "group.com.personaltunnelapp"
    }

    /// PT Lab (`AppGroupStrict` in Info.plist): the declared group only, never one
    /// borrowed from the signing profile — a signing tool may give it the app's own
    /// group, and the Lab must not touch the app's data.
    static var strict: Bool { Bundle.main.object(forInfoDictionaryKey: "AppGroupStrict") as? Bool ?? false }

    static func resolve() -> String { resolve(declared: declared, strict: strict) }

    static func resolve(declared: String, strict: Bool) -> String {
        if strict { return declared }
        #if canImport(Darwin)
        let files = FileManager.default
        if files.containerURL(forSecurityApplicationGroupIdentifier: declared) != nil { return declared }
        if let granted = provisionedGroups().first(where: { files.containerURL(forSecurityApplicationGroupIdentifier: $0) != nil }) {
            return granted
        }
        #endif
        return declared
    }

    /// App groups in the signing profile (`embedded.mobileprovision`) of this
    /// bundle, or of the app around an extension.
    static func provisionedGroups() -> [String] {
        let here = Bundle.main.bundleURL
        let candidates = [here, here.deletingLastPathComponent().deletingLastPathComponent()]
        for bundle in candidates {
            let url = bundle.appendingPathComponent("embedded.mobileprovision")
            guard let data = try? Data(contentsOf: url) else { continue }
            let groups = groups(inProfile: data)
            if !groups.isEmpty { return groups }
        }
        return []
    }

    /// The plist inside a provisioning profile's signature: its entitlements' groups.
    static func groups(inProfile data: Data) -> [String] {
        guard let start = data.range(of: Data("<?xml".utf8)),
              let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound ..< data.endIndex) else { return [] }
        let plist = data.subdata(in: start.lowerBound ..< end.upperBound)
        guard let object = try? PropertyListSerialization.propertyList(from: plist, format: nil) as? [String: Any],
              let entitlements = object["Entitlements"] as? [String: Any] else { return [] }
        return entitlements["com.apple.security.application-groups"] as? [String] ?? []
    }

    public static var defaults: UserDefaults { UserDefaults(suiteName: identifier) ?? .standard }

    #if canImport(Darwin)
    /// `nil` when the signature does not grant the group: the tunnel cannot work then.
    public static var containerURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: identifier)
    }
    #endif
}

/// Where things live inside the shared container. The core's own paths are the
/// ones 1.x used, so its working files stay where they were.
public struct SharedPaths: Sendable {
    public let container: URL

    public init(container: URL) {
        self.container = container
    }

    /// Libbox base path: the command socket is created here.
    public var base: URL { container }
    public var temp: URL { container.appendingPathComponent("Library/Caches", isDirectory: true) }
    public var working: URL { temp.appendingPathComponent("Working", isDirectory: true) }

    /// Everything 2.0 stores itself.
    public var data: URL { container.appendingPathComponent("PersonalTunnel", isDirectory: true) }
    public var library: URL { data.appendingPathComponent("library.json") }
    /// The configuration the tunnel runs; read when the system starts it on its own.
    public var activeConfig: URL { data.appendingPathComponent("tunnel.json") }
    /// The Xray-core configuration the tunnel runs beside sing-box; absent when
    /// the subscription has no server only Xray can run.
    public var activeXrayConfig: URL { data.appendingPathComponent("tunnel-xray.json") }
    /// Xray-core's warnings from the running tunnel.
    public var xrayLog: URL { working.appendingPathComponent("xray.log") }
    /// Where the core keeps what it wrote before it fell (one folder per crash).
    public var crashReports: URL { working.appendingPathComponent("crash_reports", isDirectory: true) }
    public var coreCrashLog: URL { working.appendingPathComponent("CrashReport-packet-tunnel.log") }
    public var networkActivity: URL { data.appendingPathComponent("network-activity.json") }

    /// 1.x storage, read once by the migration and left untouched.
    public var legacyDatabase: URL { container.appendingPathComponent("settings.db") }
    public var legacyConfigs: URL { container.appendingPathComponent("configs", isDirectory: true) }

    public func prepare() throws {
        for directory in [data, temp, working] {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
    }
}

/// Keys of the group defaults both processes read.
public enum SharedKey {
    /// Why the tunnel failed to start last time; cleared on a successful start.
    public static let lastTunnelError = "pt.tunnel.lastError"
    /// Time the tunnel last started, seconds since 1970.
    public static let tunnelStartedAt = "pt.tunnel.startedAt"
    /// 3.3 beta 4: the build of the extension that set `tunnelStartedAt`.
    public static let tunnelStartedBuild = "pt.tunnel.startedBuild"
    /// The extension's last memory sample (`MemorySample`, JSON).
    public static let tunnelMemory = "pt.tunnel.memory"
    /// 3.3 (PT-16): end of «Подробный журнал для диагностики», seconds since 1970.
    public static let diagnosticLogUntil = "pt.log.diagnosticUntil"
    /// 3.5.4: the app stopped the tunnel itself (seconds since 1970); it has set
    /// On Demand as it should be, so the extension's stop does not touch it.
    public static let stopRequestedByApp = "pt.tunnel.stopByApp"
    /// 3.5.23: the session's traffic over time (`TrafficTimeline`, 24 bytes a point),
    /// stored with the memory sample.
    public static let trafficTimeline = "pt.tunnel.traffic"
    /// 3.6.8: the last session's totals (`SessionSummary`, 32 bytes), written when
    /// the tunnel stops; analytics shows it while the VPN is off.
    public static let lastSession = "pt.tunnel.lastSession"
    /// 3.6.21: what the session's earlier core instances counted (`TrafficCarry`,
    /// 32 bytes), written by the extension before each reload of the core.
    public static let trafficCarry = "pt.tunnel.trafficCarry"
    /// 5.0 beta 5: the rules' servers the core refused at this start (their tags, a line each); absent when it took them all.
    public static let refusedServers = "pt.tunnel.refusedServers"
    /// 5.0 beta 8: the servers «Автовыбор» has gone over to in the tunnel (`AutoMoves`), until the app has taken note of it.
    public static let autoMoves = "pt.tunnel.autoMoves"
    /// 5.0 beta 8: which line of «Сервер для каждой сети» is in force (`NetworkWord`).
    public static let networkTurn = "pt.tunnel.networkTurn"
    /// 5.0 beta 8: whether the extension can read the names of Wi-Fi networks; absent: it has not tried yet.
    public static let networkNames = "pt.tunnel.networkNames"
    /// 5.0: the core did not start again and the VPN carries nothing; gone as soon as one runs.
    public static let coreDown = "pt.tunnel.coreDown"
    /// 5.0: the app's interface is in Russian: the extension's notifications are in the same language.
    public static let russian = "pt.tunnel.russian"
}

/// What the extension tells the app at once, if it runs (Darwin notifications: a name and nothing else).
public enum TunnelNotice {
    /// `SharedKey.autoMoves` has another move.
    public static var autoMoved: String { AppGroup.identifier + ".autoMoved" }
    /// `SharedKey.networkTurn` has another network.
    public static var networkMoved: String { AppGroup.identifier + ".networkMoved" }
    /// 5.0: `SharedKey.coreDown` is set.
    public static var coreDown: String { AppGroup.identifier + ".coreDown" }
}

/// Start options and messages the app sends to the packet tunnel.
public enum TunnelIPC {
    /// `startVPNTunnel(options:)` key carrying the configuration text.
    public static let configOption = "config"
    /// App message: read the stored configuration again and reload the service.
    public static let reloadMessage = "reload"
    /// 3.3 beta 3: the extension's answer to a reload that took effect. Anything
    /// else — no answer, an error — means it did not (the app then restarts the
    /// tunnel). An empty answer used to count as success, so a reload that never
    /// reached the extension left the tunnel on the previous server.
    public static let reloadDone = "ok"
}
