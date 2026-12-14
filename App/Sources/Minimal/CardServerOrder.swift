import TunnelCore
import UIKit

/// PTLab 3.24 (the owner, 14.12: «Порядок серверов» has to change — the mock-up's variant 1):
/// the order on the inner pages' look. A card «Сортировка» (by name or by hand, a mark on the
/// chosen), then one card of the subscriptions: each one folds open into its servers right
/// under it. Moved by the handles on the right; a pin pins. The same `Arrangement` as
/// `ModernServerOrderViewController`, which the app keeps.
final class CardServerOrderViewController: UITableViewController {
    private enum Row {
        case subscription(Subscription)
        case server(Subscription, ServerNode)
    }

    private var subscriptions: [Subscription] = []
    private var servers: [Int64: [ServerNode]] = [:]
    private var labels: [Int64: [String: ServerLabels.Label]] = [:]
    private var unfolded = Set<Int64>()
    private var rows: [Row] = []
    private var wallpaper: UIImageView?
    private static let note = L("Закреплённые серверы остаются сверху. Ручной порядок сохраняется при выборе сервера. Перетаскивание включает ручной порядок.")

    init() {
        super.init(style: .insetGrouped)
        title = L("Порядок серверов")
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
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
                result += (servers[subscription.id] ?? []).map { .server(subscription, $0) }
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

    override func tableView(_: UITableView, numberOfRowsInSection section: Int) -> Int { section == 0 ? 2 : rows.count }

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
            let byName = indexPath.row == 0
            let sign = byName ? "textformat.abc" : "hand.draw"
            var content = cell.defaultContentConfiguration()
            content.text = byName ? L("По имени") : L("Вручную")
            content.textProperties.font = Theme.font(17)
            content.textProperties.color = Theme.text
            content.image = FormViewController.icon(sign, tint: FormViewController.signTint(sign))
            cell.contentConfiguration = content
            let chosen = Prefs.arrangement.byName == byName
            let mark = UIImageView(image: UIImage(systemName: "checkmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold)))
            mark.tintColor = Theme.accentInk
            mark.isHidden = !chosen
            cell.editingAccessoryView = mark
            cell.showsReorderControl = false
            cell.accessibilityTraits = chosen ? [.button, .selected] : [.button]
            return cell
        }
        let row = rows[indexPath.row]
        let line: UIStackView
        switch row {
        case let .subscription(subscription):
            if subscription.isStandalone, let node = subscription.nodes.first {
                let label = App.shared.store.label(of: node, in: subscription)
                line = Self.serverLine(name: label.text, flag: Theme.flag(label.countryCode), badges: node.facts.badges, inset: false)
            } else {
                let name = UILabel(subscription.name, font: Theme.font(17, .semibold), color: Theme.text)
                name.lineBreakMode = .byTruncatingTail
                name.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
                let count = UILabel("\(subscription.nodes.count)", font: Theme.font(15), color: .secondaryLabel)
                count.setContentCompressionResistancePriority(.required, for: .horizontal)
                let chevron = UIImageView(image: UIImage(systemName: "chevron.down", withConfiguration: UIImage.SymbolConfiguration(pointSize: 12, weight: .semibold)))
                chevron.tintColor = .tertiaryLabel
                chevron.setContentHuggingPriority(.required, for: .horizontal)
                if unfolded.contains(subscription.id) { chevron.transform = CGAffineTransform(rotationAngle: .pi - 0.0001) }
                chevron.tag = 7
                line = UIStackView(.horizontal, spacing: 8, alignment: .center, [name, UIView(), count, chevron])
                cell.accessibilityValue = Format.plural(subscription.nodes.count, L("сервер"), L("сервера"), L("серверов"))
            }
        case let .server(subscription, node):
            let label = labels[subscription.id]?[node.id] ?? ServerLabels.Label(text: node.name, countryCode: nil)
            line = Self.serverLine(name: label.text, flag: Theme.flag(label.countryCode), badges: node.facts.badges, inset: true)
            cell.selectionStyle = .none
        }
        cell.contentView.addSubview(line)
        line.pin(to: cell.contentView, insets: UIEdgeInsets(top: 10, left: 16, bottom: 10, right: 6))
        line.heightAnchor.constraint(greaterThanOrEqualToConstant: 36).isActive = true
        let key = self.key(row)
        cell.editingAccessoryView = pinButton(pinned: Prefs.arrangement.isPinned(key)) { [weak self] in self?.togglePin(key) }
        cell.showsReorderControl = true
        cell.accessibilityLabel = (line.arrangedSubviews.compactMap { $0 as? UILabel }.first { !($0.text ?? "").isEmpty })?.text
        return cell
    }

    private static func serverLine(name text: String, flag: String?, badges tags: [String], inset: Bool) -> UIStackView {
        let name = UILabel(text, font: Theme.font(17, .medium), color: Theme.text)
        name.lineBreakMode = .byTruncatingTail
        name.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        var texts: [UIView] = [name]
        if !tags.isEmpty {
            let badges = BadgeRow()
            badges.set(tags)
            badges.heightAnchor.constraint(equalToConstant: 17).isActive = true
            texts.append(badges)
        }
        let text = UIStackView(.vertical, spacing: 5, alignment: .leading, texts)
        let lead: UIView
        if let flag {
            lead = UILabel(flag, font: .systemFont(ofSize: 22))
        } else {
            let globe = UIImageView(image: MinimalIcons.unplaced(22))
            globe.tintColor = .secondaryLabel
            globe.contentMode = .center
            lead = globe
        }
        lead.translatesAutoresizingMaskIntoConstraints = false
        lead.widthAnchor.constraint(equalToConstant: 30).isActive = true
        let line = UIStackView(.horizontal, spacing: 10, alignment: .center, [lead, text])
        if inset {
            line.isLayoutMarginsRelativeArrangement = true
            line.layoutMargins = UIEdgeInsets(top: 0, left: 14, bottom: 0, right: 0)
        }
        return line
    }

    private func pinButton(pinned: Bool, action: @escaping () -> Void) -> UIView {
        let back = UIView(frame: CGRect(x: 0, y: 0, width: 34, height: 34))
        back.layer.cornerRadius = 17
        back.backgroundColor = pinned ? Theme.accent.withAlphaComponent(0.14) : .clear
        let pin = UIButton(type: .system)
        pin.setImage(UIImage(systemName: pinned ? "pin.fill" : "pin", withConfiguration: UIImage.SymbolConfiguration(pointSize: 14, weight: .semibold)), for: .normal)
        pin.tintColor = pinned ? Theme.accentInk : .tertiaryLabel
        pin.frame = back.bounds
        pin.accessibilityLabel = pinned ? L("Открепить") : L("Закрепить")
        pin.addAction(UIAction { _ in action() }, for: .touchUpInside)
        back.addSubview(pin)
        return back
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
        if indexPath.section == 0 {
            let byName = indexPath.row == 0
            guard Prefs.arrangement.byName != byName else { return }
            Haptics.selection()
            var next = Prefs.arrangement
            next.byName = byName
            Prefs.arrangement = next
            UIView.transition(with: tableView, duration: 0.2, options: [.transitionCrossDissolve, .allowUserInteraction]) { self.reload() }
            return
        }
        guard case let .subscription(subscription) = rows[indexPath.row], !subscription.isStandalone else { return }
        fold(subscription, at: indexPath)
    }

    /// A subscription folds open into its servers under it, or folds them away.
    private func fold(_ subscription: Subscription, at path: IndexPath) {
        let open = !unfolded.contains(subscription.id)
        if open { unfolded.insert(subscription.id) } else { unfolded.remove(subscription.id) }
        Haptics.item()
        let count = servers[subscription.id]?.count ?? 0
        let paths = (0 ..< count).map { IndexPath(row: path.row + 1 + $0, section: 1) }
        rows = flatten()
        if let chevron = tableView.cellForRow(at: path)?.contentView.viewWithTag(7) {
            UIView.animate(withDuration: 0.35, delay: 0, usingSpringWithDamping: 0.85, initialSpringVelocity: 0, options: [.beginFromCurrentState]) {
                chevron.transform = open ? CGAffineTransform(rotationAngle: .pi - 0.0001) : .identity
            }
        }
        tableView.performBatchUpdates {
            if open { tableView.insertRows(at: paths, with: .fade) } else { tableView.deleteRows(at: paths, with: .fade) }
        } completion: { _ in
            InnerLook.settle(self.tableView)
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
