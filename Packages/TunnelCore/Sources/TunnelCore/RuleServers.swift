import Foundation

/// 4.1 (the owner): «Правила» — a rule's sites through another server than the one the
/// connection is on. Such a server runs beside it in the same core, every tag of it
/// under a name of its own: servers of two subscriptions often share a name.
public enum RuleServers {
    /// How many different servers the rules may name at once (the rules page holds to it).
    public static let limit = 2
    private static let mark = "rule:"

    /// The tag a server of a rule runs under («rule:2:Германия»).
    public static func tag(_ key: RuleGroup.ServerKey) -> String { mark + "\(key.subscription):" + key.server }

    /// Which server such a tag stands for (or a member of the provider's balancer);
    /// nil for any other tag.
    public static func key(ofTag tag: String) -> RuleGroup.ServerKey? { key(ofTag: tag, mark: mark) }

    static func key(ofTag tag: String, mark: String) -> RuleGroup.ServerKey? {
        guard tag.hasPrefix(mark) else { return nil }
        let rest = tag.dropFirst(mark.count)
        guard let colon = rest.firstIndex(of: ":"), let subscription = Int64(rest[..<colon]) else { return nil }
        return RuleGroup.ServerKey(subscription: subscription, server: String(rest[rest.index(after: colon)...]))
    }

    /// The server with all it is made of under the rules' tags, references included. One
    /// to something its subscription does not have stays broken, and is dropped as in the
    /// server's own connection: it must not find a namesake of the other subscription.
    /// `by`: the tags are of another kind (`ServerChains`).
    static func renamed(_ node: ServerNode, by tag: (RuleGroup.ServerKey) -> String = RuleServers.tag, subscription: Int64) -> ServerNode {
        func name(_ name: String) -> String {
            name.isEmpty || name == "direct" ? name : tag(RuleGroup.ServerKey(subscription: subscription, server: name))
        }
        func rename(_ object: JSONValue) -> JSONValue {
            var object = object
            for key in ["tag", "detour", "default"] {
                if let tag = object[key]?.stringValue { object[key] = .string(name(tag)) }
            }
            if let members = object["outbounds"]?.stringList, !members.isEmpty { object["outbounds"] = JSONValue(members.map(name)) }
            return object
        }
        var node = node
        node.id = name(node.id)
        node.outbound = rename(node.outbound)
        node.members = node.members.map(rename)
        return node
    }
}

public extension Library {
    /// The servers `rules` name, as the connection's configuration takes them
    /// (`TunnelOptions.ruleServers`). A server its subscription no longer has, or one no
    /// configuration can be made of, is left out: a rule must not keep the VPN from
    /// starting.
    func servers(for rules: [RoutingRule]) -> [ServerNode] {
        var result: [ServerNode] = []
        var seen = Set<RuleGroup.ServerKey>()
        for key in rules.compactMap(\.via) where seen.insert(key).inserted {
            guard let subscription = subscription(key.subscription), subscription.node(key.server) != nil else { continue }
            let own = ConfigBuilder.tunnelSubscription(subscription, selected: key.server, options: TunnelOptions())
            guard (try? ConfigBuilder.build(subscription: own, selected: key.server, options: TunnelOptions())) != nil else { continue }
            // Two servers of one subscription may be made of the same ones.
            for node in own.nodes.map({ RuleServers.renamed($0, subscription: key.subscription) }) where !result.contains(where: { $0.id == node.id }) {
                result.append(node)
            }
        }
        return result
    }
}

/// 5.0 beta 5 (the owner: a rule's server that does not work closes that rule's sites and nothing else, and they never go
/// by the main server instead): a server the core itself refuses kept the whole VPN from starting. The extension then starts
/// what is left without it (`retries`, `closing`).
public extension RuleServers {
    /// The servers the rules of a configuration send sites through, by their tags.
    static func ways(in config: JSONValue) -> [String] {
        var result: [String] = []
        for rule in config.at("route", "rules")?.arrayValue ?? [] {
            guard let tag = rule["outbound"]?.stringValue, key(ofTag: tag) != nil, !result.contains(tag) else { continue }
            result.append(tag)
        }
        return result
    }

    /// What to close, one try after another, when the core does not start: each server alone, then all of them.
    static func retries(for config: JSONValue) -> [[String]] {
        let ways = ways(in: config)
        return ways.count > 1 ? ways.map { [$0] } + [ways] : ways.map { [$0] }
    }

    /// Both cores' configurations without the servers `closed`: their sites are refused, names included.
    static func closing(_ closed: [String], config: JSONValue, xray: JSONValue?) -> (config: JSONValue, xray: JSONValue?) {
        guard !closed.isEmpty else { return (config, xray) }
        let closed = Set(closed)
        var config = config
        let kept = Set(ways(in: config)).subtracting(closed)

        if var route = config["route"], let rules = route["rules"]?.arrayValue {
            route["rules"] = .array(rules.map { rule in
                guard let tag = rule["outbound"]?.stringValue, closed.contains(tag), var fields = rule.objectValue else { return rule }
                fields["outbound"] = nil
                return .object(fields.merging(ConfigBuilder.refusal) { $1 })
            })
            config["route"] = route
        }

        if var dns = config["dns"], let servers = dns["servers"]?.arrayValue {
            let (left, gone) = without(servers, through: closed.contains)
            dns["servers"] = .array(left)
            if let rules = dns["rules"]?.arrayValue {
                dns["rules"] = .array(rules.flatMap { rule -> [JSONValue] in
                    guard let server = rule["server"]?.stringValue, gone.contains(server), var match = rule.objectValue else { return [rule] }
                    match["server"] = nil
                    return ConfigBuilder.closedNames(match)
                })
            }
            config["dns"] = dns
        }
        return pruned(config, xray: xray, ways: Array(kept))
    }

    /// The resolvers without those that are asked through such a tag, and without the groups of nothing else.
    private static func without(_ servers: [JSONValue], through isClosed: (String) -> Bool) -> (left: [JSONValue], gone: Set<String>) {
        var gone = Set(servers.filter { $0["detour"]?.stringValue.map(isClosed) ?? false }.compactMap { $0["tag"]?.stringValue })
        for group in servers where group["type"]?.stringValue == "group" {
            guard let tag = group["tag"]?.stringValue, let members = group["servers"]?.stringList, !members.isEmpty, gone.isSuperset(of: members) else { continue }
            gone.insert(tag)
        }
        return (servers.filter { !($0["tag"]?.stringValue.map(gone.contains) ?? false) }, gone)
    }

    /// Everything `tags` lead to, themselves included, as the objects refer to one another.
    internal static func reached(from tags: [String], in objects: [String: JSONValue]) -> Set<String> {
        var reached = Set<String>()
        var queue = tags
        while let tag = queue.popLast() {
            guard reached.insert(tag).inserted, let object = objects[tag] else { continue }
            queue += (object["outbounds"]?.stringList ?? []) + ["detour", "default"].compactMap { object[$0]?.stringValue }
        }
        return reached
    }

    /// Both cores' configurations with nothing in them that is used no more: what a server is made of goes with it, unless
    /// one that stays uses it too. `ways`: the servers of the rules that stay.
    internal static func pruned(_ config: JSONValue, xray: JSONValue?, ways: [String]) -> (config: JSONValue, xray: JSONValue?) {
        var config = config
        let objects = (config["outbounds"]?.arrayValue ?? []) + (config["endpoints"]?.arrayValue ?? [])
        let byTag = Dictionary(objects.compactMap { object in object["tag"]?.stringValue.map { ($0, object) } }, uniquingKeysWith: { first, _ in first })
        let used = reached(from: byTag.keys.filter { key(ofTag: $0) == nil && !ServerChains.isFirst($0) } + ways, in: byTag)
        for list in ["outbounds", "endpoints"] {
            guard let items = config[list]?.arrayValue else { continue }
            let left = items.filter { $0["tag"]?.stringValue.map(used.contains) ?? true }
            // (A `nil` in `? :` would be JSON's null.)
            if left.isEmpty { config[list] = nil } else { config[list] = .array(left) }
        }
        // 5.0 beta 8: names asked for through the first server of a chain that is used no more.
        if var dns = config["dns"], let servers = dns["servers"]?.arrayValue {
            dns["servers"] = .array(without(servers) { ServerChains.isFirst($0) && !used.contains($0) }.left)
            config["dns"] = dns
        }
        let away = objects.filter { $0["type"]?.stringValue == XrayBacked.localType && !($0["tag"]?.stringValue.map(used.contains) ?? true) }
        return (config, xray.flatMap { XrayBacked.runtime($0, without: away) })
    }

    /// `refusedServers` as the extension leaves it for the app: the servers' tags, a line each.
    static func refused(in text: String?) -> [RuleGroup.ServerKey] {
        (text ?? "").split(separator: "\n").compactMap { key(ofTag: String($0)) }
    }
}

extension XrayBacked {
    /// The runtime without the servers of these `xray-local` outbounds; nil when no other is left.
    static func runtime(_ config: JSONValue, without away: [JSONValue]) -> JSONValue? {
        var config = config
        for local in away {
            guard let inbound = local["inbound"]?.stringValue, let index = Int(inbound.dropFirst(2)), let instance = local["instance"]?.stringValue else { continue }
            let prefix = tagPrefix(instance: instance, index: index)
            config["outbounds"] = .array((config["outbounds"]?.arrayValue ?? []).filter { !($0["tag"]?.stringValue?.hasPrefix(prefix) ?? false) })
            if var routing = config["routing"], let rules = routing["rules"]?.arrayValue {
                routing["rules"] = .array(rules.filter { $0["inboundTag"]?.stringList != [inbound] })
                config["routing"] = routing
            }
        }
        guard config.at("routing", "rules")?.arrayValue?.isEmpty == false else { return nil }
        return config
    }
}
