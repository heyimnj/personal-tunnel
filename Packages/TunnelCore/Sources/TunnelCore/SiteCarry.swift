import Foundation

/// The site a host counts under in «Куда уходит трафик».
public enum SiteName {
    private static let secondLevel: Set<Substring> = ["co", "com", "net", "org", "gov", "edu", "ac", "msk", "spb"]

    /// «rr5---sn….googlevideo.com» → googlevideo.com, «news.bbc.co.uk» → bbc.co.uk; an
    /// address stays whole, except Apple's own network. 4.0.5: the core folds its hosts
    /// the same way (`foldSiteLx`, core/patches/0009), and both tests go through the
    /// same names: a site must come out the same whoever counted it.
    public static func fold(_ host: String) -> String {
        var host = host.lowercased()
        if host.hasSuffix(".") { host.removeLast() }
        let numeric = host.utf8.allSatisfy { (0x30 ... 0x39).contains($0) || $0 == 0x2E }
        // 3.8.1 (the owner: a bare 17.253.39.134): all of 17.0.0.0/8 is Apple's (push and iCloud often go by address).
        if numeric, host.hasPrefix("17.") { return "apple.com" }
        if numeric || host.contains(":") { return host }
        let labels = host.split(separator: ".")
        guard labels.count > 2 else { return host }
        let keep = secondLevel.contains(labels[labels.count - 2]) ? 3 : 2
        return labels.suffix(keep).joined(separator: ".")
    }
}

/// The routes traffic is counted by: a server's tag, or one of these.
public enum RouteKey {
    public static let direct = "\u{1}direct"
    /// 3.5.20: the app's own server tests through the tunnel's way out (kill switch).
    public static let probes = "\u{1}probes"
    /// The tunnel's DNS.
    public static let dns = "\u{1}dns"

    /// The route of a connection as the core describes it; empty when it had no way out yet.
    public static func of(inbound: String, outboundType: String, outbound: String) -> String {
        if outboundType == "dns" { return dns }
        if inbound == ProbeExit.inboundTag { return probes }
        return outboundType == "direct" ? direct : outbound
    }

    /// The tunnel's DNS and the app's tests are not the device's connections: no sites.
    public static func hasSites(_ route: String) -> Bool { route != dns && route != probes }
}

/// Where bytes went (a site, "" when the core had no name left for it) and which way.
public struct SiteRoute: Hashable, Sendable {
    public var site: String
    public var route: String

    public init(site: String, route: String) {
        self.site = site
        self.route = route
    }
}

/// 4.0.5: what the session's earlier core instances carried, by route and site. A
/// reload of the core (a change of server or network) forgets its connections, and the
/// app put them together again only from its own memory: what went by while it was in
/// the background, or before it was opened, was left to «Без разбивки». The extension
/// takes the breakdown from the core it is about to replace and keeps it here
/// (`SharedKey.siteCarry`) beside the session's totals (`TrafficCarry`).
public struct SiteCarry: Equatable, Sendable {
    /// The session and the number of instances carried, the same as in `TrafficCarry`:
    /// the app uses the breakdown only when both are those of the totals.
    public private(set) var started: Int64
    public private(set) var generation: Int64
    public private(set) var routes: [String: Int64]
    public private(set) var sites: [SiteRoute: Int64]

    /// As many named sites as the core itself keeps.
    static let limit = 300

    public init(started: Int64, generation: Int64 = 0, routes: [String: Int64] = [:], sites: [SiteRoute: Int64] = [:]) {
        self.started = started
        self.generation = generation
        self.routes = routes
        self.sites = sites
    }

    /// One entry of the core's breakdown (`TrafficRoutes` in core/patches/0009).
    private struct CoreEntry: Decodable {
        var inbound: String?
        var type: String?
        var outbound: String?
        var site: String?
        var up: Int64?
        var down: Int64?
    }

    /// The closing instance's breakdown added; it now belongs to `carry`. Text the core
    /// did not give leaves the breakdown as it was.
    public func adding(core text: String, carry: TrafficCarry) -> SiteCarry {
        var next = started == carry.started ? self : SiteCarry(started: carry.started)
        next.generation = carry.generation
        guard let entries = try? JSONDecoder().decode([CoreEntry].self, from: Data(text.utf8)) else { return next }
        for entry in entries {
            let route = RouteKey.of(inbound: entry.inbound ?? "", outboundType: entry.type ?? "", outbound: entry.outbound ?? "")
            let bytes = max(entry.up ?? 0, 0) + max(entry.down ?? 0, 0)
            guard !route.isEmpty, bytes > 0 else { continue }
            next.routes[route, default: 0] += bytes
            if RouteKey.hasSites(route) { next.sites[SiteRoute(site: entry.site ?? "", route: route), default: 0] += bytes }
        }
        next.trim()
        return next
    }

    /// The smallest sites past the limit are left to their routes.
    private mutating func trim() {
        let named = sites.filter { !$0.key.site.isEmpty }
        guard named.count > SiteCarry.limit else { return }
        let ranked = named.sorted { ($0.value, $1.key.site, $1.key.route) > ($1.value, $0.key.site, $0.key.route) }
        for (key, bytes) in ranked.dropFirst(SiteCarry.limit) {
            sites[key] = nil
            sites[SiteRoute(site: "", route: key.route), default: 0] += bytes
        }
    }

    /// Routes in their own list, sites pointing into it: a server's tag is long.
    private struct Stored: Codable {
        var started: Int64
        var generation: Int64
        var routes: [String]
        var bytes: [Int64]
        var sites: [String]
        var siteRoutes: [Int]
        var siteBytes: [Int64]
    }

    public var encoded: Data? {
        let names = Set(routes.keys).union(sites.keys.map(\.route)).sorted()
        let index = Dictionary(uniqueKeysWithValues: names.enumerated().map { ($0.element, $0.offset) })
        let entries = sites.sorted { ($0.key.route, $0.key.site) < ($1.key.route, $1.key.site) }
        return try? JSONEncoder().encode(Stored(
            started: started, generation: generation, routes: names, bytes: names.map { routes[$0] ?? 0 },
            sites: entries.map(\.key.site), siteRoutes: entries.map { index[$0.key.route] ?? 0 }, siteBytes: entries.map(\.value)
        ))
    }

    public init?(encoded data: Data) {
        guard let stored = try? JSONDecoder().decode(Stored.self, from: data),
              stored.routes.count == stored.bytes.count, stored.sites.count == stored.siteRoutes.count,
              stored.sites.count == stored.siteBytes.count, stored.siteRoutes.allSatisfy(stored.routes.indices.contains) else { return nil }
        self.init(started: stored.started, generation: stored.generation)
        for (route, bytes) in zip(stored.routes, stored.bytes) where bytes > 0 { routes[route, default: 0] += bytes }
        for (index, site) in stored.sites.enumerated() {
            sites[SiteRoute(site: site, route: stored.routes[stored.siteRoutes[index]]), default: 0] += stored.siteBytes[index]
        }
    }
}
