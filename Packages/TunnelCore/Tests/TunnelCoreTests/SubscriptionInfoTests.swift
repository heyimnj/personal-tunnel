import XCTest
@testable import TunnelCore

final class SubscriptionInfoTests: XCTestCase {
    func testKeepsLastUsageWhenThePanelSaysNothing() {
        var previous = SubscriptionInfo()
        previous.downloadBytes = 100
        previous.uploadBytes = 5
        previous.totalBytes = 1000
        previous.expiresAt = Date(timeIntervalSince1970: 2_000_000_000)
        var fresh = SubscriptionInfo()
        fresh.supportURL = "https://example.com/support"
        let merged = fresh.keepingUsage(of: previous)
        XCTAssertEqual(merged.usedBytes, 105)
        XCTAssertEqual(merged.totalBytes, 1000)
        XCTAssertEqual(merged.expiresAt, previous.expiresAt)
        XCTAssertEqual(merged.supportURL, "https://example.com/support")
    }

    func testNewUsageReplacesTheOld() {
        var previous = SubscriptionInfo()
        previous.downloadBytes = 100
        previous.totalBytes = 1000
        var fresh = SubscriptionInfo()
        fresh.downloadBytes = 300
        let merged = fresh.keepingUsage(of: previous)
        XCTAssertEqual(merged.downloadBytes, 300)
        XCTAssertNil(merged.totalBytes)
    }
}
