import Foundation

/// 5.0 beta 8 (the owner, 30.12): «Режим трафика». By default the rules and the built-in lists decide what goes through the
/// VPN. The other two put them aside for as long as one likes, and nothing in them has to be changed for it.
public enum TrafficMode: String, Codable, CaseIterable, Sendable {
    case rules
    /// Everything through the server in use.
    case vpn
    /// Everything past it, with the real address, as with the VPN off.
    case direct
}

public extension RoutingRule {
    /// What a rule comes to in a mode of the traffic. An exception from what is blocked is a rule too: it stays, and only
    /// where it leads is another.
    func following(_ mode: TrafficMode) -> RoutingRule {
        mode == .rules || target == .block ? self : RoutingRule(value, mode == .vpn ? .proxy : .direct)
    }
}

public extension TunnelOptions {
    /// These options in a mode of the traffic. What blocks goes on blocking in each of them — ads, and the owner's own rules —
    /// and an exception from the ads stays one; the local network has a switch of its own.
    func following(_ mode: TrafficMode) -> TunnelOptions {
        guard mode != .rules else { return self }
        var options = self
        options.rules = rules.map { $0.following(mode) }
        options.ruleServers = []
        options.bypassRussia = false
        options.direct = mode == .direct
        if mode == .direct {
            options.subscriptionHosts = []
            options.standbys = []
        }
        return options
    }
}
