import TunnelCore
import UIKit

/// «Правила» (3.7 beta 3; 3.7 beta 6 — the owner's layout): «+» at the top right
/// asks for a name; the new rule waits at the top until it is set up on its own page
/// (its domains, through the VPN or past it, for which connections), then stands
/// under «Через VPN» or «Напрямую». Shared by both styles. A change reloads the core
/// without reconnecting.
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
                .item(title: rule.name, detail: Self.summary(rule), delete: { [weak self] in self?.delete(rule) }) { [weak self] in self?.open(rule) }
            }
        }
        let fresh = rules.filter { $0.target == nil }
        let proxy = rules.filter { $0.target == .proxy }
        let direct = rules.filter { $0.target == .direct }
        var sections: [FormSection] = []
        if rules.isEmpty {
            sections.append(FormSection(footer: L("Нажмите «+» справа сверху, чтобы добавить правило: например, «Яндекс Карты» с доменами yandex.ru и yandex.net."), [
                .value(title: L("Пока нет правил"), detail: { "" }),
            ]))
        }
        if !fresh.isEmpty {
            sections.append(FormSection(L("Новые"), footer: L("Нажмите на правило, чтобы добавить домены и выбрать, куда оно ведёт. Пока это не выбрано, правило не действует."), rows(fresh)))
        }
        if !proxy.isEmpty {
            sections.append(FormSection(L("Через VPN"), footer: L("Всегда через VPN, даже если сайт в списке обхода российских сайтов."), rows(proxy)))
        }
        if !direct.isEmpty {
            sections.append(FormSection(L("Напрямую"), footer: L("Мимо VPN, с вашим настоящим IP."), rows(direct)))
        }
        sections.append(FormSection(footer: L("Свои правила важнее встроенных и блокировки рекламы: домен из правила не блокируется. Из двух правил действует более точное: music.yandex.ru важнее yandex.ru. Изменения применяются сразу, без переподключения."), []))
        return sections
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

    /// 3.7 (the owner): a swipe from the right deletes a rule without opening it.
    private func delete(_ rule: RuleGroup) {
        Prefs.ruleGroups = Prefs.ruleGroups.filter { $0.id != rule.id }
        App.shared.networkSettingsChanged()
        rebuild()
    }

    private func open(_ rule: RuleGroup) {
        navigationController?.pushViewController(RuleEditorViewController(rule.id), animated: true)
    }
}

/// One rule: its name, where it goes, its domains, which connections it is for.
final class RuleEditorViewController: FormViewController {
    private let ruleID: String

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
        var targets: [(value: String, title: String)] = [(RoutingRule.Target.proxy.rawValue, L("Через VPN")), (RoutingRule.Target.direct.rawValue, L("Напрямую"))]
        if rule.target == nil { targets.insert(("", L("Не выбрано")), at: 0) }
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
            FormSection(footer: rule.target == nil ? L("Пока не выбрано, куда, правило не действует.") : Self.scopeNote(rule.scope), [
                .picker(title: L("Куда"), options: targets, get: { [weak self] in self?.rule?.target?.rawValue ?? "" }, set: { [weak self] value in
                    guard let target = RoutingRule.Target(rawValue: value) else { return }
                    self?.update { $0.target = target }
                }),
                .item(title: L("Применять"), detail: Self.scopeTitle(rule.scope)) { [weak self] in self?.pickScope() },
            ]),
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

    static func scopeNote(_ scope: RuleGroup.Scope) -> String {
        scope.picked == nil ? L("Правило действует при любом подключении.")
            : L("Правило действует, только когда VPN подключён к выбранной подписке или серверу. С «Автовыбором» правило для серверов действует, если выбранный сервер есть в подключённой подписке.")
    }

    /// 3.7: «Применять» in our own popover from the row.
    private func pickScope() {
        guard let rule else { return }
        let picker = RuleScopePicker(scope: rule.scope, change: { [weak self] scope in
            self?.update(rebuildPage: false) { $0.scope = scope }
        }, done: { [weak self] in self?.rebuild() })
        if let popover = picker.popoverPresentationController {
            let anchor: UIView = tappedCell ?? view
            popover.sourceView = anchor
            popover.sourceRect = CGRect(x: anchor.bounds.maxX - 60, y: 0, width: 40, height: anchor.bounds.height)
            popover.permittedArrowDirections = [.up, .down]
        }
        present(picker, animated: true)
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

/// 3.7 (the owner, after 3.7 beta 7's system menu): «Применять» in a popover of our
/// own, opening from the row (glass on iOS 26). A subscription folds open and shut
/// only by its name; ticking the whole subscription or its servers keeps everything
/// as it is, so several are picked in a row. A tap outside closes it.
final class RuleScopePicker: UITableViewController, UIPopoverPresentationControllerDelegate {
    private enum Row {
        case all
        case subscription(Subscription)
        case whole(Subscription)
        case server(Subscription, ServerNode)
    }

    private var scope: RuleGroup.Scope
    private let change: (RuleGroup.Scope) -> Void
    private let done: () -> Void
    private var expanded: Set<Int64> = []
    private var sectionsRows: [(title: String?, rows: [Row])] = []

    init(scope: RuleGroup.Scope, change: @escaping (RuleGroup.Scope) -> Void, done: @escaping () -> Void) {
        self.scope = scope
        self.change = change
        self.done = done
        super.init(style: .insetGrouped)
        // Subscriptions with chosen servers open folded out.
        let keys = scope.picked?.servers ?? []
        expanded = Set(keys.map(\.subscription))
        modalPresentationStyle = .popover
        popoverPresentationController?.delegate = self
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    func adaptivePresentationStyle(for _: UIPresentationController, traitCollection _: UITraitCollection) -> UIModalPresentationStyle { .none }

    override func viewDidLoad() {
        super.viewDidLoad()
        tableView.backgroundColor = .clear
        tableView.sectionHeaderTopPadding = 6
        tableView.rowHeight = 46
        reload(animated: false)
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        done()
    }

    private var ids: [Int64] { scope.picked?.subscriptions ?? [] }
    private var keys: [RuleGroup.ServerKey] { scope.picked?.servers ?? [] }

    private func reload(animated: Bool) {
        let library = App.shared.library
        // 1.x's empty subscriptions are left out; one-server entries are the owner's own servers.
        let subscriptions = library.subscriptions.filter { !$0.nodes.isEmpty && !$0.isStandalone }
        let own = library.subscriptions.filter { $0.isStandalone }
        var rows: [Row] = []
        for subscription in subscriptions {
            rows.append(.subscription(subscription))
            if expanded.contains(subscription.id) {
                rows.append(.whole(subscription))
                rows += subscription.nodes.map { .server(subscription, $0) }
            }
        }
        sectionsRows = [(nil, [.all])]
        if !rows.isEmpty { sectionsRows.append((L("Подписки"), rows)) }
        if !own.isEmpty { sectionsRows.append((L("Серверы"), own.flatMap { subscription in subscription.nodes.map { Row.server(subscription, $0) } })) }
        if animated {
            UIView.transition(with: tableView, duration: 0.18, options: .transitionCrossDissolve) { self.tableView.reloadData() }
        } else {
            tableView.reloadData()
        }
        tableView.layoutIfNeeded()
        preferredContentSize = CGSize(width: 320, height: min(max(tableView.contentSize.height, 120), 470))
    }

    override func numberOfSections(in _: UITableView) -> Int { sectionsRows.count }
    override func tableView(_: UITableView, numberOfRowsInSection section: Int) -> Int { sectionsRows[section].rows.count }
    override func tableView(_: UITableView, titleForHeaderInSection section: Int) -> String? { sectionsRows[section].title }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
        cell.backgroundColor = UIColor.label.withAlphaComponent(0.05)
        var content = cell.defaultContentConfiguration()
        content.textProperties.font = Theme.font(16)
        content.textProperties.numberOfLines = 1
        let tick = UIImageView(image: UIImage(systemName: "checkmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: 14, weight: .semibold)))
        tick.tintColor = Theme.accent
        switch sectionsRows[indexPath.section].rows[indexPath.row] {
        case .all:
            content.text = L("Ко всем подключениям")
            content.image = UIImage(systemName: "globe")
            if scope.picked == nil { cell.accessoryView = tick }
        case let .subscription(subscription):
            content.text = subscription.name
            content.textProperties.font = Theme.font(16, .semibold)
            let chosen = keys.filter { $0.subscription == subscription.id }.count
            if ids.contains(subscription.id) {
                content.secondaryText = L("Вся подписка")
            } else if chosen > 0 {
                content.secondaryText = Format.plural(chosen, L("сервер"), L("сервера"), L("серверов"))
            }
            content.secondaryTextProperties.color = Theme.accent
            content.secondaryTextProperties.font = Theme.font(12, .medium)
            let chevron = UIImageView(image: UIImage(systemName: expanded.contains(subscription.id) ? "chevron.up" : "chevron.down",
                                                     withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold)))
            chevron.tintColor = .secondaryLabel
            cell.accessoryView = chevron
        case let .whole(subscription):
            content.text = L("Вся подписка")
            cell.indentationLevel = 1
            if ids.contains(subscription.id) { cell.accessoryView = tick }
        case let .server(subscription, node):
            content.text = App.shared.store.label(of: node, in: subscription).text
            if !subscription.isStandalone { cell.indentationLevel = 1 }
            if keys.contains(RuleGroup.ServerKey(subscription: subscription.id, server: node.id)) { cell.accessoryView = tick }
        }
        cell.indentationWidth = 18
        if cell.indentationLevel > 0 { content.directionalLayoutMargins.leading += 18 }
        cell.contentConfiguration = content
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: false)
        Haptics.tap()
        var (ids, keys) = scope.picked ?? ([], [])
        switch sectionsRows[indexPath.section].rows[indexPath.row] {
        case .all:
            scope = .all
            change(scope)
            dismiss(animated: true)
            return
        case let .subscription(subscription):
            // Only folds open or shut.
            if expanded.contains(subscription.id) { expanded.remove(subscription.id) } else { expanded.insert(subscription.id) }
            reload(animated: true)
            return
        case let .whole(subscription):
            if let at = ids.firstIndex(of: subscription.id) { ids.remove(at: at) } else { ids.append(subscription.id) }
        case let .server(subscription, node):
            let key = RuleGroup.ServerKey(subscription: subscription.id, server: node.id)
            if let at = keys.firstIndex(of: key) { keys.remove(at: at) } else { keys.append(key) }
        }
        scope = .chosen(subscriptions: ids, servers: keys)
        change(scope)
        // Everything stays where it is: only the marks change.
        tableView.reloadData()
    }
}
