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

    /// The IPv4 address the request came from, as its answer tells it (XOR-MAPPED-ADDRESS): the one UDP leaves the VPN server by.
    public static func mapped(_ datagram: Data) -> String? {
        let bytes = [UInt8](datagram)
        var place = 20
        while place + 4 <= bytes.count {
            let kind = Int(bytes[place]) << 8 | Int(bytes[place + 1]), length = Int(bytes[place + 2]) << 8 | Int(bytes[place + 3])
            let value = bytes.dropFirst(place + 4).prefix(length)
            guard value.count == length else { return nil }
            if kind == 0x20, length == 8, value[value.startIndex + 1] == 1 {
                return zip(value.suffix(4), cookie).map { String($0 ^ $1) }.joined(separator: ".")
            }
            place += 4 + (length + 3) / 4 * 4
        }
        return nil
    }
}

/// 5.0 beta 4 (Claude's voice mode: its server, in Google's cloud, never answered through the VPN's): the country sites take
/// the VPN server to be in. Each keeps its own map of addresses: on Google's, an address that people of another country use
/// may stand in that country, and what Google runs or hosts may then turn it away.
public enum ServerPlace {
    /// Cloudflare's `cdn-cgi/trace`: lines like «ip=203.0.113.7», «loc=EE».
    public static func trace(_ text: String) -> (country: String, address: String)? {
        var fields: [Substring: Substring] = [:]
        for line in text.split(whereSeparator: \.isNewline) {
            guard let mark = line.firstIndex(of: "=") else { continue }
            fields[line[..<mark]] = line[line.index(after: mark)...]
        }
        guard let country = fields["loc"].flatMap({ code(String($0)) }) else { return nil }
        return (country, fields["ip"].map(String.init) ?? "")
    }

    /// YouTube's `sw.js_data`, what its page is told of the visitor: «)]}'», then [["…", null, [[["en", "EE", …]]]]].
    public static func google(_ data: Data) -> String? {
        guard let start = data.firstIndex(of: UInt8(ascii: "[")), let root = try? JSONSerialization.jsonObject(with: data[start...]) else { return nil }
        // The first list that starts with text: the language, then the country.
        func visitor(_ value: Any, depth: Int) -> [Any]? {
            guard let list = value as? [Any], depth < 8 else { return nil }
            if list.count > 3, list[0] is String, let second = list[1] as? String, code(second) != nil { return list }
            return list.lazy.compactMap { visitor($0, depth: depth + 1) }.first
        }
        return (visitor(root, depth: 0)?[1] as? String).flatMap(code)
    }

    /// Two capital letters; «XX» and «T1» (Cloudflare's «unknown» and Tor) are no country.
    private static func code(_ text: String) -> String? {
        text.count == 2 && text != "XX" && text.allSatisfy { ("A" ... "Z").contains($0) } ? text : nil
    }
}

/// 5.0 beta 2: what one UDP session did, for the report the owner copies. A call that stays
/// silent leaves no error in the log; here it is seen that packets went out and none came back.
/// No names and no addresses: the protocol, the port, the way out, the bytes each way.
public struct UDPSession: Equatable, Sendable {
    public var started: Date
    /// Nil: still open.
    public var ended: Date?
    /// 5.0 beta 6: nobody saw it end (`close`): `ended` is when it was last known to be open.
    public var endUnseen = false
    /// What the core recognised (stun, dtls, quic); empty: nothing; «tcp» (5.0 beta 4): TCP to the server of a call.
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

    /// 5.0 beta 6 (the owner's log: calls of hours ago stood as open, and one of them that had been answered kept the hint
    /// about a silent call away for good): the sessions that ended out of the app's sight — while it was in the background,
    /// or with the core that carried them. `open`: what the core still has; `lastSeen`: until when the app was watching.
    public static func close(_ sessions: inout [String: UDPSession], except open: Set<String> = [], lastSeen: Date) {
        for (id, session) in sessions where session.ended == nil && !open.contains(id) {
            sessions[id]?.ended = max(lastSeen, session.started)
            sessions[id]?.endUnseen = true
        }
    }

    /// The port of «1.2.3.4:443», «[2001:db8::1]:443», «example.com:443»; 0: none.
    public static func port(of destination: String) -> Int {
        guard let colon = destination.lastIndex(of: ":") else { return 0 }
        return Int(destination[destination.index(after: colon)...]) ?? 0
    }

    /// «1.2.3.4» of «1.2.3.4:443», «2001:db8::1» of «[2001:db8::1]:443».
    public static func host(of destination: String) -> String {
        guard let colon = destination.lastIndex(of: ":"), port(of: destination) > 0 else { return destination }
        return String(destination[..<colon]).trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
    }

    /// The last `limit` sessions, oldest first: «12:04:51 stun, 3478, vless, ↑1.2 KB ↓840 B, 14 s» («14+ s»: at least that long).
    public static func lines(_ sessions: [UDPSession], limit: Int = 40, now: Date = Date(), timeZone: TimeZone = .current) -> [String] {
        let clock = DateFormatter()
        clock.locale = Locale(identifier: "en_US_POSIX")
        clock.timeZone = timeZone
        clock.dateFormat = "HH:mm:ss"
        func size(_ value: Int64) -> String { value < 1000 ? "\(value) B" : Format.bytes(value) }
        return sessions.sorted { $0.started < $1.started }.suffix(limit).map { session in
            let seconds = max(0, Int((session.ended ?? now).timeIntervalSince(session.started).rounded()))
            var line = "\(clock.string(from: session.started)) \(session.kind.isEmpty ? "udp" : session.kind), \(session.port), \(session.way), ↑\(size(session.sent)) ↓\(size(session.received)), \(seconds)\(session.endUnseen ? "+" : "") s"
            if session.received == 0 { line += ", " + CoreText.t("без ответа") }
            if session.ended == nil { line += ", " + CoreText.t("открыт") }
            return line
        }
    }
}
