import Foundation

/// What the packet tunnel leaves behind for the app: its memory and its last
/// events. When the system ends the extension without stopping it (out of
/// memory, a crash), this is all the app can read about why.
public struct MemorySample: Codable, Equatable, Sendable {
    /// Memory the system counts against the extension, MiB.
    public var used: Double
    /// The highest it has been since the extension started, MiB.
    public var peak: Double
    /// What is left before the system ends the extension, MiB (0 when unknown).
    public var available: Double
    public var date: Date

    public init(used: Double, peak: Double, available: Double, date: Date = Date()) {
        self.used = used; self.peak = peak; self.available = available; self.date = date
    }

    /// The extension's limit is about 50 MiB: closer than this counts as near it.
    public static let nearLimitMiB: Double = 5

    public var isNearLimit: Bool { available > 0 && available < MemorySample.nearLimitMiB }

    /// `[mem] занято 21.4 МиБ, пик 25.0 МиБ, доступно 28.6 МиБ`
    public var line: String {
        func mib(_ value: Double) -> String { String(format: "%.1f", value) }
        // The same texts as `TunnelText.formats`: the extension writes them in
        // Russian, the app shows them translated.
        if available > 0 { return CoreText.f("[mem] занято %@ МиБ, пик %@ МиБ, доступно %@ МиБ", mib(used), mib(peak), mib(available)) }
        return CoreText.f("[mem] занято %@ МиБ, пик %@ МиБ", mib(used), mib(peak))
    }

    /// Worth a new line in the log after `logged`: a megabyte up or down, a new
    /// peak by a megabyte, or ten minutes since (3.0.6).
    public func differs(from logged: MemorySample) -> Bool {
        abs(used - logged.used) >= 1 || peak - logged.peak >= 1 || date.timeIntervalSince(logged.date) >= 600
    }

    public func encoded() -> Data? { try? JSONEncoder().encode(self) }
    public static func decode(_ data: Data?) -> MemorySample? { data.flatMap { try? JSONDecoder().decode(MemorySample.self, from: $0) } }
}

/// 3.12.1 (the owner: 25–47 % of the battery a day in the background, ≤7 % before):
/// what the extension spent over the last hour or so — processor time and traffic —
/// written to its own log, so a day shows whether it burns the processor for
/// nothing or the drain follows the traffic.
public struct UsageSpan: Equatable, Sendable {
    public var minutes: Double
    /// User and system processor time of the extension, seconds.
    public var cpuSeconds: Double
    public var down: Int64
    public var up: Int64

    public init(minutes: Double, cpuSeconds: Double, down: Int64, up: Int64) {
        self.minutes = minutes; self.cpuSeconds = cpuSeconds; self.down = down; self.up = up
    }

    /// `[cpu] за 60 мин: процессор 12.3 с, трафик ↓150.2 МБ ↑3.1 МБ`
    public var line: String {
        func mb(_ bytes: Int64) -> String { String(format: "%.1f", Double(max(bytes, 0)) / 1_000_000) }
        // The same text as in `TunnelText.formats`.
        return CoreText.f("[cpu] за %@ мин: процессор %@ с, трафик ↓%@ МБ ↑%@ МБ",
                          String(format: "%.0f", minutes), String(format: "%.1f", cpuSeconds), mb(down), mb(up))
    }
}

/// 4.0.5: what about ten minutes of the extension's processor time say about the core.
/// It is started again in place only when it burns the processor for nothing: that
/// closes every connection, and a big upload (an iCloud backup) starts over.
///
/// The owner's log of 17.12: 817 s in ten minutes while a backup went out — Go
/// collecting about 150 times a second with its heap pressed against the limit. Until
/// then any 300 s in ten minutes counted, whatever went through.
public struct CoreLoad: Equatable, Sendable {
    /// How long was watched, seconds.
    public var span: Double
    /// Processor time of the extension in it, seconds.
    public var cpu: Double
    /// Of that, Go collecting garbage (its own estimate), seconds.
    public var collecting: Double
    /// Traffic both ways in it, bytes.
    public var bytes: Int64

    public init(span: Double, cpu: Double, collecting: Double, bytes: Int64) {
        self.span = span; self.cpu = cpu; self.collecting = collecting; self.bytes = bytes
    }

    public enum Fault: Equatable, Sendable {
        /// A fifth of a processor while almost nothing went through.
        case idle
        /// Collecting garbage without a pause.
        case collecting
        /// Half a processor and more that the traffic does not explain.
        case spinning
    }

    /// Shorter than this says nothing yet.
    public static let shortest: Double = 8 * 60
    /// Processor time a megabyte may take, seconds. The core takes 0.01 in one long
    /// transfer; whole hours of ordinary use come to 0.15–0.5, but at a few hundred
    /// megabytes, far from half a processor.
    static let perMegabyte = 0.1

    public var fault: Fault? {
        guard span >= CoreLoad.shortest else { return nil }
        let share = span / 600
        // Go's estimate alone is not proof: it counts time a paused process slept through.
        guard cpu > 120 * share else { return nil }
        if collecting > cpu / 2 { return .collecting }
        if bytes < 2_000_000 { return .idle }
        let traffic = Double(bytes) / 1_000_000 * CoreLoad.perMegabyte
        return cpu - traffic > 300 * share ? .spinning : nil
    }

    /// The line for the extension's log; `details` are the Go runtime's numbers.
    public func line(_ fault: Fault, details: String) -> String {
        func whole(_ value: Double) -> String { String(format: "%.0f", value) }
        // The same texts as in `TunnelText.formats`.
        switch fault {
        case .idle:
            return CoreText.f("[cpu] %@ с процессора за %@ мин почти без трафика: ядро запускается заново (%@)",
                              whole(cpu), whole(span / 60), details)
        case .collecting:
            return CoreText.f("[cpu] %@ с процессора за %@ мин, из них сборка мусора %@ с: ядро запускается заново (%@)",
                              whole(cpu), whole(span / 60), whole(collecting), details)
        case .spinning:
            return CoreText.f("[cpu] %@ с процессора за %@ мин при трафике %@ МБ: ядро запускается заново (%@)",
                              whole(cpu), whole(span / 60), whole(Double(max(bytes, 0)) / 1_000_000), details)
        }
    }
}

/// The extension's own short log in the shared container. It outlives the
/// extension, unlike the core's log, which lives in its memory.
public enum TunnelEvents {
    public static let keep = 200

    public static func file(_ paths: SharedPaths) -> URL { paths.data.appendingPathComponent("tunnel-events.log") }

    /// Appends a line with its time, keeping `keep` lines. The text must already be redacted.
    public static func append(_ line: String, to url: URL, date: Date = Date()) {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        let entry = formatter.string(from: date) + " " + line.replacingOccurrences(of: "\n", with: " ")
        var lines = read(url)
        lines.append(entry)
        // 5.0 beta 6: the oldest memory lines go first (a busy day writes hundreds, and the night's hourly lines went with
        // them); what the crash report shows, the last forty, stays whole.
        while lines.count > keep { lines.remove(at: lines.dropLast(40).firstIndex { $0.contains("[mem]") } ?? 0) }
        try? (lines.joined(separator: "\n") + "\n").write(to: url, atomically: true, encoding: .utf8)
    }

    public static func read(_ url: URL) -> [String] {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return text.split(separator: "\n", omittingEmptySubsequences: true).map(String.init)
    }
}

/// Puts together why the tunnel ended without being stopped.
public enum CrashReport {
    /// 3.3 beta 4: an end that only looks like a crash (the start mark was left
    /// behind) and is not reported: the extension was of an older build (an update
    /// replaced it), the device was restarted after the start, or the extension
    /// logged its own stop after the start (it was closing when an update ended it).
    public static func isExpectedEnd(startedAt: Date, startedBuild: String?, currentBuild: String?, bootTime: Date?, events: [String]) -> Bool {
        if let startedBuild, let currentBuild, !startedBuild.isEmpty, startedBuild != currentBuild { return true }
        if let bootTime, bootTime > startedAt { return true }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        for line in events.reversed() {
            guard let space = line.firstIndex(of: " "), let date = formatter.date(from: String(line[..<space])) else { continue }
            if date < startedAt.addingTimeInterval(-1) { break }
            if line[space...].contains("остановка, причина") { return true }
        }
        return false
    }

    /// - Parameters:
    ///   - systemReason: the system's last disconnect error, if any.
    ///   - memory: the extension's last memory sample.
    ///   - events: the extension's last events, oldest first.
    ///   - coreCrash: what the core wrote before it fell (Go panic), if anything.
    public static func text(startedAt: Date?, systemReason: String?, memory: MemorySample?, events: [String], coreCrash: String?) -> (cause: String, details: String) {
        let cause: String
        if let coreCrash, !coreCrash.isEmpty {
            cause = CoreText.t("Ядро завершилось с ошибкой.")
        } else if let memory, memory.isNearLimit {
            cause = CoreText.t("Системе не хватило памяти для туннеля: расширение было у предела (около 50 МиБ).")
        } else if let systemReason, !systemReason.isEmpty {
            cause = systemReason
        } else {
            cause = CoreText.t("Система завершила туннель без остановки. Точная причина неизвестна.")
        }
        var parts: [String] = []
        let formatter = ISO8601DateFormatter()
        if let startedAt { parts.append(CoreText.f("Запущен: %@", formatter.string(from: startedAt))) }
        if let systemReason, !systemReason.isEmpty { parts.append(CoreText.f("Система: %@", systemReason)) }
        if let memory { parts.append(CoreText.f("Память (%@): %@", formatter.string(from: memory.date), memory.line)) }
        if let coreCrash, !coreCrash.isEmpty {
            // The reason (`panic: …`) and the failing goroutine come first in the file.
            let lines = coreCrash.split(separator: "\n").map(String.init)
            let kept = lines.count <= 100 ? lines : Array(lines.prefix(70)) + ["…"] + Array(lines.suffix(20))
            parts.append(CoreText.t("Ядро:") + "\n" + Redactor.redact(kept.joined(separator: "\n")))
        }
        if !events.isEmpty {
            parts.append(CoreText.t("Последние события расширения:") + "\n" + events.suffix(40).map { TunnelText.localize(Redactor.redact($0)) }.joined(separator: "\n"))
        }
        return (cause, parts.joined(separator: "\n\n"))
    }
}
