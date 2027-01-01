import Foundation

/// 5.0 beta 9 (the owner, 31.12 and 01.01: once the app was opened anew the pings were gone, all but that of the server in
/// use; they are to stay, for an hour unless told otherwise): what the last ping of each server said, as it is kept from
/// one launch of the app to the next.
public struct KeptPings: Equatable, Sendable {
    public struct Ping: Equatable, Sendable {
        public var result: ProbeResult
        public var date: Date

        public init(result: ProbeResult, date: Date) {
            self.result = result
            self.date = date
        }
    }

    /// How long after a ping the lists still show what it said, the app having been closed meanwhile.
    public static let shown: TimeInterval = 3600
    /// An answer itself is kept for longer: «Analytics» shows it while the connection it was given in lasts, and «Auto
    /// select» begins with it.
    public static let window: TimeInterval = 24 * 3600

    /// The last answer of each server, whatever came after it.
    public private(set) var answers: [String: Ping] = [:]
    /// The last ping of those that have been silent since.
    public private(set) var silences: [String: Ping] = [:]

    public init() {}

    public var isEmpty: Bool { answers.isEmpty && silences.isEmpty }

    public mutating func take(_ ping: Ping, for key: String) {
        if case .delay = ping.result {
            answers[key] = ping
            silences[key] = nil
        } else {
            silences[key] = ping
        }
    }

    public mutating func forget(_ key: String) {
        answers[key] = nil
        silences[key] = nil
    }

    /// What the lists begin with as the app is opened anew: a server that has fallen silent is not shown by the answer it
    /// gave before.
    public func last(now: Date = Date()) -> [String: Ping] {
        answers.merging(silences) { _, silence in silence }.filter { Self.holds($0.value, Self.shown, now) }
    }

    private static func holds(_ ping: Ping, _ time: TimeInterval, _ now: Date) -> Bool { abs(now.timeIntervalSince(ping.date)) < time }

    // MARK: In the app's settings

    /// By server: milliseconds and seconds since 1970 (as they have been kept since 3.6.24), and the reason with the seconds
    /// for those that are silent.
    public func stored(now: Date = Date()) -> (answers: [String: [Double]], silences: [String: String]) {
        var times: [String: [Double]] = [:], reasons: [String: String] = [:]
        for (key, ping) in answers where Self.holds(ping, Self.window, now) {
            if case let .delay(delay) = ping.result { times[key] = [Double(delay), ping.date.timeIntervalSince1970] }
        }
        for (key, ping) in silences where Self.holds(ping, Self.shown, now) {
            if case let .failed(reason) = ping.result { reasons[key] = "\(reason.rawValue) \(Int(ping.date.timeIntervalSince1970))" }
        }
        return (times, reasons)
    }

    public init(answers: [String: [Double]], silences: [String: String], now: Date = Date()) {
        for (key, value) in answers where value.count == 2 && value.allSatisfy(\.isFinite) && abs(value[0]) < 1e9 {
            let ping = Ping(result: .delay(Int(value[0])), date: Date(timeIntervalSince1970: value[1]))
            if Self.holds(ping, Self.window, now) { self.answers[key] = ping }
        }
        for (key, value) in silences {
            let words = value.split(separator: " ")
            guard words.count == 2, let reason = ProbeFailure(rawValue: String(words[0])), let time = Double(words[1]) else { continue }
            let ping = Ping(result: .failed(reason), date: Date(timeIntervalSince1970: time))
            if Self.holds(ping, Self.shown, now) { self.silences[key] = ping }
        }
    }
}
