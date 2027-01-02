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

    /// 5.0 beta 13 (the audit of 02.01): the subscription is over, and the panel answers with a message instead of servers.
    func testAnAnswerWithoutServersBringsItsFigures() {
        var previous = SubscriptionInfo()
        previous.downloadBytes = 100
        previous.totalBytes = 1000
        previous.expiresAt = Date(timeIntervalSince1970: 1_700_000_000)
        previous.announcement = "Серверы обновляются каждый день."
        previous.supportURL = "https://example.com/support"
        var fresh = SubscriptionInfo()
        _ = SubscriptionHeaders.parse(["Subscription-Userinfo": "upload=0; download=1000; total=1000; expire=1700000500"], into: &fresh)
        let merged = fresh.over(previous)
        XCTAssertEqual(merged.usedBytes, 1000)
        XCTAssertEqual(merged.expiresAt, Date(timeIntervalSince1970: 1_700_000_500))
        XCTAssertEqual(merged.announcement, previous.announcement)
        XCTAssertEqual(merged.supportURL, previous.supportURL)
        // Nothing said: nothing lost.
        XCTAssertEqual(SubscriptionInfo().over(previous), previous)
    }

    func testTheProvidersMessageIsKeptWithTheSubscription() throws {
        var subscription = Subscription(id: 1, name: "a")
        XCTAssertNil(subscription.providerNote)
        subscription.info.announcement = " Описание \n"
        XCTAssertEqual(subscription.providerNote, "Описание")
        subscription.refusal = "Подписка закончилась"
        XCTAssertEqual(subscription.providerNote, "Подписка закончилась\n\nОписание")
        XCTAssertEqual(try JSONDecoder().decode(Subscription.self, from: JSONEncoder().encode(subscription)), subscription)
        // A library written before it, or by 4.0.4.
        XCTAssertNil(try JSONDecoder().decode(Subscription.self, from: Data(#"{"id":1}"#.utf8)).refusal)
    }

    func testTheProvidersWordsAreToldFromOtherErrors() {
        func error(_ text: String) -> ImportError? {
            do { _ = try ContentImporter.parse(text); return nil } catch { return error as? ImportError }
        }
        XCTAssertEqual(error("vless://0b7e0f63-3a0e-4f0e-9a55-3c9b1b6f5b11@0.0.0.0:1?type=tcp#Подписка истекла")?.fromProvider, true)
        XCTAssertEqual(error("<html><body>Вход в Wi-Fi</body></html>")?.fromProvider, false)
        XCTAssertEqual(error("")?.fromProvider, false)
    }
}
