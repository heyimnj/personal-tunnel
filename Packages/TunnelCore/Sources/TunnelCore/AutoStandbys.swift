import Foundation

/// 5.0 beta 8 (the owner, 29.12): «Автовыбор» with the app closed. The tunnel holds the server in use and knows some others:
/// once it is silent, the tunnel goes over to one of them by itself. How it does that is in `core/bridge/autogroup`; which
/// ones they are, `Library.standbys` says, and `ConfigBuilder` writes them as the group every connection goes through.
///
/// All of them, the one in use too, run under the rules' tags (`RuleServers.tag`): they are of different subscriptions.
public enum AutoStandbys {
    /// So many at most. At rest they cost next to nothing: 30–60 KB together (measured on Linux), and nothing is sent.
    public static let limit = 10
    /// The parts of the server in use, when it is a provider's group: as many as the tunnel asks at once.
    static let near = 4
    static let type = "pt-auto"

    /// `near`: how many of those after the first are parts of the server in use. They are asked before the rest. `search`:
    /// it also goes over to a faster one, and looks for one every so many minutes.
    static func group(_ servers: [String], near: Int, search: Int?) -> JSONValue {
        var group: JSONValue = [
            "type": .string(type),
            "tag": .string(ConfigBuilder.selectorTag),
            "outbounds": JSONValue(servers),
            "url": .string(ConfigBuilder.probeURL),
            "interval": ConfigBuilder.duration(ConfigBuilder.groupInterval),
        ]
        if near > 0 { group["near"] = .int(Int64(near)) }
        if let search {
            group["faster"] = true
            group["search"] = ConfigBuilder.duration(TimeInterval(search * 60))
        }
        return group
    }

    /// The servers of the group, the one it begins with first; none when no others stand by.
    public static func servers(in config: JSONValue) -> [String] { given(in: config)?.servers ?? [] }

    /// What a tunnel was given to choose from.
    public struct Given: Equatable, Sendable {
        /// Tags, the one it begins with first.
        public let servers: [String]
        /// It also goes over to a faster one.
        public let faster: Bool
        /// How often it looks for one, as the core is told.
        public let search: String?

        /// Whether a tunnel with these has to load `next` in their place: who takes part has changed. One it may still go
        /// over to must take part (`takesPart`, by its tag); that the likeliest are others by now is no reason.
        public static func isOver(_ running: Given?, next: Given?, takesPart: (String) -> Bool) -> Bool {
            guard let running, let next else { return (running == nil) != (next == nil) }
            return running.faster != next.faster || running.search != next.search || running.servers.count < next.servers.count || !running.servers.dropFirst().allSatisfy(takesPart)
        }
    }

    /// Nil: nobody stands by.
    public static func given(in config: JSONValue) -> Given? {
        guard let place = place(in: config), let group = config["outbounds"]?.arrayValue?[place] else { return nil }
        return Given(servers: group["outbounds"]?.stringList ?? [], faster: group["faster"]?.boolValue ?? false,
                     search: group["search"]?.stringValue)
    }

    private static func place(in config: JSONValue) -> Int? {
        config["outbounds"]?.arrayValue?.firstIndex { $0["type"]?.stringValue == type }
    }

    private static func changing(_ config: JSONValue, _ group: (JSONValue) -> JSONValue) -> JSONValue {
        guard let place = place(in: config), var outbounds = config["outbounds"]?.arrayValue else { return config }
        outbounds[place] = group(outbounds[place])
        var config = config
        config["outbounds"] = .array(outbounds)
        return config
    }

    /// The same configuration as it is to begin next time, once the tunnel has gone over to `server`: with that one first,
    /// and the one that was left last. Nil: there is no such server in it.
    public static func moved(to server: String, in config: JSONValue) -> JSONValue? {
        let servers = servers(in: config)
        guard servers.contains(server), let left = servers.first else { return nil }
        guard left != server else { return config }
        return changing(config) { group in
            var group = group
            group["outbounds"] = JSONValue([server] + servers.filter { $0 != server && $0 != left } + [left])
            // Which of them belong together is known for the one it was made with.
            group["near"] = nil
            return group
        }
    }

    /// Both cores' configurations without some of those that stand by (nil: without any), when the core does not start with
    /// them: the VPN must not stay off because of a server nobody has chosen.
    public static func without(_ refused: [String]?, config: JSONValue, xray: JSONValue?) -> (config: JSONValue, xray: JSONValue?) {
        let servers = servers(in: config)
        guard let held = servers.first else { return (config, xray) }
        let kept = refused.map { refused in servers.dropFirst().filter { !refused.contains($0) } } ?? []
        let left = changing(config) { group in
            guard !kept.isEmpty else { return ConfigBuilder.selector([held], chosen: held) }
            var group = group
            group["outbounds"] = JSONValue([held] + kept)
            let near = servers.dropFirst().prefix(group["near"]?.intValue ?? 0).filter(kept.contains).count
            if near > 0 { group["near"] = .int(Int64(near)) } else { group["near"] = nil }
            return group
        }
        return RuleServers.pruned(left, xray: xray, ways: RuleServers.ways(in: left))
    }

    /// Starts both cores, if need be without some of those that stand by: without the one the core names as it refuses to
    /// start, a few times over, then without any. The error is of the last try, that is, not of a server that stands by.
    /// Returns those left out.
    public static func start(_ config: JSONValue, xray: JSONValue?, with start: (_ config: JSONValue, _ xray: JSONValue?) throws -> Void) throws -> [String] {
        let all = servers(in: config).dropFirst()
        guard !all.isEmpty else {
            try start(config, xray)
            return []
        }
        var left: [String] = []
        for _ in 0 ... tries {
            let now = without(left, config: config, xray: xray)
            do {
                try left.isEmpty ? start(config, xray) : start(now.config, now.xray)
                return left
            } catch {
                guard let refused = refused(by: error.localizedDescription, in: left.isEmpty ? config : now.config) else { break }
                left.append(refused)
            }
        }
        let plain = without(nil, config: config, xray: xray)
        try start(plain.config, plain.xray)
        return Array(all)
    }

    private static let tries = 3

    /// Which of those that stand by the core has turned down, by its own words: it names an outbound by its number
    /// («initialize outbound[7]: …», «outbounds[7].tls: …»).
    public static func refused(by reason: String, in config: JSONValue) -> String? {
        guard let match = reason.range(of: #"outbounds?\[\d+\]"#, options: .regularExpression),
              let index = Int(reason[match].filter(\.isNumber)), let outbounds = config["outbounds"]?.arrayValue, outbounds.indices.contains(index),
              let tag = outbounds[index]["tag"]?.stringValue else { return nil }
        return servers(in: config).dropFirst().contains(tag) ? tag : nil
    }
}

public extension Library {
    /// The servers that stand by the connection's own, the likeliest first (`TunnelOptions.standbys`): of those that take
    /// part in «Автовыбор», as the app itself would ask them (`AutoChoice.candidates`). `options`: the connection's;
    /// `rules`: the owner's, all of them; `known`: a server's last ping, nil: never tested.
    ///
    /// Left out: those another set of rules holds for (the tunnel cannot change its rules by itself), WireGuard (it keeps
    /// timers of its own), those that need Xray-core, when it does not run beside sing-box anyway, and those of a chain
    /// (`chains`). Nobody stands by a server with a chain: another one would see the address this one was not to see.
    func standbys(of choice: AutoChoice, for options: TunnelOptions, rules: [RuleGroup], chains: ServerChains = ServerChains(), known: (AutoChoice.Key) -> ProbeResult?) -> [ServerNode] {
        guard let subscription = activeSubscription, let selected = selectedNodeID(in: subscription), let held = subscription.node(selected) else { return [] }
        let running = ConfigBuilder.tunnelSubscription(subscription, selected: selected, options: options)
        guard !running.nodes.contains(where: { chains[.init(subscription: subscription.id, server: $0.id)] != nil }) else { return [] }
        let hasXray = (running.nodes + options.ruleServers).contains { XrayBacked.promoted($0).type == XrayBacked.type }
        var taken: [ServerNode] = []
        var seen = Set<JSONValue>()
        /// The same server under another name is no other server.
        func identity(_ node: ServerNode) -> JSONValue {
            var object = node.outbound
            object["tag"] = nil
            return object
        }
        func usable(_ node: ServerNode) -> Bool {
            guard !node.isEndpoint, !node.members.contains(where: { ServerNode.endpointTypes.contains($0["type"]?.stringValue?.lowercased() ?? "") }),
                  hasXray || XrayBacked.promoted(node).type != XrayBacked.type else { return false }
            return (try? ConfigBuilder.build(subscription: Subscription(id: 0, name: "", nodes: [node]), selected: node.id, options: TunnelOptions())) != nil
        }

        // A provider's group: another of its own servers comes before anyone else's. It is the same place, and the address
        // often is too.
        let parts = held.parts(in: subscription)
        for part in parts where taken.count < AutoStandbys.near {
            guard seen.insert(identity(part)).inserted, parts.count > 1, usable(part) else { continue }
            taken.append(part)
        }

        // Networks without UDP are common, and some spoil TLS over TCP instead: a third of the places is held for each kind,
        // as far as there are any that may answer.
        let least = AutoStandbys.limit / 3
        var kinds = [true: 0, false: 0]
        taken.forEach { kinds[$0.isUDPBased, default: 0] += 1 }
        var sameRules: [AutoChoice.Key: Bool] = [:]
        func take(_ node: ServerNode, of key: AutoChoice.Key, _ subscription: Subscription) {
            let same = sameRules[key] ?? (RuleGroup.flatten(rules, subscription: key.subscription, selected: key.server,
                                                            servers: subscription.nodes.map(\.id), keepsOwn: true) == options.rules)
            sameRules[key] = same
            guard same, !seen.contains(identity(node)), usable(node) else { return }
            seen.insert(identity(node))
            taken.append(node)
            kinds[node.isUDPBased, default: 0] += 1
        }
        let left = chains.servers.union([.init(subscription: subscription.id, server: selected)])
        let keys = choice.candidates(of: subscriptions, but: left, limit: .max, result: known)
        let others = keys.compactMap { key in self.subscription(key.subscription).flatMap { subscription in subscription.node(key.server).map { (key, subscription, $0) } } }
        var over: [(node: ServerNode, key: AutoChoice.Key, subscription: Subscription)] = []
        var silent = over, further = over
        for (key, subscription, node) in others {
            guard taken.count < AutoStandbys.limit else { break }
            if case .failed? = known(key) {
                if silent.count < AutoStandbys.limit, let first = node.parts(in: subscription).first { silent.append((first, key, subscription)) }
                continue
            }
            let isUDP = node.isUDPBased
            let isFull = kinds[isUDP, default: 0] >= AutoStandbys.limit - least
            guard !isFull || over.count < AutoStandbys.limit else { continue }
            let parts = node.parts(in: subscription)
            guard let first = parts.first else { continue }
            further += parts.dropFirst().map { ($0, key, subscription) }
            if isFull { over.append((first, key, subscription)) } else { take(first, of: key, subscription) }
        }
        for (node, key, subscription) in over + further + silent where taken.count < AutoStandbys.limit { take(node, of: key, subscription) }
        return taken
    }
}

extension ServerNode {
    /// The servers it is made of, under the rules' tags, each to be gone over to by itself: a provider's group in the tunnel
    /// would test all of its own at every start. One server is itself, and so is a group of one.
    func parts(in subscription: Subscription) -> [ServerNode] {
        guard isGroup || !members.isEmpty || outbound["detour"] != nil else { return [RuleServers.renamed(self, subscription: subscription.id)] }
        let nodes = ConfigBuilder.tunnelSubscription(subscription, selected: id, options: TunnelOptions()).nodes
        let objects = Dictionary(nodes.flatMap { [$0.outbound] + $0.members }.compactMap { object in object["tag"]?.stringValue.map { ($0, object) } },
                                 uniquingKeysWith: { first, _ in first })
        func grouped(_ object: JSONValue) -> Bool { ["selector", "urltest"].contains(object["type"]?.stringValue?.lowercased() ?? "") }
        var leaves: [String] = [], seen = Set<String>()
        func walk(_ tag: String) {
            guard seen.insert(tag).inserted, let object = objects[tag] else { return }
            if grouped(object) { object["outbounds"]?.stringList.forEach(walk) } else { leaves.append(tag) }
        }
        walk(id)
        return leaves.compactMap { leaf in
            var needed: [JSONValue] = [], there: Set<String> = [leaf]
            var queue = [objects[leaf]?["detour"]?.stringValue].compactMap { $0 }
            while let tag = queue.popLast() {
                guard there.insert(tag).inserted, let object = objects[tag] else { continue }
                guard !grouped(object) else { return nil }
                needed.append(object)
                queue += [object["detour"]?.stringValue].compactMap { $0 }
            }
            guard var object = objects[leaf] else { return nil }
            let tag = leaves.count == 1 ? id : leaf
            object["tag"] = .string(tag)
            return RuleServers.renamed(ServerNode(id: tag, name: name, outbound: object, members: needed, link: isGroup ? nil : link), subscription: subscription.id)
        }
    }
}
