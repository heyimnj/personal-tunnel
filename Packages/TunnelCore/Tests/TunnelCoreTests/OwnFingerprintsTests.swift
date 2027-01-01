@testable import TunnelCore
import XCTest

/// 5.0 beta 9 (the owner, 31.12): a TLS fingerprint for one server, chosen in its «Редактировать».
final class OwnFingerprintsTests: XCTestCase {
    private typealias Key = RuleGroup.ServerKey
    private let uuid = "11111111-2222-3333-4444-555555555555"
    private let key = "jNXHt1yRo0vDuchQlIP6Z0ZvjT3KtzVI-T4E7RoLJS0"

    private func nodes(_ links: String...) throws -> [ServerNode] { NodeAssembler.assemble(try links.map(ShareLink.parse)) }

    /// A provider's group as the owner has it: VLESS with REALITY, VLESS with TLS and Hysteria 2.
    private func group(_ name: String) throws -> ServerNode {
        let parts = try nodes("vless://\(uuid)@one.example:443?security=reality&pbk=\(key)&fp=firefox&sni=b.example#1", "vless://\(uuid)@two.example:443?security=tls&fp=edge#2",
                              "hysteria2://secret@three.example:443?sni=three.example#3")
        return ServerNode(id: name, name: name, outbound: ["type": "urltest", "tag": .string(name), "outbounds": JSONValue(parts.map { "\(name) · \($0.id)" })], members: parts.map { part in
            var object = part.outbound
            object["tag"] = .string("\(name) · \(part.id)")
            return object
        })
    }

    private func own(_ choices: (Key, String)...) -> OwnFingerprints {
        var own = OwnFingerprints()
        for (server, fingerprint) in choices { own[server] = fingerprint }
        return own
    }

    /// The fingerprint of everything in a configuration, by its tag; «» for TLS without one.
    private func fingerprints(_ config: JSONValue) -> [String: String] {
        (config["outbounds"]?.arrayValue ?? []).reduce(into: [:]) { result, object in
            guard let tag = object["tag"]?.stringValue, object["tls"] != nil else { return }
            result[tag] = object.at("tls", "utls", "fingerprint")?.stringValue ?? ""
        }
    }

    func testChoices() throws {
        let server = Key(subscription: 1, server: "Exit"), other = Key(subscription: 2, server: "Exit")
        var own = own((server, "chrome"), (server, "safari"), (other, "edge"))
        XCTAssertEqual(own.choices.count, 2)
        XCTAssertEqual([own[server], own[other], own[Key(subscription: 1, server: "Near")]], ["safari", "edge", nil])
        XCTAssertEqual(try JSONDecoder().decode(OwnFingerprints.self, from: JSONEncoder().encode(own)), own)
        own.forget { $0.subscription == 2 }
        XCTAssertNil(own[other])
        own[server] = nil
        XCTAssertTrue(own.isEmpty)
    }

    func testStrongerThanTheCommonOne() throws {
        let subscription = Subscription(id: 1, name: "one", nodes: try nodes("vless://\(uuid)@a.example:443?security=tls&fp=chrome#A", "trojan://pass@b.example:443?security=tls#B"))
        var options = TunnelOptions()
        XCTAssertEqual(fingerprints(try ConfigBuilder.build(subscription: subscription, selected: "A", options: options)), ["A": "chrome", "B": ""])
        options.ownFingerprints = own((Key(subscription: 1, server: "A"), "safari"), (Key(subscription: 2, server: "B"), "edge"))
        XCTAssertEqual(fingerprints(try ConfigBuilder.build(subscription: subscription, selected: "A", options: options)), ["A": "safari", "B": ""])
        options.tlsFingerprint = "firefox"
        XCTAssertEqual(fingerprints(try ConfigBuilder.build(subscription: subscription, selected: "A", options: options)), ["A": "safari", "B": "firefox"])
        // The app's tests go out the same way as the tunnel.
        XCTAssertEqual(fingerprints(try ConfigBuilder.probe(subscription: subscription, options: options)), ["A": "safari", "B": "firefox"])
        // TLS as the core itself makes it, though there is a common one.
        options.ownFingerprints = own((Key(subscription: 1, server: "A"), CommonFingerprint.none))
        XCTAssertEqual(fingerprints(try ConfigBuilder.build(subscription: subscription, selected: "A", options: options)), ["A": "", "B": "firefox"])
        // One no core knows would keep the VPN from starting.
        options.ownFingerprints = own((Key(subscription: 1, server: "A"), "netscape"))
        XCTAssertEqual(fingerprints(try ConfigBuilder.build(subscription: subscription, selected: "A", options: options))["A"], "chrome")
    }

    func testEveryPartOfAGroup() throws {
        let subscription = Subscription(id: 1, name: "one", nodes: [try group("Group"), try group("Other")])
        var options = TunnelOptions()
        options.ownFingerprints = own((Key(subscription: 1, server: "Group"), "ios"))
        let config = try ConfigBuilder.build(subscription: subscription, selected: "Group", options: options)
        // REALITY stays on what it understands, Hysteria 2 has none.
        XCTAssertEqual(fingerprints(config), ["Group · 1": "chrome", "Group · 2": "ios", "Group · 3": "", "Other · 1": "firefox", "Other · 2": "edge", "Other · 3": ""])
        options.ownFingerprints = own((Key(subscription: 1, server: "Group"), "safari"))
        XCTAssertEqual(fingerprints(try ConfigBuilder.build(subscription: subscription, selected: "Group", options: options)),
                       ["Group · 1": "safari", "Group · 2": "safari", "Group · 3": "", "Other · 1": "firefox", "Other · 2": "edge", "Other · 3": ""])
        XCTAssertNil((config["outbounds"]?.arrayValue ?? []).first { $0["tag"]?.stringValue == "Group · 3" }?.at("tls", "utls"))
    }

    /// 1.x: a group made of servers that stand in the list by themselves, and one that shares a part with another.
    func testAServerInTwoPlaces() throws {
        var servers = try nodes("vless://\(uuid)@a.example:443?security=tls&fp=chrome#A", "vless://\(uuid)@b.example:443?security=tls&fp=chrome#B")
        let shared = try nodes("trojan://pass@c.example:443?security=tls#C")[0].outbound
        for name in ["Near", "Far"] {
            servers.append(ServerNode(id: name, name: name, outbound: ["type": "urltest", "tag": .string(name), "outbounds": ["A", "B", "C"]], members: [shared]))
        }
        let subscription = Subscription(id: 1, name: "one", nodes: servers)
        var options = TunnelOptions()
        options.ownFingerprints = own((Key(subscription: 1, server: "Near"), "safari"), (Key(subscription: 1, server: "Far"), "edge"), (Key(subscription: 1, server: "B"), "firefox"))
        XCTAssertEqual(fingerprints(try ConfigBuilder.build(subscription: subscription, selected: "Near", options: options)), ["A": "safari", "B": "firefox", "C": "safari"])
        // Alone in the tunnel, the other group has its own.
        let running = ConfigBuilder.tunnelSubscription(subscription, selected: "Far", options: options)
        XCTAssertEqual(fingerprints(try ConfigBuilder.build(subscription: running, selected: "Far", options: options)), ["A": "edge", "B": "firefox", "C": "edge"])
    }

    /// In a rule, in front of another server and standing by, a server has other tags and the same fingerprint.
    func testWhereverTheServerIs() throws {
        var library = Library(subscriptions: [Subscription(id: 1, name: "one", nodes: try nodes("vless://\(uuid)@a.example:443?security=tls&fp=chrome#A", "vless://\(uuid)@b.example:443?security=tls&fp=chrome#B")),
                                              Subscription(id: 2, name: "two", nodes: [try group("A")])])
        library.select(node: "A", in: 1)
        let far = Key(subscription: 2, server: "A"), near = Key(subscription: 1, server: "B")
        var options = TunnelOptions()
        options.rules = [RoutingRule("far.example", .proxy, via: far)]
        options.ruleServers = library.servers(for: options.rules)
        options.ownFingerprints = own((far, "edge"), (near, "safari"))
        var chains = ServerChains()
        chains[Key(subscription: 1, server: "A")] = near
        options = library.chained(options, on: library.subscriptions[0], selected: "A", by: chains)
        let running = ConfigBuilder.tunnelSubscription(library.subscriptions[0], selected: "A", options: options)
        let parts = ["rule:2:A · 1": "chrome", "rule:2:A · 2": "edge", "rule:2:A · 3": ""]
        XCTAssertEqual(fingerprints(try ConfigBuilder.build(subscription: running, selected: "A", options: options)), parts.merging(["A": "chrome", "first:1:B": "safari"]) { $1 })
        // «Автовыбор»: the one in use has such a tag as well.
        options.chains = []
        options.ruleServers = []
        options.rules = []
        options.standbys = library.servers(for: [RoutingRule("far.example", .proxy, via: far)])
        options.ownFingerprints[Key(subscription: 1, server: "A")] = "firefox"
        XCTAssertEqual(fingerprints(try ConfigBuilder.build(subscription: running, selected: "A", options: options)), parts.merging(["rule:1:A": "firefox"]) { $1 })
    }

    /// Two servers of Xray-core's, one with TLS and one with REALITY.
    private func xray() throws -> Subscription {
        let list = #"""
        [{"remarks": "A", "outbounds": [{"tag": "proxy", "protocol": "vless", "settings": {"vnext": [{"address": "a.example", "port": 443, "users": [{"id": "\#(uuid)", "encryption": "none"}]}]},
          "streamSettings": {"network": "xhttp", "security": "tls", "tlsSettings": {"serverName": "a.example"}, "xhttpSettings": {"path": "/x"},
            "finalmask": {"tcp": [{"type": "header-custom", "settings": {"clients": [[{"packet": [1, 2, 3]}]], "servers": [[{"packet": [4, 5, 6]}]]}}]}}}, {"tag": "direct", "protocol": "freedom"}]},
         {"remarks": "B", "outbounds": [{"tag": "proxy", "protocol": "vless", "settings": {"vnext": [{"address": "b.example", "port": 443, "users": [{"id": "\#(uuid)", "encryption": "none", "flow": "xtls-rprx-vision"}]}]},
          "streamSettings": {"network": "raw", "security": "reality", "realitySettings": {"serverName": "www.apple.com", "publicKey": "\#(key)", "shortId": "ab12", "fingerprint": "firefox"},
            "finalmask": {"tcp": [{"type": "sudoku", "settings": {"password": "mask"}}]}}}]}]
        """#
        let nodes = NodeAssembler.assemble(try ContentImporter.parse(list).nodes)
        XCTAssertEqual(nodes.map(\.type), [XrayBacked.type, XrayBacked.type])
        return Subscription(id: 1, name: "x", nodes: nodes)
    }

    func testXraysServers() throws {
        let subscription = try xray()
        var options = TunnelOptions()
        func fingerprints() -> [String?] {
            let outbounds = ConfigBuilder.xrayRuntime(subscription: subscription, options: options)?["outbounds"]?.arrayValue ?? []
            return outbounds.filter { $0["protocol"]?.stringValue == "vless" }.map { ($0.at("streamSettings", "tlsSettings") ?? $0.at("streamSettings", "realitySettings"))?["fingerprint"]?.stringValue }
        }
        options.ownFingerprints = own((Key(subscription: 1, server: "A"), "edge"))
        XCTAssertEqual(fingerprints(), ["edge", "firefox"])
        options.tlsFingerprint = "safari"
        XCTAssertEqual(fingerprints(), ["edge", "safari"])
        options.tlsFingerprint = "ios"
        XCTAssertEqual(fingerprints(), ["edge", "chrome"])
        options.ownFingerprints = own((Key(subscription: 1, server: "B"), "firefox"), (Key(subscription: 1, server: "A"), CommonFingerprint.none))
        XCTAssertEqual(fingerprints(), [nil, "firefox"])
        XCTAssertEqual(subscription.nodes.map { $0.fingerprints() }, [["chrome"], ["firefox"]])
        XCTAssertEqual(subscription.nodes.map { $0.fingerprints(with: "ios") }, [["ios"], ["chrome"]])
        XCTAssertEqual(subscription.nodes.map(\.fingerprintChoices), [ServerDraft.fingerprints, ["chrome", "firefox", "safari"]])
        XCTAssertEqual(subscription.nodes.map(\.runsInXray), [true, true])
    }

    /// The tunnel has to be loaded anew when one of its servers gets another, and is left alone otherwise.
    func testWhatTheTunnelRuns() throws {
        let subscription = Subscription(id: 1, name: "one", nodes: [try group("Group")] + (try nodes("trojan://pass@b.example:443?security=tls#B")))
        var options = TunnelOptions()
        func running() -> String { ConfigBuilder.runningFingerprint(subscription, selected: "Group", options: options) }
        let plain = running()
        options.ownFingerprints = own((Key(subscription: 1, server: "B"), "edge"), (Key(subscription: 2, server: "Group"), "edge"))
        XCTAssertEqual(running(), plain)
        options.ownFingerprints[Key(subscription: 1, server: "Group")] = "edge"
        let chosen = running()
        XCTAssertNotEqual(chosen, plain)
        options.ownFingerprints[Key(subscription: 1, server: "Group")] = "safari"
        XCTAssertNotEqual(running(), chosen)
    }

    /// What the form shows: how the server begins its connections now, and what there is to choose.
    func testWhatTheFormOffers() throws {
        let all = ServerDraft.fingerprints, hybrid = ["chrome", "firefox", "safari"]
        for (link, now, ios, choices, inXray) in [
            ("vless://\(uuid)@a.example:443?security=tls&fp=edge", ["edge"], ["ios"], all + ["none"], false),
            ("trojan://pass@a.example:443?security=tls", [""], ["ios"], all + ["none"], false),
            // What its subscription asks for REALITY does not understand either.
            ("vless://\(uuid)@a.example:443?security=reality&pbk=\(key)&fp=edge&sni=b.example", ["chrome"], ["chrome"], hybrid, false),
            ("vless://\(uuid)@a.example:443?security=reality&pbk=\(key)&fp=safari&sni=b.example", ["safari"], ["chrome"], hybrid, false),
            // Moved to Xray-core when it is used.
            ("vless://\(uuid)@a.example:443?security=reality&pbk=\(key)&fp=firefox&sni=b.example&type=grpc&serviceName=x", ["firefox"], ["chrome"], hybrid, true),
            ("hysteria2://secret@a.example:443?sni=a.example", [], [], [], false),
            ("vless://\(uuid)@a.example:443?security=tls&type=xhttp&alpn=h3&path=%2F", [], [], [], false),
            ("ss://YWVzLTI1Ni1nY206cGFzcw@203.0.113.9:8388", [], [], [], false),
        ] as [(String, [String], [String], [String], Bool)] {
            let node = try nodes(link + "#A")[0]
            XCTAssertEqual(node.fingerprints(), now, link)
            XCTAssertEqual(node.fingerprints(with: "ios"), ios, link)
            XCTAssertEqual(node.fingerprintChoices, choices, link)
            XCTAssertEqual(node.runsInXray, inXray, link)
        }
        let group = try group("Group")
        XCTAssertEqual(group.fingerprints(), ["firefox", "edge"])
        XCTAssertEqual(group.fingerprints(with: "ios"), ["chrome", "ios"])
        XCTAssertEqual(group.fingerprints(with: "safari"), ["safari"])
        XCTAssertEqual(group.fingerprintChoices, all)
        XCTAssertTrue(group.hasReality && group.hasPartsWithoutFingerprint && !group.runsInXray)
        XCTAssertEqual(Dictionary(uniqueKeysWithValues: ServerInspection.details(group))["uTLS"], "firefox, edge")
        XCTAssertEqual(Dictionary(uniqueKeysWithValues: ServerInspection.details(group, fingerprint: "chrome"))["uTLS"], "chrome")
    }

    /// 5.0 beta 10: the version beside each name. Whether these are the cores' own is the bridge's test (fingerprints_test.go).
    func testVersions() {
        XCTAssertEqual(CommonFingerprint.version("chrome"), "133")
        XCTAssertEqual(CommonFingerprint.version("chrome", inXray: true), "155")
        XCTAssertEqual(CommonFingerprint.version("safari", inXray: true), "26.3")
        // Every one that stands for a single browser has one, a random one and none do not.
        for name in ServerDraft.fingerprints { XCTAssertEqual(CommonFingerprint.version(name) == nil, name.hasPrefix("random"), name) }
        XCTAssertNil(CommonFingerprint.version(CommonFingerprint.none))
        XCTAssertNil(CommonFingerprint.version(""))
        XCTAssertTrue(CommonFingerprint.hybrid.isSubset(of: CommonFingerprint.versions.keys))
    }
}
