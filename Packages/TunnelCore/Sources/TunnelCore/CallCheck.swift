import Foundation

/// 5.0 beta 2 (Claude's voice mode did not answer through the VPN): the question a call starts
/// with (STUN, RFC 5389). An answer means that UDP goes out and comes back: calls and voice go
/// over it, and everything else the app checks is TCP.
public enum STUN {
    private static let cookie: [UInt8] = [0x21, 0x12, 0xA4, 0x42]

    /// A binding request with this transaction (12 bytes).
    public static func request(transaction: [UInt8]) -> Data {
        Data([0, 1, 0, 0] + cookie + transaction)
    }

    /// Whether the datagram is the answer to that request.
    public static func answers(_ datagram: Data, transaction: [UInt8]) -> Bool {
        let head = [UInt8](datagram.prefix(20))
        return head.count == 20 && head[0] == 1 && head[1] == 1 && Array(head[4 ..< 8]) == cookie && Array(head[8...]) == transaction
    }
}

/// 5.0 beta 2: what one UDP session did, for the report the owner copies. A call that stays
/// silent leaves no error in the log; here it is seen that packets went out and none came back.
/// No names and no addresses: the protocol, the port, the way out, the bytes each way.
public struct UDPSession: Equatable, Sendable {
    public var started: Date
    /// Nil: still open.
    public var ended: Date?
    /// What the core recognised (stun, dtls, quic); empty: nothing.
    public var kind: String
    public var port: Int
    /// The way out's type: vless, hysteria2, direct.
    public var way: String
    public var sent: Int64
    public var received: Int64

    public init(started: Date, ended: Date? = nil, kind: String, port: Int, way: String, sent: Int64, received: Int64) {
        self.started = started
        self.ended = ended
        self.kind = kind
        self.port = port
        self.way = way
        self.sent = sent
        self.received = received
    }

    /// The port of «1.2.3.4:443», «[2001:db8::1]:443», «example.com:443»; 0: none.
    public static func port(of destination: String) -> Int {
        guard let colon = destination.lastIndex(of: ":") else { return 0 }
        return Int(destination[destination.index(after: colon)...]) ?? 0
    }

    /// The last `limit` sessions, oldest first: «12:04:51 stun, 3478, vless, ↑1.2 KB ↓840 B, 14 s».
    public static func lines(_ sessions: [UDPSession], limit: Int = 40, now: Date = Date(), timeZone: TimeZone = .current) -> [String] {
        let clock = DateFormatter()
        clock.locale = Locale(identifier: "en_US_POSIX")
        clock.timeZone = timeZone
        clock.dateFormat = "HH:mm:ss"
        func size(_ value: Int64) -> String { value < 1000 ? "\(value) B" : Format.bytes(value) }
        return sessions.sorted { $0.started < $1.started }.suffix(limit).map { session in
            let seconds = max(0, Int((session.ended ?? now).timeIntervalSince(session.started).rounded()))
            var line = "\(clock.string(from: session.started)) \(session.kind.isEmpty ? "udp" : session.kind), \(session.port), \(session.way), ↑\(size(session.sent)) ↓\(size(session.received)), \(seconds) s"
            if session.received == 0 { line += ", " + CoreText.t("без ответа") }
            if session.ended == nil { line += ", " + CoreText.t("открыт") }
            return line
        }
    }
}
