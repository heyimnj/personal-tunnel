import Foundation
import TunnelCore

/// PTLab: the app's `CoreClient` without the core. While the pretend tunnel is
/// up it makes a status a second — speeds that wander, growing totals, memory,
/// a few open connections and their routes — and a few log lines, so analytics,
/// the connections list and the service log have something alive to show. Same
/// surface as the app's (App/Sources/Core/CoreClient.swift).
final class CoreClient {
    let status = Observable<CoreStatus?>(nil)
    let connections = Observable(CoreConnections())
    /// 3.8 beta 3 / PTLab 2.35: the server automatic switching holds. With switching on,
    /// the pretend chosen server «stops answering» 25 s in and another takes over.
    let switchedTo = Observable<String?>(nil)
    let history = Observable(TrafficHistory())
    let samples = Observable(CoreSamples())
    let logsChanged = Signal()
    private(set) var logs: [LogLine] = []
    var logsPaused = false

    private var running = false
    private var inBackground = false
    private var wantsConnections = false
    private var logCounter = 0
    private var timer: Timer?

    private var totals: (up: Int64, down: Int64) = (0, 0)
    private var totalsBase: (up: Int64, down: Int64) = (0, 0)
    private var routes: [String: Int64] = [:]
    /// PTLab 2.33: the session's bytes per site, for «Куда уходит трафик».
    private var domains: [String: SiteTraffic] = [:]
    private var domainsBase: [String: Int64] = [:]
    /// Pretend shares of the traffic, by site.
    private static let domainShares: [(String, Double)] = [
        ("googlevideo.com", 0.42), ("cdninstagram.com", 0.16), ("telegram.org", 0.11), ("apple.com", 0.07),
        ("yandex.ru", 0.06), ("tiktokcdn.com", 0.05), ("github.com", 0.03), ("wikipedia.org", 0.02),
    ]
    private var routesBase: [String: Int64] = [:]
    private var down: Double = 40_000
    private var up: Double = 8_000
    private var open: [CoreConnection] = []
    /// 2.19: the session's traffic over time, noted as the extension does (more
    /// often: every 10 s), so «Трафик по времени» fills from the first minutes.
    private var timeline = TrafficTimeline()
    private var ticks = 0
    private var memoryPeak: Double = 0

    static func setUp(paths _: SharedPaths) {}

    var coreTotals: (up: Int64, down: Int64) { totals }

    var listsConnections = false {
        didSet { publishConnections() }
    }

    func start() {
        guard !running else { return }
        running = true
        totals = (0, 0)
        totalsBase = (0, 0)
        routes = [:]
        routesBase = [:]
        domains = [:]
        domainsBase = [:]
        // 3.6.21: a long pretend session (`LabSettings.longSession`) goes on from
        // what its timeline counted.
        timeline = LabSettings.longSession ? (AppGroup.defaults.data(forKey: SharedKey.trafficTimeline).flatMap(TrafficTimeline.init(encoded:)) ?? TrafficTimeline()) : TrafficTimeline()
        if !LabSettings.longSession { AppGroup.defaults.removeObject(forKey: SharedKey.trafficTimeline) }
        ticks = 0
        if LabSettings.longSession, let last = timeline.samples.last {
            totals = (last.up, last.down)
            let all = last.up + last.down
            routes[App.shared.library.activeNode?.id ?? "proxy"] = all * 9 / 10
            routes[CoreConnections.direct] = all / 14
            routes[CoreConnections.dns] = all / 40
        }
        open = []
        switchedTo.value = Prefs.autoSwitch ? App.shared.library.activeNode?.id : nil
        appendCore(4, "inbound/tun[tun-in]: started at utun4")
        appendCore(4, "outbound/selector[select]: selected the server")
        appendCore(4, "router: updated default interface en0")
        resume()
    }

    func stop() {
        running = false
        timer?.invalidate()
        timer = nil
        status.value = nil
        connections.value = CoreConnections()
        switchedTo.value = nil
    }

    func setInBackground(_ value: Bool) {
        guard inBackground != value else { return }
        inBackground = value
        if value { timer?.invalidate(); timer = nil } else if running { resume() }
    }

    func setConnectionsStreamed(_ enabled: Bool) {
        wantsConnections = enabled
    }

    func resetStatistics() {
        totalsBase = totals
        routesBase = routes
        domainsBase = domains.mapValues(\.bytes)
        if var current = status.value {
            current.uplinkTotal = 0
            current.downlinkTotal = 0
            status.set(current)
        }
        history.value = TrafficHistory()
        samples.value = CoreSamples()
        publishConnections()
    }

    func note(_ text: String, level: Int32 = 4) {
        append(level, "[app] " + text)
    }

    func clearLogs() {
        logs = []
        logsChanged.fire()
    }

    // MARK: Pretend core

    private func resume() {
        guard timer == nil, !inBackground else { return }
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        tick()
    }

    private func tick() {
        guard running else { return }
        // Speeds wander, now and then a burst (a page, a video chunk).
        down = max(0, down * Double.random(in: 0.6 ... 1.4) + (Int.random(in: 0 ..< 9) == 0 ? Double.random(in: 200_000 ... 1_400_000) : 0))
        down = min(down, 3_000_000)
        if down < 2_000 { down = Double.random(in: 2_000 ... 30_000) }
        up = max(500, down * Double.random(in: 0.08 ... 0.3))
        let d = Int64(down), u = Int64(up)
        totals.down += d
        totals.up += u
        let server = App.shared.library.activeNode?.id ?? "proxy"
        routes[server, default: 0] += (d + u) * 9 / 10
        routes[CoreConnections.direct, default: 0] += (d + u) / 14
        routes[CoreConnections.dns, default: 0] += (d + u) / 40
        for (site, share) in Self.domainShares {
            // Russian sites go past the VPN, as the built-in bypass sends them.
            let route = site.hasSuffix(".ru") ? CoreConnections.direct : server
            domains[site, default: SiteTraffic(bytes: 0, route: route)].bytes += Int64(Double(d + u) * share * Double.random(in: 0.5 ... 1.5))
            domains[site]?.route = route
        }
        var value = CoreStatus(uplink: u, downlink: d, uplinkTotal: totals.up - totalsBase.up, downlinkTotal: totals.down - totalsBase.down,
                               memory: Int64.random(in: 27_000_000 ... 34_000_000), goroutines: Int32.random(in: 44 ... 58))
        value.uplink = max(0, value.uplink)
        status.set(value)
        var next = history.value
        next.append(down: d, up: u)
        history.value = next
        ticks += 1
        if ticks % 10 == 0 {
            // 2.27: the extension's memory, as the extension notes it (the diagnostics read it).
            let used = Double(value.memory) / 1_048_576 * 0.8
            memoryPeak = max(memoryPeak, used)
            AppGroup.defaults.set(MemorySample(used: used, peak: memoryPeak, available: max(0, 50 - used)).encoded(), forKey: SharedKey.tunnelMemory)
            timeline.append(.init(time: Int64(Date().timeIntervalSince1970), up: totals.up, down: totals.down))
            AppGroup.defaults.set(timeline.encoded, forKey: SharedKey.trafficTimeline)
        }
        if ticks == 25, Prefs.autoSwitch, let subscription = App.shared.library.activeSubscription,
           let chosen = App.shared.library.activeNode, let other = subscription.nodes.first(where: { $0.id != chosen.id }) {
            switchedTo.value = other.id
            note(Lf("Автопереключение: «%@» → «%@».", App.shared.serverTitle(chosen.id), App.shared.serverTitle(other.id)))
        }
        updateOpen(server: server)
        publishConnections()
        var more = samples.value
        more.append(memory: value.memory, tcp: connections.value.tcp, udp: connections.value.udp)
        samples.value = more
        if Int.random(in: 0 ..< 12) == 0 {
            appendCore(Int.random(in: 0 ..< 6) == 0 ? 3 : 4, Self.lines.randomElement() ?? "router: match")
        }
    }

    private static let sites = ["www.apple.com", "api.github.com", "music.youtube.com", "t.me", "www.wikipedia.org",
                                "cdn.jsdelivr.net", "news.ycombinator.com", "mail.example.org", "i.ytimg.com", "push.apple.com"]
    private static let lines = [
        "outbound/vless: connection to the server opened",
        "router: found process for the connection",
        "dns: exchanged A for the connection",
        "outbound/vless: connection closed by the remote side",
        "inbound/tun[tun-in]: connection upload finished",
    ]

    /// A few connections come and go; their bytes grow.
    private func updateOpen(server: String) {
        open = open.compactMap { item in
            if Int.random(in: 0 ..< 10) == 0 { return nil }
            let addUp = Int64.random(in: 0 ... 6_000), addDown = Int64.random(in: 0 ... 40_000)
            return CoreConnection(id: item.id, udp: item.udp, destination: item.destination, outbound: item.outbound, chain: item.chain,
                                  createdAt: item.createdAt, upload: addUp, download: addDown,
                                  uploadTotal: item.uploadTotal + addUp, downloadTotal: item.downloadTotal + addDown,
                                  rule: item.rule, protocolName: item.protocolName)
        }
        while open.count < 3 || (open.count < 9 && Int.random(in: 0 ..< 3) == 0) {
            let udp = Int.random(in: 0 ..< 5) == 0
            let site = Self.sites.randomElement() ?? "example.com"
            open.append(CoreConnection(id: UUID().uuidString, udp: udp, destination: udp ? site + ":443" : site, outbound: server,
                                       chain: [server], createdAt: Date(), upload: 0, download: 0, uploadTotal: 0, downloadTotal: 0,
                                       rule: "final", protocolName: udp ? "quic" : "tls"))
        }
    }

    private func publishConnections() {
        guard running else { return }
        var value = CoreConnections()
        value.tcp = open.filter { !$0.udp }.count
        value.udp = open.filter(\.udp).count
        for (route, bytes) in routes {
            let shown = bytes - routesBase[route, default: 0]
            if shown > 0 { value.routes[route] = shown }
        }
        for (site, traffic) in domains {
            let shown = traffic.bytes - domainsBase[site, default: 0]
            if shown > 0 { value.domains[site] = SiteTraffic(bytes: shown, route: traffic.route) }
        }
        if listsConnections { value.open = open }
        connections.set(value)
    }

    // MARK: Log

    private func appendCore(_ level: Int32, _ text: String) {
        append(level, text)
    }

    private func append(_ level: Int32, _ text: String) {
        guard !logsPaused else { return }
        logCounter += 1
        logs.append(LogLine(id: logCounter, level: level, text: text, date: Date()))
        if logs.count > 1500 { logs.removeFirst(logs.count - 1500) }
        logsChanged.fire()
    }
}
