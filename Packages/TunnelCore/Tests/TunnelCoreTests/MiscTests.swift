import XCTest
@testable import TunnelCore

final class MiscTests: XCTestCase {
    func testArrangementMatches1x() {
        var a = Arrangement.decode(#"{"pinned":["subscription:3"],"manual":["subscription:2","subscription:1"],"recent":[],"byName":false}"#)
        let ids: [Int64] = [1, 2, 3]
        XCTAssertEqual(a.sorted(ids, key: Arrangement.subscription, name: { "\($0)" }), [3, 2, 1])
        a.byName = true
        XCTAssertEqual(a.sorted(ids, key: Arrangement.subscription, name: { "\($0)" }), [3, 1, 2])
        a.togglePin("subscription:3")
        XCTAssertFalse(a.isPinned("subscription:3"))
        XCTAssertEqual(Arrangement.decode(a.encoded), a)
    }

    func testHeaders() {
        var info = SubscriptionInfo()
        let title = SubscriptionHeaders.parse(["Profile-Title": "base64:" + Data("Мой VPN".utf8).base64EncodedString(),
                                               "Subscription-Userinfo": "upload=10; download=20; total=100; expire=1800000000",
                                               "profile-update-interval": "12"], into: &info)
        XCTAssertEqual(title, "Мой VPN")
        XCTAssertEqual(info.usedBytes, 30)
        XCTAssertTrue(info.isLimited)
        XCTAssertEqual(info.updateIntervalHours, 12)
        XCTAssertNotNil(info.expiresAt)
    }

    func testFormat() {
        XCTAssertEqual(Format.bytes(0), "Zero KB")
        XCTAssertEqual(Format.bytes(415 * 1024), "415 KB")
        XCTAssertEqual(Format.bytes(Int64(106.7 * 1024 * 1024)), "106.7 MB")
        // 3.2.4: a subscription's traffic to two decimals, trailing zeros dropped.
        XCTAssertEqual(Format.traffic(Int64(101.98 * 1024 * 1024 * 1024)), "101.98 GB")
        XCTAssertEqual(Format.traffic(500 * 1024 * 1024 * 1024), "500 GB")
        XCTAssertEqual(Format.traffic(Int64(1.5 * 1024 * 1024 * 1024 * 1024)), "1.5 TB")
        XCTAssertEqual(Format.traffic(415 * 1024), "415 KB")
        XCTAssertEqual(Format.traffic(0), "0 GB")
        // 5.0 beta 13 (the audit of 02.01): limits as they are sold; 1000 GB was «0.98 TB».
        let gigabyte: Int64 = 1024 * 1024 * 1024
        for (limit, text) in [(100, "100 GB"), (1000, "1000 GB"), (1024, "1 TB"), (1280, "1.25 TB"), (1500, "1500 GB"), (1536, "1.5 TB"), (2000, "2000 GB"), (2048, "2 TB"),
                              (3000, "3000 GB"), (5000, "5000 GB"), (10000, "10000 GB")] as [(Int64, String)] {
            XCTAssertEqual(Format.traffic(limit * gigabyte), text)
        }
        // What is used of it is in the same unit.
        let used = Format.traffic(1400 * gigabyte + gigabyte / 4, of: 2000 * gigabyte)
        XCTAssertEqual([used.used, used.limit], ["1400.25 GB", "2000 GB"])
        let round = Format.traffic(1229 * gigabyte, of: 2048 * gigabyte)
        XCTAssertEqual([round.used, round.limit], ["1.2 TB", "2 TB"])
        XCTAssertEqual(Format.traffic(20 * gigabyte / 1024, of: 1000 * gigabyte).used, "20 MB")
        // With no limit: terabytes from 1024 GB on.
        XCTAssertEqual(Format.traffic(1013 * gigabyte + 5), "1013 GB")
        XCTAssertEqual(Format.traffic(1434 * gigabyte + 5), "1.4 TB")
        XCTAssertEqual(Format.duration(118_370), "32:52:50")
        XCTAssertEqual(Format.plural(36, "сервер", "сервера", "серверов"), "36 серверов")
        XCTAssertEqual(Format.plural(21, "сервер", "сервера", "серверов"), "21 сервер")
    }

    func testLegacyMigrationKeepsIDsAndTags() {
        let config = #"{"outbounds":[{"type":"selector","tag":"proxy","outbounds":["auto","США-2","Эстония-2"]},{"type":"urltest","tag":"auto","outbounds":["США-2","Эстония-2"]},{"type":"vless","tag":"США-2","server":"a.example","server_port":443,"uuid":"u"},{"type":"vless","tag":"Эстония-2","server":"b.example","server_port":443,"uuid":"u"},{"type":"direct","tag":"direct"}]}"#
        let library = LegacyMigration.library(from: [
            LegacyProfile(id: 7, name: "B", order: 1, remoteURL: "https://example.com/sub", lastUpdated: nil, config: config),
            LegacyProfile(id: 4, name: "A", order: 0, remoteURL: "", lastUpdated: nil, config: "{}"),
        ], selectedProfileID: 7, preferredTag: "Эстония-2")
        XCTAssertEqual(library.subscriptions.map(\.id), [4, 7])
        XCTAssertEqual(library.subscriptions[1].nodes.map(\.id), ["США-2", "Эстония-2"])
        XCTAssertEqual(library.subscriptions[1].nodes[0].outbound["tag"], "США-2")
        XCTAssertNil(library.subscriptions[0].url)
        XCTAssertFalse(library.subscriptions[0].warnings.isEmpty)
        XCTAssertEqual(library.activeNode?.id, "Эстония-2")
        XCTAssertEqual(library.nextID, 8)
    }

    func testCoreTextFormatsAndPlurals() {
        XCTAssertEqual(CoreText.fill("Есть %@ из %@ (100%%)", ["1", "2"]), "Есть 1 из 2 (100%)")
        XCTAssertEqual(CoreText.f("%@ с назад", "5"), "5 с назад")
        CoreText.russianPlurals = false
        defer { CoreText.russianPlurals = true }
        XCTAssertEqual(Format.plural(21, "server", "servers", "servers"), "21 servers")
        XCTAssertEqual(Format.plural(1, "server", "servers", "servers"), "1 server")
    }

    func testEmptySubscriptionIsNeverActive() {
        let server = ServerNode(id: "a", name: "a", outbound: ["type": "socks", "tag": "a", "server": "h", "server_port": 1])
        let library = Library(subscriptions: [Subscription(id: 1, name: "VPN Direct Free"), Subscription(id: 2, name: "B", nodes: [server])],
                              activeSubscriptionID: 1)
        XCTAssertEqual(library.activeSubscription?.id, 2)
        XCTAssertEqual(library.activeNode?.id, "a")
    }

    func testBinaryCodableBlobs() {
        XCTAssertEqual(LegacyMigration.decodeBool(Data([1])), true)
        XCTAssertEqual(LegacyMigration.decodeBool(Data([0])), false)
        XCTAssertNil(LegacyMigration.decodeBool(Data()))
        XCTAssertEqual(LegacyMigration.decodeInt(Data([14])), 7)
        XCTAssertEqual(LegacyMigration.decodeInt(Data([1])), -1)
    }
}

final class LogTextTests: XCTestCase {
    func testColourCodesAndLevelGo() {
        XCTAssertEqual(LogText.clean("[31mERROR[0m[0031] [[38;5;134m2639462006[0m 15.12s] connection: open connection to 1.2.3.4:443 using outbound/vless[A]: context deadline exceeded"),
                       "[0031] [2639462006 15.12s] connection: open connection to 1.2.3.4:443 using outbound/vless[A]: context deadline exceeded")
        XCTAssertEqual(LogText.clean("\u{1B}[36mINFO\u{1B}[0m[0029] inbound/tun[tun-in]: inbound DNS packet"), "[0029] inbound/tun[tun-in]: inbound DNS packet")
        XCTAssertEqual(LogText.clean("[app] Подписка «A»: Xray JSON"), "[app] Подписка «A»: Xray JSON")
        XCTAssertEqual(LogText.clean("[mem] занято 21.4 МиБ"), "[mem] занято 21.4 МиБ")
    }
}

final class ServerInspectionTests: XCTestCase {
    func testSafeJSONMasksSecretsAndKeepsTheRest() throws {
        let node = NodeAssembler.assemble([try ShareLink.parse("vless://11111111-2222-3333-4444-555555555555@h.example:443?security=reality&pbk=SbVKOEMjK0sIlbwg4akyBg5mL5KZwwB-ed4eEE7YnRc&sid=ab12&sni=h.example&fp=chrome&flow=xtls-rprx-vision&type=tcp#A"),
                                           try ShareLink.parse("hysteria2://secretpass@hy.example:443?obfs=salamander&obfs-password=obfspass#B")])
        let reality = ServerInspection.safeJSON(node[0])
        XCTAssertFalse(reality.contains("11111111-2222"))
        XCTAssertFalse(reality.contains("\"ab12\""))
        // 3.5.14: addresses and domains are hidden as well.
        XCTAssertFalse(reality.contains("h.example"))
        XCTAssertTrue(reality.contains("xtls-rprx-vision"))
        let hy = ServerInspection.safeJSON(node[1])
        XCTAssertFalse(hy.contains("secretpass"))
        XCTAssertFalse(hy.contains("obfspass"))
        XCTAssertTrue(hy.contains("salamander"))
        let details = Dictionary(uniqueKeysWithValues: ServerInspection.details(node[0]))
        XCTAssertEqual(details["Flow"], "xtls-rprx-vision")
        XCTAssertEqual(details["uTLS"], "chrome")
    }

    /// 3.5.14: a relay's token in the WebSocket path, its domain in the Host header
    /// and the server's address no longer show (the owner found them in this JSON).
    func testSafeJSONHidesPathQueryAddressesAndDomains() throws {
        let node = NodeAssembler.assemble([try ShareLink.parse("vless://11111111-2222-3333-4444-555555555555@203.0.113.7:443?security=tls&sni=relay.example&type=ws&host=relay.example&path=%2Frelay%3Ftoken%3Dsecrettoken%26pool%3Dde#A")])[0]
        let shown = ServerInspection.safeJSON(node)
        XCTAssertFalse(shown.contains("secrettoken"), shown)
        XCTAssertFalse(shown.contains("pool=de"), shown)
        XCTAssertFalse(shown.contains("203.0.113.7"), shown)
        XCTAssertFalse(shown.contains("relay.example"), shown)
        XCTAssertTrue(shown.contains("/relay?***"), shown)
        XCTAssertTrue(shown.contains("\"ws\""), shown)
        let source = try XCTUnwrap(ServerInspection.safeSource(node))
        XCTAssertFalse(source.contains("secrettoken"), source)
        XCTAssertFalse(source.contains("relay.example"), source)
        XCTAssertFalse(source.contains("203.0.113.7"), source)
    }
}

final class SubscriptionMergeTests: XCTestCase {
    func testOnlyServersTheFirstAnswerLacksAreAdded() throws {
        let base = [try ShareLink.parse("vless://11111111-2222-3333-4444-555555555555@a.example:443?security=tls&type=ws#A")]
        let extra = [
            try ShareLink.parse("vless://11111111-2222-3333-4444-555555555555@a.example:443?security=tls&type=ws#A again"),
            try ShareLink.parse("hysteria2://pass@b.example:443#B"),
            try ShareLink.parse("trojan://pw@a.example:8443#Other port"),
        ]
        let added = SubscriptionMerge.missing(from: extra, in: base)
        XCTAssertEqual(added.map(\.name), ["B", "Other port"])
        // A server Xray runs is the same server as its plain link.
        let xray = try ContentImporter.parse(#"[{"remarks": "X", "outbounds": [{"protocol": "vless", "settings": {"vnext": [{"address": "x.example", "port": 443, "users": [{"id": "11111111-2222-3333-4444-555555555555"}]}]}, "streamSettings": {"finalmask": {"tcp": [{"type": "sudoku"}]}}}]}]"#).nodes
        XCTAssertEqual(xray[0].outbound["type"], "xray")
        XCTAssertTrue(SubscriptionMerge.missing(from: [try ShareLink.parse("vless://11111111-2222-3333-4444-555555555555@x.example:443#X")], in: xray).isEmpty)
    }
}

final class HideServersTests: XCTestCase {
    func testServerNamesAndTheirAddressesGo() {
        let text = """
        DEBUG [0011] dns: cached A connect.example.online. 84 IN A 31.77.217.124
        INFO [0011] outbound/vless[США]: outbound connection to 17.253.53.146:443
        DEBUG [0016] outbound/urltest[auto]: dial tcp 188.225.34.92:443 via 188.225.34.92.example.online
        """
        let hidden = Redactor.hideServers(text, hosts: ["connect.example.online", "188.225.34.92.example.online"])
        XCTAssertFalse(hidden.contains("example.online"))
        XCTAssertFalse(hidden.contains("31.77.217.124"))
        XCTAssertFalse(hidden.contains("188.225.34.92"))
        // Other sites' addresses stay: they are not the user's servers.
        XCTAssertTrue(hidden.contains("17.253.53.146"))
    }
}

final class SubscriptionStubTests: XCTestCase {
    func testThePanelsMessageIsNotAList() {
        XCTAssertTrue(SubscriptionStub.isStub(["❌ Ваше приложение не поддерживается", "⚙️ Включите поддержку HWID", "📲 Либо используйте HAPP или INCY"]))
        XCTAssertFalse(SubscriptionStub.isStub(["Россия", "Финляндия"]))
        XCTAssertFalse(SubscriptionStub.isStub(Array(repeating: "не поддерживается", count: 8)))
    }
}

final class ServerDraftTests: XCTestCase {
    func testRealityVisionDraftAndBack() throws {
        var draft = ServerDraft()
        draft.name = "Ручной"
        draft.host = "r.example.net"
        draft.secret = "11111111-2222-3333-4444-555555555555"
        draft.vision = true
        draft.security = .reality
        draft.sni = "www.apple.com"
        draft.publicKey = "SbVKOEMjK0sIlbwg4akyBg5mL5KZwwB-ed4eEE7YnRc"
        draft.shortID = "ab12"
        let object = try draft.outbound()
        XCTAssertEqual(object["type"], "vless")
        XCTAssertEqual(object["flow"], "xtls-rprx-vision")
        XCTAssertEqual(object.at("tls", "reality", "short_id"), "ab12")
        XCTAssertEqual(object.at("tls", "utls", "fingerprint"), "chrome")
        XCTAssertEqual(object.at("tls", "server_name"), "www.apple.com")
        XCTAssertNil(object["transport"])
        var back = try XCTUnwrap(ServerDraft(outbound: object, name: "Ручной"))
        XCTAssertEqual(back, draft)
        back.transport = .ws
        back.path = "/ws"
        back.hostHeader = "cdn.example.net"
        let ws = try back.outbound()
        XCTAssertNil(ws["flow"])   // Vision only over TCP
        XCTAssertEqual(ws.at("transport", "headers", "Host"), "cdn.example.net")
    }

    func testOtherProtocolsAndMistakes() throws {
        var draft = ServerDraft()
        draft.proto = .hysteria2
        draft.host = "hy.example.net"
        draft.secret = "pw"
        draft.obfsPassword = "mask"
        draft.hopPorts = "20000-30000"
        let hy = try draft.outbound()
        XCTAssertEqual(hy.at("tls", "alpn"), ["h3"])
        XCTAssertEqual(hy["server_ports"], ["20000:30000"])
        XCTAssertEqual(hy.at("obfs", "type"), "salamander")

        draft = ServerDraft()
        draft.proto = .wireguard
        draft.host = "wg.example.net"
        draft.port = "51820"
        draft.privateKey = "a"
        draft.peerPublicKey = "b"
        draft.localAddress = "10.7.0.2"
        let wg = try draft.outbound()
        XCTAssertEqual(wg["address"], ["10.7.0.2/32"])
        XCTAssertEqual(ServerDraft(outbound: wg, name: "W")?.localAddress, "10.7.0.2/32")

        draft = ServerDraft()
        XCTAssertThrowsError(try draft.outbound())   // no address
        draft.host = "x.example.net"
        draft.port = "70000"
        XCTAssertThrowsError(try draft.outbound())
        XCTAssertNil(ServerDraft(outbound: ["type": "urltest"], name: "G"))
    }

    /// Editing keeps what the form does not show and drops what it turned off.
    func testEditKeepsFieldsTheFormDoesNotShow() throws {
        let original: JSONValue = [
            "type": "vless", "tag": "a", "server": "x.example.net", "server_port": 443,
            "uuid": "11111111-2222-3333-4444-555555555555", "flow": "xtls-rprx-vision", "packet_encoding": "packetaddr",
            "multiplex": ["enabled": true, "protocol": "h2mux"],
            "tls": ["enabled": true, "server_name": "x.example.net", "min_version": "1.3",
                    "utls": ["enabled": true, "fingerprint": "firefox"],
                    "ech": ["enabled": true]],
        ]
        var draft = try XCTUnwrap(ServerDraft(outbound: original, name: "A"))
        draft.host = "y.example.net"
        draft.port = "8443"
        let edited = try draft.outbound(updating: original)
        XCTAssertEqual(edited["server"], "y.example.net")
        XCTAssertEqual(edited["server_port"], 8443)
        XCTAssertEqual(edited["flow"], "xtls-rprx-vision")
        XCTAssertEqual(edited["packet_encoding"], "packetaddr")
        XCTAssertEqual(edited.at("multiplex", "protocol"), "h2mux")
        XCTAssertEqual(edited.at("tls", "min_version"), "1.3")
        XCTAssertEqual(edited.at("tls", "ech", "enabled"), true)
        XCTAssertEqual(edited.at("tls", "utls", "fingerprint"), "firefox")

        draft.vision = false
        draft.security = .none
        let plain = try draft.outbound(updating: original)
        XCTAssertNil(plain["flow"])
        XCTAssertNil(plain["tls"])
        XCTAssertEqual(plain.at("multiplex", "enabled"), true)

        let xhttp: JSONValue = [
            "type": "vless", "server": "x.example.net", "server_port": 443, "uuid": "11111111-2222-3333-4444-555555555555",
            "transport": ["type": "xhttp", "path": "/a", "mode": "packet-up", "x_padding_bytes": "100-1000"],
        ]
        var other = try XCTUnwrap(ServerDraft(outbound: xhttp, name: "X"))
        other.path = "/b"
        let moved = try other.outbound(updating: xhttp)
        XCTAssertEqual(moved.at("transport", "path"), "/b")
        XCTAssertEqual(moved.at("transport", "mode"), "packet-up")
        XCTAssertEqual(moved.at("transport", "x_padding_bytes"), "100-1000")
        other.transport = .tcp
        XCTAssertNil(try other.outbound(updating: xhttp)["transport"])
    }

    func testProbeLinesLoseAddresses() {
        XCTAssertEqual(Redactor.hideAddresses("dial tcp 203.0.113.7:443: i/o timeout"), "dial tcp <адрес>:443: i/o timeout")
        XCTAssertEqual(Redactor.hideAddresses("dial tcp [2001:db8::1]:443: refused"), "dial tcp [<адрес>]:443: refused")
        XCTAssertEqual(Redactor.hideAddresses("context deadline exceeded"), "context deadline exceeded")
    }
}

/// 3.3 beta 3: the connected server rises while connected; a connected
/// subscription rises and stays.
final class ArrangementRaiseTests: XCTestCase {
    func testTheConnectedServerRisesUnderThePinnedOnlyWhileConnected() {
        var arrangement = Arrangement()
        let servers = ["a", "b", "c", "d", "e"]
        let key = { (tag: String) in Arrangement.server(1, tag) }
        arrangement.setManualOrder(["e", "d", "c", "b", "a"].map(key), replacing: [])
        arrangement.togglePin(key("b"))
        let base = arrangement.sorted(servers, key: key, name: { $0 })
        XCTAssertEqual(base, ["b", "e", "d", "c", "a"])
        // Connected to «c»: under the pinned «b», above everything else.
        XCTAssertEqual(arrangement.sorted(servers, key: key, name: { $0 }, lifted: key("c")), ["b", "c", "e", "d", "a"])
        // A pinned server stays among the pinned.
        XCTAssertEqual(arrangement.sorted(servers, key: key, name: { $0 }, lifted: key("b")), base)
        // Disconnected: back to its own place, nothing remembered.
        XCTAssertEqual(arrangement.sorted(servers, key: key, name: { $0 }), base)
        arrangement.byName = true
        XCTAssertEqual(arrangement.sorted(servers, key: key, name: { $0 }, lifted: key("e")), ["b", "e", "a", "c", "d"])
    }

    /// 3.30: a pinned server moved among the pinned stays where it was put; the pins of other
    /// subscriptions keep their places.
    /// 4.1: the places are worked out once for each server; the order is the one the rules tell, whatever is set.
    func testOrderIsWhatTheRulesTell() {
        var seed: UInt64 = 7
        func roll(_ many: Int) -> Int {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Int((seed >> 33) % UInt64(many))
        }
        func key(_ item: Int) -> String { Arrangement.server(3, "s\(item)") }
        func some(_ many: Int) -> [String] { (0 ..< many).map { _ in key(roll(60)) } }
        for round in 0 ..< 60 {
            var arrangement = Arrangement()
            (arrangement.pinned, arrangement.manual, arrangement.raised) = (some(roll(4)), some(roll(50)), some(roll(3)))
            arrangement.byName = round % 3 == 0
            let lifted = round % 2 == 0 ? key(roll(60)) : nil
            // Some of the names are the same.
            let items = (0 ..< 50).map { _ in roll(60) }, name = { (item: Int) in "Server \(item % 23)" }
            func rank(_ list: [String], _ item: Int) -> Int { list.firstIndex(of: key(item)) ?? .max }
            func told(_ item: Int) -> [Int] {
                [rank(arrangement.pinned, item), key(item) == lifted ? 0 : 1, rank(arrangement.raised, item), arrangement.byName ? item % 23 : rank(arrangement.manual, item)]
            }
            let expected = items.enumerated().sorted { left, right in
                let a = told(left.element), b = told(right.element)
                return a == b ? left.offset < right.offset : a.lexicographicallyPrecedes(b)
            }.map(\.element)
            XCTAssertEqual(arrangement.sorted(items, key: key, name: name, lifted: lifted), expected, "round \(round)")
        }
    }

    /// 5.0: the lists tell a changed order from other servers: the same ones, each as often as before.
    /// 5.0 beta 4 (the owner: switched between, the pinned servers changed places).
    func testPinnedOnesKeepTheirPlacesWhicheverIsConnected() {
        var arrangement = Arrangement()
        for name in ["c", "a", "e"] { arrangement.togglePin(name) }
        let items = ["a", "b", "c", "d", "e", "f"]
        let delays = ["a": 10, "b": 300, "c": 200, "d": 40, "e": 5]
        func byDelay(_ lifted: String?) -> [String] {
            let sorted = arrangement.sorted(items, key: { $0 }, name: { $0 }, lifted: lifted)
            return arrangement.ordered(sorted, key: { $0 }, lifted: lifted) { _, item in delays[item] }
        }
        func byRecent(_ lifted: String?) -> [String] {
            let used = Dictionary(arrangement.recent.enumerated().map { ($1, $0) }, uniquingKeysWith: min)
            let sorted = arrangement.sorted(items, key: { $0 }, name: { $0 }, lifted: lifted)
            return arrangement.ordered(sorted, key: { $0 }, lifted: lifted) { key, _ in used[key] }
        }
        XCTAssertEqual(byDelay(nil), ["c", "a", "e", "d", "b", "f"])
        XCTAssertEqual(byRecent(nil), ["c", "a", "e", "b", "d", "f"])
        for chosen in ["a", "e", "c", "a"] {
            arrangement.remember(chosen)
            XCTAssertEqual(byDelay(chosen), ["c", "a", "e", "d", "b", "f"], chosen)
            XCTAssertEqual(byRecent(chosen), ["c", "a", "e", "b", "d", "f"], chosen)
        }
        // One that is not pinned goes to the top of the others, right under the pinned.
        arrangement.remember("f")
        XCTAssertEqual(byDelay("f"), ["c", "a", "e", "f", "d", "b"])
        XCTAssertEqual(byRecent("f"), ["c", "a", "e", "f", "b", "d"])
        arrangement.remember("b")
        XCTAssertEqual(byDelay("b"), ["c", "a", "e", "b", "d", "f"])
        XCTAssertEqual(byRecent("b"), ["c", "a", "e", "b", "f", "d"])
    }

    func testAnotherOrderOfTheSameServers() {
        let flags = ["🇩🇪", "🇪🇪", "🇫🇮"]
        let servers = (0 ..< 40).map { "\(flags[$0 % 3]) ⚡️ Германия, Франкфурт №\($0)" }
        XCTAssertFalse(Arrangement.isReordered([], []))
        XCTAssertFalse(Arrangement.isReordered(servers, servers))
        var next = servers
        next.insert(next.remove(at: 17), at: 0)
        XCTAssertTrue(Arrangement.isReordered(servers, next))
        next.insert(next.remove(at: 39), at: 5)
        XCTAssertTrue(Arrangement.isReordered(servers, next))
        XCTAssertTrue(Arrangement.isReordered(servers, servers.reversed()))
        // One more, one fewer, another one.
        XCTAssertFalse(Arrangement.isReordered(servers, servers + ["new"]))
        XCTAssertFalse(Arrangement.isReordered(servers, Array(servers.dropLast())))
        next[30] = "new"
        XCTAssertFalse(Arrangement.isReordered(servers, next))
        // One of them twice in place of another.
        next = servers
        next[3] = next[9]
        XCTAssertFalse(Arrangement.isReordered(servers, next))
        XCTAssertFalse(Arrangement.isReordered(next, servers))
        XCTAssertTrue(Arrangement.isReordered(["a", "a", "b"], ["a", "b", "a"]))
        XCTAssertFalse(Arrangement.isReordered(["a", "a", "b"], ["a", "b", "b"]))
    }

    func testPinnedOnesTakeTheOrderSetByHand() {
        var arrangement = Arrangement()
        let servers = ["a", "b", "c", "d"]
        let key = { (tag: String) in Arrangement.server(1, tag) }
        for pin in [key("a"), Arrangement.server(2, "x"), key("b"), Arrangement.subscription(1), key("c")] { arrangement.togglePin(pin) }
        XCTAssertEqual(arrangement.sorted(servers, key: key, name: { $0 }), ["a", "b", "c", "d"])
        arrangement.setManualOrder(["c", "a", "b", "d"].map(key), replacing: servers.map(key))
        XCTAssertEqual(arrangement.sorted(servers, key: key, name: { $0 }), ["c", "a", "b", "d"])
        XCTAssertEqual(arrangement.pinned, [key("c"), Arrangement.server(2, "x"), key("a"), Arrangement.subscription(1), key("b")])
        // One that is not pinned stays under them, wherever it was put.
        arrangement.setManualOrder(["d", "b", "c", "a"].map(key), replacing: servers.map(key))
        XCTAssertEqual(arrangement.sorted(servers, key: key, name: { $0 }), ["b", "c", "a", "d"])
    }

    func testAConnectedSubscriptionRisesAndStays() throws {
        var arrangement = Arrangement()
        let ids: [Int64] = [1, 2, 3, 4]
        arrangement.togglePin(Arrangement.subscription(4))
        XCTAssertEqual(arrangement.sorted(ids, key: Arrangement.subscription, name: { "\($0)" }), [4, 1, 2, 3])
        arrangement.raise(Arrangement.subscription(3))
        XCTAssertEqual(arrangement.sorted(ids, key: Arrangement.subscription, name: { "\($0)" }), [4, 3, 1, 2])
        arrangement.raise(Arrangement.subscription(2))
        XCTAssertEqual(arrangement.sorted(ids, key: Arrangement.subscription, name: { "\($0)" }), [4, 2, 3, 1])
        // It stays across saving (no connection needed).
        let saved = Arrangement.decode(arrangement.encoded)
        XCTAssertEqual(saved.sorted(ids, key: Arrangement.subscription, name: { "\($0)" }), [4, 2, 3, 1])
        // An order set by hand wins.
        arrangement.setManualOrder([1, 3, 2].map(Arrangement.subscription), replacing: [2, 3, 1].map(Arrangement.subscription))
        XCTAssertEqual(arrangement.sorted(ids, key: Arrangement.subscription, name: { "\($0)" }), [4, 1, 3, 2])
        // 1.x's JSON has no raised list.
        XCTAssertEqual(Arrangement.decode(#"{"pinned":[],"manual":[],"recent":[],"byName":false}"#).raised, [])
    }
}

/// 3.5.14 (battery): automatic groups test their servers no oftener than every ten minutes.
final class GroupIntervalTests: XCTestCase {
    func testDurationsParse() {
        XCTAssertEqual(ConfigBuilder.seconds("3m"), 180)
        XCTAssertEqual(ConfigBuilder.seconds("1m30s"), 90)
        XCTAssertEqual(ConfigBuilder.seconds("1h"), 3600)
        XCTAssertNil(ConfigBuilder.seconds("soon"))
        XCTAssertEqual(ConfigBuilder.duration(600), "10m")
        XCTAssertEqual(ConfigBuilder.duration(90), "90s")
    }

    func testProviderGroupsAreSlowedAndKeepAValidIdleTimeout() {
        let known: Set<String> = ["a", "b"]
        let fast: JSONValue = ["type": "urltest", "tag": "g", "outbounds": ["a", "b"], "interval": "3m", "idle_timeout": "5m"]
        let adapted = ConfigBuilder.Carried.adapt(fast, known: known)
        XCTAssertEqual(adapted["interval"], "10m")
        XCTAssertEqual(adapted["idle_timeout"], "30m")
        let slow: JSONValue = ["type": "urltest", "tag": "g", "outbounds": ["a", "b"], "interval": "1h", "idle_timeout": "2h"]
        XCTAssertEqual(ConfigBuilder.Carried.adapt(slow, known: known)["interval"], "60m")
        XCTAssertEqual(ConfigBuilder.Carried.adapt(slow, known: known)["idle_timeout"], "2h")
        let bare: JSONValue = ["type": "urltest", "tag": "g", "outbounds": ["a", "b"]]
        XCTAssertEqual(ConfigBuilder.Carried.adapt(bare, known: known)["interval"], "10m")
    }
}

/// 3.5.17: servers without a link are copied as JSON that imports again.
final class ServerExportTests: XCTestCase {
    func testXrayServersRoundTripAndLinksStayLinks() throws {
        let nodes = NodeAssembler.assemble(try ContentImporter.parse(ImportTests.xraySubscription).nodes)
        XCTAssertTrue(nodes.allSatisfy { $0.link == nil && $0.source != nil })
        let exported = try XCTUnwrap(ServerExport.text(nodes))
        XCTAssertEqual(exported.links, 0)
        XCTAssertEqual(exported.configs, nodes.count)
        let again = try ContentImporter.parse(exported.text).nodes
        XCTAssertEqual(again.count, nodes.count)
        XCTAssertEqual(Set(again.map(\.name)), Set(nodes.map(\.name)))

        let linked = NodeAssembler.assemble([try ShareLink.parse("trojan://pw@t.example:443#T")])
        let both = try XCTUnwrap(ServerExport.text(linked))
        XCTAssertEqual(both.text, "trojan://pw@t.example:443#T")
        XCTAssertEqual(both.configs, 0)
    }

    func testSingBoxServersBecomeASingBoxDocument() throws {
        let node = ServerNode(id: "s", name: "S", outbound: ["type": "shadowsocks", "tag": "s", "server": "s.example", "server_port": 8388, "method": "aes-256-gcm", "password": "pw"])
        let exported = try XCTUnwrap(ServerExport.text([node]))
        let again = try ContentImporter.parse(exported.text).nodes
        XCTAssertEqual(again.count, 1)
        XCTAssertNil(ServerExport.text([]))
    }
}

/// 3.5.23: the session's traffic over time.
final class TrafficTimelineTests: XCTestCase {
    func testEncodingRoundTrips() {
        var timeline = TrafficTimeline()
        timeline.append(.init(time: 1_000, up: 5, down: 7))
        timeline.append(.init(time: 1_120, up: 1 << 40, down: 3))
        XCTAssertEqual(TrafficTimeline(encoded: timeline.encoded), timeline)
        XCTAssertNil(TrafficTimeline(encoded: Data([1, 2, 3])))
    }

    func testDeltasFallIntoTheirColumnsAndSpreadOverSleep() {
        let timeline = TrafficTimeline(samples: [
            .init(time: 120, up: 10, down: 100), // first column
            .init(time: 600, up: 10, down: 500), // 400 over four columns asleep
        ])
        let buckets = timeline.buckets(from: 0)
        XCTAssertEqual(buckets.map(\.down), [100, 100, 100, 100, 100])
        XCTAssertEqual(buckets.map(\.up), [10, 0, 0, 0, 0])
        XCTAssertEqual(buckets.reduce(0) { $0 + $1.total }, 510)
    }

    func testTheAppsLatestTotalsAndACoreRestartCount() {
        let timeline = TrafficTimeline(samples: [.init(time: 120, up: 0, down: 1_000)])
        // The core started again: 300 since then; the app's own totals come last.
        let buckets = timeline.buckets(from: 0, now: .init(time: 240, up: 0, down: 300))
        XCTAssertEqual(buckets.map(\.down), [1_000, 300])
    }

    func testLongSessionsAreJoined() {
        let buckets = (0 ..< 720).map { TrafficTimeline.Bucket(start: Int64($0) * 120, up: 1, down: 1) }
        let joined = TrafficTimeline.coarsened(buckets, width: 120, limit: 60)
        XCTAssertEqual(joined.width, 120 * 15)
        XCTAssertEqual(joined.buckets.count, 48)
        XCTAssertEqual(joined.buckets.reduce(0) { $0 + $1.total }, 1_440)
    }
}
