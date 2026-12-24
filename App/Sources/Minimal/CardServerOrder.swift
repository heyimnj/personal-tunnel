import TunnelCore
import UIKit

/// PTLab 3.24 (the owner, 14.12: «Порядок серверов» has to change — the mock-up's variant 1):
/// the order on the inner pages' look. A card «Сортировка» (by name or by hand, a mark on the
/// chosen), then one card of the subscriptions: each one folds open into its servers right
/// under it. Moved by the handles on the right; a pin pins. The same `Arrangement` as
/// `ModernServerOrderViewController`, which the app keeps.
/// PTLab 3.25 (the owner chose the mock-ups' variant 4, «compact»): the sorting is two
/// segments; a subscription is a line with the accent marker, its count and «⌄»; its servers
/// are short lines (a flag and a name) under it; the pin is small, grey when free and dark
/// when pinned, with no glow. A big subscription folds open smoothly: only the rows that can
/// be seen move, the rest are put in at once below the screen.
final class CardServerOrderViewController: UITableViewController {
    private enum Row {
        case subscription(Subscription)
        case server(Subscription, ServerNode)
    }

    private var subscriptions: [Subscription] = []
    private var servers: [Int64: [ServerNode]] = [:]
    private var labels: [Int64: [String: ServerLabels.Label]] = [:]
    private var unfolded = Set<Int64>()
    /// While a subscription folds: how many of its servers are in the table so far.
    private var limit: [Int64: Int] = [:]
    private var folding = false
    private var rows: [Row] = []
    private var wallpaper: UIImageView?
    private static let note = L("Закреплённые серверы остаются сверху. Ручной порядок сохраняется при выборе сервера. Перетаскивание включает ручной порядок.")

    init() {
        super.init(style: .insetGrouped)
        title = L("Порядок серверов")
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    /// PTLab 3.33: the page's background under its title, not the system's blur (`TopVeil`).
    override func loadView() { tableView = FormTableView(frame: .zero, style: .insetGrouped) }

    override func viewDidLoad() {
        super.viewDidLoad()
        veilTop(dressed: true)
        tableView.backgroundColor = Theme.background
        InnerLook.background(tableView, holder: &wallpaper)
        tableView.separatorStyle = .none
        tableView.isEditing = true
        tableView.allowsSelectionDuringEditing = true
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 56
        view.tintColor = Theme.accentInk
        navigationItem.largeTitleDisplayMode = .never
        navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .done, target: self, action: #selector(close))
        reload()
    }

    @objc private func close() { dismiss(animated: true) }

    private func reload() {
        let arrangement = Prefs.arrangement
        let store = App.shared.store
        subscriptions = arrangement.sorted(App.shared.library.subscriptions.filter { !$0.nodes.isEmpty }, key: { Arrangement.subscription($0.id) }, name: { $0.name })
        servers = [:]
        labels = [:]
        for subscription in subscriptions where !subscription.isStandalone {
            let names = store.labels(for: subscription)
            labels[subscription.id] = names
            servers[subscription.id] = arrangement.sorted(subscription.nodes, key: { Arrangement.server(subscription.id, $0.id) }, name: { names[$0.id]?.text ?? $0.name })
        }
        rows = flatten()
        tableView.reloadData()
    }

    private func flatten() -> [Row] {
        var result: [Row] = []
        for subscription in subscriptions {
            result.append(.subscription(subscription))
            if unfolded.contains(subscription.id) {
                let list = servers[subscription.id] ?? []
                result += list.prefix(limit[subscription.id] ?? list.count).map { .server(subscription, $0) }
            }
        }
        return result
    }

    private func key(_ row: Row) -> String {
        switch row {
        case let .subscription(subscription): return Arrangement.subscription(subscription.id)
        case let .server(subscription, node): return Arrangement.server(subscription.id, node.id)
        }
    }

    // MARK: Table

    override func numberOfSections(in _: UITableView) -> Int { 2 }

    override func tableView(_: UITableView, numberOfRowsInSection section: Int) -> Int { section == 0 ? 1 : rows.count }

    override func tableView(_: UITableView, titleForHeaderInSection section: Int) -> String? {
        section == 0 ? L("Сортировка") : L("Подписки")
    }

    override func tableView(_: UITableView, titleForFooterInSection section: Int) -> String? { section == 0 ? Self.note : nil }

    override func tableView(_: UITableView, willDisplayHeaderView view: UIView, forSection _: Int) {
        (view as? UITableViewHeaderFooterView)?.textLabel?.font = Theme.font(13)
    }

    override func tableView(_: UITableView, willDisplayFooterView view: UIView, forSection _: Int) {
        (view as? UITableViewHeaderFooterView)?.textLabel?.font = Theme.font(13)
    }

    override func tableView(_ tableView: UITableView, willDisplay cell: UITableViewCell, forRowAt indexPath: IndexPath) {
        InnerLook.dress(cell, at: indexPath, in: tableView)
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
        cell.backgroundColor = FormViewController.cellColor
        cell.selectionStyle = .default
        if indexPath.section == 0 {
            // Variant 4: «По имени | Вручную» as two segments in one row.
            let segments = UISegmentedControl(items: [L("По имени"), L("Вручную")])
            segments.selectedSegmentIndex = Prefs.arrangement.byName ? 0 : 1
            segments.setTitleTextAttributes([.font: Theme.font(14, .medium), .foregroundColor: UIColor.secondaryLabel], for: .normal)
            segments.setTitleTextAttributes([.font: Theme.font(14, .semibold), .foregroundColor: Theme.text], for: .selected)
            segments.addAction(UIAction { [weak self, weak segments] _ in
                guard let self, let segments else { return }
                let byName = segments.selectedSegmentIndex == 0
                guard Prefs.arrangement.byName != byName else { return }
                Haptics.selection()
                var next = Prefs.arrangement
                next.byName = byName
                Prefs.arrangement = next
                UIView.transition(with: self.tableView, duration: 0.2, options: [.transitionCrossDissolve, .allowUserInteraction]) { self.reload() }
            }, for: .valueChanged)
            segments.translatesAutoresizingMaskIntoConstraints = false
            cell.contentView.addSubview(segments)
            NSLayoutConstraint.activate([
                segments.leadingAnchor.constraint(equalTo: cell.contentView.leadingAnchor, constant: 10),
                segments.trailingAnchor.constraint(equalTo: cell.contentView.trailingAnchor, constant: -10),
                segments.topAnchor.constraint(equalTo: cell.contentView.topAnchor, constant: 8),
                segments.bottomAnchor.constraint(equalTo: cell.contentView.bottomAnchor, constant: -8),
                segments.heightAnchor.constraint(equalToConstant: 34),
            ])
            cell.selectionStyle = .none
            cell.showsReorderControl = false
            return cell
        }
        let row = rows[indexPath.row]
        let line: UIStackView
        switch row {
        case let .subscription(subscription):
            if subscription.isStandalone, let node = subscription.nodes.first {
                let label = App.shared.store.label(of: node, in: subscription)
                line = Self.serverLine(name: label.text, flag: Theme.flag(label.countryCode), inset: false)
            } else {
                // The accent marker, as the subscriptions' on the home screen.
                let marker = UIView()
                marker.backgroundColor = Theme.accentInk
                marker.layer.cornerRadius = 2
                marker.translatesAutoresizingMaskIntoConstraints = false
                NSLayoutConstraint.activate([marker.widthAnchor.constraint(equalToConstant: 4), marker.heightAnchor.constraint(equalToConstant: 22)])
                let name = UILabel(subscription.name, font: Theme.font(17), color: Theme.text)
                name.lineBreakMode = .byTruncatingTail
                name.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
                let count = UILabel("\(subscription.nodes.count)", font: Theme.font(15), color: .secondaryLabel)
                count.setContentCompressionResistancePriority(.required, for: .horizontal)
                let chevron = UIImageView(image: UIImage(systemName: "chevron.down", withConfiguration: UIImage.SymbolConfiguration(pointSize: 12, weight: .semibold)))
                chevron.tintColor = .tertiaryLabel
                chevron.setContentHuggingPriority(.required, for: .horizontal)
                if unfolded.contains(subscription.id) { chevron.transform = CGAffineTransform(rotationAngle: .pi - 0.0001) }
                chevron.tag = 7
                line = UIStackView(.horizontal, spacing: 8, alignment: .center, [marker, name, UIView(), count, chevron])
                line.setCustomSpacing(12, after: marker)
                cell.accessibilityValue = Format.plural(subscription.nodes.count, L("сервер"), L("сервера"), L("серверов"))
            }
        case let .server(subscription, node):
            let label = labels[subscription.id]?[node.id] ?? ServerLabels.Label(text: node.name, countryCode: nil)
            line = Self.serverLine(name: label.text, flag: Theme.flag(label.countryCode), inset: true)
            cell.selectionStyle = .none
        }
        let isServer: Bool
        if case .server = row { isServer = true } else { isServer = false }
        cell.contentView.addSubview(line)
        line.pin(to: cell.contentView, insets: UIEdgeInsets(top: isServer ? 4 : 10, left: 16, bottom: isServer ? 4 : 10, right: 6))
        line.heightAnchor.constraint(greaterThanOrEqualToConstant: isServer ? 32 : 36).isActive = true
        let key = self.key(row)
        cell.editingAccessoryView = pinButton(pinned: Prefs.arrangement.isPinned(key)) { [weak self] in self?.togglePin(key) }
        cell.showsReorderControl = true
        cell.accessibilityLabel = (line.arrangedSubviews.compactMap { $0 as? UILabel }.first { !($0.text ?? "").isEmpty })?.text
        return cell
    }

    /// A server: its flag and its name, one short line.
    private static func serverLine(name text: String, flag: String?, inset: Bool) -> UIStackView {
        let name = UILabel(text, font: Theme.font(16), color: Theme.text)
        name.lineBreakMode = .byTruncatingTail
        name.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let lead: UIView
        if let flag {
            lead = UILabel(flag, font: .systemFont(ofSize: 19))
        } else {
            let globe = UIImageView(image: MinimalIcons.unplaced(19))
            globe.tintColor = .secondaryLabel
            globe.contentMode = .center
            lead = globe
        }
        lead.translatesAutoresizingMaskIntoConstraints = false
        lead.widthAnchor.constraint(equalToConstant: 26).isActive = true
        let line = UIStackView(.horizontal, spacing: 10, alignment: .center, [lead, name])
        if inset {
            line.isLayoutMarginsRelativeArrangement = true
            line.layoutMargins = UIEdgeInsets(top: 0, left: 16, bottom: 0, right: 0)
        }
        return line
    }

    /// Variant 4's pin: small, grey when free, dark when pinned; no circle, no glow.
    private func pinButton(pinned: Bool, action: @escaping () -> Void) -> UIView {
        let pin = UIButton(type: .system)
        pin.frame = CGRect(x: 0, y: 0, width: 30, height: 30)
        pin.setImage(UIImage(systemName: pinned ? "pin.fill" : "pin", withConfiguration: UIImage.SymbolConfiguration(pointSize: 11, weight: .medium)), for: .normal)
        pin.tintColor = pinned ? Theme.text : UIColor.tertiaryLabel.withAlphaComponent(0.5)
        pin.accessibilityLabel = pinned ? L("Открепить") : L("Закрепить")
        pin.addAction(UIAction { _ in action() }, for: .touchUpInside)
        return pin
    }

    private func togglePin(_ key: String) {
        Haptics.selection()
        var next = Prefs.arrangement
        next.togglePin(key)
        Prefs.arrangement = next
        UIView.transition(with: tableView, duration: 0.25, options: [.transitionCrossDissolve, .allowUserInteraction]) { self.reload() }
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        if indexPath.section == 0 { return }
        guard case let .subscription(subscription) = rows[indexPath.row], !subscription.isStandalone else { return }
        fold(subscription, at: indexPath)
    }

    /// A subscription folds open into its servers under it, or folds them away.
    /// PTLab 3.25 (the owner: big ones folded in jerks): only the rows that can be seen are
    /// animated; the rest go in (or out) at once, below the screen, where nothing shows it.
    private func fold(_ subscription: Subscription, at path: IndexPath) {
        guard !folding else { return }
        let id = subscription.id
        let open = !unfolded.contains(id)
        let all = servers[id]?.count ?? 0
        let head = tableView.rectForRow(at: path)
        let room = max(0, tableView.contentOffset.y + tableView.bounds.height - head.maxY)
        let seen = min(all, Int(room / 32) + 2)
        let paths: (Range<Int>) -> [IndexPath] = { range in range.map { IndexPath(row: path.row + 1 + $0, section: 1) } }
        Haptics.item()
        folding = true
        if let chevron = tableView.cellForRow(at: path)?.contentView.viewWithTag(7) {
            UIView.animate(withDuration: 0.35, delay: 0, usingSpringWithDamping: 0.85, initialSpringVelocity: 0, options: [.beginFromCurrentState]) {
                chevron.transform = open ? CGAffineTransform(rotationAngle: .pi - 0.0001) : .identity
            }
        }
        if open {
            unfolded.insert(id)
            limit[id] = seen
            rows = flatten()
            tableView.performBatchUpdates {
                tableView.insertRows(at: paths(0 ..< seen), with: .fade)
            } completion: { _ in
                self.limit[id] = nil
                if all > seen {
                    self.rows = self.flatten()
                    UIView.performWithoutAnimation { self.tableView.insertRows(at: paths(seen ..< all), with: .none) }
                }
                self.folding = false
                InnerLook.settle(self.tableView)
            }
        } else {
            if all > seen {
                limit[id] = seen
                rows = flatten()
                UIView.performWithoutAnimation { tableView.deleteRows(at: paths(seen ..< all), with: .none) }
            }
            unfolded.remove(id)
            limit[id] = nil
            rows = flatten()
            tableView.performBatchUpdates {
                tableView.deleteRows(at: paths(0 ..< min(seen, all)), with: .fade)
            } completion: { _ in
                self.folding = false
                InnerLook.settle(self.tableView)
            }
        }
        InnerLook.settle(tableView)
    }

    // MARK: Moving

    override func tableView(_: UITableView, editingStyleForRowAt _: IndexPath) -> UITableViewCell.EditingStyle { .none }
    override func tableView(_: UITableView, shouldIndentWhileEditingRowAt _: IndexPath) -> Bool { false }
    override func tableView(_: UITableView, canMoveRowAt indexPath: IndexPath) -> Bool { indexPath.section == 1 }

    override func tableView(_ tableView: UITableView, targetIndexPathForMoveFromRowAt source: IndexPath, toProposedIndexPath proposed: IndexPath) -> IndexPath {
        guard source.section == 1 else { return source }
        var place = proposed.section == 1 ? proposed.row : (proposed.section < 1 ? 0 : rows.count - 1)
        var others = rows
        let moving = others.remove(at: source.row)
        switch moving {
        case .subscription:
            // Between subscriptions only: never inside another's servers.
            func fits(_ index: Int) -> Bool {
                guard index < others.count else { return true }
                if case .subscription = others[index] { return true }
                return false
            }
            if !fits(place) {
                let down = (place ... others.count).first(where: fits) ?? others.count
                let up = (0 ... place).reversed().first(where: fits) ?? 0
                place = (down - place) <= (place - up) ? down : up
            }
        case let .server(subscription, _):
            // Among the servers of its own subscription only.
            guard let head = others.firstIndex(where: { if case let .subscription(owner) = $0 { return owner.id == subscription.id }; return false }) else { return source }
            let count = servers[subscription.id]?.count ?? 1
            place = min(max(place, head + 1), head + count)
        }
        let target = IndexPath(row: place, section: 1)
        InnerLook.reorder(tableView, from: source, to: target)
        return target
    }

    override func tableView(_: UITableView, moveRowAt source: IndexPath, to destination: IndexPath) {
        guard source.section == 1, destination.section == 1 else { return }
        var next = rows
        let moved = next.remove(at: source.row)
        next.insert(moved, at: destination.row)
        var arrangement = Prefs.arrangement
        switch moved {
        case .subscription:
            let old = subscriptions.map { Arrangement.subscription($0.id) }
            let keys: [String] = next.compactMap { if case let .subscription(subscription) = $0 { return Arrangement.subscription(subscription.id) }; return nil }
            arrangement.setManualOrder(keys, replacing: old)
        case let .server(subscription, _):
            let old = (servers[subscription.id] ?? []).map { Arrangement.server(subscription.id, $0.id) }
            let keys: [String] = next.compactMap { if case let .server(owner, node) = $0, owner.id == subscription.id { return Arrangement.server(owner.id, node.id) }; return nil }
            arrangement.setManualOrder(keys, replacing: old)
        }
        Prefs.arrangement = arrangement
        // The order set by hand is what the servers sheet shows now.
        Prefs.sortByLatency = false
        Prefs.sortByRecent = false
        Haptics.selection()
        // A subscription moved: its servers follow it once the drop has settled.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            guard let self else { return }
            UIView.transition(with: self.tableView, duration: 0.2, options: [.transitionCrossDissolve, .allowUserInteraction]) { self.reload() }
        }
    }
}
