import Foundation

/// 3.8 beta 6 (the owner): «Проверка утечек» in «Диагностика». bash.ws counts the
/// resolvers that asked for names made up for the test (`dns`) and sees the address
/// the test came from (`ip`); the country and the network of each.
public struct DNSLeakReport: Equatable, Sendable {
    public struct Entry: Equatable, Sendable {
        public let ip: String
        public let country: String
        public let network: String
    }

    public var addresses: [Entry] = []
    public var resolvers: [Entry] = []
    /// bash.ws's own verdict, when it gave one: true — may leak.
    public var leaking: Bool?

    public static func parse(_ data: Data) -> DNSLeakReport? {
        guard let list = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] else { return nil }
        var report = DNSLeakReport()
        for item in list {
            let ip = item["ip"] as? String ?? ""
            let entry = Entry(ip: ip, country: item["country_name"] as? String ?? "", network: (item["org"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? item["asn"] as? String ?? "")
            switch item["type"] as? String {
            case "ip": report.addresses.append(entry)
            case "dns": report.resolvers.append(entry)
            case "conclusion":
                let text = ip.lowercased()
                if text.contains("not leaking") { report.leaking = false } else if text.contains("leak") { report.leaking = true }
            default: break
            }
        }
        return report
    }

    /// 5.0 beta 2 (the owner: «A TLS error…» for a check): the second service, mullvad.net, asked
    /// when bash.ws cannot be reached through the VPN's server: who looked its made-up name up,
    /// and — apart — the address the question came from.
    public static func parse(mullvad resolvers: Data, address: Data?) -> DNSLeakReport? {
        guard let list = (try? JSONSerialization.jsonObject(with: resolvers)) as? [[String: Any]] else { return nil }
        func entry(_ item: [String: Any]) -> Entry {
            Entry(ip: item["ip"] as? String ?? "", country: item["country"] as? String ?? "", network: item["organization"] as? String ?? "")
        }
        var report = DNSLeakReport()
        report.resolvers = list.map(entry)
        if let address, let item = (try? JSONSerialization.jsonObject(with: address)) as? [String: Any] { report.addresses = [entry(item)] }
        return report
    }

    /// The caller's IPv6 address in Cloudflare's answer about a request («ip=2001:db8::1» on a line
    /// of its own); nil without one.
    public static func address6(trace: Data) -> String? {
        String(decoding: trace, as: UTF8.self).split(whereSeparator: \.isNewline).first { $0.hasPrefix("ip=") }
            .map { String($0.dropFirst(3)) }.flatMap { $0.contains(":") ? $0 : nil }
    }

    /// Big public resolvers: the tunnel's own DNS goes to one of them through the
    /// VPN, and they answer from the point nearest the VPN's server — not a leak.
    static let publicResolvers = ["cloudflare", "google", "quad9", "opendns", "cisco", "adguard", "nextdns", "yandex", "comss", "controld"]

    /// 3.8.1 (the owner: «2 resolvers… possible leak: CloudFlare (USA)» with the kill
    /// switch on): bash.ws calls any resolver not of the VPN's own network a leak. A
    /// resolver leaks only when it is neither a big public one nor in a country the
    /// VPN's address is in — the provider's DNS, say.
    public var leaks: [Entry] {
        let countries = Set(addresses.map(\.country).filter { !$0.isEmpty })
        return resolvers.filter { entry in
            let network = entry.network.lowercased()
            if Self.publicResolvers.contains(where: { network.contains($0) }) { return false }
            if addresses.contains(where: { !$0.network.isEmpty && $0.network == entry.network }) { return false }
            return entry.country.isEmpty || !countries.contains(entry.country)
        }
    }

    /// The resolvers' networks and countries, each once: «Google LLC (USA)».
    public var resolverSummary: String {
        Self.summary(resolvers)
    }

    public static func summary(_ entries: [Entry]) -> String {
        var seen: [String] = []
        for entry in entries {
            let text = entry.country.isEmpty ? entry.network : "\(entry.network) (\(entry.country))"
            if !seen.contains(text) { seen.append(text) }
        }
        return seen.joined(separator: ", ")
    }
}
