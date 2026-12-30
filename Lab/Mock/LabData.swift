import Foundation
import TunnelCore

/// PTLab's own storage and its sample subscriptions. The Lab keeps everything in
/// its own Application Support folder, never in the app's group: a signing tool
/// may hand it the same group as the app, and the Lab must not touch that data.
enum LabData {
    static let paths: SharedPaths = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("PTLab", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return SharedPaths(container: base)
    }()

    private static let seededKey = "lab.seededExamples"

    /// On the first launch: two sample subscriptions (addresses under example.com,
    /// no real server), so every screen has something to show. Own subscriptions
    /// can be added as in the app; connecting only pretends.
    static func seedIfEmpty(_ store: LibraryStore) {
        seedLongNames(store)
        seedBulk(store)
        seedDescription(store)
        seedDescriptions(store)
        seedTraffic(store)
        guard !UserDefaults.standard.bool(forKey: seededKey) else { return }
        UserDefaults.standard.set(true, forKey: seededKey)
        guard store.library.value.subscriptions.isEmpty else { return }
        seedExamples(store)
    }

    /// «Европа» and «Мир»: a few servers each, some of them with no country in the name.
    static func seedExamples(_ store: LibraryStore) {
        let uuid = "00000000-0000-4000-8000-00000000000"
        func vless(_ n: Int, _ host: String, _ name: String) -> String {
            "vless://\(uuid)\(n)@\(host).example.com:443?encryption=none&security=tls&type=ws&host=\(host).example.com&path=%2Fws&sni=\(host).example.com#\(name)"
        }
        func trojan(_ host: String, _ name: String) -> String {
            "trojan://lab-password@\(host).example.com:443?security=tls&sni=\(host).example.com#\(name)"
        }
        func hysteria(_ host: String, _ name: String) -> String {
            "hysteria2://lab-password@\(host).example.com:443?sni=\(host).example.com#\(name)"
        }
        let europe = [
            vless(1, "fast", "Самый быстрый"),
            vless(2, "de", "Germany"), vless(3, "nl", "Netherlands"), vless(4, "fi", "Finland"),
            vless(5, "fr", "France"), vless(6, "uk", "United Kingdom"), trojan("se", "Sweden"),
            trojan("pl", "Poland"), vless(7, "reserve", "Резерв"),
        ]
        let world = [
            hysteria("us", "USA"), hysteria("jp", "Japan"), trojan("sg", "Singapore"),
            vless(8, "tr", "Turkey"), vless(9, "kz", "Kazakhstan"),
        ]
        store.update { library in
            for (name, links) in [("Лаборатория · Европа", europe), ("Лаборатория · Мир", world)] {
                guard let result = try? ContentImporter.parse(links.joined(separator: "\n")) else { continue }
                let nodes = NodeAssembler.assemble(result.nodes)
                guard !nodes.isEmpty else { continue }
                let id = library.allocateID()
                library.subscriptions.append(Subscription(id: id, name: name, nodes: nodes, updatedAt: Date()))
                if library.activeSubscriptionID == nil { library.activeSubscriptionID = id }
            }
        }
    }
}

extension LabData {
    /// PTLab 2.46 (the owner: every name in the Lab was short): once, a subscription of
    /// long names and many protocols — to see the held card and the rows with them.
    static func seedLongNames(_ store: LibraryStore) {
        let key = "lab.seededLongNames"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        UserDefaults.standard.set(true, forKey: key)
        let uuid = "00000000-0000-4000-8000-0000000000a"
        let pbk = "SbVKOEMjK0sIlbwg4akyBg5mL5KZwwB-ed4eEE7YnRc"
        func reality(_ n: Int, _ host: String, _ type: String, _ name: String) -> String {
            let extra = type == "xhttp" ? "&path=%2Fx&mode=auto" : (type == "grpc" ? "&serviceName=lab" : "&flow=xtls-rprx-vision")
            let encoded = name.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed) ?? name
            return "vless://\(uuid)\(n)@\(host).example.com:443?encryption=none&security=reality&sni=www.example.com&fp=chrome&pbk=\(pbk)&sid=ab12&type=\(type)\(extra)#\(encoded)"
        }
        func hysteria(_ host: String, _ name: String) -> String {
            let encoded = name.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed) ?? name
            return "hysteria2://lab-password@\(host).example.com:443?sni=\(host).example.com&obfs=salamander&obfs-password=lab#\(encoded)"
        }
        let links = [
            reality(1, "de1", "xhttp", "🇩🇪 ⚡️ ⭐️ LTE Авто — Германия, Франкфурт-на-Майне · резервный канал №3"),
            reality(2, "nl1", "grpc", "🇳🇱 🎮 Нидерланды, Амстердам — игровой, низкая задержка, без ограничений скорости"),
            reality(3, "us1", "tcp", "🇺🇸 ⚡️ ⭐️ США, Денвер · Premium · VLESS REALITY Vision для мобильных сетей"),
            hysteria("fi1", "🇫🇮 Финляндия, Хельсинки — Hysteria2 с обфускацией Salamander для «белых списков»"),
        ]
        guard let result = try? ContentImporter.parse(links.joined(separator: "\n")) else { return }
        let nodes = NodeAssembler.assemble(result.nodes)
        guard !nodes.isEmpty else { return }
        store.update { library in
            let id = library.allocateID()
            library.subscriptions.append(Subscription(id: id, name: "Лаборатория · Длинные имена и много протоколов", nodes: nodes, updatedAt: Date()))
        }
    }
}

extension LabData {
    /// PTLab 2.49 (the owner: «can you imitate 700 — 500 in one, ~100 in another, the rest
    /// in a third and fourth?»): once, four subscriptions of 500, 100, 60 and 40 servers.
    static func seedBulk(_ store: LibraryStore) {
        let key = "lab.seededBulk"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        UserDefaults.standard.set(true, forKey: key)
        let countries = ["🇩🇪 Германия", "🇳🇱 Нидерланды", "🇫🇮 Финляндия", "🇺🇸 США", "🇬🇧 Великобритания", "🇫🇷 Франция", "🇸🇪 Швеция", "🇵🇱 Польша", "🇹🇷 Турция", "🇰🇿 Казахстан", "🇯🇵 Япония", "🇸🇬 Сингапур"]
        let kinds = ["LTE Авто", "Wi-Fi", "Игровой", "Резерв", "Premium"]
        func link(_ n: Int, _ batch: Int) -> String {
            let country = countries[n % countries.count]
            let name = "\(country) · \(kinds[(n / countries.count) % kinds.count]) \(n + 1)"
            let encoded = name.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed) ?? name
            let host = "b\(batch)-\(n)"
            switch n % 3 {
            case 0: return "vless://00000000-0000-4000-8000-\(String(format: "%012d", batch * 1000 + n))@\(host).example.com:443?encryption=none&security=tls&type=ws&host=\(host).example.com&path=%2Fws&sni=\(host).example.com#\(encoded)"
            case 1: return "trojan://lab-password@\(host).example.com:443?security=tls&sni=\(host).example.com#\(encoded)"
            default: return "hysteria2://lab-password@\(host).example.com:443?sni=\(host).example.com#\(encoded)"
            }
        }
        let batches: [(String, Int)] = [("Лаборатория · 500 серверов", 500), ("Лаборатория · 100 серверов", 100), ("Лаборатория · 60 серверов", 60), ("Лаборатория · 40 серверов", 40)]
        var built: [(String, [ServerNode])] = []
        for (index, (name, count)) in batches.enumerated() {
            let links = (0 ..< count).map { link($0, index + 1) }
            guard let result = try? ContentImporter.parse(links.joined(separator: "\n")) else { continue }
            let nodes = NodeAssembler.assemble(result.nodes)
            if !nodes.isEmpty { built.append((name, nodes)) }
        }
        store.update { library in
            for (name, nodes) in built {
                let id = library.allocateID()
                library.subscriptions.append(Subscription(id: id, name: name, nodes: nodes, updatedAt: Date()))
            }
        }
    }
}

extension LabData {
    /// PTLab 2.50: a provider's description and pages on «Лаборатория · Европа», to see them.
    static func seedDescription(_ store: LibraryStore) {
        let key = "lab.seededDescription"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        UserDefaults.standard.set(true, forKey: key)
        store.update { library in
            guard var subscription = library.subscriptions.first(where: { $0.name == "Лаборатория · Европа" }) else { return }
            subscription.info.announcement = "Добро пожаловать в Лабораторию! Серверы в Европе обновляются каждый день. Если что-то не работает — сначала обновите подписку, потом напишите в поддержку: ответим в течение часа. С 1 декабря добавлены серверы в Польше и Швеции, а скорость в Германии выросла вдвое. Не передавайте ссылку на подписку третьим лицам — она привязана к вашему устройству."
            subscription.info.supportURL = "https://example.com/support"
            subscription.info.webPageURL = "https://example.com"
            subscription.info.updateIntervalHours = 12
            library.replace(subscription)
        }
    }
}

extension LabData {
    /// PTLab 2.59 (the owner): descriptions shorter and longer than five lines, to see
    /// a held subscription unfold its description.
    static func seedDescriptions(_ store: LibraryStore) {
        let key = "lab.seededDescriptions259"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        UserDefaults.standard.set(true, forKey: key)
        store.update { library in
            if var europe = library.subscriptions.first(where: { $0.name == "Лаборатория · Европа" }) {
                europe.info.announcement = "Добро пожаловать в Лабораторию! Серверы в Европе обновляются каждый день. Если что-то не работает — сначала обновите подписку, потом напишите в поддержку: ответим в течение часа. С 1 декабря добавлены серверы в Польше и Швеции, а скорость в Германии выросла вдвое. Ночью с 3:00 до 4:00 по Москве возможны короткие перерывы: идут плановые работы. Для игр выбирайте серверы с пометкой «Игровой» — у них самая низкая задержка. Не передавайте ссылку на подписку третьим лицам — она привязана к вашему устройству."
                library.replace(europe)
            }
            if var world = library.subscriptions.first(where: { $0.name == "Лаборатория · Мир" }) {
                world.info.announcement = "Серверы по всему миру. Обновление раз в сутки, поддержка — в боте."
                library.replace(world)
            }
        }
    }
}

extension LabData {
    /// PTLab 2.83 (the owner: the traffic ring was nowhere to be seen): traffic and dates on
    /// the lab's subscriptions — a limit nearly used, one half used, one without a limit
    /// (no ring) and one that reports nothing (no ring, no line).
    static func seedTraffic(_ store: LibraryStore) {
        let key = "lab.seededTraffic283"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        UserDefaults.standard.set(true, forKey: key)
        let gb: Int64 = 1_073_741_824
        let day: TimeInterval = 86400
        store.update { library in
            func set(_ name: String, down: Int64, up: Int64, total: Int64?, days: Double?) {
                guard var subscription = library.subscriptions.first(where: { $0.name == name }) else { return }
                subscription.info.downloadBytes = down
                subscription.info.uploadBytes = up
                subscription.info.totalBytes = total
                subscription.info.expiresAt = days.map { Date().addingTimeInterval($0 * day) }
                library.replace(subscription)
            }
            set("Лаборатория · Европа", down: 41 * gb, up: 5 * gb, total: 50 * gb, days: 18)
            set("Лаборатория · Мир", down: 230 * gb, up: 20 * gb, total: 500 * gb, days: 64)
            set("Лаборатория · 100 серверов", down: 12 * gb, up: gb, total: nil, days: 30)
        }
    }
}

/// A believable delay for a server, the same for it every time (with a little
/// jitter); now and then a server does not answer.
enum LabPing {
    private static let lock = NSLock()
    private static var silent: Set<String> = []

    /// 5.0 beta 7: the server in use stops answering, as long as the app runs (the flask, the films): «Автовыбор» looks for another one.
    static func fall() {
        guard let node = App.shared.library.activeNode else { return }
        lock.lock(); silent.insert(node.id); lock.unlock()
        App.shared.auto.serverFell()
    }

    /// 5.0 beta 8: a server behind another one answers after both.
    static func probe(_ key: String, behind first: String? = nil) async -> ProbeResult {
        guard let own = steady(key).milliseconds, let before = first.map({ steady($0).milliseconds }) ?? 0 else {
            try? await Task.sleep(nanoseconds: 1_400_000_000)
            return .failed(.timeout)
        }
        let base = own + before
        let delay = max(1, base + Int.random(in: -base / 8 ... base / 8))
        try? await Task.sleep(nanoseconds: UInt64((Double(delay) / 1000 + 0.15) * 1_000_000_000))
        return .delay(delay)
    }

    /// The server that goes before this one, by what is saved.
    @MainActor static func first(of key: String) -> String? {
        let parts = key.split(separator: ":", maxSplits: 1)
        guard parts.count == 2, let subscription = Int64(parts[0]) else { return nil }
        return Prefs.chains[.init(subscription: subscription, server: String(parts[1]))].map { LatencyService.key($0.subscription, $0.server) }
    }

    /// PTLab 3.43: the same without the jitter, at once: «Автовыбор» goes by it for a server nobody has tested, so that
    /// a ping later says that the fastest one was chosen. With its subscription's number before it or without, a
    /// server's delay is the same.
    static func steady(_ key: String) -> ProbeResult {
        let parts = key.split(separator: ":", maxSplits: 1)
        let name = parts.count == 2 && Int64(parts[0]) != nil ? parts[1] : key[...]
        lock.lock(); defer { lock.unlock() }
        if !silent.isEmpty, silent.contains(String(name)) { return .failed(.timeout) }
        var hash: UInt64 = 5381
        for byte in name.utf8 { hash = (hash &* 33) &+ UInt64(byte) }
        return hash % 11 == 0 ? .failed(.timeout) : .delay(45 + Int(hash % 380))
    }
}

/// The app's own core's server tests, pretended (the app has no core in the Lab).
final class LocalCoreProbes: LatencyProbes, @unchecked Sendable {
    var report: ((String) -> Void)?
    /// 5.0 beta 8: which server goes before which, by the options it was started with.
    private let firsts: [String: String]

    private init(_ firsts: [String: String]) { self.firsts = firsts }

    static func start(_ subscriptions: [(subscription: Subscription, options: TunnelOptions)], interface _: String?, exit _: ProbeExit? = nil) -> (probes: LocalCoreProbes, failed: [Int64: String]) {
        var firsts: [String: String] = [:]
        for (subscription, options) in subscriptions {
            for chain in options.chains {
                guard let first = chain.first.first.flatMap({ ServerChains.key(ofTag: $0.id) }) else { continue }
                firsts[LatencyService.key(subscription.id, chain.server)] = LatencyService.key(first.subscription, first.server)
            }
        }
        return (LocalCoreProbes(firsts), [:])
    }

    func close() {}

    func tcp(host: String, port _: Int, timeout _: TimeInterval) async -> ProbeResult {
        await LabPing.probe(host)
    }

    func url(tag: String, link _: String, timeoutMs _: Int) async -> ProbeResult {
        await LabPing.probe(tag, behind: firsts[tag])
    }
}
