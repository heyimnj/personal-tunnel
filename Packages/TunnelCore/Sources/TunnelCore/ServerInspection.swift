import Foundation

/// «Ссылка, QR и JSON»: what a server's page shows about it.
public enum ServerInspection {
    /// Keys whose values are secrets: masked in the JSON a person can show or copy.
    static let secretKeys: Set<String> = [
        "uuid", "password", "private_key", "pre_shared_key", "psk", "auth", "auth_str", "token", "secret", "short_id",
        // Xray's own names.
        "id", "privatekey", "presharedkey", "shortid", "seed",
    ]

    /// Flow, uTLS fingerprint and ALPN, as in 1.5.0. `fingerprint`: the one chosen in place of its own (5.0 beta 9).
    public static func details(_ node: ServerNode, fingerprint: String? = nil) -> [(String, String)] {
        let object = node.isGroup ? (node.members.first ?? node.outbound) : node.outbound
        let tls = object["tls"]
        let alpn = tls?["alpn"]?.stringList ?? []
        let fingerprints = node.fingerprints(with: fingerprint).filter { !$0.isEmpty }
        return [
            ("Flow", object["flow"]?.stringValue ?? "—"),
            ("uTLS", fingerprints.isEmpty ? "—" : fingerprints.joined(separator: ", ")),
            ("ALPN", alpn.isEmpty ? "—" : alpn.joined(separator: ", ")),
        ]
    }

    /// How the server's certificate is checked (3.1.2), for its page.
    public static func certificateCheck(_ node: ServerNode) -> String {
        let object = node.isGroup ? (node.members.first ?? node.outbound) : node.outbound
        if object["type"]?.stringValue == XrayBacked.type { return CoreText.t("проверяет Xray-core") }
        guard let tls = object["tls"], tls["enabled"]?.boolValue == true else { return "—" }
        if tls["reality"]?["enabled"]?.boolValue == true { return "REALITY" }
        if tls["insecure"]?.boolValue == true { return CoreText.t("не проверяется") }
        if tls["certificate_sha256"] != nil || tls["certificate_public_key_sha256"] != nil { return CoreText.t("по отпечатку") }
        if tls["certificate"] != nil { return CoreText.t("свой центр сертификации") }
        return CoreText.t("по корням Mozilla")
    }

    /// The server as the provider gave it (3.1.2), secrets and addresses replaced
    /// by `***`: the Xray JSON it came in, or its link. Nil for servers that have
    /// neither (added from a sing-box file).
    public static func safeSource(_ node: ServerNode) -> String? {
        if let source = node.source {
            return mask(source).serialized(pretty: true)
        }
        guard let link = node.link, let schemeEnd = link.range(of: "://") else { return nil }
        let scheme = link[..<schemeEnd.lowerBound]
        var rest = String(link[schemeEnd.upperBound...])
        // vmess:// carries base64 JSON: shown decoded, masked.
        if scheme.lowercased() == "vmess", let data = TextCoding.decodeBase64(rest.components(separatedBy: "#").first ?? rest),
           let json = try? JSONValue.parse(String(decoding: data, as: UTF8.self)) {
            var fields = json.objectValue ?? [:]
            for key in ["id", "add", "host"] where fields[key] != nil { fields[key] = "***" }
            return "vmess:// " + JSONValue.object(fields).serialized(pretty: true)
        }
        // user@host:port → ***@***:port; query and name stay.
        let end = rest.firstIndex(where: { $0 == "?" || $0 == "#" || $0 == "/" }) ?? rest.endIndex
        let authority = String(rest[..<end])
        let port = authority.range(of: ":", options: .backwards).map { String(authority[$0.lowerBound...]) } ?? ""
        let safePort = port.allSatisfy { $0 == ":" || $0.isNumber || $0 == "," || $0 == "-" } && !port.contains("]") ? port : ""
        rest.replaceSubrange(rest.startIndex ..< end, with: (authority.contains("@") ? "***@" : "") + "***" + safePort)
        var query = rest
        for key in ["password", "pwd", "auth", "sid", "obfs-password", "obfsParam", "key", "pbk", "token",
                    "sni", "host", "peer", "servername", "obfs-host"] {
            query = query.replacingOccurrences(of: "(?i)([?&]" + NSRegularExpression.escapedPattern(for: key) + "=)[^&#]*", with: "$1***", options: .regularExpression)
        }
        // 3.5.14: a path's own query (a relay's «?token=…», percent-encoded in a link) goes too.
        query = query.replacingOccurrences(of: "(?i)([?&](?:path|servicename|spx)=[^&#]*?)(%3F|\\?)[^&#]*", with: "$1$2***", options: .regularExpression)
        return scheme + "://" + query
    }

    /// The server's outbounds as sing-box JSON with every secret replaced by `***`.
    /// 3.5.14: addresses, domains and a path's query too: the owner found a relay's
    /// token and the servers' addresses in it.
    public static func safeJSON(_ node: ServerNode) -> String {
        let objects = [node.outbound] + node.members
        let document: JSONValue = ["outbounds": .array(objects.map { mask($0) })]
        return document.serialized(pretty: true)
    }

    /// Keys whose values are a server's address or domain: hidden too (3.5.14: in
    /// the sing-box JSON as well as in the provider's config).
    static let addressKeys: Set<String> = ["address", "server", "server_name", "servername", "sni", "host", "peer", "dest", "target", "add"]
    /// Keys whose values are a path: what follows its «?» is hidden.
    static let pathKeys: Set<String> = ["path", "servicename", "service_name", "spiderx"]

    static func mask(_ value: JSONValue) -> JSONValue {
        switch value {
        case var .object(fields):
            for (key, field) in fields {
                let lower = key.lowercased()
                if secretKeys.contains(lower) || addressKeys.contains(lower) {
                    if field.stringValue != nil || field.intValue != nil {
                        fields[key] = "***"
                    } else if case let .array(list) = field, !list.isEmpty, list.allSatisfy({ $0.stringValue != nil }) {
                        fields[key] = .array(list.map { _ in "***" })
                    } else {
                        fields[key] = mask(field)
                    }
                } else if pathKeys.contains(lower), let path = field.stringValue {
                    fields[key] = .string(maskQuery(path))
                } else {
                    fields[key] = mask(field)
                }
            }
            return .object(fields)
        case let .array(items):
            return .array(items.map { mask($0) })
        default:
            return value
        }
    }

    /// «/relay?token=abc&pool=de» → «/relay?***».
    static func maskQuery(_ path: String) -> String {
        guard let mark = path.firstIndex(of: "?") else { return path }
        return String(path[...mark]) + "***"
    }
}

/// 3.5.17: what «Скопировать» puts on the clipboard for selected servers. The
/// owner: a server with no link (from an Xray JSON subscription or a file) is
/// copied as JSON — its secrets included, like a link, since it is copied to be
/// imported elsewhere.
public enum ServerExport {
    public struct Result: Equatable, Sendable {
        public var text: String
        public var links: Int
        public var configs: Int
    }

    /// Links stay links. Servers without one: the provider's Xray configs (an
    /// array Happ, v2rayNG and this app import), or for servers from a sing-box
    /// file a sing-box document with their outbounds. Nil when there is nothing.
    public static func text(_ nodes: [ServerNode], extraLinks: [String] = []) -> Result? {
        let links = extraLinks + nodes.compactMap(\.link)
        let unlinked = nodes.filter { $0.link == nil }
        var blocks: [String] = []
        if !links.isEmpty { blocks.append(links.joined(separator: "\n")) }
        let xray: [JSONValue] = unlinked.compactMap { node in
            guard case var .object(fields)? = node.source else { return nil }
            fields["remarks"] = .string(node.name)
            return .object(fields)
        }
        if !xray.isEmpty { blocks.append(JSONValue.array(xray).serialized(pretty: true)) }
        let singBox = unlinked.filter { $0.source == nil }.flatMap { [$0.outbound] + $0.members }
        if !singBox.isEmpty { blocks.append(JSONValue.object(["outbounds": .array(singBox)]).serialized(pretty: true)) }
        guard !blocks.isEmpty else { return nil }
        return Result(text: blocks.joined(separator: "\n\n"), links: links.count, configs: unlinked.count)
    }
}
