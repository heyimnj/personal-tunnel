import Foundation
import TunnelCore

/// 3.8 (PTLab 2.33, the owner's note): every ping result, kept a day per server, for
/// «Надёжность за сутки» on the server's page. Its key `pt.lab.*` keeps it out of
/// the backup (a day's history, nothing to restore).
///
/// 5.0 beta 9 (the owner: «Analytics» lagged once, as a ping was looked at): a day of pings of all the servers was read, and
/// put into words again after each one, on the main thread.
enum ReliabilityStore {
    private static let key = "pt.lab.reliability"
    private static var cached: ReliabilityLog?
    /// Pings that have come before the day's history was there.
    private static var early: [(key: String, delay: Int?, date: Date)] = []
    private static var reading = false
    private static var saveScheduled = false

    /// For a server's page, which does not wait: it is there soon after the app has come up (`readAhead`).
    static var log: ReliabilityLog {
        if let cached { return cached }
        return take(read())
    }

    static func readAhead() {
        guard cached == nil, !reading else { return }
        reading = true
        DispatchQueue.global(qos: .utility).async {
            let log = read()
            DispatchQueue.main.async { take(log) }
        }
    }

    private static func read() -> ReliabilityLog {
        Prefs.defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(ReliabilityLog.self, from: $0) } ?? ReliabilityLog()
    }

    @discardableResult
    private static func take(_ read: ReliabilityLog) -> ReliabilityLog {
        reading = false
        // It may have been asked for, or erased, meanwhile.
        if let cached { return cached }
        var log = read
        for ping in early { log.record(ping.key, delay: ping.delay, at: ping.date) }
        early = []
        cached = log
        return log
    }

    static func record(_ key: String, delay: Int?) {
        if cached == nil {
            early.append((key, delay, Date()))
            readAhead()
        } else {
            cached?.record(key, delay: delay)
        }
        // Written once for a batch of results, not for each.
        guard !saveScheduled else { return }
        saveScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            saveScheduled = false
            store()
        }
    }

    private static func store() {
        let now = log
        Prefs.write { defaults in
            var log = now
            log.prune()
            defaults.set(log.servers.isEmpty ? nil : (try? JSONEncoder().encode(log)), forKey: key)
        }
    }

    /// «Удалить все данные».
    static func erase() {
        early = []
        cached = ReliabilityLog()
        store()
    }

    #if LAB
    /// PTLab: a made-up day for a server without one, so the page has something to show.
    static func seedIfEmpty(_ key: String) {
        guard log.summary(key) == nil else { return }
        var log = self.log
        var generator = SystemRandomNumberGenerator()
        let now = Date()
        let base = Int.random(in: 70 ... 260, using: &generator)
        for step in stride(from: 24 * 12, to: 0, by: -1) where Int.random(in: 0 ..< 3, using: &generator) == 0 {
            let date = now.addingTimeInterval(-Double(step) * 300)
            let fails = Int.random(in: 0 ..< 100, using: &generator) < 6
            log.record(key, delay: fails ? nil : base + Int.random(in: -40 ... 120, using: &generator), at: date)
        }
        cached = log
    }
    #endif
}
