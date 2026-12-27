@testable import TunnelCore
import XCTest

/// 3.3 (PT-16): every line of the audit's table, and what text leaving the app keeps.
final class RedactorTests: XCTestCase {
    private func assertGone(_ secret: String, in text: String, file: StaticString = #filePath, line: UInt = #line) {
        let redacted = Redactor.redact(text)
        XCTAssertFalse(redacted.contains(secret), "«\(secret)» left in «\(redacted)»", file: file, line: line)
    }

    func testEveryLinkSchemeIsCut() {
        for scheme in ["socks4", "http-proxy", "https-proxy", "socks5", "vless", "ss", "hysteria2", "hy2", "tuic", "anytls", "naive+https", "wireguard"] {
            assertGone("SECRET", in: "\(scheme)://user:SECRET@1.2.3.4:1080#name")
        }
        // Every scheme ShareLink reads is in the list, so a new one cannot be forgotten.
        XCTAssertTrue(ShareLink.schemes.isSubset(of: Set(Redactor.linkSchemes)))
        XCTAssertEqual(Redactor.redact("socks4://u:p@h:1"), "socks4://***")
    }

    func testTheAuditTableRows() {
        assertGone("SECRETKEYBASE64=", in: #""peer_public_key":"SECRETKEYBASE64=""#)
        assertGone("SECRETKEY", in: #""publicKey":"SECRETKEY", "shortId":"abcd""#)
        assertGone("abcd", in: #""publicKey":"SECRETKEY", "shortId":"abcd""#)
        assertGone("SECRET", in: #"{\"password\":\"SECRET\"}"#)
        assertGone("SECRETUSER", in: #""username":"SECRETUSER""#)
        assertGone("my-custom-xray-id", in: #""id":"my-custom-xray-id""#)
        assertGone("SECRETPBK", in: "sni=reality.example.org&pbk=SECRETPBK&sid=ab12")
        assertGone("ab12", in: "sni=reality.example.org&pbk=SECRETPBK&sid=ab12")
        assertGone("SECRET", in: #""obfs-password":"SECRET""#)
        assertGone("SECRET", in: "Authorization: Bearer SECRET")
        assertGone("SECRET123", in: "https://panel.example.net?token=SECRET123")
        assertGone("SECRETPATH", in: "https://panel.example.net/?SECRETPATH")
        assertGone("SECRETPATH", in: "fetch https://panel.example.net/sub/SECRETPATH failed")
        XCTAssertEqual(Redactor.redact("Authorization: Bearer SECRET"), "Authorization: *** ***")
        XCTAssertEqual(Redactor.redact(#"{\"password\":\"SECRET\"}"#), #"{\"password\":\"***\"}"#)
        // Ordinary words stay.
        XCTAssertEqual(Redactor.redact("valid=1 passed: 5 oauth"), "valid=1 passed: 5 oauth")
    }

    func testSharedTextHidesDestinationsAndAddressesButTheTunnels() {
        let text = """
        2026/11/16 08:02:01 INFO [1234 15.1s] outbound/vless[proxy]: outbound connection to 203.0.113.7:443
        INFO inbound/tun[tun-in]: inbound connection to private-site.example:443
        INFO inbound/tun[tun-in]: inbound packet connection from 172.19.0.1:50000 to [2001:db8::5]:53
        [Info] [77] proxy/socks: tunneling request to tcp:shop.example.org:443
        [Info] [77] app/dispatcher: taking detour [n20000-proxy] for [tcp:198.51.100.4:443]
        DEBUG dns: exchange cdn.server.example via fdfe:dcba:9876::2 answered 192.0.2.10
        """
        let shared = Redactor.forSharing(text, hosts: ["cdn.server.example"])
        for gone in ["203.0.113.7", "private-site.example", "2001:db8::5", "shop.example.org", "198.51.100.4", "cdn.server.example", "192.0.2.10"] {
            XCTAssertFalse(shared.contains(gone), "«\(gone)» left in:\n\(shared)")
        }
        XCTAssertTrue(shared.contains("<назначение>"))
        XCTAssertTrue(shared.contains("<адрес>"))
        // The tunnel's own addresses and the times stay readable.
        XCTAssertTrue(shared.contains("172.19.0.1"))
        XCTAssertTrue(shared.contains("fdfe:dcba:9876::2"))
        XCTAssertTrue(shared.contains("2026/11/16 08:02:01"))
        XCTAssertTrue(shared.contains("15.1s"))
    }

    /// 5.0 beta 2: the owner's report read «…secure connection to <destination>» where iOS had said «to fail.»
    func testTheSystemsOwnSentenceIsLeftAlone() {
        for text in ["A TLS error caused the secure connection to fail.", "unable to open a connection to the server, try again"] {
            XCTAssertEqual(Redactor.hideDestinations(text), text)
        }
        for (text, shown) in [
            ("open connection to 203.0.113.7:443 using outbound/vless[A]: EOF", "open connection to <назначение>:443 using outbound/vless[A]: EOF"),
            ("inbound connection to printer:631", "inbound connection to <назначение>:631"),
            ("inbound connection to site.example", "inbound connection to <назначение>"),
            ("connection to [2001:db8::5]:53, again", "connection to <назначение>:53, again"),
            ("tunneling request to tcp:www.example.com:443 via proxy", "tunneling request to tcp:<назначение>:443 via proxy"),
            ("no rule for [udp:203.0.113.7:3478]", "no rule for [udp:<назначение>:3478]"),
            ("dispatched request to udp:site.example", "dispatched request to udp:<назначение>"),
        ] {
            XCTAssertEqual(Redactor.hideDestinations(text), shown)
        }
    }

    /// 5.0 beta 3: the owner's detailed log named every site the phone had asked about.
    func testNamesInDNSLinesAreHidden() {
        for (text, shown) in [
            ("[27 386ms] dns: exchanged A www.site.example. 263 IN A 203.0.113.7", "[27 386ms] dns: exchanged A <назначение> 263 IN A <адрес>"),
            ("dns: exchanged CNAME a.site.example. 44 IN CNAME b.cdn.example.", "dns: exchanged CNAME <назначение> 44 IN CNAME <назначение>"),
            ("dns: exchanged SOA site.example. 44 IN SOA ns.site.example. admin.site.example. 1741200000 90000 90000 90000 180", "dns: exchanged SOA <назначение> 44 IN SOA <назначение>"),
            (#"dns: exchanged HTTPS site.example. 300 IN HTTPS 1 . alpn="h3,h2" ipv4hint="203.0.113.7,203.0.113.8" ech="AEX+DQBB" ipv6hint="2001:db8::5""#,
             #"dns: exchanged HTTPS <назначение> 300 IN HTTPS 1 . alpn="h3,h2" ipv4hint="<адрес>,<адрес>" ech="…" ipv6hint="<адрес>""#),
            ("dns: cached HTTPS site.example. 300 IN HTTPS 0 b.cdn.example.", "dns: cached HTTPS <назначение> 300 IN HTTPS 0 <назначение>"),
            ("dns: exchanged site.example NOERROR 263", "dns: exchanged <назначение> NOERROR 263"),
            ("dns: optimistic site.example NXDOMAIN", "dns: optimistic <назначение> NXDOMAIN"),
            ("dns: exchange site.example. IN AAAA", "dns: exchange <назначение> IN AAAA"),
            ("dns: exchange failed for site.example. IN A: context deadline exceeded", "dns: exchange failed for <назначение> IN A: context deadline exceeded"),
            ("dns: lookup succeed for site.example: 203.0.113.7 203.0.113.8", "dns: lookup succeed for <назначение>: <адрес> <адрес>"),
            ("dns: lookup domain site.example", "dns: lookup domain <назначение>"),
            ("dns: response rejected for site.example (cached)", "dns: response rejected for <назначение> (cached)"),
            ("router: sniffed protocol: tls, domain: site.example, client: chromium", "router: sniffed protocol: tls, domain: <назначение>, client: chromium"),
            ("router: match[4] domain_suffix=[site.example shop.example] => route(direct)", "router: match[4] domain_suffix=<назначение> => route(direct)"),
            ("router: match[4] domain=site.example => route(direct)", "router: match[4] domain=<назначение> => route(direct)"),
            ("from tcp:172.19.0.1:4431 accepted tcp:site.example:443 [in -> out]", "from tcp:172.19.0.1:4431 accepted tcp:<назначение>:443 [in -> out]"),
            ("app/dispatcher: default route for udp:203.0.113.7:3478", "app/dispatcher: default route for udp:<назначение>:3478"),
            ("open connection to site.example:443 using outbound/direct[direct]: lookup site.example: NXDOMAIN",
             "open connection to <назначение>:443 using outbound/direct[direct]: lookup <назначение>: NXDOMAIN"),
            // The user's own server stays told from a site; what names nothing stays whole.
            ("dns: exchanged A cdn.server.example. 120 IN A 203.0.113.9", "dns: exchanged A <сервер>. 120 IN A <адрес>"),
            ("dns: exchange failed for cdn.server.example. IN A: EOF", "dns: exchange failed for <сервер>. IN A: EOF"),
            ("router: sniffed packet protocol: stun", "router: sniffed packet protocol: stun"),
            ("dns/group[dns-remote]: group[dns-remote]: current server: dns-remote-tcp", "dns/group[dns-remote]: group[dns-remote]: current server: dns-remote-tcp"),
            ("connection: open connection to site.example:443 using outbound/direct[direct]: dial tcp 203.0.113.7:443: i/o timeout",
             "connection: open connection to <назначение>:443 using outbound/direct[direct]: dial tcp <адрес>:443: i/o timeout"),
            // The phone's own services keep their names: they tell why Siri does not answer, and nothing of the user.
            ("dns: exchanged A apple-relay.cloudflare.com. 3 IN A 203.0.113.7", "dns: exchanged A apple-relay.cloudflare.com. 3 IN A <адрес>"),
            ("dns: exchanged CNAME mask-api.icloud.com. 44 IN CNAME mask-api.fe2.apple-dns.example.", "dns: exchanged CNAME mask-api.icloud.com. 44 IN CNAME <назначение>"),
            ("dns: exchange api-siri-prod.apple.com. IN HTTPS", "dns: exchange api-siri-prod.apple.com. IN HTTPS"),
            ("dns: exchange failed for api-glb-aaps1b.smoot.apple.com. IN A: EOF", "dns: exchange failed for api-glb-aaps1b.smoot.apple.com. IN A: EOF"),
            // Not a site that only looks like one of them, nor Apple's own sites.
            ("dns: exchanged A probe.icloud.com.site.example. 3 IN A 203.0.113.7", "dns: exchanged A <назначение> 3 IN A <адрес>"),
            ("dns: exchanged A www.apple.com. 3 IN A 203.0.113.7", "dns: exchanged A <назначение> 3 IN A <адрес>"),
        ] {
            XCTAssertEqual(Redactor.forSharing(text, hosts: ["cdn.server.example"]), shown)
        }
    }

    /// The core logs at «warn» by default; «info» lasts the diagnostic half hour only.
    func testTheDiagnosticLogLevelEndsByItself() throws {
        XCTAssertEqual(TunnelOptions().logLevel, "warn")
        var options = TunnelOptions()
        options.logLevel = "info"
        let subscription = Subscription(id: 1, name: "S", nodes: NodeAssembler.assemble([try ShareLink.parse("trojan://pw@t.example.net:443?security=tls&sni=t.example.net#T")]))
        let info = try ConfigBuilder.build(subscription: subscription, selected: nil, options: options)
        let now = Date()
        XCTAssertEqual(ConfigBuilder.expireDiagnosticLog(in: info, until: now.addingTimeInterval(60), now: now).at("log", "level"), "info")
        XCTAssertEqual(ConfigBuilder.expireDiagnosticLog(in: info, until: now.addingTimeInterval(-1), now: now).at("log", "level"), "warn")
        XCTAssertEqual(ConfigBuilder.expireDiagnosticLog(in: info, until: nil, now: now).at("log", "level"), "warn")
        options.logLevel = "trace"
        let trace = try ConfigBuilder.build(subscription: subscription, selected: nil, options: options)
        XCTAssertEqual(ConfigBuilder.expireDiagnosticLog(in: trace, until: nil, now: now).at("log", "level"), "trace")
        XCTAssertEqual(ConfigBuilder.diagnosticLogDuration, 1800)
    }
}
