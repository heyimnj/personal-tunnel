import Foundation

/// 3.7 beta 1 (the owner): the arithmetic of the speed test in «Диагностика». The
/// running byte total is added as it grows; the figure is the steady rate — the first
/// quarter of the run (TCP's slow start, the tunnel's buffers filling) is left out.
public struct SpeedMeter {
    public struct Sample: Equatable {
        public let seconds: Double
        public let bytes: Int64
    }

    /// Seconds from the first byte and the total by then; at most one per 50 ms.
    public private(set) var samples: [Sample] = []

    public init() {}

    public mutating func add(seconds: Double, bytes: Int64) {
        let sample = Sample(seconds: seconds, bytes: bytes)
        if samples.count >= 2, seconds - samples[samples.count - 2].seconds < 0.05 {
            samples[samples.count - 1] = sample
        } else {
            samples.append(sample)
        }
    }

    public var seconds: Double { samples.last?.seconds ?? 0 }
    public var bytes: Int64 { samples.last?.bytes ?? 0 }

    /// Megabits per second over the run but its first quarter; over the whole run
    /// when that part is shorter than half a second. Nil before any measure.
    public var steadyMbps: Double? {
        guard let last = samples.last, last.seconds > 0, last.bytes > 0 else { return nil }
        let from = samples.first { $0.seconds >= last.seconds / 4 } ?? last
        if last.seconds - from.seconds >= 0.5 {
            return Self.mbps(bytes: last.bytes - from.bytes, seconds: last.seconds - from.seconds)
        }
        return Self.mbps(bytes: last.bytes, seconds: last.seconds)
    }

    /// The rate of the last second, for the figure while the test runs.
    public var currentMbps: Double? {
        guard let last = samples.last, last.seconds > 0 else { return nil }
        guard let from = samples.last(where: { $0.seconds <= last.seconds - 1 }) else {
            return Self.mbps(bytes: last.bytes, seconds: last.seconds)
        }
        return Self.mbps(bytes: last.bytes - from.bytes, seconds: last.seconds - from.seconds)
    }

    public static func mbps(bytes: Int64, seconds: Double) -> Double {
        seconds > 0 ? Double(bytes) * 8 / seconds / 1_000_000 : 0
    }

    /// «93.4», «412»: one decimal under a hundred.
    public static func format(_ mbps: Double) -> String {
        mbps < 100 ? String(format: "%.1f", mbps) : String(format: "%.0f", mbps)
    }
}
