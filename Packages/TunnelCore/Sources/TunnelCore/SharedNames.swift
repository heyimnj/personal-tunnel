import Foundation

/// 5.0 beta 13 (the audit of 02.01): the names the provider gave, of subscriptions and of servers, as they go into a text that
/// leaves the app: «<подписка 2>», «<сервер 2.137>». They say whose customer the log's owner is, and the privacy policy promised
/// to cut them; only the addresses went. A log still has to tell one server from another, so each has its number, its place in
/// the library, the same through the whole text.
public struct SharedNames: Sendable {
    private struct Name: Sendable {
        let scalars: [Unicode.Scalar]
        let shown: [Unicode.Scalar]
        /// Too short, a country, or a word logs are made of: a name only in brackets or quotes.
        let strict: Bool
    }

    /// By the first character, the longest first: «Эстония 2» before «Эстония».
    private var names: [Unicode.Scalar: [Name]] = [:]

    /// A server called «VPN» or «direct» must not turn every such word of a log into its number.
    private static let ordinary: Set<String> = [
        "auto", "block", "connection", "core", "direct", "dns", "error", "http", "https", "hysteria", "hysteria2", "inbound", "info", "internet",
        "main", "network", "outbound", "primary", "proxy", "quic", "reality", "router", "rule", "select", "server", "servers", "service",
        "shadowsocks", "subscription", "tcp", "test", "tls", "trojan", "tuic", "tun", "tunnel", "udp", "vless", "vmess", "vpn", "warn",
        "wi-fi", "wifi", "wireguard", "xray", "авто", "интернет", "напрямую", "подключение", "подписка", "прокси", "сервер", "серверы", "сеть", "туннель", "ядро",
    ]

    /// `titles`: the servers' names as the lists show them (the app keeps them ready).
    public init(_ library: Library, titles: (Subscription) -> [String: ServerLabels.Label] = { ServerLabels.make(for: $0.nodes) }) {
        var known = Set<String>()
        func add(_ name: String, as shown: String) {
            let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let first = name.unicodeScalars.first, known.insert(name).inserted else { return }
            let strict = name.unicodeScalars.count < 3 || Self.ordinary.contains(name.lowercased()) || Countries.isName(name)
                || name.unicodeScalars.allSatisfy { $0.isASCII && !$0.properties.isAlphabetic }
            names[first, default: []].append(Name(scalars: Array(name.unicodeScalars), shown: Array(shown.unicodeScalars), strict: strict))
        }
        // Two subscriptions may share a server's name: it is the connected one's then.
        let all = library.subscriptions.enumerated().sorted { ($0.element.id == library.activeSubscriptionID ? 0 : 1, $0.offset) < ($1.element.id == library.activeSubscriptionID ? 0 : 1, $1.offset) }
        for (place, subscription) in all {
            let titles = titles(subscription)
            for (index, node) in subscription.nodes.enumerated() {
                let shown = CoreText.f("<сервер %@>", "\(place + 1).\(index + 1)")
                add(node.id, as: shown)
                add(node.name, as: shown)
                add(Countries.strippingFlags(node.name), as: shown)
                if let title = titles[node.id]?.text { add(title, as: shown) }
            }
        }
        for (place, subscription) in all { add(subscription.name, as: CoreText.f("<подписка %@>", "\(place + 1)")) }
        for first in names.keys { names[first]?.sort { $0.scalars.count > $1.scalars.count } }
    }

    /// The text without the names, in one pass: a log is long, and so is the list of servers.
    public func hide(_ text: String) -> String {
        guard !names.isEmpty else { return text }
        let all = Array(text.unicodeScalars)
        var result = String.UnicodeScalarView()
        var index = 0
        while index < all.count {
            if let name = names[all[index]]?.first(where: { Self.stands($0, in: all, at: index) }) {
                result.append(contentsOf: name.shown)
                index += name.scalars.count
            } else {
                result.append(all[index])
                index += 1
            }
        }
        return String(result)
    }

    private static func stands(_ name: Name, in text: [Unicode.Scalar], at start: Int) -> Bool {
        let end = start + name.scalars.count
        guard end <= text.count, text[start ..< end].elementsEqual(name.scalars) else { return false }
        let before = start > 0 ? text[start - 1] : nil, after = end < text.count ? text[end] : nil
        guard name.strict else {
            // Not a part of a longer word.
            return !(before.map(isWord) == true && isWord(text[start])) && !(after.map(isWord) == true && isWord(text[end - 1]))
        }
        // «[DE]», «[DE · 1]» (a member of the provider's group), «[rule:2:DE]», «“DE”».
        guard let before, let after, "[:\"«“".unicodeScalars.contains(before) else { return false }
        return "]\"»”".unicodeScalars.contains(after) || (after == " " && end + 1 < text.count && text[end + 1] == "·")
    }

    private static func isWord(_ scalar: Unicode.Scalar) -> Bool {
        scalar.properties.isAlphabetic || ("0" ... "9").contains(scalar)
    }
}
