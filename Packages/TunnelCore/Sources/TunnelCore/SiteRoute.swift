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

    /// What was counted since «Сбросить статистику»: `counted` (from the tunnel's start)
    /// without `base` (the same at the reset), an address under the name seen for it
    /// since. The core keeps a limited number of names: a site it has left to its route
    /// meanwhile still has its part of the base, which comes off that route's nameless.
    public static func shown(_ counted: [SiteRoute: Int64], since base: [SiteRoute: Int64], names: [String: String]) -> [SiteRoute: Int64] {
        var left = named(counted, names)
        var owed: [String: Int64] = [:]
        for (key, before) in named(base, names) {
            let since = left[key, default: 0] - before
            left[key] = since > 0 ? since : nil
            if since < 0, !key.site.isEmpty { owed[key.route, default: 0] -= since }
        }
        for (route, bytes) in owed {
            let nameless = SiteRoute(site: "", route: route)
            guard let value = left[nameless] else { continue }
            left[nameless] = value > bytes ? value - bytes : nil
        }
        return left.filter { $0.value > 0 }
    }

    private static func named(_ counted: [SiteRoute: Int64], _ names: [String: String]) -> [SiteRoute: Int64] {
        guard !names.isEmpty else { return counted }
        return Dictionary(counted.map { (SiteRoute(site: names[$0.key.site] ?? $0.key.site, route: $0.key.route), $0.value) }, uniquingKeysWith: +)
    }
}
