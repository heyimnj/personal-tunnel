import TunnelCore
import UIKit

/// «Цепочка» in a server's form (5.0 beta 8, the owner, 30.12): which server stands before this one. Each has its own, and
/// none unless one is chosen. The choice is tried at once, before it is saved: how long the whole way takes, or which of the
/// two does not answer.
final class ServerChainForm {
    typealias Key = ServerChains.Key

    private let server: Key
    private var first: Key?
    /// What came of the choice; nil: it is being tried.
    private var tried: LatencyService.Way?
    private var task: Task<Void, Never>?
    private weak var page: FormViewController?
    /// The server as the form has it now; nil: what is typed is no server yet.
    private let edited: () -> ServerNode?

    init(_ server: Key, in page: FormViewController, edited: @escaping () -> ServerNode?) {
        self.server = server
        self.page = page
        self.edited = edited
        first = Prefs.chains[server]
    }

    deinit { task?.cancel() }

    private var subscription: Subscription? { App.shared.library.subscription(server.subscription) }

    /// This server's chain alone, as it would be saved.
    private var chains: ServerChains {
        var chains = ServerChains()
        chains[server] = first
        return chains
    }

    // MARK: On the page

    static var title: String { L("Цепочка") }

    func section() -> FormSection {
        let about = L("iPhone → первый сервер → этот сервер → сайт. Этот сервер не видит ваш IP-адрес, а первый — какие сайты вы открываете. Задержка больше, а трафик считается у обоих.")
        let takes = subscription.flatMap { subscription in subscription.node(server.server).map(subscription.takesFirst) } ?? false
        guard first != nil || takes else {
            return FormSection(Self.title, footer: L("Этот сервер работает через Xray-core, и поставить перед ним другой нельзя."), [
                .dimmed(locked: true, .symbol("link", .value(title: L("Первый сервер"), detail: { L("Нет") }))),
            ])
        }
        var rows: [FormRow] = [.symbol("link", .menu(title: L("Первый сервер"), value: { [weak self] in self?.name ?? "" },
                                                     menu: { [weak self] refresh in self?.menu(refresh, takes: takes) ?? UIMenu() }))]
        var footer = about
        switch App.shared.library.problem(of: server, by: chains) {
        case .gone?: footer = L("Первого сервера больше нет в подписках, и без него этот не подключается. Выберите другой или «Нет».")
        case .broken?: footer = L("Настройки первого сервера повреждены, и без него этот не подключается. Выберите другой или «Нет».")
        case .unfit?: footer = L("Этот сервер работает через Xray-core, и поставить перед ним другой нельзя. Выберите «Нет».")
        case nil: if first != nil { rows.append(row) }
        }
        return FormSection(Self.title, footer: footer, rows)
    }

    private var name: String { first.map { ServerMenu.title($0) ?? L("Сервера больше нет") } ?? L("Нет") }

    private var row: FormRow {
        let title = L("Через оба сервера")
        switch tried {
        case nil: return .entry(title: title, note: L("Проверяется…"), value: "", warns: false, action: nil)
        case let .delay(delay)?: return .pressed(.entry(title: title, note: L("Отвечает"), value: "\(delay) ms", warns: false, action: nil)) { [weak self] in self?.measure() }
        case let .silent(why)?:
            return .pressed(.entry(title: title, note: why, value: L("Не отвечает"), warns: true, action: nil)) { [weak self] in self?.measure() }
        }
    }

    private func menu(_ refresh: @escaping () -> Void, takes: Bool) -> UIMenu {
        func choose(_ key: Key?) {
            let was = first
            first = key
            refresh()
            guard key != was else { return measure() }
            tried = nil
            task?.cancel()
            // The menu closes into its row first.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                guard let self, self.first == key else { return }
                self.page?.rebuild()
                self.measure()
            }
        }
        let none = UIMenu(options: .displayInline, children: [UIAction(title: L("Нет"), state: first == nil ? .on : .off) { _ in choose(nil) }])
        guard takes else { return UIMenu(children: [none]) }
        return UIMenu(children: [none] + ServerMenu.children(chosen: first, but: server) { choose($0) })
    }

    // MARK: The whole way

    /// The page is there: one that was saved earlier is tried as well.
    func measure() {
        task?.cancel()
        guard let first, let subscription, let node = edited() ?? subscription.node(server.server), App.shared.library.problem(of: server, by: chains) == nil else { return }
        show(nil)
        task = Task { @MainActor [weak self] in
            let result = await LatencyService.measure(node, of: subscription, behind: first)
            guard !Task.isCancelled, let self else { return }
            self.show(result)
        }
    }

    private func show(_ next: LatencyService.Way?) {
        guard next != tried else { return }
        tried = next
        guard let page, let section = page.sections.firstIndex(where: { $0.header == Self.title }), page.sections[section].rows.count > 1 else { return }
        page.rebuild(reloadingRowAt: IndexPath(row: 1, section: section))
    }

    // MARK: Saving

    /// `edited`: the server itself is being changed too, and that reloads the tunnel.
    func save(edited: Bool) { App.shared.chain(node: server.server, in: server.subscription, after: first, edited: edited) }
}
