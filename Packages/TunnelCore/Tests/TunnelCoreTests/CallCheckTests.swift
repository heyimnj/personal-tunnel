import XCTest
@testable import TunnelCore

final class CallCheckTests: XCTestCase {
    func testSTUNQuestionAndItsAnswer() {
        let transaction = [UInt8](1 ... 12)
        let question = STUN.request(transaction: transaction)
        XCTAssertEqual([UInt8](question), [0, 1, 0, 0, 0x21, 0x12, 0xA4, 0x42] + transaction)
        let answer = Data([1, 1, 0, 12, 0x21, 0x12, 0xA4, 0x42] + transaction + [0, 0x20, 0, 8, 0, 1, 1, 2, 3, 4, 5, 6])
        XCTAssertTrue(STUN.answers(answer, transaction: transaction))
        // A slice of a longer buffer, another call's answer, the question itself, a cut one.
        XCTAssertTrue(STUN.answers((Data([9, 9]) + answer).dropFirst(2), transaction: transaction))
        XCTAssertFalse(STUN.answers(answer, transaction: [UInt8](2 ... 13)))
        XCTAssertFalse(STUN.answers(question, transaction: transaction))
        XCTAssertFalse(STUN.answers(answer.prefix(19), transaction: transaction))
    }

    func testTheAddressACallLeavesBy() {
        let head: [UInt8] = [1, 1, 0, 24, 0x21, 0x12, 0xA4, 0x42] + [UInt8](1 ... 12)
        // SOFTWARE of five bytes with its padding, then XOR-MAPPED-ADDRESS of 203.0.113.7:3478.
        let software: [UInt8] = [0x80, 0x22, 0, 5, 1, 2, 3, 4, 5, 0, 0, 0]
        let mapped: [UInt8] = [0, 0x20, 0, 8, 0, 1, 0x0D ^ 0x21, 0x96 ^ 0x12, 203 ^ 0x21, 0 ^ 0x12, 113 ^ 0xA4, 7 ^ 0x42]
        XCTAssertEqual(STUN.mapped(Data(head + software + mapped)), "203.0.113.7")
        XCTAssertEqual(STUN.mapped((Data([7]) + Data(head + mapped)).dropFirst()), "203.0.113.7")
        XCTAssertNil(STUN.mapped(Data(head + software)))
        XCTAssertNil(STUN.mapped(Data(head + mapped.dropLast())))
        XCTAssertNil(STUN.mapped(Data(head)))
        XCTAssertNil(STUN.mapped(Data()))
    }

    func testWhereSitesPlaceTheServer() {
        let trace = ServerPlace.trace("fl=1f1\nh=speed.cloudflare.com\nip=203.0.113.7\nts=1.2\nvisit_scheme=https\nuag=a=b\ncolo=ARN\nloc=EE\nwarp=off\n")
        XCTAssertEqual(trace?.country, "EE")
        XCTAssertEqual(trace?.address, "203.0.113.7")
        XCTAssertNil(ServerPlace.trace("ip=203.0.113.7\nloc=XX\n"))
        XCTAssertNil(ServerPlace.trace("<html>blocked</html>"))
        func google(_ text: String) -> String? { ServerPlace.google(Data(text.utf8)) }
        XCTAssertEqual(google(")]}'\n\n[[\"yt.sw.adr\",null,[[[\"en\",\"RU\",null,\"203.0.113.7\",null,\"Robot\"]]]]]"), "RU")
        XCTAssertEqual(google("[[\"yt.sw.adr\",null,[[[\"ru\",\"EE\",null,\"203.0.113.7\"],[\"en\",\"US\",null,null]]]]]"), "EE")
        XCTAssertNil(google(")]}'\n\n[[\"yt.sw.adr\",null,[[[\"en\",null,null,\"203.0.113.7\"]]]]]"))
        XCTAssertNil(google("<!doctype html>"))
        XCTAssertNil(google(""))
    }

    func testUDPSessionsInTheReport() {
        XCTAssertEqual(UDPSession.host(of: "203.0.113.7:3478"), "203.0.113.7")
        XCTAssertEqual(UDPSession.host(of: "[2001:db8::5]:443"), "2001:db8::5")
        XCTAssertEqual(UDPSession.host(of: "203.0.113.7"), "203.0.113.7")
        XCTAssertEqual(UDPSession.port(of: "203.0.113.7:3478"), 3478)
        XCTAssertEqual(UDPSession.port(of: "[2001:db8::5]:443"), 443)
        XCTAssertEqual(UDPSession.port(of: "203.0.113.7"), 0)
        let start = Date(timeIntervalSince1970: 1_798_000_000)
        let silent = UDPSession(started: start.addingTimeInterval(5), ended: start.addingTimeInterval(19), kind: "stun", port: 3478, way: "vless", sent: 840, received: 0)
        let talking = UDPSession(started: start, kind: "", port: 50_000, way: "hysteria2", sent: 1_200_000, received: 800)
        let lines = UDPSession.lines([silent, talking], now: start.addingTimeInterval(60), timeZone: TimeZone(identifier: "UTC")!)
        let clock = DateFormatter()
        clock.locale = Locale(identifier: "en_US_POSIX")
        clock.timeZone = TimeZone(identifier: "UTC")
        clock.dateFormat = "HH:mm:ss"
        XCTAssertEqual(lines, [
            "\(clock.string(from: start)) udp, 50000, hysteria2, ↑\(Format.bytes(1_200_000)) ↓800 B, 60 s, открыт",
            "\(clock.string(from: silent.started)) stun, 3478, vless, ↑840 B ↓0 B, 14 s, без ответа",
        ])
        XCTAssertEqual(UDPSession.lines([silent, talking], limit: 1, now: start).count, 1)
        XCTAssertEqual(UDPSession.lines([]), [])
    }

    /// 5.0 beta 6: a session that ended while the app was away is not open for good.
    func testUDPSessionsThatEndedUnseen() {
        let start = Date(timeIntervalSince1970: 1_798_000_000)
        func session(_ from: TimeInterval, _ to: TimeInterval? = nil) -> UDPSession {
            UDPSession(started: start.addingTimeInterval(from), ended: to.map(start.addingTimeInterval), kind: "stun", port: 3478, way: "vless", sent: 900, received: 40)
        }
        var sessions = ["gone": session(0), "open": session(10), "ended": session(20, 25), "later": session(100)]
        UDPSession.close(&sessions, except: ["open"], lastSeen: start.addingTimeInterval(60))
        XCTAssertEqual(sessions["gone"]?.ended, start.addingTimeInterval(60))
        XCTAssertEqual(sessions["gone"]?.endUnseen, true)
        XCTAssertEqual(sessions["open"], session(10))
        XCTAssertEqual(sessions["ended"], session(20, 25))
        // Begun after the app last looked: it ends no earlier than it began.
        XCTAssertEqual(sessions["later"]?.ended, start.addingTimeInterval(100))
        let lines = UDPSession.lines(Array(sessions.values), now: start.addingTimeInterval(4_000), timeZone: TimeZone(identifier: "UTC")!)
        XCTAssertTrue(lines[0].hasSuffix("↑900 B ↓40 B, 60+ s"), lines[0])
        XCTAssertTrue(lines[1].hasSuffix("3990 s, открыт"), lines[1])
        XCTAssertTrue(lines[2].hasSuffix("5 s"), lines[2])
        UDPSession.close(&sessions, lastSeen: start.addingTimeInterval(5_000))
        XCTAssertFalse(sessions.values.contains { $0.ended == nil })
        XCTAssertEqual(sessions["gone"]?.ended, start.addingTimeInterval(60))
    }
}

final class KillSwitchCheckTests: XCTestCase {
    func testVerdict() {
        XCTAssertEqual(KillSwitchCheck.verdict([.held, .held], vpnAnswers: true), .holds)
        XCTAssertEqual(KillSwitchCheck.verdict([.held, .passed], vpnAnswers: true), .leaks)
        // Past the VPN is past the VPN, whatever the VPN itself does.
        XCTAssertEqual(KillSwitchCheck.verdict([.passed], vpnAnswers: false), .leaks)
        // No network at all is not a kill switch at work.
        XCTAssertEqual(KillSwitchCheck.verdict([.held, .held], vpnAnswers: false), .unclear)
        XCTAssertEqual(KillSwitchCheck.verdict([], vpnAnswers: true), .unclear)
    }

    func testOutcome() throws {
        for address in ["192.168.1.20", "10.12.0.3", "2a00:1450::5", "fe80::1%en0"] { XCTAssertEqual(KillSwitchCheck.outcome(connectedFrom: address), .passed, address) }
        for address in [nil, "", "172.19.0.1", "fdfe:dcba:9876::1", "FDFE:dcba:9876::1%utun4"] { XCTAssertEqual(KillSwitchCheck.outcome(connectedFrom: address), .held, address ?? "nil") }
        // The addresses above are the tunnel's own, as the configuration has them.
        let node = NodeAssembler.assemble([try ShareLink.parse("vless://11111111-2222-3333-4444-555555555555@a.example.com:443?security=none#A")])
        let config = try ConfigBuilder.build(subscription: Subscription(id: 1, name: "A", nodes: node), selected: nil, options: TunnelOptions())
        for address in config["inbounds"]?[0]?["address"]?.stringList ?? ["?"] {
            XCTAssertEqual(KillSwitchCheck.outcome(connectedFrom: address.split(separator: "/").first.map(String.init)), .held, address)
        }
    }
}
