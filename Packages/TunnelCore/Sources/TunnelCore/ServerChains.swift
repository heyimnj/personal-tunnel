import Foundation

/// 5.0 beta 8 (the owner, 30.12): «Цепочка серверов», with a first server for each one, and none unless it is set:
/// iPhone → the first server → the server itself → the site. The server does not see the iPhone's address, and the first one
/// does not see the sites.
///
/// There are never more than two: what the first server goes through when it is used by itself is not looked at here, so a
/// chain never leads back to itself.
public struct ServerChains: Codable, Equatable, Sendable {
    public typealias Key = RuleGroup.ServerKey

    public struct Link: Codable, Equatable, Hashable, Sendable {
        public var server: Key
        public var first: Key
    }

    public private(set) var links: [Link] = []

    public init() {}

    public var isEmpty: Bool { links.isEmpty }

    /// The servers that go through another one.
    public var servers: Set<Key> { Set(links.map(\.server)) }

    /// Takes away the chains of servers their owner has deleted. One whose first server is gone stays, and does not hold.
    public mutating func forget(_ gone: (Key) -> Bool) { links.removeAll { gone($0.server) } }

    /// What stands before the server. It cannot be the server itself.
    public subscript(server: Key) -> Key? {
        get { links.first { $0.server == server }?.first }
        set {
            links.removeAll { $0.server == server }
            if let newValue, newValue != server { links.append(Link(server: server, first: newValue)) }
        }
    }

    /// Why nothing can go by a server with a chain. It never goes without the first one instead: that would show the server
    /// the iPhone's address.
    public enum Problem: String, Codable, Sendable {
        /// The first server is in its subscription no more.
        case gone
        /// No configuration can be made of the first one.
        case broken
        /// The server is run by Xray-core, which dials it by itself.
        case unfit

        public func error(_ server: String) -> ImportError {
            switch self {
            case .gone: return ImportError(CoreText.f("«%@» идёт через первый сервер цепочки, а его больше нет. Откройте «Редактировать» у «%@» и выберите другой первый сервер или уберите его.", server, server))
            case .broken: return ImportError(CoreText.f("«%@» идёт через первый сервер цепочки, а его настройки повреждены. Откройте «Редактировать» у «%@» и выберите другой первый сервер или уберите его.", server, server))
            case .unfit: return ImportError(CoreText.f("«%@» работает через Xray-core и не может идти через другой сервер. Откройте «Редактировать» у «%@» и уберите первый сервер.", server, server))
            }
        }
    }

    /// One of them as a configuration takes it (`TunnelOptions.chains`).
    public struct Chain: Codable, Equatable, Sendable {
        /// The tag the server has there.
        public var server: String
        /// The first one with all it is made of, itself at the start, under tags of their own (`tag`): the same server may be
        /// in use beside it, and go another way.
        public var first: [ServerNode] = []
        public var problem: Problem?
    }

    private static let mark = "first:"

    static func tag(_ key: Key) -> String { mark + "\(key.subscription):" + key.server }

    /// Whether a tag is that of a first server, or of something it is made of.
    public static func isFirst(_ tag: String) -> Bool { tag.hasPrefix(mark) }

    /// Which server such a tag stands for; nil for any other tag.
    public static func key(ofTag tag: String) -> Key? { isFirst(tag) ? RuleServers.key(ofTag: tag, mark: mark) : nil }
}

public extension Subscription {
    /// Whether another server can stand before this one.
    func takesFirst(_ node: ServerNode) -> Bool {
        !ConfigBuilder.tunnelSubscription(self, selected: node.id, options: TunnelOptions()).nodes.contains { XrayBacked.promoted($0).type == XrayBacked.type }
    }
}

public extension Library {
    /// `options` with the chains of the servers of `subscription`, and of those the rules name, in them. `selected`: only what
    /// the tunnel runs when that server is the chosen one.
    func chained(_ options: TunnelOptions, on subscription: Subscription, selected: String? = nil, by chains: ServerChains) -> TunnelOptions {
        guard !chains.isEmpty else { return options }
        var options = options
        options.chains = []
        let running = selected.map { Set(ConfigBuilder.tunnelSubscription(subscription, selected: $0, options: TunnelOptions()).nodes.map(\.id)) }
        for link in chains.links {
            if link.server.subscription == subscription.id, let node = subscription.node(link.server.server), running?.contains(node.id) != false {
                options.chains.append(chain(node.id, link, of: subscription, node))
            }
            let tag = RuleServers.tag(link.server)
            if options.ruleServers.contains(where: { $0.id == tag }), let subscription = self.subscription(link.server.subscription), let node = subscription.node(link.server.server) {
                options.chains.append(chain(tag, link, of: subscription, node))
            }
        }
        return options
    }

    /// Why nothing can go by the server now; nil: its chain holds, or it has none.
    func problem(of server: ServerChains.Key, by chains: ServerChains) -> ServerChains.Problem? {
        guard let first = chains[server], let subscription = subscription(server.subscription), let node = subscription.node(server.server) else { return nil }
        return chain(node.id, .init(server: server, first: first), of: subscription, node).problem
    }

    private func chain(_ tag: String, _ link: ServerChains.Link, of subscription: Subscription, _ node: ServerNode) -> ServerChains.Chain {
        guard subscription.takesFirst(node) else { return .init(server: tag, problem: .unfit) }
        guard let first = self.subscription(link.first.subscription), first.node(link.first.server) != nil else { return .init(server: tag, problem: .gone) }
        let own = ConfigBuilder.tunnelSubscription(first, selected: link.first.server, options: TunnelOptions())
        guard (try? ConfigBuilder.build(subscription: own, selected: link.first.server, options: TunnelOptions())) != nil else { return .init(server: tag, problem: .broken) }
        let nodes = own.nodes.map { RuleServers.renamed($0, by: ServerChains.tag, subscription: first.id) }
        let id = ServerChains.tag(link.first)
        return .init(server: tag, first: nodes.filter { $0.id == id } + nodes.filter { $0.id != id })
    }
}
