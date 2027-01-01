import TunnelCore
import UIKit

/// What a server's form holds beside the server itself. Each has its own, and none unless one is chosen; neither is in the
/// subscription, so an update leaves both as they are.
///
/// «Цепочка» (5.0 beta 8, the owner, 30.12): which server stands before this one. The choice is tried at once, before it is
/// saved: how long the whole way takes, or which of the two does not answer.
///
/// «Отпечаток» (5.0 beta 9, the owner, 31.12): the browser the TLS connections to this server begin like.
final class ServerOwnForm {
    typealias Key = ServerChains.Key

    private let server: Key
    private var first: Key?
    private var fingerprint: String?
    /// What came of the first server's choice; nil: it is being tried.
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
        fingerprint = Prefs.ownFingerprints[server]
    }

    deinit { task?.cancel() }

    private var subscription: Subscription? { App.shared.library.subscription(server.subscription) }

    /// This server's chain alone, as it would be saved.
    private var chains: ServerChains {
        var chains = ServerChains()
        chains[server] = first
        return chains
    }

    // MARK: «Отпечаток»

    /// The row, and what is said under it. Nil: no connection to the server begins with TLS over TCP.
    func fingerprintRow() -> (row: FormRow, note: String)? {
        guard let node = edited() ?? subscription?.node(server.server) else { return nil }
        let choices = node.fingerprintChoices
        guard !choices.isEmpty else { return nil }
        let inXray = node.runsInXray
        func name(_ fingerprint: String) -> String { ServerEditorViewController.fingerprintTitle(fingerprint, inXray: inXray) }
        // What the server has without a choice: its own, or the common one.
        let usual = node.fingerprints(with: Prefs.tlsFingerprint)
        let byDefault = usual.count == 1 ? Lf("По умолчанию (%@)", name(usual[0])) : L("По умолчанию")
        let row = FormRow.symbol("hand.raised", .picker(
            title: L("Отпечаток"), options: [("", byDefault)] + choices.map { ($0, name($0)) },
            get: { [weak self] in
                guard let chosen = self?.fingerprint else { return "" }
                // Chosen before the server became a REALITY one, say: what comes of it.
                return choices.contains(chosen) ? chosen : node.fingerprints(with: chosen).first ?? ""
            },
            set: { [weak self] value in
                guard let self else { return }
                self.fingerprint = value.isEmpty ? nil : value
                // The menu closes into its row first.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in self?.measure() }
            }))
        var note = [node.isGroup ? L("Отпечаток — на какой браузер похоже начало соединения с серверами группы.") : L("Отпечаток — на какой браузер похоже начало соединения с сервером.")]
        if node.hasReality {
            note.append(choices.count < ServerDraft.fingerprints.count ? L("REALITY понимает только Chrome, Firefox и Safari.")
                : L("Серверы REALITY понимают только Chrome, Firefox и Safari: при другом выборе они остаются на Chrome."))
        }
        if node.hasPartsWithoutFingerprint { note.append(L("На Hysteria 2, TUIC и WireGuard не действует.")) }
        switch (Prefs.tlsFingerprint != nil, subscription?.url != nil) {
        case (true, true): note.append(L("Выбор сильнее общего отпечатка из настроек и остаётся после обновления подписки."))
        case (true, false): note.append(L("Выбор сильнее общего отпечатка из настроек."))
        case (false, true): note.append(L("Выбор остаётся после обновления подписки."))
        case (false, false): break
        }
        return (row, note.joined(separator: " "))
    }

    /// The same as a section of its own, where the page has no «TLS».
    func fingerprintSection() -> FormSection? { fingerprintRow().map { FormSection("TLS", footer: $0.note, [$0.row]) } }

    // MARK: «Цепочка»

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

    private var name: String { first.map { ServerMenu.title($0) ?? L("Удалён") } ?? L("Нет") }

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
        let fingerprint = fingerprint
        task = Task { @MainActor [weak self] in
            let result = await LatencyService.measure(node, of: subscription, behind: first, fingerprint: fingerprint)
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
    func save(edited: Bool) { App.shared.set(first: first, fingerprint: fingerprint, of: server.server, in: server.subscription, edited: edited) }
}
