import Foundation

/// 3.6.21 (the owner: «all the data of 19 hours started again»): every reload of
/// the core (a server change, the end of the detailed log, a network change)
/// starts a new core instance, and its traffic counters start from zero, while
/// the session (iOS's connection) goes on. The extension adds what the closing
/// instance counted here before it starts the next one, so the session's totals
/// are the carry plus the running instance's counters (`SharedKey.trafficCarry`).
public struct TrafficCarry: Equatable, Sendable {
    /// The session it belongs to: when the extension started the tunnel, seconds since 1970.
    public var started: Int64
    /// How many instances have been carried; a change tells the app a new one runs.
    public var generation: Int64
    /// Bytes counted by the instances before the running one.
    public var up: Int64
    public var down: Int64

    public init(started: Int64, generation: Int64 = 0, up: Int64 = 0, down: Int64 = 0) {
        self.started = started
        self.generation = generation
        self.up = up
        self.down = down
    }

    /// The closing instance's totals added; a new generation.
    public func adding(up moreUp: Int64, down moreDown: Int64) -> TrafficCarry {
        TrafficCarry(started: started, generation: generation + 1, up: up + max(0, moreUp), down: down + max(0, moreDown))
    }

    /// 32 bytes: started, generation, up, down, little-endian.
    public var encoded: Data {
        var data = Data(capacity: 32)
        for value in [started, generation, up, down] {
            withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
        }
        return data
    }

    public init?(encoded data: Data) {
        guard data.count == 32 else { return nil }
        let bytes = [UInt8](data)
        func value(_ offset: Int) -> Int64 {
            var result: UInt64 = 0
            for index in 0 ..< 8 { result |= UInt64(bytes[offset + index]) << (8 * UInt64(index)) }
            return Int64(bitPattern: result)
        }
        self.init(started: value(0), generation: value(8), up: value(16), down: value(24))
    }
}
