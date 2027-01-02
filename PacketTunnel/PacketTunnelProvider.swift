import Darwin
import os
import Foundation
import Libbox
import Network
import NetworkExtension
import notify
import TunnelCore
import UserNotifications

/// Runs the sing-box core inside the Network Extension.
///
/// The configuration comes from the start options when the app starts the tunnel
/// and from the shared container when the system does (on demand, Settings,
/// Control Center).
final class PacketTunnelProvider: NEPacketTunnelProvider {
    private let queue: DispatchQueue = {
        let queue = DispatchQueue(label: "personaltunnel.tunnel")
        queue.setSpecific(key: PacketTunnelProvider.queueKey, value: ())
        return queue
    }()

    private static let queueKey = DispatchSpecificKey<Void>()
    /// 3.2.4: the tunnel is stopping; the cores may still be closing off the queue.
    private var stopping = false
    private var commandServer: LibboxCommandServer?
    private lazy var platform = TunnelPlatform(provider: self)
    private var paths: SharedPaths?
    private static var coreIsSetUp = false
    /// Memory written to the service log once a minute (3.0 beta: measuring the
    /// extension with both cores linked in).
    private var memoryTimer: DispatchSourceTimer?
    /// The memory sample last written for the app (3.2.9).
    private var memoryStored: MemorySample?
    #if TUNNEL_XRAY
    /// Xray-core for the servers only it can run, beside sing-box.
    private var xray: PtbridgeXrayInstance?
    #endif
    /// The Xray configuration of the running tunnel; a network change restarts
    /// Xray with it.
    private var xrayRuntime: JSONValue?
    /// The core's log level now (3.3, PT-16): «info» ends with the diagnostic half hour.
    private var logLevel: String?
    /// The physical network Xray's connections are bound to; a change restarts Xray.
    private var xrayPath: NWPathMonitor?
    private var xrayInterface: String?
    private var memoryPeak: Double = 0
    /// The last memory line written to the extension's log (3.0.6: it is sampled
    /// every 15 s, written when it moves by a megabyte or every ten minutes).
    private var memoryLogged: MemorySample?
    private var memoryFreedAt: Date?
    private var memoryStartedAt: Date?
    /// 3.5.23: the session's traffic over time, noted on the memory timer and
    /// stored with the memory sample (no wake-up or write of its own).
    private var traffic = TrafficTimeline()
    /// 3.6.23: notes the traffic every minute in the session's first half hour.
    private var earlyTrafficTimer: DispatchSourceTimer?
    /// 3.6.21: what the session's earlier core instances counted (see `TrafficCarry`).
    private var carry = TrafficCarry(started: 0)
    /// 3.12.1: where the last `[cpu]` line left off — time, the process's use, the phone's sleep, traffic.
    private var usageMark: (date: Date, use: ProcessUse, slept: Double, down: Int64, up: Int64)?
    /// 5.0 beta 6: the network the phone is on, what went over each since the last line, and how many times the phone fell
    /// asleep since then.
    private var networkKind: NetworkUse.Kind?
    private var networkUse: NetworkUse?
    private var sleeps = 0
    /// 3.13.1 (battery): the last ten minutes of samples (every two minutes), for `idleBurn`.
    private var recentUsage: [(date: Date, cpu: Double, collecting: Double, bytes: Int64)] = []
    private var burnRestartedAt: Date?
    /// 5.0 beta 8: the server in use, as the configuration names it, when the tunnel chooses among several («Автовыбор»).
    private var held: String?
    /// 5.0 beta 8: what the owner's plan asks for on the network the iPhone is on («Сервер для каждой сети»).
    private var networks: TunnelNetworks?
    #if TUNNEL_XRAY
    private lazy var autoListener = AutoListener(self)
    #endif

    // MARK: Lifecycle

    override func startTunnel(options: [String: NSObject]?, completionHandler: @escaping (Error?) -> Void) {
        queue.async {
            let defaults = AppGroup.defaults
            // 3.1.8: an error left by an earlier start is not this start's.
            defaults.removeObject(forKey: SharedKey.lastTunnelError)
            // 3.1.12: marked before the core starts, not after. An extension that
            // died inside the start (a Go panic, the memory limit) left no trace:
            // the app showed «connecting», then «not connected», and nothing else.
            // Now the app reports the end with the core's own words.
            defaults.set(Date().timeIntervalSince1970, forKey: SharedKey.tunnelStartedAt)
            // 3.3 beta 4: an extension of an older build ended by installing a newer
            // one is not a crash.
            defaults.set(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String, forKey: SharedKey.tunnelStartedBuild)
            // 3.6.21: a new session counts from zero.
            self.carry = TrafficCarry(started: Int64(Date().timeIntervalSince1970))
            defaults.set(self.carry.encoded, forKey: SharedKey.trafficCarry)
            do {
                try self.start(options: options)
                defaults.removeObject(forKey: SharedKey.lastTunnelError)
                let core = Bundle.main.object(forInfoDictionaryKey: "PersonalTunnelCore") as? String ?? "?"
                // 5.0 beta 2: with the build — the beta and the app write into the same log.
                let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
                self.event("запуск, ядро \(core), сборка \(build)")
                self.log("ядро расширения: \(core)")
                self.startMemoryLog()
                self.watchDisplay()
                completionHandler(nil)
            } catch {
                let message = Redactor.redact(error.localizedDescription)
                defaults.set(message, forKey: SharedKey.lastTunnelError)
                defaults.removeObject(forKey: SharedKey.tunnelStartedAt)
                self.event("запуск не удался: \(message)")
                self.shutDown()
                completionHandler(TunnelError(message).bridged)
            }
        }
    }

    override func stopTunnel(with reason: NEProviderStopReason, completionHandler: @escaping () -> Void) {
        queue.async {
            // 3.3 beta 4: marked as stopped before the core is closed, not after: an
            // update (stop reason 9) ends the process while the core is closing, and
            // the app then reported a tunnel the system had ended without a stop.
            AppGroup.defaults.removeObject(forKey: SharedKey.tunnelStartedAt)
            self.stopping = true
            self.saveSessionSummary()
            self.noteUsage(last: true)
            self.log("остановка, причина \(reason.rawValue)")
            self.event("остановка, причина \(reason.rawValue)")
            // 3.2.4: iOS shows the VPN off only after the completion handler. The
            // cores close their connections first; with connections still waiting on
            // a server (15 s each) that took seconds. They get 1.5 s, then the stop
            // goes on without them: the process ends right after anyway.
            let started = DispatchTime.now()
            let closed = DispatchSemaphore(value: 0)
            DispatchQueue.global(qos: .userInitiated).async {
                self.shutDown()
                closed.signal()
            }
            let inTime = closed.wait(timeout: .now() + 1.5) == .success
            let seconds = Double(DispatchTime.now().uptimeNanoseconds - started.uptimeNanoseconds) / 1_000_000_000
            let took = String(format: "%.1f", seconds)
            self.event(inTime ? "ядро закрыто за \(took) с" : "ядро закрывается дольше 1,5 с: остановка без ожидания")
            // 3.1.14: turned off by the owner (Control Center, Settings, the app) or
            // replaced by another VPN: iOS must not bring it back on demand. Control
            // Center left On Demand on, and the VPN came back a few seconds later.
            // A tunnel the system ends without stopping it (the memory limit) gets no
            // stop at all, so On Demand still restarts that one.
            // 3.5.4: stopped by the app, which has already set On Demand as it
            // should stay (off, or the rules for unknown Wi-Fi): nothing to change,
            // the stop ends now (loading and saving the configuration again took
            // about a second, and turned off the app's automatic start as well).
            let byApp = Date().timeIntervalSince1970 - AppGroup.defaults.double(forKey: SharedKey.stopRequestedByApp) < 20
            AppGroup.defaults.removeObject(forKey: SharedKey.stopRequestedByApp)
            guard (reason == .userInitiated || reason == .superceded), !byApp else {
                completionHandler()
                return
            }
            Self.disableOnDemand(completionHandler)
        }
    }

    /// Turns off this tunnel's On Demand in the system configuration, then calls back.
    private static func disableOnDemand(_ done: @escaping () -> Void) {
        let finish = OnceFlag()
        let complete = { if finish.claim() { done() } }
        // The stop is not held up for long whatever happens.
        DispatchQueue.global().asyncAfter(deadline: .now() + 3, execute: complete)
        NETunnelProviderManager.loadAllFromPreferences { managers, _ in
            let own = Bundle.main.bundleIdentifier
            guard let manager = managers?.first(where: { ($0.protocolConfiguration as? NETunnelProviderProtocol)?.providerBundleIdentifier == own }),
                  manager.isOnDemandEnabled else {
                complete()
                return
            }
            manager.isOnDemandEnabled = false
            manager.saveToPreferences { _ in complete() }
        }
    }

    override func handleAppMessage(_ messageData: Data, completionHandler: ((Data?) -> Void)?) {
        queue.async {
            guard String(data: messageData, encoding: .utf8) == TunnelIPC.reloadMessage else {
                completionHandler?(Data("unknown".utf8))
                return
            }
            if let message = self.reloadNoted() {
                completionHandler?(Data(message.utf8))
            } else {
                completionHandler?(Data(TunnelIPC.reloadDone.utf8))
            }
        }
    }

    /// The app asks over the core's command socket (3.3 beta 4; the system's
    /// message never arrived on the device). Runs on the queue like everything else;
    /// the app's call waits for it.
    func reloadForApp() throws {
        var failure: String?
        if DispatchQueue.getSpecific(key: Self.queueKey) != nil {
            failure = reloadNoted()
        } else {
            queue.sync { failure = self.reloadNoted() }
        }
        if let failure { throw TunnelError(failure).bridged }
    }

    /// Reloads and notes it in the extension's log; nil when the new configuration runs.
    private func reloadNoted() -> String? {
        do {
            // 4.0.3 (the owner's log: seven reloads in 18 s at night, 44 MiB, and the extension
            // was gone): a configuration the same as the running one is not loaded again —
            // each reload builds a new core while the old one's memory is still held.
            guard try reload(force: false) else {
                event("перезагрузка не нужна: конфигурация не изменилась")
                return nil
            }
            event("перезагрузка конфигурации")
            sampleMemory()
            return nil
        } catch {
            let message = Redactor.redact(error.localizedDescription)
            AppGroup.defaults.set(message, forKey: SharedKey.lastTunnelError)
            event("перезагрузка не удалась: \(message)")
            return message
        }
    }

    override func sleep(completionHandler: @escaping () -> Void) {
        queue.async { self.sleeps += 1 }
        commandServer?.pause()
        completionHandler()
    }

    override func wake() {
        commandServer?.wake()
        queue.async { if !self.stopping { self.networks?.woke() } }
    }

    /// 5.0 (as sing-box's own client does): iOS says «sleep» far more often than «wake», and the core went on as if the iPhone
    /// slept: the provider's groups hardly tested their servers. The display coming on tells it otherwise.
    private func watchDisplay() {
        guard displayToken == NOTIFY_TOKEN_INVALID else { return }
        notify_register_dispatch("com.apple.iokit.hid.displayStatus", &displayToken, queue) { [weak self] token in
            var state: UInt64 = 0
            guard notify_get_state(token, &state) == UInt32(NOTIFY_STATUS_OK), state == 1, let self, !self.stopping else { return }
            self.commandServer?.wakeNow()
        }
    }

    private func stopWatchingDisplay() {
        guard displayToken != NOTIFY_TOKEN_INVALID else { return }
        notify_cancel(displayToken)
        displayToken = NOTIFY_TOKEN_INVALID
    }

    // MARK: Core

    private func start(options: [String: NSObject]?) throws {
        guard let container = AppGroup.containerURL else {
            throw TunnelError("Нет доступа к общей группе приложения (\(AppGroup.identifier)). Проверьте подпись приложения и расширения.")
        }
        let paths = SharedPaths(container: container)
        try paths.prepare()
        self.paths = paths
        let given = (options?[TunnelIPC.configOption] as? String).flatMap { $0.isEmpty ? nil : $0 }
        let networks = TunnelNetworks(paths: paths, queue: queue, load: { [unowned self] in try self.loadForNetwork() },
                                      say: { [unowned self] in self.event($0) }, fail: { [unowned self] in self.networkFailed($0) })
        self.networks = networks
        networks.begin(byApp: given != nil)
        let stored = stored(paths)
        var configuration = try configuration(given.map { stored.with(text: $0, from: paths) } ?? stored.read())
        try setUpCore(paths)
        #if TUNNEL_XRAY
        PtbridgeSetAutoListener(autoListener)
        #endif
        try startCommandServer()
        do {
            try run(configuration, paths: paths)
        } catch {
            // Started by iOS on a network whose own server does not work: as usual there, or the VPN would stay off.
            guard given == nil, networks.giveUp() else { throw error }
            event("конфигурация этой сети не загрузилась: \(error.localizedDescription)")
            configuration = try self.configuration(self.stored(paths).read())
            try run(configuration, paths: paths)
        }
        loaded(configuration)
    }

    /// Starts both cores. 5.0 beta 5 (the owner: a rule's server that does not work closes that rule's sites, nothing else):
    /// when they do not start and rules go through servers of their own, they are started without those — each alone, then
    /// all; the app is told which (`SharedKey.refusedServers`). None of it helped: the first error stands.
    /// 5.0 beta 8: nor does the VPN stay off for one that only stands by in «Автовыбор» (`AutoStandbys.start`).
    private func run(_ configuration: Configuration, paths: SharedPaths) throws {
        AppGroup.defaults.removeObject(forKey: SharedKey.refusedServers)
        held = AutoStandbys.servers(in: configuration.config).first
        do {
            let left = try AutoStandbys.start(configuration.config, xray: configuration.xray) { config, xray in
                guard !stopping else { throw TunnelError("Туннель не запущен.") }
                try startCores((config, xray), paths: paths)
            }
            if !left.isEmpty { event("запасные серверы автовыбора не приняты ядром: \(left.count)") }
        } catch {
            let configuration = AutoStandbys.without(nil, config: configuration.config, xray: configuration.xray)
            for closed in RuleServers.retries(for: configuration.config) {
                guard !stopping, (try? startCores(RuleServers.closing(closed, config: configuration.config, xray: configuration.xray), paths: paths)) != nil else { continue }
                AppGroup.defaults.set(closed.joined(separator: "\n"), forKey: SharedKey.refusedServers)
                let reason = "серверы правил не запустились (\(closed.count)), их сайты закрыты: \(Redactor.redact(error.localizedDescription))"
                event(reason)
                log(reason, level: .warn)
                return
            }
            throw error
        }
    }

    private func startCores(_ configuration: (config: JSONValue, xray: JSONValue?), paths: SharedPaths) throws {
        // 3.3 beta 4: Xray-core keeps running when its part did not change (a change
        // between servers sing-box runs itself). Each restart left memory behind, and
        // five quick changes ended in a crash of the core.
        let sameXray = xray != nil && configuration.xray != nil && configuration.xray?.serialized() == xrayRuntime?.serialized()
        xrayRuntime = configuration.xray
        if !sameXray { try startXray(paths) }
        try startService(configuration.config)
    }

    // MARK: What to run

    /// Where a configuration is stored: the tunnel's own, or the one of the network the iPhone is on (`NetworkWays`).
    private struct Stored {
        let config: URL
        let xray: URL
        let ground: TunnelNetworks.Ground?

        struct Read {
            let text: String
            let xray: Data?
            let ground: TunnelNetworks.Ground?
        }

        func read() throws -> Read {
            guard let data = try? Data(contentsOf: config), let text = String(data: data, encoding: .utf8), !text.isEmpty else {
                throw TunnelError("Нет сохранённой конфигурации. Откройте Personal Tunnel и выберите сервер.")
            }
            return Read(text: text, xray: try? Data(contentsOf: xray), ground: ground)
        }

        /// The app has given the text itself; Xray's part it has stored as the tunnel's own.
        func with(text: String, from paths: SharedPaths) -> Read {
            Read(text: text, xray: try? Data(contentsOf: paths.activeXrayConfig), ground: ground)
        }
    }

    private struct Configuration {
        let config: JSONValue
        let xray: JSONValue?
        let ground: TunnelNetworks.Ground?
        /// Of what it was read from (`loadedKey`).
        let key: Int
    }

    private func stored(_ paths: SharedPaths) -> Stored {
        let run = networks?.run
        return Stored(config: run.map { paths.networkConfig($0.name) } ?? paths.activeConfig, xray: run.map { paths.networkXray($0.name) } ?? paths.activeXrayConfig,
                      ground: networks?.ground(of: run))
    }

    /// sing-box's configuration and the Xray one beside it (when the subscription
    /// has servers only Xray-core runs). 3.3 beta 2: sing-box hands those servers'
    /// connections to Xray in this process (`xray-local`): no port, nothing secret.
    private func configuration(_ read: Stored.Read) throws -> Configuration {
        var config = withMoves(try JSONValue.parse(read.text))
        if let interface = read.ground?.interface { config = ConfigBuilder.direct(in: config, only: interface) }
        let xray = read.xray.flatMap { $0.isEmpty ? nil : try? JSONValue.parse(String(decoding: $0, as: UTF8.self)) }
        return Configuration(config: config, xray: xray, ground: read.ground, key: key(of: read))
    }

    /// What the running core was loaded from: the configuration, Xray's part, the
    /// diagnostic log's state and the kill switch (4.0.3).
    private var loadedKey: Int?
    /// 5.0: a reload has closed the core and none runs.
    private var coreDown = false
    /// 5.0: the display's state (`watchDisplay`).
    private var displayToken: Int32 = NOTIFY_TOKEN_INVALID

    private func key(of read: Stored.Read) -> Int {
        var hasher = Hasher()
        hasher.combine(read.text)
        hasher.combine(read.xray ?? Data())
        hasher.combine(read.ground?.interface)
        hasher.combine(AppGroup.defaults.double(forKey: SharedKey.diagnosticLogUntil) > Date().timeIntervalSince1970)
        hasher.combine(platform.includeAllNetworks())
        return hasher.finalize()
    }

    private func loaded(_ configuration: Configuration) {
        loadedKey = configuration.key
        coreDown = false
        AppGroup.defaults.removeObject(forKey: SharedKey.coreDown)
        networks?.loaded = configuration.ground
    }

    /// 5.0 beta 8: the iPhone is on another network, and the owner's plan has something else for it. False: it runs already.
    private func loadForNetwork() throws -> Bool {
        guard !stopping, try reload(force: false) else { return false }
        sampleMemory()
        return true
    }

    /// Neither what the network asks for nor what is usual has loaded: no core runs, and nobody but iOS can start one (On
    /// Demand does).
    private func networkFailed(_ error: Error) {
        guard !stopping else { return }
        let message = Redactor.redact(error.localizedDescription)
        AppGroup.defaults.set(message, forKey: SharedKey.lastTunnelError)
        event("перезагрузка не удалась: \(message)")
        tell(.networkFailed)
        cancelTunnelWithError(TunnelError(message).bridged)
    }

    /// 5.0 beta 8: the configuration begins with the server the tunnel had gone over to by itself since it was stored
    /// (`AutoMoves`): the one it was stored with was silent. Moves of another configuration are over.
    private func withMoves(_ config: JSONValue) -> JSONValue {
        // A network's own server has none to go over to; the moves wait for the usual one.
        guard !AutoStandbys.servers(in: config).isEmpty, let moves = AutoMoves.decode(AppGroup.defaults.data(forKey: SharedKey.autoMoves)) else { return config }
        guard let moved = moves.applied(to: config) else {
            AppGroup.defaults.removeObject(forKey: SharedKey.autoMoves)
            return config
        }
        return moved
    }

    /// The core has gone over to another server by itself. The next start begins with it, and the app takes it for its
    /// choice, now or once it is opened.
    fileprivate func wentOver(silent: Bool) {
        #if TUNNEL_XRAY
        queue.async {
            let now = PtbridgeAutoHeld()
            guard !self.stopping, let held = self.held, !now.isEmpty, now != held else { return }
            self.held = now
            var moves = AutoMoves.decode(AppGroup.defaults.data(forKey: SharedKey.autoMoves)) ?? AutoMoves([])
            moves.add(.init(from: held, to: now, silent: silent))
            AppGroup.defaults.set(moves.encoded(), forKey: SharedKey.autoMoves)
            // What was loaded is not what runs: the app may ask for the same configuration to go back to the first server.
            self.loadedKey = nil
            let name = RuleServers.key(ofTag: now)?.server ?? now
            self.event(silent ? "автовыбор: сервер не отвечает, VPN перешёл на «\(name)»" : "автовыбор: VPN перешёл на более быстрый «\(name)»")
            let center = CFNotificationCenterGetDarwinNotifyCenter()
            CFNotificationCenterPostNotification(center, CFNotificationName(TunnelNotice.autoMoved as CFString), nil, nil, true)
        }
        #endif
    }

    private func setUpCore(_ paths: SharedPaths) throws {
        guard !PacketTunnelProvider.coreIsSetUp else { return }
        let options = LibboxSetupOptions()
        options.basePath = paths.base.path
        options.workingPath = paths.working.path
        options.tempPath = paths.temp.path
        options.crashReportSource = "packet-tunnel"
        options.logMaxLines = 1000
        // The extension has about 50 MiB: let the core watch its own memory, and
        // collect garbage earlier than its default (40 MiB, 4/5 of the limit given):
        // with Xray-core linked in the footprint reached 38 MiB under load.
        options.oomKillerEnabled = true
        // 4.0.2 (the owner's log: 12 % of the battery in a day, 7200 s of processor an hour,
        // 876 000 collections an hour): this number only sets Go's soft limit, at 4/5 of it
        // (the core's own watch takes the extension's 50 MiB on iOS). At 42 the soft limit was
        // 33.6 MiB, and Go's memory outside the heap alone (stacks, buffers) went past it —
        // the heap at 19 MiB, the runtime at 34.6: Go then collects after every allocation,
        // without end, and a restart of the core did not bring it back under. 50 gives a soft
        // limit of 40 MiB; the heap is still kept small by the 50 % growth below, and near the
        // extension's real limit the core's watch resets its connections as before.
        options.oomMemoryLimit = 50 * 1024 * 1024
        var error: NSError?
        LibboxSetup(options, &error)
        if let error { throw TunnelError("Ядро не инициализировалось: \(error.localizedDescription)") }
        #if TUNNEL_XRAY
        // 3.0.6: with a limit of its own the core leaves Go's heap growth at 100%;
        // a night of backups through the tunnel could double the heap before a
        // collection. 4.0.5: 75 %, not the 50 the core itself uses in an extension: with
        // the rule sets out of the heap (core/patches/0012) what is left is so small that
        // at 50 % Go collected twice as often; at 75 as often as before, and the
        // runtime's peak is still 9 MiB lower (measured on a stand, not on the phone).
        _ = PtbridgeSetGCPercent(75)
        #endif
        PacketTunnelProvider.coreIsSetUp = true
    }

    private func startCommandServer() throws {
        guard commandServer == nil else { return }
        var error: NSError?
        let server = LibboxNewCommandServer(platform, platform, &error)
        if let error { throw TunnelError("Командный сервер не создан: \(error.localizedDescription)") }
        guard let server else { throw TunnelError("Командный сервер не создан.") }
        try server.start()
        commandServer = server
    }

    private func startService(_ document: JSONValue) throws {
        guard let commandServer else { throw TunnelError("Командный сервер не запущен.") }
        carryTraffic()
        let rules = Bundle.main.resourceURL?.appendingPathComponent("Rules", isDirectory: true).path ?? ""
        // 3.1.7: the kill switch («include all networks») takes gVisor; sing-tun
        // refuses the `mixed` stack with it and the tunnel stopped at once.
        let until = AppGroup.defaults.double(forKey: SharedKey.diagnosticLogUntil)
        let leveled = ConfigBuilder.expireDiagnosticLog(in: document, until: until > 0 ? Date(timeIntervalSince1970: until) : nil)
        logLevel = leveled.at("log", "level")?.stringValue
        let includeAll = platform.includeAllNetworks()
        // 3.2.7: the app's loopback way out for its tests only while iOS holds the
        // kill switch on (without it the app's core leaves by the physical interface).
        let stacked = ConfigBuilder.probeExit(in: ConfigBuilder.stackForIncludeAllNetworks(in: leveled, includeAllNetworks: includeAll), keep: includeAll)
        do {
            try commandServer.startOrReloadService(ConfigBuilder.relocateRuleSets(in: stacked, directory: rules).serialized(), options: LibboxOverrideOptions())
            noteTunnelSettings(stacked)
        } catch where ConfigBuilder.hasProbeExit(stacked) {
            // Its port taken by something else: the tunnel matters more than the
            // app's tests (they then go through the connected server, as before).
            let plain = ConfigBuilder.probeExit(in: stacked, keep: false)
            try commandServer.startOrReloadService(ConfigBuilder.relocateRuleSets(in: plain, directory: rules).serialized(), options: LibboxOverrideOptions())
            event("выход для проверок не открылся (\(Redactor.redact(error.localizedDescription))): туннель без него")
            noteTunnelSettings(plain)
        }
    }

    /// 3.2.3: what the tunnel really started with — the stack and MTU the core
    /// got, and the system's «include all networks» (kill switch) and push
    /// exclusion as iOS holds them for this start, not as the app's setting says.
    private func noteTunnelSettings(_ config: JSONValue) {
        guard let tun = ConfigBuilder.tunSummary(of: config) else { return }
        let proto = protocolConfiguration as? NETunnelProviderProtocol
        var pushExcluded = "?"
        if #available(iOS 16.4, *) { pushExcluded = (proto?.excludeAPNs ?? false) ? "on" : "off" }
        let killSwitch = (proto?.includeAllNetworks ?? false) ? "on" : "off"
        event("туннель: стек \(tun.stack), MTU \(tun.mtu), kill switch \(killSwitch), исключение push Apple \(pushExcluded)")
        if ConfigBuilder.hasProbeExit(config) { event("выход для проверок приложения открыт") }
    }

    /// (Re)starts Xray-core when the subscription has servers only it can run.
    private func startXray(_ paths: SharedPaths) throws {
        stopXray()
        guard let runtime = xrayRuntime else {
            stopWatchingPath()
            // 3.5: no Xray in this session: its log of an earlier one goes, or the
            // copied service log carried it as if it were now.
            try? FileManager.default.removeItem(at: paths.xrayLog)
            return
        }
        #if TUNNEL_XRAY
        let interface = watchPath(paths)
        try? Data().write(to: paths.xrayLog)
        let config = XrayBacked.prepare(runtime, interface: interface, logPath: paths.xrayLog.path)
        var error: NSError?
        let instance = PtbridgeStartXray(XrayBacked.tunnelInstance, config.serialized(), &error)
        if let error { throw TunnelError("Xray-core не запустился: \(error.localizedDescription)") }
        xray = instance
        event("Xray-core запущен, интерфейс \(interface ?? "—")")
        #else
        event("в подписке есть серверы Xray, но расширение собрано без Xray-core")
        #endif
    }

    private func stopXray() {
        #if TUNNEL_XRAY
        xray?.close()
        xray = nil
        #endif
    }

    /// The current physical interface (Wi-Fi, cellular), and a restart of Xray on
    /// the queue when it changes. Interfaces of type `other` (tunnels) never count.
    private func watchPath(_ paths: SharedPaths) -> String? {
        if xrayPath == nil {
            let monitor = NWPathMonitor()
            let first = DispatchSemaphore(value: 0)
            let once = OnceFlag()
            monitor.pathUpdateHandler = { [weak self] path in
                let name = PacketTunnelProvider.physical(path)
                if once.claim() {
                    self?.xrayInterface = name
                    first.signal()
                    return
                }
                self?.queue.async {
                    // 5.0: nor is one that did not start left at that.
                    guard let self, !self.stopping, self.xrayRuntime != nil, name != self.xrayInterface || self.xray == nil, let name else { return }
                    self.xrayInterface = name
                    self.event("сеть сменилась (\(name)): перезапуск Xray-core")
                    self.restartXray(paths)
                }
            }
            monitor.start(queue: DispatchQueue(label: "personaltunnel.xray-path", qos: .utility))
            xrayPath = monitor
            _ = first.wait(timeout: .now() + 2)
        }
        return xrayInterface ?? xrayPath.map { PacketTunnelProvider.physical($0.currentPath) } ?? nil
    }

    /// 5.0: one that did not start is tried again twice, and at the next change of the network (`watchPath`).
    private func restartXray(_ paths: SharedPaths, left: Int = 2) {
        do {
            try startXray(paths)
        } catch {
            event(error.localizedDescription)
            guard left > 0 else { return }
            queue.asyncAfter(deadline: .now() + 5) { [weak self] in
                guard let self, !self.stopping, self.xrayRuntime != nil, self.xray == nil else { return }
                self.restartXray(paths, left: left - 1)
            }
        }
    }

    private func stopWatchingPath() {
        xrayPath?.cancel()
        xrayPath = nil
        xrayInterface = nil
    }

    private static func physical(_ path: Network.NWPath) -> String? {
        guard path.status != .unsatisfied else { return nil }
        return path.availableInterfaces.first { $0.type != .other && $0.type != .loopback }?.name
    }

    /// Reads the stored configuration again; called by the app and by the core.
    /// Without `force`, nothing is done (false) when it is what already runs.
    @discardableResult
    func reload(force: Bool = true) throws -> Bool {
        guard let paths else { throw TunnelError("Туннель не запущен.") }
        let read = try stored(paths).read()
        if !force, key(of: read) == loadedKey {
            networks?.loaded = read.ground
            return false
        }
        reasserting = true
        defer { reasserting = false }
        let configuration = try configuration(read)
        do {
            try run(configuration, paths: paths)
        } catch {
            // 5.0: no core runs now. The same configuration asked for again must not pass for the running one.
            loadedKey = nil
            coreDown = true
            throw error
        }
        loaded(configuration)
        // What the previous instance held goes back to the system now, not at the
        // next collection: every reload added about 2 MiB on the device.
        #if TUNNEL_XRAY
        PtbridgeFreeMemory()
        #endif
        return true
    }

    /// 5.0: a reload nobody asked for (`endDiagnosticLogIfDue`, `idleBurn`). When it leaves no core, one more try a moment
    /// later, and then the owner is told; the VPN stays on, or everything would go past it. False: it failed.
    private func reloadByItself(_ failed: (String) -> String) -> Bool {
        do {
            try reload()
            return true
        } catch {
            log(failed(error.localizedDescription), level: .warn)
            guard coreDown else { return false }
            event("перезагрузка не удалась: \(error.localizedDescription)")
            queue.asyncAfter(deadline: .now() + 3) { [weak self] in
                guard let self, !self.stopping, self.coreDown else { return }
                do {
                    try self.reload()
                    self.event("перезагрузка конфигурации")
                } catch {
                    self.event("перезагрузка не удалась: \(error.localizedDescription)")
                    AppGroup.defaults.set(true, forKey: SharedKey.coreDown)
                    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), CFNotificationName(TunnelNotice.coreDown as CFString), nil, nil, true)
                    self.tell(.coreDown)
                }
            }
            return false
        }
    }

    /// 5.0: by a notification, as the app may be closed.
    private func tell(_ alert: TunnelAlert) {
        let russian = AppGroup.defaults.object(forKey: SharedKey.russian) as? Bool ?? true
        let content = UNMutableNotificationContent()
        content.title = alert.title(russian: russian)
        content.body = alert.body(russian: russian)
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: alert.rawValue, content: content, trigger: nil))
    }

    /// Called by the core when it stops itself.
    func closeService() {
        do {
            try commandServer?.closeService()
        } catch {
            log("закрытие службы: \(error.localizedDescription)", level: .error)
        }
        platform.reset()
    }

    private func shutDown() {
        networks?.stop()
        stopWatchingDisplay()
        memoryTimer?.cancel()
        memoryTimer = nil
        earlyTrafficTimer?.cancel()
        earlyTrafficTimer = nil
        closeService()
        stopXray()
        xrayRuntime = nil
        stopWatchingPath()
        commandServer?.close()
        commandServer = nil
    }

    /// A line in the extension's own log, which outlives it (see `TunnelEvents`).
    private func event(_ message: String) {
        guard let paths = paths ?? AppGroup.containerURL.map(SharedPaths.init) else { return }
        TunnelEvents.append(Redactor.redact(message), to: TunnelEvents.file(paths))
    }

    // MARK: Memory

    private func startMemoryLog() {
        memoryTimer?.cancel()
        traffic = TrafficTimeline()
        AppGroup.defaults.removeObject(forKey: SharedKey.trafficTimeline)
        memoryPeak = 0
        memoryLogged = nil
        memoryStored = nil
        memoryStartedAt = Date()
        usageMark = nil
        noteUsage()
        sampleMemory()
        let timer = DispatchSource.makeTimerSource(queue: queue)
        // 3.1.6: once a minute with a generous leeway, so the system can fold the
        // wake-up into others (battery); it was every 15 s. 3.2.9: every 2
        // minutes, a minute of leeway.
        timer.schedule(deadline: .now() + 120, repeating: 120, leeway: .seconds(60))
        timer.setEventHandler { [weak self] in
            self?.sampleMemory()
            self?.noteUsage()
            self?.endDiagnosticLogIfDue()
        }
        timer.resume()
        memoryTimer = timer
        startEarlyTraffic()
    }

    /// 3.6.23 (the owner: «Трафик по времени» with columns of a minute or two early
    /// in a session): for the session's first half hour the traffic is noted and
    /// stored every minute, not with the memory sample (every two minutes, stored
    /// up to ten minutes late). Then this timer ends; the memory timer goes on.
    private func startEarlyTraffic() {
        earlyTrafficTimer?.cancel()
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 60, repeating: 60, leeway: .seconds(10))
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            guard let began = self.memoryStartedAt, Date().timeIntervalSince(began) < 1800 else {
                self.earlyTrafficTimer?.cancel()
                self.earlyTrafficTimer = nil
                return
            }
            self.noteTraffic()
            AppGroup.defaults.set(self.traffic.encoded, forKey: SharedKey.trafficTimeline)
        }
        timer.resume()
        earlyTrafficTimer = timer
    }

    /// 3.3 (PT-16): the diagnostic half hour is over: back to «warn», even when the
    /// app is not running to say so.
    private func endDiagnosticLogIfDue() {
        guard logLevel == "info" else { return }
        let until = AppGroup.defaults.double(forKey: SharedKey.diagnosticLogUntil)
        guard until <= Date().timeIntervalSince1970 else { return }
        if reloadByItself({ "подробный отчёт: \($0)" }) { event("подробный отчёт выключен: прошло 30 минут") }
    }

    /// 3.12.1 (battery): once an hour, on the memory timer (no wake-up of its own),
    /// the extension's processor time and traffic since the last line, in its log.
    /// 5.0 beta 6: with the network, the wake-ups and the phone's sleep (`BatteryUse`), and
    /// at the stop as well (`last`): up to an hour of every session was not in the log.
    private func noteUsage(last: Bool = false) {
        let use = ProcessUse.now(), slept = ProcessUse.phoneSlept()
        let (down, up) = sessionTotals
        let now = Date()
        guard let mark = usageMark else {
            usageMark = (now, use, slept, down, up)
            networkUse = NetworkUse(kind: networkKind, now: now, down: down, up: up)
            sleeps = 0
            return
        }
        if !last {
            #if TUNNEL_XRAY
            let collecting = PtbridgeGCSeconds()
            #else
            let collecting = 0.0
            #endif
            recentUsage.append((now, use.cpu, collecting, down + up))
            recentUsage.removeAll { now.timeIntervalSince($0.date) > 11 * 60 }
            idleBurn(now: now)
        }
        let minutes = now.timeIntervalSince(mark.date) / 60
        guard minutes >= (last ? 1 : 59) else { return }
        let spent = use.since(mark.use)
        event(UsageSpan(minutes: minutes, cpuSeconds: spent.cpu, down: down - mark.down, up: up - mark.up).line)
        #if TUNNEL_XRAY
        event("[go] " + PtbridgeRuntimeStats())
        #endif
        if let line = networkUse?.take(now: now, down: down, up: up) { event(line) }
        event(PowerSpan(minutes: minutes, slept: slept - mark.slept, sleeps: sleeps, use: spent).line)
        sleeps = 0
        usageMark = (now, use, slept, down, up)
    }

    /// The session's traffic so far: what the earlier core instances counted and what the running one has.
    private var sessionTotals: (down: Int64, up: Int64) {
        let total = commandServer?.trafficTotal()
        return (carry.down + (total?.downlink ?? 0), carry.up + (total?.uplink ?? 0))
    }

    /// 5.0 beta 6: the network the phone is on now, told by the core's path monitor on its own queue.
    func notePath(_ path: Network.NWPath) {
        let now = TunnelNetworks.Path(path)
        queue.async {
            guard !self.stopping else { return }
            self.networks?.changed(now)
            guard now.kind != self.networkKind else { return }
            self.networkKind = now.kind
            let totals = self.sessionTotals
            self.networkUse?.change(to: now.kind, now: Date(), down: totals.down, up: totals.up)
        }
    }

    /// 3.13.1 (the owner's log: about 1100 s of processor an hour all night with almost
    /// no traffic, the memory at its ceiling — Go collecting without a pause), 4.0.2 (the
    /// same with traffic going through): when the last ten minutes went on nothing, the
    /// core is started again in place, at most once in half an hour (an hour when nothing
    /// was going through anyway); the log says so. 4.0.5: what counts as nothing is
    /// `CoreLoad`, and a big transfer is not it (a restart cut the owner's iCloud backup).
    private func idleBurn(now: Date) {
        guard let first = recentUsage.first, let last = recentUsage.last else { return }
        let load = CoreLoad(span: last.date.timeIntervalSince(first.date), cpu: last.cpu - first.cpu,
                            collecting: last.collecting - first.collecting, bytes: last.bytes - first.bytes)
        guard let fault = load.fault else { return }
        if let restarted = burnRestartedAt, now.timeIntervalSince(restarted) < (fault == .idle ? 3600 : 1800) { return }
        burnRestartedAt = now
        #if TUNNEL_XRAY
        let details = PtbridgeRuntimeStats()
        #else
        let details = "—"
        #endif
        let line = load.line(fault, details: details)
        event(line)
        log(line, level: .warn)
        _ = reloadByItself { "перезапуск ядра: \($0)" }
        // 4.0.2: the old core's memory handed back at once, so the runtime is under its
        // soft limit again (in the owner's log the restart left it above, still collecting).
        #if TUNNEL_XRAY
        PtbridgeFreeMemory()
        memoryFreedAt = now
        #endif
        recentUsage.removeAll()
    }

    /// `phys_footprint` is what the system holds against the extension's limit.
    private func sampleMemory() {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let status = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        guard status == KERN_SUCCESS else { return }
        let mib = 1024.0 * 1024.0
        let used = Double(info.phys_footprint) / mib
        memoryPeak = max(memoryPeak, used, Double(info.ledger_phys_footprint_peak) / mib)
        let available = Double(os_proc_available_memory()) / mib
        let sample = MemorySample(used: used, peak: memoryPeak, available: available)
        noteTraffic()
        // Kept for the app: if the system ends the extension, the last one says
        // how close to the limit it was. 3.2.9: written only when it changed (by
        // 1 MiB, or 10 minutes on), not at every sample — a write to the shared
        // settings file every minute, all day.
        if memoryStored.map({ sample.differs(from: $0) }) ?? true {
            AppGroup.defaults.set(sample.encoded(), forKey: SharedKey.tunnelMemory)
            AppGroup.defaults.set(traffic.encoded, forKey: SharedKey.trafficTimeline)
            memoryStored = sample
        }
        // 3.1.6: memory is handed back to the system before the limit is near
        // (iOS warns of pressure at about 40 MiB used), and every quarter of an
        // hour in a long session, so a night left on does not keep it.
        // 3.2.9: only when really near the limit (under 8 MiB left). At 13 MiB the
        // extension, sitting at 38–41 MiB with MTU 4064, forced a full collection
        // and handed its memory back every 2 minutes all day, only to take it
        // again (battery).
        if available > 0, available < 8 {
            relieveMemory(sample, every: 120)
        } else if let last = memoryFreedAt ?? memoryStartedAt, Date().timeIntervalSince(last) > 900 {
            relieveMemory(sample, every: 900, quiet: true)
        }
        guard memoryLogged.map({ sample.differs(from: $0) }) ?? true else { return }
        memoryLogged = sample
        // 3.5: only in the extension's own log, no longer in the service log as
        // well: a line for every megabyte crowded it out (analytics shows the memory;
        // near the limit `relieveMemory` still writes a warning there).
        event(sample.line)
    }

    /// The core's running totals, read in this process (core/patches/0008).
    /// 3.6.8 (the owner): the session's totals for analytics while the VPN is off —
    /// one write, before the core closes (its counters go with it).
    private func saveSessionSummary() {
        guard let began = memoryStartedAt else { return }
        noteTraffic()
        let last = traffic.samples.last
        let summary = SessionSummary(started: Int64(began.timeIntervalSince1970), ended: Int64(Date().timeIntervalSince1970),
                                     up: last?.up ?? 0, down: last?.down ?? 0)
        AppGroup.defaults.set(summary.encoded, forKey: SharedKey.lastSession)
    }

    private func noteTraffic() {
        guard let total = commandServer?.trafficTotal() else { return }
        traffic.append(.init(time: Int64(Date().timeIntervalSince1970), up: carry.up + total.uplink, down: carry.down + total.downlink))
    }

    /// 3.6.21 (the owner: analytics «started again» after 19 hours): before a new
    /// core instance replaces the running one, its counters are kept — the new
    /// one counts from zero. Stored for the app before the reload, so it is there
    /// when the new instance's first status comes.
    private func carryTraffic() {
        guard let total = commandServer?.trafficTotal(), total.uplink > 0 || total.downlink > 0 else { return }
        noteTraffic()
        carry = carry.adding(up: total.uplink, down: total.downlink)
        AppGroup.defaults.set(carry.encoded, forKey: SharedKey.trafficCarry)
    }

    /// Close to the limit: the core returns what it can to the system at once,
    /// at most once a minute, and the log says so.
    private func relieveMemory(_ sample: MemorySample, every interval: TimeInterval, quiet: Bool = false) {
        if let last = memoryFreedAt, Date().timeIntervalSince(last) < interval { return }
        memoryFreedAt = Date()
        #if TUNNEL_XRAY
        PtbridgeFreeMemory()
        #endif
        guard !quiet else { return }
        log(sample.line, level: .warn)
        event(sample.line)
    }

    /// The core's numbering (sing-box `log.Level`): 0 panic, 1 fatal, 2 error,
    /// 3 warn, 4 info, 5 debug, 6 trace. The extension's own notes are info; only
    /// a real failure is an error (these lines used level 2 and so read as ERROR).
    enum LogLevel: Int32 {
        case error = 2
        case warn = 3
        case info = 4
    }

    func log(_ message: String, level: LogLevel = .info) {
        commandServer?.writeMessage(level.rawValue, message: "(tunnel) " + Redactor.redact(message))
    }
}

#if TUNNEL_XRAY
/// Told by the core, on a thread of its own, that the tunnel has gone over to another server.
private final class AutoListener: NSObject, PtbridgeAutoListenerProtocol {
    private weak var provider: PacketTunnelProvider?

    init(_ provider: PacketTunnelProvider) { self.provider = provider }

    func moved(_ silent: Bool) { provider?.wentOver(silent: silent) }
}
#endif

struct TunnelError: LocalizedError {
    let message: String

    init(_ message: String) {
        self.message = message
    }

    var errorDescription: String? { message }

    /// 3.1.15: the error the system hands to the app. A Swift error crossed to the
    /// app without its text (PTBeta showed «PacketTunnel.TunnelError error 1»):
    /// the text has to be in the error's own `userInfo`.
    var bridged: NSError {
        NSError(domain: "PersonalTunnel", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }
}
