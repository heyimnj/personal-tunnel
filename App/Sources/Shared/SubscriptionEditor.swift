import TunnelCore
import UIKit

/// «Редактировать» on a subscription: its name and the order of its servers.
/// Nothing changes until the check mark: then the name is saved and a moved order
/// becomes the manual order the server list shows (pinned servers stay on top).
final class SubscriptionEditorViewController: UITableViewController {
    private static let pinTag = 0x5054_7069
    private let subscriptionID: Int64
    private var name: String
    private var nodes: [ServerNode]
    private let originalKeys: [String]
    private var moved = false
    private let labels: [String: ServerLabels.Label]
    /// The list redraws in the new order.
    var onSaved: (() -> Void)?
    /// PTLab 3.22: the inner pages' variant (nil — the classic style): 1 signs in colour,
    /// 2 the name above the field and the sorting as segments, 3 a big name and the
    /// sorting as pills, 4 sorting and saving in a glass bar at the bottom.
    private let look = Trial.innerOn
    private let dock = FormDock()

    static func wrapped(_ subscription: Subscription, onSaved: (() -> Void)? = nil) -> UINavigationController {
        let editor = SubscriptionEditorViewController(subscription)
        editor.onSaved = onSaved
        let navigation = UINavigationController(rootViewController: editor)
        navigation.overrideUserInterfaceStyle = Theme.userInterfaceStyle
        return navigation
    }

    init(_ subscription: Subscription) {
        subscriptionID = subscription.id
        name = subscription.name
        let labels = App.shared.store.labels(for: subscription)
        self.labels = labels
        nodes = Prefs.arrangement.sorted(subscription.nodes, key: { Arrangement.server(subscription.id, $0.id) }, name: { labels[$0.id]?.text ?? $0.name })
        originalKeys = nodes.map { Arrangement.server(subscription.id, $0.id) }
        super.init(style: .insetGrouped)
        title = L("Редактировать")
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    /// PTLab 3.33: the page's background under its title, not the system's blur (`TopVeil`).
    override func loadView() { tableView = FormTableView.page() }

    override func viewDidLoad() {
        super.viewDidLoad()
        veilTop(dressed: true)
        tableView.backgroundColor = Theme.background
        // PTLab 3.23: Home's background and the outer settings' capsules.
        InnerLook.background(tableView, holder: &wallpaper)
        if InnerLook.on { tableView.separatorStyle = .none }
        view.tintColor = Theme.accentInk
        tableView.keyboardDismissMode = .interactive
        // Reorder handles only on the servers (rows of section 2).
        tableView.isEditing = true
        tableView.allowsSelectionDuringEditing = true
        let close = UIBarButtonItem(image: UIImage(systemName: "xmark"), primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
        close.accessibilityLabel = L("Отмена")
        close.tintColor = .label
        let save = UIBarButtonItem(image: UIImage(systemName: "checkmark"), primaryAction: UIAction { [weak self] _ in self?.save() })
        save.accessibilityLabel = L("Сохранить")
        if #available(iOS 26.0, *) {
            save.style = .prominent
            save.tintColor = Theme.accentInk
        }
        navigationItem.leftBarButtonItem = close
        if look == .dock {
            dock.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(dock)
            if let parent = navigationController?.view {
                dock.removeFromSuperview()
                parent.addSubview(dock)
                NSLayoutConstraint.activate([
                    dock.leadingAnchor.constraint(equalTo: parent.leadingAnchor, constant: 16),
                    dock.trailingAnchor.constraint(equalTo: parent.trailingAnchor, constant: -16),
                    dock.bottomAnchor.constraint(equalTo: parent.safeAreaLayoutGuide.bottomAnchor, constant: -8),
                    dock.heightAnchor.constraint(equalToConstant: FormDock.height),
                ])
            }
            tableView.contentInset.bottom = FormDock.inset
            dock.show([
                InfoLook.Action(symbol: "textformat.abc", title: L("По имени")) { [weak self] in self?.sortByName() },
                InfoLook.Action(symbol: "speedometer", title: L("По задержке")) { [weak self] in self?.sortByLatency() },
                InfoLook.Action(symbol: "checkmark", title: L("Сохранить")) { [weak self] in self?.save() },
            ])
        } else {
            navigationItem.rightBarButtonItem = save
        }
    }

    private func save() {
        view.endEditing(true)
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            Haptics.result(false)
            App.shared.notice.value = L("Название не может быть пустым.")
            return
        }
        if trimmed != App.shared.library.subscription(subscriptionID)?.name {
            App.shared.rename(subscription: subscriptionID, to: trimmed)
        }
        if moved {
            var next = Prefs.arrangement
            next.setManualOrder(nodes.map { Arrangement.server(subscriptionID, $0.id) }, replacing: originalKeys)
            Prefs.arrangement = next
            // The order just set is what the list should show.
            Prefs.sortByLatency = false
            Prefs.sortByRecent = false
        }
        onSaved?()
        Haptics.result(true)
        dismiss(animated: true)
    }

    // MARK: Sorting shortcuts

    private func sortByName() {
        nodes.sort { title($0).localizedStandardCompare(title($1)) == .orderedAscending }
        reordered()
    }

    private func sortByLatency() {
        let latency = App.shared.latency
        nodes = nodes.enumerated().sorted { left, right in
            let l = latency.entry(subscriptionID, left.element.id)?.result.milliseconds ?? Int.max
            let r = latency.entry(subscriptionID, right.element.id)?.result.milliseconds ?? Int.max
            return l != r ? l < r : left.offset < right.offset
        }.map(\.element)
        reordered()
    }

    private func reordered() {
        moved = true
        Haptics.selection()
        InnerLook.settle(tableView)
        tableView.reloadSections(IndexSet(integer: 2), with: .automatic)
    }

    private func title(_ node: ServerNode) -> String { labels[node.id]?.text ?? node.name }

    // MARK: Table

    override func numberOfSections(in _: UITableView) -> Int { 3 }

    override func tableView(_: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch section {
        case 0: return 1
        case 1:
            switch look {
            case .compact?, .big?: return 1
            case .dock?: return 0
            default: return 2
            }
        default: return nodes.count
        }
    }

    override func tableView(_: UITableView, titleForHeaderInSection section: Int) -> String? {
        switch section {
        case 1: return look == .dock ? nil : L("Порядок серверов")
        case 2: return Lf("Серверы: %@", "\(nodes.count)")
        default: return nil
        }
    }

    override func tableView(_: UITableView, titleForFooterInSection section: Int) -> String? {
        section == 2 ? L("Перетащите сервер за полоски справа. Закреплённые серверы остаются сверху. Новый порядок включает ручную сортировку.") : nil
    }

    /// PTLab 3.41: the groups' names and the note in the app's own font, as on the other pages.
    override func tableView(_: UITableView, willDisplayHeaderView view: UIView, forSection _: Int) {
        if Trial.appearance { FormViewController.applyFont(to: view) }
    }

    override func tableView(_: UITableView, willDisplayFooterView view: UIView, forSection _: Int) {
        if Trial.appearance { FormViewController.applyFont(to: view) }
    }

    override func tableView(_ tableView: UITableView, viewForFooterInSection section: Int) -> UIView? {
        FormViewController.note(self.tableView(tableView, titleForFooterInSection: section))
    }

    private var wallpaper: UIImageView?

    override func tableView(_ tableView: UITableView, willDisplay cell: UITableViewCell, forRowAt indexPath: IndexPath) {
        InnerLook.dress(cell, at: indexPath, in: tableView)
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        cell.backgroundColor = FormViewController.cellColor
        cell.selectionStyle = .none
        switch indexPath.section {
        case 0:
            let icon = UIImageView(image: look == nil ? FormViewController.icon("tag") : FormViewController.icon("tag", tint: FormViewController.signTint("tag")))
            icon.setContentHuggingPriority(.required, for: .horizontal)
            if look == .compact || look == .big {
                // 2: the name small above the field; 3: a big name.
                let big = look == .big
                let label = UILabel(L("Название"), font: Theme.font(12), color: .secondaryLabel)
                let field = UITextField()
                field.text = name
                field.font = big ? Theme.fixed(24, .bold) : Theme.font(17)
                field.textColor = Theme.text
                field.clearButtonMode = .whileEditing
                field.returnKeyType = .done
                field.addAction(UIAction { [weak self, weak field] _ in self?.name = field?.text ?? "" }, for: .editingChanged)
                field.addAction(UIAction { [weak field] _ in field?.resignFirstResponder() }, for: .editingDidEndOnExit)
                let column = UIStackView(.vertical, spacing: big ? 4 : 2, alignment: .fill, [label, field])
                cell.contentView.addSubview(column)
                column.pin(to: cell.contentView, insets: UIEdgeInsets(top: big ? 14 : 9, left: 20, bottom: big ? 14 : 9, right: 16))
                return cell
            }
            let label = UILabel(L("Название"), font: Theme.font(17), color: Theme.text)
            label.setContentHuggingPriority(.required, for: .horizontal)
            label.setContentCompressionResistancePriority(.required, for: .horizontal)
            let field = UITextField()
            field.text = name
            field.font = Theme.font(17)
            field.textAlignment = .right
            field.textColor = .secondaryLabel
            field.clearButtonMode = .whileEditing
            field.returnKeyType = .done
            field.addAction(UIAction { [weak self, weak field] _ in self?.name = field?.text ?? "" }, for: .editingChanged)
            field.addAction(UIAction { [weak field] _ in field?.resignFirstResponder() }, for: .editingDidEndOnExit)
            let stack = UIStackView(.horizontal, spacing: 12, alignment: .center, [icon, label, field])
            cell.contentView.addSubview(stack)
            stack.pin(to: cell.contentView, insets: UIEdgeInsets(top: 11, left: 20, bottom: 11, right: 16))
            stack.heightAnchor.constraint(greaterThanOrEqualToConstant: 30).isActive = true
        case 1:
            if look == .compact {
                // 2: both sortings as segments (a tap sorts once).
                let segments = UISegmentedControl(items: [L("По имени"), L("По задержке")])
                segments.isMomentary = true
                segments.setTitleTextAttributes([.font: Theme.font(13, .medium)], for: .normal)
                segments.addAction(UIAction { [weak self, weak segments] _ in
                    if segments?.selectedSegmentIndex == 0 { self?.sortByName() } else { self?.sortByLatency() }
                }, for: .valueChanged)
                cell.contentView.addSubview(segments)
                segments.pin(to: cell.contentView, insets: UIEdgeInsets(top: 10, left: 16, bottom: 10, right: 16))
                segments.heightAnchor.constraint(equalToConstant: 32).isActive = true
                return cell
            }
            if look == .big {
                // 3: both sortings as pills on the page.
                cell.backgroundColor = .clear
                let pills = InfoLook.actions([
                    InfoLook.Action(symbol: "textformat.abc", title: L("По имени")) { [weak self] in self?.sortByName() },
                    InfoLook.Action(symbol: "speedometer", title: L("По задержке")) { [weak self] in self?.sortByLatency() },
                ], tall: false)
                cell.contentView.addSubview(pills)
                pills.pin(to: cell.contentView)
                pills.heightAnchor.constraint(equalToConstant: InfoLook.actionsHeight(tall: false)).isActive = true
                return cell
            }
            var content = cell.defaultContentConfiguration()
            content.text = indexPath.row == 0 ? L("Упорядочить по имени") : L("Упорядочить по задержке")
            let sign = indexPath.row == 0 ? "textformat.abc" : "speedometer"
            content.image = look == nil ? FormViewController.icon(sign) : FormViewController.icon(sign, tint: FormViewController.signTint(sign))
            content.textProperties.font = Theme.font(17)
            content.textProperties.color = Theme.accentInk
            cell.contentConfiguration = content
            cell.selectionStyle = .default
        default:
            let node = nodes[indexPath.row]
            var content = cell.defaultContentConfiguration()
            let flag = Theme.flag(labels[node.id]?.countryCode)
            content.text = [flag, title(node)].compactMap { $0 }.joined(separator: " ")
            content.textProperties.font = Theme.font(17)
            content.textProperties.color = Theme.text
            content.textProperties.numberOfLines = 1
            var detail = node.facts.badges.joined(separator: " · ")
            if let ms = App.shared.latency.entry(subscriptionID, node.id)?.result.milliseconds { detail += (detail.isEmpty ? "" : " · ") + "\(ms) ms" }
            content.secondaryText = detail.isEmpty ? nil : detail
            content.secondaryTextProperties.font = Theme.font(12)
            content.secondaryTextProperties.color = .secondaryLabel
            cell.contentConfiguration = content
            // 3.5.2 (the owner): the pin lies in the row itself, not as the editing
            // accessory — UIKit drew a line between an accessory and the handle.
            cell.editingAccessoryView = nil
            cell.contentView.viewWithTag(Self.pinTag)?.removeFromSuperview()
            if Prefs.arrangement.isPinned(Arrangement.server(subscriptionID, node.id)) {
                let pin = UIImageView(image: UIImage(systemName: "pin.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 12, weight: .semibold)))
                pin.tintColor = Theme.accentInk
                pin.tag = Self.pinTag
                pin.translatesAutoresizingMaskIntoConstraints = false
                cell.contentView.addSubview(pin)
                NSLayoutConstraint.activate([
                    pin.trailingAnchor.constraint(equalTo: cell.contentView.trailingAnchor, constant: -8),
                    pin.centerYAnchor.constraint(equalTo: cell.contentView.centerYAnchor),
                ])
                content.directionalLayoutMargins.trailing = 30
                cell.contentConfiguration = content
            }
            cell.showsReorderControl = true
        }
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard indexPath.section == 1, look != .compact, look != .big else { return }
        if indexPath.row == 0 { sortByName() } else { sortByLatency() }
    }

    override func tableView(_: UITableView, editingStyleForRowAt _: IndexPath) -> UITableViewCell.EditingStyle { .none }
    override func tableView(_: UITableView, shouldIndentWhileEditingRowAt _: IndexPath) -> Bool { false }
    override func tableView(_: UITableView, canMoveRowAt indexPath: IndexPath) -> Bool { indexPath.section == 2 }

    override func tableView(_: UITableView, targetIndexPathForMoveFromRowAt source: IndexPath, toProposedIndexPath proposed: IndexPath) -> IndexPath {
        let target = proposed.section == 2 ? proposed : IndexPath(row: 0, section: 2)
        InnerLook.reorder(tableView, from: source, to: target)
        return target
    }

    override func tableView(_: UITableView, moveRowAt source: IndexPath, to destination: IndexPath) {
        let node = nodes.remove(at: source.row)
        nodes.insert(node, at: destination.row)
        moved = true
        Haptics.selection()
        InnerLook.settle(tableView)
    }
}
