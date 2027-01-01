@testable import TunnelCore
import XCTest

final class AutoChoiceTests: XCTestCase {
    private typealias Key = AutoChoice.Key

    private func subscription(_ id: Int64, _ names: [String]) throws -> Subscription {
        let nodes = try names.map { try ShareLink.parse("vless://00000000-0000-4000-8000-000000000001@\($0).example.com:443?security=tls&type=tcp#\($0)") }
        return Subscription(id: id, name: "S\(id)", nodes: NodeAssembler.assemble(nodes))
    }

    private func key(_ subscription: Subscription, _ index: Int) -> Key { Key(subscription: subscription.id, server: subscription.nodes[index].id) }

    func testAllTakePartUntilSomethingIsChosen() throws {
        let one = try subscription(1, ["a", "b", "c"]), two = try subscription(2, ["d"])
        let choice = AutoChoice()
        XCTAssertEqual(choice.count(in: [one, two]), 4)
        XCTAssertTrue(choice.has(one.nodes[1].id, in: 1))
        XCTAssertEqual(choice.switching, .failure)
    }

    func testAServerTakenOutAndOneThatComesLater() throws {
        var choice = AutoChoice()
        let one = try subscription(1, ["a", "b", "c"])
        choice.pick(false, [one.nodes[0].id], in: 1)
        XCTAssertEqual(choice.count(in: one), 2)
        XCTAssertFalse(choice.has(one.nodes[0].id, in: 1))
        // The rest of the subscription: with what an update brings.
        let later = try subscription(1, ["a", "b", "c", "e"])
        XCTAssertEqual(choice.count(in: later), 3)
        XCTAssertTrue(choice.has(later.nodes[3].id, in: 1))
    }

    func testOnlyTheOnesPicked() throws {
        var choice = AutoChoice()
        let one = try subscription(1, ["a", "b", "c"])
        choice.pickAll(false, in: 1)
        XCTAssertEqual(choice.count(in: one), 0)
        choice.pick(true, [one.nodes[2].id], in: 1)
        XCTAssertEqual(choice.count(in: one), 1)
        // What an update brings has not been picked.
        XCTAssertEqual(choice.count(in: try subscription(1, ["a", "b", "c", "e"])), 1)
        choice.pick(false, [one.nodes[2].id], in: 1)
        XCTAssertEqual(choice.count(in: one), 0)
    }

    func testOffKeepsWhatWasPicked() throws {
        var choice = AutoChoice()
        let one = try subscription(1, ["a", "b", "c"])
        choice.pick(false, [one.nodes[0].id], in: 1)
        choice.set(false, for: 1)
        XCTAssertEqual(choice.count(in: one), 0)
        XCTAssertTrue(choice.part(of: 1).picks(one.nodes[1].id))
        choice.set(true, for: 1)
        XCTAssertEqual(choice.count(in: one), 2)
    }

    func testPickingComesToTheWholeOrToNothing() throws {
        let one = try subscription(1, ["a", "b"])
        var choice = AutoChoice()
        choice.pickAll(false, in: 1)
        choice.pick(true, one.nodes.map(\.id), in: 1)
        choice.settle(one)
        XCTAssertEqual(choice, AutoChoice())
        // Later servers are in again.
        XCTAssertEqual(choice.count(in: try subscription(1, ["a", "b", "c"])), 3)

        choice.pick(false, one.nodes.map(\.id), in: 1)
        choice.settle(one)
        XCTAssertFalse(choice.part(of: 1).isOn)
        choice.set(true, for: 1)
        XCTAssertEqual(choice.count(in: one), 2)

        choice.pick(false, [one.nodes[0].id], in: 1)
        let some = choice
        choice.settle(one)
        XCTAssertEqual(choice, some)
    }

    func testWhatIsGoneIsForgotten() {
        var choice = AutoChoice()
        choice.set(false, for: 1)
        choice.set(false, for: 2)
        choice.forget(allBut: [2, 3])
        XCTAssertEqual(Set(choice.parts.keys), [2])
    }

    func testTheFastestIsChosen() throws {
        let one = try subscription(1, ["a", "b", "c"]), two = try subscription(2, ["d"])
        var choice = AutoChoice()
        let pings: [Key: ProbeResult] = [key(one, 0): .delay(90), key(one, 1): .delay(40), key(one, 2): .failed(.timeout), key(two, 0): .delay(30)]
        XCTAssertEqual(choice.best(of: [one, two]) { pings[$0] }, key(two, 0))
        choice.set(false, for: 2)
        XCTAssertEqual(choice.best(of: [one, two]) { pings[$0] }, key(one, 1))
        XCTAssertEqual(choice.best(of: [one, two], but: [key(one, 1)]) { pings[$0] }, key(one, 0))
        choice.set(false, for: 1)
        XCTAssertNil(choice.best(of: [one, two]) { pings[$0] })
    }

    func testWithoutPings() throws {
        let one = try subscription(1, ["a", "b", "c"])
        let choice = AutoChoice()
        XCTAssertEqual(choice.best(of: [one]) { _ in nil }, key(one, 0))
        XCTAssertEqual(choice.best(of: [one], current: key(one, 2)) { _ in nil }, key(one, 2))
        // One that answered goes before those nobody asked; one that did not is never chosen.
        XCTAssertEqual(choice.best(of: [one]) { $0 == self.key(one, 1) ? .delay(900) : nil }, key(one, 1))
        XCTAssertNil(choice.best(of: [one]) { _ in .failed(.timeout) })
    }

    func testItStaysWhileItAnswers() throws {
        let one = try subscription(1, ["a", "b"])
        var choice = AutoChoice()
        var pings: [Key: ProbeResult] = [key(one, 0): .delay(300), key(one, 1): .delay(20)]
        XCTAssertNil(choice.next(from: key(one, 0), of: [one]) { pings[$0] })
        choice.switching = .faster
        XCTAssertEqual(choice.next(from: key(one, 0), of: [one]) { pings[$0] }, key(one, 1))
        // Not for a little: the ping of one and the same server wanders by this much.
        pings[key(one, 0)] = .delay(60)
        XCTAssertNil(choice.next(from: key(one, 0), of: [one]) { pings[$0] })
        pings[key(one, 0)] = nil
        XCTAssertNil(choice.next(from: key(one, 0), of: [one]) { pings[$0] })
        choice.switching = .failure
        pings[key(one, 0)] = .failed(.timeout)
        XCTAssertEqual(choice.next(from: key(one, 0), of: [one]) { pings[$0] }, key(one, 1))
        pings[key(one, 1)] = .failed(.timeout)
        XCTAssertNil(choice.next(from: key(one, 0), of: [one]) { pings[$0] })
    }

    func testOneThatFellIsLeftAndNotComeBackTo() throws {
        let one = try subscription(1, ["a", "b", "c"])
        var choice = AutoChoice()
        let pings: [Key: ProbeResult] = [key(one, 0): .delay(20), key(one, 1): .delay(90), key(one, 2): .delay(200)]
        // It answered the last ping and does not answer now.
        XCTAssertEqual(choice.next(from: key(one, 0), of: [one], but: [key(one, 0)]) { pings[$0] }, key(one, 1))
        choice.switching = .faster
        XCTAssertNil(choice.next(from: key(one, 1), of: [one], but: [key(one, 0)]) { pings[$0] })
        XCTAssertEqual(choice.next(from: key(one, 1), of: [one]) { pings[$0] }, key(one, 0))
        XCTAssertNil(choice.next(from: key(one, 0), of: [one], but: Set((0 ..< 3).map { key(one, $0) })) { pings[$0] })
    }

    func testOneThatTakesNoPartIsLeft() throws {
        let one = try subscription(1, ["a", "b"])
        var choice = AutoChoice()
        choice.pick(false, [one.nodes[0].id], in: 1)
        XCTAssertEqual(choice.next(from: key(one, 0), of: [one]) { _ in .delay(20) }, key(one, 1))
        // And one that an update took away.
        XCTAssertEqual(AutoChoice().next(from: Key(subscription: 1, server: "gone"), of: [one]) { _ in .delay(20) }, key(one, 0))
    }

    func testWhomToAskOnceTheServerIsSilent() throws {
        let one = try subscription(1, ["a", "b", "c", "e"]), two = try subscription(2, ["d", "f", "g"]), three = try subscription(3, ["h"])
        var choice = AutoChoice()
        let pings: [Key: ProbeResult] = [key(one, 0): .delay(90), key(one, 1): .failed(.timeout), key(two, 0): .delay(30), key(two, 2): .failed(.dns)]
        // One of each subscription; then the fastest, the untested by turns, those that were silent.
        XCTAssertEqual(choice.candidates(of: [one, two, three], limit: 10) { pings[$0] },
                       [key(two, 0), key(one, 0), key(three, 0), key(one, 2), key(two, 1), key(one, 3), key(one, 1), key(two, 2)])
        XCTAssertEqual(choice.candidates(of: [one, two, three], limit: 4) { pings[$0] }, [key(two, 0), key(one, 0), key(three, 0), key(one, 2)])
        XCTAssertEqual(choice.candidates(of: [one, two, three], limit: 2) { pings[$0] }, [key(two, 0), key(one, 0)])
        // A provider nobody has tested is asked at once, whatever the others showed.
        let fast = try subscription(4, (1 ... 30).map { "s\($0)" })
        let asked = choice.candidates(of: [fast, three], limit: 10) { $0.subscription == 4 ? .delay(20 + (Int($0.server.dropFirst()) ?? 0)) : nil }
        XCTAssertEqual(asked.count, 10)
        XCTAssertTrue(asked.contains(key(three, 0)))
        // The next ten: again one of each that has any left.
        XCTAssertEqual(choice.candidates(of: [one, two, three], but: [key(two, 0), key(one, 0), key(three, 0), key(one, 2)], limit: 2) { pings[$0] },
                       [key(one, 3), key(two, 1)])
        // Not the one in use, not those asked already, and none that takes no part.
        choice.set(false, for: 3)
        choice.pick(false, [one.nodes[2].id], in: 1)
        XCTAssertEqual(choice.candidates(of: [one, two, three], but: [key(two, 0)], limit: 3) { pings[$0] }, [key(one, 0), key(two, 1), key(one, 3)])
        XCTAssertEqual(choice.candidates(of: [], limit: 10) { pings[$0] }, [])
        choice.set(false, for: 1)
        choice.set(false, for: 2)
        XCTAssertEqual(choice.candidates(of: [one, two, three], limit: 10) { pings[$0] }, [])
    }

    func testWhoIsStillThere() throws {
        let one = try subscription(1, ["a", "b"])
        var choice = AutoChoice()
        XCTAssertTrue(choice.holds(key(one, 0), in: [one]))
        XCTAssertFalse(choice.holds(key(one, 0), in: []))
        XCTAssertFalse(choice.holds(Key(subscription: 1, server: "gone"), in: [one]))
        choice.pick(false, [one.nodes[0].id], in: 1)
        XCTAssertFalse(choice.holds(key(one, 0), in: [one]))
    }

    func testStored() throws {
        var choice = AutoChoice(switching: .faster)
        choice.pick(false, ["x"], in: 7)
        choice.set(false, for: 9)
        XCTAssertEqual(try JSONDecoder().decode(AutoChoice.self, from: JSONEncoder().encode(choice)), choice)
        XCTAssertEqual(try JSONDecoder().decode(AutoChoice.self, from: Data("{}".utf8)), AutoChoice())
        // Stored by a later version.
        XCTAssertEqual(try JSONDecoder().decode(AutoChoice.self, from: Data(#"{"switching":"weekly","more":1}"#.utf8)), AutoChoice())
        // PTLab 3.46: how often a faster one is looked for. Kept from before it could be chosen: the usual; never too often.
        choice.interval = 30
        XCTAssertEqual(try JSONDecoder().decode(AutoChoice.self, from: JSONEncoder().encode(choice)), choice)
        XCTAssertEqual(try JSONDecoder().decode(AutoChoice.self, from: Data(#"{"switching":"faster"}"#.utf8)).interval, 10)
        XCTAssertEqual(try JSONDecoder().decode(AutoChoice.self, from: Data(#"{"interval":1}"#.utf8)).interval, 5)
        XCTAssertEqual(try JSONDecoder().decode(AutoChoice.self, from: Data(#"{"interval":"soon"}"#.utf8)).interval, 10)
        XCTAssertTrue(AutoChoice.intervals.contains(AutoChoice.usualInterval))
    }
}
