import Foundation
#if canImport(Darwin)
import Darwin
#endif

/// 5.0 beta 6 (the owner: 9–10 % of the battery a day, ≤7 % before, while the processor time and the traffic of the log's
/// `[cpu]` lines did not explain it): what else a day costs, for the same log. Which network the traffic went over — the
/// cellular radio takes far more than Wi-Fi, and iOS puts the radio's work for every app down to the VPN; how often the
/// extension woke the processor and what that took; how long the phone slept; how long the app itself was on screen.

/// What the system has counted for this process so far.
public struct ProcessUse: Equatable, Sendable {
    /// User and system processor time, seconds.
    public var cpu: Double
    /// Times something — a timer, a packet — woke a thread of the process; of them, times the whole processor was idle.
    public var wakeups: Int64
    public var fromIdle: Int64
    /// Energy its processor time took, joules; zero: the system does not say.
    public var energy: Double

    public init(cpu: Double = 0, wakeups: Int64 = 0, fromIdle: Int64 = 0, energy: Double = 0) {
        self.cpu = cpu; self.wakeups = wakeups; self.fromIdle = fromIdle; self.energy = energy
    }

    /// What came since `earlier`.
    public func since(_ earlier: ProcessUse) -> ProcessUse {
        ProcessUse(cpu: max(cpu - earlier.cpu, 0), wakeups: max(wakeups - earlier.wakeups, 0),
                   fromIdle: max(fromIdle - earlier.fromIdle, 0), energy: max(energy - earlier.energy, 0))
    }

    #if canImport(Darwin)
    public static func now() -> ProcessUse {
        var result = ProcessUse()
        var usage = rusage()
        if getrusage(RUSAGE_SELF, &usage) == 0 {
            func seconds(_ value: timeval) -> Double { Double(value.tv_sec) + Double(value.tv_usec) / 1_000_000 }
            result.cpu = seconds(usage.ru_utime) + seconds(usage.ru_stime)
        }
        var info = task_power_info_v2_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_power_info_v2_data_t>.size / MemoryLayout<natural_t>.size)
        let status = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_POWER_INFO_V2), $0, &count) }
        }
        if status == KERN_SUCCESS {
            result.wakeups = Int64(clamping: info.cpu_energy.task_interrupt_wakeups)
            result.fromIdle = Int64(clamping: info.cpu_energy.task_platform_idle_wakeups)
            #if arch(arm64)
            result.energy = Double(info.task_energy) / 1_000_000_000
            #endif
        }
        return result
    }

    /// Seconds the phone has slept since it was turned on: the clock that goes on in sleep against the one that stops.
    public static func phoneSlept() -> Double {
        let all = clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW), awake = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
        return all > awake ? Double(all - awake) / 1_000_000_000 : 0
    }
    #else
    public static func now() -> ProcessUse { ProcessUse() }
    public static func phoneSlept() -> Double { 0 }
    #endif
}

/// The extension's hourly `[power]` line.
public struct PowerSpan: Equatable, Sendable {
    public var minutes: Double
    /// Seconds the phone slept in it, and how many times it fell asleep.
    public var slept: Double
    public var sleeps: Int
    /// The extension's own.
    public var use: ProcessUse

    public init(minutes: Double, slept: Double, sleeps: Int, use: ProcessUse) {
        self.minutes = minutes; self.slept = slept; self.sleeps = sleeps; self.use = use
    }

    /// `[power] за 60 мин: телефон спал 41 мин, засыпаний 12, пробуждений процессора 5200, из простоя 310, энергия 12.4 Дж`
    public var line: String {
        // The same text as in `TunnelText.formats`.
        CoreText.f("[power] за %@ мин: телефон спал %@ мин, засыпаний %@, пробуждений процессора %@, из простоя %@, энергия %@ Дж",
                   String(format: "%.0f", minutes), String(format: "%.0f", max(slept, 0) / 60), "\(sleeps)",
                   "\(use.wakeups)", "\(use.fromIdle)", use.energy > 0 ? String(format: "%.1f", use.energy) : "—")
    }
}

/// The extension's hourly `[net]` line: how long the phone was on Wi-Fi and on the cellular network, and the tunnel's
/// traffic over each. The totals are the session's running ones, noted when the network changes and when the line is written.
public struct NetworkUse: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case wifi, cellular
        /// No network at all, or another one (a cable).
        case neither
    }

    private struct Share: Equatable, Sendable {
        var seconds = 0.0
        var down: Int64 = 0
        var up: Int64 = 0

        mutating func add(_ moreSeconds: Double, _ moreDown: Int64, _ moreUp: Int64) {
            seconds += max(moreSeconds, 0)
            down += max(moreDown, 0)
            up += max(moreUp, 0)
        }

        var traffic: [String] { [down, up].map { String(format: "%.1f", Double($0) / 1_000_000) } }
        var minutes: String { String(format: "%.0f", seconds / 60) }
    }

    /// Nil until the system has told which network it is.
    private var kind: Kind?
    private var since: Date
    private var down: Int64
    private var up: Int64
    private var wifi = Share()
    private var cellular = Share()
    private var neither = Share()
    private var changes = 0
    private var began: Date

    public init(kind: Kind?, now: Date, down: Int64 = 0, up: Int64 = 0) {
        self.kind = kind
        since = now
        began = now
        self.down = down
        self.up = up
    }

    /// Puts what came since the last note down to the network it came over.
    private mutating func settle(now: Date, down: Int64, up: Int64) {
        let seconds = now.timeIntervalSince(since), moreDown = down - self.down, moreUp = up - self.up
        switch kind {
        case .wifi?: wifi.add(seconds, moreDown, moreUp)
        case .cellular?: cellular.add(seconds, moreDown, moreUp)
        case .neither?, nil: neither.add(seconds, moreDown, moreUp)
        }
        since = now
        self.down = down
        self.up = up
    }

    public mutating func change(to next: Kind, now: Date, down: Int64, up: Int64) {
        guard next != kind else { return }
        if kind == nil {
            kind = next
        } else {
            settle(now: now, down: down, up: up)
            kind = next
            changes += 1
        }
    }

    /// The line for the time since the last one; the next begins.
    /// `[net] за 60 мин: Wi-Fi 45 мин ↓112.1 МБ ↑6.8 МБ, сотовая 15 мин ↓20.0 МБ ↑1.0 МБ, без них 0 мин, смен сети 3`
    public mutating func take(now: Date, down: Int64, up: Int64) -> String {
        settle(now: now, down: down, up: up)
        let minutes = String(format: "%.0f", now.timeIntervalSince(began) / 60)
        // The same text as in `TunnelText.formats`.
        let line = CoreText.f("[net] за %@ мин: Wi-Fi %@ мин ↓%@ МБ ↑%@ МБ, сотовая %@ мин ↓%@ МБ ↑%@ МБ, без них %@ мин, смен сети %@",
                              minutes, wifi.minutes, wifi.traffic[0], wifi.traffic[1],
                              cellular.minutes, cellular.traffic[0], cellular.traffic[1], neither.minutes, "\(changes)")
        self = NetworkUse(kind: kind, now: now, down: down, up: up)
        return line
    }
}

/// How long the app was on screen, hour by hour: the lit screen is most of what an app open in front costs, and the
/// battery page of iOS counts it with the VPN's. Kept by the app for two days, for the copied log only.
public struct ScreenTime: Codable, Equatable, Sendable {
    public struct Hour: Codable, Equatable, Sendable {
        /// Hours since 1970.
        public var number: Int
        public var visits = 0
        public var seconds = 0.0
        /// The app's own processor time, seconds, and its energy, joules (in the background too).
        public var cpu = 0.0
        public var energy = 0.0
    }

    public static let keep = 48
    public private(set) var hours: [Hour] = []

    public init() {}

    /// A stay on screen; one over several hours is shared between them. `use`: what the app's process took in it.
    public mutating func add(from start: Date, to end: Date, use: ProcessUse) {
        let length = max(end.timeIntervalSince(start), 0)
        var from = start.timeIntervalSince1970
        let until = max(end.timeIntervalSince1970, from)
        var first = true
        repeat {
            let number = Int(from / 3600)
            let part = min(until, Double(number + 1) * 3600) - from
            let share = length > 0 ? part / length : 1
            if hours.last?.number != number { hours.append(Hour(number: number)) }
            hours[hours.count - 1].visits += first ? 1 : 0
            hours[hours.count - 1].seconds += part
            hours[hours.count - 1].cpu += use.cpu * share
            hours[hours.count - 1].energy += use.energy * share
            from += part
            first = false
        } while from < until
        let oldest = Int(until / 3600) - ScreenTime.keep
        hours.removeAll { $0.number <= oldest }
    }

    /// `2026-12-29T08:00:00Z 4.2 мин на экране, открытий 6, процессор 21.3 с, энергия 35.2 Дж`
    public var lines: [String] {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return hours.map { hour in
            formatter.string(from: Date(timeIntervalSince1970: Double(hour.number) * 3600)) + " "
                + CoreText.f("%@ мин на экране, открытий %@, процессор %@ с, энергия %@ Дж",
                             String(format: "%.1f", hour.seconds / 60), "\(hour.visits)",
                             String(format: "%.1f", hour.cpu), hour.energy > 0 ? String(format: "%.1f", hour.energy) : "—")
        }
    }

    public func encoded() -> Data? { try? JSONEncoder().encode(self) }
    public static func decode(_ data: Data?) -> ScreenTime? { data.flatMap { try? JSONDecoder().decode(ScreenTime.self, from: $0) } }
}
