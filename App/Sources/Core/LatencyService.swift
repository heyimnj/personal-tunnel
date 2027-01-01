import Foundation
#if !LAB
import AppCore
#endif
import Network
import Security
import TunnelCore

/// The physical network the device uses now (Wi-Fi, cellular), never a tunnel:
/// the app's own core is bound to it while the VPN is on (3.3, PT-06).
enum PhysicalInterface {
    static func current(timeout: TimeInterval = 1.5) -> String? {
        let monitor = NWPathMonitor()
        let done = DispatchSemaphore(value: 0)
        let box = NameBox()
        monitor.pathUpdateHandler = { path in
            guard box.name == nil else { return }
            box.name = path.status == .unsatisfied ? "" : path.availableInterfaces.first { $0.type != .other && $0.type != .loopback }?.name ?? ""
            done.signal()
        }
        monitor.start(queue: DispatchQueue(label: "personaltunnel.physical-interface"))
        _ = done.wait(timeout: .now() + timeout)
        monitor.cancel()
        return box.name.flatMap { $0.isEmpty ? nil : $0 }
    }

    private final class NameBox: @unchecked Sendable {
        var name: String?
    }
}

/// Real probes: a TCP connect outside the tunnel and the core's URL test.
struct NetworkProbes: LatencyProbes {
    private static let blocking = DispatchQueue(label: "personaltunnel.url-test", qos: .utility, attributes: .concurrent)

    /// The VPN is up: a direct connect must leave by the physical interface, not through it.
    /// Without the VPN no interface is ruled out, as in 1.5.0.
    var avoidTunnel = false
    /// Receives why a direct connect failed, for the service log.
    var report: (@Sendable (String) -> Void)?
    let samples = FailureSamples()
    /// The subscription in the tunnel: URL-test failures are kept under its key.
    var tunnelSubscription: Int64?

    func tcp(host: String, port: Int, timeout: TimeInterval) async -> ProbeResult {
        await tcp(host: host, port: port, timeout: timeout, label: nil)
    }

    func tcp(host: String, port: Int, timeout: TimeInterval, label: String?) async -> ProbeResult {
        #if LAB
        // PTLab: no server is really reached; a believable delay instead (Lab/Mock).
        return await LabPing.probe(label ?? host)
        #else
        return await connect(host: host, port: port, parameters: .tcp, kind: "TCP", timeout: timeout, label: label)
        #endif
    }

    /// A full TLS handshake with the server's SNI. Where the network answers TCP
    /// handshakes itself (a few ms whatever the server) or drops them, only this
    /// measures the server. Any certificate is accepted: REALITY shows the
    /// borrowed site's, and the point is the round trip, not trust.
    func handshake(host: String, port: Int, serverName: String?, timeout: TimeInterval, label: String?) async -> ProbeResult {
        #if LAB
        if true { return await LabPing.probe(label ?? host) }
        #endif
        guard let serverName else { return await tcp(host: host, port: port, timeout: timeout, label: label) }
        let tls = NWProtocolTLS.Options()
        let options = tls.securityProtocolOptions
        sec_protocol_options_set_tls_server_name(options, serverName)
        sec_protocol_options_add_tls_application_protocol(options, "h2")
        sec_protocol_options_add_tls_application_protocol(options, "http/1.1")
        sec_protocol_options_set_verify_block(options, { _, _, complete in complete(true) }, NetworkProbes.blocking)
        return await connect(host: host, port: port, parameters: NWParameters(tls: tls, tcp: NWProtocolTCP.Options()), kind: "TLS", timeout: timeout, label: label)
    }

    private func connect(host: String, port: Int, parameters: NWParameters, kind: String, timeout: TimeInterval, label: String?) async -> ProbeResult {
        guard let nwPort = NWEndpoint.Port(rawValue: UInt16(clamping: port)) else { return .failed(.noAddress) }
        if avoidTunnel { parameters.prohibitedInterfaceTypes = [.other] }
        let connection = NWConnection(host: NWEndpoint.Host(host), port: nwPort, using: parameters)
        let box = ResultBox()
        if let report {
            // The server is named, never its address: the log leaves the app.
            let name = label.map { "«\($0)»" } ?? "«—»"
            box.explain = { failure, error, state, path in
                var parts = [Lf("Пинг %@ напрямую (%@): %@", "\(name)", "\(kind)", "\(failure.title)")]
                if let error { parts.append(NetworkProbes.describe(error)) } else { parts.append(Lf("нет ответа за %@ с, состояние %@", "\(String(format: "%g", timeout))", "\(state)")) }
                if let path { parts.append(L("путь: ") + NetworkProbes.describe(path)) }
                report(parts.joined(separator: "; "))
            }
        }
        let start = DispatchTime.now()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<ProbeResult, Never>) in
                box.continuation = continuation
                connection.stateUpdateHandler = { state in
                    switch state {
                    case .ready:
                        let elapsed = Double(DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000
                        box.finish(.delay(max(1, Int(elapsed))), connection)
                    case let .failed(error):
                        box.error = error
                        box.finish(.failed(NetworkProbes.reason(error)), connection)
                    case let .waiting(error):
                        // DNS or the path may still come up: remember why, keep waiting.
                        box.error = error
                        box.state = "waiting"
                        box.pending = NetworkProbes.reason(error)
                    case .preparing:
                        box.state = "preparing"
                    case .cancelled:
                        box.finish(.failed(box.pending ?? .timeout), connection)
                    default: break
                    }
                }
                // One serial queue: state changes and the deadline never run at once.
                let queue = DispatchQueue(label: "personaltunnel.tcp-probe", qos: .utility)
                connection.start(queue: queue)
                queue.asyncAfter(deadline: .now() + timeout) {
                    box.finish(.failed(box.pending ?? .timeout), connection)
                }
            }
        } onCancel: {
            box.finish(.failed(.timeout), connection, explain: false)
        }
    }

    private static func reason(_ error: NWError) -> ProbeFailure {
        switch error {
        case .dns: return .dns
        case .tls: return .tls
        case let .posix(code):
            switch code {
            case .ECONNREFUSED, .ECONNRESET: return .refused
            case .ETIMEDOUT: return .timeout
            case .ENETUNREACH, .EHOSTUNREACH, .ENETDOWN: return .unreachable
            default: return .other
            }
        default: return .other
        }
    }

    private static func describe(_ error: NWError) -> String {
        switch error {
        case let .posix(code): return "POSIX \(code.rawValue) (\(String(cString: strerror(code.rawValue))))"
        case let .dns(code): return "DNS \(code)"
        case let .tls(status): return "TLS \(status)"
        default: return String(describing: error)
        }
    }

    private static func describe(_ path: NWPath) -> String {
        let status: String
        switch path.status {
        case .satisfied: status = L("есть")
        case .unsatisfied:
            switch path.unsatisfiedReason {
            case .cellularDenied: status = L("нет (сотовые данные запрещены)")
            case .wifiDenied: status = L("нет (Wi-Fi запрещён)")
            case .localNetworkDenied: status = L("нет (локальная сеть запрещена)")
            default: status = L("нет")
            }
        case .requiresConnection: status = L("требует подключения")
        @unknown default: status = L("неизвестно")
        }
        let interfaces = path.availableInterfaces.map { "\($0.name)/\(NetworkProbes.name($0.type))" }
        return interfaces.isEmpty ? status : status + ", " + interfaces.joined(separator: " ")
    }

    private static func name(_ type: NWInterface.InterfaceType) -> String {
        switch type {
        case .wifi: return "wifi"
        case .cellular: return "cellular"
        case .wiredEthernet: return "ethernet"
        case .loopback: return "loopback"
        case .other: return "other"
        @unknown default: return "?"
        }
    }

    /// Through the server in use. It is the only one asked in the tunnel, and under the group's tag (5.0 beta 8): its own
    /// is another when the VPN may go over to others by itself (`AutoStandbys`). `tag` names it here.
    func url(tag: String, link: String, timeoutMs: Int) async -> ProbeResult {
        #if LAB
        let key = tunnelSubscription.map { LatencyService.key($0, tag) } ?? tag
        return await LabPing.probe(key, behind: LabPing.first(of: key))
        #else
        let report = report, samples = samples
        let key = tunnelSubscription.map { LatencyService.key($0, tag) }
        return await withCheckedContinuation { (raw: CheckedContinuation<ProbeResult, Never>) in
            // 3.2.6: the call into the extension's command socket did not return when
            // the extension stalled, and the whole test spun forever (3.2.3). Its
            // answer is given up a little after its own timeout; nothing else changes.
            let continuation = ResumeOnce(raw)
            NetworkProbes.blocking.asyncAfter(deadline: .now() + .milliseconds(timeoutMs + 2000)) {
                continuation.resume(returning: .failed(.timeout))
            }
            NetworkProbes.blocking.async {
                guard let client = LibboxNewStandaloneCommandClient() else {
                    continuation.resume(returning: .failed(.other))
                    return
                }
                do {
                    let result = try client.urlTestOutbound(ConfigBuilder.selectorTag, link: link, timeout: Int32(timeoutMs))
                    if result.error.isEmpty {
                        continuation.resume(returning: .delay(max(1, Int(result.delay))))
                    } else {
                        if samples.take(ProbeFailure.classify(result.error)) { report?(Lf("URL-тест «%@» через туннель: %@", tag, Redactor.hideAddresses(Redactor.redact(result.error)))) }
                        if let key { FailureNotes.shared.set(key, result.error) }
                        continuation.resume(returning: .failed(ProbeFailure.classify(result.error)))
                    }
                } catch {
                    if samples.take(ProbeFailure.classify(error.localizedDescription)) { report?(Lf("URL-тест «%@» через туннель: %@", tag, Redactor.hideAddresses(Redactor.redact(error.localizedDescription)))) }
                    if let key { FailureNotes.shared.set(key, error.localizedDescription) }
                    continuation.resume(returning: .failed(ProbeFailure.classify(error.localizedDescription)))
                }
            }
        }
        #endif
    }
}

/// 3.2.7: whether the tunnel's loopback way out for the app's tests listens.
enum ProbeExitCheck {
    static func isOpen(port: Int, timeout: TimeInterval = 1) -> Bool {
        guard let endpointPort = NWEndpoint.Port(rawValue: UInt16(clamping: port)) else { return false }
        let parameters = NWParameters.tcp
        parameters.requiredInterfaceType = .loopback
        let connection = NWConnection(host: "127.0.0.1", port: endpointPort, using: parameters)
        let done = DispatchSemaphore(value: 0)
        let box = Box()
        connection.stateUpdateHandler = { state in
            switch state {
            case .ready: box.set(true); done.signal()
            case .failed, .waiting, .cancelled: box.set(false); done.signal()
            default: break
            }
        }
        connection.start(queue: DispatchQueue(label: "personaltunnel.probe-exit"))
        _ = done.wait(timeout: .now() + timeout)
        connection.cancel()
        return box.value ?? false
    }

    private final class Box: @unchecked Sendable {
        private let lock = NSLock()
        private var stored: Bool?
        var value: Bool? { lock.lock(); defer { lock.unlock() }; return stored }
        func set(_ value: Bool) { lock.lock(); if stored == nil { stored = value }; lock.unlock() }
    }
}

// PTLab (`LAB`): no core in the app; its LocalCoreProbes is in Lab/Mock.
#if !LAB
/// Without the VPN the app's own core measures servers (3.0): each subscription's
/// servers run in a core without a tunnel, and a URL is fetched through every
/// server the way a connection would use it, UDP protocols included. Tags are
/// `subscriptionID:tag`, as for direct targets.
final class LocalCoreProbes: LatencyProbes, @unchecked Sendable {
    private static let blocking = DispatchQueue(label: "personaltunnel.local-core", qos: .utility, attributes: .concurrent)
    private let lock = NSLock()
    private var probers: [Int64: PtbridgeProber]
    /// Xray-core for the servers only it can run, one per subscription that has them.
    private var xrays: [PtbridgeXrayInstance] = []
    /// 3.1.15: Xray-core's log for this run («info»: only there does Xray say why a
    /// server failed) and each Xray-backed server's local port, by test tag.
    private let xrayLog: URL
    private let xrayPrefixes: [String: String]
    /// Receives the core's own words for the first few failures of a run.
    var report: ((String) -> Void)?
    private let samples = FailureSamples()

    private init(probers: [Int64: PtbridgeProber], xrays: [PtbridgeXrayInstance], xrayLog: URL, xrayPrefixes: [String: String]) {
        self.probers = probers
        self.xrays = xrays
        self.xrayLog = xrayLog
        self.xrayPrefixes = xrayPrefixes
    }

    /// Starts a core for every subscription, with its own options (5.0 beta 8: the first servers of its chains are in them);
    /// those that do not start are returned with the reason, and their servers fall back to TCP.
    /// `interface`: the physical interface the cores' connections are bound to (PT-06).
    /// `exit`: with the kill switch, the tunnel's loopback way out every server is dialled through (3.2.7).
    static func start(_ subscriptions: [(subscription: Subscription, options: TunnelOptions)], interface: String?, exit: ProbeExit? = nil) -> (probes: LocalCoreProbes, failed: [Int64: String]) {
        var probers: [Int64: PtbridgeProber] = [:]
        var xrays: [PtbridgeXrayInstance] = []
        var failed: [Int64: String] = [:]
        var xrayPrefixes: [String: String] = [:]
        let xrayLog = FileManager.default.temporaryDirectory.appendingPathComponent("xray-probe-\(UUID().uuidString).log")
        for (subscription, options) in subscriptions {
            // 3.3 beta 2 (PT-02): the subscription's own Xray instance in the app's
            // process; its servers' `xray-local` outbounds name it (no local port).
            let instance = XrayBacked.appInstance(subscription.id)
            do {
                if let runtime = ConfigBuilder.xrayRuntime(subscription: subscription, options: options, instance: instance) {
                    // One log for every instance of the run: Xray keeps one log per process.
                    let config = XrayBacked.prepare(runtime, interface: interface, logPath: xrayLog.path, level: "info", exit: exit)
                    var error: NSError?
                    if let xray = PtbridgeStartXray(instance, config.serialized(pretty: false), &error), error == nil {
                        xrays.append(xray)
                        for (id, prefix) in XrayBacked.prefixes(for: subscription.nodes.map(XrayBacked.promoted), instance: instance) {
                            xrayPrefixes["\(subscription.id):\(id)"] = prefix
                        }
                    } else {
                        failed[subscription.id] = Lf("Xray-core не запустился: %@", error?.localizedDescription ?? "—")
                        continue
                    }
                }
                let config = try ConfigBuilder.probe(subscription: subscription, options: options, interface: interface, exit: exit).serialized(pretty: false)
                var error: NSError?
                if let prober = PtbridgeNewProber(config, &error), error == nil {
                    probers[subscription.id] = prober
                } else {
                    failed[subscription.id] = error?.localizedDescription ?? L("ядро не запустилось")
                }
            } catch {
                failed[subscription.id] = (error as? ImportError)?.message ?? error.localizedDescription
            }
        }
        return (LocalCoreProbes(probers: probers, xrays: xrays, xrayLog: xrayLog, xrayPrefixes: xrayPrefixes), failed)
    }

    func close() {
        lock.lock()
        let all = probers.values
        let running = xrays
        probers = [:]
        xrays = []
        lock.unlock()
        for prober in all { prober.close() }
        for xray in running { xray.close() }
        try? FileManager.default.removeItem(at: xrayLog)
    }

    /// Xray-core's own reason for the last failure through an Xray-backed server.
    /// Xray may still be retrying when sing-box's test gives up: read again once.
    private func xrayReason(_ tag: String) -> String? {
        guard let prefix = xrayPrefixes[tag] else { return nil }
        for attempt in 0 ..< 2 {
            if attempt > 0 { Thread.sleep(forTimeInterval: 1.5) }
            guard let data = try? Data(contentsOf: xrayLog) else { continue }
            if let reason = XrayBacked.failure(inLog: String(decoding: data, as: UTF8.self), prefix: prefix) { return reason }
        }
        return nil
    }

    private func prober(_ subscription: Int64) -> PtbridgeProber? {
        lock.lock()
        defer { lock.unlock() }
        return probers[subscription]
    }

    func tcp(host _: String, port _: Int, timeout _: TimeInterval) async -> ProbeResult { .failed(.unsupported) }

    func url(tag: String, link: String, timeoutMs: Int) async -> ProbeResult {
        guard let colon = tag.firstIndex(of: ":"), let subscription = Int64(tag[..<colon]), let prober = prober(subscription) else {
            return .failed(.other)
        }
        let inner = String(tag[tag.index(after: colon)...])
        return await withCheckedContinuation { continuation in
            LocalCoreProbes.blocking.async {
                guard let result = prober.test(inner, link: link, timeoutMs: Int32(timeoutMs)) else {
                    continuation.resume(returning: .failed(.other))
                    return
                }
                if result.error.isEmpty {
                    continuation.resume(returning: .delay(max(1, Int(result.delay))))
                } else {
                    // 3.1.15: through Xray-core, Xray's own reason after sing-box's
                    // («connection reset by peer» from the local port said nothing).
                    var text = result.error
                    if let reason = self.xrayReason(tag) { text = Lf("%@ — Xray-core: %@", text, reason) }
                    if self.samples.take(ProbeFailure.classify(result.error)) { self.report?(Lf("URL-тест «%@» ядром приложения: %@", inner, Redactor.hideAddresses(Redactor.redact(text)))) }
                    FailureNotes.shared.set(tag, text)
                    continuation.resume(returning: .failed(ProbeFailure.classify(result.error)))
                }
            }
        }
    }
}
#endif

/// The core's own words for each server's last failed test (3.1.2), by result key:
/// the server's page shows them, so a «certificate» or a «timeout» can be told
/// apart into what exactly went wrong. Addresses are hidden.
final class FailureNotes: @unchecked Sendable {
    static let shared = FailureNotes()
    private let lock = NSLock()
    private var notes: [String: String] = [:]

    func set(_ key: String, _ text: String) {
        let clean = Redactor.hideAddresses(Redactor.redact(text))
        lock.lock(); notes[key] = clean; lock.unlock()
    }

    func clear(_ key: String) {
        lock.lock(); notes[key] = nil; lock.unlock()
    }

    /// «Удалить все данные» (3.2.1).
    func clearAll() {
        lock.lock(); notes = [:]; lock.unlock()
    }

    func note(_ key: String) -> String? {
        lock.lock(); defer { lock.unlock() }
        return notes[key]
    }
}

/// The first failures of a run, so the log says why without filling up: silent
/// servers, and (3.1.0) those that answered with an error — a certificate, a
/// handshake — whose words say what to fix. 3.5.14: ten and forty (were three and
/// eight): a subscription whose every server failed told why for eight of them.
final class FailureSamples: @unchecked Sendable {
    private let lock = NSLock()
    private var silent = 10
    private var errors = 40

    func take(_ failure: ProbeFailure = .other) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if failure == .timeout || failure == .dns {
            guard silent > 0 else { return false }
            silent -= 1
        } else {
            guard errors > 0 else { return false }
            errors -= 1
        }
        return true
    }
}

/// A continuation that only its first answer reaches.
private final class ResumeOnce: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<ProbeResult, Never>?

    init(_ continuation: CheckedContinuation<ProbeResult, Never>) { self.continuation = continuation }

    func resume(returning result: ProbeResult) {
        lock.lock()
        let target = continuation
        continuation = nil
        lock.unlock()
        target?.resume(returning: result)
    }
}

private final class ResultBox: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false
    var continuation: CheckedContinuation<ProbeResult, Never>?
    var pending: ProbeFailure?
    /// What the connection last said, for the log.
    var error: NWError?
    var state = "setup"
    var explain: ((ProbeFailure, NWError?, String, NWPath?) -> Void)?

    func finish(_ result: ProbeResult, _ connection: NWConnection, explain shouldExplain: Bool = true) {
        lock.lock()
        let first = !done
        done = true
        let target = continuation
        continuation = nil
        lock.unlock()
        guard first else { return }
        if shouldExplain, case let .failed(failure) = result, let explain {
            explain(failure, error, state, connection.currentPath)
        }
        connection.stateUpdateHandler = nil
        connection.cancel()
        target?.resume(returning: result)
    }
}

typealias LatencyEntry = KeptPings.Ping

struct LatencyProgress: Equatable {
    var running = false
    var done = 0
    var total = 0
}

/// Keeps ping results and runs tests. Results reach the lists in batches.
final class LatencyService {
    /// Key: `subscriptionID:tag`. 5.0 beta 9 (the owner): it begins with what the last pings said (`kept`), for as long as
    /// `Prefs.pingTerm` says.
    private(set) var results: [String: LatencyEntry] { didSet { edition += 1 } }
    /// Another one with every result that comes or goes.
    private(set) var edition = 0
    /// 3.6.21 (the owner: analytics showed «timeout» instead of the delay): the
    /// last answer of each server, kept when a later test fails.
    /// 3.6.24 (the owner: after a launch the delay tile stayed empty until a new
    /// test): kept across launches. 5.0 beta 9: those that did not answer as well.
    private var kept: KeptPings
    private static let answersKey = "pt.latency.lastDelays", silencesKey = "pt.latency.lastFailures"
    /// What is older was kept from an earlier launch.
    private let began = Date()

    init() {
        let defaults = Prefs.defaults
        kept = KeptPings(answers: defaults.dictionary(forKey: Self.answersKey) as? [String: [Double]] ?? [:],
                         silences: defaults.dictionary(forKey: Self.silencesKey) as? [String: String] ?? [:])
        results = kept.last(Prefs.pingTerm)
        refreshLater()
    }

    /// PTLab 3.46: those shown for long enough go; once a longer term is chosen, those not too old for it come back.
    func refresh() {
        let next = kept.last(Prefs.pingTerm)
        let keys = Set(next.keys).symmetricDifference(results.keys)
        if !keys.isEmpty {
            results = next
            changed.value = keys
        }
        refreshLater()
    }

    private var refreshing: DispatchWorkItem?

    /// As the oldest one is due to go. Those of one test go together, not a second apart each.
    private func refreshLater() {
        refreshing?.cancel()
        guard let oldest = results.values.lazy.map(\.date).min() else { return }
        let work = DispatchWorkItem { [weak self] in self?.refresh() }
        refreshing = work
        DispatchQueue.main.asyncAfter(deadline: .now() + max(30, oldest.timeIntervalSinceNow + TimeInterval(Prefs.pingTerm * 60)), execute: work)
    }

    private var storing = false

    /// 5.0 beta 9 (the owner: «Analytics» lagged once, as a ping was looked at): once for all that come within a second, and
    /// off the main thread. Each answer had the whole table written anew: with 900 servers tested, 900 times.
    private func storeSoon() {
        guard !storing else { return }
        storing = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            self?.storing = false
            self?.store()
            self?.refreshLater()
        }
    }

    private func store() {
        let kept = kept
        Prefs.write { defaults in
            let (answers, silences) = kept.stored()
            defaults.set(answers.isEmpty ? nil : answers, forKey: Self.answersKey)
            defaults.set(silences.isEmpty ? nil : silences, forKey: Self.silencesKey)
        }
    }

    /// Keys changed by the last batch.
    let changed = Observable<Set<String>>([])
    let progress = Observable(LatencyProgress())
    private(set) var testing: Set<String> = []
    private var task: Task<Void, Never>?
    /// The app's own core for the running test without the VPN.
    private var local: LocalCoreProbes?
    /// Outcome of the running test, summed up in the log when it ends.
    private var tally: [ProbeFailure: Int] = [:]
    private var answered = 0

    static func key(_ subscription: Int64, _ tag: String) -> String { "\(subscription):\(tag)" }

    static func modeTitle(_ mode: String) -> String {
        switch mode {
        case "classic": return L("Классика")
        case "alternative": return L("Альтернативный")
        default: return L("Основной")
        }
    }

    func entry(_ subscription: Int64, _ tag: String) -> LatencyEntry? { results[LatencyService.key(subscription, tag)] }

    /// The server's last delay that came back, whatever came after it.
    func lastDelay(_ subscription: Int64, _ tag: String) -> LatencyEntry? { kept.answers[LatencyService.key(subscription, tag)] }

    /// Whether a ping of it has ended since the app was opened.
    func isTested(_ subscription: Int64, _ tag: String) -> Bool { entry(subscription, tag).map { $0.date >= began } ?? false }

    func isTesting(_ subscription: Int64, _ tag: String) -> Bool { testing.contains(LatencyService.key(subscription, tag)) }

    /// Servers tapped while a test runs: they are tested right after it, in one go.
    private var pending: [(subscription: Subscription, node: ServerNode)] = []

    /// Starts a test of the given servers; an already running test is stopped first.
    /// `tunnelUp`: the VPN is on, so direct connects must go around it.
    func test(_ items: [(subscription: Subscription, node: ServerNode)], tunnelSubscription: Int64?, tunnelUp: Bool) {
        cancel()
        if Self.tunnelSettling {
            waitForTunnel(items)
            return
        }
        run(items, tunnelSubscription: tunnelSubscription, tunnelUp: tunnelUp, continuing: false)
    }

    // MARK: Waiting for the tunnel (3.1.10)

    /// Servers asked for while the VPN connects, reconnects or stops: tested once
    /// it has settled. With the kill switch iOS lets nothing out around the
    /// tunnel in between, and the app's own tests read «write udp …:53: no route
    /// to host», shown as a DNS failure, until the new server was up.
    private var deferred: [(subscription: Subscription, node: ServerNode)] = []
    private var waitingForTunnel = false
    private var waitGeneration = 0

    private static var tunnelSettling: Bool {
        let state = App.shared.tunnel.state.value
        return state.isBusy || state == .connecting
    }

    private func waitForTunnel(_ items: [(subscription: Subscription, node: ServerNode)]) {
        var keys = Set<String>()
        for item in items {
            let key = LatencyService.key(item.subscription.id, item.node.id)
            guard !testing.contains(key), !keys.contains(key) else { continue }
            keys.insert(key)
            deferred.append(item)
        }
        if !keys.isEmpty {
            testing.formUnion(keys)
            var progress = self.progress.value
            if progress.running {
                progress.total += keys.count
            } else {
                progress = LatencyProgress(running: true, done: 0, total: keys.count)
            }
            self.progress.value = progress
            changed.value = keys
        }
        guard !waitingForTunnel else { return }
        waitingForTunnel = true
        waitGeneration += 1
        let generation = waitGeneration
        App.shared.tunnel.state.observe(self, fireNow: false) { [weak self] _ in self?.tunnelSettled(force: false) }
        // A tunnel that never settles does not hold the test forever.
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [weak self] in
            guard let self, self.waitGeneration == generation else { return }
            self.tunnelSettled(force: true)
        }
    }

    private func tunnelSettled(force: Bool) {
        guard waitingForTunnel, force || !Self.tunnelSettling else { return }
        waitingForTunnel = false
        App.shared.tunnel.state.removeObserver(self)
        let items = deferred
        deferred = []
        guard !items.isEmpty else { return }
        run(items, tunnelSubscription: App.shared.tunnelSubscription, tunnelUp: App.shared.tunnel.state.value != .disconnected, continuing: true)
    }

    /// A server tapped (or swiped) for its ping. A running test is not stopped: the
    /// server joins it and shows its spinner at once, so several can be tapped in a row.
    func add(_ items: [(subscription: Subscription, node: ServerNode)], tunnelSubscription: Int64?, tunnelUp: Bool) {
        if waitingForTunnel || (task == nil && Self.tunnelSettling) {
            waitForTunnel(items)
            return
        }
        guard task != nil else {
            test(items, tunnelSubscription: tunnelSubscription, tunnelUp: tunnelUp)
            return
        }
        var keys = Set<String>()
        for item in items {
            let key = LatencyService.key(item.subscription.id, item.node.id)
            guard !testing.contains(key), !keys.contains(key) else { continue }
            keys.insert(key)
            pending.append(item)
        }
        guard !keys.isEmpty else { return }
        testing.formUnion(keys)
        var progress = self.progress.value
        progress.total += keys.count
        self.progress.value = progress
        changed.value = keys
    }

    private func run(_ items: [(subscription: Subscription, node: ServerNode)], tunnelSubscription: Int64?, tunnelUp: Bool, continuing: Bool) {
        guard !items.isEmpty else { return }
        let mode = LatencyMode.named(Prefs.pingMode)
        let log: @Sendable (Int32, String) -> Void = { level, text in DispatchQueue.main.async { App.shared.core.note(text, level: level) } }
        let runner = LatencyRunner(probes: NetworkProbes(avoidTunnel: tunnelUp, report: { log(3, $0) }, tunnelSubscription: tunnelSubscription))
        tally = [:]
        answered = 0
        let keys = Set(items.map { LatencyService.key($0.subscription.id, $0.node.id) })
        // This test's own words replace the last ones.
        for key in keys { FailureNotes.shared.clear(key) }
        if continuing {
            // Already counted and spinning since they were added.
            testing.formUnion(keys)
        } else {
            testing = keys
            progress.value = LatencyProgress(running: true, done: 0, total: items.count)
            changed.value = keys
        }
        // Servers of the subscription in the tunnel get the URL test; the rest a direct connect.
        var live: [LatencyRunner.Target] = []
        var direct: [LatencyRunner.Target] = []
        // A server tested on its own (tapped) always gets its full second try.
        let many = items.count > 10
        var owner: [String: Int64] = [:]
        var directSubscriptions: [Int64: Subscription] = [:]
        // 3.1.6: only the server in use is measured through the tunnel, the others of its subscription by the app's core
        // like the rest.
        let inUse = tunnelSubscription.flatMap(App.shared.library.subscription).flatMap(App.shared.library.selectedNodeID(in:))
        for item in items {
            let address = item.node.address
            let target = LatencyRunner.Target(tag: item.node.id, host: address?.host, port: address?.port, udp: item.node.isUDPBased,
                                              label: item.node.name, tlsName: item.node.tlsServerName,
                                              silentBefore: many && silentBefore(item.subscription.id, item.node.id))
            owner[LatencyService.key(item.subscription.id, item.node.id)] = item.subscription.id
            if item.subscription.id == tunnelSubscription, item.node.id == inUse {
                live.append(target)
            } else {
                direct.append(TargetKeyed.wrap(target, item.subscription.id))
                directSubscriptions[item.subscription.id] = item.subscription
            }
        }
        // Servers outside the tunnel: the app's own core URL-tests them. 3.3 (PT-06):
        // with the VPN on, its connections are bound to the physical interface, so
        // they measure the server itself and the tunnel keeps no hole for them. With
        // the kill switch iOS lets nothing around the tunnel. Until 3.2.6 they then
        // went through the connected server — a chain where UDP servers could not
        // answer and providers refused connections to their other servers (EOF,
        // Reality, certificate). 3.2.7: they leave by the tunnel's loopback way out,
        // straight to each server (`ProbeExit`).
        // 5.0 beta 8: a server behind another one is tested through that one, as it is used, and never straight. One whose
        // first server is gone cannot be used at all: said at once.
        let toStart = directSubscriptions.values.map { (subscription: $0, options: App.shared.store.probeOptions(for: $0)) }
        let tags = Set(direct.map(\.tag))
        let chained = toStart.flatMap { subscription, options in
            options.chains.map { (key: LatencyService.key(subscription.id, $0.server), problem: $0.problem?.error(subscription.node($0.server)?.name ?? $0.server).message) }
        }.filter { tags.contains($0.key) }
        let behind = Set(chained.map(\.key))
        let shut = Dictionary(chained.compactMap { chain in chain.problem.map { (chain.key, $0) } }, uniquingKeysWith: { first, _ in first })
        let asked = direct.filter { shut[$0.tag] == nil }
        let names = directSubscriptions.mapValues(\.name)
        let liveID = tunnelSubscription
        let total = items.count
        let directHow = L("ядром приложения")
        let how = live.isEmpty ? directHow : (direct.isEmpty ? L("через туннель") : Lf("%@ через туннель, %@ %@", "\(live.count)", "\(direct.count)", directHow))
        log(4, Lf("Проверка задержки: %@ %@; режим «%@», VPN %@", "\(Format.plural(items.count, L("сервер"), L("сервера"), L("серверов")))", "\(how)", "\(LatencyService.modeTitle(Prefs.pingMode))", "\(tunnelUp ? L("включён") : L("выключен"))"))
        task = Task { [weak self] in
            let deliver: @Sendable ([String: ProbeResult], Int64?) async -> Void = { batch, subscription in
                await MainActor.run {
                    guard let self, !Task.isCancelled else { return }
                    var keys = Set<String>()
                    for (tag, result) in batch {
                        let key = subscription.map { LatencyService.key($0, tag) } ?? tag
                        let entry = LatencyEntry(result: result, date: Date())
                        self.results[key] = entry
                        self.kept.take(entry, for: key)
                        // 3.8 (PTLab 2.33): the day's history for «Надёжность за сутки».
                        if case let .delay(value) = result { ReliabilityStore.record(key, delay: value) } else { ReliabilityStore.record(key, delay: nil) }
                        switch result {
                        case .delay: self.answered += 1
                        case let .failed(reason): self.tally[reason, default: 0] += 1
                        }
                        self.testing.remove(key)
                        keys.insert(key)
                    }
                    self.storeSoon()
                    var progress = self.progress.value
                    progress.done += batch.count
                    self.progress.value = progress
                    self.changed.value = keys
                }
            }
            // Not tested, and why.
            func refuse(_ reasons: [String: String]) async {
                guard !reasons.isEmpty else { return }
                for (key, why) in reasons { FailureNotes.shared.set(key, why) }
                await deliver(reasons.mapValues { _ in .failed(.other) }, nil)
            }
            await refuse(shut)
            // The tunnel's own servers: the URL test through the extension, without the
            // TCP prefilter (a connect around the tunnel finds no route on iOS 27).
            var liveMode = mode
            liveMode.tcpFilter = false
            if !live.isEmpty { await runner.run(live, mode: liveMode, tunnel: true) { await deliver($0, liveID) } }
            if !asked.isEmpty, !Task.isCancelled {
                let (started, exitOpen) = await Self.cores(for: toStart, tunnelUp: tunnelUp)
                if let exitOpen {
                    log(exitOpen ? 4 : 3, exitOpen ? L("Kill switch: ядро приложения проверяет серверы через выход туннеля, напрямую до каждого.")
                        : L("Kill switch: выхода для проверок в туннеле нет — серверы проверяются через подключённый сервер, UDP-серверы могут не ответить. Переподключите VPN."))
                }
                await MainActor.run { self?.local = started.probes }
                for (id, reason) in started.failed {
                    log(3, Lf("Ядро приложения не запустилось для «%@»: %@. Пинг этой подписки — по TCP.", "\(names[id] ?? "—")", "\(reason)"))
                }
                func failure(_ target: LatencyRunner.Target) -> String? { started.failed.first { target.tag.hasPrefix("\($0.key):") }?.value }
                let fallback = asked.filter { failure($0) != nil && !behind.contains($0.tag) }
                let measured = asked.filter { failure($0) == nil }
                await refuse(Dictionary(asked.filter { behind.contains($0.tag) }.compactMap { target in failure(target).map { (target.tag, $0) } }, uniquingKeysWith: { first, _ in first }))
                if !measured.isEmpty, !Task.isCancelled {
                    started.probes.report = { log(3, $0) }
                    let core = LatencyRunner(probes: started.probes)
                    let coreMode = exitOpen == true ? LatencyMode.localCoreThroughExit(link: mode.link) : LatencyMode.localCore(link: mode.link)
                    await core.run(measured, mode: coreMode, tunnel: true) { await deliver($0, nil) }
                }
                if !fallback.isEmpty, !Task.isCancelled { await runner.run(fallback, mode: mode, tunnel: false) { await deliver($0, nil) } }
                started.probes.close()
                await MainActor.run { if self?.local === started.probes { self?.local = nil } }
            }
            await MainActor.run {
                guard let self, !Task.isCancelled else { return }
                let reasons = self.tally.sorted { $0.value > $1.value }.map { "\($0.key.title) ×\($0.value)" }
                log(4, Lf("Проверка задержки завершена: ответили %@ из %@", "\(self.answered)", "\(total)") + (reasons.isEmpty ? "." : "; " + reasons.joined(separator: ", ")))
                guard self.pending.isEmpty else {
                    let next = self.pending
                    self.pending = []
                    self.run(next, tunnelSubscription: App.shared.tunnelSubscription,
                             tunnelUp: App.shared.tunnel.state.value != .disconnected, continuing: true)
                    return
                }
                self.task = nil
                self.finish()
            }
        }
    }

    /// The server stayed silent in a test of the last six hours (3.1.0): a silent
    /// first try is then its answer, without the second, longer one.
    private func silentBefore(_ subscription: Int64, _ tag: String) -> Bool {
        guard let entry = results[LatencyService.key(subscription, tag)], Date().timeIntervalSince(entry.date) < 6 * 3600,
              case let .failed(reason) = entry.result else { return false }
        return reason == .timeout || reason == .dns
    }

    func cancel() {
        task?.cancel()
        task = nil
        pending = []
        deferred = []
        if waitingForTunnel {
            waitingForTunnel = false
            App.shared.tunnel.state.removeObserver(self)
        }
        local?.close()
        local = nil
        if progress.value.running { finish() }
    }

    /// The app's own core for servers outside the tunnel, its connections kept out of it: by Wi-Fi or cellular itself, or
    /// with the kill switch by the tunnel's own way out (`exitOpen`; nil: not needed).
    private static func cores(for subscriptions: [(subscription: Subscription, options: TunnelOptions)], tunnelUp: Bool) async
        -> (started: (probes: LocalCoreProbes, failed: [Int64: String]), exitOpen: Bool?) {
        let bound = tunnelUp && !Prefs.killSwitch, exit = tunnelUp && Prefs.killSwitch ? Prefs.probeExit : nil
        return await Task.detached(priority: .utility) {
            // A tunnel started by an older build (or whose port was taken) has no way out.
            let open = exit.map { ProbeExitCheck.isOpen(port: $0.port) }
            return (LocalCoreProbes.start(subscriptions, interface: bound ? PhysicalInterface.current() : nil, exit: open == true ? exit : nil), open)
        }.value
    }

    // MARK: Two servers in a row (5.0 beta 8)

    enum Way: Equatable, Sendable { case delay(Int), silent(String) }

    /// How long the whole way through `first` and then `node` takes, or which of them does not answer. Nothing of it is kept:
    /// it is asked before the chain is saved, and before the server's own `fingerprint` is.
    static func measure(_ node: ServerNode, of subscription: Subscription, behind first: ServerChains.Key, fingerprint: String?) async -> Way {
        var own = subscription, chains = ServerChains(), options = Prefs.tunnelOptions
        if let index = own.nodes.firstIndex(where: { $0.id == node.id }) { own.nodes[index] = node }
        let key = ServerChains.Key(subscription: own.id, server: node.id), library = App.shared.library
        chains[key] = first
        options.ownFingerprints[key] = fingerprint
        options = library.chained(options, on: own, selected: node.id, by: chains)
        if let problem = options.chains.first?.problem { return .silent(problem.error(node.name).message) }
        switch await ask(node.id, of: own, options) {
        case let .success(.delay(delay)): return .delay(delay)
        case let .success(.failed(reason)):
            guard !Task.isCancelled, let subscription = library.subscription(first.subscription) else { return .silent(reason.title) }
            if case .success(.delay) = await ask(first.server, of: subscription, Prefs.tunnelOptions) {
                return .silent(Lf("Первый сервер отвечает, а этот через него — нет: %@", reason.title))
            }
            return .silent(L("Первый сервер не отвечает"))
        case let .failure(error): return .silent(error.message)
        }
    }

    /// One server, by a core of its own.
    private static func ask(_ server: String, of subscription: Subscription, _ options: TunnelOptions) async -> Result<ProbeResult, ImportError> {
        let alone = ConfigBuilder.tunnelSubscription(subscription, selected: server, options: TunnelOptions())
        let (started, exitOpen) = await cores(for: [(alone, options)], tunnelUp: App.shared.tunnel.state.value != .disconnected)
        defer { started.probes.close() }
        if let why = started.failed[subscription.id] { return .failure(ImportError(why)) }
        let link = LatencyMode.named(Prefs.pingMode).link, tag = key(subscription.id, server), told = Told()
        await LatencyRunner(probes: started.probes).run([LatencyRunner.Target(tag: tag, host: nil, port: nil, udp: false)],
                                                        mode: exitOpen == true ? .localCoreThroughExit(link: link) : .localCore(link: link), tunnel: true) { await told.take($0[tag]) }
        return .success(await told.result ?? .failed(.timeout))
    }

    private actor Told {
        private(set) var result: ProbeResult?
        func take(_ next: ProbeResult?) { if let next { result = next } }
    }

    /// 5.0 beta 8: what the last ping of a server said is not true of it any more.
    func forget(_ subscription: Int64, _ server: String) {
        let key = LatencyService.key(subscription, server)
        results[key] = nil
        kept.forget(key)
        storeSoon()
        FailureNotes.shared.clear(key)
        changed.value = [key]
    }

    /// «Удалить все данные» (3.2.1): every result, with the test stopped first.
    func clearResults() {
        cancel()
        let keys = Set(results.keys)
        results = [:]
        kept = KeptPings()
        store()
        ReliabilityStore.erase()
        FailureNotes.shared.clearAll()
        if !keys.isEmpty { changed.value = keys }
    }

    private func finish() {
        let left = testing
        testing = []
        progress.value = LatencyProgress(running: false, done: progress.value.done, total: progress.value.total)
        if !left.isEmpty { changed.value = left }
    }
}

/// Direct targets carry their subscription in the tag so results map back.
private enum TargetKeyed {
    static func wrap(_ target: LatencyRunner.Target, _ subscription: Int64) -> LatencyRunner.Target {
        LatencyRunner.Target(tag: LatencyService.key(subscription, target.tag), host: target.host, port: target.port, udp: target.udp, label: target.label,
                             tlsName: target.tlsName, silentBefore: target.silentBefore)
    }
}
