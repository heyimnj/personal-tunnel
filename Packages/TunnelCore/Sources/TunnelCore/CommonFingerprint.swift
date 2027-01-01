import Foundation

/// 5.0 beta 8 (the owner, 30.12): «Общий отпечаток TLS» — the start of every TLS connection to a server looks like that of one
/// and the same browser, whatever its subscription asks for. Off by default: each server has its own then.
///
/// A server only checks that the start is a proper one, so any will do; REALITY servers alone want the key share of the new
/// Chrome, Firefox and Safari (`hybrid`), and go out as Chrome when another is asked for.
///
/// 5.0 beta 9: the same is done with the one chosen for a single server (`OwnFingerprints`), which is stronger.
public enum CommonFingerprint {
    /// No browser's start at all: TLS as the core itself makes it. Chosen for a single server only, and never by REALITY.
    public static let none = "none"

    /// The protocols of TLS over TCP that take a browser's start. Hysteria and TUIC are QUIC, and naive is Chrome already.
    private static let types: Set<String> = ["vless", "vmess", "trojan", "anytls", "http"]

    /// uTLS fingerprints that carry the hybrid key share `X25519MLKEM768` in the pinned cores: Chrome's and Firefox 148
    /// (sing-box-lx 1.14.4-lx.35, utls-lx, SPEC 086), and since 5.0 beta 10 Safari 26.3. The others still go out as Chrome.
    static let hybrid: Set<String> = ["chrome", "firefox", "safari"]

    /// 5.0 beta 10 (the owner, 01.01.2027): the version of the browser each is a copy of in the pinned sing-box, and in
    /// Xray-core where that is another one. `core/bridge/fingerprints_test.go` holds these three lists against both cores.
    static let versions = ["chrome": "133", "firefox": "148", "safari": "26.3", "ios": "14", "android": "11", "edge": "85", "360": "7.5", "qq": "11.1"]
    static let versionsInXray = ["chrome": "155"]

    /// Nil: one of several browsers, or none.
    public static func version(_ fingerprint: String, inXray: Bool = false) -> String? {
        inXray ? versionsInXray[fingerprint] ?? versions[fingerprint] : versions[fingerprint]
    }

    static func forReality(_ fingerprint: String) -> String { hybrid.contains(fingerprint) ? fingerprint : "chrome" }

    /// What takes a browser's start.
    enum Taker { case tls, reality }

    /// How the connections to a server begin, when that is with TLS over TCP.
    static func taker(_ object: JSONValue) -> Taker? {
        guard let type = object["type"]?.stringValue?.lowercased(), let tls = object["tls"], tls["enabled"]?.boolValue == true,
              !["apple", "windows"].contains(tls["engine"]?.stringValue ?? ""),
              // ShadowTLS: only its third version takes one.
              types.contains(type) || type == "shadowtls" && tls.at("utls", "enabled")?.boolValue == true,
              !isQUIC(object.at("transport", "type")?.stringValue, alpn: tls["alpn"]) else { return nil }
        return tls.at("reality", "enabled")?.boolValue == true ? .reality : .tls
    }

    /// The same of an outbound of Xray-core's.
    static func taker(xray outbound: JSONValue) -> Taker? {
        let stream = outbound["streamSettings"], network = stream?["network"]?.stringValue?.lowercased()
        switch stream?["security"]?.stringValue?.lowercased() {
        case "tls": return network == "hysteria" || isQUIC(network, alpn: stream?.at("tlsSettings", "alpn")) ? nil : .tls
        case "reality": return .reality
        default: return nil
        }
    }

    /// One the cores know: another would keep the VPN from starting.
    private static func isKnown(_ fingerprint: String) -> Bool { ServerDraft.fingerprints.contains(fingerprint) }

    /// A server of sing-box's with this one in place of its own.
    static func apply(_ fingerprint: String?, to object: JSONValue) -> JSONValue {
        guard let fingerprint, let taker = taker(object), var tls = object["tls"] else { return object }
        if fingerprint == none {
            guard taker == .tls else { return object }
            tls["utls"] = nil
        } else {
            guard isKnown(fingerprint) else { return object }
            var utls = tls["utls"]?.objectValue ?? [:]
            utls["enabled"] = true
            utls["fingerprint"] = .string(taker == .reality ? forReality(fingerprint) : fingerprint)
            tls["utls"] = .object(utls)
        }
        var object = object
        object["tls"] = tls
        return object
    }

    /// The same for an outbound of Xray-core's: without a browser's start it is Chrome's there.
    static func apply(_ fingerprint: String?, toXray outbound: JSONValue) -> JSONValue {
        guard let fingerprint, isKnown(fingerprint), let taker = taker(xray: outbound), var stream = outbound["streamSettings"] else { return outbound }
        let key = taker == .reality ? "realitySettings" : "tlsSettings"
        var settings = stream[key] ?? .object([:])
        settings["fingerprint"] = .string(taker == .reality ? forReality(fingerprint) : fingerprint)
        stream[key] = settings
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
