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

    func testUDPSessionsInTheReport() {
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
}
