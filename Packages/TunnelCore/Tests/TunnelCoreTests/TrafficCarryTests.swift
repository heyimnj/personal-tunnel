import XCTest
@testable import TunnelCore

final class TrafficCarryTests: XCTestCase {
    func testRoundTrip() {
        let carry = TrafficCarry(started: 1_800_000_000, generation: 3, up: 28 * 1_048_576, down: 1_900 * 1_048_576)
        XCTAssertEqual(carry.encoded.count, 32)
        XCTAssertEqual(TrafficCarry(encoded: carry.encoded), carry)
        XCTAssertNil(TrafficCarry(encoded: Data([1, 2, 3])))
        XCTAssertNil(TrafficCarry(encoded: Data()))
    }

    func testAddingKeepsTheSessionAndCountsGenerations() {
        let first = TrafficCarry(started: 100).adding(up: 10, down: 1_000)
        let second = first.adding(up: 5, down: -1)
        XCTAssertEqual(second, TrafficCarry(started: 100, generation: 2, up: 15, down: 1_000))
    }

    /// The extension's timeline notes the carry plus the running counters: a reload
    /// no longer looks like a fall to zero, nothing between the last point and it is lost.
    func testTimelineAcrossAReload() {
        let carry = TrafficCarry(started: 0).adding(up: 0, down: 3_000)
        let timeline = TrafficTimeline(samples: [
            .init(time: 120, up: 0, down: 2_000),
            .init(time: 240, up: 0, down: carry.down + 500),
        ])
        let buckets = timeline.buckets(from: 0, width: 120)
        XCTAssertEqual(buckets.map(\.down), [2_000, 1_500])
    }
}
