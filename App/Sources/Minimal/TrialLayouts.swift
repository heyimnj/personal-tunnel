#if LAB
import TunnelCore
import UIKit

/// PTLab 2.78 (the owner, 12.12): trial layouts of the modern style, each behind its own
/// switch in the lab menu, to compare on the phone. Flat — no glass, no gradients — and
/// smaller rows. The shipped app and the classic style do not see any of this.
enum Trial {
    /// A bar of words at the top in place of the tab bar: «Главная · Серверы · Настройки».
    enum Bar: String { case off, pill, underline }
    /// The servers list.
    enum Servers: String { case off, ledger, cards, scoreboard }
    /// The settings root.
    enum Settings: String { case off, tiles, sections }

    static let barKey = "pt.lab.trial.bar"
    static let serversKey = "pt.lab.trial.servers"
    static let settingsKey = "pt.lab.trial.settings"
    static let sectionKey = "pt.lab.trial.settingsSection"

    static var bar: Bar { Bar(rawValue: UserDefaults.standard.string(forKey: barKey) ?? "") ?? .off }
    static var servers: Servers { Servers(rawValue: UserDefaults.standard.string(forKey: serversKey) ?? "") ?? .off }
    static var settings: Settings { Settings(rawValue: UserDefaults.standard.string(forKey: settingsKey) ?? "") ?? .off }

    /// What the root is built from: a change builds the interface again.
    static var signature: String { "\(bar.rawValue)|\(servers.rawValue)|\(settings.rawValue)" }

    static func set(_ value: String, for key: String) {
        UserDefaults.standard.set(value, forKey: key)
        Prefs.appearanceChanged.fire()
    }

    /// A fine line of the separator's colour.
    static func hairline() -> UIView {
        let line = UIView()
        line.backgroundColor = .separator
        line.translatesAutoresizingMaskIntoConstraints = false
        line.heightAnchor.constraint(equalToConstant: 1 / UIScreen.main.scale).isActive = true
        return line
    }

    /// Green under 150 ms, amber above; nil for no result.
    static func pingColor(_ ms: Int) -> UIColor { ms < 150 ? .systemGreen : .systemOrange }
}

// MARK: - Top bar

/// The words at the top. «pill»: a compact outlined capsule, the current word in the
/// accent on a light capsule of its own. «underline»: three equal words, a short accent
/// line under the current one that follows the swipe.
final class TrialTopBar: UIView {
    static let height: CGFloat = 44
    var onSelect: ((Int) -> Void)?
    private let look: Trial.Bar
    private let titles: [String]
    private var buttons: [UIButton] = []
    private let frameView = UIView()
    private let marker = UIView()
    private var progress: CGFloat = 0

    init(look: Trial.Bar, titles: [String]) {
        self.look = look
        self.titles = titles
        super.init(frame: .zero)
        addSubview(frameView)
        frameView.addSubview(marker)
        for (index, title) in titles.enumerated() {
            let button = UIButton(type: .custom)
            button.setTitle(title, for: .normal)
            button.titleLabel?.font = Theme.font(15, look == .pill ? .semibold : .medium)
            button.accessibilityTraits = .button
            button.addAction(UIAction { [weak self] _ in self?.onSelect?(index) }, for: .touchUpInside)
            frameView.addSubview(button)
            buttons.append(button)
        }
        switch look {
        case .pill:
            frameView.layer.borderWidth = 1
            frameView.layer.borderColor = UIColor.separator.cgColor
            marker.backgroundColor = Theme.accent.withAlphaComponent(0.12)
        case .underline, .off:
            marker.backgroundColor = Theme.accentInk
            marker.layer.cornerRadius = 1.25
        }
        recolor()
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    /// The page as a fraction: 0 Home, 1 Servers, 2 Settings, in between while swiping.
    func setProgress(_ value: CGFloat) {
        let rounded = Int(progress.rounded())
        progress = max(0, min(CGFloat(titles.count - 1), value))
        if Int(progress.rounded()) != rounded { recolor() }
        setNeedsLayout()
    }

    private func recolor() {
        let current = Int(progress.rounded())
        for (index, button) in buttons.enumerated() {
            let color: UIColor = index == current ? Theme.accentInk : (look == .pill ? .secondaryLabel : .tertiaryLabel)
            button.setTitleColor(color, for: .normal)
            if index == current { button.accessibilityTraits.insert(.selected) } else { button.accessibilityTraits.remove(.selected) }
        }
    }

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        frameView.layer.borderColor = UIColor.separator.cgColor
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        switch look {
        case .pill:
            let widths = buttons.map { ceil(($0.titleLabel?.intrinsicContentSize.width ?? 40) + 24) }
            let total = widths.reduce(0, +) + 6
            frameView.frame = CGRect(x: (bounds.width - total) / 2, y: (bounds.height - 34) / 2, width: total, height: 34)
            frameView.layer.cornerRadius = 17
            var x: CGFloat = 3
            var frames: [CGRect] = []
            for (button, width) in zip(buttons, widths) {
                let frame = CGRect(x: x, y: 3, width: width, height: 28)
                button.frame = frame
                frames.append(frame)
                x += width
            }
            marker.frame = Self.blend(frames, progress)
            marker.layer.cornerRadius = 14
        case .underline, .off:
            frameView.frame = bounds.insetBy(dx: 16, dy: 0)
            let width = frameView.bounds.width / CGFloat(max(1, buttons.count))
            for (index, button) in buttons.enumerated() {
                button.frame = CGRect(x: CGFloat(index) * width, y: 0, width: width, height: bounds.height - 6)
            }
            let line: CGFloat = 22
            marker.frame = CGRect(x: progress * width + (width - line) / 2, y: bounds.height - 8, width: line, height: 2.5)
        }
    }

    private static func blend(_ frames: [CGRect], _ progress: CGFloat) -> CGRect {
        guard !frames.isEmpty else { return .zero }
        let low = max(0, min(frames.count - 1, Int(progress.rounded(.down))))
        let high = min(frames.count - 1, low + 1)
        let t = progress - CGFloat(low)
        let a = frames[low], b = frames[high]
        return CGRect(x: a.minX + (b.minX - a.minX) * t, y: a.minY, width: a.width + (b.width - a.width) * t, height: a.height)
    }
}

/// The pager's own pan stays out while a page inside has pages pushed (their swipe back wins).
private final class TrialPager: UIScrollView {
    var blocked: (() -> Bool)?

    override func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
        if gesture === panGestureRecognizer, blocked?() == true { return false }
        return super.gestureRecognizerShouldBegin(gesture)
    }
}

/// The root with the bar of words: three pages side by side — Home, Servers (a page of
/// its own, not a sheet) and Settings. A tap on a word or a swipe changes the page.
final class TrialRootViewController: UIViewController, UIScrollViewDelegate {
    private let home = MinimalHomeViewController()
    private let servers: UINavigationController = {
        let navigation = UINavigationController(rootViewController: TrialServersViewController(embedded: true))
        navigation.setNavigationBarHidden(true, animated: false)
        return navigation
    }()
    private let settings = UINavigationController(rootViewController: MinimalSettingsViewController())
    private let pager = TrialPager()
    private lazy var bar = TrialTopBar(look: Trial.bar, titles: [L("Главная"), L("Серверы"), L("Настройки")])
    private var pages: [UIViewController] { [home, servers, settings] }
    private var page = 0

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.background
        pager.isPagingEnabled = true
        pager.showsHorizontalScrollIndicator = false
        pager.contentInsetAdjustmentBehavior = .never
        pager.bounces = false
        pager.delegate = self
        pager.blocked = { [weak self] in self?.pushedInside() ?? false }
        view.addSubview(pager)
        for controller in pages {
            addChild(controller)
            pager.addSubview(controller.view)
            controller.didMove(toParent: self)
        }
        bar.onSelect = { [weak self] index in self?.go(to: index, animated: true) }
        view.addSubview(bar)
        Prefs.appearanceChanged.observe(self) { [weak self] in self?.view.backgroundColor = Theme.background }
    }

    /// The page shown has a navigation stack deeper than its root.
    private func pushedInside() -> Bool {
        var queue: [UIViewController] = [pages[page]]
        while !queue.isEmpty {
            let controller = queue.removeFirst()
            if let navigation = controller as? UINavigationController, navigation.viewControllers.count > 1 { return true }
            queue.append(contentsOf: controller.children)
        }
        return false
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let top = view.safeAreaInsets.top
        bar.frame = CGRect(x: 0, y: top, width: view.bounds.width, height: TrialTopBar.height)
        pager.frame = view.bounds
        let width = view.bounds.width
        pager.contentSize = CGSize(width: width * CGFloat(pages.count), height: view.bounds.height)
        for (index, controller) in pages.enumerated() {
            let x = CGFloat(index) * width
            if controller === home {
                // Home keeps its wallpaper up to the top edge; its content starts under the bar.
                controller.view.frame = CGRect(x: x, y: 0, width: width, height: view.bounds.height)
                controller.additionalSafeAreaInsets.top = TrialTopBar.height
            } else {
                let y = top + TrialTopBar.height
                controller.view.frame = CGRect(x: x, y: y, width: width, height: view.bounds.height - y)
            }
        }
        if !pager.isDragging, !pager.isDecelerating {
            pager.contentOffset.x = CGFloat(page) * width
        }
        view.bringSubviewToFront(bar)
    }

    private func go(to index: Int, animated: Bool) {
        Haptics.item()
        if index == page, index == 2, settings.viewControllers.count > 1 {
            settings.popToRootViewController(animated: true)
            return
        }
        page = index
        pager.setContentOffset(CGPoint(x: CGFloat(index) * pager.bounds.width, y: 0), animated: animated)
        if !animated { bar.setProgress(CGFloat(index)) }
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard scrollView.bounds.width > 0 else { return }
        bar.setProgress(scrollView.contentOffset.x / scrollView.bounds.width)
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) { settle() }
    func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) { settle() }

    private func settle() {
        guard pager.bounds.width > 0 else { return }
        page = Int((pager.contentOffset.x / pager.bounds.width).rounded())
        setNeedsStatusBarAppearanceUpdate()
    }

    /// Home's capsule: the Servers page instead of the sheet.
    func showServers() { go(to: 1, animated: true) }
}

// MARK: - Servers

/// The servers list in one of three trial looks; the title, the search and the bottom
/// bar as in the app. A trial: no swipes and no hold menu here — «Ещё» opens the full
/// list with all of them.
final class TrialServersViewController: UIViewController, UITableViewDataSource, UITableViewDelegate, UISearchTextFieldDelegate {
    private let embedded: Bool
    private let look: Trial.Servers
    private let table: UITableView
    private let search = UISearchTextField()
    private let titleLabel = UILabel(L("Серверы"), font: Theme.font(28, .bold))
    private let plus = UIButton(type: .system)
    private let pingItem = BarItem()
    private let sortItem = BarItem()
    private let refreshItem = BarItem()
    private let moreItem = BarItem()
    private var query = ""
    private var expanded = Prefs.expandedSubscriptions
    private struct Section {
        let subscription: Subscription
        let nodes: [ServerNode]
        let open: Bool
    }

    private var sections: [Section] = []
    private var labels: [Int64: [String: ServerLabels.Label]] = [:]

    init(embedded: Bool) {
        self.embedded = embedded
        // Without a chosen look the page still needs one: the ledger.
        look = Trial.servers == .off ? .ledger : Trial.servers
        table = UITableView(frame: .zero, style: look == .cards ? .insetGrouped : .plain)
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    static func wrapped() -> UIViewController {
        let controller = TrialServersViewController(embedded: false)
        controller.modalPresentationStyle = .pageSheet
        controller.sheetPresentationController?.detents = [.large()]
        controller.sheetPresentationController?.prefersGrabberVisible = true
        controller.overrideUserInterfaceStyle = Theme.userInterfaceStyle
        return controller
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        let background: UIColor = look == .cards ? .systemGroupedBackground : Theme.background
        view.backgroundColor = background
        view.tintColor = Theme.accentInk

        titleLabel.textColor = Theme.text
        plus.setImage(UIImage(systemName: "plus", withConfiguration: UIImage.SymbolConfiguration(pointSize: 18, weight: .semibold)), for: .normal)
        plus.tintColor = Theme.accentInk
        plus.accessibilityLabel = L("Добавить")
        plus.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            AddServerFlow.present(from: self, source: self.plus)
        }, for: .touchUpInside)
        let head = UIStackView(.horizontal, spacing: 8, alignment: .center, [titleLabel, UIView(), plus])

        search.placeholder = L("Поиск")
        search.delegate = self
        search.returnKeyType = .search
        search.addAction(UIAction { [weak self] _ in
            self?.query = (self?.search.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            self?.reload()
        }, for: .editingChanged)

        table.dataSource = self
        table.delegate = self
        table.backgroundColor = .clear
        table.separatorStyle = .none
        table.keyboardDismissMode = .onDrag
        table.sectionHeaderTopPadding = 0
        table.estimatedRowHeight = 0
        table.estimatedSectionHeaderHeight = 0
        table.register(TrialServerCell.self, forCellReuseIdentifier: "row")
        table.register(TrialCardHeadCell.self, forCellReuseIdentifier: "head")

        let barLine = Trial.hairline()
        let items = UIStackView(.horizontal, spacing: 0, alignment: .fill, [pingItem, sortItem, refreshItem, moreItem])
        items.distribution = .fillEqually
        pingItem.addAction(UIAction { [weak self] _ in self?.pingTapped() }, for: .touchUpInside)
        sortItem.addAction(UIAction { [weak self] _ in self?.sortTapped() }, for: .touchUpInside)
        refreshItem.addAction(UIAction { _ in Haptics.tap(); App.shared.refreshAll() }, for: .touchUpInside)
        moreItem.addAction(UIAction { [weak self] _ in self?.present(MinimalServersViewController.shippedSheet(), animated: true) }, for: .touchUpInside)
        let bottom = UIView()
        bottom.backgroundColor = background
        bottom.addSubview(barLine)
        bottom.addSubview(items)

        for part in [head, search, table, bottom] as [UIView] {
            part.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(part)
        }
        items.translatesAutoresizingMaskIntoConstraints = false
        let side: CGFloat = 16
        NSLayoutConstraint.activate([
            head.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: embedded ? 4 : 18),
            head.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: side + 4),
            head.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -side),
            search.topAnchor.constraint(equalTo: head.bottomAnchor, constant: 8),
            search.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: side),
            search.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -side),
            search.heightAnchor.constraint(equalToConstant: 38),
            table.topAnchor.constraint(equalTo: search.bottomAnchor, constant: 6),
            table.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            table.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            table.bottomAnchor.constraint(equalTo: bottom.topAnchor),
            bottom.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            bottom.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            bottom.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            barLine.topAnchor.constraint(equalTo: bottom.topAnchor),
            barLine.leadingAnchor.constraint(equalTo: bottom.leadingAnchor),
            barLine.trailingAnchor.constraint(equalTo: bottom.trailingAnchor),
            items.topAnchor.constraint(equalTo: bottom.topAnchor, constant: 4),
            items.leadingAnchor.constraint(equalTo: bottom.leadingAnchor, constant: side),
            items.trailingAnchor.constraint(equalTo: bottom.trailingAnchor, constant: -side),
            items.heightAnchor.constraint(equalToConstant: 50),
            items.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
        ])

        App.shared.store.library.observe(self) { [weak self] _ in self?.reload() }
        App.shared.latency.changed.observe(self, fireNow: false) { [weak self] _ in self?.reconfigureVisible() }
        App.shared.latency.progress.observe(self) { [weak self] _ in self?.showBar() }
        App.shared.tunnel.state.observe(self, fireNow: false) { [weak self] _ in self?.reconfigureVisible() }
        App.shared.orderChanged.observe(self) { [weak self] in self?.reload() }
    }

    // MARK: Data

    private func reload() {
        let library = App.shared.library
        labels = [:]
        let ordered = Prefs.arrangement.sorted(library.subscriptions.filter { !$0.nodes.isEmpty }, key: { Arrangement.subscription($0.id) }, name: { $0.name })
        let needle = query.lowercased()
        sections = ordered.compactMap { subscription in
            let names = App.shared.store.labels(for: subscription)
            labels[subscription.id] = names
            var nodes = sorted(subscription, names: names)
            var open = expanded.contains(subscription.id) || subscription.isStandalone
            if !needle.isEmpty, !subscription.name.lowercased().contains(needle) {
                nodes = nodes.filter { (names[$0.id]?.text ?? $0.name).lowercased().contains(needle) || $0.name.lowercased().contains(needle) }
                guard !nodes.isEmpty else { return nil }
                open = true
            }
            return Section(subscription: subscription, nodes: nodes, open: open)
        }
        table.reloadData()
        showBar()
    }

    private func sorted(_ subscription: Subscription, names: [String: ServerLabels.Label]) -> [ServerNode] {
        let lifted = App.shared.liftedServer
        let nodes = Prefs.arrangement.sorted(subscription.nodes, key: { Arrangement.server(subscription.id, $0.id) }, name: { names[$0.id]?.text ?? $0.name }, lifted: lifted)
        guard Prefs.sortByLatency else { return nodes }
        let latency = App.shared.latency
        return nodes.enumerated().sorted { left, right in
            let l = latency.entry(subscription.id, left.element.id)?.result.milliseconds ?? Int.max
            let r = latency.entry(subscription.id, right.element.id)?.result.milliseconds ?? Int.max
            return l != r ? l < r : left.offset < right.offset
        }.map(\.element)
    }

    private var shown: [(Subscription, ServerNode)] {
        let open = sections.filter(\.open)
        return (open.isEmpty ? sections : open).flatMap { section in section.nodes.map { (section.subscription, $0) } }
    }

    private func reconfigureVisible() {
        for path in table.indexPathsForVisibleRows ?? [] {
            if let cell = table.cellForRow(at: path) as? TrialServerCell, let pair = pair(at: path) { configure(cell, pair.0, pair.1) }
        }
    }

    // MARK: Bar

    private func showBar() {
        let progress = App.shared.latency.progress.value
        pingItem.show(symbol: progress.running ? "stop.circle" : "waveform.path.ecg",
                      title: progress.running ? "\(progress.done)/\(progress.total)" : L("Пинг"), tint: Theme.accentInk)
        let sortTitle = Prefs.sortByLatency ? L("По задержке") : (Prefs.arrangement.byName ? L("По имени") : L("По порядку"))
        sortItem.show(symbol: "arrow.up.arrow.down", title: sortTitle, tint: Theme.accentInk)
        refreshItem.show(symbol: "arrow.clockwise", title: L("Обновить"), tint: Theme.accentInk)
        moreItem.show(symbol: "ellipsis.circle", title: L("Полный список"), tint: Theme.accentInk)
    }

    private func pingTapped() {
        Haptics.tap()
        if App.shared.latency.progress.value.running { App.shared.latency.cancel() } else { App.shared.ping(nodes: shown) }
    }

    /// По порядку → по имени → по задержке.
    private func sortTapped() {
        Haptics.selection()
        var arrangement = Prefs.arrangement
        if Prefs.sortByLatency {
            Prefs.sortByLatency = false
            arrangement.byName = false
        } else if arrangement.byName {
            arrangement.byName = false
            Prefs.sortByLatency = true
        } else {
            arrangement.byName = true
        }
        Prefs.sortByRecent = false
        Prefs.arrangement = arrangement
        reload()
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        textField.resignFirstResponder()
        return true
    }

    // MARK: Table

    /// The cards look puts the subscription's head in its card, as the first row.
    private var headRow: Int { look == .cards ? 1 : 0 }

    private func pair(at path: IndexPath) -> (Subscription, ServerNode)? {
        guard sections.indices.contains(path.section) else { return nil }
        let section = sections[path.section]
        let index = path.row - headRow
        guard section.nodes.indices.contains(index) else { return nil }
        return (section.subscription, section.nodes[index])
    }

    func numberOfSections(in _: UITableView) -> Int { sections.count }

    func tableView(_: UITableView, numberOfRowsInSection index: Int) -> Int {
        let section = sections[index]
        return headRow + (section.open ? section.nodes.count : 0)
    }

    func tableView(_: UITableView, heightForRowAt path: IndexPath) -> CGFloat {
        if look == .cards, path.row == 0 { return 62 }
        switch look {
        case .ledger, .off: return 46
        case .cards: return 40
        case .scoreboard: return 38
        }
    }

    func tableView(_ tableView: UITableView, cellForRowAt path: IndexPath) -> UITableViewCell {
        let section = sections[path.section]
        if look == .cards, path.row == 0 {
            let cell = tableView.dequeueReusableCell(withIdentifier: "head", for: path) as! TrialCardHeadCell
            cell.show(section.subscription, open: section.open)
            return cell
        }
        let cell = tableView.dequeueReusableCell(withIdentifier: "row", for: path) as! TrialServerCell
        if let pair = pair(at: path) { configure(cell, pair.0, pair.1) }
        return cell
    }

    private func configure(_ cell: TrialServerCell, _ subscription: Subscription, _ node: ServerNode) {
        let label = labels[subscription.id]?[node.id]
        let library = App.shared.library
        let chosen = library.activeSubscription?.id == subscription.id && library.selectedNodeID(in: subscription) == node.id
        var ping: TrialServerCell.Ping = .none
        if App.shared.latency.isTesting(subscription.id, node.id) {
            ping = .testing
        } else {
            switch App.shared.latency.entry(subscription.id, node.id)?.result {
            case let .delay(value)?: ping = .delay(value)
            case .failed?: ping = .failed
            case nil: ping = .none
            }
        }
        cell.show(look: look, name: label?.text ?? node.name, flag: Theme.flag(label?.countryCode), badges: node.facts.badges, ping: ping, chosen: chosen)
    }

    func tableView(_: UITableView, viewForHeaderInSection index: Int) -> UIView? {
        guard look != .cards else { return nil }
        let section = sections[index]
        let header = TrialSubscriptionHeader(look: look)
        header.show(section.subscription, count: section.nodes.count, open: section.open)
        header.onTap = { [weak self] in self?.toggle(section.subscription.id) }
        return header
    }

    func tableView(_: UITableView, heightForHeaderInSection index: Int) -> CGFloat {
        switch look {
        case .cards: return index == 0 ? 8 : 4
        case .scoreboard: return 30
        case .ledger, .off: return sections[index].subscription.info.hasUsage ? 74 : 50
        }
    }

    func tableView(_: UITableView, heightForFooterInSection _: Int) -> CGFloat { look == .cards ? 10 : 0.01 }
    func tableView(_: UITableView, viewForFooterInSection _: Int) -> UIView? { UIView() }

    func tableView(_ tableView: UITableView, didSelectRowAt path: IndexPath) {
        tableView.deselectRow(at: path, animated: true)
        if look == .cards, path.row == 0 {
            toggle(sections[path.section].subscription.id)
            return
        }
        guard let pair = pair(at: path) else { return }
        Haptics.item()
        App.shared.select(node: pair.1.id, in: pair.0.id)
        reconfigureVisible()
    }

    private func toggle(_ id: Int64) {
        Haptics.item()
        if expanded.contains(id) { expanded.remove(id) } else { expanded.insert(id) }
        Prefs.expandedSubscriptions = expanded
        reload()
    }
}

extension MinimalServersViewController {
    /// The app's own sheet, whatever the trial says (the trial's «Полный список»).
    static func shippedSheet() -> UIViewController {
        let controller = MinimalServersViewController()
        controller.modalPresentationStyle = .pageSheet
        controller.sheetPresentationController?.detents = [.large()]
        controller.sheetPresentationController?.preferredCornerRadius = 36
        controller.overrideUserInterfaceStyle = Theme.userInterfaceStyle
        return controller
    }
}

/// What a subscription's head says: «65 GB из 500 GB · осталось 12 дней», and how full.
private enum TrialUsage {
    static func line(_ info: SubscriptionInfo) -> String? {
        var parts: [String] = []
        if let used = info.usedBytes {
            parts.append(Lf("%@ из %@", Format.traffic(used), info.isLimited ? Format.traffic(info.totalBytes ?? 0) : "∞"))
        }
        if let days = daysLeft(info) {
            parts.append(days < 0 ? L("истекла") : Lf("осталось %@", Format.plural(max(days, 0), L("день"), L("дня"), L("дней"))))
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    static func daysLeft(_ info: SubscriptionInfo) -> Int? {
        guard let expires = info.expiresAt else { return nil }
        if expires < Date() { return -1 }
        let calendar = Calendar.current
        return calendar.dateComponents([.day], from: calendar.startOfDay(for: Date()), to: calendar.startOfDay(for: expires)).day
    }

    static func share(_ info: SubscriptionInfo) -> CGFloat? {
        guard info.isLimited, let used = info.usedBytes, let total = info.totalBytes, total > 0 else { return nil }
        return min(1, max(0, CGFloat(used) / CGFloat(total)))
    }
}

/// The ledger's heading (name, count, a thin traffic bar, usage and days) or the
/// scoreboard's thin band.
private final class TrialSubscriptionHeader: UIView {
    var onTap: (() -> Void)?
    private let look: Trial.Servers
    private let name = UILabel(font: Theme.font(17, .semibold))
    private let count = UILabel(font: Theme.font(13), color: .secondaryLabel)
    private let usage = UILabel(font: Theme.font(13), color: .secondaryLabel)
    private let track = UIView()
    private let fill = UIView()
    private let chevron = UIImageView()
    private var share: CGFloat = 0

    init(look: Trial.Servers) {
        self.look = look
        super.init(frame: .zero)
        backgroundColor = look == .scoreboard ? Theme.accent.withAlphaComponent(0.08) : Theme.background
        name.textColor = Theme.text
        chevron.tintColor = .tertiaryLabel
        chevron.contentMode = .center
        track.backgroundColor = UIColor.label.withAlphaComponent(0.08)
        track.layer.cornerRadius = 1.5
        fill.backgroundColor = Theme.accentInk
        fill.layer.cornerRadius = 1.5
        track.addSubview(fill)
        for part in [name, count, usage, track, chevron] as [UIView] { addSubview(part) }
        if look == .scoreboard {
            name.font = Theme.font(13, .semibold)
            count.font = Theme.font(12)
            usage.font = Theme.font(12)
        }
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
        isAccessibilityElement = true
        accessibilityTraits = .button
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    @objc private func tapped() { onTap?() }

    func show(_ subscription: Subscription, count shown: Int, open: Bool) {
        name.text = subscription.name
        count.text = "\(shown)"
        let line = TrialUsage.line(subscription.info)
        usage.text = line
        usage.isHidden = line == nil
        share = TrialUsage.share(subscription.info) ?? 0
        track.isHidden = look == .scoreboard || TrialUsage.share(subscription.info) == nil
        let symbol = open ? "chevron.down" : "chevron.right"
        chevron.image = UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 11, weight: .semibold))
        accessibilityLabel = [subscription.name, "\(shown)", line].compactMap { $0 }.joined(separator: ", ")
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let side: CGFloat = 20
        let width = bounds.width - 2 * side
        if look == .scoreboard {
            chevron.frame = CGRect(x: bounds.width - side - 12, y: 0, width: 12, height: bounds.height)
            count.sizeToFit()
            count.frame = CGRect(x: chevron.frame.minX - 6 - count.bounds.width, y: 0, width: count.bounds.width, height: bounds.height)
            usage.sizeToFit()
            let usageWidth = usage.isHidden ? 0 : min(usage.bounds.width, width * 0.5)
            usage.frame = CGRect(x: count.frame.minX - 10 - usageWidth, y: 0, width: usageWidth, height: bounds.height)
            name.frame = CGRect(x: side, y: 0, width: max(0, usage.frame.minX - 8 - side), height: bounds.height)
            return
        }
        let top: CGFloat = 16
        chevron.frame = CGRect(x: bounds.width - side - 12, y: top, width: 12, height: 22)
        count.sizeToFit()
        count.frame = CGRect(x: chevron.frame.minX - 6 - count.bounds.width, y: top, width: count.bounds.width, height: 22)
        name.frame = CGRect(x: side, y: top, width: max(0, count.frame.minX - 8 - side), height: 22)
        track.frame = CGRect(x: side, y: top + 30, width: width, height: 3)
        fill.frame = CGRect(x: 0, y: 0, width: width * share, height: 3)
        usage.frame = CGRect(x: side, y: track.isHidden ? top + 26 : top + 39, width: width, height: 16)
    }
}

/// The cards look: the card's first row — a small traffic ring, the name, usage and
/// days, and the count.
private final class TrialCardHeadCell: UITableViewCell {
    private let ring = CAShapeLayer()
    private let track = CAShapeLayer()
    private let ringView = UIView()
    private let name = UILabel(font: Theme.font(16, .semibold))
    private let usage = UILabel(font: Theme.font(12.5), color: .secondaryLabel)
    private let count = UILabel(font: Theme.font(13), color: .secondaryLabel)
    private let chevron = UIImageView()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = .secondarySystemGroupedBackground
        selectionStyle = .none
        name.textColor = Theme.text
        for layer in [track, ring] {
            layer.fillColor = UIColor.clear.cgColor
            layer.lineWidth = 3
            layer.lineCap = .round
            ringView.layer.addSublayer(layer)
        }
        chevron.tintColor = .tertiaryLabel
        chevron.contentMode = .center
        let text = UIStackView(.vertical, spacing: 2, alignment: .leading, [name, usage])
        let row = UIStackView(.horizontal, spacing: 12, alignment: .center, [ringView, text, UIView(), count, chevron])
        row.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(row)
        NSLayoutConstraint.activate([
            ringView.widthAnchor.constraint(equalToConstant: 26), ringView.heightAnchor.constraint(equalToConstant: 26),
            row.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 14),
            row.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -14),
            row.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
        ])
        name.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    func show(_ subscription: Subscription, open: Bool) {
        name.text = subscription.name
        let line = TrialUsage.line(subscription.info)
        usage.text = line
        usage.isHidden = line == nil
        count.text = "\(subscription.nodes.count)"
        let share = TrialUsage.share(subscription.info)
        ringView.isHidden = share == nil
        let path = UIBezierPath(arcCenter: CGPoint(x: 13, y: 13), radius: 11, startAngle: -.pi / 2, endAngle: .pi * 1.5, clockwise: true).cgPath
        track.path = path
        ring.path = path
        track.strokeColor = UIColor.label.withAlphaComponent(0.1).cgColor
        ring.strokeColor = Theme.accentInk.cgColor
        ring.strokeEnd = share ?? 0
        chevron.image = UIImage(systemName: open ? "chevron.down" : "chevron.right", withConfiguration: UIImage.SymbolConfiguration(pointSize: 11, weight: .semibold))
    }
}

/// One server in any of the three looks.
private final class TrialServerCell: UITableViewCell {
    enum Ping { case none, testing, delay(Int), failed }

    private let flag = UILabel(font: .systemFont(ofSize: 17))
    private let name = UILabel(font: Theme.font(15))
    private let detail = UILabel(font: Theme.font(12), color: .secondaryLabel)
    private let kind = UILabel(font: Theme.font(10.5, .medium), color: .secondaryLabel)
    private let ping = UILabel(font: Theme.fixedMono(13, .medium))
    private let spinner = UIActivityIndicatorView(style: .medium)
    private let edge = UIView()
    private let line = UIView()
    private var look: Trial.Servers = .ledger

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        selectionStyle = .none
        name.textColor = Theme.text
        kind.textAlignment = .center
        kind.layer.borderWidth = 1
        kind.layer.cornerRadius = 4
        edge.backgroundColor = Theme.accentInk
        line.backgroundColor = .separator
        spinner.hidesWhenStopped = true
        for part in [edge, flag, name, detail, kind, ping, spinner, line] as [UIView] { contentView.addSubview(part) }
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    func show(look: Trial.Servers, name text: String, flag emoji: String?, badges: [String], ping value: Ping, chosen: Bool) {
        self.look = look
        name.text = text
        flag.text = emoji ?? "🌐"
        name.font = Theme.font(look == .ledger ? 15.5 : 15, chosen ? .semibold : .regular)
        detail.text = badges.joined(separator: " · ")
        detail.isHidden = look != .ledger || badges.isEmpty
        kind.text = look == .scoreboard ? badges.first?.lowercased() : badges.first
        kind.isHidden = look == .ledger || badges.isEmpty
        if look == .cards {
            kind.layer.borderColor = UIColor.separator.cgColor
            kind.font = Theme.font(10.5, .medium)
        } else {
            kind.layer.borderColor = UIColor.clear.cgColor
            kind.font = Theme.font(12)
        }
        edge.isHidden = !(chosen && look == .ledger)
        line.isHidden = look == .cards
        switch look {
        case .cards: backgroundColor = chosen ? Theme.accent.withAlphaComponent(0.10) : .secondarySystemGroupedBackground
        case .scoreboard: backgroundColor = chosen ? Theme.accent.withAlphaComponent(0.08) : Theme.background
        case .ledger, .off: backgroundColor = Theme.background
        }
        switch value {
        case .testing:
            ping.text = nil
            spinner.startAnimating()
        case let .delay(ms):
            spinner.stopAnimating()
            ping.text = look == .scoreboard ? "\(ms)" : "\(ms) ms"
            ping.textColor = Trial.pingColor(ms)
        case .failed:
            spinner.stopAnimating()
            ping.text = "—"
            ping.textColor = .systemRed
        case .none:
            spinner.stopAnimating()
            ping.text = "—"
            ping.textColor = .tertiaryLabel
        }
        accessibilityLabel = [text, ping.text, chosen ? L("Выбран") : nil].compactMap { $0 }.joined(separator: ", ")
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let bounds = contentView.bounds
        let height = bounds.height
        let side: CGFloat = look == .cards ? 14 : 20
        line.frame = CGRect(x: look == .scoreboard ? 0 : side, y: height - 1 / UIScreen.main.scale, width: bounds.width - (look == .scoreboard ? 0 : side), height: 1 / UIScreen.main.scale)
        edge.frame = CGRect(x: 0, y: 6, width: 3, height: height - 12)
        switch look {
        case .scoreboard:
            ping.textAlignment = .right
            ping.frame = CGRect(x: side - 4, y: 0, width: 40, height: height)
            spinner.center = CGPoint(x: ping.frame.maxX - 10, y: height / 2)
            flag.frame = CGRect(x: ping.frame.maxX + 12, y: 0, width: 24, height: height)
            kind.sizeToFit()
            let tagWidth = kind.isHidden ? 0 : min(kind.bounds.width, 90)
            kind.frame = CGRect(x: bounds.width - side - tagWidth, y: 0, width: tagWidth, height: height)
            name.frame = CGRect(x: flag.frame.maxX + 6, y: 0, width: max(0, kind.frame.minX - flag.frame.maxX - 14), height: height)
        case .cards:
            ping.textAlignment = .right
            ping.frame = CGRect(x: bounds.width - side - 64, y: 0, width: 64, height: height)
            spinner.center = CGPoint(x: bounds.width - side - 10, y: height / 2)
            flag.frame = CGRect(x: side, y: 0, width: 24, height: height)
            kind.sizeToFit()
            let tagWidth = kind.isHidden ? 0 : min(kind.bounds.width + 10, 90)
            kind.frame = CGRect(x: ping.frame.minX - 8 - tagWidth, y: (height - 18) / 2, width: tagWidth, height: 18)
            name.frame = CGRect(x: flag.frame.maxX + 6, y: 0, width: max(0, kind.frame.minX - flag.frame.maxX - 14), height: height)
        case .ledger, .off:
            ping.textAlignment = .right
            ping.frame = CGRect(x: bounds.width - side - 64, y: 0, width: 64, height: height)
            spinner.center = CGPoint(x: bounds.width - side - 10, y: height / 2)
            flag.frame = CGRect(x: side, y: 0, width: 24, height: height)
            let textX = flag.frame.maxX + 8
            let textWidth = max(0, ping.frame.minX - textX - 8)
            if detail.isHidden {
                name.frame = CGRect(x: textX, y: 0, width: textWidth, height: height)
            } else {
                name.frame = CGRect(x: textX, y: 5, width: textWidth, height: 20)
                detail.frame = CGRect(x: textX, y: 25, width: textWidth, height: 15)
            }
        }
    }
}

// MARK: - Settings

/// The settings root under the bar: no large title, rows of 37 pt, the version near the
/// top. «tiles»: four outlined tiles with their values, then a plain list with the
/// version as a row of its own. «sections»: the version, a capsule «Общие · Сеть · Данные»
/// and only that part's rows.
enum TrialSettings {
    static let rowHeight: CGFloat = 37

    struct Row {
        let title: String
        var value: String?
        var action: (() -> Void)?
    }

    static func build(push: @escaping (UIViewController) -> Void, rebuild: @escaping () -> Void) -> [FormSection] {
        let library = App.shared.library
        let subscriptions = library.subscriptions.filter { !$0.isStandalone }.count
        let servers = library.subscriptions.reduce(0) { $0 + $1.nodes.count }
        let subscriptionsValue = subscriptions > 0 ? "\(subscriptions) · \(servers)" : "\(servers)"
        let theme = ["light": L("Светлая"), "dark": L("Тёмная")][Prefs.theme] ?? L("Системная")
        let language = ["ru": "Русский", "en": "English"][Prefs.language] ?? L("Системный")
        let pingMode = ["classic": L("Классика"), "alternative": L("Альтернативный")][Prefs.pingMode] ?? L("Основной")
        let updateHour = Prefs.subscriptionUpdateOptions.first { $0.value == String(Prefs.subscriptionUpdateHour) }?.title
        let onOff: (Bool) -> String = { $0 ? L("вкл") : L("выкл") }
        let version = AboutViewController.version

        func list(_ rows: [Row], header: String? = nil) -> FormSection {
            let height = CGFloat(rows.count) * rowHeight + (header == nil ? 0 : 30)
            return FormSection([.plain(height: height) { TrialSettingsList(rows, header: header) }])
        }

        switch Trial.settings {
        case .tiles:
            let tiles: [Row] = [
                Row(title: L("Тема"), value: theme) { push(AppearanceViewController()) },
                Row(title: L("Язык"), value: language) { push(LanguageViewController()) },
                Row(title: L("Подписки"), value: subscriptionsValue) { push(SubscriptionsViewController()) },
                Row(title: "Kill switch", value: onOff(Prefs.killSwitch)) { push(NetworkSettingsViewController(.connection)) },
            ]
            return [
                FormSection([.plain(height: TrialSettingsTiles.height) { TrialSettingsTiles(tiles) }]),
                list([
                    Row(title: L("Подключение")) { push(NetworkSettingsViewController(.connection)) },
                    Row(title: L("Блокировка рекламы"), value: onOff(Prefs.adBlocking)) { push(AdBlockViewController()) },
                    Row(title: "DNS", value: DNSViewController.currentTitle) { push(DNSViewController()) },
                    Row(title: L("Правила"), value: "\(Prefs.ruleGroups.count)") { push(RulesViewController()) },
                    Row(title: L("Версия"), value: version, action: nil),
                    Row(title: L("Внешний вид")) { push(AppearanceViewController()) },
                    Row(title: L("Резервные копии")) { push(BackupViewController()) },
                    Row(title: L("Журнал службы")) { push(ServiceLogViewController()) },
                    Row(title: L("Конфиденциальность")) { push(PrivacyViewController()) },
                    Row(title: L("О приложении")) { push(AboutViewController()) },
                ]),
            ]
        case .sections, .off:
            let index = min(max(UserDefaults.standard.integer(forKey: Trial.sectionKey), 0), 2)
            var result: [FormSection] = [
                FormSection([.plain(height: 26) {
                    let label = UILabel(version, font: Theme.font(12.5), color: .tertiaryLabel)
                    label.textAlignment = .center
                    return label
                }]),
                FormSection([.plain(height: SettingsSegments.height) {
                    SettingsSegments([L("Общие"), L("Сеть"), L("Данные")], selected: index) { chosen in
                        UserDefaults.standard.set(chosen, forKey: Trial.sectionKey)
                        Haptics.tap()
                        rebuild()
                    }
                }]),
            ]
            switch index {
            case 1:
                result.append(list([
                    Row(title: "Kill switch", value: onOff(Prefs.killSwitch)) { push(NetworkSettingsViewController(.connection)) },
                    Row(title: L("Блокировка рекламы"), value: onOff(Prefs.adBlocking)) { push(AdBlockViewController()) },
                ], header: L("Подключение")))
                result.append(list([
                    Row(title: L("Маршрутизация и DNS")) { push(NetworkSettingsViewController(.routing)) },
                    Row(title: "DNS", value: DNSViewController.currentTitle) { push(DNSViewController()) },
                    Row(title: L("Правила"), value: "\(Prefs.ruleGroups.count)") { push(RulesViewController()) },
                ], header: L("Маршрутизация")))
                result.append(list([
                    Row(title: L("Пинг"), value: pingMode) { push(NetworkSettingsViewController(.ping)) },
                ], header: L("Пинг")))
            case 2:
                result.append(list([
                    Row(title: L("Подписки"), value: subscriptionsValue) { push(SubscriptionsViewController()) },
                    Row(title: L("Обновление подписок"), value: Prefs.autoUpdateSubscriptions ? updateHour : onOff(false)) { push(NetworkSettingsViewController(.updates)) },
                    Row(title: L("Резервные копии")) { push(BackupViewController()) },
                    Row(title: L("Конфиденциальность")) { push(PrivacyViewController()) },
                ]))
            default:
                result.append(list([
                    Row(title: L("Тема"), value: theme) { push(AppearanceViewController()) },
                    Row(title: L("Язык"), value: language) { push(LanguageViewController()) },
                    Row(title: L("Внешний вид")) { push(AppearanceViewController()) },
                    Row(title: L("Журнал службы")) { push(ServiceLogViewController()) },
                    Row(title: L("О приложении")) { push(AboutViewController()) },
                ]))
            }
            return result
        }
    }
}

/// Four outlined tiles, two by two: a small grey name over the value.
final class TrialSettingsTiles: UIView {
    static let height: CGFloat = 2 * 56 + 8 + 8

    init(_ rows: [TrialSettings.Row]) {
        super.init(frame: .zero)
        var lines: [UIView] = []
        for pair in stride(from: 0, to: rows.count, by: 2) {
            let tiles = rows[pair ..< min(pair + 2, rows.count)].map(Self.tile)
            let line = UIStackView(.horizontal, spacing: 8, alignment: .fill, tiles)
            line.distribution = .fillEqually
            lines.append(line)
        }
        let stack = UIStackView(.vertical, spacing: 8, alignment: .fill, lines)
        stack.distribution = .fillEqually
        addSubview(stack)
        stack.pin(to: self, insets: UIEdgeInsets(top: 4, left: 0, bottom: 4, right: 0))
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    private static func tile(_ row: TrialSettings.Row) -> UIView {
        let control = TapControl()
        control.layer.borderWidth = 1
        control.layer.borderColor = UIColor.separator.cgColor
        control.layer.cornerRadius = 12
        control.onTap = { Haptics.item(); row.action?() }
        let name = UILabel(row.title, font: Theme.font(12), color: .secondaryLabel)
        let value = UILabel(row.value ?? "", font: Theme.font(15, .semibold))
        value.adjustsFontSizeToFitWidth = true
        value.minimumScaleFactor = 0.8
        let stack = UIStackView(.vertical, spacing: 2, alignment: .leading, [name, value])
        stack.isUserInteractionEnabled = false
        control.addSubview(stack)
        stack.pin(to: control, insets: UIEdgeInsets(top: 9, left: 12, bottom: 9, right: 10))
        control.isAccessibilityElement = true
        control.accessibilityLabel = [row.title, row.value].compactMap { $0 }.joined(separator: ", ")
        control.accessibilityTraits = .button
        return control
    }
}

/// A plain list: rows of 37 pt with fine lines, the value grey on the right; an optional
/// small heading above.
final class TrialSettingsList: UIView {
    init(_ rows: [TrialSettings.Row], header: String?) {
        super.init(frame: .zero)
        var views: [UIView] = []
        if let header {
            let label = UILabel(header.uppercased(), font: Theme.font(12, .medium), color: .secondaryLabel)
            let box = UIView()
            box.addSubview(label)
            label.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                label.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 4),
                label.bottomAnchor.constraint(equalTo: box.bottomAnchor, constant: -6),
                box.heightAnchor.constraint(equalToConstant: 30),
            ])
            views.append(box)
        }
        for (index, row) in rows.enumerated() {
            views.append(Self.row(row, last: index == rows.count - 1))
        }
        let stack = UIStackView(.vertical, spacing: 0, alignment: .fill, views)
        addSubview(stack)
        stack.pin(to: self, insets: .zero)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    private static func row(_ row: TrialSettings.Row, last: Bool) -> UIView {
        let control = TapControl()
        control.pressScale = 1
        control.isEnabled = row.action != nil
        control.onTap = { Haptics.item(); row.action?() }
        let title = UILabel(row.title, font: Theme.font(15))
        let value = UILabel(row.value ?? "", font: Theme.font(15), color: .secondaryLabel)
        value.textAlignment = .right
        title.setContentCompressionResistancePriority(.required, for: .horizontal)
        var parts: [UIView] = [title, value]
        if row.action != nil {
            let chevron = UIImageView(image: UIImage(systemName: "chevron.right", withConfiguration: UIImage.SymbolConfiguration(pointSize: 11, weight: .semibold)))
            chevron.tintColor = .tertiaryLabel
            chevron.setContentHuggingPriority(.required, for: .horizontal)
            parts.append(chevron)
        }
        let stack = UIStackView(.horizontal, spacing: 8, alignment: .center, parts)
        stack.isUserInteractionEnabled = false
        control.addSubview(stack)
        stack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            control.heightAnchor.constraint(equalToConstant: TrialSettings.rowHeight),
            stack.leadingAnchor.constraint(equalTo: control.leadingAnchor, constant: 4),
            stack.trailingAnchor.constraint(equalTo: control.trailingAnchor, constant: -4),
            stack.centerYAnchor.constraint(equalTo: control.centerYAnchor),
        ])
        if !last {
            let line = Trial.hairline()
            control.addSubview(line)
            NSLayoutConstraint.activate([
                line.leadingAnchor.constraint(equalTo: control.leadingAnchor, constant: 4),
                line.trailingAnchor.constraint(equalTo: control.trailingAnchor),
                line.bottomAnchor.constraint(equalTo: control.bottomAnchor),
            ])
        }
        control.isAccessibilityElement = true
        control.accessibilityLabel = [row.title, row.value].compactMap { $0 }.joined(separator: ", ")
        control.accessibilityTraits = row.action != nil ? .button : .staticText
        return control
    }
}
#endif
