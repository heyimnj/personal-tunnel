import TunnelCore
import UIKit

/// «Правила» (3.7 beta 3; 3.7 beta 6 — the owner's layout): «+» at the top right
/// asks for a name; the new rule waits at the top until it is set up on its own page
/// (its domains, through the VPN or past it, for which connections), then stands
/// under «Через VPN» or «Напрямую»; 4.1 (the owner): or under the server it sends its
/// sites through. Shared by both styles. A change reloads the core without reconnecting.
///
/// PTLab 3.41 (the mock-up the owner approved on 27.12), in the modern style: what goes past the VPN on top, then the
/// rules as one list, each with its first domain, where it leads, and in orange what keeps it from working; «+» opens
/// a new rule at once.
///
/// PTLab 3.43 (the owner): a rule is deleted on its own page only, not by a swipe in the list.
///
/// 5.0 beta 8 (the owner, 29.12): a rule may keep its sites from opening at all; and at the end of the page a site is typed
/// to see which rule takes it and where it goes. 30.12: «Режим трафика» on top puts all of it aside without changing it.
final class RulesViewController: FormViewController {
    init() {
        super.init(title: L("Правила"))
        accented = Trial.pages
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        if accented { tableView.keyboardDismissMode = .interactive }
        let add = UIBarButtonItem(image: UIImage(systemName: "plus"), primaryAction: UIAction { [weak self] _ in
            guard let self else { return }
            if self.accented { self.navigationController?.pushViewController(RuleEditorViewController(), animated: true) } else { self.askName() }
        })
        add.accessibilityLabel = L("Новое правило")
        navigationItem.rightBarButtonItem = add
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        rebuild()
        askAgain()
    }

    /// The rules as the page shows them.
    private var listed: [RuleGroup] = []

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // A domain typed on the rule's page and not confirmed is taken as that page goes, once this one is drawn.
        if accented, listed != Prefs.ruleGroups {
            rebuild()
            askAgain()
        }
    }

    private func page() -> [FormSection] {
        let changed = { [weak self] in
            App.shared.networkSettingsChanged()
            self?.askAgain()
        }
        listed = Prefs.ruleGroups
        // One without a name and domains is not a rule: its page takes it away.
        let rules = listed.filter { !$0.name.isEmpty || !$0.entries.isEmpty }
        // What the traffic's mode puts aside has nothing wrong with it.
        let mode = Prefs.trafficMode, acts = rules.map { mode == .rules || $0.target == .block }
        let states = rules.map(Self.state)
        let wrong = zip(states, acts).filter(\.1).map(\.0)
        var notes: [String] = []
        if mode != .rules, acts.contains(false) { notes.append(Lf("В режиме «%@» из правил действуют только «Заблокировать».", mode.title)) }
        if wrong.contains(.lost) {
            notes.append(L("«Сервера больше нет»: сервер правила удалён или пропал из подписки, и сайты правила не открываются. Откройте правило и выберите другой."))
        }
        if wrong.contains(.refused) {
            notes.append(L("«Не запустился»: ядро не приняло настройки этого сервера. VPN работает, но сайты правила не открываются и через основной сервер не идут. Обновите подписку или выберите другой сервер."))
        }
        if rules.isEmpty { notes.append(L("Нажмите «+» справа сверху, чтобы добавить правило, например «Яндекс Карты» с доменами yandex.ru.")) }
        notes.append(Self.orderNote)
        var rows: [FormRow] = zip(zip(rules, states), acts).map { rule, acts in
            let row = FormRow.entry(title: rule.0.shownName, note: Self.line(rule.0), value: rule.1.title, warns: rule.1.warns && acts) { [weak self] in self?.open(rule.0) }
            return acts ? row : .dimmed(locked: false, row)
        }
        if rows.isEmpty { rows = [.dimmed(locked: false, .value(title: L("Пока нет правил"), detail: { "" }))] }
        let russia = FormRow.symbol("arrow.triangle.branch", .toggle(title: L("Российские сайты"), get: { Prefs.bypassRussia }, set: { Prefs.bypassRussia = $0; changed() }))
        return [
            FormSection(modeRows { changed() }),
            FormSection(L("Мимо VPN"), [
                mode == .rules ? russia : .dimmed(locked: false, russia),
                .note(NetworkSettingsViewController.bypassNote),
                .symbol("wifi.router", .toggle(title: L("Локальная сеть"), get: { Prefs.localNetwork }, set: { Prefs.localNetwork = $0; changed() })),
                .note(NetworkSettingsViewController.localNote),
            ]),
            FormSection(L("Мои правила"), footer: notes.joined(separator: "\n\n"), rows),
        ] + (App.shared.library.activeSubscription == nil ? [] : [check])
    }

    /// 5.0 beta 8 (the owner, 30.12): «Режим трафика»; «По правилам» unless another one is chosen.
    private func modeRows(_ changed: @escaping () -> Void) -> [FormRow] {
        [
            .symbol(TrafficMode.sign, .picker(title: L("Режим трафика"), options: TrafficMode.allCases.map { ($0.rawValue, $0.title) },
                                                   get: { Prefs.trafficMode.rawValue }, set: { value in
                                                       App.shared.networks.mode = TrafficMode(rawValue: value) ?? .rules
                                                       changed()
                                                   })),
            .note(L("«По правилам» — как обычно: что идёт мимо VPN, решают правила и переключатели на этой странице. «Всё через VPN» — через сервер подключения идут все сайты, даже российские и из правил «Напрямую». «Всё напрямую» — VPN включён, но сайты открываются мимо него, с вашим настоящим IP-адресом. Реклама и сайты из правил «Заблокировать» блокируются в любом режиме.")),
        ]
    }

    // MARK: «Проверка»

    private enum Told {
        case nothing
        /// Longer than a moment: its address is being looked for.
        case waiting
        case wrong
        case answer(RuleCheck.Answer)

        var isShown: Bool { if case .nothing = self { return false }; return true }
    }

    private var asked = ""
    private var told = Told.nothing
    /// The last question; the answer to an earlier one is not wanted any more.
    private var question = 0

    private var check: FormSection {
        var rows: [FormRow] = [.asker(placeholder: L("Сайт или адрес"), keyboard: .URL, text: { [weak self] in self?.asked ?? "" },
                                      ask: { [weak self] in self?.ask($0) }, cleared: { [weak self] in
                                          self?.question += 1
                                          self?.asked = ""
                                          self?.show(.nothing)
                                      })]
        switch told {
        case .nothing: break
        case .waiting: rows.append(.entry(title: asked, note: L("Проверяется…"), value: "", warns: false, action: nil))
        case .wrong: rows.append(.entry(title: asked, note: L("Это не домен и не IP-адрес"), value: "", warns: false, action: nil))
        case let .answer(answer): rows.append(row(answer))
        }
        var footer = L("Покажет, какое правило сработает для сайта и куда он пойдёт.")
        if App.shared.tunnel.state.value != .connected { footer += " " + L("Пока VPN выключен, проверяется только имя сайта, без его IP-адреса.") }
        return FormSection(L("Проверка сайта"), footer: footer, rows)
    }

    private func ask(_ typed: String) {
        asked = typed
        question += 1
        let now = question
        guard let site = RuleInput.normalize(typed) else { return show(.wrong) }
        asked = site
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            if let self, self.question == now, !self.answered { self.show(.waiting) }
        }
        answered = false
        RuleCheck.ask(site) { [weak self] answer in
            guard let self, self.question == now else { return }
            self.answered = true
            self.show(answer.map(Told.answer) ?? .nothing)
        }
    }

    private var answered = true

    /// The rules have changed: the answer on the page is about how it is now.
    private func askAgain() { if case .answer = told { ask(asked) } }

    private func show(_ next: Told) {
        let was = told.isShown, section = sections.count - 1
        told = next
        let path = IndexPath(row: 1, section: section)
        switch (was, next.isShown) {
        case (false, true): rebuild(insertingRowsAt: [path])
        case (true, false): rebuild(removingRowAt: path)
        case (true, true): rebuild(reloadingRowAt: path)
        case (false, false): return
        }
        guard next.isShown, isViewLoaded, tableView.numberOfSections > section, tableView.numberOfRows(inSection: section) > 1 else { return }
        tableView.scrollToRow(at: path, at: .none, animated: true)
    }

    private func row(_ answer: RuleCheck.Answer) -> FormRow {
        var value: String, warns = false
        switch answer.check.way {
        case .vpn: value = L("Через VPN")
        case .direct: value = L("Напрямую")
        case .blocked: value = L("Заблокировано")
        case let .server(key): value = RuleEditorViewController.serverTitle(key) ?? L("Другой сервер")
        }
        // The rule's own server is gone, or the core refused it: as the list says.
        if let rule = answer.rule {
            let state = Self.state(rule)
            if state.warns { (value, warns) = (state.title, true) }
        }
        var notes: [String] = []
        if let mode = answer.mode { notes.append(Lf("Режим «%@»", mode.title)) } else { switch answer.check.reason {
        case let .rule(entry): notes.append(Lf("Правило «%@»: %@", answer.rule?.shownName ?? entry.value, entry.value))
        case .ads: notes.append(L("Блокировка рекламы"))
        case .encryptedDNS: notes.append(L("Не пускать в обход блокировки"))
        case .localNetwork: notes.append(L("Локальная сеть"))
        case .russia: notes.append(L("Российские сайты"))
        case .subscription: notes.append(L("Адрес подписки: всегда через VPN"))
        case .ipv6: notes.append(L("IPv6 внутри VPN не работает"))
        case .none: if answer.idle == nil { notes.append(answer.check.way == .direct ? L("В этой сети без VPN") : L("Ни одно правило не сработало")) }
        } }
        if let idle = answer.idle { notes.append(Lf("Правило «%@» сейчас не действует", idle.shownName)) }
        if answer.unknown { notes.append(L("Адрес сайта не найден")) }
        return .entry(title: answer.site, note: notes.joined(separator: " · "), value: value, warns: warns, action: lead(answer))
    }

    /// Where the row leads: to what took the site.
    private func lead(_ answer: RuleCheck.Answer) -> (() -> Void)? {
        if let rule = answer.rule ?? answer.idle { return { [weak self] in self?.open(rule) } }
        switch answer.check.reason {
        case .ads, .encryptedDNS: return { [weak self] in self?.navigationController?.pushViewController(AdBlockViewController(), animated: true) }
        default: return nil
        }
    }

    /// Where a rule leads, or what keeps it from working.
    private enum State: Equatable {
        case unset, lost, refused
        case leads(String)

        var warns: Bool { if case .leads = self { return false }; return true }
        var title: String {
            switch self {
            case .unset: return L("Не настроено")
            case .lost: return L("Сервера больше нет")
            case .refused: return L("Не запустился")
            case let .leads(way): return way
            }
        }
    }

    private static func state(_ rule: RuleGroup) -> State {
        guard let target = rule.target, !rule.entries.isEmpty, rule.scope.picked.map({ !$0.subscriptions.isEmpty || !$0.servers.isEmpty }) ?? true else { return .unset }
        switch target {
        case .direct: return .leads(L("Напрямую"))
        case .block: return .leads(L("Заблокировано"))
        case .proxy: break
        }
        guard let via = rule.via else { return .leads(L("Через VPN")) }
        guard let name = RuleEditorViewController.serverTitle(via) else { return .lost }
        return App.shared.refusedServers.contains(via) ? .refused : .leads(name)
    }

    /// «yandex.ru и ещё 2 · только 2 подписки».
    private static func line(_ rule: RuleGroup) -> String {
        let line = rule.entries.first.map { rule.entries.count > 1 ? Lf("%@ и ещё %@", $0, "\(rule.entries.count - 1)") : $0 } ?? L("нет доменов")
        guard let (ids, keys) = rule.scope.picked else { return line }
        if ids.isEmpty, keys.isEmpty { return line + " · " + L("ничего не выбрано") }
        // The only one chosen, by its name.
        let one = ids.count == 1 && keys.isEmpty ? App.shared.library.subscription(ids[0])?.name
            : ids.isEmpty && keys.count == 1 ? RuleEditorViewController.serverTitle(keys[0]) : nil
        return line + " · " + Lf("только %@", one ?? RuleEditorViewController.scopeTitle(rule.scope))
    }

    override func build() -> [FormSection] {
        if accented { return page() }
        let rules = Prefs.ruleGroups
        func rows(_ list: [RuleGroup]) -> [FormRow] {
            list.map { rule in
                .card(title: rule.shownName, detail: Self.summary(rule)) { [weak self] in self?.open(rule) }
            }
        }
        let fresh = rules.filter { $0.target == nil }
        let proxy = rules.filter { $0.target == .proxy && $0.via == nil }
        let direct = rules.filter { $0.target == .direct }
        let blocked = rules.filter { $0.target == .block }
        var sections = [FormSection(modeRows { App.shared.networkSettingsChanged() })]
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
        if !blocked.isEmpty {
            sections.append(FormSection(L("Заблокировано"), footer: L("Сайты этих правил не открываются, пока включён VPN."), rows(blocked)))
        }
        sections.append(FormSection(footer: Self.orderNote, []))
        return sections
    }

    private static var orderNote: String {
        L("Свои правила важнее встроенных и блокировки рекламы: домен из правила она не трогает. Из двух правил действует более точное: music.yandex.ru важнее yandex.ru. Изменения применяются сразу, без переподключения.")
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

    private func open(_ rule: RuleGroup) {
        navigationController?.pushViewController(RuleEditorViewController(rule.id), animated: true)
    }
}

extension RuleGroup {
    /// PTLab 3.41: a rule may have domains and no name.
    var shownName: String { name.isEmpty ? L("Без названия") : name }
}

/// One rule: its name, where it goes, its domains, which connections it is for.
final class RuleEditorViewController: FormViewController {
    private let ruleID: String
    /// PTLab 3.41: a new rule waits here, and stands first in the list once it has a name or a domain; one left with
    /// neither is a rule no more.
    private var draft: RuleGroup?
    /// 4.1: «Другой сервер» is picked and the server itself not yet; the rule goes the way
    /// it went until it is.
    private var awaitsServer = false
    private static let otherServer = "server"

    init(_ id: String) {
        ruleID = id
        super.init(title: Prefs.ruleGroups.first { $0.id == id }.map { $0.name.isEmpty ? L("Новое правило") : $0.name } ?? L("Правило"))
        accented = Trial.pages
    }

    /// «+» (PTLab 3.41).
    convenience init() {
        let fresh = RuleGroup(name: "")
        self.init(fresh.id)
        draft = fresh
        title = L("Новое правило")
    }

    private var rule: RuleGroup? { Prefs.ruleGroups.first { $0.id == ruleID } ?? draft }

    override func viewDidLoad() {
        super.viewDidLoad()
        if accented { tableView.keyboardDismissMode = .interactive }
    }

    /// On its way off the screen: what is typed wrong then is dropped without a question.
    private var leaves = false

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        leaves = true
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        guard accented, let rule, rule.name.isEmpty, rule.entries.isEmpty, Prefs.ruleGroups.contains(where: { $0.id == ruleID }) else { return }
        draft = rule
        Prefs.ruleGroups = Prefs.ruleGroups.filter { $0.id != ruleID }
        App.shared.networkSettingsChanged()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        leaves = false
        rebuild()
    }

    /// Writes the rule; `apply`: the core reloads (not for the name).
    /// `rebuildPage`: false while a menu stays open (it redraws itself; the page is
    /// rebuilt when it closes).
    private func update(apply: Bool = true, rebuildPage: Bool = true, _ change: (inout RuleGroup) -> Void) {
        var rules = Prefs.ruleGroups
        if let index = rules.firstIndex(where: { $0.id == ruleID }) {
            change(&rules[index])
            Prefs.ruleGroups = rules
        } else if var fresh = draft {
            change(&fresh)
            draft = fresh
            if !fresh.name.isEmpty || !fresh.entries.isEmpty { Prefs.ruleGroups = [fresh] + rules }
        } else {
            return
        }
        if apply { App.shared.networkSettingsChanged() }
        if rebuildPage { rebuild() }
    }

    /// Where the rule leads and for which connections.
    private func ways(_ rule: RuleGroup) -> [FormRow] {
        // 3.7 beta 7 (the owner): where and for which connections — floating menus that
        // open from the value, not lists on the page.
        var targets: [(value: String, title: String)] = [(RoutingRule.Target.proxy.rawValue, L("Через VPN")), (Self.otherServer, L("Другой сервер")),
                                                         (RoutingRule.Target.direct.rawValue, L("Напрямую")), (RoutingRule.Target.block.rawValue, L("Заблокировать"))]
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
        return ways
    }

    /// PTLab 3.41, by the mock-up the owner approved (27.12): each domain with its ✕, new ones typed in the list itself.
    private func page(_ rule: RuleGroup) -> [FormSection] {
        var domains: [FormRow] = rule.entries.map { entry in
            .crossed(title: entry) { [weak self] in self?.update(rebuildPage: false) { $0.entries.removeAll { $0 == entry } } }
        }
        domains.append(.adder(placeholder: L("Добавить домены"), keyboard: .URL) { [weak self] typed in self?.take(typed) ?? false })
        return [
            FormSection([
                .field(title: L("Название"), placeholder: L("Яндекс Карты"), get: { [weak self] in self?.rule?.name ?? "" }, set: { [weak self] typed in
                    let name = typed.trimmingCharacters(in: .whitespacesAndNewlines)
                    self?.title = name.isEmpty ? L("Новое правило") : name
                    self?.update(apply: false, rebuildPage: false) { $0.name = name }
                }, keyboard: .default),
            ]),
            FormSection(L("Домены"), footer: L("Домен включает поддомены: ozon.ru — это и www.ozon.ru. Можно указать IP-адрес или подсеть (10.0.0.0/8). Несколько — через пробел или запятую."), domains),
            FormSection(L("Куда и когда"), footer: Self.wayNote(rule, awaitsServer: awaitsServer), ways(rule)),
            FormSection([.button(title: L("Удалить правило"), destructive: true) { [weak self] in self?.confirmDelete() }]),
        ]
    }

    /// The domains typed in the list; false: not taken, they stay in the field to be put right.
    private func take(_ text: String) -> Bool {
        switch RuleInput.parse(text) {
        case let .failure(failure):
            if !leaves { refuse(failure) }
            return false
        case let .success(entries):
            let before = rule?.entries ?? []
            var fresh: [String] = []
            for entry in entries where !before.contains(entry) && !fresh.contains(entry) { fresh.append(entry) }
            update(rebuildPage: false) { $0.entries += fresh }
            rebuild(insertingRowsAt: fresh.indices.map { IndexPath(row: before.count + $0, section: 1) })
            Haptics.result(true)
            return true
        }
    }

    private func refuse(_ failure: RuleInput.Failure) {
        let alert = UIAlertController(title: L("Не добавлено"), message: failure.title, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .cancel))
        present(alert, animated: true)
    }

    override func build() -> [FormSection] {
        guard let rule else { return [] }
        if accented { return page(rule) }
        let ways = self.ways(rule)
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
        if rule.target == .block { return L("Сайты из правила не открываются, пока включён VPN.") + "\n\n" + scopeNote(rule.scope) }
        guard rule.target == .proxy, let via = rule.via else { return scopeNote(rule.scope) }
        if App.shared.refusedServers.contains(via) { return RulesViewController.refusedNote + "\n\n" + scopeNote(rule.scope) }
        return L("Сайты из правила идут через этот сервер, остальные — через сервер подключения. Если этот сервер не отвечает, сайты из правила не открываются: ваш адрес не сменится незаметно.")
            + "\n\n" + scopeNote(rule.scope)
    }

    /// The name of a rule's server as the lists show it; nil once its subscription has it no more.
    static func serverTitle(_ key: RuleGroup.ServerKey) -> String? { ServerMenu.title(key) }

    static func scopeNote(_ scope: RuleGroup.Scope) -> String {
        scope.picked == nil ? L("Правило действует при любом подключении.")
            : L("Правило действует, только когда VPN подключён к выбранной подписке или серверу.")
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
        let current = rule?.via
        func choose(_ key: RuleGroup.ServerKey) {
            awaitsServer = false
            update(apply: false, rebuildPage: false) { $0.target = .proxy; $0.via = key }
            refresh()
            DispatchQueue.main.async { App.shared.networkSettingsChanged() }
            // The note of «Куда» follows once the menu is gone.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.rebuild() }
        }
        let taken = RuleGroup.servers(Prefs.ruleGroups.filter { $0.id != ruleID }).compactMap { key in
            Self.serverTitle(key).map { UIAction(title: $0, state: key == current ? .on : .off) { _ in choose(key) } }
        }
        guard taken.count < RuleServers.limit else {
            return UIMenu(children: [UIMenu(title: Lf("Серверов в правилах может быть не больше %@", "\(RuleServers.limit)"), options: .displayInline, children: taken)])
        }
        return UIMenu(children: ServerMenu.children(chosen: current, choose))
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
            refuse(failure)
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
        guard Prefs.ruleGroups.contains(where: { $0.id == ruleID }) else {
            // Nothing in it yet.
            navigationController?.popViewController(animated: true)
            return
        }
        let alert = UIAlertController(title: nil, message: Lf("Удалить правило «%@»?", rule?.shownName ?? ""), preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: L("Отмена"), style: .cancel))
        alert.addAction(UIAlertAction(title: L("Удалить"), style: .destructive) { [weak self] _ in
            guard let self else { return }
            self.draft = nil
            Prefs.ruleGroups = Prefs.ruleGroups.filter { $0.id != self.ruleID }
            App.shared.networkSettingsChanged()
            self.navigationController?.popViewController(animated: true)
        })
        present(alert, animated: true)
    }
}
