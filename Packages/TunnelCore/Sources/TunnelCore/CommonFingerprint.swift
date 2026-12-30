import Foundation

/// 5.0 beta 8 (the owner, 30.12): «Общий отпечаток TLS» — the start of every TLS connection to a server looks like that of one
/// and the same browser, whatever its subscription asks for. Off by default: each server has its own then.
///
/// A server only checks that the start is a proper one, so any will do; REALITY servers alone want the key share of the new
/// Chrome and Firefox (`hybrid`), and go out as Chrome when another is asked for.
public enum CommonFingerprint {
    /// The protocols of TLS over TCP that take a browser's start. Hysteria and TUIC are QUIC, and naive is Chrome already.
    private static let types: Set<String> = ["vless", "vmess", "trojan", "anytls", "http"]

    /// uTLS fingerprints that carry the hybrid key share `X25519MLKEM768` in the pinned core. Beta (sing-box-lx 1.14.4-lx.35,
    /// utls-lx, SPEC 086): Chrome's and Firefox 148; the others still go out as Chrome.
    static let hybrid: Set<String> = ["chrome", "firefox"]

    static func forReality(_ fingerprint: String) -> String { hybrid.contains(fingerprint) ? fingerprint : "chrome" }

    /// A server of sing-box's with this one in place of its own.
    static func apply(_ fingerprint: String?, to object: JSONValue) -> JSONValue {
        guard let fingerprint, !fingerprint.isEmpty, let type = object["type"]?.stringValue?.lowercased(), var tls = object["tls"],
              tls["enabled"]?.boolValue == true, !["apple", "windows"].contains(tls["engine"]?.stringValue ?? "") else { return object }
        var utls = tls["utls"]?.objectValue ?? [:]
        // ShadowTLS: only its third version takes one.
        guard types.contains(type) || type == "shadowtls" && utls["enabled"]?.boolValue == true,
              !isQUIC(object.at("transport", "type")?.stringValue, alpn: tls["alpn"]) else { return object }
        utls["enabled"] = true
        utls["fingerprint"] = .string(tls.at("reality", "enabled")?.boolValue == true ? forReality(fingerprint) : fingerprint)
        tls["utls"] = .object(utls)
        var object = object
        object["tls"] = tls
        return object
    }

    /// The same for an outbound of Xray-core's.
    static func apply(_ fingerprint: String?, toXray outbound: JSONValue) -> JSONValue {
        guard let fingerprint, !fingerprint.isEmpty, var stream = outbound["streamSettings"] else { return outbound }
        let network = stream["network"]?.stringValue?.lowercased()
        switch stream["security"]?.stringValue?.lowercased() {
        case "tls" where network != "hysteria":
            var tls = stream["tlsSettings"] ?? .object([:])
            guard !isQUIC(network, alpn: tls["alpn"]) else { return outbound }
            tls["fingerprint"] = .string(fingerprint)
            stream["tlsSettings"] = tls
        case "reality":
            var reality = stream["realitySettings"] ?? .object([:])
            reality["fingerprint"] = .string(forReality(fingerprint))
            stream["realitySettings"] = reality
        default:
            return outbound
        }
        var outbound = outbound
        outbound["streamSettings"] = stream
        return outbound
    }

    /// A transport over QUIC, whose start is no TLS over TCP: XHTTP with HTTP/3 alone is one too.
    private static func isQUIC(_ transport: String?, alpn: JSONValue?) -> Bool {
        switch transport?.lowercased() {
        case "quic": return true
        case "xhttp", "splithttp": return alpn?.stringList == ["h3"]
        default: return false
        }
    }
}
