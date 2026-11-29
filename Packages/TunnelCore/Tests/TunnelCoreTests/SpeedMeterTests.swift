import XCTest
@testable import TunnelCore

final class SpeedMeterTests: XCTestCase {
    /// 1 MB a second for 8 s is 8 Mbit/s.
    func testSteadyRate() {
        var meter = SpeedMeter()
        for tenth in 1...80 { meter.add(seconds: Double(tenth) / 10, bytes: Int64(tenth) * 100_000) }
        XCTAssertEqual(meter.steadyMbps ?? 0, 8, accuracy: 0.01)
        XCTAssertEqual(meter.currentMbps ?? 0, 8, accuracy: 0.01)
    }

    /// A slow first quarter (slow start, buffers) does not lower the figure.
    func testSlowStartLeftOut() {
        var meter = SpeedMeter()
        var total: Int64 = 0
        for tenth in 1...80 {
            total += tenth <= 20 ? 25_000 : 100_000
            meter.add(seconds: Double(tenth) / 10, bytes: total)
        }
        XCTAssertEqual(meter.steadyMbps ?? 0, 8, accuracy: 0.01)
    }

    /// A run too short to leave its start out is measured whole.
    func testShortRunMeasuredWhole() {
        var meter = SpeedMeter()
        meter.add(seconds: 0.2, bytes: 250_000)
        meter.add(seconds: 0.4, bytes: 500_000)
        XCTAssertEqual(meter.steadyMbps ?? 0, 10, accuracy: 0.01)
    }

    func testNothingMeasured() {
        XCTAssertNil(SpeedMeter().steadyMbps)
        XCTAssertNil(SpeedMeter().currentMbps)
    }

    /// Totals closer than 50 ms replace the last one: the list stays short.
    func testCloseSamplesCoalesce() {
        var meter = SpeedMeter()
        for millisecond in 1...1000 { meter.add(seconds: Double(millisecond) / 1000, bytes: Int64(millisecond) * 1000) }
        XCTAssertLessThanOrEqual(meter.samples.count, 25)
        XCTAssertEqual(meter.bytes, 1_000_000)
        XCTAssertEqual(meter.seconds, 1, accuracy: 0.0001)
    }

    func testFormat() {
        XCTAssertEqual(SpeedMeter.format(93.44), "93.4")
        XCTAssertEqual(SpeedMeter.format(412.4), "412")
    }
}
