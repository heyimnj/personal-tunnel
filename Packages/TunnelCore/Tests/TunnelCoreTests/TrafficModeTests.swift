@testable import TunnelCore
import XCTest

/// 5.0 beta 8 (the owner): «Режим трафика» and «Общий отпечаток TLS».
final class TrafficModeTests: XCTestCase {
    private let uuid = "11111111-2222-3333-4444-555555555555"

    private func options() throws -> TunnelOptions {
        var options = TunnelOptions()
        let other = RuleGroup.ServerKey(subscription: 2, server: "Local")
        options.rules = [RoutingRule("bank.example", .direct), RoutingRule("shut.example", .block), RoutingRule("open.shut.example", .proxy),
                         RoutingRule("far.example", .proxy, via: other), RoutingRule("10.1.0.0/16", .direct)]
        options.ruleServers = Library(subscriptions: [Subscription(id: 2, name: "two", nodes: NodeAssembler.assemble([try ShareLink.parse("vless://\(uuid)@192.0.2.2:443?security=none#Local")]))])
            .servers(for: options.rules)
        options.subscriptionHosts = ["panel.example.org"]
        return options
    }

    private func build(_ options: TunnelOptions) throws -> JSONValue {
        let nodes = NodeAssembler.assemble([try ShareLink.parse("vless://\(uuid)@192.0.2.1:443?security=none#Own")])
        return try ConfigBuilder.build(subscription: Subscription(id: 1, name: "one", nodes: nodes), selected: "Own", options: options)
    }

    private func rule(_ config: JSONValue, _ key: String, _ values: [String]) -> JSONValue? {
        config.at("route", "rules")?.arrayValue?.first { $0[key]?.stringList == values }
    }

    func testByTheRulesNothingChanges() throws {
        let options = try options()
        XCTAssertEqual(options.following(.rules), options)
    }

    /// «Проверка сайта» asks the rules one by one.
    func testARuleInAMode() {
        let via = RuleGroup.ServerKey(subscription: 2, server: "Local")
        let direct = RoutingRule("bank.example", .direct), own = RoutingRule("far.example", .proxy, via: via), shut = RoutingRule("shut.example", .block)
        for rule in [direct, own, shut] { XCTAssertEqual(rule.following(.rules), rule) }
        XCTAssertEqual(direct.following(.vpn), RoutingRule("bank.example", .proxy))
        XCTAssertEqual(own.following(.vpn), RoutingRule("far.example", .proxy))
        XCTAssertEqual(own.following(.direct), RoutingRule("far.example", .direct))
        for mode in TrafficMode.allCases { XCTAssertEqual(shut.following(mode), shut) }
    }

    func testEverythingThroughTheVPN() throws {
        var options = try options()
        // On a network of the owner's without the VPN too.
        options.direct = true
        let config = try build(options.following(.vpn))
        XCTAssertEqual(config.at("route", "final")?.stringValue, "proxy")
        XCTAssertEqual(config.at("dns", "final")?.stringValue, "dns-remote")
        for names in [["bank.example", "open.shut.example", "far.example"], ["open.shut.example"], ["bank.example"], ["far.example"]] {
            if let rule = rule(config, "domain_suffix", names) { XCTAssertEqual(rule["outbound"]?.stringValue, "proxy") }
        }
        let outbounds = Set((config.at("route", "rules")?.arrayValue ?? []).compactMap { $0["outbound"]?.stringValue })
        // The local network is a setting of its own.
        XCTAssertEqual(outbounds, ["proxy", "direct"])
        XCTAssertEqual(config.at("route", "rules")?.arrayValue?.filter { $0["outbound"]?.stringValue == "direct" }.map { $0["ip_is_private"]?.boolValue }, [true])
        XCTAssertEqual(rule(config, "domain_suffix", ["shut.example"])?["action"]?.stringValue, "reject")
        XCTAssertNil((config["outbounds"]?.arrayValue ?? []).first { $0["tag"]?.stringValue == "rule:2:Local" })
        XCTAssertFalse((config.at("route", "rule_set")?.arrayValue ?? []).contains { $0["tag"]?.stringValue?.hasPrefix("pt-ru") == true && $0["tag"]?.stringValue != "pt-ad-ru" })
    }

    func testEverythingPastTheVPN() throws {
        var options = try options()
        options.standbys = options.ruleServers
        let config = try build(options.following(.direct))
        XCTAssertEqual(config.at("route", "final")?.stringValue, "direct")
        XCTAssertEqual(config.at("dns", "final")?.stringValue, "dns-direct")
        let rules = config.at("route", "rules")?.arrayValue ?? []
        XCTAssertEqual(Set(rules.compactMap { $0["outbound"]?.stringValue }), ["direct"])
        XCTAssertFalse(rules.contains { $0["type"]?.stringValue == "logical" && $0["mode"]?.stringValue == "and" && $0["action"]?.stringValue == "reject" && $0.serialized().contains("quic") })
        // What blocks still does: the owner's rule, and ads; the exception from it opens past the VPN.
        XCTAssertEqual(rule(config, "domain_suffix", ["shut.example"])?["action"]?.stringValue, "reject")
        XCTAssertTrue(rules.contains { $0["rule_set"]?.stringList.contains("pt-ad-block") == true && $0["action"]?.stringValue == "reject" })
        XCTAssertEqual(config["outbounds"]?[0]?["type"]?.stringValue, "selector")
    }

    // MARK: The common fingerprint

    private func outbound(_ link: String, _ fingerprint: String?) throws -> JSONValue {
        var options = TunnelOptions()
        options.tlsFingerprint = fingerprint
        let config = try ConfigBuilder.build(subscription: Subscription(id: 1, name: "one", nodes: NodeAssembler.assemble([try ShareLink.parse(link + "#Own")])), selected: "Own", options: options)
        return try XCTUnwrap(config["outbounds"]?.arrayValue?.first { $0["tag"]?.stringValue == "Own" })
    }

    func testOneFingerprintForEveryServer() throws {
        let key = "jNXHt1yRo0vDuchQlIP6Z0ZvjT3KtzVI-T4E7RoLJS0"
        for (link, own, common) in [
            ("vless://\(uuid)@a.example:443?security=tls&fp=chrome", "chrome", "safari"),
            // One that asks for none gets it as well.
            ("vless://\(uuid)@a.example:443?security=tls&type=ws&path=%2F", nil, "safari"),
            ("trojan://pass@a.example:443?security=tls", nil, "safari"),
            // REALITY servers let in Chrome's, Firefox's and Safari's only.
            ("vless://\(uuid)@a.example:443?security=reality&pbk=\(key)&fp=firefox&sni=b.example", "firefox", "safari"),
        ] {
            XCTAssertEqual(try outbound(link, nil).at("tls", "utls", "fingerprint")?.stringValue, own, link)
            XCTAssertEqual(try outbound(link, "safari").at("tls", "utls", "fingerprint")?.stringValue, common, link)
            XCTAssertEqual(try outbound(link, "safari").at("tls", "utls", "enabled")?.boolValue, true, link)
            XCTAssertEqual(try outbound(link, "firefox").at("tls", "utls", "fingerprint")?.stringValue, "firefox", link)
            XCTAssertEqual(try outbound(link, "edge").at("tls", "utls", "fingerprint")?.stringValue, link.contains("reality") ? "chrome" : "edge", link)
        }
        // QUIC, and no TLS at all.
        for link in ["hysteria2://secret@a.example:443?sni=a.example", "tuic://\(uuid):pw@a.example:443?sni=a.example", "vless://\(uuid)@a.example:443?security=tls&type=xhttp&alpn=h3&path=%2F",
                     "vless://\(uuid)@a.example:80?security=none", "ss://YWVzLTI1Ni1nY206cGFzcw@203.0.113.9:8388"] {
            XCTAssertEqual(try outbound(link, "firefox"), try outbound(link, nil), link)
        }
    }

    func testTheFingerprintOfXraysServers() throws {
        let list = #"""
        [{"remarks": "A", "outbounds": [{"tag": "proxy", "protocol": "vless", "settings": {"vnext": [{"address": "a.example", "port": 443, "users": [{"id": "\#(uuid)", "encryption": "none"}]}]},
          "streamSettings": {"network": "xhttp", "security": "tls", "tlsSettings": {"serverName": "a.example"}, "xhttpSettings": {"path": "/x"},
            "finalmask": {"tcp": [{"type": "header-custom", "settings": {"clients": [[{"packet": [1, 2, 3]}]], "servers": [[{"packet": [4, 5, 6]}]]}}]}}}, {"tag": "direct", "protocol": "freedom"}]},
         {"remarks": "B", "outbounds": [{"tag": "proxy", "protocol": "vless", "settings": {"vnext": [{"address": "b.example", "port": 443, "users": [{"id": "\#(uuid)", "encryption": "none", "flow": "xtls-rprx-vision"}]}]},
          "streamSettings": {"network": "raw", "security": "reality", "realitySettings": {"serverName": "www.apple.com", "publicKey": "jNXHt1yRo0vDuchQlIP6Z0ZvjT3KtzVI-T4E7RoLJS0", "shortId": "ab12", "fingerprint": "firefox"},
            "finalmask": {"tcp": [{"type": "sudoku", "settings": {"password": "mask"}}]}}}]}]
        """#
        let nodes = NodeAssembler.assemble(try ContentImporter.parse(list).nodes)
        XCTAssertEqual(nodes.map(\.type), [XrayBacked.type, XrayBacked.type])
        var options = TunnelOptions()
        func fingerprints() -> [String?] {
            let outbounds = ConfigBuilder.xrayRuntime(subscription: Subscription(id: 1, name: "x", nodes: nodes), options: options)?["outbounds"]?.arrayValue ?? []
            return outbounds.filter { $0["protocol"]?.stringValue == "vless" }.map { ($0.at("streamSettings", "tlsSettings") ?? $0.at("streamSettings", "realitySettings"))?["fingerprint"]?.stringValue }
        }
        XCTAssertEqual(fingerprints(), [nil, "firefox"])
        options.tlsFingerprint = "safari"
        XCTAssertEqual(fingerprints(), ["safari", "safari"])
        options.tlsFingerprint = "ios"
        XCTAssertEqual(fingerprints(), ["ios", "chrome"])
    }
}
