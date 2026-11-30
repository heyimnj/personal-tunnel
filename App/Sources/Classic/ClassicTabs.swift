import TunnelCore
import UIKit

/// 02 Серверы — «Все локации».
final class ClassicServersViewController: UIViewController, UITableViewDataSource, UITableViewDelegate, UISearchBarDelegate {
    private let table = UITableView(frame: .zero, style: .plain)
    private let heading = Classic.micro(L("ЛОКАЦИИ / 00"))
    private let pingButton = TapControl()
    private let pingIcon = UIImageView()
    private let pingLabel = Classic.mono(L("ПИНГ"), 12, .white, weight: .bold)
    private let pingSpinner = UIActivityIndicatorView(style: .medium)
    private let search = UITextField()
    private let filters = UIStackView(.horizontal, spacing: 22, alignment: .center, [])
    private let groupTitle = UILabel(L("Доступные серверы"), font: Classic.rounded(14, .semibold))
    private let groupKicker = Classic.micro("")
    private let groupCount = Classic.mono("00", 18, Theme.text, weight: .semibold)
    private let groupProgress = Classic.micro("")
    private var filter = 0
    private var rows: [ServerNode] = []
    private var subscription: Subscription?
    private var labels: [String: ServerLabels.Label] = [:]

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.background
        // 1.5.0 `SheetScaffold`: kicker, 24 pt title, a 36 pt dark close square.
        let close = UIImageView(image: UIImage(systemName: "xmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: 12, weight: .bold)))
        close.tintColor = Theme.accent
        close.contentMode = .center
        let closeBox = ClassicRow(close) { [weak self] in (self?.parent as? ClassicRootViewController)?.select(0) }
        closeBox.backgroundColor = Theme.panel
        closeBox.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([closeBox.widthAnchor.constraint(equalToConstant: 36), closeBox.heightAnchor.constraint(equalToConstant: 36)])
        let title = UIStackView(.horizontal, spacing: 12, alignment: .top, [
            UIStackView(.vertical, spacing: 6, alignment: .leading, [heading, Classic.text(L("Все локации"), 24, .semibold)]), UIView(), closeBox,
        ])
        pingIcon.tintColor = .white
        pingSpinner.color = .white
        pingSpinner.hidesWhenStopped = true
        let pingRow = UIStackView(.horizontal, spacing: 10, alignment: .center, [pingIcon, pingLabel])
        pingRow.isUserInteractionEnabled = false
        pingButton.pressScale = 1
        pingButton.backgroundColor = Theme.panel
        for item in [pingRow, pingSpinner] as [UIView] {
            item.translatesAutoresizingMaskIntoConstraints = false
            pingButton.addSubview(item)
        }
        NSLayoutConstraint.activate([
            pingButton.heightAnchor.constraint(equalToConstant: 46),
            pingRow.centerXAnchor.constraint(equalTo: pingButton.centerXAnchor), pingRow.centerYAnchor.constraint(equalTo: pingButton.centerYAnchor),
            pingSpinner.trailingAnchor.constraint(equalTo: pingButton.trailingAnchor, constant: -14), pingSpinner.centerYAnchor.constraint(equalTo: pingButton.centerYAnchor),
        ])
        pingButton.onTap = { [weak self] in
            Haptics.tap()
            // 3.0.5: the servers the list shows (search and filter applied), not the whole subscription.
            if App.shared.latency.progress.value.running { App.shared.latency.cancel() } else if let self, let subscription = self.subscription {
                // 3.1.1: the rows again from the field's own text, in case its last
                // change has not reached them.
                self.reload()
                App.shared.ping(nodes: self.rows.map { (subscription, $0) })
            }
        }
        search.attributedPlaceholder = NSAttributedString(string: L("Страна или город"), attributes: [.foregroundColor: Theme.text.withAlphaComponent(0.7)])
        search.font = Theme.fixed(13, .medium)
        search.autocapitalizationType = .none
        search.autocorrectionType = .no
        search.leftView = { () -> UIView in
            let glass = UIImageView(image: UIImage(systemName: "magnifyingglass", withConfiguration: UIImage.SymbolConfiguration(pointSize: 12, weight: .semibold)))
            glass.tintColor = Theme.accent
            glass.contentMode = .center
            glass.frame = CGRect(x: 0, y: 0, width: 34, height: 44)
            return glass
        }()
        search.leftViewMode = .always
        search.layer.borderWidth = 1
        search.layer.borderColor = Theme.line.cgColor
        search.clearButtonMode = .whileEditing
        search.returnKeyType = .done
        search.addAction(UIAction { [weak self] _ in self?.reload() }, for: .editingChanged)
        search.addAction(UIAction { [weak self] _ in self?.search.resignFirstResponder() }, for: .editingDidEndOnExit)
        search.heightAnchor.constraint(equalToConstant: 44).isActive = true
        let filterScroll = UIScrollView()
        filterScroll.showsHorizontalScrollIndicator = false
        filterScroll.addSubview(filters)
        filters.pin(to: filterScroll, insets: UIEdgeInsets(top: 0, left: 20, bottom: 0, right: 20))
        filters.heightAnchor.constraint(equalTo: filterScroll.heightAnchor).isActive = true
        filterScroll.heightAnchor.constraint(equalToConstant: 40).isActive = true
        let groupHeader = UIStackView(.horizontal, spacing: 8, alignment: .center, [
            UIStackView(.vertical, spacing: 2, alignment: .leading, [groupKicker, groupTitle, groupProgress]), UIView(),
            UIStackView(.vertical, spacing: 2, alignment: .trailing, [groupCount, Classic.micro(L("ЛОКАЦИЙ"))]),
        ])
        let groupBox = UIStackView(.vertical, spacing: 0, alignment: .fill, [Classic.padded(groupHeader, UIEdgeInsets(top: 11, left: 20, bottom: 11, right: 20)), Classic.rule()])
        groupBox.backgroundColor = Theme.text.withAlphaComponent(0.045)
        let header = UIStackView(.vertical, spacing: 0, alignment: .fill, [Classic.padded(title, UIEdgeInsets(top: 28, left: 20, bottom: 14, right: 20)), Classic.rule()])
        let controls = UIStackView(.vertical, spacing: 10, alignment: .fill, [pingButton, search])
        controls.isLayoutMarginsRelativeArrangement = true
        controls.layoutMargins = UIEdgeInsets(top: 14, left: 20, bottom: 0, right: 20)
        filters.spacing = 0
        let filterBox = Classic.padded(filterScroll, UIEdgeInsets(top: 5, left: 0, bottom: 0, right: 0))
        let top = UIStackView(.vertical, spacing: 0, alignment: .fill, [header, controls, filterBox])
        table.dataSource = self
        table.delegate = self
        table.backgroundColor = .clear
        table.rowHeight = UITableView.automaticDimension
        table.estimatedRowHeight = 61
        table.separatorInset = .zero
        table.keyboardDismissMode = .onDrag
        let stack = UIStackView(.vertical, spacing: 0, alignment: .fill, [top, groupBox, table])
        view.addSubview(stack)
        stack.pin(to: view)

        let app = App.shared
        app.store.library.observe(self) { [weak self] _ in self?.reload() }
        app.latency.progress.observe(self) { [weak self] in self?.show($0) }
        app.latency.changed.observe(self, fireNow: false) { [weak self] _ in self?.reload() }
        app.orderChanged.observe(self) { [weak self] in self?.reload() }
        Prefs.appearanceChanged.observe(self) { [weak self] in self?.view.backgroundColor = Theme.background; self?.reload() }
    }

    private func show(_ progress: LatencyProgress) {
        pingLabel.text = progress.running ? L("СТОП") : L("ПИНГ")
        pingIcon.image = UIImage(systemName: progress.running ? "stop.fill" : "antenna.radiowaves.left.and.right", withConfiguration: UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold))
        if progress.running { pingSpinner.startAnimating() } else { pingSpinner.stopAnimating() }
        groupProgress.text = progress.total > 0 ? Lf("ПРОВЕРЕНО %@ ИЗ %@", "\(progress.done)", "\(progress.total)") : ""
    }

    /// Rows are moving to a new order (`reload`).
    private var moving = false

    private func reload() {
        let library = App.shared.library
        subscription = library.activeSubscription
        guard let subscription else {
            rows = []
            table.reloadData()
            return
        }
        labels = App.shared.store.labels(for: subscription)
        let favorites = Prefs.favorites
        let recent = Prefs.arrangement.recent
        let limited = subscription.info.isLimited
        // 3.3 beta 3: the server the VPN is connected to rises under the pinned ones.
        let all = Prefs.arrangement.sorted(subscription.nodes, key: { Arrangement.server(subscription.id, $0.id) }, name: { self.labels[$0.id]?.text ?? $0.name },
                                           lifted: App.shared.liftedServer)
        let favoriteNodes = all.filter { favorites.contains($0.id) }
        let recentNodes = recent.compactMap { key in all.first { Arrangement.server(subscription.id, $0.id) == key } }
        let sets: [(String, [ServerNode], String)] = [
            (L("Все"), all, L("Доступные серверы")), (L("Безлимитные"), limited ? [] : all, L("Безлимитные")), (L("Лимитные"), limited ? all : [], L("Лимитные")),
            (L("Избранное"), favoriteNodes, L("Избранное")), (L("Недавние"), recentNodes, L("Недавние")),
        ]
        filters.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for (offset, set) in sets.enumerated() {
            let active = offset == filter
            var views: [UIView] = [Classic.text(set.0, 10, active ? .semibold : .medium)]
            // 1.5.0 counted the unlimited, limited and favourite servers only.
            if (1 ... 3).contains(offset) { views.append(Classic.micro(String(format: "%02d", set.1.count), active ? Theme.accent : .secondaryLabel)) }
            let label = UIStackView(.horizontal, spacing: 5, alignment: .center, views)
            let line = UIView()
            line.backgroundColor = active ? Theme.text : Theme.line.withAlphaComponent(0.55)
            let item = UIView()
            // The filter row is centre-aligned: without its own height the item
            // collapsed to the text and the underline crossed it.
            item.heightAnchor.constraint(equalToConstant: 40).isActive = true
            for view in [label, line] {
                view.translatesAutoresizingMaskIntoConstraints = false
                item.addSubview(view)
            }
            NSLayoutConstraint.activate([
                label.leadingAnchor.constraint(equalTo: item.leadingAnchor, constant: 12), label.trailingAnchor.constraint(equalTo: item.trailingAnchor, constant: -12),
                label.centerYAnchor.constraint(equalTo: item.centerYAnchor),
                line.bottomAnchor.constraint(equalTo: item.bottomAnchor), line.heightAnchor.constraint(equalToConstant: active ? 2 : 1),
                line.leadingAnchor.constraint(equalTo: item.leadingAnchor, constant: active ? 8 : 0), line.trailingAnchor.constraint(equalTo: item.trailingAnchor, constant: active ? -8 : 0),
            ])
            filters.addArrangedSubview(ClassicRow(item) { [weak self] in
                self?.filter = offset
                Haptics.selection()
                self?.reload()
            })
        }
        let needle = (search.text ?? "").lowercased()
        let previous = rows.map(\.id)
        rows = sets[filter].1.filter { needle.isEmpty || (labels[$0.id]?.text ?? $0.name).lowercased().contains(needle) || $0.name.lowercased().contains(needle) }
        heading.text = Lf("ЛОКАЦИИ / %@", "\(subscription.nodes.count)")
        groupKicker.text = "02 / " + subscription.name.uppercased()
        groupKicker.textColor = Theme.accent
        groupTitle.text = sets[filter].2
        groupCount.text = String(format: "%02d", rows.count)
        // 3.3 beta 3: the same servers in another order glide to their places.
        let next = rows.map(\.id)
        // 3.3 beta 4: the same order again while rows are moving: the move's own
        // reload at its end shows the news; reloading now cut the move short.
        if previous == next, moving { return }
        guard previous != next, previous.count == next.count, Set(previous) == Set(next), table.window != nil,
              !UIAccessibility.isReduceMotionEnabled else {
            table.reloadData()
            return
        }
        let from = Dictionary(previous.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        moving = true
        table.performBatchUpdates({
            for (index, id) in next.enumerated() {
                guard let old = from[id], old != index else { continue }
                self.table.moveRow(at: IndexPath(row: old, section: 0), to: IndexPath(row: index, section: 0))
            }
        }, completion: { [weak self] _ in
            self?.moving = false
            self?.table.reloadData()
        })
    }

    func tableView(_: UITableView, numberOfRowsInSection _: Int) -> Int { rows.count }

    func tableView(_: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
        guard let subscription else { return cell }
        let node = rows[indexPath.row]
        let selected = App.shared.library.selectedNodeID(in: subscription) == node.id
        cell.selectionStyle = .none
        let entry = App.shared.latency.entry(subscription.id, node.id)
        let failed: Bool
        if case .failed? = entry?.result { failed = true } else { failed = false }
        // 1.5.0 `DirectServerRow`: number, flag, name, protocols, limit, ping dot, star, mark.
        let high = (entry?.result.milliseconds ?? 0) > 100 || failed
        let dot = UIView()
        dot.backgroundColor = high ? Theme.danger : Theme.accent
        dot.layer.cornerRadius = 2.5
        dot.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([dot.widthAnchor.constraint(equalToConstant: 5), dot.heightAnchor.constraint(equalToConstant: 5)])
        let ping = UIStackView(.horizontal, spacing: 4, alignment: .center, [
            dot, Classic.micro(Classic.ping(entry, testing: App.shared.latency.isTesting(subscription.id, node.id)), high ? Theme.danger : Theme.text),
        ])
        ping.setContentHuggingPriority(.required, for: .horizontal)
        ping.setContentCompressionResistancePriority(.required, for: .horizontal)
        let favorite = Prefs.favorites.contains(node.id)
        let star = UIButton(type: .system)
        star.setImage(UIImage(systemName: favorite ? "star.fill" : "star", withConfiguration: UIImage.SymbolConfiguration(pointSize: 11, weight: .semibold)), for: .normal)
        star.tintColor = favorite ? Theme.accent : .secondaryLabel
        let tag = node.id
        star.addAction(UIAction { [weak self] _ in
            var next = Prefs.favorites
            if next.contains(tag) { next.remove(tag) } else { next.insert(tag) }
            Prefs.favorites = next
            Haptics.tap()
            self?.reload()
        }, for: .touchUpInside)
        NSLayoutConstraint.activate([star.widthAnchor.constraint(equalToConstant: 34), star.heightAnchor.constraint(equalToConstant: 34)])
        let mark = UIImageView(image: UIImage(systemName: selected ? "checkmark" : "chevron.right", withConfiguration: UIImage.SymbolConfiguration(pointSize: 9, weight: .bold)))
        mark.tintColor = selected ? Theme.accent : .secondaryLabel
        mark.contentMode = .center
        mark.widthAnchor.constraint(equalToConstant: 24).isActive = true
        let name = UILabel(labels[node.id]?.text ?? node.name, font: Classic.rounded(13, .semibold))
        name.adjustsFontSizeToFitWidth = true
        name.minimumScaleFactor = 0.7
        let text = UIStackView(.vertical, spacing: 3, alignment: .leading, [
            name, Classic.text(node.facts.summary, 10, .regular, .secondaryLabel),
            Classic.micro((subscription.info.isLimited ? L("Лимитный") : L("Безлимитный")).uppercased(), selected ? Theme.accent : .secondaryLabel),
        ])
        let number = Classic.micro(String(format: "%02d", indexPath.row + 1), selected ? Theme.accent : .secondaryLabel)
        number.widthAnchor.constraint(equalToConstant: 21).isActive = true
        let main = UIStackView(.horizontal, spacing: 10, alignment: .center, [number, Classic.flag(labels[node.id]?.countryCode, width: 31, height: 21), text, UIView(), ping])
        main.heightAnchor.constraint(greaterThanOrEqualToConstant: 61).isActive = true
        let row = UIStackView(.horizontal, spacing: 0, alignment: .center, [main, star, mark])
        cell.contentView.addSubview(row)
        row.pin(to: cell.contentView, insets: UIEdgeInsets(top: 0, left: 20, bottom: 0, right: 20))
        cell.backgroundColor = selected ? Theme.accent.withAlphaComponent(0.10) : .clear
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        guard let subscription else { return }
        Haptics.item()
        App.shared.select(node: rows[indexPath.row].id, in: subscription.id)
    }
}

/// 03 Управление.
final class ClassicManageViewController: ClassicPage {
    private var expanded: Set<Int64> = []
    private var query = ""

    override func viewDidLoad() {
        super.viewDidLoad()
        animatesOrder = true
        App.shared.store.library.observe(self, fireNow: false) { [weak self] _ in self?.rebuild() }
        App.shared.refreshing.observe(self, fireNow: false) { [weak self] _ in self?.rebuild() }
        App.shared.orderChanged.observe(self) { [weak self] in self?.rebuild() }
    }

    override func build() {
        content.spacing = 22
        content.addArrangedSubview(ClassicRow(Classic.body(L("Добавить сервер или подписку"), 17)) { [weak self] in
            if let self { AddServerFlow.present(from: self) }
        })
        let field = UITextField()
        field.placeholder = L("Поиск подписок")
        field.font = Theme.font(17)
        field.text = query
        field.returnKeyType = .done
        field.addAction(UIAction { [weak self, weak field] _ in
            self?.query = field?.text ?? ""
            field?.resignFirstResponder()
            self?.rebuild()
        }, for: .editingDidEndOnExit)
        content.addArrangedSubview(field)
        let toggle = UISwitch()
        toggle.addTactileToggle()
        toggle.isOn = Prefs.arrangement.byName
        toggle.onTintColor = Theme.accent
        toggle.addAction(UIAction { [weak self, weak toggle] _ in
            var next = Prefs.arrangement
            next.byName = toggle?.isOn ?? false
            Prefs.arrangement = next
            self?.rebuild()
        }, for: .valueChanged)
        content.addArrangedSubview(UIStackView(.horizontal, spacing: 8, alignment: .center, [Classic.body(L("Сортировать по имени"), 17), UIView(), toggle]))

        let frame = ClassicFrame(caption: L("ДОСТУПНЫЕ"))
        let library = App.shared.library
        let needle = query.lowercased()
        let subscriptions = Prefs.arrangement.sorted(library.subscriptions.filter { !$0.nodes.isEmpty }, key: { Arrangement.subscription($0.id) }, name: { $0.name })
            .filter { needle.isEmpty || $0.name.lowercased().contains(needle) }
        if subscriptions.isEmpty {
            frame.add(Classic.body(L("Подписок нет. Добавьте сервер или подписку."), 14, .regular, .secondaryLabel, lines: 0), insets: UIEdgeInsets(top: 18, left: 18, bottom: 18, right: 18))
        }
        for subscription in subscriptions {
            let id = subscription.id
            let open = expanded.contains(id)
            let chevron = UIImageView(image: UIImage(systemName: open ? "chevron.up" : "chevron.down", withConfiguration: UIImage.SymbolConfiguration(pointSize: 12, weight: .medium)))
            chevron.tintColor = .secondaryLabel
            chevron.setContentHuggingPriority(.required, for: .horizontal)
            let name = Classic.body(subscription.name, 17)
            name.lineBreakMode = .byTruncatingTail
            let head = ClassicRow(UIStackView(.horizontal, spacing: 10, alignment: .center, [name, chevron, UIView()])) { [weak self] in
                guard let self else { return }
                if self.expanded.contains(id) { self.expanded.remove(id) } else { self.expanded.insert(id) }
                Haptics.item()
                self.rebuild()
            }
            let more = UIButton(type: .system)
            more.setImage(UIImage(systemName: "ellipsis", withConfiguration: UIImage.SymbolConfiguration(pointSize: 16, weight: .bold)), for: .normal)
            more.tintColor = .label
            more.showsMenuAsPrimaryAction = true
            var actions: [UIMenuElement] = [UIAction(title: subscription.name, attributes: .disabled) { _ in }]
            if subscription.isRemote {
                actions.append(UIAction(title: L("Обновить"), image: UIImage(systemName: "arrow.clockwise")) { _ in App.shared.refresh(id) })
                actions.append(UIAction(title: L("Скопировать ссылку"), image: UIImage(systemName: "doc.on.doc")) { _ in if let url = subscription.url { Clipboard.copySecret(url) } })
                // 3.2.1: the panel's device data could not be turned off in «Классика».
                let sends = subscription.sendsDeviceIdentity
                let deviceData = UIAction(title: L("Передавать данные устройства провайдеру"), image: UIImage(systemName: "iphone"),
                                          state: sends ? .on : .off) { [weak self] _ in
                    App.setSendsDeviceData(!sends, for: id)
                    self?.rebuild()
                }
                deviceData.subtitle = L("HWID, модель, iOS и язык")
                actions.append(deviceData)
            }
            actions.append(UIAction(title: L("Проверить пинг"), image: UIImage(systemName: "waveform.path.ecg")) { _ in App.shared.ping([subscription]) })
            actions.append(UIAction(title: L("На главный экран"), image: UIImage(systemName: "house")) { _ in
                if let node = App.shared.library.selectedNodeID(in: subscription) { App.shared.select(node: node, in: id) }
            })
            actions.append(UIAction(title: L("Удалить"), image: UIImage(systemName: "trash"), attributes: .destructive) { [weak self] _ in
                let alert = UIAlertController(title: nil, message: Lf("Удалить «%@»?", "\(subscription.name)"), preferredStyle: .alert)
                alert.addAction(UIAlertAction(title: L("Отмена"), style: .cancel))
                alert.addAction(UIAlertAction(title: L("Удалить"), style: .destructive) { _ in App.shared.delete(subscription: id) })
                self?.present(alert, animated: true)
            })
            more.menu = UIMenu(children: actions)
            more.widthAnchor.constraint(equalToConstant: 44).isActive = true
            let headRow = UIStackView(.horizontal, spacing: 8, alignment: .center, [head, more])
            headRow.accessibilityIdentifier = ClassicPage.orderPrefix + "subscription:\(id)"
            frame.add(headRow, insets: UIEdgeInsets(top: 22, left: 18, bottom: 22, right: 8))
            guard open else { continue }
            let labels = App.shared.store.labels(for: subscription)
            var lines: [UIView] = [Classic.body(Format.plural(subscription.nodes.count, L("сервер"), L("сервера"), L("серверов")) + L(" · обновлена ") + Format.ago(subscription.updatedAt), 13, .regular, .secondaryLabel)]
            if library.activeSubscription?.id == id { lines.append(Classic.body(L("На главном экране"), 13, .regular, Theme.accent)) }
            // 3.3 beta 3: in the list's order, the connected server under the pinned ones.
            let nodes = Prefs.arrangement.sorted(subscription.nodes, key: { Arrangement.server(id, $0.id) }, name: { labels[$0.id]?.text ?? $0.name },
                                                 lifted: App.shared.liftedServer)
            for node in nodes {
                let line = UIStackView(.vertical, spacing: 3, alignment: .leading, [
                    Classic.body(labels[node.id]?.text ?? node.name, 13), Classic.body(node.facts.summary, 12, .regular, .secondaryLabel),
                ])
                line.accessibilityIdentifier = ClassicPage.orderPrefix + "server:\(id):\(node.id)"
                lines.append(line)
            }
            let list = UIStackView(.vertical, spacing: 10, alignment: .leading, lines)
            list.setCustomSpacing(2, after: lines[0])
            frame.add(list, insets: UIEdgeInsets(top: 0, left: 18, bottom: 18, right: 18))
        }
        content.addArrangedSubview(frame)
    }
}

/// 04 Настройки.
final class ClassicSettingsViewController: ClassicPage {
    private func option(_ title: String, selected: Bool, boxed: Bool = true, action: @escaping () -> Void) -> UIView {
        let mark = UIImageView(image: UIImage(systemName: "checkmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: 14, weight: .medium)))
        mark.tintColor = boxed ? Theme.accent : .label
        mark.isHidden = !selected
        mark.setContentHuggingPriority(.required, for: .horizontal)
        let views: [UIView] = boxed ? [Classic.body(title, 16), UIView(), mark] : [Classic.body(title, 16), mark, UIView()]
        let row = ClassicRow(UIStackView(.horizontal, spacing: 6, alignment: .center, views), insets: boxed ? UIEdgeInsets(top: 13, left: 12, bottom: 13, right: 14) : UIEdgeInsets(top: 12, left: 0, bottom: 12, right: 0)) {
            Haptics.selection()
            action()
        }
        if boxed {
            row.layer.borderWidth = 1
            row.layer.borderColor = Theme.line.cgColor
        }
        return row
    }

    private func toggle(_ title: String, _ get: Bool, _ set: @escaping (Bool) -> Void) -> UIView {
        let control = UISwitch()
        control.addTactileToggle()
        control.isOn = get
        control.onTintColor = Theme.accent
        control.addAction(UIAction { [weak control] _ in set(control?.isOn ?? false) }, for: .valueChanged)
        return UIStackView(.horizontal, spacing: 8, alignment: .center, [Classic.body(title, 16, .regular, Theme.text, lines: 0), UIView(), control])
    }

    /// 3.2.10: a choice from a menu on the right of its title (the system's
    /// pop-up menu), for lists too long for a row of options.
    private func menu(_ title: String, _ options: [(value: String, title: String)], _ selected: String, _ set: @escaping (String) -> Void) -> UIView {
        let button = UIButton(type: .system)
        var configuration = UIButton.Configuration.plain()
        configuration.title = options.first { $0.value == selected }?.title
        configuration.image = UIImage(systemName: "chevron.up.chevron.down", withConfiguration: UIImage.SymbolConfiguration(pointSize: 11, weight: .semibold))
        configuration.imagePlacement = .trailing
        configuration.imagePadding = 4
        configuration.contentInsets = .zero
        configuration.baseForegroundColor = Theme.accent
        configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var attributes = attributes
            attributes.font = Theme.font(16)
            return attributes
        }
        button.configuration = configuration
        button.showsMenuAsPrimaryAction = true
        func makeMenu(_ current: String) -> UIMenu {
            UIMenu(children: options.map { option in
                UIAction(title: option.title, state: option.value == current ? .on : .off) { [weak button] _ in
                    Haptics.selection()
                    set(option.value)
                    button?.configuration?.title = option.title
                    button?.menu = makeMenu(option.value)
                }
            })
        }
        button.menu = makeMenu(selected)
        button.setContentHuggingPriority(.required, for: .horizontal)
        return UIStackView(.horizontal, spacing: 8, alignment: .center, [Classic.body(title, 16, .regular, Theme.text, lines: 0), UIView(), button])
    }

    private func link(_ title: String, _ make: @escaping () -> UIViewController) -> UIView {
        let chevron = UIImageView(image: UIImage(systemName: "arrow.right", withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .medium)))
        chevron.tintColor = .secondaryLabel
        chevron.setContentHuggingPriority(.required, for: .horizontal)
        return ClassicRow(UIStackView(.horizontal, spacing: 8, alignment: .center, [Classic.body(title, 16), UIView(), chevron]), insets: UIEdgeInsets(top: 13, left: 0, bottom: 13, right: 0)) { [weak self] in
            let root = make()
            if !(root is ServerOrderViewController) {
                root.navigationItem.rightBarButtonItem = UIBarButtonItem(systemItem: .done, primaryAction: UIAction { [weak root] _ in root?.dismiss(animated: true) })
            }
            let navigation = UINavigationController(rootViewController: root)
            navigation.overrideUserInterfaceStyle = Theme.userInterfaceStyle
            self?.present(navigation, animated: true)
        }
    }

    private func section(_ caption: String, _ views: [UIView], spacing: CGFloat = 10) -> ClassicFrame {
        let frame = ClassicFrame(caption: caption)
        frame.add(UIStackView(.vertical, spacing: spacing, alignment: .fill, views), insets: UIEdgeInsets(top: 14, left: 18, bottom: 18, right: 18))
        return frame
    }

    override func build() {
        let changed = { App.shared.networkSettingsChanged() }
        content.addArrangedSubview(section(L("ВНЕШНИЙ ВИД"), [
            Classic.body(L("Интерфейс"), 12, .regular, .secondaryLabel),
            option(L("Классика"), selected: true, boxed: false) {},
            option(L("Современный"), selected: false, boxed: false) { Prefs.style = .minimal },
            Classic.body(L("Тема"), 12, .regular, .secondaryLabel),
            option(L("Системная"), selected: Prefs.theme == "system") { Prefs.theme = "system" },
            option(L("Светлая"), selected: Prefs.theme == "light") { Prefs.theme = "light" },
            option(L("Тёмная"), selected: Prefs.theme == "dark") { Prefs.theme = "dark" },
            link(L("Цвета и шрифт")) { ColorsViewController() },
        ]))
        content.addArrangedSubview(section(L("ЯЗЫК"), [
            option(L("Системный"), selected: Prefs.language == "system") { Prefs.language = "system" },
            option("Русский", selected: Prefs.language == "ru") { Prefs.language = "ru" },
            option("English", selected: Prefs.language == "en") { Prefs.language = "en" },
        ]))
        content.addArrangedSubview(section(L("ИЗМЕРЕНИЕ ЗАДЕРЖКИ"), [
            option(L("Основной"), selected: Prefs.pingMode == "primary") { [weak self] in Prefs.pingMode = "primary"; self?.rebuild() },
            option(L("Классика"), selected: Prefs.pingMode == "classic") { [weak self] in Prefs.pingMode = "classic"; self?.rebuild() },
            option(L("Альтернативный"), selected: Prefs.pingMode == "alternative") { [weak self] in Prefs.pingMode = "alternative"; self?.rebuild() },
            Classic.body(L("Тест только показывает задержку и не меняет выбранный сервер. Его можно остановить в любой момент."), 12, .regular, .secondaryLabel, lines: 0),
        ] + (Prefs.autoPingAvailable ? [
            toggle(L("Автопинг"), Prefs.autoPing) { Prefs.autoPing = $0 },
            Classic.body(L("Задержка серверов проверяется сама при открытии приложения и после обновления подписки."), 12, .regular, .secondaryLabel, lines: 0),
        ] as [UIView] : [])))
        content.addArrangedSubview(section(L("ПОДПИСКИ"), [
            toggle(L("Автообновление подписок"), Prefs.autoUpdateSubscriptions) { Prefs.autoUpdateSubscriptions = $0 },
            menu(L("Время обновления"), Prefs.subscriptionUpdateOptions, String(Prefs.subscriptionUpdateHour)) {
                Prefs.subscriptionUpdateHour = Int($0) ?? SubscriptionSchedule.everyDay
            },
            Classic.body(L("Подписки обновляются сами раз в 24 часа или каждый день в выбранное время — при первом открытии приложения после него (и пока оно открыто). Выключено — только вручную."), 12, .regular, .secondaryLabel, lines: 0),
        ], spacing: 14))
        content.addArrangedSubview(section(L("ПОДКЛЮЧЕНИЕ"), ([
            toggle(L("Автоподключение в неизвестных Wi-Fi"), Prefs.autoConnect) { Prefs.autoConnect = $0; App.shared.tunnel.applySettings() },
            link(L("Мои сети")) { TrustedNetworksViewController() },
            Classic.body(L("VPN включается сам при подключении к Wi-Fi не из «Моих сетей». В своих сетях и по сотовой связи сам не включается. Выключили VPN кнопкой в неизвестной сети — в ней он не включится сам, пока вы снова не включите его."), 12, .regular, .secondaryLabel, lines: 0),
        ] as [UIView]) + (Prefs.autoSwitchAvailable ? [
            toggle(L("Автопереключение сервера"), Prefs.autoSwitch) { Prefs.autoSwitch = $0; App.shared.networkSettingsChanged() },
            Classic.body(Prefs.autoSwitchNote, 12, .regular, .secondaryLabel, lines: 0),
        ] as [UIView] : []) + ([
            toggle(L("Kill switch"), Prefs.killSwitch) { Prefs.killSwitch = $0; App.shared.tunnel.applySettings() },
            Classic.body(L("Пока VPN включён, но не подключён (переподключение, сбой), приложения не выходят в интернет напрямую. Исключения iOS: push-уведомления Apple и службы оператора (звонки, SMS) iOS может пускать мимо VPN. При большом трафике (видео) тратит больше батареи: каждый пакет обрабатывает ядро туннеля. Действует со следующего подключения."), 12, .regular, .secondaryLabel, lines: 0),
            // 3.7 beta 4: TLS fragmentation for any server.
            menu(L("Фрагментация TLS"), Prefs.tlsFragmentOptions, Prefs.tlsFragment.rawValue) {
                Prefs.tlsFragment = TLSFragment(rawValue: $0) ?? .off
                App.shared.networkSettingsChanged()
            },
            Classic.body(Prefs.tlsFragmentNote, 12, .regular, .secondaryLabel, lines: 0),
        ] as [UIView]), spacing: 14))
        content.addArrangedSubview(section(L("МАРШРУТИЗАЦИЯ"), [
            link(L("Блокировка рекламы")) { AdBlockViewController() },
            // 3.7 beta 3: the owner's own rules.
            link(L("Правила")) { RulesViewController() },
            toggle(L("Обход российских сайтов"), Prefs.bypassRussia) { Prefs.bypassRussia = $0; changed() },
            Classic.body(L("Российские сайты открываются мимо VPN, с вашим настоящим IP. Сайт, который подгружает что-то с российского адреса, может увидеть настоящий IP рядом с IP VPN."), 12, .regular, .secondaryLabel, lines: 0),
            toggle(L("Без QUIC через VPN"), Prefs.blockQUIC) { Prefs.blockQUIC = $0; changed() },
            Classic.body(L("Видео и сайты, которые идут через VPN, грузятся по обычному HTTPS вместо QUIC: так туннель тратит заметно меньше батареи. Звонки, игры и сайты мимо VPN не затрагиваются."), 12, .regular, .secondaryLabel, lines: 0),
            toggle(L("Не пускать мимо VPN"), Prefs.secureDNS) { Prefs.secureDNS = $0; App.shared.tunnel.applySettings() },
            toggle(L("Локальная сеть"), Prefs.localNetwork) { Prefs.localNetwork = $0; changed() },
            Classic.body(L("Серверы DNS берутся из конфигурации. После изменения системных маршрутов переподключите VPN."), 12, .regular, .secondaryLabel, lines: 0),
        ], spacing: 14))
        content.addArrangedSubview(section(L("DNS ВНЕ ТУННЕЛЯ"), DirectResolvers.presets.map { preset -> UIView in
            option(Prefs.resolverTitle(preset.id), selected: Prefs.directResolvers == preset.id) { [weak self] in
                Prefs.directResolvers = preset.id
                changed()
                self?.rebuild()
            }
        } + [Classic.body(L("Адреса серверов находятся вне туннеля, по DNS over HTTPS через выбранные резолверы, а если сеть его не пропускает — обычным DNS через них же. Российские сайты при обходе — через Яндекс."), 12, .regular, .secondaryLabel, lines: 0) as UIView]))
        content.addArrangedSubview(section(L("БЕЗОПАСНОСТЬ"), [toggle(L("Блокировка приложения"), Prefs.appLock) { Prefs.appLock = $0 }]))
        content.addArrangedSubview(section(L("ДАННЫЕ"), [
            link(L("Порядок серверов")) { ServerOrderViewController() },
            link(L("Проверка соединения")) { DiagnosticsViewController() },
            link(L("Журнал службы")) { ServiceLogViewController() },
            link(L("Резервные копии")) { BackupViewController() },
            link(L("Сетевая активность приложения")) { NetworkActivityViewController() },
            link(L("Конфиденциальность")) { PrivacyViewController() },
            link(L("О приложении")) { AboutViewController() },
        ], spacing: 0))
        let version = Classic.body(AboutViewController.version, 12, .regular, .secondaryLabel)
        version.textAlignment = .center
        content.addArrangedSubview(version)
    }
}
