import TunnelCore
import UIKit

/// All the servers in a floating menu (4.1, the rule's «Сервер»; 5.0 beta 8, a network's own as well): each subscription folds
/// open, the owner's own servers are under «Серверы», and what is chosen is said under the name.
enum ServerMenu {
    /// `but`: left out.
    static func children(chosen: RuleGroup.ServerKey?, but: RuleGroup.ServerKey? = nil, _ choose: @escaping (RuleGroup.ServerKey) -> Void) -> [UIMenuElement] {
        let library = App.shared.library
        func actions(_ subscription: Subscription) -> [UIAction] {
            let labels = App.shared.store.labels(for: subscription)
            return subscription.nodes.compactMap { node in
                let key = RuleGroup.ServerKey(subscription: subscription.id, server: node.id)
                return key == but ? nil : UIAction(title: labels[node.id]?.text ?? node.name, state: key == chosen ? .on : .off) { _ in choose(key) }
            }
        }
        let groups = library.subscriptions.filter { !$0.isStandalone }.compactMap { subscription -> UIMenu? in
            let servers = actions(subscription)
            guard !servers.isEmpty else { return nil }
            let menu = UIMenu(title: subscription.name, children: servers)
            menu.subtitle = chosen.flatMap { $0.subscription == subscription.id ? title($0) : nil }
            return menu
        }
        let own = library.subscriptions.filter(\.isStandalone), servers = own.flatMap(actions)
        guard !servers.isEmpty else { return groups }
        let menu = UIMenu(title: L("Серверы"), children: servers)
        menu.subtitle = chosen.flatMap { key in own.contains { $0.id == key.subscription } ? title(key) : nil }
        return groups + [menu]
    }

    /// The name of a server as the lists show it; nil once its subscription has it no more.
    static func title(_ key: RuleGroup.ServerKey) -> String? {
        guard let subscription = App.shared.library.subscription(key.subscription), let node = subscription.node(key.server) else { return nil }
        return App.shared.store.label(of: node, in: subscription).text
    }
}
