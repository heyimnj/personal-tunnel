import Foundation

/// 5.0 beta 9 (the owner, 31.12): the TLS fingerprint chosen in a server's own «Редактировать», for all it is made of. It is kept
/// beside the subscription and not in it, as an update takes every server from the provider anew, and is stronger than the
/// common one (`TunnelOptions.tlsFingerprint`).
public struct OwnFingerprints: Codable, Equatable, Sendable {
    public typealias Key = RuleGroup.ServerKey

    public struct Choice: Codable, Equatable, Hashable, Sendable {
        public var server: Key
        public var fingerprint: String
    }

    public private(set) var choices: [Choice] = []

    public init() {}

    public var isEmpty: Bool { choices.isEmpty }

    /// Takes away those of servers their owner has deleted.
    public mutating func forget(_ gone: (Key) -> Bool) { choices.removeAll { gone($0.server) } }

    public subscript(server: Key) -> String? {
        get { choices.first { $0.server == server }?.fingerprint }
        set {
            choices.removeAll { $0.server == server }
            if let newValue { choices.append(Choice(server: server, fingerprint: newValue)) }
        }
    }

    /// The one of a server by the tag it has in a configuration. `subscription`: that of the connection's own servers.
    func of(_ tag: String, in subscription: Int64) -> String? {
        isEmpty ? nil : self[RuleServers.key(ofTag: tag) ?? ServerChains.key(ofTag: tag) ?? Key(subscription: subscription, server: tag)]
    }

    /// The same of everything the servers of a configuration are made of, by its tag. A server that is a part of another one's
    /// group too keeps its own, when it has one.
    func byTag(_ nodes: [ServerNode], in subscription: Int64) -> [String: String] {
        guard !isEmpty else { return [:] }
        let servers = Dictionary(nodes.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var result = servers.keys.reduce(into: [String: String]()) { $0[$1] = of($1, in: subscription) }
        func give(_ fingerprint: String, _ node: ServerNode, _ seen: inout Set<String>) {
            guard seen.insert(node.id).inserted else { return }
            for object in [node.outbound] + node.members {
                if let tag = object["tag"]?.stringValue, result[tag] == nil { result[tag] = fingerprint }
                // A group of 1.x is made of servers that stand in the list by themselves.
                for name in object["outbounds"]?.stringList ?? [] { if let part = servers[name] { give(fingerprint, part, &seen) } }
            }
        }
        for node in nodes {
            guard let own = of(node.id, in: subscription) else { continue }
            var seen = Set<String>()
            give(own, node, &seen)
        }
        return result
    }
}

public extension ServerNode {
    /// How the TLS connections to the server begin with `chosen` in place of its own: every fingerprint once, «» for none.
    /// Empty: there is no TLS over TCP, and nothing to choose.
    func fingerprints(with chosen: String? = nil) -> [String] {
        var result: [String] = []
        for part in fingerprintParts where !result.contains(part.shown(chosen)) { result.append(part.shown(chosen)) }
        return result
    }

    /// What can be chosen for it. REALITY understands three, and only sing-box goes without any.
    var fingerprintChoices: [String] {
        let parts = fingerprintParts
        guard !parts.isEmpty else { return [] }
        if parts.allSatisfy({ $0.taker == .reality }) { return ServerDraft.fingerprints.filter(CommonFingerprint.hybrid.contains) }
        return ServerDraft.fingerprints + (parts.contains { $0.taker == .reality || $0.isXray } ? [] : [CommonFingerprint.none])
    }

    /// Xray-core carries it, beside sing-box.
    var runsInXray: Bool { XrayBacked.promoted(self).type == XrayBacked.type }

    /// A part of it is a REALITY server.
    var hasReality: Bool { fingerprintParts.contains { $0.taker == .reality } }

    /// A part of it is reached over UDP, and no fingerprint does anything there.
    var hasPartsWithoutFingerprint: Bool {
        members.contains { part in part["type"]?.stringValue.map { TLSFragment.quicTypes.union(ServerNode.endpointTypes).contains($0.lowercased()) } == true }
    }

    private struct Part {
        var object: JSONValue
        var taker: CommonFingerprint.Taker
        var isXray: Bool

        func shown(_ chosen: String?) -> String {
            guard !isXray else {
                let settings = CommonFingerprint.apply(chosen, toXray: object).at("streamSettings", taker == .reality ? "realitySettings" : "tlsSettings")
                return settings?["fingerprint"]?.stringValue.flatMap { $0.isEmpty ? nil : $0.lowercased() } ?? "chrome"
            }
            let tls = CommonFingerprint.apply(chosen, to: object)["tls"].map(ConfigBuilder.Carried.realityFingerprint)
            return tls?.at("utls", "enabled")?.boolValue == true ? tls?.at("utls", "fingerprint")?.stringValue?.lowercased() ?? "chrome" : ""
        }
    }

    private var fingerprintParts: [Part] {
        let node = XrayBacked.promoted(self)
        guard node.type == XrayBacked.type else {
            return ([node.outbound] + node.members).compactMap { object in CommonFingerprint.taker(object).map { Part(object: object, taker: $0, isXray: false) } }
        }
        return (node.outbound.at("xray", "outbounds")?.arrayValue ?? []).compactMap { object in CommonFingerprint.taker(xray: object).map { Part(object: object, taker: $0, isXray: true) } }
    }
}
