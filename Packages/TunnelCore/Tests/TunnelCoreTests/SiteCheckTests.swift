@testable import TunnelCore
import XCTest

final class SiteCheckTests: XCTestCase {
    private typealias Key = RuleGroup.ServerKey

    /// What the built-in lists have, in these tests.
    private let lists: [String: [String]] = ["pt-ad-standard": ["ads.example"], "pt-doh": ["dns.example"], "pt-ru-domains": ["ya.example"], "pt-ru-ip": ["198.51.100.7"]]

    private func check(_ site: String, _ addresses: [String] = [], rules: [RoutingRule] = [], servers: [ServerNode] = [], change: (inout TunnelOptions) -> Void = { _ in }) throws -> SiteCheck {
        let subscription = Subscription(id: 1, name: "A", nodes: NodeAssembler.assemble([try ShareLink.parse("trojan://pw@a.example.com:443#A")]))
        var options = TunnelOptions()
        options.rules = rules
        options.ruleServers = servers
        options.subscriptionHosts = ["panel.example.org"]
        change(&options)
        let config = try ConfigBuilder.tunnel(subscription: subscription, selected: nil, options: options, probeExit: ProbeExit(port: 34567, username: "u", password: "p")).config
        return SiteCheck(site, addresses: addresses, in: config, rules: options.rules) { list, domain, addresses in
            (self.lists[list] ?? []).contains { entry in domain.map { $0 == entry || $0.hasSuffix("." + entry) } ?? false || addresses.contains(entry) }
        }
    }

    func testWithoutRules() throws {
        XCTAssertEqual(try check("youtube.com"), SiteCheck(way: .vpn, reason: .none))
        XCTAssertEqual(try check("a.ads.example"), SiteCheck(way: .blocked, reason: .ads))
        XCTAssertEqual(try check("dns.example"), SiteCheck(way: .blocked, reason: .encryptedDNS))
        XCTAssertEqual(try check("1.1.1.1"), SiteCheck(way: .blocked, reason: .encryptedDNS))
        XCTAssertEqual(try check("ya.example"), SiteCheck(way: .direct, reason: .russia))
        XCTAssertEqual(try check("192.168.1.1"), SiteCheck(way: .direct, reason: .localNetwork))
        XCTAssertEqual(try check("10.0.0.0/8"), SiteCheck(way: .direct, reason: .localNetwork))
        XCTAssertEqual(try check("panel.example.org"), SiteCheck(way: .vpn, reason: .subscription))
        XCTAssertEqual(try check("2606:4700:4700::1111"), SiteCheck(way: .blocked, reason: .ipv6))
    }

    /// The Russian list has addresses too: a site stands by the one it leads to.
    func testBothTheNameAndTheAddress() throws {
        XCTAssertEqual(try check("shop.example"), SiteCheck(way: .vpn, reason: .none))
        XCTAssertEqual(try check("shop.example", ["198.51.100.7"]), SiteCheck(way: .direct, reason: .russia))
        let rule = RoutingRule("198.51.100.0/24", .block)
        XCTAssertEqual(try check("shop.example", ["198.51.100.7"], rules: [rule]), SiteCheck(way: .blocked, reason: .rule(rule)))
    }

    func testSwitchedOff() throws {
        XCTAssertEqual(try check("ads.example") { $0.adBlocking = false }, SiteCheck(way: .vpn, reason: .none))
        XCTAssertEqual(try check("ya.example") { $0.bypassRussia = false }, SiteCheck(way: .vpn, reason: .none))
        XCTAssertEqual(try check("192.168.1.1") { $0.bypassPrivate = false }, SiteCheck(way: .vpn, reason: .none))
        XCTAssertEqual(try check("dns.example") { $0.blockEncryptedDNS = false }, SiteCheck(way: .vpn, reason: .none))
    }

    /// A network without the VPN: what no rule takes goes past it; the rules, the panels and the blocking stay.
    func testANetworkWithoutTheVPN() throws {
        let rules = [RoutingRule("bank.example", .proxy), RoutingRule("shut.example", .block)]
        func way(_ site: String) throws -> SiteCheck { try check(site, rules: rules) { $0.direct = true } }
        XCTAssertEqual(try way("youtube.com"), SiteCheck(way: .direct, reason: .none))
        XCTAssertEqual(try way("bank.example"), SiteCheck(way: .vpn, reason: .rule(rules[0])))
        XCTAssertEqual(try way("shut.example"), SiteCheck(way: .blocked, reason: .rule(rules[1])))
        XCTAssertEqual(try way("ads.example"), SiteCheck(way: .blocked, reason: .ads))
        XCTAssertEqual(try way("panel.example.org"), SiteCheck(way: .vpn, reason: .subscription))
    }

    func testAnEntryAlone() {
        XCTAssertTrue(SiteCheck.takes("yandex.ru", "music.yandex.ru"))
        XCTAssertFalse(SiteCheck.takes("yandex.ru", "notyandex.ru"))
        XCTAssertTrue(SiteCheck.takes("пример.рф", "www.пример.рф"))
        XCTAssertTrue(SiteCheck.takes("203.0.113.0/24", "shop.example", addresses: ["203.0.113.9"]))
        XCTAssertFalse(SiteCheck.takes("203.0.113.0/24", "shop.example"))
        XCTAssertTrue(SiteCheck.takes("203.0.113.9", "203.0.113.9"))
    }

    func testTheOwnersRules() throws {
        let rules = [RoutingRule("yandex.ru", .direct), RoutingRule("music.yandex.ru", .proxy), RoutingRule("tiktok.com", .block),
                     RoutingRule("ads.example", .proxy), RoutingRule("пример.рф", .direct), RoutingRule("203.0.113.0/24", .direct),
                     RoutingRule("203.0.113.8", .block), RoutingRule("2001:db8::/32", .proxy)]
        func way(_ site: String) throws -> SiteCheck { try check(site, rules: rules) }
        XCTAssertEqual(try way("www.yandex.ru"), SiteCheck(way: .direct, reason: .rule(rules[0])))
        XCTAssertEqual(try way("music.yandex.ru"), SiteCheck(way: .vpn, reason: .rule(rules[1])))
        XCTAssertEqual(try way("a.music.yandex.ru"), SiteCheck(way: .vpn, reason: .rule(rules[1])))
        XCTAssertEqual(try way("notyandex.ru"), SiteCheck(way: .vpn, reason: .none))
        XCTAssertEqual(try way("vm.tiktok.com"), SiteCheck(way: .blocked, reason: .rule(rules[2])))
        // Before the blocking of ads.
        XCTAssertEqual(try way("ads.example"), SiteCheck(way: .vpn, reason: .rule(rules[3])))
        XCTAssertEqual(try way("www.пример.рф"), SiteCheck(way: .direct, reason: .rule(rules[4])))
        XCTAssertEqual(try way("203.0.113.9"), SiteCheck(way: .direct, reason: .rule(rules[5])))
        XCTAssertEqual(try way("203.0.113.8"), SiteCheck(way: .blocked, reason: .rule(rules[6])))
        XCTAssertEqual(try way("2001:db8::5"), SiteCheck(way: .vpn, reason: .rule(rules[7])))
    }

    /// The first of two with the same entry, as in the tunnel; the subscription's own address whatever the rules say.
    func testWhichOfTwo() throws {
        let rules = [RoutingRule("ozon.ru", .direct), RoutingRule("ozon.ru", .block), RoutingRule("example.org", .block)]
        XCTAssertEqual(try check("ozon.ru", rules: rules), SiteCheck(way: .direct, reason: .rule(rules[0])))
        XCTAssertEqual(try check("panel.example.org", rules: rules), SiteCheck(way: .vpn, reason: .subscription))
        XCTAssertEqual(try check("www.example.org", rules: rules), SiteCheck(way: .blocked, reason: .rule(rules[2])))
    }

    func testAnotherServer() throws {
        let library = Library(subscriptions: [Subscription(id: 2, name: "B", nodes: NodeAssembler.assemble([try ShareLink.parse("trojan://pw@b.example.com:443#B")]))])
        let rules = [RoutingRule("claude.ai", .proxy, via: Key(subscription: 2, server: "B")), RoutingRule("gone.example", .proxy, via: Key(subscription: 2, server: "gone"))]
        let servers = library.servers(for: rules)
        XCTAssertEqual(try check("claude.ai", rules: rules, servers: servers), SiteCheck(way: .server(Key(subscription: 2, server: "B")), reason: .rule(rules[0])))
        // Its server is gone: shut.
        XCTAssertEqual(try check("gone.example", rules: rules, servers: servers), SiteCheck(way: .blocked, reason: .rule(rules[1])))
    }

    func testAddresses() {
        XCTAssertEqual(IPAddress.bytes("203.0.113.9"), [203, 0, 113, 9])
        XCTAssertEqual(IPAddress.bytes("::1"), Array(repeating: 0, count: 15) + [1])
        XCTAssertEqual(IPAddress.bytes("2001:db8::a:b"), [0x20, 1, 0x0D, 0xB8, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x0A, 0, 0x0B])
        XCTAssertEqual(IPAddress.bytes("::ffff:1.2.3.4"), Array(repeating: 0, count: 10) + [0xFF, 0xFF, 1, 2, 3, 4])
        XCTAssertNil(IPAddress.bytes("example.org"))
        XCTAssertTrue(IPAddress.network("172.16.0.0/12", has: [172, 31, 0, 1]))
        XCTAssertFalse(IPAddress.network("172.16.0.0/12", has: [172, 32, 0, 1]))
        XCTAssertTrue(IPAddress.network("0.0.0.0/0", has: [8, 8, 8, 8]))
        XCTAssertFalse(IPAddress.network("0.0.0.0/0", has: IPAddress.bytes("::1")!))
        XCTAssertTrue(IPAddress.isPrivate(IPAddress.bytes("fd00::1")!))
        XCTAssertFalse(IPAddress.isPrivate(IPAddress.bytes("2001:db8::1")!))
    }

    /// Every condition and every action the tunnel's rules are made of is known to the check; a new one must be taught to it.
    func testKnowsEveryCondition() throws {
        let subscription = Subscription(id: 1, name: "A", nodes: NodeAssembler.assemble([try ShareLink.parse("trojan://pw@a.example.com:443#A")]))
        var options = TunnelOptions()
        options.rules = [RoutingRule("a.example", .proxy), RoutingRule("b.example", .direct), RoutingRule("c.example", .block), RoutingRule("2001:db8::/32", .proxy)]
        options.subscriptionHosts = ["panel.example.org", "192.0.2.1"]
        options.serverHosts = ["b.example.com", "192.0.2.2"]
        let config = try ConfigBuilder.tunnel(subscription: subscription, selected: nil, options: options, probeExit: ProbeExit(port: 34567, username: "u", password: "p")).config
        func look(_ rule: JSONValue) {
            for (key, value) in rule.objectValue ?? [:] {
                if key == "rules" { value.arrayValue?.forEach(look) }
                XCTAssertTrue(SiteCheck.knows(key, value), key)
            }
            XCTAssertTrue(["route", "reject", "sniff", "hijack-dns"].contains(rule["action"]?.stringValue ?? "route"))
        }
        config.at("route", "rules")?.arrayValue?.forEach(look)
    }
}

final class NetworkPlanTests: XCTestCase {
    private let home = NetworkPlan.Way.server(.init(subscription: 1, server: "A")), away = NetworkPlan.Way.server(.init(subscription: 2, server: "B"))

    func testAsUsualUntilSomethingIsSet() {
        let plan = NetworkPlan()
        for network in [NetworkPlan.Network.cellular, .wifi("Home"), .wifi(nil), .other] { XCTAssertNil(plan.way(on: network)) }
        XCTAssertEqual(plan.set, [])
    }

    func testWays() {
        var plan = NetworkPlan()
        plan.cellular = .direct
        plan.wifi = away
        XCTAssertTrue(plan.add(" Home "))
        XCTAssertFalse(plan.add("Home"))
        XCTAssertFalse(plan.add("  "))
        // A line of its own that says nothing: as usual, not as the other networks.
        XCTAssertNil(plan.way(on: .wifi("Home")))
        XCTAssertEqual(plan.place(of: .wifi("Home")), .own("Home"))
        plan[.own("Home")] = home
        XCTAssertEqual(plan.way(on: .wifi("Home")), home)
        XCTAssertEqual(plan.way(on: .wifi("home")), away, "a network's name is exact")
        XCTAssertEqual(plan.way(on: .wifi(nil)), away)
        XCTAssertEqual(plan.way(on: .cellular), .direct)
        XCTAssertNil(plan.way(on: .other))
        XCTAssertEqual(plan.set, [.cellular, .wifi, .own("Home")])
        plan[.own("Work")] = home
        XCTAssertEqual(plan.own.map(\.name), ["Home"], "no line, nothing to set")
        plan.remove("Home")
        XCTAssertEqual(plan.way(on: .wifi("Home")), away)
    }

    func testServersAndStoring() throws {
        var plan = NetworkPlan()
        plan.wifi = home
        plan.add("Work")
        plan.add("Home")
        plan[.own("Home")] = home
        plan[.own("Work")] = away
        plan.cellular = .direct
        XCTAssertEqual(plan.servers, [.init(subscription: 1, server: "A"), .init(subscription: 2, server: "B")])
        XCTAssertEqual(try JSONDecoder().decode(NetworkPlan.self, from: JSONEncoder().encode(plan)), plan)
        XCTAssertEqual(try JSONDecoder().decode(NetworkPlan.self, from: JSONEncoder().encode(NetworkPlan())), NetworkPlan())
    }
}

final class NetworkTurnTests: XCTestCase {
    private typealias Key = NetworkPlan.Key
    private let a = Key(subscription: 1, server: "A"), b = Key(subscription: 1, server: "B"), c = Key(subscription: 2, server: "C")
    private var plan: NetworkPlan {
        var plan = NetworkPlan()
        plan.add("Home")
        plan[.own("Home")] = .server(a)
        plan.cellular = .direct
        return plan
    }

    /// The library's choice as it follows the turn.
    private func walk(_ turn: inout NetworkTurn, _ networks: [NetworkPlan.Network], from start: Key, plan: NetworkPlan, without gone: Set<Key> = []) -> [String] {
        var current = start
        return networks.map { network in
            if let next = turn.settle(plan, on: network, current: current, has: { !gone.contains($0) }) { current = next }
            return turn.way(plan, has: { !gone.contains($0) }) == .direct ? "direct" : current.server
        }
    }

    func testThereAndBack() {
        var turn = NetworkTurn()
        XCTAssertEqual(walk(&turn, [.wifi("Cafe"), .wifi("Home"), .other, .wifi("Home"), .cellular, .wifi("Cafe")], from: b, plan: plan), ["B", "A", "A", "A", "direct", "B"])
        XCTAssertNil(turn.usual)
    }

    /// The usual server is the network's own one: nothing changes.
    func testTheSameServer() {
        var turn = NetworkTurn()
        XCTAssertNil(turn.settle(plan, on: .wifi("Home"), current: a, has: { _ in true }))
        XCTAssertEqual(turn.usual, a)
        XCTAssertNil(turn.settle(plan, on: .wifi("Cafe"), current: a, has: { _ in true }))
    }

    func testChosenByHand() {
        var turn = NetworkTurn()
        XCTAssertEqual(turn.settle(plan, on: .wifi("Home"), current: b, has: { _ in true }), a)
        turn.choose()
        XCTAssertNil(turn.way(plan, has: { _ in true }))
        // As long as it is on this network; no network for a while is no other one.
        XCTAssertEqual(walk(&turn, [.wifi("Home"), .other, .wifi("Home"), .cellular, .wifi("Cafe"), .wifi("Home")], from: c, plan: plan), ["C", "C", "C", "direct", "C", "A"])
        XCTAssertEqual(turn.usual, c)
    }

    /// What is set for the network the iPhone is on acts at once, after a choice by hand too; what is set for another does not.
    func testReplanned() {
        var turn = NetworkTurn()
        _ = turn.settle(plan, on: .wifi("Home"), current: b, has: { _ in true })
        turn.choose()
        var next = plan
        next.wifi = .server(b)
        turn.plan(for: .wifi)
        XCTAssertTrue(turn.byHand)
        XCTAssertNil(turn.settle(next, on: .wifi("Home"), current: b, has: { _ in true }))
        next[.own("Home")] = .server(c)
        turn.plan(for: .own("Home"))
        XCTAssertEqual(turn.settle(next, on: .wifi("Home"), current: b, has: { _ in true }), c)
        // Taken out of the plan: as usual again.
        next.remove("Home")
        next.wifi = nil
        XCTAssertEqual(turn.settle(next, on: .wifi("Home"), current: c, has: { _ in true }), b)
        XCTAssertNil(turn.way(next, has: { _ in true }))
    }

    func testServersThatAreGone() {
        var turn = NetworkTurn()
        XCTAssertEqual(walk(&turn, [.wifi("Home")], from: b, plan: plan, without: [a]), ["B"])
        XCTAssertNil(turn.usual)
        XCTAssertEqual(turn.settle(plan, on: .wifi("Home"), current: b, has: { _ in true }), a)
        // The usual one is gone meanwhile: it stays on this.
        XCTAssertEqual(walk(&turn, [.wifi("Cafe")], from: a, plan: plan, without: [b]), ["A"])
    }

    func testStored() throws {
        var turn = NetworkTurn()
        _ = turn.settle(plan, on: .wifi("Home"), current: b, has: { _ in true })
        XCTAssertEqual(try JSONDecoder().decode(NetworkTurn.self, from: JSONEncoder().encode(turn)), turn)
    }
}
