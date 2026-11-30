import Foundation
import TunnelCore

/// 3.8 (PTLab 2.33, the owner's note): every ping result, kept a day per server, for
/// «Надёжность за сутки» on the server's page. Its key `pt.lab.*` keeps it out of
/// the backup (a day's history, nothing to restore).
enum ReliabilityStore {
    private static let key = "pt.lab.reliability"
    private static var cached: ReliabilityLog?
    private static var saveScheduled = false

    static var log: ReliabilityLog {
        if let cached { return cached }
        let loaded = Prefs.defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(ReliabilityLog.self, from: $0) } ?? ReliabilityLog()
        cached = loaded
        return loaded
    }

    static func record(_ key: String, delay: Int?) {
        var log = self.log
        log.record(key, delay: delay)
        cached = log
        // Written once for a batch of results, not for each.
        guard !saveScheduled else { return }
        saveScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            saveScheduled = false
            var log = self.log
            log.prune()
            cached = log
            Prefs.defaults.set(try? JSONEncoder().encode(log), forKey: self.key)
        }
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
