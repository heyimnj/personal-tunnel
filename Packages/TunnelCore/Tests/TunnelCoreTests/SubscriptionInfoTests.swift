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
        let said = "Провайдер вернул сообщение вместо серверов: «🚨 Подписка истекла · Продлите в боте». Проверьте лимит устройств и срок подписки."
        // The same as Xray JSON, which the panels give to the client name asked with first. The port may be 0.
        for (port, security) in [(1, "none"), (0, "none"), (1, "tls"), (0, "tls")] {
            func config(_ name: String, _ proxy: String) -> String {
                #"{"remarks":"\#(name)","outbounds":[{"tag":"proxy",\#(proxy),"streamSettings":{"network":"tcp","security":"\#(security)"}},{"tag":"direct","protocol":"freedom"}]}"#
            }
            let vless = #""protocol":"vless","settings":{"vnext":[{"address":"0.0.0.0","port":\#(port),"users":[{"id":"0b7e0f63-3a0e-4f0e-9a55-3c9b1b6f5b11","encryption":"none"}]}]}"#
            let trojan = #""protocol":"trojan","settings":{"servers":[{"address":"0.0.0.0","port":\#(port),"password":"00000"}]}"#
            XCTAssertEqual(error("[" + config("🚨 Подписка истекла", vless) + "," + config("Продлите в боте", trojan) + "]")?.message, said)
        }
        for port in [0, 1] {
            let links = "trojan://00000@0.0.0.0:\(port)?security=none&type=tcp#🚨 Подписка истекла\nvless://0b7e0f63-3a0e-4f0e-9a55-3c9b1b6f5b11@0.0.0.0:\(port)?type=tcp#Продлите в боте"
            XCTAssertEqual(error(links)?.message, said)
            XCTAssertEqual(error(Data(links.utf8).base64EncodedString())?.fromProvider, true)
        }
        // A server the app cannot read is no message.
        XCTAssertEqual(error("vless://0b7e0f63-3a0e-4f0e-9a55-3c9b1b6f5b11@a.example.com:0?type=tcp#Берлин")?.fromProvider, false)
        XCTAssertEqual(error("<html><body>Вход в Wi-Fi</body></html>")?.fromProvider, false)
        XCTAssertEqual(error("")?.fromProvider, false)
    }
}
