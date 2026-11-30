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
            list.map { rule in .item(title: rule.name, detail: Self.summary(rule)) { [weak self] in self?.open(rule) } }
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
        switch rule.scope {
        case .all: break
        case .subscriptions: parts.append(L("выбранные подписки"))
        case .servers: parts.append(L("выбранные серверы"))
        }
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
    private func update(apply: Bool = true, _ change: (inout RuleGroup) -> Void) {
        var rules = Prefs.ruleGroups
        guard let index = rules.firstIndex(where: { $0.id == ruleID }) else { return }
        change(&rules[index])
        Prefs.ruleGroups = rules
        if apply { App.shared.networkSettingsChanged() }
        rebuild()
    }

    override func build() -> [FormSection] {
        guard let rule else { return [] }
        let subscriptions = App.shared.library.subscriptions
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
            FormSection(L("Куда"), footer: rule.target == nil ? L("Пока не выбрано, правило не действует.") : nil, [
                .check(title: L("Через VPN"), selected: { [weak self] in self?.rule?.target == .proxy }, action: { [weak self] in self?.update { $0.target = .proxy } }),
                .check(title: L("Напрямую"), selected: { [weak self] in self?.rule?.target == .direct }, action: { [weak self] in self?.update { $0.target = .direct } }),
            ]),
        ]
        var domains: [FormRow] = rule.entries.map { entry in .button(title: entry, destructive: false) { [weak self] in self?.confirmRemove(entry) } }
        domains.append(.button(title: L("Добавить домены"), destructive: false) { [weak self] in self?.askEntries() })
        sections.append(FormSection(L("Домены"), footer: L("Домен включает поддомены: ozon.ru — это и www.ozon.ru. Можно указать IP-адрес или подсеть (10.0.0.0/8). Несколько — через пробел или запятую. Нажмите на домен, чтобы убрать его."), domains))

        var scope: [FormRow] = [
            .check(title: L("Ко всем подключениям"), selected: { [weak self] in self?.rule?.scope == .all }, action: { [weak self] in self?.update { $0.scope = .all } }),
            .check(title: L("К выбранным подпискам"), selected: { [weak self] in if case .subscriptions? = self?.rule?.scope { return true } else { return false } },
                   action: { [weak self] in self?.update { if case .subscriptions = $0.scope {} else { $0.scope = .subscriptions([]) } } }),
            .check(title: L("К выбранным серверам"), selected: { [weak self] in if case .servers? = self?.rule?.scope { return true } else { return false } },
                   action: { [weak self] in self?.update { if case .servers = $0.scope {} else { $0.scope = .servers([]) } } }),
        ]
        var scopeNote = L("Правило действует, только когда VPN подключён к выбранному. С «Автовыбором» правило для серверов действует, если выбранный сервер есть в подключённой подписке.")
        switch rule.scope {
        case .all:
            scopeNote = L("Правило действует при любом подключении.")
        case let .subscriptions(ids):
            sections.append(FormSection(L("Применять"), footer: nil, scope))
            scope = subscriptions.map { subscription in
                .check(title: subscription.name, selected: { ids.contains(subscription.id) }, action: { [weak self] in
                    self?.update { rule in
                        guard case var .subscriptions(list) = rule.scope else { return }
                        if let at = list.firstIndex(of: subscription.id) { list.remove(at: at) } else { list.append(subscription.id) }
                        rule.scope = .subscriptions(list)
                    }
                })
            }
            if scope.isEmpty { scope = [.value(title: L("Нет подписок"), detail: { "" })] }
            sections.append(FormSection(L("Подписки"), footer: scopeNote, scope))
        case let .servers(keys):
            sections.append(FormSection(L("Применять"), footer: nil, scope))
            sections.append(FormSection(footer: scopeNote, [
                .item(title: L("Серверы"), detail: keys.isEmpty ? L("не выбраны") : Lf("выбрано: %@", "\(keys.count)")) { [weak self] in
                    guard let self else { return }
                    self.navigationController?.pushViewController(RuleServersViewController(self.ruleID), animated: true)
                },
            ]))
        }
        if case .all = rule.scope { sections.append(FormSection(L("Применять"), footer: scopeNote, scope)) }
        sections.append(FormSection([.button(title: L("Удалить правило"), destructive: true) { [weak self] in self?.confirmDelete() }]))
        return sections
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

/// The servers a rule is for, subscription by subscription.
final class RuleServersViewController: FormViewController {
    private let ruleID: String

    init(_ id: String) {
        ruleID = id
        super.init(title: L("Серверы"))
    }

    private var keys: [RuleGroup.ServerKey] {
        guard case let .servers(keys) = Prefs.ruleGroups.first(where: { $0.id == ruleID })?.scope else { return [] }
        return keys
    }

    override func build() -> [FormSection] {
        let library = App.shared.library
        let sections = library.subscriptions.map { subscription in
            FormSection(subscription.name, subscription.nodes.map { node in
                let key = RuleGroup.ServerKey(subscription: subscription.id, server: node.id)
                return FormRow.check(title: App.shared.store.label(of: node, in: subscription).text,
                                     selected: { [weak self] in self?.keys.contains(key) ?? false },
                                     action: { [weak self] in self?.toggle(key) })
            })
        }
        return sections.isEmpty ? [FormSection([.value(title: L("Нет серверов"), detail: { "" })])] : sections
    }

    private func toggle(_ key: RuleGroup.ServerKey) {
        var rules = Prefs.ruleGroups
        guard let index = rules.firstIndex(where: { $0.id == ruleID }), case var .servers(list) = rules[index].scope else { return }
        if let at = list.firstIndex(of: key) { list.remove(at: at) } else { list.append(key) }
        rules[index].scope = .servers(list)
        Prefs.ruleGroups = rules
        App.shared.networkSettingsChanged()
    }
}
