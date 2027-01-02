import XCTest
@testable import TunnelCore

final class RoutingRulesTests: XCTestCase {
    /// What the owner types becomes a plain domain or address.
    func testNormalize() {
        XCTAssertEqual(RuleInput.normalize("Ozon.ru"), "ozon.ru")
        XCTAssertEqual(RuleInput.normalize("https://www.ozon.ru/cart?x=1"), "www.ozon.ru")
        XCTAssertEqual(RuleInput.normalize("*.example.com"), "example.com")
        XCTAssertEqual(RuleInput.normalize(".example.com."), "example.com")
        XCTAssertEqual(RuleInput.normalize("example.com:8443"), "example.com")
        XCTAssertEqual(RuleInput.normalize("ПРИМЕР.РФ"), "пример.рф")
        XCTAssertEqual(RuleInput.normalize("1.2.3.4"), "1.2.3.4")
        XCTAssertEqual(RuleInput.normalize("1.2.3.4:443"), "1.2.3.4")
        XCTAssertEqual(RuleInput.normalize("10.0.0.0/8"), "10.0.0.0/8")
        XCTAssertEqual(RuleInput.normalize("http://1.2.3.4/path"), "1.2.3.4")
        XCTAssertEqual(RuleInput.normalize("2001:db8::1"), "2001:db8::1")
        XCTAssertEqual(RuleInput.normalize("[2001:db8::1]:443"), "2001:db8::1")
        XCTAssertEqual(RuleInput.normalize("2001:db8::/32"), "2001:db8::/32")
        for wrong in ["", "ozon", "ozon..ru", "-a.ru", "1.2.3.256", "1.2.3", "10.0.0.0/33", "a b.ru", "1.2.3.4.5", "2001:db8::1::2", "ozon.ru!"] {
            XCTAssertNil(RuleInput.normalize(wrong), wrong)
        }
    }

    /// Several at once; one wrong entry takes none.
    func testParse() {
        XCTAssertEqual(try RuleInput.parse("ozon.ru, wildberries.ru\nya.ru; ozon.ru").get(), ["ozon.ru", "wildberries.ru", "ya.ru"])
        XCTAssertEqual(RuleInput.parse("ozon.ru nonsense"), .failure(.invalid("nonsense")))
        XCTAssertEqual(RuleInput.parse("  "), .failure(.empty))
    }

    /// Cyrillic domains reach the core in Punycode.
    func testPunycode() {
        XCTAssertEqual(RuleInput.ascii("пример.рф"), "xn--e1afmkfd.xn--p1ai")
        XCTAssertEqual(RuleInput.ascii("президент.рф"), "xn--d1abbgf6aiiy.xn--p1ai")
        XCTAssertEqual(RuleInput.ascii("пример.испытание"), "xn--e1afmkfd.xn--80akhbyknj4f")
        XCTAssertEqual(RuleInput.ascii("ozon.ru"), "ozon.ru")
    }

    /// The most precise rule comes first, whichever list it is in.
    func testOrder() {
        let rules = [
            RoutingRule("yandex.ru", .direct), RoutingRule("music.yandex.ru", .proxy), RoutingRule("ozon.ru", .direct),
            RoutingRule("10.0.0.0/8", .proxy), RoutingRule("10.1.2.3", .direct),
        ]
        let ordered = RuleInput.ordered(rules)
        XCTAssertEqual(ordered.count, 4)
        XCTAssertEqual(ordered[0].target, .proxy)
        XCTAssertEqual(ordered[0].domains, ["music.yandex.ru"])
        XCTAssertEqual(ordered[1].target, .direct)
        XCTAssertEqual(ordered[1].domains, ["yandex.ru", "ozon.ru"])
        XCTAssertEqual(ordered[2].target, .direct)
        XCTAssertEqual(ordered[2].networks, ["10.1.2.3/32"])
        XCTAssertEqual(ordered[3].target, .proxy)
        XCTAssertEqual(ordered[3].networks, ["10.0.0.0/8"])
    }

    /// In the tunnel: after the ad blocking, before the Russian bypass, in route and
    /// DNS alike; nothing when there are no rules.
    func testRulesInTheConfiguration() throws {
        let parsed = try ContentImporter.parse(ImportTests.xraySubscription).nodes
        let subscription = Subscription(id: 7, name: "Тест", nodes: NodeAssembler.assemble(parsed))
        var options = TunnelOptions()
        options.rules = [RoutingRule("ozon.ru", .proxy), RoutingRule("example.com", .direct), RoutingRule("203.0.113.0/24", .direct)]
        let config = try ConfigBuilder.build(subscription: subscription, selected: nil, options: options)
        let rules = config.at("route", "rules")?.arrayValue ?? []
        // 4.1: «Без QUIC через VPN» holds here too, right before the rule itself.
        let quic = try XCTUnwrap(rules.firstIndex { $0["rules"]?[0]?["domain_suffix"] == ["ozon.ru"] })
        XCTAssertEqual(rules[quic]["rules"]?[0]?["protocol"], "quic")
        XCTAssertEqual(rules[quic]["rules"]?[1], ["domain": JSONValue(ConfigBuilder.appleRelays), "invert": true])
        XCTAssertEqual(rules[quic]["action"], "reject")
        let proxy = quic + 1
        XCTAssertEqual(rules[proxy]["domain_suffix"], ["ozon.ru"])
        XCTAssertEqual(rules[proxy]["outbound"], "proxy")
        let direct = try XCTUnwrap(rules.firstIndex { $0["domain_suffix"] == ["example.com"] })
        XCTAssertEqual(rules[direct]["outbound"], "direct")
        XCTAssertNotNil(rules.firstIndex { $0["ip_cidr"] == ["203.0.113.0/24"] && $0["outbound"] == "direct" })
        let ads = try XCTUnwrap(rules.firstIndex { $0["action"] == "reject" && $0["rule_set"] != nil })
        let russia = try XCTUnwrap(rules.firstIndex { $0["rule_set"]?.stringList.contains("pt-ru-domains") == true && $0["outbound"] == "direct" })
        // 3.7 beta 6: the owner's rules before the ad blocking (a blocked name can be let through).
        XCTAssertLessThan(proxy, ads)
        XCTAssertLessThan(proxy, russia)
        XCTAssertLessThan(direct, russia)
        let dns = config.at("dns", "rules")?.arrayValue ?? []
        let remote = try XCTUnwrap(dns.firstIndex { $0["domain_suffix"] == ["ozon.ru"] })
        XCTAssertEqual(dns[remote]["server"], "dns-remote")
        XCTAssertNotNil(dns.first { $0["domain_suffix"] == ["example.com"] && $0["server"] == "dns-direct" })
        let russianDNS = try XCTUnwrap(dns.firstIndex { $0["server"] == .string(DirectResolvers.russianTag) })
        XCTAssertLessThan(remote, russianDNS)

        // Past the VPN, no IPv6 answers (a network without IPv6 failed them); through it, untouched.
        let noIPv6 = try XCTUnwrap(dns.firstIndex { $0["domain_suffix"] == ["example.com"] && $0["action"] == "predefined" })
        XCTAssertEqual(dns[noIPv6]["query_type"], ["AAAA", "HTTPS"])
        XCTAssertLessThan(noIPv6, try XCTUnwrap(dns.firstIndex { $0["domain_suffix"] == ["example.com"] && $0["server"] == "dns-direct" }))
        XCTAssertNil(dns.first { $0["domain_suffix"] == ["ozon.ru"] && $0["action"] == "predefined" })
        let russian = try XCTUnwrap(dns.firstIndex { $0["rule_set"]?.stringList == ["pt-ru-domains", "pt-ru-inside"] && $0["action"] == "predefined" })
        XCTAssertLessThan(russian, russianDNS)
        XCTAssertLessThan(remote, russian)

        let plain = try ConfigBuilder.build(subscription: subscription, selected: nil, options: TunnelOptions())
        XCTAssertFalse((plain.at("route", "rules")?.arrayValue ?? []).contains { $0["domain_suffix"] != nil })
    }
}

/// 5.0 beta 8: a rule may shut its sites altogether.
/// 5.0 beta 8: «Без VPN» on a network (`TunnelOptions.direct`).
final class DirectNetworkTests: XCTestCase {
    func testTheConfiguration() throws {
        let subscription = Subscription(id: 1, name: "A", nodes: NodeAssembler.assemble([try ShareLink.parse("trojan://pw@a.example.com:443#A")]))
        var options = TunnelOptions()
        options.rules = [RoutingRule("bank.example", .proxy)]
        let usual = try ConfigBuilder.build(subscription: subscription, selected: nil, options: options)
        options.direct = true
        let direct = try ConfigBuilder.build(subscription: subscription, selected: nil, options: options)
        XCTAssertEqual(usual.at("route", "final"), "proxy")
        XCTAssertEqual(usual.at("dns", "final"), "dns-remote")
        XCTAssertEqual(direct.at("route", "final"), "direct")
        XCTAssertEqual(direct.at("dns", "final"), "dns-direct")
        // QUIC is refused only where it goes through the server: the rule's own refusal stays, the one for everything else goes.
        func refused(_ config: JSONValue) -> [JSONValue] { config.at("route", "rules")?.arrayValue?.filter { $0 == ConfigBuilder.withoutQUIC([:]) } ?? [] }
        XCTAssertEqual(refused(usual).count, 1)
        XCTAssertEqual(refused(direct).count, 0)
        let own = ConfigBuilder.withoutQUIC(["domain_suffix": ["bank.example"]])
        XCTAssertEqual(direct.at("route", "rules")?.arrayValue?.filter { $0 == own }.count, 1)
        // The rest is the same, the server included: the rules send their sites through it.
        XCTAssertEqual(usual["outbounds"], direct["outbounds"])
        XCTAssertEqual(usual.at("dns", "servers"), direct.at("dns", "servers"))
        XCTAssertEqual(usual.at("dns", "rules"), direct.at("dns", "rules"))
    }
}

final class BlockingRuleTests: XCTestCase {
    private func config(_ rules: [RoutingRule]) throws -> JSONValue {
        let subscription = Subscription(id: 1, name: "A", nodes: NodeAssembler.assemble([try ShareLink.parse("trojan://pw@a.example.com:443#A")]))
        var options = TunnelOptions()
        options.rules = rules
        options.subscriptionHosts = ["panel.example.org"]
        return try ConfigBuilder.build(subscription: subscription, selected: nil, options: options)
    }

    /// Refused in the route and in the DNS, where nobody else is asked for the name; a more precise rule still opens a part of it.
    func testShutInRouteAndNames() throws {
        let made = try config([RoutingRule("example.org", .block), RoutingRule("open.example.org", .proxy), RoutingRule("203.0.113.0/24", .block)])
        let route = made.at("route", "rules")?.arrayValue ?? []
        let shut = try XCTUnwrap(route.firstIndex { $0["domain_suffix"] == ["example.org"] })
        XCTAssertEqual(route[shut]["action"], "reject")
        XCTAssertEqual(route[shut]["no_drop"], true)
        XCTAssertNil(route[shut]["outbound"])
        XCTAssertLessThan(try XCTUnwrap(route.firstIndex { $0["domain_suffix"] == ["open.example.org"] && $0["outbound"] == "proxy" }), shut)
        XCTAssertTrue(route.contains { $0["ip_cidr"] == ["203.0.113.0/24"] && $0["action"] == "reject" })
        // The panel of a subscription keeps its way, or the subscription could not be updated.
        XCTAssertLessThan(try XCTUnwrap(route.firstIndex { $0["domain"] == ["panel.example.org"] }), shut)

        let names = (made.at("dns", "rules")?.arrayValue ?? []).filter { $0["domain_suffix"] == ["example.org"] }
        XCTAssertEqual(names.map { $0["action"] }, ["predefined", "predefined"])
        XCTAssertEqual(names[0]["answer"], ["*. 5 IN A 0.0.0.0"])
        XCTAssertFalse(names.contains { $0["server"] != nil })
    }

    func testStored() throws {
        let rules = [RuleGroup(name: "TikTok", entries: ["tiktok.com"], target: .block), RuleGroup(name: "Карты", entries: ["yandex.ru"], target: .direct), RuleGroup(name: "new")]
        let data = try JSONEncoder().encode(rules)
        XCTAssertEqual(try JSONDecoder().decode([RuleGroup].self, from: data), rules)
        // A version before 5.0 beta 8: not set up, and the other rules are all there.
        struct Older: Decodable {
            enum Target: String, Decodable { case proxy, direct }
            let name: String
            let target: Target?
        }
        let older = try JSONDecoder().decode([Older].self, from: data)
        XCTAssertEqual(older.map(\.name), ["TikTok", "Карты", "new"])
        XCTAssertEqual(older.map(\.target), [nil, .direct, nil])
    }

    func testFlattened() {
        let rule = RuleGroup(name: "TikTok", entries: ["tiktok.com"], target: .block, via: .init(subscription: 1, server: "A"))
        XCTAssertEqual(RuleGroup.flatten([rule], subscription: 1, selected: "B", servers: ["A", "B"]), [RoutingRule("tiktok.com", .block)])
        XCTAssertEqual(RuleGroup.servers([rule]), [])
    }
}

final class TLSFragmentTests: XCTestCase {
    private let vless: JSONValue = ["type": "vless", "tag": "a", "server": "example.com", "server_port": 443,
                                    "tls": ["enabled": true, "server_name": "example.com"]]

    func testModes() {
        XCTAssertEqual(TLSFragment.off.apply(to: vless), vless)
        XCTAssertEqual(TLSFragment.records.apply(to: vless)["tls"]?["record_fragment"], true)
        XCTAssertNil(TLSFragment.records.apply(to: vless)["tls"]?["fragment"])
        XCTAssertEqual(TLSFragment.full.apply(to: vless)["tls"]?["fragment"], true)
        XCTAssertEqual(TLSFragment.full.apply(to: vless)["tls"]?["record_fragment"], true)
    }

    /// What the subscription said stands; QUIC and plain servers are left alone.
    func testLeftAlone() {
        let own: JSONValue = ["type": "trojan", "tag": "b", "tls": ["enabled": true, "fragment": false]]
        XCTAssertEqual(TLSFragment.full.apply(to: own), own)
        let hy2: JSONValue = ["type": "hysteria2", "tag": "c", "tls": ["enabled": true]]
        XCTAssertEqual(TLSFragment.full.apply(to: hy2), hy2)
        let quic: JSONValue = ["type": "vmess", "tag": "d", "tls": ["enabled": true], "transport": ["type": "quic"]]
        XCTAssertEqual(TLSFragment.full.apply(to: quic), quic)
        let plain: JSONValue = ["type": "shadowsocks", "tag": "e", "method": "aes-128-gcm"]
        XCTAssertEqual(TLSFragment.full.apply(to: plain), plain)
        let off: JSONValue = ["type": "vless", "tag": "f", "tls": ["enabled": false]]
        XCTAssertEqual(TLSFragment.full.apply(to: off), off)
    }

    /// In the tunnel and in the app's tests alike.
    func testInTheConfiguration() throws {
        let parsed = try ContentImporter.parse(ImportTests.xraySubscription).nodes
        let subscription = Subscription(id: 7, name: "Тест", nodes: NodeAssembler.assemble(parsed))
        var options = TunnelOptions()
        options.tlsFragment = .records
        for config in [try ConfigBuilder.build(subscription: subscription, selected: nil, options: options),
                       try ConfigBuilder.probe(subscription: subscription, options: options)] {
            let withTLS = (config["outbounds"]?.arrayValue ?? []).filter { $0["tls"]?["enabled"] == true && $0["type"] != "hysteria2" && $0["type"] != "tuic" }
            for outbound in withTLS where outbound["transport"]?["type"] != "quic" {
                XCTAssertNotNil(outbound["tls"]?["record_fragment"] ?? outbound["tls"]?["fragment"], "\(outbound)")
            }
        }
    }
}


final class RuleGroupTests: XCTestCase {
    func testScope() {
        let all = RuleGroup(name: "a", entries: ["ozon.ru"], target: .direct)
        XCTAssertTrue(all.applies(subscription: 1, selected: "x", servers: ["x"]))
        XCTAssertFalse(RuleGroup(name: "new", entries: ["ozon.ru"]).applies(subscription: 1, selected: "x", servers: ["x"]), "not set up")
        XCTAssertFalse(RuleGroup(name: "empty", target: .direct).applies(subscription: 1, selected: "x", servers: ["x"]))
        let subscription = RuleGroup(name: "s", entries: ["a.ru"], target: .proxy, scope: .subscriptions([2]))
        XCTAssertTrue(subscription.applies(subscription: 2, selected: nil, servers: []))
        XCTAssertFalse(subscription.applies(subscription: 1, selected: nil, servers: []))
        let server = RuleGroup(name: "v", entries: ["b.ru"], target: .proxy, scope: .servers([.init(subscription: 2, server: "US")]))
        XCTAssertTrue(server.applies(subscription: 2, selected: "US", servers: ["US", "DE"]))
        XCTAssertFalse(server.applies(subscription: 2, selected: "DE", servers: ["US", "DE"]))
        XCTAssertFalse(server.applies(subscription: 1, selected: "US", servers: ["US"]), "another subscription's server of the same name")
        // Automatic selection: the server is in the subscription.
        XCTAssertTrue(server.applies(subscription: 2, selected: nil, servers: ["US", "DE"]))
        XCTAssertFalse(server.applies(subscription: 2, selected: nil, servers: ["DE"]))
        // 3.7 beta 7: subscriptions and servers together.
        let both = RuleGroup(name: "b", entries: ["c.ru"], target: .direct, scope: .chosen(subscriptions: [3], servers: [.init(subscription: 2, server: "US")]))
        XCTAssertTrue(both.applies(subscription: 3, selected: "any", servers: ["any"]))
        XCTAssertTrue(both.applies(subscription: 2, selected: "US", servers: ["US"]))
        XCTAssertFalse(both.applies(subscription: 2, selected: "DE", servers: ["US", "DE"]))
        XCTAssertFalse(RuleGroup(name: "none", entries: ["c.ru"], target: .direct, scope: .chosen(subscriptions: [], servers: [])).applies(subscription: 1, selected: nil, servers: []))
        let data = try! JSONEncoder().encode(both)
        XCTAssertEqual(try! JSONDecoder().decode(RuleGroup.self, from: data), both)
    }

    func testFlattenAndMigration() {
        let groups = [RuleGroup(name: "Карты", entries: ["yandex.ru", "yandex.net"], target: .proxy),
                      RuleGroup(name: "off", entries: ["x.ru"]),
                      RuleGroup(name: "d", entries: ["ozon.ru"], target: .direct, scope: .subscriptions([9]))]
        XCTAssertEqual(RuleGroup.flatten(groups, subscription: 9, selected: nil, servers: []),
                       [RoutingRule("yandex.ru", .proxy), RoutingRule("yandex.net", .proxy), RoutingRule("ozon.ru", .direct)])
        XCTAssertEqual(RuleGroup.flatten(groups, subscription: 1, selected: nil, servers: []).count, 2)
        let migrated = RuleGroup.migrated([RoutingRule("ozon.ru", .direct)])
        XCTAssertEqual(migrated.first?.name, "ozon.ru")
        XCTAssertEqual(migrated.first?.target, .direct)
        XCTAssertEqual(migrated.first?.scope, .all)
        // Round trip.
        let data = try! JSONEncoder().encode(groups)
        XCTAssertEqual(try! JSONDecoder().decode([RuleGroup].self, from: data), groups)
    }
}

/// 4.1: a rule through another server than the connection's.
final class RuleServerTests: XCTestCase {
    private typealias Key = RuleGroup.ServerKey

    /// Two subscriptions with a server of the same name; the second has a balancer too.
    private func library() throws -> Library {
        let own = NodeAssembler.assemble([try ShareLink.parse("trojan://pw@a.example.com:443#Hy2"), try ShareLink.parse("trojan://pw@b.example.com:443#Запасной")])
        let other = NodeAssembler.assemble(try ContentImporter.parse(ImportTests.xraySubscription).nodes)
        return Library(subscriptions: [Subscription(id: 1, name: "A", nodes: own), Subscription(id: 2, name: "B", nodes: other)], activeSubscriptionID: 1)
    }

    /// As the app writes it: the rules of this connection and the servers they name.
    private func config(_ library: Library, _ groups: [RuleGroup], selected: String = "Hy2", change: (inout TunnelOptions) -> Void = { _ in }) throws -> JSONValue {
        let own = try XCTUnwrap(library.subscription(1))
        var options = TunnelOptions()
        options.rules = RuleGroup.flatten(groups, subscription: 1, selected: selected, servers: own.nodes.map(\.id))
        options.ruleServers = library.servers(for: options.rules)
        change(&options)
        let running = ConfigBuilder.tunnelSubscription(own, selected: selected, options: options)
        return try ConfigBuilder.tunnel(subscription: running, selected: selected, options: options).config
    }

    private func outbound(_ config: JSONValue, _ tag: String) -> JSONValue? {
        config["outbounds"]?.arrayValue?.first { $0["tag"]?.stringValue == tag }
    }

    private func rules(_ config: JSONValue, _ domain: String) -> [JSONValue] {
        // The refusal of QUIC holds its sites in its first part (`withoutQUIC`).
        (config.at("route", "rules")?.arrayValue ?? []).filter { ($0["domain_suffix"] ?? $0["rules"]?[0]?["domain_suffix"])?.stringList.contains(domain) ?? false }
    }

    private func resolver(_ config: JSONValue, _ domain: String) -> JSONValue? {
        config.at("dns", "rules")?.arrayValue?.first { $0["domain_suffix"]?.stringList.contains(domain) ?? false }?["server"]
    }

    func testTags() {
        let key = Key(subscription: 12, server: "Германия: 2")
        XCTAssertEqual(RuleServers.tag(key), "rule:12:Германия: 2")
        XCTAssertEqual(RuleServers.key(ofTag: RuleServers.tag(key)), key)
        for tag in ["Германия", "proxy", "rule:", "rule:x:Германия", "rule:12"] { XCTAssertNil(RuleServers.key(ofTag: tag), tag) }
    }

    /// The site, its name and its address go out by the rule's server; the connection's own stays the only one offered.
    func testThroughAServerOfAnotherSubscription() throws {
        let key = Key(subscription: 2, server: "Hy2")
        let made = try config(try library(), [RuleGroup(name: "r", entries: ["netflix.com", "203.0.113.0/24"], target: .proxy, via: key),
                                              RuleGroup(name: "own", entries: ["ozon.ru"], target: .proxy)])
        let tag: JSONValue = "rule:2:Hy2"
        XCTAssertEqual(outbound(made, "Hy2")?["type"], "trojan")
        XCTAssertEqual(outbound(made, "rule:2:Hy2")?["type"], "hysteria2")
        XCTAssertEqual(outbound(made, "proxy")?["outbounds"], ["Hy2"])
        XCTAssertEqual(made.at("route", "final"), "proxy")

        // QUIC first, refused as everywhere through the VPN; then the way itself.
        let sent = rules(made, "netflix.com")
        XCTAssertEqual(sent.count, 2)
        XCTAssertEqual(sent[0]["rules"]?[0]?["protocol"], "quic")
        XCTAssertEqual(sent[0]["action"], "reject")
        XCTAssertEqual(sent[1]["outbound"], tag)
        XCTAssertTrue(made.at("route", "rules")?.arrayValue?.contains { $0["ip_cidr"] == ["203.0.113.0/24"] && $0["outbound"] == tag } ?? false)
        XCTAssertEqual(rules(made, "ozon.ru").last?["outbound"], "proxy")

        XCTAssertEqual(resolver(made, "netflix.com"), "dns-rule-1")
        XCTAssertEqual(resolver(made, "ozon.ru"), "dns-remote")
        let servers = made.at("dns", "servers")?.arrayValue ?? []
        XCTAssertEqual(servers.first { $0["tag"] == "dns-rule-1" }?["servers"], ["dns-rule-1-tcp", "dns-rule-1-https"])
        for way in ["dns-rule-1-tcp", "dns-rule-1-https"] { XCTAssertEqual(servers.first { $0["tag"]?.stringValue == way }?["detour"], tag, way) }
        XCTAssertEqual(servers.filter { $0["detour"] == "proxy" }.count, 2)
        XCTAssertEqual(made.at("dns", "final"), "dns-remote")

        let open = try config(try library(), [RuleGroup(name: "r", entries: ["netflix.com"], target: .proxy, via: key)]) { $0.blockQUIC = false }
        XCTAssertEqual(rules(open, "netflix.com").count, 1)
    }

    /// Two rules through one server: it runs once and has one resolver.
    func testTwoRulesOneServer() throws {
        let key = Key(subscription: 2, server: "Hy2")
        let made = try config(try library(), [RuleGroup(name: "a", entries: ["a.example"], target: .proxy, via: key), RuleGroup(name: "b", entries: ["b.a.example"], target: .proxy),
                                              RuleGroup(name: "c", entries: ["c.example", "d.b.a.example"], target: .proxy, via: key)])
        XCTAssertEqual(made["outbounds"]?.arrayValue?.filter { $0["tag"] == "rule:2:Hy2" }.count, 1)
        XCTAssertEqual(made.at("dns", "servers")?.arrayValue?.filter { $0["type"] == "group" && $0["tag"]?.stringValue?.hasPrefix("dns-rule") == true }.count, 1)
        // The most precise first, each its own way.
        XCTAssertEqual(rules(made, "d.b.a.example").last?["outbound"], "rule:2:Hy2")
        XCTAssertEqual(rules(made, "b.a.example").last?["outbound"], "proxy")
        XCTAssertEqual(rules(made, "a.example").last?["outbound"], "rule:2:Hy2")
        XCTAssertEqual(rules(made, "a.example").last?["domain_suffix"], ["a.example", "c.example"])
    }

    /// The provider's balancer comes with its servers, all under the rules' tags; its traffic is its own.
    func testThroughABalancer() throws {
        let library = try library()
        let made = try config(library, [RuleGroup(name: "r", entries: ["a.example"], target: .proxy, via: Key(subscription: 2, server: "Самый быстрый | Авто"))])
        let group = try XCTUnwrap(outbound(made, "rule:2:Самый быстрый | Авто"))
        XCTAssertEqual(group["outbounds"], ["rule:2:Самый быстрый | Авто · 1", "rule:2:Самый быстрый | Авто · 2"])
        for member in group["outbounds"]?.stringList ?? [] { XCTAssertNotNil(outbound(made, member), member) }
        let found = library.server(ofRoute: "rule:2:Самый быстрый | Авто · 2")
        XCTAssertEqual(found?.subscription.id, 2)
        XCTAssertEqual(found?.node.id, "Самый быстрый | Авто")
        XCTAssertEqual(library.server(ofRoute: "rule:2:Hy2")?.subscription.id, 2)
        XCTAssertEqual(library.server(ofRoute: "Hy2")?.subscription.id, 1)
        XCTAssertNil(library.server(ofRoute: "rule:2:Запасной"))
        XCTAssertNil(library.server(ofRoute: "rule:7:Hy2"))
    }

    /// A server only Xray-core runs: its connections go into the tunnel's instance, which has both.
    func testThroughAnXrayServer() throws {
        let mask: JSONValue = ["type": .string(XrayBacked.type), "xray": ["outbounds": [["protocol": "trojan", "tag": "proxy", "settings": ["servers": [["address": "x.example.com", "port": 443, "password": "p"]]]]]]]
        func node(_ name: String) -> ServerNode { NodeAssembler.assemble([ParsedNode(name: name, outbound: mask)])[0] }
        let library = Library(subscriptions: [Subscription(id: 1, name: "A", nodes: [node("X")]), Subscription(id: 2, name: "B", nodes: [node("X")])], activeSubscriptionID: 1)
        var options = TunnelOptions()
        options.rules = [RoutingRule("a.example", .proxy, via: Key(subscription: 2, server: "X"))]
        options.ruleServers = library.servers(for: options.rules)
        let made = try ConfigBuilder.tunnel(subscription: library.subscriptions[0], selected: "X", options: options)
        XCTAssertEqual(outbound(made.config, "X")?["inbound"], "in0")
        XCTAssertEqual(outbound(made.config, "rule:2:X")?["inbound"], "in1")
        XCTAssertEqual(made.xray?.at("routing", "rules")?.arrayValue?.compactMap { $0["inboundTag"]?.stringList.first }, ["in0", "in1"])
    }

    /// The server the tunnel is on is no other one; one that is gone refuses its sites and nothing else.
    func testOwnAndMissing() throws {
        let groups = [RuleGroup(name: "own", entries: ["a.example"], target: .proxy, via: Key(subscription: 1, server: "Hy2")),
                      RuleGroup(name: "gone", entries: ["b.example"], target: .proxy, via: Key(subscription: 2, server: "нет такого")),
                      RuleGroup(name: "deleted", entries: ["c.example"], target: .proxy, via: Key(subscription: 9, server: "Hy2"))]
        let made = try config(try library(), groups)
        XCTAssertEqual(rules(made, "a.example").last?["outbound"], "proxy")
        XCTAssertFalse(made["outbounds"]?.arrayValue?.contains { $0["tag"]?.stringValue?.hasPrefix("rule:") ?? false } ?? true)
        for domain in ["b.example", "c.example"] {
            XCTAssertEqual(rules(made, domain).map { $0["action"] }, ["reject"], domain)
            XCTAssertNil(rules(made, domain)[0]["protocol"], domain)
            // Nobody is asked for its name, the main server least of all.
            XCTAssertNil(resolver(made, domain), domain)
            XCTAssertEqual(names(made, domain).map { $0["action"] }, ["predefined", "predefined"], domain)
        }
        // The same server is another one once the tunnel is on its neighbour.
        let next = try config(try library(), groups, selected: "Запасной")
        XCTAssertEqual(rules(next, "a.example").last?["outbound"], "rule:1:Hy2")
        XCTAssertEqual(outbound(next, "proxy")?["outbounds"], ["Запасной"])
        // Automatic selection has no one server of its own.
        XCTAssertEqual(RuleGroup.flatten(groups, subscription: 1, selected: nil, servers: ["Hy2"])[0].via, Key(subscription: 1, server: "Hy2"))
        XCTAssertEqual(RuleGroup.servers(groups).count, 3)
        XCTAssertTrue(RuleGroup.servers([RuleGroup(name: "d", entries: ["a.example"], target: .direct, via: Key(subscription: 1, server: "Hy2"))]).isEmpty)
    }

    private func names(_ config: JSONValue, _ domain: String) -> [JSONValue] {
        (config.at("dns", "rules")?.arrayValue ?? []).filter { $0["domain_suffix"]?.stringList.contains(domain) ?? false }
    }

    /// 5.0 beta 5: the core refused a rule's server — it goes with all it is made of, its sites are closed, the rest stays.
    func testClosing() throws {
        let hy2 = Key(subscription: 2, server: "Hy2"), auto = Key(subscription: 2, server: "Самый быстрый | Авто")
        let made = try config(try library(), [RuleGroup(name: "a", entries: ["a.example", "203.0.113.0/24"], target: .proxy, via: hy2),
                                              RuleGroup(name: "b", entries: ["b.example"], target: .proxy, via: auto),
                                              RuleGroup(name: "c", entries: ["c.example"], target: .proxy)])
        let ways = RuleServers.ways(in: made)
        XCTAssertEqual(Set(ways), [RuleServers.tag(hy2), RuleServers.tag(auto)])
        XCTAssertEqual(RuleServers.retries(for: made), [[ways[0]], [ways[1]], ways])
        XCTAssertEqual(RuleServers.closing([], config: made, xray: nil).config, made)

        let one = RuleServers.closing([RuleServers.tag(auto)], config: made, xray: nil).config
        XCTAssertEqual(rules(one, "b.example").map { $0["action"] }, ["reject", "reject"])
        XCTAssertTrue(rules(one, "b.example").allSatisfy { $0["outbound"] == nil })
        XCTAssertEqual(names(one, "b.example").map { $0["action"] }, ["predefined", "predefined"])
        XCTAssertFalse(one.serialized().contains("Самый быстрый"))
        XCTAssertEqual(rules(one, "a.example"), rules(made, "a.example"))
        XCTAssertEqual(rules(one, "c.example"), rules(made, "c.example"))
        XCTAssertEqual(resolver(one, "a.example"), resolver(made, "a.example"))
        XCTAssertEqual(outbound(one, "rule:2:Hy2"), outbound(made, "rule:2:Hy2"))
        XCTAssertEqual(RuleServers.retries(for: one), [["rule:2:Hy2"]])

        let both = RuleServers.closing(ways, config: made, xray: nil).config
        XCTAssertFalse(both.serialized().contains("rule:"))
        XCTAssertFalse(both.serialized().contains("dns-rule"))
        XCTAssertFalse(both.serialized().contains("null"))
        XCTAssertTrue(both.at("route", "rules")?.arrayValue?.contains { $0["ip_cidr"] == ["203.0.113.0/24"] && $0["action"] == "reject" && $0["outbound"] == nil } ?? false)
        XCTAssertEqual(outbound(both, "proxy"), outbound(made, "proxy"))
        XCTAssertTrue(RuleServers.retries(for: both).isEmpty)
    }

    /// A closed server leaves the Xray-core beside as well; with no other there, it does not run at all.
    func testClosingAnXrayServer() throws {
        let mask: JSONValue = ["type": .string(XrayBacked.type), "xray": ["outbounds": [["protocol": "trojan", "tag": "proxy", "settings": ["servers": [["address": "x.example.com", "port": 443, "password": "p"]]]]]]]
        let backed = NodeAssembler.assemble([ParsedNode(name: "X", outbound: mask)])[0]
        for own in [Subscription(id: 1, name: "A", nodes: [backed]), try library().subscriptions[0]] {
            let library = Library(subscriptions: [own, Subscription(id: 2, name: "B", nodes: [backed])], activeSubscriptionID: 1)
            var options = TunnelOptions()
            options.rules = [RoutingRule("a.example", .proxy, via: Key(subscription: 2, server: "X"))]
            options.ruleServers = library.servers(for: options.rules)
            let made = try ConfigBuilder.tunnel(subscription: own, selected: nil, options: options)
            let closed = RuleServers.closing(["rule:2:X"], config: made.config, xray: made.xray)
            XCTAssertFalse(closed.config.serialized().contains("rule:2:X"))
            // What is left is what the connection alone is made of.
            XCTAssertEqual(closed.xray, ConfigBuilder.xrayRuntime(subscription: own))
        }
    }

    func testRefusedList() {
        XCTAssertEqual(RuleServers.refused(in: "rule:2:Hy2\nrule:12:Германия: 2"), [Key(subscription: 2, server: "Hy2"), Key(subscription: 12, server: "Германия: 2")])
        XCTAssertTrue(RuleServers.refused(in: nil).isEmpty)
    }

    /// A rule's server that changed is a reason to start the core again, as the connection's own is.
    func testFingerprint() throws {
        var library = try library()
        let rules = [RoutingRule("a.example", .proxy, via: Key(subscription: 2, server: "Hy2"))]
        func fingerprint() -> String {
            var options = TunnelOptions()
            options.ruleServers = library.servers(for: rules)
            return ConfigBuilder.runningFingerprint(library.subscriptions[0], selected: "Hy2", options: options)
        }
        let before = fingerprint()
        XCTAssertNotEqual(before, ConfigBuilder.runningFingerprint(library.subscriptions[0], selected: "Hy2", options: TunnelOptions()))
        // Another server of that subscription, a new name: nothing to do.
        library.subscriptions[1].nodes[0].outbound["server"] = "new.example.com"
        XCTAssertEqual(fingerprint(), before)
        let index = try XCTUnwrap(library.subscriptions[1].nodes.firstIndex { $0.id == "Hy2" })
        library.subscriptions[1].nodes[index].outbound["server"] = "new.example.com"
        XCTAssertNotEqual(fingerprint(), before)
    }

    /// 4.0's rules read as before, and 4.0 reads the new ones as «через VPN».
    func testStoredRules() throws {
        let old = #"[{"id":"1","name":"r","entries":["a.example"],"target":"proxy","scope":{"all":{}}}]"#
        XCTAssertNil(try JSONDecoder().decode([RuleGroup].self, from: Data(old.utf8))[0].via)
        let rule = RuleGroup(name: "r", entries: ["a.example"], target: .proxy, via: Key(subscription: 2, server: "Hy2"))
        let data = try JSONEncoder().encode([rule])
        XCTAssertEqual(try JSONDecoder().decode([RuleGroup].self, from: data), [rule])
        struct Rule40: Decodable { let entries: [String]; let target: RoutingRule.Target?; let scope: RuleGroup.Scope }
        XCTAssertEqual(try JSONDecoder().decode([Rule40].self, from: data)[0].target, .proxy)
    }
}

final class SettingsBackupTests: XCTestCase {
    func testKeepsSettingsNotPersonalData() throws {
        let all: [String: Any] = [
            "pt.net.bypassRussia": false, "personal.theme": "dark", "pt.routing.groups": Data([1, 2]), "personal.glassOpacity": 0.4,
            "vpndirect.subscription.hwid": "secret", "pt.appLock": true, "personal.fontFile": "x.ttf", "pt.net.probeExit": Data([3]),
            "pt.lab.analyticsStyle": "a", "AppleLanguages": ["ru"],
        ]
        let kept = SettingsBackup.settings(from: all)
        XCTAssertEqual(Set(kept.keys), ["pt.net.bypassRussia", "personal.theme", "pt.routing.groups", "personal.glassOpacity"])
        let library = try JSONEncoder().encode(Library())
        let packed = try SettingsBackup.pack(library: library, settings: kept)
        // Still a library to every version that reads one.
        XCTAssertNoThrow(try JSONDecoder().decode(Library.self, from: packed))
        let restored = try XCTUnwrap(SettingsBackup.unpack(packed))
        XCTAssertEqual(restored["pt.net.bypassRussia"] as? Bool, false)
        XCTAssertEqual(restored["personal.theme"] as? String, "dark")
        XCTAssertEqual(restored["pt.routing.groups"] as? Data, Data([1, 2]))
        XCTAssertEqual(restored["personal.glassOpacity"] as? Double, 0.4)
        XCTAssertNil(SettingsBackup.unpack(library), "a backup from before")
    }

    func testWhatTheCopyDoesNotHaveGoesBackToItsDefault() {
        let now: [String: Any] = ["pt.autoSelect": true, "personal.theme": "dark", "pt.net.killSwitch": true, "pt.appLock": true, "pt.migrated.v1": true, "AppleLanguages": ["ru"]]
        XCTAssertEqual(SettingsBackup.absent(from: ["personal.theme": "light"], of: now), ["pt.autoSelect"])
        XCTAssertEqual(SettingsBackup.absent(from: now, of: now), [])
    }
}

final class LostServerTests: XCTestCase {
    private func node(_ id: String) -> ServerNode {
        ServerNode(id: id, name: id, outbound: .object(["type": .string("trojan"), "tag": .string(id)]))
    }

    func testTheChosenServerIsGone() {
        var library = Library()
        library.subscriptions = [Subscription(id: 1, name: "S", nodes: [node("a"), node("b")])]
        XCTAssertNil(library.lostNode(in: library.subscriptions[0]), "none was chosen")
        library.select(node: "b", in: 1)
        XCTAssertNil(library.lostNode(in: library.subscriptions[0]))
        library.replace(Subscription(id: 1, name: "S", nodes: [node("a"), node("c")]))
        let now = library.subscriptions[0]
        XCTAssertEqual(library.lostNode(in: now), "b")
        XCTAssertEqual(library.selectedNodeID(in: now), "a")
        var chains = ServerChains()
        XCTAssertNil(library.lostChained(in: now, by: chains))
        chains[.init(subscription: 1, server: "b")] = .init(subscription: 1, server: "c")
        XCTAssertEqual(library.lostChained(in: now, by: chains), "b")
        // Chosen by hand, the one in its place too.
        library.select(node: "a", in: 1)
        XCTAssertNil(library.lostChained(in: now, by: chains))
    }
}

final class KeptPingsTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_767_269_000)
    private func ping(_ result: ProbeResult, _ minutesAgo: Double) -> KeptPings.Ping { .init(result: result, date: now.addingTimeInterval(-minutesAgo * 60)) }
    private func again(_ kept: KeptPings, _ minutesLater: Double = 0) -> KeptPings {
        let then = now.addingTimeInterval(minutesLater * 60), stored = kept.stored(now: then)
        return KeptPings(answers: stored.answers, silences: stored.silences, now: then)
    }

    /// What the lists show after the app was closed: an hour, whatever the ping said.
    func testAnHourInTheLists() {
        var kept = KeptPings()
        kept.take(ping(.delay(120), 50), for: "1:a")
        kept.take(ping(.failed(.timeout), 50), for: "1:b b")
        kept.take(ping(.delay(80), 70), for: "1:c")
        kept.take(ping(.failed(.reality), 70), for: "1:d")
        XCTAssertEqual(again(kept).last(now: now), ["1:a": ping(.delay(120), 50), "1:b b": ping(.failed(.timeout), 50)])
        XCTAssertEqual(again(kept, 11).last(now: now.addingTimeInterval(11 * 60)), [:])
    }

    /// PTLab 3.46: as long as the owner has chosen, up to the day it is kept for.
    func testAsLongAsChosen() {
        var kept = KeptPings()
        kept.take(ping(.delay(120), 10), for: "a")
        kept.take(ping(.delay(80), 20), for: "b")
        kept.take(ping(.delay(70), 23 * 60), for: "c")
        kept.take(ping(.failed(.timeout), 20 * 60), for: "c")
        kept.take(ping(.delay(60), 25 * 60), for: "d")
        let later = again(kept)
        XCTAssertEqual(Set(later.last(15, now: now).keys), ["a"])
        XCTAssertEqual(Set(later.last(now: now).keys), ["a", "b"])
        // Kept past the hour too, or an answer from before would come back for a longer term.
        XCTAssertEqual(later.last(1440, now: now), ["a": ping(.delay(120), 10), "b": ping(.delay(80), 20), "c": ping(.failed(.timeout), 20 * 60)])
        XCTAssertTrue(KeptPings.terms.contains(KeptPings.usualTerm))
        XCTAssertLessThanOrEqual(TimeInterval(KeptPings.terms.max()! * 60), KeptPings.window)
    }

    /// One that has fallen silent is not shown by its answer from before; its last answer is known all the same, for a day.
    func testTheLastOneCounts() {
        var kept = KeptPings()
        kept.take(ping(.delay(120), 50), for: "a")
        kept.take(ping(.failed(.refused), 10), for: "a")
        XCTAssertEqual(again(kept).last(now: now), ["a": ping(.failed(.refused), 10)])
        XCTAssertEqual(again(kept).answers, ["a": ping(.delay(120), 50)])
        // The silence is over an hour old: its answer, older still, does not come back in the lists.
        XCTAssertEqual(again(kept, 55).last(now: now.addingTimeInterval(55 * 60)), [:])
        kept.take(ping(.delay(90), 5), for: "a")
        XCTAssertEqual(again(kept).last(now: now), ["a": ping(.delay(90), 5)])
        XCTAssertEqual(again(kept).silences, [:])
        XCTAssertEqual(again(kept, 24 * 60).answers, [:])
    }

    func testForgotten() {
        var kept = KeptPings()
        kept.take(ping(.delay(120), 5), for: "a")
        kept.take(ping(.failed(.dns), 1), for: "a")
        kept.forget("a")
        XCTAssertTrue(kept.isEmpty)
        XCTAssertTrue(kept.stored(now: now).answers.isEmpty && kept.stored(now: now).silences.isEmpty)
    }

    /// What 5.0 beta 8 has left behind, and what is no ping at all. A clock set back does not keep one for ever.
    func testWhatIsStored() {
        let time = now.timeIntervalSince1970
        let kept = KeptPings(answers: ["a": [45, time - 60], "b": [45], "c": [.infinity, time], "d": [45, time + 90 * 60]],
                             silences: ["e": "timeout \(Int(time) - 60)", "f": "nonsense \(Int(time))", "g": "", "h": "dns"], now: now)
        XCTAssertEqual(kept.last(now: now), ["a": ping(.delay(45), 1), "e": ping(.failed(.timeout), 1)])
        XCTAssertEqual(Set(kept.answers.keys), ["a", "d"])
    }

    func testNotInTheBackup() {
        XCTAssertTrue(SettingsBackup.settings(from: ["pt.latency.lastDelays": ["a": [1.0, 2.0]], "pt.latency.lastFailures": ["a": "dns 1"]]).isEmpty)
    }
}

final class ReliabilityTests: XCTestCase {
    func testSummary() throws {
        var log = ReliabilityLog()
        let now = Date(timeIntervalSince1970: 1_000_000)
        log.record("a", delay: 100, at: now.addingTimeInterval(-3600 * 2.5))
        log.record("a", delay: nil, at: now.addingTimeInterval(-3600 * 2.4))
        log.record("a", delay: 300, at: now.addingTimeInterval(-60))
        log.record("a", delay: 200, at: now.addingTimeInterval(-30))
        log.record("a", delay: 50, at: now.addingTimeInterval(-3600 * 30)) // older than a day
        let summary = try XCTUnwrap(log.summary("a", now: now))
        XCTAssertEqual(summary.total, 4)
        XCTAssertEqual(summary.answered, 3)
        XCTAssertEqual(summary.percent, 75)
        XCTAssertEqual(summary.median, 200)
        XCTAssertEqual(summary.hours.count, 24)
        XCTAssertEqual(summary.hours[23], 1)
        XCTAssertEqual(summary.hours[21], 0.5)
        XCTAssertNil(summary.hours[0])
        XCTAssertNil(log.summary("b", now: now))
    }

    func testLimitAndPrune() {
        var log = ReliabilityLog()
        let now = Date()
        for index in 0 ..< ReliabilityLog.limit + 20 { log.record("a", delay: index, at: now.addingTimeInterval(Double(index))) }
        XCTAssertEqual(log.servers["a"]?.count, ReliabilityLog.limit)
        log.record("old", delay: 1, at: now.addingTimeInterval(-ReliabilityLog.window - 10))
        log.prune(now: now)
        XCTAssertNil(log.servers["old"])
        XCTAssertNotNil(log.servers["a"])
    }
}

final class LeakTests: XCTestCase {
    func testDNSLeakReport() throws {
        let json = #"[{"ip":"160.79.106.137","country":"us","country_name":"USA","asn":"AS396982 Google LLC","org":"Google LLC","type":"ip"},{"ip":"172.253.192.151","country":"us","country_name":"USA","asn":"AS15169 Google LLC","org":"Google LLC","type":"dns"},{"ip":"74.125.72.23","country":"us","country_name":"USA","asn":"AS15169 Google LLC","org":"Google LLC","type":"dns"},{"ip":"DNS is not leaking.","country":"","country_name":"","asn":"","org":"","type":"conclusion"}]"#
        let report = try XCTUnwrap(DNSLeakReport.parse(Data(json.utf8)))
        XCTAssertEqual(report.addresses.count, 1)
        XCTAssertEqual(report.resolvers.count, 2)
        XCTAssertEqual(report.leaking, false)
        XCTAssertEqual(report.resolverSummary, "Google LLC (USA)")
        XCTAssertEqual(DNSLeakReport.parse(Data(#"[{"ip":"DNS may be leaking.","type":"conclusion"}]"#.utf8))?.leaking, true)
        XCTAssertNil(DNSLeakReport.parse(Data("x".utf8)))
    }

    /// 5.0 beta 2: the second service's answers, read into the same report.
    func testDNSLeakReportOfTheSecondService() throws {
        let resolvers = #"[{"ip":"198.51.100.1","quad9_dns":false,"mullvad_dns":false,"city":null,"country":"Estonia","organization":"Cloudflare"},{"ip":"198.51.100.2","country":"Russia","organization":"Home Telecom"}]"#
        let address = #"{"ip":"203.0.113.5","country":"Estonia","city":null,"mullvad_exit_ip":false,"organization":"Hosting Inc"}"#
        let report = try XCTUnwrap(DNSLeakReport.parse(mullvad: Data(resolvers.utf8), address: Data(address.utf8)))
        XCTAssertEqual(report.addresses, [DNSLeakReport.Entry(ip: "203.0.113.5", country: "Estonia", network: "Hosting Inc")])
        XCTAssertEqual(report.resolverSummary, "Cloudflare (Estonia), Home Telecom (Russia)")
        XCTAssertEqual(DNSLeakReport.summary(report.leaks), "Home Telecom (Russia)")
        XCTAssertEqual(DNSLeakReport.parse(mullvad: Data("[]".utf8), address: nil)?.resolvers, [])
        XCTAssertNil(DNSLeakReport.parse(mullvad: Data("<html>".utf8), address: nil))
        // The IPv6 check: only an IPv6 address counts.
        XCTAssertEqual(DNSLeakReport.address6(trace: Data("fl=1f1\nh=[2001:db8::11]\nip=2001:db8::5\nloc=EE\n".utf8)), "2001:db8::5")
        XCTAssertNil(DNSLeakReport.address6(trace: Data("h=[2001:db8::11]\nip=203.0.113.5\nloc=EE\n".utf8)))
        XCTAssertNil(DNSLeakReport.address6(trace: Data("<html>".utf8)))
    }

    /// 3.8.1: a public resolver anywhere, or any in the VPN's country, is not a leak; the provider's DNS at home is.
    func testDNSLeakVerdict() throws {
        func report(_ resolvers: [(String, String)]) throws -> DNSLeakReport {
            var items = [#"{"ip":"203.0.113.5","country_name":"USA","org":"Hosting Inc","type":"ip"}"#]
            items += resolvers.map { #"{"ip":"198.51.100.1","country_name":"\#($0.1)","org":"\#($0.0)","type":"dns"}"# }
            items.append(#"{"ip":"DNS may be leaking.","type":"conclusion"}"#)
            return try XCTUnwrap(DNSLeakReport.parse(Data("[\(items.joined(separator: ","))]".utf8)))
        }
        XCTAssertTrue(try report([("CloudFlare Inc", "USA"), ("Cloudflare, Inc.", "Netherlands")]).leaks.isEmpty)
        XCTAssertTrue(try report([("Some ISP", "USA")]).leaks.isEmpty)
        XCTAssertTrue(try report([("Hosting Inc", "Germany")]).leaks.isEmpty)
        let leaking = try report([("CloudFlare Inc", "USA"), ("Rostelecom", "Russia")])
        XCTAssertEqual(leaking.leaks.map(\.network), ["Rostelecom"])
        XCTAssertEqual(DNSLeakReport.summary(leaking.leaks), "Rostelecom (Russia)")
    }
}

/// 3.8.4: «DNS» — the tunnel's resolver by choice.
final class TunnelDNSTests: XCTestCase {
    func testAddresses() {
        XCTAssertEqual(TunnelDNS.address("cloudflare", custom: ""), "1.1.1.1")
        XCTAssertEqual(TunnelDNS.address("adguard", custom: ""), "94.140.14.14")
        XCTAssertEqual(TunnelDNS.address("custom", custom: " 10.0.0.53 "), "10.0.0.53")
        XCTAssertEqual(TunnelDNS.address("custom", custom: "dns.example"), "1.1.1.1")
        XCTAssertEqual(TunnelDNS.address("unknown", custom: ""), "1.1.1.1")
        XCTAssertEqual(TunnelDNS.validated("[2606:4700:4700::1111]"), "2606:4700:4700::1111")
        XCTAssertNil(TunnelDNS.validated("256.1.1.1"))
        XCTAssertNil(TunnelDNS.validated("1.1.1"))
        XCTAssertNil(TunnelDNS.validated("1::2::3"))
    }

    func testConfigUsesTheChosenServer() throws {
        var options = TunnelOptions()
        options.dnsServer = TunnelDNS.address("google", custom: "")
        let node = try ShareLink.parse("trojan://secret@203.0.113.10:443?sni=example.com#T")
        let subscription = Subscription(id: 1, name: "T", nodes: NodeAssembler.assemble([node]))
        let config = try ConfigBuilder.build(subscription: subscription, selected: nil, options: options)
        let servers = try XCTUnwrap(config.at("dns", "servers")?.arrayValue)
        let remote = servers.filter { $0["tag"] == "dns-remote-tcp" || $0["tag"] == "dns-remote-https" }
        XCTAssertEqual(remote.count, 2)
        XCTAssertTrue(remote.allSatisfy { $0["server"] == "8.8.8.8" })
    }
}
