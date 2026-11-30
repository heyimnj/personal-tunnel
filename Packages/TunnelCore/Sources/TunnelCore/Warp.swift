import Foundation

/// 3.8 beta 6 (the owner): «Запасной выход (WARP)» — Cloudflare's free WireGuard VPN,
/// a server the owner picks by hand when every server of the subscriptions is down.
/// The app registers an anonymous device once (Cloudflare's client API, the format
/// wgcf and the other clients use) and keeps it as a one-server entry; with masking
/// the handshake goes with AmneziaWG's junk packets, which WARP's servers ignore and
/// a filter looking for WireGuard stumbles on.
public struct WarpAccount: Codable, Equatable, Sendable {
    public var privateKey: String
    public var peerPublicKey: String
    public var addressV4: String
    public var addressV6: String?
    /// The three «reserved» bytes of the WireGuard header (Cloudflare's client id).
    public var reserved: [Int]
    public var endpointHost: String
    public var endpointPort: Int

    public init(privateKey: String, peerPublicKey: String, addressV4: String, addressV6: String?, reserved: [Int], endpointHost: String, endpointPort: Int) {
        self.privateKey = privateKey
        self.peerPublicKey = peerPublicKey
        self.addressV4 = addressV4
        self.addressV6 = addressV6
        self.reserved = reserved
        self.endpointHost = endpointHost
        self.endpointPort = endpointPort
    }
}

public enum Warp {
    public static let registrationURL = URL(string: "https://api.cloudflareclient.com/v0a2158/reg")!
    public static let headers = ["User-Agent": "okhttp/3.12.1", "CF-Client-Version": "a-6.10-2158", "Content-Type": "application/json"]
    public static let name = "WARP"
    static let defaultPort = 2408

    /// The registration request for a device with this WireGuard public key.
    public static func registrationBody(publicKey: String, date: Date = Date()) -> Data {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let body: [String: Any] = ["key": publicKey, "install_id": "", "fcm_token": "", "tos": formatter.string(from: date),
                                   "model": "PC", "serial_number": "", "locale": "en_US"]
        return (try? JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])) ?? Data()
    }

    /// The device as Cloudflare registered it; the reply is read as it comes (top
    /// level or under «result»). Nil when it is not a registration.
    public static func account(from reply: Data, privateKey: String) -> WarpAccount? {
        guard var object = (try? JSONSerialization.jsonObject(with: reply)) as? [String: Any] else { return nil }
        if let result = object["result"] as? [String: Any] { object = result }
        guard let config = object["config"] as? [String: Any],
              let peer = (config["peers"] as? [[String: Any]])?.first,
              let peerKey = peer["public_key"] as? String, !peerKey.isEmpty,
              let addresses = (config["interface"] as? [String: Any])?["addresses"] as? [String: Any],
              let v4 = addresses["v4"] as? String, !v4.isEmpty else { return nil }
        let endpoint = peer["endpoint"] as? [String: Any] ?? [:]
        // The address by number (a blocked DNS name does not stop it), the port from «host».
        var host = "162.159.192.1"
        var port = defaultPort
        if let text = endpoint["host"] as? String, let colon = text.lastIndex(of: ":"), let value = Int(text[text.index(after: colon)...]), value > 0 {
            port = value
        }
        if let text = endpoint["v4"] as? String {
            let ip = text.split(separator: ":").first.map(String.init) ?? ""
            if !ip.isEmpty { host = ip }
        }
        var reserved = [0, 0, 0]
        if let clientID = config["client_id"] as? String, let bytes = Data(base64Encoded: clientID), bytes.count >= 3 {
            reserved = bytes.prefix(3).map { Int($0) }
        }
        return WarpAccount(privateKey: privateKey, peerPublicKey: peerKey, addressV4: v4, addressV6: addresses["v6"] as? String,
                           reserved: reserved, endpointHost: host, endpointPort: port)
    }

    /// The account as a WireGuard link the app imports like any other; `masked` adds
    /// AmneziaWG's junk packets (4 of 40–70 bytes before the handshake).
    public static func link(_ account: WarpAccount, masked: Bool) -> String {
        func encode(_ text: String) -> String { TextCoding.percentEncode(text) }
        var addresses = [account.addressV4 + "/32"]
        if let v6 = account.addressV6, !v6.isEmpty { addresses.append(v6 + "/128") }
        var query = [
            "publickey=" + encode(account.peerPublicKey),
            "address=" + encode(addresses.joined(separator: ",")),
            "reserved=" + account.reserved.map(String.init).joined(separator: ","),
            "mtu=1280",
        ]
        if masked { query += ["jc=4", "jmin=40", "jmax=70"] }
        return "wireguard://\(encode(account.privateKey))@\(account.endpointHost):\(account.endpointPort)?\(query.joined(separator: "&"))#\(name)"
    }
}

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
