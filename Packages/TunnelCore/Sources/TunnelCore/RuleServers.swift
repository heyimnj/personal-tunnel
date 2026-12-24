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
    public static func key(ofTag tag: String) -> RuleGroup.ServerKey? {
        guard tag.hasPrefix(mark) else { return nil }
        let rest = tag.dropFirst(mark.count)
        guard let colon = rest.firstIndex(of: ":"), let subscription = Int64(rest[..<colon]) else { return nil }
        return RuleGroup.ServerKey(subscription: subscription, server: String(rest[rest.index(after: colon)...]))
    }

    /// The server with all it is made of under the rules' tags, references included. One
    /// to something its subscription does not have stays broken, and is dropped as in the
    /// server's own connection: it must not find a namesake of the other subscription.
    static func renamed(_ node: ServerNode, subscription: Int64) -> ServerNode {
        func name(_ tag: String) -> String {
            tag.isEmpty || tag == "direct" ? tag : self.tag(RuleGroup.ServerKey(subscription: subscription, server: tag))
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
