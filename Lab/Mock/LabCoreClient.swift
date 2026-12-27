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
    /// PTLab 2.33: the session's bytes per site, for «Куда уходит трафик». PTLab 3.30: by
    /// route, as the app counts them.
    private var domains: [String: SiteTraffic] = [:]
    private var domainsBase: [String: SiteTraffic] = [:]
    /// Pretend shares of the traffic, by site, and how much of each goes past the VPN (the
    /// built-in bypass sends Russian sites there; Apple's go both ways). "": what the
    /// core has no site for («Другие сайты»). Past eight of them the rows are grey.
    private static let domainShares: [(site: String, share: Double, direct: Double)] = [
        ("googlevideo.com", 0.36, 0), ("cdninstagram.com", 0.15, 0), ("telegram.org", 0.1, 0), ("apple.com", 0.08, 0.7),
        ("yandex.ru", 0.06, 1), ("tiktokcdn.com", 0.05, 0), ("github.com", 0.03, 0), ("wikipedia.org", 0.02, 0),
        ("spotify.com", 0.02, 0), ("reddit.com", 0.015, 0), ("whatsapp.net", 0.01, 0.4), ("steamstatic.com", 0.01, 0),
        ("", 0.07, 0.2),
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
            spread(last.up + last.down)
        }
        open = []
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
        domainsBase = domains
        if var current = status.value {
            current.uplinkTotal = 0
            current.downlinkTotal = 0
            status.set(current)
        }
        history.value = TrafficHistory()
        samples.value = CoreSamples()
        publishConnections()
    }

    /// 5.0 beta 2: the app's report lists the last UDP sessions; none here.
    var udpLines: [String] { [] }
    /// 5.0 beta 4: nor a call without an answer.
    var silentCall: SilentCall? { nil }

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
        spread(d + u)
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
        updateOpen(server: server)
        publishConnections()
        var more = samples.value
        more.append(memory: value.memory, tcp: connections.value.tcp, udp: connections.value.udp)
        samples.value = more
        if Int.random(in: 0 ..< 12) == 0 {
            appendCore(Int.random(in: 0 ..< 6) == 0 ? 3 : 4, Self.lines.randomElement() ?? "router: match")
        }
    }

    /// `bytes` over the sites and the routes they take, and the tunnel's DNS. A balancer's
    /// go by its members («Эстония · 1», «Эстония · 2»), as the core counts them.
    private func spread(_ bytes: Int64) {
        let node = App.shared.library.activeNode
        let members = node.map { node in node.isGroup ? node.members.compactMap { $0["tag"]?.stringValue } : [] } ?? []
        let servers = members.isEmpty ? [node?.id ?? "proxy"] : Array(members.prefix(2))
        let parts = Self.domainShares.map { (site: $0.site, share: $0.share * Double.random(in: 0.5 ... 1.5), direct: $0.direct) }
        let whole = parts.reduce(0) { $0 + $1.share }
        func add(_ part: Double, _ site: String, _ route: String) {
            let value = Int64(Double(bytes) * 0.97 * part / whole)
            guard value > 0 else { return }
            routes[route, default: 0] += value
            domains[site, default: SiteTraffic()].add(value, by: route)
        }
        for part in parts {
            add(part.share * part.direct, part.site, CoreConnections.direct)
            for server in servers { add(part.share * (1 - part.direct) / Double(servers.count), part.site, server) }
        }
        // 4.1: the rules through another server take their sites' part.
        for rule in Prefs.ruleGroups where rule.target == .proxy {
            guard let via = rule.via, let site = rule.entries.first else { continue }
            add(whole * 0.05, SiteName.fold(site), RuleServers.tag(via))
        }
        routes[CoreConnections.dns, default: 0] += bytes / 40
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
            for (route, bytes) in traffic.routes {
                let shown = bytes - (domainsBase[site]?.routes[route] ?? 0)
                if shown > 0 { value.domains[site, default: SiteTraffic()].add(shown, by: route) }
            }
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
