import Foundation
import TunnelCore

/// «Проверка» in the rules (5.0 beta 8, the owner, 29.12): which rule takes a site and where the site goes, by the very
/// configuration the tunnel runs. Only when asked; nothing of it is kept.
enum RuleCheck {
    struct Answer {
        let site: String
        let check: SiteCheck
        /// The owner's rule that takes it.
        let rule: RuleGroup?
        /// A rule that has the site and does not act now: not set up, for other connections, or put aside by the mode.
        let idle: RuleGroup?
        /// 5.0 beta 8: the traffic's mode that decided it, whatever the rules say.
        let mode: TrafficMode?
        /// The site's address was asked for, and there is none.
        let unknown: Bool
    }

    /// No answer without a server: there is no configuration then.
    static func ask(_ site: String, _ done: @escaping (Answer?) -> Void) {
        let store = App.shared.store
        guard let subscription = store.library.value.activeSubscription, let made = try? store.makeActiveConfig() else { return done(nil) }
        let groups = Prefs.ruleGroups, selected = store.library.value.selectedNodeID(in: subscription), servers = subscription.nodes.map(\.id)
        let mode = Prefs.trafficMode
        func answer(_ addresses: [String]?) {
            DispatchQueue.global(qos: .userInitiated).async {
                let known = (addresses ?? []).filter { $0 != "0.0.0.0" && $0 != "::" }
                let check = SiteCheck(site, addresses: known, in: made.config, rules: made.rules) { list, domain, addresses in
                    ConfigBuilder.RuleSet.files[list].map { RuleLists.has($0, domain, addresses) } ?? false
                }
                let holding = groups.filter { $0.entries.contains { SiteCheck.takes($0, site, addresses: known) } }
                func acts(_ group: RuleGroup) -> [RoutingRule] {
                    RuleGroup.flatten([group], subscription: subscription.id, selected: selected, servers: servers)
                }
                // In the other modes only what blocks is a rule of the owner's still.
                func isAside(_ group: RuleGroup) -> Bool { acts(group).isEmpty || mode != .rules && group.target != .block }
                var rule: RuleGroup?, decided: TrafficMode?
                switch check.reason {
                case let .rule(entry):
                    rule = holding.first { !isAside($0) && acts($0).contains(entry) }
                    if rule == nil, mode != .rules { decided = mode }
                case .none: if mode != .rules { decided = mode }
                default: break
                }
                let result = Answer(site: site, check: check, rule: rule, idle: rule == nil ? holding.first(where: isAside) : nil, mode: decided,
                                    unknown: addresses?.isEmpty ?? false)
                DispatchQueue.main.async { done(result) }
            }
        }
        // Past the VPN the name would be seen by the network the iPhone is on: with it off only the name is checked.
        guard App.shared.tunnel.state.value == .connected, !RuleInput.isAddress(site) else { return answer(nil) }
        RuleLists.addresses(of: site) { answer($0) }
    }
}
