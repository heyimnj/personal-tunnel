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

final class TimelineIdleTests: XCTestCase {
    private func buckets(_ totals: [Int64]) -> [TrafficTimeline.Bucket] {
        totals.enumerated().map { TrafficTimeline.Bucket(start: Int64($0.offset) * 60, up: 0, down: $0.element) }
    }

    func testLongQuietSpellBecomesOneBreak() {
        let (joined, gaps) = TrafficTimeline.collapsingIdle(buckets([5, 0, 0, 0, 0, 0, 7, 0, 0, 3]), minimumRun: 4)
        XCTAssertEqual(joined.map(\.down), [5, 0, 7, 0, 0, 3])
        XCTAssertEqual(gaps, [1])
        XCTAssertEqual(joined[1].start, 60)
        XCTAssertEqual(joined[2].start, 360)
    }

    func testQuietEndAndNothingToJoin() {
        XCTAssertEqual(TrafficTimeline.collapsingIdle(buckets([1, 0, 0, 0, 0]), minimumRun: 4).gaps, [1])
        let plain = TrafficTimeline.collapsingIdle(buckets([1, 2, 0, 3]), minimumRun: 4)
        XCTAssertEqual(plain.buckets.map(\.down), [1, 2, 0, 3])
        XCTAssertTrue(plain.gaps.isEmpty)
        XCTAssertTrue(TrafficTimeline.collapsingIdle([], minimumRun: 4).buckets.isEmpty)
    }
}

final class TimelineRecentTests: XCTestCase {
    /// The app's last seconds come after the stored points, worked back from now.
    func testRecentSecondsFollowTheStoredPoints() {
        let stored = TrafficTimeline(samples: [.init(time: 100, up: 0, down: 1_000)])
        let now = TrafficTimeline.Sample(time: 110, up: 30, down: 1_600)
        let recent = stored.appendingRecent(down: [100, 200, 300], up: [10, 10, 10], now: now)
        XCTAssertEqual(recent.samples.map(\.time), [100, 108, 109, 110])
        XCTAssertEqual(recent.samples.last, now)
        XCTAssertEqual(recent.samples[1], .init(time: 108, up: 10, down: 1_100))
    }

    /// Speeds that add up to more than the totals moved: no point below the stored one.
    func testNoFallBelowTheStoredPoint() {
        let stored = TrafficTimeline(samples: [.init(time: 100, up: 0, down: 1_000)])
        let recent = stored.appendingRecent(down: [900, 900], up: [0, 0], now: .init(time: 105, up: 0, down: 1_200))
        XCTAssertEqual(recent.samples.map(\.time), [100, 105])
    }
}
