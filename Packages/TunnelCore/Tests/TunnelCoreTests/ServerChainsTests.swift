@testable import TunnelCore
import XCTest

/// 5.0 beta 8 (the owner): «Цепочка серверов». What must never happen: a server with a first one reached without it.
final class ServerChainsTests: XCTestCase {
    private typealias Key = RuleGroup.ServerKey
    private let uuid = "11111111-2222-3333-4444-555555555555"

    private func nodes(_ links: String...) throws -> [ServerNode] { NodeAssembler.assemble(try links.map(ShareLink.parse)) }

    /// One subscription with a server by name, a Hysteria 2 one and a group; another with the first servers.
    private func library() throws -> Library {
        var own = try nodes("vless://\(uuid)@exit.example.net:443?security=tls&sni=exit.example.net#Exit",
                            "hysteria2://secret@udp.example.net:8443?sni=udp.example.net#Udp", "vless://\(uuid)@198.51.100.7:443?security=none#Plain")
        let member = { (tag: String, host: String) -> JSONValue in
            ["type": "vless", "tag": .string(tag), "server": .string(host), "server_port": 443, "uuid": .string(self.uuid)]
        }
        var second = member("Group · 2", "two.example.net")
        second["detour"] = "Group · hop"
        own.append(ServerNode(id: "Group", name: "Group", outbound: ["type": "urltest", "tag": "Group", "outbounds": ["Group · 1", "Group · 2"]],
                              members: [member("Group · 1", "one.example.net"), second, member("Group · hop", "hop.example.net")]))
        let first = try nodes("vless://\(uuid)@near.example.org:443?security=tls&sni=near.example.org#Near", "ss://YWVzLTI1Ni1nY206cGFzcw@203.0.113.9:8388#Exit")
        return Library(subscriptions: [Subscription(id: 1, name: "own", nodes: own), Subscription(id: 2, name: "first", nodes: first)])
    }

    private func config(_ library: Library, _ server: String, _ chains: ServerChains, rules: [RoutingRule] = []) throws -> JSONValue {
        let subscription = library.subscriptions[0]
        var options = TunnelOptions()
        options.rules = rules
        options.ruleServers = library.servers(for: rules)
        options = library.chained(options, on: subscription, by: chains)
        return try ConfigBuilder.build(subscription: ConfigBuilder.tunnelSubscription(subscription, selected: server, options: options), selected: server, options: options)
    }

    private func objects(_ config: JSONValue) -> [String: JSONValue] {
        Dictionary(uniqueKeysWithValues: ((config["outbounds"]?.arrayValue ?? []) + (config["endpoints"]?.arrayValue ?? [])).compactMap { object in object["tag"]?.stringValue.map { ($0, object) } })
    }

    /// Follows what a server is made of down to what dials by itself: every way has to end at the first one.
    private func assertGoesThrough(_ first: String, _ server: String, _ config: JSONValue, file: StaticString = #filePath, line: UInt = #line) {
        let objects = objects(config)
        var queue = [server], seen = Set<String>(), found = false
        while let tag = queue.popLast() {
            guard seen.insert(tag).inserted else { continue }
            guard tag != first else {
                found = true
                continue
            }
            guard let object = objects[tag] else { return XCTFail("«\(tag)» is not there", file: file, line: line) }
            let members = object["outbounds"]?.stringList ?? []
            if members.isEmpty { XCTAssertNotNil(object["detour"], "«\(tag)» dials by itself", file: file, line: line) }
            queue += members + [object["detour"]?.stringValue].compactMap { $0 }
        }
        XCTAssertTrue(found, "«\(server)» does not go through «\(first)»", file: file, line: line)
        XCTAssertNil(objects[first]?["detour"], file: file, line: line)
    }

    private func chains(_ links: [(Key, Key)]) -> ServerChains {
        var chains = ServerChains()
        for (server, first) in links { chains[server] = first }
        return chains
    }

    private let near = Key(subscription: 2, server: "Near")

    func testLinks() throws {
        var chains = ServerChains()
        let server = Key(subscription: 1, server: "Exit"), other = Key(subscription: 2, server: "Exit")
        XCTAssertNil(chains[server])
        chains[server] = near
        chains[server] = other
        XCTAssertEqual(chains[server], other)
        XCTAssertEqual(chains.links.count, 1)
        XCTAssertNil(chains[other])
        // Never itself.
        chains[near] = near
        XCTAssertNil(chains[near])
        XCTAssertEqual(try JSONDecoder().decode(ServerChains.self, from: JSONEncoder().encode(chains)), chains)
        chains[server] = nil
        XCTAssertTrue(chains.isEmpty)
    }

    func testTheServerGoesThroughTheFirstOne() throws {
        let library = try library()
        let config = try config(library, "Exit", chains([(Key(subscription: 1, server: "Exit"), near)]))
        assertGoesThrough("first:2:Near", "Exit", config)
        let exit = try XCTUnwrap(objects(config)["Exit"])
        // Its name is asked for through the first one, and nowhere else.
        XCTAssertEqual(exit.at("domain_resolver", "server")?.stringValue, "dns-first-1")
        let resolvers = config.at("dns", "servers")?.arrayValue ?? []
        XCTAssertEqual(resolvers.first { $0["tag"]?.stringValue == "dns-first-1" }?["servers"]?.stringList, ["dns-first-1-tcp", "dns-first-1-https"])
        for tag in ["dns-first-1-tcp", "dns-first-1-https"] { XCTAssertEqual(resolvers.first { $0["tag"]?.stringValue == tag }?["detour"]?.stringValue, "first:2:Near") }
        // The first one's own name is not: it has to be reached before anything.
        XCTAssertNil(objects(config)["first:2:Near"]?["domain_resolver"])
        // Only the chosen server is offered, and nothing else of the subscriptions came along.
        XCTAssertEqual(config["outbounds"]?[0]?["outbounds"]?.stringList, ["Exit"])
        XCTAssertNil(objects(config)["first:2:Exit"])
    }

    func testNoChainNothingChanges() throws {
        let library = try library()
        let own = library.subscriptions[0]
        let plain = try ConfigBuilder.build(subscription: ConfigBuilder.tunnelSubscription(own, selected: "Plain", options: TunnelOptions()), selected: "Plain", options: TunnelOptions())
        XCTAssertEqual(try config(library, "Plain", ServerChains()), plain)
        // Neither does the chain of a server that is not in use.
        XCTAssertEqual(try config(library, "Plain", chains([(Key(subscription: 1, server: "Exit"), near)])), plain)
    }

    func testEveryPartOfAGroupGoesThroughTheFirstOne() throws {
        let library = try library()
        let config = try config(library, "Group", chains([(Key(subscription: 1, server: "Group"), near)]))
        assertGoesThrough("first:2:Near", "Group", config)
        let objects = objects(config)
        XCTAssertEqual(objects["Group · 1"]?["detour"]?.stringValue, "first:2:Near")
        // The provider's own way between its servers stays.
        XCTAssertEqual(objects["Group · 2"]?["detour"]?.stringValue, "Group · hop")
        XCTAssertEqual(objects["Group · hop"]?["detour"]?.stringValue, "first:2:Near")
    }

    func testAGroupCanStandFirst() throws {
        let library = try library()
        let config = try config(library, "Exit", chains([(Key(subscription: 1, server: "Exit"), Key(subscription: 1, server: "Group"))]))
        assertGoesThrough("first:1:Group", "Exit", config)
        let objects = objects(config)
        XCTAssertEqual(objects["first:1:Group"]?["outbounds"]?.stringList, ["first:1:Group · 1", "first:1:Group · 2"])
        XCTAssertEqual(objects["first:1:Group · 2"]?["detour"]?.stringValue, "first:1:Group · hop")
        XCTAssertNil(objects["first:1:Group · hop"]?["detour"])
    }

    /// Two servers each before the other: whichever is in use, there are two of them and no circle.
    func testNoCircles() throws {
        let library = try library()
        let exit = Key(subscription: 1, server: "Exit")
        let chains = chains([(exit, near), (near, exit)])
        let config = try config(library, "Exit", chains, rules: [RoutingRule("a.example", .proxy, via: near)])
        assertGoesThrough("first:2:Near", "Exit", config)
        assertGoesThrough("first:1:Exit", "rule:2:Near", config)
        XCTAssertNil(objects(config)["first:2:Near"]?["detour"])
        XCTAssertNil(objects(config)["first:1:Exit"]?["detour"])
    }

    func testTheServerOfARuleGoesThroughItsOwn() throws {
        let library = try library()
        let rule = Key(subscription: 1, server: "Udp")
        let config = try config(library, "Plain", chains([(rule, near)]), rules: [RoutingRule("a.example", .proxy, via: rule), RoutingRule("b.example", .proxy)])
        assertGoesThrough("first:2:Near", "rule:1:Udp", config)
        XCTAssertNil(objects(config)["Plain"]?["detour"])
    }

    // MARK: A chain that does not hold

    func testAFirstServerThatIsGone() throws {
        let library = try library()
        let chains = chains([(Key(subscription: 1, server: "Exit"), Key(subscription: 2, server: "gone"))])
        XCTAssertThrowsError(try config(library, "Exit", chains)) { XCTAssertTrue(($0 as? ImportError)?.message.contains("Exit") == true) }
        XCTAssertNoThrow(try config(library, "Plain", chains))
        // A rule's sites do not open rather than show the server where they come from.
        let rule = Key(subscription: 1, server: "Exit")
        let config = try config(library, "Plain", chains, rules: [RoutingRule("a.example", .proxy, via: rule)])
        XCTAssertNil(objects(config)["rule:1:Exit"])
        let own = config.at("route", "rules")?.arrayValue?.first { $0["domain_suffix"]?.stringList == ["a.example"] }
        XCTAssertEqual(own?["action"]?.stringValue, "reject")
    }

    func testAFirstServerNothingCanBeMadeOf() throws {
        var library = try library()
        library.subscriptions[1].nodes[0].outbound["type"] = nil
        XCTAssertThrowsError(try config(library, "Exit", chains([(Key(subscription: 1, server: "Exit"), near)])))
    }

    /// Xray-core dials its servers by itself: they cannot go through another one, but another can go through them.
    func testServersOfXray() throws {
        var library = try library()
        let masked = #"""
        [{"remarks": "Masked", "outbounds": [{"tag": "proxy", "protocol": "vless", "settings": {"vnext": [{"address": "m.example.net", "port": 443, "users": [{"id": "\#(uuid)", "encryption": "none"}]}]},
          "streamSettings": {"network": "xhttp", "security": "tls", "tlsSettings": {"serverName": "m.example.net"}, "xhttpSettings": {"path": "/x"},
            "finalmask": {"tcp": [{"type": "header-custom", "settings": {"clients": [[{"packet": [1, 2, 3]}]], "servers": [[{"packet": [4, 5, 6]}]]}}]}}}]}]
        """#
        library.subscriptions.append(Subscription(id: 3, name: "xray", nodes: NodeAssembler.assemble(try ContentImporter.parse(masked).nodes)))
        let server = Key(subscription: 3, server: library.subscriptions[2].nodes[0].id)
        XCTAssertEqual(library.subscriptions[2].nodes[0].type, XrayBacked.type)
        XCTAssertFalse(library.subscriptions[2].takesFirst(library.subscriptions[2].nodes[0]))
        XCTAssertTrue(library.subscriptions[0].takesFirst(library.subscriptions[0].nodes[0]))

        let through = chains([(Key(subscription: 1, server: "Exit"), server), (server, near)])
        let own = library.subscriptions[0]
        let options = library.chained(TunnelOptions(), on: own, by: through)
        let made = try ConfigBuilder.tunnel(subscription: ConfigBuilder.tunnelSubscription(own, selected: "Exit", options: options), selected: "Exit", options: options)
        assertGoesThrough("first:3:" + server.server, "Exit", made.config)
        let local = try XCTUnwrap(objects(made.config)["first:3:" + server.server])
        XCTAssertEqual(local["type"]?.stringValue, XrayBacked.localType)
        XCTAssertEqual(made.xray?.at("routing", "rules")?.arrayValue?.compactMap { $0["inboundTag"]?.stringList.first }, [local["inbound"]?.stringValue])

        let masks = library.subscriptions[2]
        let unfit = library.chained(TunnelOptions(), on: masks, by: through)
        XCTAssertEqual(unfit.chains.map(\.problem), [.unfit])
        XCTAssertThrowsError(try ConfigBuilder.build(subscription: masks, selected: masks.nodes[0].id, options: unfit))
    }

    // MARK: WireGuard

    func testWireGuard() throws {
        var library = try library()
        let key = "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA="
        library.subscriptions[1].nodes += try nodes("wireguard://\(key.replacingOccurrences(of: "=", with: "%3D"))@wg.example.org:51820?publickey=\(key.replacingOccurrences(of: "=", with: "%3D"))&address=10.7.0.2/32&mtu=1280#Guard")
        library.subscriptions[1].nodes[2].outbound["listen_port"] = 51820
        let guarded = Key(subscription: 2, server: "Guard"), exit = Key(subscription: 1, server: "Exit")
        // In front: its own port stays, and the packets of the phone keep their size — they end here, not in it.
        var config = try config(library, "Exit", chains([(exit, guarded)]))
        assertGoesThrough("first:2:Guard", "Exit", config)
        XCTAssertEqual(objects(config)["first:2:Guard"]?["listen_port"]?.intValue, 51820)
        XCTAssertEqual(ConfigBuilder.tunSummary(of: config)?.mtu, ConfigBuilder.tunMTU)
        // Behind another: a port of its own and a way through another do not go together.
        config = try self.config(library, "Plain", chains([(guarded, near)]), rules: [RoutingRule("a.example", .proxy, via: guarded)])
        assertGoesThrough("first:2:Near", "rule:2:Guard", config)
        XCTAssertNil(objects(config)["rule:2:Guard"]?["listen_port"])
    }

    // MARK: The rest of the app

    func testTheAppsTestsGoThroughTheFirstOneToo() throws {
        let library = try library()
        let own = library.subscriptions[0]
        let chains = chains([(Key(subscription: 1, server: "Exit"), near), (Key(subscription: 1, server: "Udp"), Key(subscription: 2, server: "gone"))])
        let options = library.chained(TunnelOptions(), on: own, by: chains)
        for exit in [nil, ProbeExit(port: 30000, username: "a", password: "b")] {
            let config = try ConfigBuilder.probe(subscription: own, options: options, exit: exit)
            let objects = objects(config)
            // One whose first server is gone is not measured at all.
            XCTAssertNil(objects["Udp"])
            XCTAssertNotNil(objects["Plain"])
            XCTAssertEqual(objects["Exit"]?["detour"]?.stringValue, "first:2:Near")
            XCTAssertEqual(objects["first:2:Near"]?["detour"]?.stringValue, exit.map { _ in ProbeExit.outboundTag })
            let resolvers = config.at("dns", "servers")?.arrayValue ?? []
            XCTAssertEqual(resolvers.filter { $0["tag"]?.stringValue?.hasPrefix("dns-first-1-") == true }.map { $0["detour"]?.stringValue }, ["first:2:Near", "first:2:Near"])
            XCTAssertNil(resolvers.first { $0["tag"]?.stringValue == "dns-remote" })
        }
    }

    /// A rule's server the core turns down goes with its first one; what others go through stays.
    func testClosingARulesServer() throws {
        let library = try library()
        let exit = Key(subscription: 1, server: "Exit"), other = Key(subscription: 2, server: "Exit"), udp = Key(subscription: 1, server: "Udp")
        let config = try config(library, "Plain", chains([(exit, near), (other, udp)]),
                                rules: [RoutingRule("a.example", .proxy, via: exit), RoutingRule("b.example", .proxy, via: other)])
        XCTAssertNotNil(objects(config)["first:1:Udp"])
        let closed = RuleServers.closing(["rule:2:Exit"], config: config, xray: nil).config
        XCTAssertNil(objects(closed)["first:1:Udp"])
        assertGoesThrough("first:2:Near", "rule:1:Exit", closed)
        let left = Set(objects(closed).keys)
        for resolver in closed.at("dns", "servers")?.arrayValue ?? [] {
            if let detour = resolver["detour"]?.stringValue { XCTAssertTrue(left.contains(detour), detour) }
            if let members = resolver["servers"]?.stringList, !members.isEmpty {
                XCTAssertTrue(Set(members).isSubset(of: (closed.at("dns", "servers")?.arrayValue ?? []).compactMap { $0["tag"]?.stringValue }))
            }
        }
    }

    func testNobodyStandsByAChain() throws {
        let library = try library()
        let exit = Key(subscription: 1, server: "Exit"), own = library.subscriptions[0]
        var chosen = library
        chosen.select(node: "Plain", in: own.id)
        let some = chosen.standbys(of: AutoChoice(), for: TunnelOptions(), rules: [], chains: chains([(exit, near)]), known: { _ in .delay(50) })
        XCTAssertFalse(some.isEmpty)
        XCTAssertFalse(some.contains { $0.id == RuleServers.tag(exit) })
        // Nor does another server take the place of one with a chain.
        chosen.select(node: "Exit", in: own.id)
        XCTAssertTrue(chosen.standbys(of: AutoChoice(), for: TunnelOptions(), rules: [], chains: chains([(exit, near)]), known: { _ in .delay(50) }).isEmpty)
        // Were some there all the same, the chain would hold.
        var options = chosen.chained(TunnelOptions(), on: own, by: chains([(exit, near)]))
        options.standbys = some
        let config = try ConfigBuilder.build(subscription: ConfigBuilder.tunnelSubscription(own, selected: "Exit", options: options), selected: "Exit", options: options)
        assertGoesThrough("first:2:Near", "rule:1:Exit", config)
    }

    func testTheTunnelKnowsAnUpdatedFirstServer() throws {
        var library = try library()
        let own = library.subscriptions[0], chains = chains([(Key(subscription: 1, server: "Exit"), near)])
        func fingerprint(_ server: String) -> String {
            ConfigBuilder.runningFingerprint(own, selected: server, options: library.chained(TunnelOptions(), on: own, by: chains))
        }
        let exit = fingerprint("Exit"), plain = fingerprint("Plain")
        XCTAssertNotEqual(exit, ConfigBuilder.runningFingerprint(own, selected: "Exit", options: TunnelOptions()))
        library.subscriptions[1].nodes[0].outbound["server_port"] = 8443
        XCTAssertNotEqual(fingerprint("Exit"), exit)
        XCTAssertEqual(fingerprint("Plain"), plain)
    }

    /// By these the app sees whether the running tunnel has to be told: a chain of a server it does not run is nothing to it.
    func testOnlyTheChainsTheTunnelRuns() throws {
        let library = try library(), own = library.subscriptions[0]
        let exit = Key(subscription: 1, server: "Exit"), plain = Key(subscription: 1, server: "Plain")
        let both = chains([(exit, near), (plain, near)])
        func servers(_ selected: String?, _ options: TunnelOptions = TunnelOptions()) -> [String] {
            library.chained(options, on: own, selected: selected, by: both).chains.map(\.server).sorted()
        }
        XCTAssertEqual(servers(nil), ["Exit", "Plain"])
        XCTAssertEqual(servers("Exit"), ["Exit"])
        XCTAssertEqual(servers("Udp"), [])
        // The server of a rule runs beside any other.
        var options = TunnelOptions()
        options.rules = [RoutingRule("far.example", .proxy, via: plain)]
        options.ruleServers = library.servers(for: options.rules)
        XCTAssertEqual(servers("Udp", options), ["rule:1:Plain"])
        // It is the same configuration either way.
        XCTAssertEqual(ConfigBuilder.runningFingerprint(own, selected: "Exit", options: library.chained(TunnelOptions(), on: own, selected: "Exit", by: both)),
                       ConfigBuilder.runningFingerprint(own, selected: "Exit", options: library.chained(TunnelOptions(), on: own, by: both)))
    }

    func testDeletedServersTakeTheirChainsAlong() {
        let exit = Key(subscription: 1, server: "Exit"), plain = Key(subscription: 1, server: "Plain")
        var both = chains([(exit, near), (plain, near)])
        XCTAssertEqual(both.servers, [exit, plain])
        both.forget { $0 == exit }
        XCTAssertEqual(both.servers, [plain])
        // The first server is deleted: the one behind it must not go by itself all of a sudden.
        both.forget { $0 == near }
        XCTAssertEqual(both[plain], near)
    }

    func testWhyAServerCannotBeUsed() throws {
        var library = try library()
        let exit = Key(subscription: 1, server: "Exit"), gone = Key(subscription: 2, server: "Far")
        XCTAssertNil(library.problem(of: exit, by: ServerChains()))
        XCTAssertNil(library.problem(of: exit, by: chains([(exit, near)])))
        XCTAssertEqual(library.problem(of: exit, by: chains([(exit, gone)])), .gone)
        XCTAssertEqual(library.problem(of: exit, by: chains([(exit, Key(subscription: 9, server: "Near"))])), .gone)
        XCTAssertNil(library.problem(of: Key(subscription: 1, server: "Far"), by: chains([(Key(subscription: 1, server: "Far"), near)])))
        library.subscriptions[1].nodes[0].outbound["type"] = nil
        XCTAssertEqual(library.problem(of: exit, by: chains([(exit, near)])), .broken)
        // As the app says it: which server, and where to change it.
        for problem in [ServerChains.Problem.gone, .broken, .unfit] {
            XCTAssertEqual(problem.error("Exit").message.components(separatedBy: "Exit").count, 3)
        }
    }

    /// A way past everything that a subscription wrote into its server.
    func testAServerSentPastTheVPNByItsSubscription() throws {
        var library = try library()
        library.subscriptions[0].nodes[0].outbound["detour"] = "direct"
        assertGoesThrough("first:2:Near", "Exit", try config(library, "Exit", chains([(Key(subscription: 1, server: "Exit"), near)])))
    }
}
