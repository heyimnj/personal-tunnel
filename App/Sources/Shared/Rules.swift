import TunnelCore
import UIKit

/// «Правила» (3.7 beta 3; 3.7 beta 6 — the owner's layout): «+» at the top right
/// asks for a name; the new rule waits at the top until it is set up on its own page
/// (its domains, through the VPN or past it, for which connections), then stands
/// under «Через VPN» or «Напрямую»; 4.1 (the owner): or under the server it sends its
/// sites through. Shared by both styles. A change reloads the core without reconnecting.
final class RulesViewController: FormViewController {
    init() { super.init(title: L("Правила")) }

    override func viewDidLoad() {
        super.viewDidLoad()
        let add = UIBarButtonItem(image: UIImage(systemName: "plus"), primaryAction: UIAction { [weak self] _ in self?.askName() })
        add.accessibilityLabel = L("Новое правило")
        navigationItem.rightBarButtonItem = add
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        rebuild()
    }

    override func build() -> [FormSection] {
        let rules = Prefs.ruleGroups
        func rows(_ list: [RuleGroup]) -> [FormRow] {
            list.map { rule in
                .swipe(title: rule.name, detail: Self.summary(rule), delete: { Self.delete(rule) }) { [weak self] in self?.open(rule) }
            }
        }
        let fresh = rules.filter { $0.target == nil }
        let proxy = rules.filter { $0.target == .proxy && $0.via == nil }
        let direct = rules.filter { $0.target == .direct }
        var sections: [FormSection] = []
        if rules.isEmpty {
            // 3.8.2 (the owner: the page jumped as the last rule went — «Пока нет правил»
            // stood higher than the rule had): a heading of the same height (empty), and
            // a note as long as the one under «Новые».
            sections.append(FormSection(" ", footer: L("Нажмите «+» справа сверху, чтобы добавить правило, например «Яндекс Карты» с доменами yandex.ru."), [
                .value(title: L("Пока нет правил"), detail: { "" }),
            ]))
        }
        if !fresh.isEmpty {
            sections.append(FormSection(L("Новые"), footer: L("Нажмите на правило, чтобы добавить домены и выбрать, куда оно ведёт. Пока это не выбрано, правило не действует."), rows(fresh)))
        }
        if !proxy.isEmpty {
            sections.append(FormSection(L("Через VPN"), footer: L("Всегда через VPN, даже если сайт в списке обхода российских сайтов."), rows(proxy)))
        }
        let refused = App.shared.refusedServers
        for key in RuleGroup.servers(rules) {
            let list = rows(rules.filter { $0.target == .proxy && $0.via == key })
            if refused.contains(key), let name = RuleEditorViewController.serverTitle(key) {
                sections.append(FormSection(Lf("Сервер «%@» не запустился", name), footer: Self.refusedNote, list))
            } else if let name = RuleEditorViewController.serverTitle(key) {
                sections.append(FormSection(Lf("Через сервер «%@»", name), footer: L("Сайты этих правил идут через этот сервер, остальные — через сервер подключения."), list))
            } else {
                sections.append(FormSection(L("Сервера больше нет"), footer: L("Сервер этих правил удалён или пропал из подписки, и их сайты не открываются. Откройте правило и выберите другой."), list))
            }
        }
        if !direct.isEmpty {
            sections.append(FormSection(L("Напрямую"), footer: L("Мимо VPN, с вашим настоящим IP."), rows(direct)))
        }
        sections.append(FormSection(footer: L("Свои правила важнее встроенных и блокировки рекламы: домен из правила не блокируется. Из двух правил действует более точное: music.yandex.ru важнее yandex.ru. Изменения применяются сразу, без переподключения."), []))
        return sections
    }

    /// 5.0 beta 5: the core refused the server's settings; the VPN runs without it.
    static var refusedNote: String {
        L("Ядро не приняло настройки этого сервера. VPN работает, но сайты этих правил не открываются и через основной сервер не идут. Обновите подписку или выберите другой сервер.")
    }

    /// «доменов: 3 · выбранные подписки».
    static func summary(_ rule: RuleGroup) -> String {
        var parts = [rule.entries.isEmpty ? L("нет доменов") : Lf("доменов: %@", "\(rule.entries.count)")]
        if rule.scope.picked != nil { parts.append(RuleEditorViewController.scopeTitle(rule.scope)) }
        return parts.joined(separator: " · ")
    }

    private func askName() {
        let alert = UIAlertController(title: L("Новое правило"), message: L("Название, например «Яндекс Карты»."), preferredStyle: .alert)
        alert.addTextField { field in
            field.placeholder = L("Яндекс Карты")
            field.autocapitalizationType = .sentences
        }
        alert.addAction(UIAlertAction(title: L("Отмена"), style: .cancel))
        alert.addAction(UIAlertAction(title: L("Добавить"), style: .default) { [weak self, weak alert] _ in
            let name = (alert?.textFields?.first?.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { return }
            Prefs.ruleGroups = Prefs.ruleGroups + [RuleGroup(name: name)]
            Haptics.result(true)
            self?.rebuild()
        })
        present(alert, animated: true)
    }

    /// 3.7 (the owner): a swipe from the right deletes a rule without opening it
    /// (the list takes its row away itself).
    private static func delete(_ rule: RuleGroup) {
        Prefs.ruleGroups = Prefs.ruleGroups.filter { $0.id != rule.id }
        App.shared.networkSettingsChanged()
    }

    private func open(_ rule: RuleGroup) {
        navigationController?.pushViewController(RuleEditorViewController(rule.id), animated: true)
    }
}

/// One rule: its name, where it goes, its domains, which connections it is for.
final class RuleEditorViewController: FormViewController {
    private let ruleID: String
    /// 4.1: «Другой сервер» is picked and the server itself not yet; the rule goes the way
    /// it went until it is.
    private var awaitsServer = false
    private static let otherServer = "server"

    init(_ id: String) {
        ruleID = id
        super.init(title: Prefs.ruleGroups.first { $0.id == id }?.name ?? L("Правило"))
    }

    private var rule: RuleGroup? { Prefs.ruleGroups.first { $0.id == ruleID } }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        rebuild()
    }

    /// Writes the rule; `apply`: the core reloads (not for the name).
    /// `rebuildPage`: false while a menu stays open (it redraws itself; the page is
    /// rebuilt when it closes).
    private func update(apply: Bool = true, rebuildPage: Bool = true, _ change: (inout RuleGroup) -> Void) {
        var rules = Prefs.ruleGroups
        guard let index = rules.firstIndex(where: { $0.id == ruleID }) else { return }
        change(&rules[index])
        Prefs.ruleGroups = rules
        if apply { App.shared.networkSettingsChanged() }
        if rebuildPage { rebuild() }
    }

    override func build() -> [FormSection] {
        guard let rule else { return [] }
        // 3.7 beta 7 (the owner): where and for which connections — floating menus that
        // open from the value, not lists on the page.
        var targets: [(value: String, title: String)] = [(RoutingRule.Target.proxy.rawValue, L("Через VPN")), (Self.otherServer, L("Другой сервер")),
                                                         (RoutingRule.Target.direct.rawValue, L("Напрямую"))]
        let other = awaitsServer || (rule.target == .proxy && rule.via != nil)
        if rule.target == nil, !other { targets.insert(("", L("Не выбрано")), at: 0) }
        var ways: [FormRow] = [
            .picker(title: L("Куда"), options: targets, get: { [weak self] in other ? Self.otherServer : self?.rule?.target?.rawValue ?? "" }, set: { [weak self] value in
                guard let self else { return }
                self.awaitsServer = value == Self.otherServer && self.rule?.via == nil
                guard let target = RoutingRule.Target(rawValue: value) else { return }
                self.update { $0.target = target; $0.via = nil }
            }),
        ]
        if other {
            ways.append(.menu(title: L("Сервер"), value: { [weak self] in self?.rule?.via.map { Self.serverTitle($0) ?? L("Нет в подписках") } ?? L("Не выбран") },
                              menu: { [weak self] refresh in self?.serverMenu(refresh) ?? UIMenu() }))
        }
        ways.append(.menu(title: L("Применять"), value: { [weak self] in self.map { Self.scopeTitle($0.rule?.scope ?? .all) } ?? "" },
                          menu: { [weak self] refresh in self?.scopeMenu(refresh) ?? UIMenu() }))
        var sections: [FormSection] = [
            FormSection([
                .field(title: L("Название"), placeholder: L("Яндекс Карты"), get: { [weak self] in self?.rule?.name ?? "" }, set: { [weak self] name in
                    let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !name.isEmpty else { return }
                    self?.title = name
                    var rules = Prefs.ruleGroups
                    guard let index = rules.firstIndex(where: { $0.id == self?.ruleID }) else { return }
                    rules[index].name = name
                    Prefs.ruleGroups = rules
                }, keyboard: .default),
            ]),
            FormSection(footer: Self.wayNote(rule, awaitsServer: awaitsServer), ways),
        ]
        var domains: [FormRow] = rule.entries.map { entry in .button(title: entry, destructive: false) { [weak self] in self?.confirmRemove(entry) } }
        domains.append(.button(title: L("Добавить домены"), destructive: false) { [weak self] in self?.askEntries() })
        sections.append(FormSection(L("Домены"), footer: L("Домен включает поддомены: ozon.ru — это и www.ozon.ru. Можно указать IP-адрес или подсеть (10.0.0.0/8). Несколько — через пробел или запятую. Нажмите на домен, чтобы убрать его."), domains))
        sections.append(FormSection([.button(title: L("Удалить правило"), destructive: true) { [weak self] in self?.confirmDelete() }]))
        return sections
    }

    /// «Ко всем подключениям», «2 подписки, 1 сервер», «Ничего не выбрано».
    static func scopeTitle(_ scope: RuleGroup.Scope) -> String {
        guard let (ids, keys) = scope.picked else { return L("Ко всем подключениям") }
        var parts: [String] = []
        if !ids.isEmpty { parts.append(Format.plural(ids.count, L("подписка"), L("подписки"), L("подписок"))) }
        if !keys.isEmpty { parts.append(Format.plural(keys.count, L("сервер"), L("сервера"), L("серверов"))) }
        return parts.isEmpty ? L("Ничего не выбрано") : parts.joined(separator: ", ")
    }

    /// What the rule does as it is set now.
    private static func wayNote(_ rule: RuleGroup, awaitsServer: Bool) -> String {
        if awaitsServer { return L("Выберите сервер: до этого правило работает, как раньше.") }
        guard rule.target != nil else { return L("Пока не выбрано, куда, правило не действует.") }
        guard rule.target == .proxy, let via = rule.via else { return scopeNote(rule.scope) }
        if App.shared.refusedServers.contains(via) { return RulesViewController.refusedNote + "\n\n" + scopeNote(rule.scope) }
        return L("Сайты из правила идут через этот сервер, остальные — через сервер подключения. Если этот сервер не отвечает, сайты из правила не открываются: ваш адрес не сменится незаметно.")
            + "\n\n" + scopeNote(rule.scope)
    }

    /// The name of a rule's server as the lists show it; nil once its subscription has it no more.
    static func serverTitle(_ key: RuleGroup.ServerKey) -> String? {
        guard let subscription = App.shared.library.subscription(key.subscription), let node = subscription.node(key.server) else { return nil }
        return App.shared.store.label(of: node, in: subscription).text
    }

    static func scopeNote(_ scope: RuleGroup.Scope) -> String {
        scope.picked == nil ? L("Правило действует при любом подключении.")
            : L("Правило действует, только когда VPN подключён к выбранной подписке или серверу. С «Автовыбором» правило для серверов действует, если выбранный сервер есть в подключённой подписке.")
    }

    /// Subscriptions (those with servers; 1.x's empty ones are left out) each fold open:
    /// the whole subscription, then its servers one by one. One-server entries (the
    /// owner's own servers) are under «Серверы». A choice closes the menu (3.8.1).
    private func scopeMenu(_ refresh: @escaping () -> Void) -> UIMenu {
        let picked = rule?.scope.picked
        let ids = picked?.subscriptions ?? []
        let keys = picked?.servers ?? []
        let library = App.shared.library
        func toggle(subscription id: Int64?, server key: RuleGroup.ServerKey?) {
            // 3.8.1 (the owner): the menu closes on a choice, as before 3.7.1; the value
            // beside «Применять» follows as it closes (`refresh`).
            // 3.8.3 (the owner: no highlight on the chosen item): the tunnel's settings are
            // applied after the menu has had its frame, not in the tap itself.
            update(apply: false, rebuildPage: false) { rule in
                var (ids, keys) = rule.scope.picked ?? ([], [])
                if let id { if let at = ids.firstIndex(of: id) { ids.remove(at: at) } else { ids.append(id) } }
                if let key { if let at = keys.firstIndex(of: key) { keys.remove(at: at) } else { keys.append(key) } }
                rule.scope = .chosen(subscriptions: ids, servers: keys)
            }
            refresh()
            DispatchQueue.main.async { App.shared.networkSettingsChanged() }
        }
        func server(_ node: ServerNode, in subscription: Subscription) -> UIAction {
            let key = RuleGroup.ServerKey(subscription: subscription.id, server: node.id)
            // 3.7.1: identifiers — the open menu's marks are matched by them (`FormViewController.sync`).
            return UIAction(title: App.shared.store.label(of: node, in: subscription).text, identifier: UIAction.Identifier("pt.scope.server.\(subscription.id).\(node.id)"),
                            state: keys.contains(key) ? .on : .off) { _ in
                toggle(subscription: nil, server: key)
            }
        }
        let all = UIAction(title: L("Ко всем подключениям"), identifier: UIAction.Identifier("pt.scope.all"), state: picked == nil ? .on : .off) { [weak self] _ in
            self?.update { $0.scope = .all }
        }
        let groups = library.subscriptions.filter { !$0.nodes.isEmpty && !$0.isStandalone }.map { subscription -> UIMenu in
            let chosen = keys.filter { $0.subscription == subscription.id }.count
            let whole = UIAction(title: L("Вся подписка"), identifier: UIAction.Identifier("pt.scope.whole.\(subscription.id)"),
                                 state: ids.contains(subscription.id) ? .on : .off) { _ in
                toggle(subscription: subscription.id, server: nil)
            }
            let servers = UIMenu(title: L("Или отдельные серверы"), identifier: UIMenu.Identifier("pt.scope.servers.\(subscription.id)"), options: .displayInline, children: subscription.nodes.map { server($0, in: subscription) })
            // 3.8.2 (the owner: the circles did nothing and pushed the names right, off
            // the middle): no circle; what is chosen is said under the name.
            let menu = UIMenu(title: subscription.name, identifier: UIMenu.Identifier("pt.scope.subscription.\(subscription.id)"), children: [whole, servers])
            menu.subtitle = ids.contains(subscription.id) ? L("Вся подписка") : (chosen > 0 ? Format.plural(chosen, L("сервер"), L("сервера"), L("серверов")) : nil)
            return menu
        }
        let own = library.subscriptions.filter { $0.isStandalone }
        var children: [UIMenuElement] = [all]
        if !groups.isEmpty { children.append(UIMenu(title: L("Подписки"), identifier: UIMenu.Identifier("pt.scope.subscriptions"), options: .displayInline, children: groups)) }
        if !own.isEmpty {
            let chosen = own.filter { subscription in subscription.nodes.contains { keys.contains(RuleGroup.ServerKey(subscription: subscription.id, server: $0.id)) } }.count
            let menu = UIMenu(title: L("Серверы"), identifier: UIMenu.Identifier("pt.scope.own"), children: own.flatMap { subscription in subscription.nodes.map { server($0, in: subscription) } })
            menu.subtitle = chosen > 0 ? Format.plural(chosen, L("сервер"), L("сервера"), L("серверов")) : nil
            children.append(UIMenu(identifier: UIMenu.Identifier("pt.scope.ownGroup"), options: .displayInline, children: [menu]))
        }
        return UIMenu(children: children)
    }

    /// 4.1 (the owner): the servers a rule may go through, folded as in «Применять». When
    /// the other rules name as many as there may be (`RuleServers.limit`), only those.
    private func serverMenu(_ refresh: @escaping () -> Void) -> UIMenu {
        let library = App.shared.library
        let current = rule?.via
        func action(_ key: RuleGroup.ServerKey, _ title: String) -> UIAction {
            UIAction(title: title, state: key == current ? .on : .off) { [weak self] _ in
                self?.awaitsServer = false
                self?.update(apply: false, rebuildPage: false) { $0.target = .proxy; $0.via = key }
                refresh()
                DispatchQueue.main.async { App.shared.networkSettingsChanged() }
                // The note of «Куда» follows once the menu is gone.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self?.rebuild() }
            }
        }
        func actions(_ subscription: Subscription) -> [UIAction] {
            subscription.nodes.map { action(RuleGroup.ServerKey(subscription: subscription.id, server: $0.id), App.shared.store.label(of: $0, in: subscription).text) }
        }
        let taken = RuleGroup.servers(Prefs.ruleGroups.filter { $0.id != ruleID }).compactMap { key in Self.serverTitle(key).map { action(key, $0) } }
        guard taken.count < RuleServers.limit else {
            return UIMenu(children: [UIMenu(title: Lf("Серверов в правилах может быть не больше %@", "\(RuleServers.limit)"), options: .displayInline, children: taken)])
        }
        let groups = library.subscriptions.filter { !$0.nodes.isEmpty && !$0.isStandalone }.map { subscription -> UIMenu in
            let menu = UIMenu(title: subscription.name, children: actions(subscription))
            menu.subtitle = current.flatMap { $0.subscription == subscription.id ? Self.serverTitle($0) : nil }
            return menu
        }
        let own = library.subscriptions.filter(\.isStandalone)
        var children: [UIMenuElement] = groups
        if !own.isEmpty {
            let menu = UIMenu(title: L("Серверы"), children: own.flatMap(actions))
            menu.subtitle = current.flatMap { key in own.contains { $0.id == key.subscription } ? Self.serverTitle(key) : nil }
            children.append(menu)
        }
        return UIMenu(children: children)
    }

    private func askEntries() {
        let alert = UIAlertController(title: L("Добавить домены"), message: L("Домен, IP-адрес или подсеть."), preferredStyle: .alert)
        alert.addTextField { field in
            field.placeholder = "yandex.ru yandex.net"
            field.keyboardType = .URL
            field.autocapitalizationType = .none
            field.autocorrectionType = .no
        }
        alert.addAction(UIAlertAction(title: L("Отмена"), style: .cancel))
        alert.addAction(UIAlertAction(title: L("Добавить"), style: .default) { [weak self, weak alert] _ in
            self?.add(alert?.textFields?.first?.text ?? "")
        })
        present(alert, animated: true)
    }

    private func add(_ text: String) {
        switch RuleInput.parse(text) {
        case let .failure(failure):
            let alert = UIAlertController(title: L("Не добавлено"), message: failure.title, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "OK", style: .cancel))
            present(alert, animated: true)
        case let .success(entries):
            update { rule in rule.entries += entries.filter { !rule.entries.contains($0) } }
            Haptics.result(true)
        }
    }

    private func confirmRemove(_ entry: String) {
        let alert = UIAlertController(title: nil, message: Lf("Убрать «%@» из правила?", entry), preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: L("Отмена"), style: .cancel))
        alert.addAction(UIAlertAction(title: L("Убрать"), style: .destructive) { [weak self] _ in
            self?.update { $0.entries.removeAll { $0 == entry } }
        })
        present(alert, animated: true)
    }

    private func confirmDelete() {
        let alert = UIAlertController(title: nil, message: Lf("Удалить правило «%@»?", rule?.name ?? ""), preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: L("Отмена"), style: .cancel))
        alert.addAction(UIAlertAction(title: L("Удалить"), style: .destructive) { [weak self] _ in
            guard let self else { return }
            Prefs.ruleGroups = Prefs.ruleGroups.filter { $0.id != self.ruleID }
            App.shared.networkSettingsChanged()
            self.navigationController?.popViewController(animated: true)
        })
        present(alert, animated: true)
    }
}
