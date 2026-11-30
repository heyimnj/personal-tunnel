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
        let proxy = try XCTUnwrap(rules.firstIndex { $0["domain_suffix"] == ["ozon.ru"] })
        XCTAssertEqual(rules[proxy]["outbound"], "proxy")
        let direct = try XCTUnwrap(rules.firstIndex { $0["domain_suffix"] == ["example.com"] })
        XCTAssertEqual(rules[direct]["outbound"], "direct")
        XCTAssertNotNil(rules.firstIndex { $0["ip_cidr"] == ["203.0.113.0/24"] && $0["outbound"] == "direct" })
        let ads = try XCTUnwrap(rules.firstIndex { $0["action"] == "reject" })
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

final class WarpAndLeakTests: XCTestCase {
    private let reply = #"{"id":"x","config":{"client_id":"AQID","peers":[{"public_key":"bmXOC+F1FxEMF9dyiK2H5/1SUtzH0JuVo51h2wPfgyo=","endpoint":{"v4":"162.159.192.7:0","v6":"[2606:4700:d0::a29f:c007]:0","host":"engage.cloudflareclient.com:2408"}}],"interface":{"addresses":{"v4":"172.16.0.2","v6":"2606:4700:110:8a36::1"}}},"token":"t"}"#

    func testRegistrationReply() throws {
        let account = try XCTUnwrap(Warp.account(from: Data(reply.utf8), privateKey: "cHJpdmF0ZQ=="))
        XCTAssertEqual(account.reserved, [1, 2, 3])
        XCTAssertEqual(account.endpointHost, "162.159.192.7")
        XCTAssertEqual(account.endpointPort, 2408)
        XCTAssertEqual(account.addressV6, "2606:4700:110:8a36::1")
        // Wrapped in «result» too; nonsense is not an account.
        XCTAssertNotNil(Warp.account(from: Data(#"{"result":\#(reply)}"#.utf8), privateKey: "k"))
        XCTAssertNil(Warp.account(from: Data("{}".utf8), privateKey: "k"))
    }

    /// The link imports as a WireGuard server; masked, it carries the junk packets.
    func testLinkImports() throws {
        let account = try XCTUnwrap(Warp.account(from: Data(reply.utf8), privateKey: "cHJpdmF0ZWtleXByaXZhdGVrZXlwcml2YXRla2V5MTI="))
        let plain = try ShareLink.parse(Warp.link(account, masked: false))
        XCTAssertEqual(plain.name, "WARP")
        XCTAssertEqual(plain.outbound["type"], "wireguard")
        XCTAssertEqual(plain.outbound["peers"]?[0]?["reserved"], [1, 2, 3])
        XCTAssertEqual(plain.outbound["peers"]?[0]?["port"], 2408)
        XCTAssertEqual(plain.outbound["address"], ["172.16.0.2/32", "2606:4700:110:8a36::1/128"])
        XCTAssertNil(plain.outbound["jc"])
        let masked = try ShareLink.parse(Warp.link(account, masked: true))
        XCTAssertEqual(masked.outbound["jc"], 4)
        XCTAssertEqual(masked.outbound["jmax"], 70)
    }

    func testRegistrationBody() throws {
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: Warp.registrationBody(publicKey: "pub")) as? [String: Any])
        XCTAssertEqual(body["key"] as? String, "pub")
        XCTAssertNotNil(body["tos"] as? String)
    }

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
