@testable import TunnelCore
import XCTest

/// «Автовыбор» with the app closed: which servers the tunnel is given to go over to, and how they stand in its configuration.
final class AutoStandbysTests: XCTestCase {
    private typealias Key = AutoChoice.Key

    private func tcp(_ name: String, port: Int = 443) throws -> ParsedNode {
        try ShareLink.parse("vless://00000000-0000-4000-8000-000000000001@\(name).example.com:\(port)?security=tls&type=tcp#\(name)")
    }

    private func udp(_ name: String) throws -> ParsedNode { try ShareLink.parse("hysteria2://secret@\(name).example.com:443?sni=\(name).example.com#\(name)") }

    private func subscription(_ id: Int64, _ nodes: [ParsedNode]) -> Subscription { Subscription(id: id, name: "S\(id)", nodes: NodeAssembler.assemble(nodes)) }

    /// A provider's group of two, as an Xray balancer becomes one.
    private func group(_ name: String) throws -> ServerNode {
        let parts = NodeAssembler.assemble([try tcp(name + "-1"), try udp(name + "-2")])
        return ServerNode(id: name, name: name, outbound: ["type": "urltest", "tag": .string(name), "outbounds": JSONValue(parts.map(\.id))], members: parts.map(\.outbound))
    }

    private func library(_ subscriptions: [Subscription], on key: Key? = nil) -> Library {
        var library = Library(subscriptions: subscriptions)
        if let key { library.select(node: key.server, in: key.subscription) }
        return library
    }

    private func standbys(_ library: Library, _ choice: AutoChoice = AutoChoice(), rules: [RuleGroup] = [], _ known: (Key) -> ProbeResult? = { _ in nil }) -> [ServerNode] {
        library.standbys(of: choice, for: options(library, rules), rules: rules, known: known)
    }

    private func options(_ library: Library, _ rules: [RuleGroup] = []) -> TunnelOptions {
        var options = TunnelOptions()
        guard let subscription = library.activeSubscription else { return options }
        options.rules = RuleGroup.flatten(rules, subscription: subscription.id, selected: library.selectedNodeID(in: subscription),
                                          servers: subscription.nodes.map(\.id), keepsOwn: true)
        options.ruleServers = library.servers(for: options.rules)
        return options
    }

    private func build(_ library: Library, _ choice: AutoChoice = AutoChoice(), rules: [RuleGroup] = [], _ known: (Key) -> ProbeResult? = { _ in nil }) throws -> JSONValue {
        let subscription = try XCTUnwrap(library.activeSubscription), selected = library.selectedNodeID(in: subscription)
        var options = options(library, rules)
        options.standbys = library.standbys(of: choice, for: options, rules: rules, known: known)
        options.standbysSearch = choice.search
        return try ConfigBuilder.build(subscription: ConfigBuilder.tunnelSubscription(subscription, selected: selected, options: options), selected: selected, options: options)
    }

    private func tags(_ config: JSONValue) -> [String] { (config["outbounds"]?.arrayValue ?? []).compactMap { $0["tag"]?.stringValue } }

    // MARK: Which ones

    func testTheLikeliestStandBy() throws {
        let one = subscription(1, try ["a", "b", "c"].map { try tcp($0) }), two = subscription(2, try ["f", "d", "e"].map { try tcp($0) })
        let pings: [Key: ProbeResult] = [Key(subscription: 1, server: "b"): .delay(90), Key(subscription: 2, server: "d"): .delay(40),
                                         Key(subscription: 2, server: "f"): .failed(.timeout)]
        let library = library([one, two], on: Key(subscription: 1, server: "a"))
        // One of each subscription first, then those nobody has tested, last the one that was silent.
        XCTAssertEqual(standbys(library) { pings[$0] }.map(\.id), ["rule:2:d", "rule:1:b", "rule:1:c", "rule:2:e", "rule:2:f"])
        // Only those that take part.
        var choice = AutoChoice()
        choice.set(false, for: 1)
        choice.pick(false, ["e"], in: 2)
        XCTAssertEqual(standbys(library, choice) { pings[$0] }.map(\.id), ["rule:2:d", "rule:2:f"])
        choice.set(false, for: 2)
        XCTAssertTrue(standbys(library, choice) { pings[$0] }.isEmpty)
    }

    func testNoMoreThanTen() throws {
        let many = subscription(1, try (0 ..< 40).map { try tcp("s\($0)") })
        let ids = standbys(library([many])) { .delay(100 - (Int($0.server.dropFirst()) ?? 0)) }.map(\.id)
        XCTAssertEqual(ids, (30 ..< 40).reversed().map { "rule:1:s\($0)" })
    }

    func testBothKindsStandBy() throws {
        // The thirty fastest go over TCP: three places are held for UDP, for a network that spoils the former.
        let many = subscription(1, try (0 ..< 30).map { try tcp("t\($0)") } + (0 ..< 5).map { try udp("u\($0)") })
        let library = library([many])
        func delay(_ key: Key) -> ProbeResult { .delay((key.server.hasPrefix("t") ? 0 : 1000) + (Int(key.server.dropFirst()) ?? 0) + 1) }
        XCTAssertEqual(standbys(library) { delay($0) }.map(\.id), (1 ... 7).map { "rule:1:t\($0)" } + (0 ..< 3).map { "rule:1:u\($0)" })
        // Not for such as did not answer: this network may be the one without UDP.
        XCTAssertEqual(standbys(library) { $0.server.hasPrefix("u") ? .failed(.timeout) : delay($0) }.map(\.id), (1 ... 10).map { "rule:1:t\($0)" })
    }

    func testTheOtherPartsOfAGroupComeFirst() throws {
        let one = Subscription(id: 1, name: "S1", nodes: [try group("EE"), try group("DE")] + NodeAssembler.assemble([try tcp("x")]))
        let library = library([one], on: Key(subscription: 1, server: "EE"))
        let known: (Key) -> ProbeResult? = { $0.server == "x" ? .delay(10) : .delay(50) }
        // Its own two; the fastest; the first of the other group; its second one, as there is room.
        let nodes = standbys(library) { known($0) }
        XCTAssertEqual(nodes.map(\.id), ["rule:1:EE-1", "rule:1:EE-2", "rule:1:x", "rule:1:DE-1", "rule:1:DE-2"])
        XCTAssertFalse(nodes.contains(where: \.isGroup))
        let config = try build(library) { known($0) }
        let proxy = try XCTUnwrap(config["outbounds"]?.arrayValue?.first)
        XCTAssertEqual(proxy["outbounds"]?.stringList, ["rule:1:EE"] + nodes.map(\.id))
        XCTAssertEqual(proxy["near"]?.intValue, 2)
        // The parts are written once, the other group itself not at all.
        XCTAssertEqual(tags(config), ["proxy", "rule:1:EE", "rule:1:EE-1", "rule:1:EE-2", "rule:1:x", "rule:1:DE-1", "rule:1:DE-2", "direct"])
        XCTAssertEqual(library.server(ofRoute: "rule:1:DE-2")?.node.id, "DE")
        // What the tunnel goes over to is found as the server the list shows, and one of its own is the same server.
        XCTAssertEqual(library.server(ofRoute: "rule:1:EE-1")?.node.id, "EE")
    }

    func testTheSameServerDoesNotStandByTwice() throws {
        // A group of one is that one; a namesake at another address is another server.
        let leaf = NodeAssembler.assemble([try tcp("a")])[0]
        let wrapped = ServerNode(id: "A", name: "A", outbound: ["type": "selector", "tag": "A", "outbounds": ["a"]], members: [leaf.outbound])
        let one = Subscription(id: 1, name: "S1", nodes: [wrapped])
        let two = subscription(2, [try tcp("a"), try tcp("a", port: 8443), try tcp("b")])
        XCTAssertEqual(standbys(library([one, two])).map(\.id), ["rule:2:a (2)", "rule:2:b"])
        XCTAssertEqual(standbys(library([one, two], on: Key(subscription: 2, server: "b"))).map(\.id), ["rule:1:A", "rule:2:a (2)"])
    }

    func testWhatStaysOut() throws {
        let wireguard = try ShareLink.parse("wireguard://YAnz5TF%2BlXXJte14tji3zlMNq%2BhfU2dGEv6qXQYQY1o%3D@w.example.com:51820?publickey=bmXOC%2BF1FxEMF9dyiK2H5%2F1SUtzH0JuVo51h2wPfgyo%3D&address=10.0.0.2%2F32#w")
        let grpc = try ShareLink.parse("vless://00000000-0000-4000-8000-000000000001@g.example.com:443?security=reality&type=grpc&serviceName=s&sni=example.com&fp=chrome&pbk=bmXOC-F1FxEMF9dyiK2H5_1SUtzH0JuVo51h2wPfgyo&sid=01#g")
        let one = subscription(1, [try tcp("a"), wireguard, grpc])
        // WireGuard keeps timers, and Xray-core is not started for one that may never be needed.
        XCTAssertTrue(standbys(library([one])).isEmpty)
        // It runs already: they may as well stand by.
        let two = subscription(2, [grpc])
        let library = library([two, one])
        XCTAssertEqual(standbys(library).map(\.id), ["rule:1:a"])
        let other = subscription(3, [try ShareLink.parse("vless://00000000-0000-4000-8000-000000000001@h.example.com:443?security=reality&type=grpc&serviceName=s&sni=example.com&fp=chrome&pbk=bmXOC-F1FxEMF9dyiK2H5_1SUtzH0JuVo51h2wPfgyo&sid=01#h")])
        let both = self.library([two, other])
        XCTAssertEqual(standbys(both).map(\.id), ["rule:3:h"])
        var options = options(both)
        options.standbys = standbys(both)
        let made = try ConfigBuilder.tunnel(subscription: two, selected: nil, options: options)
        // Each has its own door into the one Xray-core.
        let doors = (made.config["outbounds"]?.arrayValue ?? []).filter { $0["type"]?.stringValue == XrayBacked.localType }.compactMap { $0["inbound"]?.stringValue }
        XCTAssertEqual(doors, ["in0", "in1"])
        XCTAssertEqual(made.xray?.at("routing", "rules")?.arrayValue?.compactMap { $0["inboundTag"]?.stringList.first }, doors)
        // Without the other the runtime is as if it had never been there.
        let without = AutoStandbys.without(nil, config: made.config, xray: made.xray)
        XCTAssertEqual(without.xray, ConfigBuilder.xrayRuntime(subscription: two))
    }

    // MARK: The rules

    func testOnlyWhereTheSameRulesHold() throws {
        let one = subscription(1, try ["a", "b"].map { try tcp($0) }), two = subscription(2, try ["c", "d"].map { try tcp($0) })
        let library = library([one, two])
        XCTAssertEqual(standbys(library).count, 3)
        // A rule of the first subscription alone does not hold on a server of the second.
        let mine = RuleGroup(id: "r", name: "r", entries: ["site.example"], target: .direct, scope: .subscriptions([1]))
        XCTAssertEqual(standbys(library, rules: [mine]).map(\.id), ["rule:1:b"])
    }

    func testARuleKeepsItsServer() throws {
        let one = subscription(1, try ["a", "b"].map { try tcp($0) })
        let library = library([one])
        // Through the very server the connection is on.
        let rule = RuleGroup(id: "r", name: "r", entries: ["site.example"], target: .proxy, via: Key(subscription: 1, server: "a"))
        XCTAssertEqual(standbys(library, rules: [rule]).map(\.id), ["rule:1:b"])
        let config = try build(library, rules: [rule])
        XCTAssertEqual(AutoStandbys.servers(in: config), ["rule:1:a", "rule:1:b"])
        let way = config.at("route", "rules")?.arrayValue?.first { $0["domain_suffix"]?.stringList == ["site.example"] && $0["outbound"] != nil }
        XCTAssertEqual(way?["outbound"]?.stringValue, "rule:1:a")
        XCTAssertEqual(tags(config), ["proxy", "rule:1:a", "rule:1:b", "direct"])
        // After it has gone over, the rule still leads to its own server, and with the app's own configuration too.
        XCTAssertEqual(try XCTUnwrap(AutoStandbys.moved(to: "rule:1:b", in: config))["route"], config["route"])
        XCTAssertEqual(try build(self.library([one], on: Key(subscription: 1, server: "b")), rules: [rule])["route"], config["route"])
        // Without «Автовыбор» it goes with everything else, as before.
        XCTAssertNil(RuleGroup.flatten([rule], subscription: 1, selected: "a", servers: ["a", "b"])[0].via)
    }

    // MARK: The configuration

    func testTheGroup() throws {
        let one = subscription(1, try ["a", "b"].map { try tcp($0) }), two = subscription(2, [try tcp("a", port: 8443)])
        let library = library([one, two], on: Key(subscription: 1, server: "b"))
        var choice = AutoChoice()
        let config = try build(library, choice)
        let group: JSONValue = ["type": "pt-auto", "tag": "proxy", "outbounds": ["rule:1:b", "rule:1:a", "rule:2:a"],
                                "url": "https://www.gstatic.com/generate_204", "interval": "10m"]
        XCTAssertEqual(config["outbounds"]?.arrayValue?.first, group)
        // Every connection goes through it: the sites and the names.
        XCTAssertEqual(config.at("route", "final")?.stringValue, "proxy")
        XCTAssertTrue(config.at("dns", "servers")?.arrayValue?.contains { $0["detour"]?.stringValue == "proxy" } == true)
        choice.switching = .faster
        XCTAssertEqual(try build(library, choice)["outbounds"]?.arrayValue?.first?["faster"], true)
        XCTAssertEqual(try build(library, choice)["outbounds"]?.arrayValue?.first?["search"], "10m")
        choice.interval = 120
        XCTAssertEqual(try build(library, choice)["outbounds"]?.arrayValue?.first?["search"], "120m")
        // None stands by: a selector under the servers' own names, as without «Автовыбор».
        choice.set(false, for: 1)
        choice.set(false, for: 2)
        let alone = try build(library, choice)
        XCTAssertEqual(alone["outbounds"]?.arrayValue?.first?["type"]?.stringValue, "selector")
        XCTAssertEqual(tags(alone), ["proxy", "b", "direct"])
    }

    func testABrokenOneDoesNotStopTheVPN() throws {
        let one = subscription(1, try ["a", "b"].map { try tcp($0) })
        var options = TunnelOptions()
        options.standbys = [ServerNode(id: "rule:1:x", name: "x", outbound: ["type": "vless"]),
                            ServerNode(id: "rule:1:y", name: "y", outbound: ["type": "urltest", "tag": "rule:1:y", "outbounds": ["nobody"]])]
        let config = try ConfigBuilder.build(subscription: one, selected: "a", options: options)
        XCTAssertEqual(config["outbounds"]?.arrayValue?.first?["type"]?.stringValue, "selector")
        XCTAssertEqual(config["outbounds"]?.arrayValue?.first?["default"]?.stringValue, "rule:1:a")
    }

    func testGoneOver() throws {
        let one = subscription(1, try ["a", "b", "c"].map { try tcp($0) })
        let config = try build(library([one]))
        XCTAssertEqual(AutoStandbys.servers(in: config), ["rule:1:a", "rule:1:b", "rule:1:c"])
        let next = try XCTUnwrap(AutoStandbys.moved(to: "rule:1:b", in: config))
        XCTAssertEqual(AutoStandbys.servers(in: next), ["rule:1:b", "rule:1:c", "rule:1:a"])
        XCTAssertEqual(Set(tags(next)), Set(tags(config)))
        XCTAssertEqual(AutoStandbys.moved(to: "rule:1:a", in: config), config)
        XCTAssertNil(AutoStandbys.moved(to: "rule:1:z", in: config))
        XCTAssertEqual(AutoStandbys.servers(in: ["outbounds": []]), [])
    }

    func testTheCoreTurnsSomeDown() throws {
        let one = Subscription(id: 1, name: "S1", nodes: [try group("EE"), try group("DE")] + NodeAssembler.assemble([try tcp("x")]))
        let library = library([one])
        let config = try build(library)
        XCTAssertEqual(AutoStandbys.servers(in: config), ["rule:1:EE", "rule:1:EE-1", "rule:1:EE-2", "rule:1:DE-1", "rule:1:x", "rule:1:DE-2"])
        let place = try XCTUnwrap(tags(config).firstIndex(of: "rule:1:x"))
        XCTAssertEqual(AutoStandbys.refused(by: "initialize outbound[\(place)]: invalid public_key", in: config), "rule:1:x")
        XCTAssertEqual(AutoStandbys.refused(by: "decode config: outbounds[\(place)].tls: unknown field", in: config), "rule:1:x")
        // The one in use, or no server at all: nothing to leave out.
        XCTAssertNil(AutoStandbys.refused(by: "initialize outbound[1]: invalid public_key", in: config))
        XCTAssertNil(AutoStandbys.refused(by: "initialize outbound[99]: invalid public_key", in: config))
        XCTAssertNil(AutoStandbys.refused(by: "start inbound/tun[tun-in]: no buffer space", in: config))

        let some = AutoStandbys.without(["rule:1:x", "rule:1:EE-1"], config: config, xray: nil).config
        XCTAssertEqual(AutoStandbys.servers(in: some), ["rule:1:EE", "rule:1:EE-2", "rule:1:DE-1", "rule:1:DE-2"])
        XCTAssertEqual(some["outbounds"]?.arrayValue?.first?["near"]?.intValue, 1)
        // The group in use keeps all its own.
        XCTAssertEqual(tags(some), ["proxy", "rule:1:EE", "rule:1:EE-1", "rule:1:EE-2", "rule:1:DE-1", "rule:1:DE-2", "direct"])
        let none = AutoStandbys.without(nil, config: config, xray: nil).config
        XCTAssertEqual(tags(none), ["proxy", "rule:1:EE", "rule:1:EE-1", "rule:1:EE-2", "direct"])
        XCTAssertEqual(none["outbounds"]?.arrayValue?.first, ConfigBuilder.selector(["rule:1:EE"], chosen: "rule:1:EE"))
        XCTAssertEqual(none["route"], config["route"])
        // With no group there is nothing to do.
        XCTAssertEqual(AutoStandbys.without(nil, config: none, xray: nil).config, none)
    }

    /// The VPN starts whatever is wrong with those that stand by.
    func testStartsWithoutThoseTurnedDown() throws {
        let config = try build(library([subscription(1, try ["a", "b", "c", "d", "e", "f"].map { try tcp($0) })]))
        struct Refusal: LocalizedError {
            let errorDescription: String?
        }
        /// A core that takes no server of these; the group itself, too, when it does not know its kind.
        func start(but bad: Set<String>, knowsGroup: Bool = true, words: ((Int) -> String)? = nil) throws -> (left: [String], runs: [String], tries: Int) {
            var runs: [String] = [], tries = 0
            let left = try AutoStandbys.start(config, xray: nil) { config, _ in
                tries += 1
                let all = self.tags(config)
                if !knowsGroup, config["outbounds"]?.arrayValue?.first?["type"]?.stringValue == "pt-auto" {
                    throw Refusal(errorDescription: "decode config: outbounds[0]: unknown outbound type: pt-auto")
                }
                if let place = all.firstIndex(where: bad.contains) {
                    throw Refusal(errorDescription: words?(place) ?? "create service: initialize outbound[\(place)]: invalid public_key")
                }
                runs = AutoStandbys.servers(in: config)
            }
            return (left, runs, tries)
        }
        XCTAssertTrue(try start(but: []) == ([], ["rule:1:a", "rule:1:b", "rule:1:c", "rule:1:d", "rule:1:e", "rule:1:f"], 1))
        XCTAssertTrue(try start(but: ["rule:1:c", "rule:1:e"]) == (["rule:1:c", "rule:1:e"], ["rule:1:a", "rule:1:b", "rule:1:d", "rule:1:f"], 3))
        let others = ["rule:1:b", "rule:1:c", "rule:1:d", "rule:1:e", "rule:1:f"]
        XCTAssertTrue(try start(but: Set(others)) == (others, [], 5))
        // It does not say which: without any at once.
        XCTAssertTrue(try start(but: ["rule:1:c"]) { _ in "start service: no buffer space" } == (others, [], 2))
        XCTAssertTrue(try start(but: [], knowsGroup: false) == (others, [], 2))
        // The one in use itself.
        XCTAssertThrowsError(try start(but: ["rule:1:a"])) { XCTAssertEqual($0.localizedDescription, "create service: initialize outbound[1]: invalid public_key") }
    }

    // MARK: Gone over by itself

    func testTheNextStartBeginsWithTheLast() throws {
        let one = subscription(1, try ["a", "b", "c"].map { try tcp($0) })
        let config = try build(library([one]))
        var moves = AutoMoves([.init(from: "rule:1:a", to: "rule:1:b", silent: true)])
        XCTAssertEqual(moves.applied(to: config).map(AutoStandbys.servers), ["rule:1:b", "rule:1:c", "rule:1:a"])
        moves.add(.init(from: "rule:1:b", to: "rule:1:c", silent: true))
        XCTAssertEqual(moves.applied(to: config).map(AutoStandbys.servers), ["rule:1:c", "rule:1:b", "rule:1:a"])
        // The app has taken note of the first one meanwhile, and stored a configuration on it.
        let noted = try build(library([one], on: Key(subscription: 1, server: "b")))
        XCTAssertEqual(moves.applied(to: noted).map { AutoStandbys.servers(in: $0).first }, "rule:1:c")
        // Another server was chosen, or the last is there no more, or nobody stands by.
        let two = subscription(2, [try tcp("d")])
        XCTAssertNil(moves.applied(to: try build(library([one, two], on: Key(subscription: 2, server: "d")))))
        XCTAssertNil(moves.applied(to: try build(library([subscription(1, try ["a", "b"].map { try tcp($0) })]))))
        XCTAssertNil(moves.applied(to: AutoStandbys.without(nil, config: config, xray: nil).config))
        // There and back again.
        moves.add(.init(from: "rule:1:c", to: "rule:1:a", silent: false))
        XCTAssertEqual(moves.applied(to: config), config)
    }

    /// The tunnel is not disturbed without need.
    func testWhenTheTunnelLoadsOthers() throws {
        typealias Given = AutoStandbys.Given
        let one = subscription(1, try ["a", "b", "c", "d"].map { try tcp($0) })
        var choice = AutoChoice()
        let all = try XCTUnwrap(AutoStandbys.given(in: try build(library([one]), choice)))
        XCTAssertEqual(all, Given(servers: ["rule:1:a", "rule:1:b", "rule:1:c", "rule:1:d"], faster: false, search: nil))
        choice.interval = 30
        XCTAssertEqual(all, AutoStandbys.given(in: try build(library([one]), choice)))
        choice.switching = .faster
        let faster = try XCTUnwrap(AutoStandbys.given(in: try build(library([one]), choice)))
        XCTAssertEqual(faster, Given(servers: all.servers, faster: true, search: "30m"))
        choice.interval = 5
        let sooner = try XCTUnwrap(AutoStandbys.given(in: try build(library([one]), choice)))
        XCTAssertNil(AutoStandbys.given(in: AutoStandbys.without(nil, config: try build(library([one])), xray: nil).config))

        let any: (String) -> Bool = { _ in true }
        XCTAssertFalse(Given.isOver(nil, next: nil, takesPart: any))
        XCTAssertFalse(Given.isOver(all, next: all, takesPart: any))
        XCTAssertTrue(Given.isOver(nil, next: all, takesPart: any))
        XCTAssertTrue(Given.isOver(all, next: nil, takesPart: any))
        XCTAssertTrue(Given.isOver(all, next: faster, takesPart: any))
        XCTAssertTrue(Given.isOver(faster, next: sooner, takesPart: any))
        XCTAssertFalse(Given.isOver(sooner, next: sooner, takesPart: any))
        // Others are likelier now, or fewer: as long as those it has take part, it stays.
        XCTAssertFalse(Given.isOver(all, next: Given(servers: ["rule:1:a", "rule:2:x", "rule:2:y", "rule:2:z"], faster: false, search: nil), takesPart: any))
        XCTAssertFalse(Given.isOver(all, next: Given(servers: ["rule:1:a", "rule:1:b"], faster: false, search: nil), takesPart: any))
        XCTAssertTrue(Given.isOver(all, next: Given(servers: ["rule:1:a", "rule:1:b", "rule:1:c"], faster: false, search: nil)) { $0 != "rule:1:d" })
        // The one in use may be out itself: that is another matter.
        XCTAssertFalse(Given.isOver(all, next: all) { $0 != "rule:1:a" })
        // There were too few.
        XCTAssertTrue(Given.isOver(Given(servers: ["rule:1:a", "rule:1:b"], faster: false, search: nil), next: all, takesPart: any))
    }

    func testMovesAreKept() throws {
        var moves = AutoMoves([.init(from: "a", to: "b", date: Date(timeIntervalSince1970: 1), silent: true)])
        moves.add(.init(from: "b", to: "c", date: Date(timeIntervalSince1970: 2), silent: false))
        XCTAssertEqual(AutoMoves.decode(moves.encoded()), moves)
        // Those of another tunnel do not go on from here.
        moves.add(.init(from: "x", to: "y", silent: true))
        XCTAssertEqual(moves.moves.map(\.from), ["x"])
        for _ in 0 ..< 50 {
            moves.add(.init(from: "y", to: "x", silent: true))
            moves.add(.init(from: "x", to: "y", silent: true))
        }
        XCTAssertLessThanOrEqual(moves.moves.count, 12)
        XCTAssertEqual(moves.moves.last?.to, "y")
        XCTAssertNil(AutoMoves.decode(nil))
        XCTAssertNil(AutoMoves.decode(Data("{}".utf8)))
        XCTAssertNil(AutoMoves.decode(AutoMoves([]).encoded()))
    }

    func testAServerOfTheRulesMayStandByToo() throws {
        let one = subscription(1, try ["a", "b"].map { try tcp($0) })
        let rule = RuleGroup(id: "r", name: "r", entries: ["site.example"], target: .proxy, via: Key(subscription: 1, server: "b"))
        let config = try build(library([one]), rules: [rule])
        XCTAssertEqual(tags(config), ["proxy", "rule:1:a", "rule:1:b", "direct"])
        XCTAssertEqual(AutoStandbys.servers(in: config), ["rule:1:a", "rule:1:b"])
        // It stays for the rule when nobody stands by any more.
        XCTAssertEqual(tags(AutoStandbys.without(nil, config: config, xray: nil).config), ["proxy", "rule:1:a", "rule:1:b", "direct"])
        // The rule's closing does not take it from the group.
        let closed = RuleServers.closing(["rule:1:b"], config: config, xray: nil).config
        XCTAssertEqual(tags(closed), ["proxy", "rule:1:a", "rule:1:b", "direct"])
    }
}
