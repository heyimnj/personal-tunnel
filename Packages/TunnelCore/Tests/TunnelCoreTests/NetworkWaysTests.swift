@testable import TunnelCore
import XCTest

/// 5.0 beta 8: «Сервер для каждой сети» in the tunnel, the app being closed.
final class NetworkWaysTests: XCTestCase {
    private typealias Key = NetworkPlan.Key
    private let a = Key(subscription: 1, server: "A"), b = Key(subscription: 2, server: "B")
    private var paths: SharedPaths!

    override func setUpWithError() throws {
        paths = SharedPaths(container: FileManager.default.temporaryDirectory.appendingPathComponent("ways-\(UUID().uuidString)", isDirectory: true))
        try paths.prepare()
    }

    override func tearDown() { try? FileManager.default.removeItem(at: paths.container) }

    private var plan: NetworkPlan {
        var plan = NetworkPlan()
        plan.add("Home")
        plan.add("Work")
        plan[.own("Home")] = .direct
        plan[.own("Work")] = .server(a)
        plan.cellular = .server(b)
        return plan
    }

    private func turn(_ network: NetworkPlan.Network, _ plan: NetworkPlan) -> NetworkTurn {
        var turn = NetworkTurn()
        turn.move(to: network, in: plan)
        return turn
    }

    private func store(_ plan: NetworkPlan, usual: String = "usual") throws {
        try NetworkWays.store([.init(way: nil, config: usual, xray: nil), .init(way: .direct, config: "direct", xray: nil),
                               .init(way: .server(a), config: "a", xray: "xray a"), .init(way: .server(b), config: "b", xray: nil)], for: plan, in: paths)
    }

    private func config(_ network: NetworkPlan.Network, _ ways: NetworkWays) throws -> String? {
        try ways.run(for: turn(network, ways.plan)).map { try String(contentsOf: paths.networkConfig($0.name), encoding: .utf8) }
    }

    func testEachNetworkHasItsConfiguration() throws {
        XCTAssertFalse(NetworkWays.exist(in: paths))
        XCTAssertNil(NetworkWays.read(from: paths))
        try store(plan)
        XCTAssertTrue(NetworkWays.exist(in: paths))
        let ways = try XCTUnwrap(NetworkWays.read(from: paths))
        XCTAssertEqual(ways.plan, plan)
        XCTAssertEqual(try config(.wifi("Home"), ways), "direct")
        XCTAssertEqual(try config(.wifi("Work"), ways), "a")
        XCTAssertEqual(try config(.wifi("Cafe"), ways), "usual")
        XCTAssertEqual(try config(.cellular, ways), "b")
        XCTAssertEqual(ways.run(for: NetworkTurn())?.way, nil, "no network yet: as usual")
        XCTAssertEqual(ways.run(for: turn(.wifi("Home"), plan))?.way, .direct)
        let work = try XCTUnwrap(ways.run(for: turn(.wifi("Work"), plan)))
        XCTAssertEqual(try String(contentsOf: paths.networkXray(work.name), encoding: .utf8), "xray a")
        XCTAssertFalse(FileManager.default.fileExists(atPath: paths.networkXray(try XCTUnwrap(ways.run(for: turn(.cellular, plan))).name).path))
        // Chosen by hand there: as usual.
        var hand = turn(.wifi("Work"), plan)
        hand.choose()
        XCTAssertEqual(ways.run(for: hand)?.way, .some(nil))
    }

    /// What is no longer named goes, what is the same stays as it was.
    func testStoredAnew() throws {
        try store(plan)
        let before = try XCTUnwrap(NetworkWays.read(from: paths))
        let kept = paths.networkConfig(try XCTUnwrap(before.run(for: turn(.cellular, plan))).name)
        let old = Date(timeIntervalSince1970: 1_000_000)
        try FileManager.default.setAttributes([.modificationDate: old], ofItemAtPath: kept.path)
        try store(plan, usual: "another")
        let after = try XCTUnwrap(NetworkWays.read(from: paths))
        XCTAssertEqual(try config(.wifi("Cafe"), after), "another")
        XCTAssertFalse(FileManager.default.fileExists(atPath: paths.networkConfig(try XCTUnwrap(before.run(for: NetworkTurn())).name).path))
        XCTAssertEqual(try FileManager.default.attributesOfItem(atPath: kept.path)[.modificationDate] as? Date, old, "written once")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: paths.networks.path).count, 6, "four configurations, one for Xray and the list")
        NetworkWays.remove(from: paths)
        XCTAssertFalse(NetworkWays.exist(in: paths))
        XCTAssertFalse(FileManager.default.fileExists(atPath: paths.networks.path))
    }

    /// The same configuration for two ways: going from one to the other loads nothing.
    func testTwoWaysAlike() throws {
        try NetworkWays.store([.init(way: nil, config: "same", xray: nil), .init(way: .server(b), config: "same", xray: nil), .init(way: .server(a), config: "same", xray: "x")],
                              for: plan, in: paths)
        let ways = try XCTUnwrap(NetworkWays.read(from: paths))
        XCTAssertEqual(ways.run(for: turn(.cellular, plan))?.name, ways.run(for: turn(.wifi("Cafe"), plan))?.name)
        XCTAssertNotEqual(ways.run(for: turn(.wifi("Work"), plan))?.name, ways.run(for: turn(.wifi("Cafe"), plan))?.name, "Xray's part counts")
    }

    /// A way that could not be stored (its server is gone, say) is as usual.
    func testNoConfiguration() throws {
        try NetworkWays.store([.init(way: nil, config: "usual", xray: nil)], for: plan, in: paths)
        let ways = try XCTUnwrap(NetworkWays.read(from: paths))
        for network in [NetworkPlan.Network.wifi("Home"), .wifi("Work"), .cellular] { XCTAssertEqual(try config(network, ways), "usual") }
    }

    func testTheModeComesFirst() {
        XCTAssertEqual(plan.following(.rules), plan)
        for mode in [TrafficMode.vpn, .direct] {
            let next = plan.following(mode)
            XCTAssertNil(next[.own("Home")])
            XCTAssertEqual(next[.own("Work")], .server(a))
            XCTAssertEqual(next.cellular, .server(b))
            XCTAssertEqual(next.own.map(\.name), ["Home", "Work"])
        }
    }

    // MARK: From one network to another

    /// The lines of the plan it goes through, as the tunnel finds them.
    private func walk(_ networks: [NetworkPlan.Network], from turn: NetworkTurn, _ walk: NetworkWalk = NetworkWalk()) -> [NetworkPlan.Place?] {
        var turn = turn, walk = walk
        return networks.map { network in
            if let next = walk.look(network, turn: turn, plan: plan) { turn = next }
            return turn.place
        }
    }

    func testFollows() {
        XCTAssertEqual(walk([.wifi("Home"), .other, .wifi("Home"), .cellular, .cellular, .wifi("Cafe"), .wifi("Work")], from: turn(.wifi("Home"), plan)),
                       [.own("Home"), .own("Home"), .own("Home"), .cellular, .cellular, .wifi, .own("Work")])
        // Nothing to say while the network stays: the app may have settled something else there meanwhile.
        var walk = NetworkWalk(), hand = turn(.cellular, plan)
        XCTAssertNil(walk.look(.cellular, turn: hand, plan: plan))
        hand.choose()
        XCTAssertNil(walk.look(.cellular, turn: hand, plan: plan))
        XCTAssertNil(walk.look(.other, turn: hand, plan: plan))
        XCTAssertNil(walk.look(.cellular, turn: hand, plan: plan), "no network for a while is no other one")
        XCTAssertEqual(walk.look(.wifi("Home"), turn: hand, plan: plan)?.byHand, false)
    }

    /// The names cannot be read in the tunnel: it takes the app's word for the network it was started on, no further.
    func testWithoutNames() {
        let home = turn(.wifi("Home"), plan)
        XCTAssertEqual(walk([.wifi(nil), .cellular, .wifi(nil)], from: home), [.own("Home"), .cellular, .wifi])
        XCTAssertEqual(walk([.wifi(nil), .other, .wifi(nil)], from: home), [.own("Home"), .own("Home"), .wifi])
        // Started without the app: whether it is that very network nobody knows.
        var alone = NetworkWalk()
        alone.forget()
        XCTAssertEqual(walk([.wifi(nil)], from: home, alone), [.wifi])
        // On cellular by the app's word, on a Wi-Fi in fact.
        XCTAssertEqual(walk([.wifi(nil)], from: turn(.cellular, plan)), [.wifi])
        // By the app's word it is none of those with lines of their own: that is no guess here either.
        let cafe = turn(.wifi("Cafe"), plan)
        var walk = NetworkWalk()
        XCTAssertNil(walk.look(.wifi(nil), turn: cafe, plan: plan))
        XCTAssertNil(walk.look(.wifi(nil), turn: cafe, plan: plan))
        XCTAssertEqual(walk.look(.cellular, turn: cafe, plan: plan)?.place, .cellular)
        XCTAssertEqual(walk.look(.wifi(nil), turn: turn(.cellular, plan), plan: plan)?.isGuess, true)
    }

    /// Nobody goes past the VPN on a guess.
    func testNeverDirectOnAGuess() {
        var plan = plan
        plan.wifi = .direct
        let has: (Key) -> Bool = { _ in true }
        XCTAssertEqual(turn(.wifi("Cafe"), plan).way(plan, has: has), .direct)
        XCTAssertNil(turn(.wifi(nil), plan).way(plan, has: has), "it may be the one at work, that has a server")
        plan.remove("Work")
        XCTAssertEqual(turn(.wifi(nil), plan).way(plan, has: has), .direct, "all of them are without it")
        plan.wifi = .server(b)
        XCTAssertEqual(turn(.wifi(nil), plan).way(plan, has: has), .server(b))
        // No names in the plan: nothing to guess.
        plan.remove("Home")
        plan.wifi = .direct
        XCTAssertFalse(turn(.wifi(nil), plan).isGuess)
        XCTAssertEqual(turn(.wifi(nil), plan).way(plan, has: has), .direct)
    }

    /// Without the VPN by the app's word, and the iPhone has slept since: it may be elsewhere.
    func testAsleep() throws {
        let home = turn(.wifi("Home"), plan)
        var walk = NetworkWalk()
        XCTAssertFalse(walk.isStale(home, plan: plan))
        XCTAssertNil(walk.look(.wifi(nil), turn: home, plan: plan))
        XCTAssertTrue(walk.isStale(home, plan: plan))
        XCTAssertFalse(walk.isStale(turn(.wifi("Work"), plan), plan: plan), "through a server it only stays on it")
        walk.forget()
        XCTAssertEqual(walk.look(.wifi(nil), turn: home, plan: plan)?.place, .wifi)
        // The same on one that is none of them, where the others go past the VPN: at work there is a server.
        var other = plan
        other.wifi = .direct
        let cafe = turn(.wifi("Cafe"), other)
        walk = NetworkWalk()
        XCTAssertNil(walk.look(.wifi(nil), turn: cafe, plan: other))
        XCTAssertTrue(walk.isStale(cafe, plan: other))
        walk.forget()
        let guess = walk.look(.wifi(nil), turn: cafe, plan: other)
        XCTAssertEqual(guess?.isGuess, true)
        XCTAssertNil(guess?.way(other, has: { _ in true }))
        XCTAssertFalse(walk.isStale(try XCTUnwrap(guess), plan: other), "once is enough")
        // Read by name, it is known.
        var named = NetworkWalk()
        XCTAssertNil(named.look(.wifi("Home"), turn: home, plan: plan))
        XCTAssertFalse(named.isStale(home, plan: plan))
    }

    /// At the edge of a network the core is not started over and over.
    func testPause() {
        var walk = NetworkWalk()
        let now = Date()
        var pauses: [TimeInterval] = []
        for _ in 0 ..< 6 {
            pauses.append(walk.pause(isHeld: false, now: now))
            walk.changed(now: now)
        }
        XCTAssertEqual(pauses, [2, 5, 15, 30, 60, 60])
        XCTAssertEqual(walk.pause(isHeld: true, now: now), 1, "what is held to a network that is gone waits for nothing")
        XCTAssertEqual(walk.pause(isHeld: false, now: now.addingTimeInterval(301)), 2)
    }

    // MARK: The app and the tunnel

    func testTold() throws {
        var tunnel = turn(.wifi("Cafe"), plan), app = NetworkTurn()
        XCTAssertEqual(app.settle(plan, on: .wifi("Work"), current: b, has: { _ in true }), a)
        XCTAssertFalse(app.agrees(with: tunnel))
        // The tunnel has gone back to the usual server: the app knows which that is.
        app.follow(tunnel)
        XCTAssertTrue(app.agrees(with: tunnel))
        XCTAssertEqual(app.settle(plan, current: a, has: { _ in true }), b)
        XCTAssertNil(app.usual)
        // Its configuration did not load: as usual there, until the next network.
        tunnel.move(to: .wifi("Work"), in: plan)
        tunnel.giveUp()
        app.follow(tunnel)
        XCTAssertNil(app.settle(plan, current: b, has: { _ in true }))
        XCTAssertTrue(tunnel.move(to: .cellular, in: plan))
        app.follow(tunnel)
        XCTAssertNil(app.settle(plan, current: b, has: { _ in true }), "the usual one is that network's own too")
        let word = NetworkWord(tunnel, date: Date(timeIntervalSince1970: 5))
        XCTAssertEqual(NetworkWord.decode(word.encoded()), word)
        XCTAssertNil(NetworkWord.decode(nil))
        XCTAssertNil(NetworkWord.decode(Data("{}".utf8)))
    }

    /// As (404) and PTLab 3.44 wrote it.
    func testAnOlderTurn() throws {
        let old = #"{"place":{"own":{"_0":"Home"}},"byHand":true,"usual":{"subscription":1,"server":"A"}}"#
        let turn = try JSONDecoder().decode(NetworkTurn.self, from: Data(old.utf8))
        XCTAssertEqual(turn.place, .own("Home"))
        XCTAssertTrue(turn.byHand)
        XCTAssertEqual(turn.usual, a)
        XCTAssertFalse(turn.isGuess)
    }

    // MARK: Without the VPN, on this network only

    func testHeldToItsInterface() throws {
        var options = TunnelOptions()
        options.direct = true
        let node = ServerNode(id: "A", name: "A", outbound: ["type": "vless", "tag": "A", "server": "one.example", "server_port": 443, "uuid": "b831381d-6324-4d53-ad4f-8cda48b30811"])
        let config = try ConfigBuilder.build(subscription: Subscription(id: 1, name: "S", nodes: [node]), selected: "A", options: options)
        let held = ConfigBuilder.direct(in: config, only: "en0")
        func bound(_ items: JSONValue?) -> [String: String?] {
            Dictionary((items?.arrayValue ?? []).map { ($0["tag"]?.stringValue ?? "", $0["bind_interface"]?.stringValue) }, uniquingKeysWith: { first, _ in first })
        }
        XCTAssertEqual(bound(held["outbounds"])["direct"], "en0")
        XCTAssertEqual(bound(held["outbounds"])["A"], .some(nil), "a rule through the VPN goes on as before")
        for (tag, interface) in bound(held.at("dns", "servers")) {
            let server = held.at("dns", "servers")?.arrayValue?.first { $0["tag"]?.stringValue == tag }
            XCTAssertEqual(interface != nil, server?["type"]?.stringValue != "group" && server?["detour"] == nil, tag)
        }
        XCTAssertEqual(bound(held.at("dns", "servers"))["dns-ru-1"], "en0")
        XCTAssertEqual(held["route"], config["route"])
    }
}
