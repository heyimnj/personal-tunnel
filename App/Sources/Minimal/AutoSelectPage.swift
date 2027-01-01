import TunnelCore
import UIKit

/// «Автовыбор сервера» in the settings (PTLab 3.43, the owner, 29.12): which servers take part, when one gives way to
/// another, and how they are tested (that was on «Подключение»). It is turned on in the servers' panel.
/// PTLab 3.44 (the owner): opened from that panel it looks as the panel does, on its background with its solid cards, and
/// the way servers are tested is left to the settings.
final class AutoSelectViewController: FormViewController {
    private let inPanel: Bool

    init(inPanel: Bool = false) {
        self.inPanel = inPanel
        super.init(title: L("Автовыбор сервера"))
        accented = true
    }

    override func viewDidLoad() {
        (tableView as? FormTableView)?.plain = inPanel
        super.viewDidLoad()
        // Under the system's own bar there, as the panel's other pages.
        if inPanel { veilTop() }
        App.shared.store.library.observe(self, fireNow: false) { [weak self] _ in self?.rebuild() }
        App.shared.auto.changed.observe(self) { [weak self] in
            // A switch on this page has moved by itself already.
            guard let self, !self.choosing else { return }
            self.rebuild()
        }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        // Back from a subscription's servers.
        rebuild()
    }

    private var choosing = false

    private func change(_ change: (inout AutoChoice) -> Void) {
        choosing = true
        change(&App.shared.auto.choice)
        choosing = false
        rebuild()
    }

    /// Whether the page shows how often a faster one is looked for; nil: not yet built.
    private var isTimed: Bool?
    private var isMoving = false

    /// PTLab 3.46: that row slides in under «Ещё и когда есть быстрее», and out.
    override func rebuild() {
        // A marked row asks for it once more as it is tapped: nothing has changed since.
        guard !isMoving else { return }
        guard let isTimed, isTimed != (App.shared.auto.choice.switching == .faster),
              let section = sections.firstIndex(where: { $0.rows.contains(where: \.isMark) }) else { return super.rebuild() }
        isMoving = true
        DispatchQueue.main.async { [weak self] in self?.isMoving = false }
        rebuild(markedIn: section)
    }

    override func build() -> [FormSection] {
        let auto = App.shared.auto, subscriptions = auto.subscriptions
        var choice = auto.choice
        // As it is once the picking on the page of its servers is over.
        for subscription in subscriptions { choice.settle(subscription) }

        var sections = [FormSection([.note(L("VPN сам выбирает самый быстрый из участвующих серверов и меняет его, когда нужно.") + " " + L("Включается в панели серверов."))])]

        func taking(_ subscription: Subscription, _ symbol: String) -> FormRow {
            .symbol(symbol, .toggle(title: subscription.name, get: { choice.part(of: subscription.id).isOn }, set: { [weak self] on in
                self?.change { $0.set(on, for: subscription.id) }
            }))
        }
        let provided = subscriptions.filter { !$0.isOwnServer }, own = subscriptions.filter(\.isOwnServer)
        for (index, subscription) in provided.enumerated() {
            var rows = [taking(subscription, "folder")]
            let part = choice.part(of: subscription.id), all = subscription.nodes.count
            if all > 1 {
                let picked = subscription.nodes.reduce(0) { $0 + (part.picks($1.id) ? 1 : 0) }
                let servers = FormRow.symbol("server.rack", .item(title: L("Серверы"), detail: picked == all ? "\(all)" : Lf("%@ из %@", "\(picked)", "\(all)")) { [weak self] in
                    guard let self else { return }
                    self.navigationController?.pushViewController(AutoServersViewController(subscription, inPanel: self.inPanel), animated: true)
                })
                rows.append(part.isOn ? servers : .dimmed(locked: false, servers))
            }
            sections.append(index == 0 ? FormSection(L("Участвуют"), rows) : FormSection(rows))
        }
        if !own.isEmpty { sections.append(FormSection(L("Свои серверы"), own.map { taking($0, "server.rack") })) }

        let faster = choice.switching == .faster
        isTimed = faster
        func way(_ title: String, _ value: AutoChoice.Switching) -> FormRow {
            .check(title: title, selected: { choice.switching == value }) { [weak self] in
                guard choice.switching != value else { return }
                Haptics.selection()
                self?.change { $0.switching = value }
            }
        }
        var ways = [way(L("Когда не отвечает"), .failure), way(L("Ещё и когда есть быстрее"), .faster)]
        if faster {
            // PTLab 3.46 (the owner, 01.01.2027).
            ways += [
                .picker(title: L("Интервал проверки"), options: AutoChoice.intervals.map { ("\($0)", NetworkSettingsViewController.time($0)) },
                        get: { "\(choice.interval)" }, set: { [weak self] chosen in self?.change { $0.interval = Int(chosen) ?? AutoChoice.usualInterval } }),
                .note(L("Как часто VPN ищет сервер быстрее. Пока через него почти ничего не идёт, например ночью, не ищет. Чем реже, тем меньше расход батареи.")),
            ]
        }
        sections.append(FormSection(L("Когда менять сервер"), footer: faster
            ? L("VPN переходит и тогда, когда другой участвующий сервер быстрее хотя бы на 30 % и на 50 мс: сравнивает их раз в выбранное время, после пинга, при смене сети и когда свой стал вдвое медленнее. IP-адрес при этом меняется чаще. Работает и при закрытом приложении: тогда — среди 10 лучших по последнему пингу.")
            : L("VPN держится за свой сервер, пока тот отвечает, и после нового подключения тоже. Перестал отвечать — переходит на самый быстрый из остальных. Работает и при закрытом приложении: тогда — среди 10 лучших по последнему пингу."), ways))
        if !inPanel { sections.append(NetworkSettingsViewController.pingSection) }
        return sections
    }
}

/// The servers of a subscription that take part in «Автовыбор»: hundreds of them, so with a search, and all or none at a tap.
final class AutoServersViewController: UITableViewController, UITextFieldDelegate {
    private let id: Int64
    private var nodes: [ServerNode] = []
    private var shown: [ServerNode] = []
    private var labels: [String: ServerLabels.Label] = [:]
    private var query = ""
    private let search = UISearchTextField()
    private lazy var head = makeHead()
    private var pills = UIView()
    private var wallpaper: UIImageView?
    /// As the page it was opened from (`AutoSelectViewController`).
    private let inPanel: Bool

    init(_ subscription: Subscription, inPanel: Bool = false) {
        id = subscription.id
        self.inPanel = inPanel
        super.init(style: .insetGrouped)
        title = subscription.name
        read(subscription)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    override func loadView() {
        let table = FormTableView.page()
        table.plain = inPanel
        tableView = table
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        veilTop(dressed: true)
        tableView.backgroundColor = Theme.background
        InnerLook.background(tableView, holder: &wallpaper)
        if InnerLook.on { tableView.separatorStyle = .none }
        view.tintColor = Theme.accentInk
        tableView.keyboardDismissMode = .onDrag
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "server")
        tableView.contentInset.top = -25
        App.shared.store.library.observe(self, fireNow: false) { [weak self] _ in self?.updated() }
        App.shared.latency.changed.observe(self, fireNow: false) { [weak self] keys in self?.tested(keys) }
    }

    /// The picking is over: none left is a subscription that takes no part, all of them the whole of it.
    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        guard isMovingFromParent || navigationController?.isBeingDismissed ?? true, let subscription = App.shared.library.subscription(id) else { return }
        App.shared.auto.choice.settle(subscription)
    }

    private func read(_ subscription: Subscription) {
        let labels = App.shared.store.labels(for: subscription)
        self.labels = labels
        // As in the panel: the pinned first.
        nodes = Prefs.arrangement.sorted(subscription.nodes, key: { Arrangement.server(subscription.id, $0.id) }, name: { labels[$0.id]?.text ?? $0.name })
        filter()
    }

    private func filter() {
        let needle = query.lowercased()
        shown = needle.isEmpty ? nodes : nodes.filter { name($0).lowercased().contains(needle) || $0.name.lowercased().contains(needle) }
    }

    private func name(_ node: ServerNode) -> String { labels[node.id]?.text ?? node.name }

    private func updated() {
        guard let subscription = App.shared.library.subscription(id) else {
            navigationController?.popViewController(animated: true)
            return
        }
        guard subscription.nodes.map(\.id) != nodes.map(\.id) else { return }
        read(subscription)
        tableView.reloadData()
    }

    private func tested(_ keys: Set<String>) {
        for path in tableView.indexPathsForVisibleRows ?? [] where path.section == 1 && path.row < shown.count {
            guard keys.contains(LatencyService.key(id, shown[path.row].id)), let cell = tableView.cellForRow(at: path) else { continue }
            fill(cell, shown[path.row])
        }
    }

    // MARK: The search, all, none

    private func makeHead() -> UITableViewCell {
        search.placeholder = L("Поиск")
        search.font = Theme.font(.body)
        search.returnKeyType = .done
        search.autocorrectionType = .no
        search.autocapitalizationType = .none
        search.clearButtonMode = .whileEditing
        search.borderStyle = .none
        search.backgroundColor = inPanel ? SurfaceView.card : InnerLook.card
        search.leftView?.tintColor = .secondaryLabel
        search.layer.cornerRadius = 22
        search.layer.cornerCurve = .continuous
        search.clipsToBounds = true
        search.delegate = self
        search.addAction(UIAction { [weak self] _ in self?.searched() }, for: .editingChanged)
        search.translatesAutoresizingMaskIntoConstraints = false
        pills.translatesAutoresizingMaskIntoConstraints = false
        let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
        cell.backgroundColor = .clear
        cell.selectionStyle = .none
        cell.contentView.addSubview(search)
        cell.contentView.addSubview(pills)
        NSLayoutConstraint.activate([
            search.topAnchor.constraint(equalTo: cell.contentView.topAnchor), search.heightAnchor.constraint(equalToConstant: 44),
            search.leadingAnchor.constraint(equalTo: cell.contentView.leadingAnchor), search.trailingAnchor.constraint(equalTo: cell.contentView.trailingAnchor),
            pills.topAnchor.constraint(equalTo: search.bottomAnchor, constant: 10), pills.heightAnchor.constraint(equalToConstant: InfoLook.actionsHeight(tall: false)),
            pills.leadingAnchor.constraint(equalTo: cell.contentView.leadingAnchor), pills.trailingAnchor.constraint(equalTo: cell.contentView.trailingAnchor),
            pills.bottomAnchor.constraint(equalTo: cell.contentView.bottomAnchor),
        ])
        showPills()
        return cell
    }

    private func showPills() {
        let found = !query.isEmpty
        pills.subviews.forEach { $0.removeFromSuperview() }
        let row = InfoLook.actions([
            InfoLook.Action(symbol: "checkmark.circle", title: found ? L("Отметить эти") : L("Отметить все")) { [weak self] in self?.pickAll(true) },
            InfoLook.Action(symbol: "circle", title: found ? L("Снять эти") : L("Снять все")) { [weak self] in self?.pickAll(false) },
        ], tall: false)
        pills.addSubview(row)
        row.pin(to: pills)
    }

    private func searched() {
        let next = (search.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard next != query else { return }
        let turned = next.isEmpty != query.isEmpty
        query = next
        filter()
        if turned { showPills() }
        // The field itself stays, and what is typed in it.
        UIView.performWithoutAnimation { tableView.reloadSections(IndexSet(integer: 1), with: .none) }
    }

    func textFieldShouldReturn(_ field: UITextField) -> Bool {
        field.resignFirstResponder()
        return true
    }

    // MARK: Picking

    private var part: AutoChoice.Part { App.shared.auto.choice.part(of: id) }

    private func pickAll(_ on: Bool) {
        if query.isEmpty {
            App.shared.auto.choice.pickAll(on, in: id)
        } else {
            App.shared.auto.choice.pick(on, shown.map(\.id), in: id)
        }
        let part = part
        for path in tableView.indexPathsForVisibleRows ?? [] where path.section == 1 && path.row < shown.count {
            if let cell = tableView.cellForRow(at: path) { mark(cell, part.picks(shown[path.row].id)) }
        }
        showCount()
    }

    private var countText: String {
        let part = part
        return Lf("Участвуют: %@ из %@", "\(nodes.reduce(0) { $0 + (part.picks($1.id) ? 1 : 0) })", "\(nodes.count)")
    }

    private func showCount() {
        guard let header = tableView.headerView(forSection: 1), var content = header.contentConfiguration as? UIListContentConfiguration else { return }
        content.text = countText
        header.contentConfiguration = content
        let note = noteText
        guard let footer = tableView.footerView(forSection: 1), var below = footer.contentConfiguration as? UIListContentConfiguration, below.text != note else { return }
        below.text = note
        footer.contentConfiguration = below
    }

    /// What an update of the subscription brings.
    private var noteText: String {
        part.whole ? L("Новые серверы, которые добавит провайдер, будут участвовать сами.") : L("Новые серверы, которые добавит провайдер, участвовать не будут, пока вы их не отметите.")
    }

    // MARK: Table

    override func numberOfSections(in _: UITableView) -> Int { 2 }
    override func tableView(_: UITableView, numberOfRowsInSection section: Int) -> Int { section == 0 ? 1 : shown.count }

    override func tableView(_: UITableView, viewForHeaderInSection section: Int) -> UIView? {
        section == 1 ? FormViewController.caption(shown.isEmpty ? L("Ничего не найдено") : countText, .groupedHeader()) : nil
    }

    override func tableView(_: UITableView, viewForFooterInSection section: Int) -> UIView? {
        section == 1 && !shown.isEmpty ? FormViewController.caption(noteText, .groupedFooter()) : nil
    }

    override func tableView(_ tableView: UITableView, willDisplay cell: UITableViewCell, forRowAt indexPath: IndexPath) {
        InnerLook.dress(cell, at: indexPath, in: tableView)
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        guard indexPath.section == 1 else { return head }
        let cell = tableView.dequeueReusableCell(withIdentifier: "server", for: indexPath)
        cell.backgroundColor = FormViewController.cellColor
        fill(cell, shown[indexPath.row])
        mark(cell, part.picks(shown[indexPath.row].id))
        return cell
    }

    private func fill(_ cell: UITableViewCell, _ node: ServerNode) {
        var content = UIListContentConfiguration.subtitleCell()
        content.text = [Theme.flag(labels[node.id]?.countryCode), name(node)].compactMap { $0 }.joined(separator: " ")
        content.textProperties.font = Theme.font(17)
        content.textProperties.color = Theme.text
        content.textProperties.numberOfLines = 1
        var detail = node.facts.badges
        if let delay = App.shared.latency.entry(id, node.id)?.result.milliseconds { detail.append("\(delay) ms") }
        content.secondaryText = detail.isEmpty ? nil : detail.joined(separator: " · ")
        content.secondaryTextProperties.font = Theme.font(12)
        content.secondaryTextProperties.color = .secondaryLabel
        cell.contentConfiguration = content
    }

    private static let ticked = UIImage(systemName: "checkmark.circle.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 21, weight: .medium))
    private static let empty = UIImage(systemName: "circle", withConfiguration: UIImage.SymbolConfiguration(pointSize: 21, weight: .regular))

    private func mark(_ cell: UITableViewCell, _ on: Bool) {
        let tick = cell.accessoryView as? UIImageView ?? UIImageView()
        tick.image = on ? Self.ticked : Self.empty
        tick.tintColor = on ? Theme.accentInk : .tertiaryLabel
        tick.sizeToFit()
        if cell.accessoryView !== tick { cell.accessoryView = tick }
        cell.accessibilityTraits = on ? [.button, .selected] : .button
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard indexPath.section == 1, indexPath.row < shown.count else { return }
        let server = shown[indexPath.row].id, on = !part.picks(server)
        Haptics.selection()
        App.shared.auto.choice.pick(on, [server], in: id)
        if let cell = tableView.cellForRow(at: indexPath) { mark(cell, on) }
        showCount()
    }
}
