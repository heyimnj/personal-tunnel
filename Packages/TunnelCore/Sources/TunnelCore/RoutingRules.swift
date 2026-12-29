import Foundation

/// 3.7 beta 3 (the owner): «Правила» — the owner's own domains and addresses, each
/// through the VPN or straight past it. They stand before the built-in bypasses (the
/// Russian lists, the local network) and after the ad blocking.
public struct RoutingRule: Codable, Equatable, Hashable, Sendable {
    public enum Target: String, Codable, Sendable {
        /// Through the VPN, whatever the built-in lists say.
        case proxy
        /// Past the VPN, with the real address.
        case direct
        /// 5.0 beta 8 (the owner, 29.12): nowhere — the site does not open at all while the VPN is on.
        case block
    }

    /// A domain (lower case, as typed: Cyrillic stays Cyrillic), an address or a
    /// network (`10.0.0.0/8`). A domain covers its subdomains: `ozon.ru` is also
    /// `www.ozon.ru`.
    public var value: String
    public var target: Target
    /// 4.1 (the owner): through the VPN, but by this server, not the connection's own.
    public var via: RuleGroup.ServerKey?

    public init(_ value: String, _ target: Target, via: RuleGroup.ServerKey? = nil) {
        self.value = value
        self.target = target
        self.via = via
    }

    public var isAddress: Bool { RuleInput.isAddress(value) }
}

/// What the owner types into «Правила», made into entries.
public enum RuleInput {
    public enum Failure: Error, Equatable {
        case empty
        case invalid(String)

        public var title: String {
            switch self {
            case .empty: return CoreText.t("Введите домен или IP-адрес.")
            case let .invalid(text): return CoreText.f("«%@» — не домен и не IP-адрес.", text)
            }
        }
    }

    /// Several entries at once: separated by spaces, commas, semicolons or lines.
    /// Every one must be valid, or none is taken.
    public static func parse(_ text: String) -> Result<[String], Failure> {
        let parts = text.split { $0.isWhitespace || $0 == "," || $0 == ";" }.map(String.init)
        guard !parts.isEmpty else { return .failure(.empty) }
        var entries: [String] = []
        for part in parts {
            guard let entry = normalize(part) else { return .failure(.invalid(part)) }
            if !entries.contains(entry) { entries.append(entry) }
        }
        return .success(entries)
    }

    /// One entry: a link or `*.domain` is cut to its host; nil when it is neither a
    /// domain nor an address.
    public static func normalize(_ raw: String) -> String? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let scheme = text.range(of: "://") { text = String(text[scheme.upperBound...]) }
        // A network keeps its «/prefix»; a link loses its path.
        if let slash = text.firstIndex(of: "/") {
            let host = String(text[..<slash]), rest = text[text.index(after: slash)...]
            // «10.0.0.0/33» is a wrong network, not an address with a path.
            let network = (isIPv4(host) || isIPv6(host)) && !rest.isEmpty && rest.allSatisfy(\.isNumber)
            if !network { text = host }
        }
        if let cut = text.firstIndex(where: { $0 == "?" || $0 == "#" }) { text = String(text[..<cut]) }
        if let at = text.lastIndex(of: "@") { text = String(text[text.index(after: at)...]) }
        if text.hasPrefix("["), let close = text.firstIndex(of: "]") {
            // [IPv6] or [IPv6]:port
            text = String(text[text.index(after: text.startIndex)..<close])
        } else if text.filter({ $0 == ":" }).count == 1, let colon = text.firstIndex(of: ":"), Int(text[text.index(after: colon)...]) != nil {
            text = String(text[..<colon])
        }
        while text.hasPrefix("*.") { text.removeFirst(2) }
        while text.hasPrefix(".") { text.removeFirst() }
        while text.hasSuffix(".") { text.removeLast() }
        if isAddress(text) { return text }
        return isDomain(text) ? text : nil
    }

    // MARK: Addresses

    public static func isAddress(_ text: String) -> Bool {
        let parts = text.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count <= 2 else { return false }
        let host = String(parts[0])
        let maximum: Int
        if isIPv4(host) { maximum = 32 } else if isIPv6(host) { maximum = 128 } else { return false }
        if parts.count == 2 {
            guard let prefix = Int(parts[1]), (0...maximum).contains(prefix), parts[1].allSatisfy(\.isASCII) else { return false }
        }
        return true
    }

    /// The entry as the core's `ip_cidr` wants it: with its prefix.
    public static func cidr(_ address: String) -> String {
        if address.contains("/") { return address }
        return address + (address.contains(":") ? "/128" : "/32")
    }

    static func prefixLength(_ address: String) -> Int {
        if let slash = address.firstIndex(of: "/"), let prefix = Int(address[address.index(after: slash)...]) { return prefix }
        return address.contains(":") ? 128 : 32
    }

    static func isIPv4(_ text: String) -> Bool {
        let octets = text.split(separator: ".", omittingEmptySubsequences: false)
        return octets.count == 4 && octets.allSatisfy { octet in
            !octet.isEmpty && octet.count <= 3 && octet.allSatisfy { $0.isASCII && $0.isNumber } && (Int(octet) ?? 256) <= 255
        }
    }

    static func isIPv6(_ text: String) -> Bool {
        guard text.contains(":"), text.allSatisfy({ $0.isASCII && ($0.isHexDigit || $0 == ":" || $0 == ".") }) else { return false }
        let halves = text.components(separatedBy: "::")
        guard halves.count <= 2 else { return false }
        var groups = 0
        for half in halves where !half.isEmpty {
            let parts = half.split(separator: ":", omittingEmptySubsequences: false)
            for (index, part) in parts.enumerated() {
                if part.contains(".") {
                    // An IPv4 tail: the last part only, two groups' worth.
                    guard index == parts.count - 1, half == halves.last, isIPv4(String(part)) else { return false }
                    groups += 2
                } else {
                    guard (1...4).contains(part.count), !part.contains(".") else { return false }
                    groups += 1
                }
            }
        }
        return halves.count == 2 ? groups <= 7 : groups == 8
    }

    // MARK: Domains

    static func isDomain(_ text: String) -> Bool {
        let labels = text.split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count >= 2, text.count <= 253 else { return false }
        for label in labels {
            guard !label.isEmpty, label.count <= 63, !label.hasPrefix("-"), !label.hasSuffix("-"),
                  label.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }) else { return false }
        }
        // A top-level domain is never all digits (that would be a mistyped address).
        return !(labels.last ?? "").allSatisfy(\.isNumber)
    }

    /// The domain as the core matches it: Cyrillic labels in Punycode
    /// (`пример.рф` → `xn--e1afmkfd.xn--p1ai`).
    public static func ascii(_ domain: String) -> String {
        domain.split(separator: ".").map { label in
            label.allSatisfy(\.isASCII) ? String(label) : "xn--" + (punycode(String(label)) ?? String(label))
        }.joined(separator: ".")
    }

    /// RFC 3492, encoding only.
    static func punycode(_ input: String) -> String? {
        let base = 36, tMin = 1, tMax = 26, skew = 38, damp = 700
        let points = input.unicodeScalars.map { Int($0.value) }
        func digit(_ value: Int) -> Character {
            Character(UnicodeScalar(UInt8(value < 26 ? 97 + value : 22 + value)))
        }
        func adapt(_ delta: Int, _ points: Int, _ first: Bool) -> Int {
            var delta = first ? delta / damp : delta / 2
            delta += delta / points
            var k = 0
            while delta > ((base - tMin) * tMax) / 2 {
                delta /= base - tMin
                k += base
            }
            return k + (base - tMin + 1) * delta / (delta + skew)
        }
        var output = String(points.filter { $0 < 0x80 }.compactMap { UnicodeScalar($0).map(Character.init) })
        let basic = output.count
        var handled = basic
        if basic > 0 { output.append("-") }
        var n = 0x80, delta = 0, bias = 72
        while handled < points.count {
            guard let next = points.filter({ $0 >= n }).min() else { return nil }
            delta += (next - n) * (handled + 1)
            n = next
            for point in points {
                if point < n { delta += 1 }
                if point == n {
                    var q = delta
                    var k = base
                    while true {
                        let t = k <= bias ? tMin : (k >= bias + tMax ? tMax : k - bias)
                        if q < t { break }
                        output.append(digit(t + (q - t) % (base - t)))
                        q = (q - t) / (base - t)
                        k += base
                    }
                    output.append(digit(q))
                    bias = adapt(delta, handled + 1, handled == basic)
                    delta = 0
                    handled += 1
                }
            }
            delta += 1
            n += 1
        }
        return output
    }

    // MARK: Into the configuration

    /// The rules in the order the core must see them: the most precise first
    /// (`music.yandex.ru` before `yandex.ru`, `/32` before `/8`), neighbours that go the
    /// same way in one rule. Each: the way and the domains or networks.
    public static func ordered(_ rules: [RoutingRule]) -> [(target: RoutingRule.Target, via: RuleGroup.ServerKey?, domains: [String], networks: [String])] {
        var seen = Set<String>()
        let unique = rules.filter { seen.insert($0.value).inserted }
        let domains = unique.filter { !$0.isAddress }
            .map { (rank: $0.value.split(separator: ".").count, target: $0.target, via: $0.via, value: ascii($0.value)) }
        let networks = unique.filter(\.isAddress)
            .map { (rank: prefixLength($0.value), target: $0.target, via: $0.via, value: cidr($0.value)) }
        var result: [(target: RoutingRule.Target, via: RuleGroup.ServerKey?, domains: [String], networks: [String])] = []
        // Stable: equal ranks keep the owner's order.
        for item in domains.enumerated().sorted(by: { $0.element.rank != $1.element.rank ? $0.element.rank > $1.element.rank : $0.offset < $1.offset }) {
            if let last = result.last, last.target == item.element.target, last.via == item.element.via, last.networks.isEmpty {
                result[result.count - 1].domains.append(item.element.value)
            } else {
                result.append((item.element.target, item.element.via, [item.element.value], []))
            }
        }
        for item in networks.enumerated().sorted(by: { $0.element.rank != $1.element.rank ? $0.element.rank > $1.element.rank : $0.offset < $1.offset }) {
            if let last = result.last, last.target == item.element.target, last.via == item.element.via, last.domains.isEmpty {
                result[result.count - 1].networks.append(item.element.value)
            } else {
                result.append((item.element.target, item.element.via, [], [item.element.value]))
            }
        }
        return result
    }
}

/// 3.7 beta 6 (the owner): a rule as the owner makes it — a name («Яндекс Карты»),
/// its domains and addresses, where they go (through the VPN, past it or nowhere; none yet
/// while it is being set up) and which connections it is for: all of them, the
/// chosen subscriptions, or the chosen servers.
public struct RuleGroup: Codable, Equatable, Hashable, Sendable, Identifiable {
    public struct ServerKey: Codable, Equatable, Hashable, Sendable {
        public var subscription: Int64
        public var server: String

        public init(subscription: Int64, server: String) {
            self.subscription = subscription
            self.server = server
        }
    }

    public enum Scope: Codable, Equatable, Hashable, Sendable {
        case all
        /// 3.7 beta 6 (kept: rules saved then read them).
        case subscriptions([Int64])
        case servers([ServerKey])
        /// 3.7 beta 7 (the owner): whole subscriptions and single servers together, as
        /// the menu picks them. Nothing chosen: the rule does nothing.
        case chosen(subscriptions: [Int64], servers: [ServerKey])

        /// Every scope but `all` as `chosen`.
        public var picked: (subscriptions: [Int64], servers: [ServerKey])? {
            switch self {
            case .all: return nil
            case let .subscriptions(ids): return (ids, [])
            case let .servers(keys): return ([], keys)
            case let .chosen(ids, keys): return (ids, keys)
            }
        }
    }

    public var id: String
    public var name: String
    public var entries: [String]
    /// Nil: not set up yet — the rule does nothing.
    public var target: RoutingRule.Target?
    /// 4.1 (the owner): the server its sites go through instead of the connection's own.
    /// Beside `target` (then `proxy`), not a case of it: an older version reads the rule
    /// as «через VPN» and keeps the others.
    public var via: ServerKey?
    public var scope: Scope

    public init(id: String = UUID().uuidString, name: String, entries: [String] = [], target: RoutingRule.Target? = nil, via: ServerKey? = nil, scope: Scope = .all) {
        self.id = id
        self.name = name
        self.entries = entries
        self.target = target
        self.via = via
        self.scope = scope
    }

    /// Whether the rule is for the tunnel on `subscription`. `selected`: the server
    /// it runs; nil with automatic selection — then a rule for servers applies when
    /// any of them is in the subscription (`servers`: its servers' ids).
    public func applies(subscription: Int64, selected: String?, servers: [String]) -> Bool {
        guard target != nil, !entries.isEmpty else { return false }
        guard let (ids, keys) = scope.picked else { return true }
        if ids.contains(subscription) { return true }
        let mine = keys.filter { $0.subscription == subscription }.map(\.server)
        if let selected { return mine.contains(selected) }
        return mine.contains { servers.contains($0) }
    }

    /// The entries of the rules for that tunnel, in the owner's order. A rule through the
    /// very server the tunnel is on is one through the VPN. 5.0 beta 8: not where the tunnel may go over to another
    /// server by itself (`keepsOwn`), the rule's sites stay with theirs.
    public static func flatten(_ groups: [RuleGroup], subscription: Int64, selected: String?, servers: [String], keepsOwn: Bool = false) -> [RoutingRule] {
        let own = selected.map { ServerKey(subscription: subscription, server: $0) }
        return groups.filter { $0.applies(subscription: subscription, selected: selected, servers: servers) }
            .flatMap { group in
                let target = group.target ?? .proxy
                let via = target == .proxy && (keepsOwn || group.via != own) ? group.via : nil
                return group.entries.map { RoutingRule($0, target, via: via) }
            }
    }

    /// The servers the rules name, each once, in the owner's order.
    public static func servers(_ groups: [RuleGroup]) -> [ServerKey] {
        var seen = Set<ServerKey>()
        return groups.compactMap { $0.target == .proxy ? $0.via : nil }.filter { seen.insert($0).inserted }
    }

    /// 3.7 beta 3's rules (one entry each) as rules of their own, named by the entry,
    /// for all connections.
    public static func migrated(_ legacy: [RoutingRule]) -> [RuleGroup] {
        legacy.map { RuleGroup(id: "legacy-" + $0.value, name: $0.value, entries: [$0.value], target: $0.target) }
    }

    // MARK: Stored

    private enum CodingKeys: String, CodingKey { case id, name, entries, target, blocks, via, scope }

    /// `block` is written beside a target left out, not as one: a version before 5.0 beta 8 (a backup restored in it, say)
    /// reads such a rule as one not set up yet, and keeps the others. A target it does not know would have lost them all.
    public func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(id, forKey: .id)
        try values.encode(name, forKey: .name)
        try values.encode(entries, forKey: .entries)
        if target == .block { try values.encode(true, forKey: .blocks) } else { try values.encodeIfPresent(target, forKey: .target) }
        try values.encodeIfPresent(via, forKey: .via)
        try values.encode(scope, forKey: .scope)
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(String.self, forKey: .id)
        name = try values.decode(String.self, forKey: .name)
        entries = try values.decode([String].self, forKey: .entries)
        target = try values.decodeIfPresent(Bool.self, forKey: .blocks) == true ? .block : values.decodeIfPresent(RoutingRule.Target.self, forKey: .target)
        via = try values.decodeIfPresent(ServerKey.self, forKey: .via)
        scope = try values.decode(Scope.self, forKey: .scope)
    }
}
