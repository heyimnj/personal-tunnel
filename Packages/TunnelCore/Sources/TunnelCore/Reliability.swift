import Foundation

/// PTLab 2.33 (the owner's note): a server's reliability over the last day — every
/// ping kept for 24 hours (at most `limit` per server): how many it answered, its
/// median delay, and an hour by hour bar of answered shares.
public struct ReliabilityLog: Codable, Equatable, Sendable {
    public struct Sample: Codable, Equatable, Sendable {
        public let time: Double
        /// Milliseconds; nil: no answer.
        public let delay: Int?
    }

    public struct Summary: Equatable, Sendable {
        public let answered: Int
        public let total: Int
        public let median: Int?
        /// 24 hours, the oldest first: the share answered, nil without pings.
        public let hours: [Double?]

        public var percent: Int { total > 0 ? Int((Double(answered) * 100 / Double(total)).rounded()) : 0 }
    }

    public static let window: TimeInterval = 24 * 3600
    public static let limit = 300

    public private(set) var servers: [String: [Sample]] = [:]

    public init() {}

    public mutating func record(_ key: String, delay: Int?, at date: Date = Date()) {
        let now = date.timeIntervalSince1970
        var list = servers[key, default: []].filter { now - $0.time < Self.window }
        list.append(Sample(time: now, delay: delay))
        if list.count > Self.limit { list.removeFirst(list.count - Self.limit) }
        servers[key] = list
    }

    /// Servers without a ping in the last day are forgotten.
    public mutating func prune(now date: Date = Date()) {
        let now = date.timeIntervalSince1970
        servers = servers.compactMapValues { list in
            let kept = list.filter { now - $0.time < Self.window }
            return kept.isEmpty ? nil : kept
        }
    }

    public func summary(_ key: String, now date: Date = Date()) -> Summary? {
        let now = date.timeIntervalSince1970
        let list = (servers[key] ?? []).filter { now - $0.time < Self.window }
        guard !list.isEmpty else { return nil }
        let delays = list.compactMap(\.delay).sorted()
        var hours = [(answered: Int, total: Int)](repeating: (0, 0), count: 24)
        for sample in list {
            let age = Int((now - sample.time) / 3600)
            let index = 23 - min(23, max(0, age))
            hours[index].total += 1
            if sample.delay != nil { hours[index].answered += 1 }
        }
        return Summary(answered: delays.count, total: list.count, median: delays.isEmpty ? nil : delays[delays.count / 2],
                       hours: hours.map { $0.total > 0 ? Double($0.answered) / Double($0.total) : nil })
    }
}
