import Foundation

/// 5.0 beta 8 (the owner, 29.12): «Проверка правила» — a site is typed, and the page says which rule takes it and where it
/// goes. It is read off the very configuration the tunnel runs, rule after rule, as the core does: the two cannot disagree.
public struct SiteCheck: Equatable, Sendable {
    public enum Way: Equatable, Sendable {
        /// Through the connection's own server.
        case vpn
        /// Through a server of the rules.
        case server(RuleGroup.ServerKey)
        case direct
        case blocked
    }

    public enum Reason: Equatable, Sendable {
        /// One of the owner's rules: this entry of it.
        case rule(RoutingRule)
        case ads, encryptedDNS, localNetwork, russia
        /// The address of a subscription: always through the VPN, whatever the rules say.
        case subscription
        /// An IPv6 address: nothing goes by those inside the tunnel.
        case ipv6
        /// No rule takes it.
        case none
    }

    public var way: Way
    public var reason: Reason

    public init(way: Way, reason: Reason) {
        self.way = way
        self.reason = reason
    }

    /// `site`: a domain or an address (`RuleInput.normalize`); `addresses`: what a domain leads to, when that is known (the
    /// core compares both). `rules`: those `config` was made with. `listed`: whether a built-in list has the site or one of
    /// the addresses; the lists are files of the core.
    public init(_ site: String, addresses: [String] = [], in config: JSONValue, rules: [RoutingRule],
                listed: (_ list: String, _ domain: String?, _ addresses: [String]) -> Bool) {
        let connection = Connection(site, addresses)
        // What stands before «sniff» is the app's own: the subscriptions' addresses, and the refusal of IPv6.
        var own = true
        for rule in config.at("route", "rules")?.arrayValue ?? [] {
            let action = rule["action"]?.stringValue ?? "route"
            guard action == "route" || action == "reject" else {
                if action == "sniff" { own = false }
                continue
            }
            guard connection.matches(rule, listed) else { continue }
            way = Self.way(rule)
            reason = own ? (way == .blocked ? .ipv6 : .subscription) : connection.reason(rule, rules)
            return
        }
        way = config.at("route", "final")?.stringValue == "direct" ? .direct : .vpn
        reason = .none
    }

    /// Whether an entry of a rule stands for the site, whatever the rule is set to.
    public static func takes(_ entry: String, _ site: String, addresses: [String] = []) -> Bool {
        let connection = Connection(site, addresses)
        return RuleInput.isAddress(entry) ? connection.isIn(RuleInput.cidr(entry)) : connection.isUnder(RuleInput.ascii(entry))
    }

    /// Whether the check understands a field of a rule: a condition it did not know would never hold (`SiteCheckTests`).
    static func knows(_ key: String, _ value: JSONValue) -> Bool {
        Connection.places.contains(key) || Connection.actions.contains(key) || Connection.holds(key, value) != nil
    }

    private static func way(_ rule: JSONValue) -> Way {
        guard let tag = rule["outbound"]?.stringValue else { return .blocked }
        if tag == "direct" { return .direct }
        return RuleServers.key(ofTag: tag).map(Way.server) ?? .vpn
    }
}

/// A browser opening the site.
private struct Connection {
    let domain: String?
    let texts: [String]
    let addresses: [[UInt8]]

    init(_ site: String, _ known: [String]) {
        if RuleInput.isAddress(site) {
            domain = nil
            texts = [String(site.prefix { $0 != "/" })]
        } else {
            domain = RuleInput.ascii(site.lowercased())
            texts = known
        }
        addresses = texts.compactMap(IPAddress.bytes)
    }

    /// Conditions the configuration's rules are made of (`ConfigBuilder.build`): of the kinds of places any will do, all the
    /// rest must hold. Nil: a condition that is not known here.
    static func holds(_ key: String, _ value: JSONValue) -> Bool? {
        switch key {
        case "network": return value.stringList.contains("tcp")
        case "protocol": return value.stringList.contains("tls")
        case "port": return (value.arrayValue ?? [value]).contains { $0.intValue == 443 }
        case "port_range":
            return value.stringList.contains { range in
                let ends = range.split(separator: ":", omittingEmptySubsequences: false).map { Int($0) }
                return ends.count == 2 && ends[0] ?? 0 <= 443 && 443 <= ends[1] ?? 65535
            }
        // The app's own tests come by another door.
        case "inbound": return value.stringList.contains("tun-in")
        default: return nil
        }
    }

    static let places: Set<String> = ["domain", "domain_suffix", "ip_cidr", "ip_is_private", "rule_set"]
    static let actions: Set<String> = ["action", "outbound", "no_drop", "udp_timeout", "invert", "type", "mode", "rules"]

    func matches(_ rule: JSONValue, _ listed: (String, String?, [String]) -> Bool) -> Bool {
        guard let fields = rule.objectValue else { return false }
        let held: Bool
        if fields["type"]?.stringValue == "logical" {
            let parts = fields["rules"]?.arrayValue ?? []
            held = fields["mode"]?.stringValue == "or" ? parts.contains { matches($0, listed) } : parts.allSatisfy { matches($0, listed) }
        } else {
            let place = fields.filter { Self.places.contains($0.key) }
            held = fields.allSatisfy { key, value in Self.places.contains(key) || Self.actions.contains(key) || Self.holds(key, value) == true }
                && (place.isEmpty || place.contains { stands(in: $0.key, $0.value, listed) })
        }
        return held != (fields["invert"]?.boolValue ?? false)
    }

    private func stands(in place: String, _ value: JSONValue, _ listed: (String, String?, [String]) -> Bool) -> Bool {
        switch place {
        case "domain": return domain.map(value.stringList.contains) ?? false
        case "domain_suffix": return value.stringList.contains(where: isUnder)
        case "ip_cidr": return value.stringList.contains(where: isIn)
        case "ip_is_private": return value.boolValue == true && addresses.contains(where: IPAddress.isPrivate)
        case "rule_set": return value.stringList.contains { listed($0, domain, texts) }
        default: return false
        }
    }

    func isUnder(_ suffix: String) -> Bool { domain.map { $0 == suffix || $0.hasSuffix("." + suffix) } ?? false }

    func isIn(_ network: String) -> Bool { addresses.contains { IPAddress.network(network, has: $0) } }

    func reason(_ rule: JSONValue, _ rules: [RoutingRule]) -> SiteCheck.Reason {
        if let lists = rule["rule_set"]?.stringList {
            if lists.contains(ConfigBuilder.RuleSet.encryptedDNS) { return .encryptedDNS }
            return lists == ConfigBuilder.RuleSet.russia ? .russia : .ads
        }
        if rule["ip_is_private"] != nil { return .localNetwork }
        if rule["port"] != nil { return .encryptedDNS }
        // The most precise entry, and of equal ones the first: that is the one the core goes by (`RuleInput.ordered`).
        var best: (rule: RoutingRule, rank: Int)?
        for entry in rules {
            let rank: Int
            if entry.isAddress {
                guard rule["ip_cidr"]?.stringList.contains(RuleInput.cidr(entry.value)) == true, isIn(RuleInput.cidr(entry.value)) else { continue }
                rank = RuleInput.prefixLength(entry.value)
            } else {
                let suffix = RuleInput.ascii(entry.value)
                guard rule["domain_suffix"]?.stringList.contains(suffix) == true, isUnder(suffix) else { continue }
                rank = suffix.split(separator: ".").count
            }
            if best.map({ rank > $0.rank }) ?? true { best = (entry, rank) }
        }
        return best.map { .rule($0.rule) } ?? .none
    }
}

/// Addresses as the core compares them.
enum IPAddress {
    /// 4 bytes or 16; nil: no address.
    static func bytes(_ text: String) -> [UInt8]? {
        if RuleInput.isIPv4(text) { return text.split(separator: ".").compactMap { UInt8($0) } }
        guard RuleInput.isIPv6(text) else { return nil }
        // An IPv4 tail is two groups.
        var text = text
        if let colon = text.lastIndex(of: ":"), text[colon...].contains("."), let tail = bytes(String(text[text.index(after: colon)...])) {
            text = String(text[...colon]) + String(Int(tail[0]) << 8 | Int(tail[1]), radix: 16) + ":" + String(Int(tail[2]) << 8 | Int(tail[3]), radix: 16)
        }
        let halves = text.components(separatedBy: "::").map { $0.split(separator: ":").compactMap { UInt16($0, radix: 16) } }
        let groups = halves.count == 2 ? halves[0] + Array(repeating: 0, count: max(0, 8 - halves[0].count - halves[1].count)) + halves[1] : halves[0]
        guard groups.count == 8 else { return nil }
        return groups.flatMap { [UInt8($0 >> 8), UInt8($0 & 0xFF)] }
    }

    static func network(_ network: String, has address: [UInt8]) -> Bool {
        let parts = network.split(separator: "/")
        guard let base = parts.first.flatMap({ bytes(String($0)) }), base.count == address.count else { return false }
        var bits = parts.count == 2 ? Int(parts[1]) ?? base.count * 8 : base.count * 8
        for (one, other) in zip(base, address) {
            guard bits > 0 else { break }
            let mask = bits >= 8 ? UInt8.max : UInt8.max << (8 - bits)
            if one & mask != other & mask { return false }
            bits -= 8
        }
        return true
    }

    /// `ip_is_private`: every address that is not a public one.
    static func isPrivate(_ address: [UInt8]) -> Bool {
        ["10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16", "127.0.0.0/8", "169.254.0.0/16", "224.0.0.0/4", "0.0.0.0/32",
         "fc00::/7", "::1/128", "fe80::/10", "ff00::/8", "::/128"].contains { network($0, has: address) }
    }
}
