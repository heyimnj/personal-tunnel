import UIKit

enum FormRow {
    case link(symbol: String?, title: String, action: () -> Void)
    /// 3.7 beta 6: a page with a short line of its value on the right («3 домена»).
    /// PTLab 2.33: a view of its own (a chart), full width, `height` tall.
    case custom(height: CGFloat, make: () -> UIView)
    /// PTLab 2.70: a view of its own on the page's background — no card, no insets (the settings' tiles).
    case plain(height: CGFloat, make: () -> UIView)
    case item(title: String, detail: String, action: () -> Void)
    /// 3.7.1 (the owner): a value chosen in iOS's floating menu, from the button.
    /// `menu` gets `refresh`: an item that keeps the menu open calls it, and the marks
    /// of the open menu change in place (the menu itself stays as it is).
    case menu(title: String, value: () -> String, menu: (@escaping () -> Void) -> UIMenu)
    /// 3.7.1: a page as a card of its own, with a short line of its value on the right.
    case card(title: String, detail: String, action: () -> Void)
    case toggle(title: String, get: () -> Bool, set: (Bool) -> Void)
    case picker(title: String, options: [(value: String, title: String)], get: () -> String, set: (String) -> Void)
    case slider(title: String, get: () -> Double, set: (Double) -> Void)
    case note(String)
    case button(title: String, destructive: Bool, action: () -> Void)
    case value(title: String, detail: () -> String)
    case color(title: String, get: () -> UIColor, set: (UIColor) -> Void)
    /// 3.5.24: a page with a small picture of its value beside the title (the background).
    case swatch(title: String, image: () -> UIImage, action: () -> Void)
    /// 3.5.23: a colour whose panel has «Сбросить» for this part (`reset`).
    case paint(title: String, get: () -> UIColor, set: (UIColor) -> Void, reset: () -> Void)
    case check(title: String, selected: () -> Bool, action: () -> Void)
    /// A text field: title on the left, the value typed on the right.
    case field(title: String, placeholder: String, get: () -> String, set: (String) -> Void, keyboard: UIKeyboardType)
    /// A long value (key, UUID, address) typed under its title and wrapping, so it is
    /// seen whole.
    case text(title: String, placeholder: String, get: () -> String, set: (String) -> Void, keyboard: UIKeyboardType)
    /// PTLab 3.41: a page with a small line under its name.
    case lined(title: String, note: String, action: () -> Void)
    /// PTLab 3.41: the same with what is set on the right (`warns`: in orange, something is missing). Without an action it
    /// leads nowhere, and has no arrow.
    case entry(title: String, note: String, value: String, warns: Bool, action: (() -> Void)?)
    /// PTLab 3.41: one of a list, taken out of it by the ✕ on its right; `remove` changes the data, the list takes the
    /// row away itself.
    case crossed(title: String, remove: () -> Void)
    /// PTLab 3.41: typed right in the list. «Return», or leaving the field, hands it over; true: taken.
    case adder(placeholder: String, keyboard: UIKeyboardType, add: (String) -> Bool)
    /// 5.0 beta 8: a question typed in the list; only the keyboard's own key hands it over, and it stays in the field. `cleared`:
    /// the field was emptied.
    case asker(placeholder: String, keyboard: UIKeyboardType, text: () -> String, ask: (String) -> Void, cleared: () -> Void)
    /// Any row with a symbol in front of it, in the settings' icon style.
    indirect case symbol(String, FormRow)
    /// PTLab 3.41: a row that changes nothing as things are set now; `locked`: its switch cannot be moved either.
    indirect case dimmed(locked: Bool, FormRow)
    /// 5.0 beta 8: a setting with a small line under its name.
    indirect case noted(String, FormRow)
    /// 5.0 beta 8: a row that does something as it is pressed, and leads nowhere.
    indirect case pressed(FormRow, action: () -> Void)

    /// The row without its symbol.
    var bare: FormRow {
        switch self {
        case let .symbol(_, row), let .dimmed(_, row), let .noted(_, row), let .pressed(row, _): return row.bare
        default: return self
        }
    }

    /// One of several to choose from.
    var isMark: Bool { if case .check = bare { return true } else { return false } }
}

/// The long text of `FormRow.text`: grows with what is typed.
private final class FormTextView: UITextView, UITextViewDelegate {
    var onChange: ((String) -> Void)?
    var onResize: (() -> Void)?
    private let hint = UILabel()
    private var lastHeight: CGFloat = 0

    init(placeholder text: String) {
        super.init(frame: .zero, textContainer: nil)
        delegate = self
        isScrollEnabled = false
        backgroundColor = .clear
        textContainerInset = .zero
        textContainer.lineFragmentPadding = 0
        hint.text = text
        hint.font = Theme.font(15)
        hint.textColor = .tertiaryLabel
        addSubview(hint)
        hint.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([hint.leadingAnchor.constraint(equalTo: leadingAnchor), hint.topAnchor.constraint(equalTo: topAnchor)])
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    func showPlaceholder() { hint.isHidden = !text.isEmpty }

    func textViewDidChange(_ textView: UITextView) {
        showPlaceholder()
        // No line breaks in a key: Return ends the editing.
        if text.contains("\n") {
            text = text.replacingOccurrences(of: "\n", with: "")
            resignFirstResponder()
        }
        onChange?(text)
        let height = sizeThatFits(CGSize(width: bounds.width, height: .greatestFiniteMagnitude)).height
        if abs(height - lastHeight) > 0.5 {
            lastHeight = height
            onResize?()
        }
    }
}

struct FormSection {
    var header: String?
    var rows: [FormRow]
    var footer: String?

    init(_ header: String, footer: String? = nil, _ rows: [FormRow]) {
        self.header = header
        self.rows = rows
        self.footer = footer
    }

    init(footer: String? = nil, _ rows: [FormRow]) {
        header = nil
        self.rows = rows
        self.footer = footer
    }
}

/// Grouped settings list used by the Minimal interface and by shared pages.
class FormViewController: UITableViewController, UIColorPickerViewControllerDelegate {
    var sections: [FormSection] = [] {
        didSet {
            guard !drawn else { return }
            (sections, infos) = Self.foldDescriptions(sections)
            (sections, infos) = arrange(sections, infos)
            if look == .cards { (sections, infos) = arrangeInner(sections, infos) }
            if oldValue.count != sections.count {
                heights.keep(zip(oldValue, sections).prefix { $0.header == $1.header && $0.rows.count == $1.rows.count }.count)
            }
            updateDock()
            if !quietly { reloadAfterToggle() }
        }
    }
    private var quietly = false
    private var drawn = false

    /// PTLab 3.46: how tall the rows, the groups' names and the notes were as they were last shown. A list drawn anew took every row
    /// over the screen for 52 pt, and a page scrolled down jumped (95 pt at the end of «Автовыбор сервера») at a choice in a menu.
    private struct Heights {
        var rows: [IndexPath: CGFloat] = [:]
        var names: [Int: CGFloat] = [:]
        var notes: [Int: CGFloat] = [:]

        /// A group has come or gone: only the first ones, over it, are still where they were.
        mutating func keep(_ groups: Int) {
            rows = rows.filter { $0.key.section < groups }
            names = names.filter { $0.key < groups }
            notes = notes.filter { $0.key < groups }
        }
    }
    private var heights = Heights()

    /// What the table shows: the rows, and what a tap on some of them says.
    private struct Drawn {
        var sections: [FormSection]
        var infos: [IndexPath: String]
    }

    /// The page as it was, and built anew: the table is not told yet.
    private func redrawn() -> (old: Drawn, new: Drawn) {
        let old = Drawn(sections: sections, infos: infos)
        quietly = true
        sections = build()
        quietly = false
        return (old, Drawn(sections: sections, infos: infos))
    }

    /// PTLab 3.46: as it is. Folded once more it would lose what its rows say as they are tapped.
    private func put(_ page: Drawn) {
        drawn = true
        sections = page.sections
        infos = page.infos
        drawn = false
    }
    /// PTLab 3.20: the page takes the trial look of its rows (`Trial.forms`); the lab's own page does not.
    var arranges = true
    /// PTLab 3.41 (the mock-up the owner approved): what is pressed or typed on the page is in the accent's ink.
    var accented = false
    /// PTLab 3.23: the page wears the inner look (Home's background, the outer capsules) —
    /// the settings' inner pages and the edit pages; not the settings' root (Home's own
    /// background lies under it already) nor the import's question.
    /// PTLab 3.36 (the owner: the info of a server and of a subscription back as it was, «not
    /// coloured»): nor those two. They wore it since 3.26 and 3.34; on the plain background
    /// their cards are the solid ones, the see-through veil would not show there.
    var dressed: Bool {
        guard arranges else { return false }
        return !(self is MinimalSettingsViewController || self is ImportConfirmViewController
            || self is ServerInspectorViewController || self is SubscriptionInfoViewController)
    }
    var look: Trial.Forms { arranges ? Trial.forms : .off }

    /// Б: each setting in a card of its own; В: the page's switches as pills on top.
    private func arrange(_ sections: [FormSection], _ infos: [IndexPath: String]) -> ([FormSection], [IndexPath: String]) {
        switch look {
        case .off, .cards:
            return (sections, infos)
        case .single:
            var result: [FormSection] = []
            var moved: [IndexPath: String] = [:]
            for (index, section) in sections.enumerated() {
                guard section.rows.count > 1, section.rows.contains(where: Self.isSetting) else {
                    for row in section.rows.indices { moved[IndexPath(row: row, section: result.count)] = infos[IndexPath(row: row, section: index)] }
                    result.append(section)
                    continue
                }
                for (row, item) in section.rows.enumerated() {
                    var single = FormSection(footer: row == section.rows.count - 1 ? section.footer : nil, [item])
                    if row == 0 { single.header = section.header }
                    moved[IndexPath(row: 0, section: result.count)] = infos[IndexPath(row: row, section: index)]
                    result.append(single)
                }
            }
            return (result, moved)
        case .summary:
            var switches: [(String, () -> Bool, (Bool) -> Void)] = []
            for section in sections {
                for row in section.rows { if case let .toggle(title, get, set) = row.bare { switches.append((title, get, set)) } }
            }
            guard switches.count >= 2 else { return (sections, infos) }
            let width = (UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.screen.bounds.width }.first ?? 390) - 40
            let height = FormPills.height(switches.map(\.0), width: width)
            let pills = FormSection([.plain(height: height) { [weak self] in
                FormPills(switches) { self?.rebuild() }
            }])
            var moved: [IndexPath: String] = [:]
            for (path, text) in infos { moved[IndexPath(row: path.row, section: path.section + 1)] = text }
            return ([pills] + sections, moved)
        }
    }

    // MARK: PTLab 3.22 — the inner pages' four variants (`Trial.inner`)

    /// 4: the rarer groups shown after «Ещё».
    private var showsAll = false
    /// 4: the actions in the glass bar at the bottom.
    private(set) var docked: [InfoLook.Action] = []
    private let dock = FormDock()
    /// A page's own actions for the bar (4): saving, deleting.
    func dockActions() -> [InfoLook.Action] { [] }
    var inner: Trial.Inner { arranges && look == .cards ? Trial.inner : .cards }

    private static func title(of row: FormRow) -> String? {
        switch row.bare {
        case let .toggle(title, _, _), let .picker(title, _, _, _), let .menu(title, _, _), let .link(_, title, _): return title
        default: return nil
        }
    }

    private func arrangeInner(_ sections: [FormSection], _ infos: [IndexPath: String]) -> ([FormSection], [IndexPath: String]) {
        var own = arranges && look == .cards && inner == .dock ? dockActions() : []
        defer { docked = own }
        switch inner {
        case .cards, .compact:
            return (sections, infos)
        case .big:
            // 3: the group's sign and name inside its card.
            var result: [FormSection] = []
            var moved: [IndexPath: String] = [:]
            for (index, section) in sections.enumerated() {
                let isCard = section.rows.contains { if case .plain = $0.bare { return false }; return true }
                guard let header = section.header, isCard else {
                    for (path, text) in infos where path.section == index { moved[IndexPath(row: path.row, section: result.count)] = text }
                    result.append(section)
                    continue
                }
                let sign = section.rows.lazy.compactMap(Self.title(of:)).first.map(Self.sign(for:)) ?? "square.grid.2x2"
                var card = section
                card.header = nil
                card.rows = [.custom(height: 22) { FormGroupHead(sign: sign, title: header) }] + section.rows
                for (path, text) in infos where path.section == index { moved[IndexPath(row: path.row + 1, section: result.count)] = text }
                result.append(card)
            }
            return (result, moved)
        case .dock:
            // 4: the buttons of the first group, and of groups of buttons only, go to the bar.
            var result: [FormSection] = []
            var moved: [IndexPath: String] = [:]
            for (index, section) in sections.enumerated() {
                let onlyButtons = section.rows.allSatisfy { if case .button = $0.bare { return true }; return false }
                let pull = index == 0 || onlyButtons
                var kept: [FormRow] = []
                var place: [Int: Int] = [:]
                for (number, row) in section.rows.enumerated() {
                    if pull, own.count < 3, case let .button(title, destructive, action) = row.bare {
                        own.append(InfoLook.Action(symbol: destructive ? "trash" : "", title: title, destructive: destructive, run: action))
                        continue
                    }
                    place[number] = kept.count
                    kept.append(row)
                }
                guard !kept.isEmpty else { continue }
                for (path, text) in infos where path.section == index {
                    if let row = place[path.row] { moved[IndexPath(row: row, section: result.count)] = text }
                }
                var section = section
                if kept.count != section.rows.count { section.footer = nil }
                section.rows = kept
                result.append(section)
            }
            if !showsAll, result.count > 3 {
                let names = result[2...].compactMap(\.header).prefix(4).joined(separator: ", ")
                let more = names.isEmpty ? L("Ещё") : Lf("Ещё: %@", names)
                result = Array(result[..<2]) + [FormSection([.button(title: more + " ⌄", destructive: false) { [weak self] in
                    self?.showsAll = true
                    self?.rebuild()
                }])]
                moved = moved.filter { $0.key.section < 2 }
            }
            return (result, moved)
        }
    }

    private func updateDock() {
        guard isViewLoaded else { return }
        let table = tableView as? FormTableView
        if docked.isEmpty {
            dock.removeFromSuperview()
            table?.onLayoutDock = nil
            if tableView.contentInset.bottom == FormDock.inset { tableView.contentInset.bottom = 0 }
            return
        }
        dock.show(docked)
        if dock.superview !== tableView { tableView.addSubview(dock) }
        tableView.contentInset.bottom = FormDock.inset
        table?.onLayoutDock = { [weak self] in self?.pinDock() }
        pinDock()
    }

    private func pinDock() {
        guard dock.superview != nil else { return }
        let table = tableView!
        dock.frame = CGRect(x: 16, y: table.contentOffset.y + table.bounds.height - table.safeAreaInsets.bottom - FormDock.height - 8,
                            width: table.bounds.width - 32, height: FormDock.height)
        table.bringSubviewToFront(dock)
    }

    static func isSetting(_ row: FormRow) -> Bool {
        switch row.bare { case .toggle, .picker, .menu: return true; default: return false }
    }

    /// А: a sign for a setting that has none, by its title.
    static func sign(for title: String) -> String {
        let signs: [(String, String)] = [
            (L("Режим пинга"), "speedometer"),
            (L("Обход российских сайтов"), "arrow.triangle.branch"), (L("Без QUIC через VPN"), "bolt.slash"),
            (L("Не пускать мимо VPN"), "lock.shield"), (L("Локальная сеть"), "wifi.router"),
            (L("Автообновление подписок"), "arrow.clockwise"), (L("Время обновления"), "clock"),
            (L("Автоподключение в неизвестных Wi-Fi"), "wifi"), (L("Kill switch"), "power"),
            (L("Фрагментация"), "scissors"), (L("Интерфейс"), "rectangle.on.rectangle"),
            (L("Оформление"), "circle.lefthalf.filled"), (L("Язык"), "globe"), (L("Тема"), "paintpalette"),
            (L("AMOLED — чёрный фон в тёмной теме"), "moon"), (L("Панель серверов"), "list.bullet"),
            (L("Только иконки вкладок"), "square.grid.2x2"), (L("Стекло"), "drop"),
            (L("Блокировка рекламы"), "nosign"), (L("Не пускать в обход блокировки"), "hand.raised"),
            (L("Передавать данные устройства провайдеру"), "iphone"), (L("Для новых подписок"), "plus.circle"),
            (L("Интервал проверки"), "timer"), (L("Куда"), "arrow.triangle.turn.up.right.diamond"),
            (L("Применять"), "checklist"), (L("Сервер"), "server.rack"),
        ]
        return signs.first { $0.0 == title }?.1 ?? "slider.horizontal.3"
    }

    /// PTLab 3.23 (the owner: the inner pages' rows with signs as the outer settings'):
    /// a sign for a button, by its title; none for a button not listed.
    static func buttonSign(for title: String) -> String? {
        let signs: [(String, String)] = [
            (L("Сохранить копию в Файлы"), "square.and.arrow.up"), (L("Восстановить из файла"), "square.and.arrow.down"),
            (L("QR-код сервера"), "qrcode"), (L("Добавить домены"), "plus"), (L("Добавить сервер или подписку"), "plus"),
            (L("Добавить сеть по названию"), "wifi"), (L("Добавить цвет"), "plus"), (L("Добавить"), "plus"),
            (L("Изменить"), "pencil"), (L("Импорт шрифта TTF / OTF"), "textformat"),
            (L("Как сервер пришёл от провайдера"), "doc.text"), (L("Обновить подписки"), "arrow.clockwise"),
            (L("Обновить"), "arrow.clockwise"), (L("Показать JSON без секретов"), "curlybraces"),
            (L("Проверить пинг этого узла"), "speedometer"), (L("Сбросить всё"), "arrow.counterclockwise"),
            (L("Сбросить фон"), "arrow.counterclockwise"), (L("Сбросить шрифт"), "arrow.counterclockwise"),
            (L("Скопировать JSON без секретов"), "doc.on.doc"), (L("Скопировать JSON сервера"), "doc.on.doc"),
            (L("Скопировать ссылку на сервер"), "link"), (L("Убрать последний цвет"), "minus"),
            (L("Удалить все данные"), "trash"), (L("Удалить правило"), "trash"), (L("Удалить"), "trash"),
        ]
        return signs.first { $0.0 == title }?.1
    }

    /// The signs' colours a page chooses itself.
    var tints: [String: UIColor] = [:]

    /// А: each sign in a colour of its own (always the same for the same sign).
    static func signTint(_ symbol: String) -> UIColor {
        let palette: [UIColor] = [.systemBlue, .systemGreen, .systemOrange, .systemPink, .systemPurple, .systemTeal, .systemIndigo, .systemRed]
        let sum = symbol.unicodeScalars.reduce(0) { $0 &+ Int($1.value) }
        return palette[sum % palette.count]
    }

    /// Nothing but these rows has gone (`step` −1) or come (1): the table takes them alone; else it draws everything anew.
    private static func differ(_ old: [FormSection], _ new: [FormSection], only paths: [IndexPath], by step: Int) -> Bool {
        old.count == new.count && old.indices.allSatisfy { section in
            new[section].rows.count - old[section].rows.count == step * paths.filter { $0.section == section }.count
        }
    }

    /// 3.8 beta 2: the list without one row, the row (or its emptied section) fading
    /// out in place instead of the whole list being redrawn.
    func rebuild(removingRowAt path: IndexPath) {
        let (was, now) = redrawn()
        let old = was.sections, new = now.sections
        // 3.8 beta 5 (the owner: a jerk once the rule was gone): the row closes up
        // (`.top`: the rows below slide up into its place); a list that changes shape
        // (the last rule gone, «Пока нет правил» in its place) fades to its new rows.
        // PTLab 3.41: in one card with others; its note may go with it, and the table draws a note anew only with the rest.
        let card = Trial.pages && dressed
        if Self.differ(old, new, only: [path], by: -1), !card || new[path.section].footer == old[path.section].footer {
            guard card else { return tableView.performBatchUpdates { tableView.deleteRows(at: [path], with: .top) } }
            // What the row says goes first: the ones below pass over it.
            if let cell = tableView.cellForRow(at: path) {
                UIView.animate(withDuration: 0.12) {
                    cell.contentView.alpha = 0
                    (cell.accessoryView as? FormCross)?.fade()
                }
            }
            InnerLook.together(tableView, section: path.section) { done in
                self.change(from: was, to: now, completion: done) { self.tableView.deleteRows(at: [path], with: .fade) }
            }
            InnerLook.settle(tableView)
        } else if new.count == old.count - 1, old[path.section].rows.count == 1 {
            tableView.performBatchUpdates { tableView.deleteSections(IndexSet(integer: path.section), with: .top) }
        } else {
            UIView.transition(with: tableView, duration: 0.25, options: [.transitionCrossDissolve, .allowUserInteraction]) { self.tableView.reloadData() }
        }
    }

    /// 5.0 beta 8: one row drawn anew, and nothing else: a field being typed in keeps the keyboard.
    func rebuild(reloadingRowAt path: IndexPath) {
        let (old, new) = redrawn()
        guard isViewLoaded else { return }
        if Self.differ(old.sections, new.sections, only: [], by: 0) { tableView.reloadRows(at: [path], with: .fade) } else { tableView.reloadData() }
    }

    /// The table may have a layout due as it is told of a change, and asks for its old rows then: the list changes with it.
    private func change(from old: Drawn, to new: Drawn, completion: @escaping (Bool) -> Void, _ rows: @escaping () -> Void) {
        put(old)
        tableView.performBatchUpdates({
            put(new)
            rows()
        }, completion: completion)
    }

    /// PTLab 3.41: rows that came slide in, and nothing else is redrawn: a field being typed in keeps the keyboard.
    func rebuild(insertingRowsAt paths: [IndexPath]) {
        let (old, new) = redrawn()
        guard isViewLoaded else { return }
        guard Self.differ(old.sections, new.sections, only: paths, by: 1) else {
            // Something else changed as well.
            let typing = FormAdder.first(in: tableView)?.isFirstResponder == true
            tableView.reloadData()
            tableView.layoutIfNeeded()
            if typing { FormAdder.first(in: tableView)?.becomeFirstResponder() }
            return
        }
        guard let section = paths.first?.section else { return }
        InnerLook.together(tableView, section: section) { done in
            self.change(from: old, to: new, completion: done) { self.tableView.insertRows(at: paths, with: .fade) }
        }
        if dressed { InnerLook.settle(tableView) }
        // The field below them stays in sight above the keyboard.
        guard let last = paths.last, last.section < sections.count, last.row + 1 < sections[last.section].rows.count else { return }
        tableView.scrollToRow(at: IndexPath(row: last.row + 1, section: last.section), at: .none, animated: true)
    }

    /// PTLab 3.46: another row of a card of marks is marked, and a row under them comes with that, or goes: it slides, while
    /// the mark and the note under the card change where they are.
    func rebuild(markedIn section: Int) {
        let (old, new) = redrawn()
        guard isViewLoaded else { return }
        let was = old.sections.map(\.rows.count), now = new.sections.map(\.rows.count)
        guard tableView.window != nil, was.count == now.count, was.indices.allSatisfy({ $0 == section || was[$0] == now[$0] }), abs(now[section] - was[section]) == 1 else {
            return tableView.reloadData()
        }
        for (row, item) in new.sections[section].rows.enumerated() {
            guard case let .check(_, selected, _) = item.bare else { continue }
            tableView.cellForRow(at: IndexPath(row: row, section: section))?.accessoryType = selected() ? .checkmark : .none
        }
        let path = IndexPath(row: min(was[section], now[section]), section: section), comes = now[section] > was[section]
        if !comes, let cell = tableView.cellForRow(at: path) {
            // What it says goes first: the note below passes over it.
            UIView.animate(withDuration: 0.12) {
                cell.contentView.alpha = 0
                cell.accessoryView?.alpha = 0
            }
        }
        InnerLook.together(tableView, section: section) { done in
            self.change(from: old, to: new, completion: done) {
                if comes { self.tableView.insertRows(at: [path], with: .fade) } else { self.tableView.deleteRows(at: [path], with: .fade) }
                guard let note = self.tableView.footerView(forSection: section), var content = note.contentConfiguration as? UIListContentConfiguration else { return }
                content.text = new.sections[section].footer
                UIView.transition(with: note, duration: 0.25, options: [.transitionCrossDissolve, .allowUserInteraction]) { note.contentConfiguration = content }
            }
        }
        InnerLook.settle(tableView)
    }

    /// 3.5.27 (the owner): a switch whose setting redraws the list (AMOLED, the
    /// app lock) lost its glass press — the list was rebuilt under the finger and the
    /// switch replaced mid-animation. The list now waits for the switch to settle.
    private var toggledAt: Date?
    private var reloadPending = false

    private func reloadAfterToggle() {
        guard isViewLoaded else { return }
        let wait = 0.6 - Date().timeIntervalSince(toggledAt ?? .distantPast)
        guard wait > 0 else { return redraw() }
        guard !reloadPending else { return }
        reloadPending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in
            guard let self else { return }
            self.reloadPending = false
            // PTLab 3.41: another row dims, or a row comes: not all at once.
            UIView.transition(with: self.tableView, duration: 0.2, options: [.transitionCrossDissolve, .allowUserInteraction]) { self.redraw() }
        }
    }

    /// PTLab 3.46: drawn anew, the list is short of what its last rows and note take until they are measured, and a page at its
    /// end moved by the rest (97 pt under «Интервал проверки»).
    private func redraw() {
        let table = tableView!, y = table.contentOffset.y, top = -table.adjustedContentInset.top
        func end() -> CGFloat { max(top, table.contentSize.height - table.bounds.height + table.adjustedContentInset.bottom) }
        let isLow = y > top && y > end() - table.bounds.height
        table.reloadData()
        guard isLow, table.window != nil, !table.isTracking, !table.isDecelerating else { return }
        table.layoutIfNeeded()
        guard table.contentOffset.y < y else { return }
        table.contentOffset.y = min(y, end())
    }

    /// 3.5.23 (the owner): a setting's description is not under it any more — a
    /// tap on the setting (not on its switch or its menu) shows it.
    private var infos: [IndexPath: String] = [:]
    /// 3.8 beta 6 (the owner): the scroll bar does not flash as a page opens (the
    /// table's own flash on appearing); it shows only once the page is scrolled.
    override func viewWillAppear(_ animated: Bool) {
        tableView.showsVerticalScrollIndicator = false
        super.viewWillAppear(animated)
    }

    override func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        if !scrollView.showsVerticalScrollIndicator { scrollView.showsVerticalScrollIndicator = true }
        #if LAB
        if BackSwipe.watched === scrollView {
            BackSwipe.report(scrollView, L("первое касание"))
            BackSwipe.watched = nil
        }
        #endif
    }

    /// The menu with this identifier anywhere in `menu`.
    static func menu(_ identifier: UIMenu.Identifier, in menu: UIMenu) -> UIMenu? {
        if menu.identifier == identifier { return menu }
        for case let child as UIMenu in menu.children {
            if let found = Self.menu(identifier, in: child) { return found }
        }
        return nil
    }

    private var colorSetter: ((UIColor) -> Void)?
    var largeTitle = false

    init(title: String) {
        super.init(style: .insetGrouped)
        self.title = title
    }

    /// 3.5.23 (the owner): a switch shows the system's pressed (glass) look on a
    /// plain tap, as in iOS's own Settings — the list no longer holds the touch back
    /// to see whether it starts a scroll; a scroll begun on a switch still scrolls.
    override func loadView() {
        let table = FormTableView(frame: .zero, style: .insetGrouped)
        table.delaysContentTouches = false
        tableView = table
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    /// Builds the sections; called on load and whenever values may have changed.
    func build() -> [FormSection] { [] }

    func rebuild() { sections = build() }

    /// The notes after a switch or a menu describe it: they go with it (several
    /// join), as does the footer of a section that has one switch or menu. Notes
    /// before any (a page of text) stay where they are.
    static func foldDescriptions(_ sections: [FormSection]) -> ([FormSection], [IndexPath: String]) {
        var infos: [IndexPath: String] = [:]
        var result: [FormSection] = []
        for (sectionIndex, section) in sections.enumerated() {
            var rows: [FormRow] = []
            var owner: Int?
            for row in section.rows {
                switch row.bare {
                case .toggle, .picker:
                    rows.append(row)
                    owner = rows.count - 1
                case let .note(text):
                    if let owner {
                        let path = IndexPath(row: owner, section: sectionIndex)
                        infos[path] = infos[path].map { $0 + "\n\n" + text } ?? text
                    } else {
                        rows.append(row)
                    }
                default:
                    rows.append(row)
                }
            }
            var folded = section
            folded.rows = rows
            let described = rows.indices.filter { index in
                switch rows[index].bare { case .toggle, .picker: return true; default: return false }
            }
            // The one under a card of marks tells of the marked row (PTLab 3.46).
            if let footer = section.footer, described.count == 1, !rows.contains(where: \.isMark),
               !rows.contains(where: { if case .note = $0.bare { return true }; return false }) {
                let path = IndexPath(row: described[0], section: sectionIndex)
                infos[path] = infos[path].map { $0 + "\n\n" + footer } ?? footer
                folded.footer = nil
            }
            result.append(folded)
        }
        return (result, infos)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.largeTitleDisplayMode = largeTitle ? .always : .never
        tableView.backgroundColor = Theme.background
        dressBackground()
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 52
        view.tintColor = Theme.accentInk
        rebuild()
        Prefs.appearanceChanged.observe(self) { [weak self] in
            self?.tableView.backgroundColor = Theme.background
            self?.dressBackground()
            self?.view.tintColor = Theme.accentInk
            self?.rebuild()
        }
    }

    private var wallpaper: UIImageView?

    /// PTLab 3.23: the inner pages on Home's background, their rows without lines, as the
    /// outer settings' capsules.
    private func dressBackground() {
        (tableView as? FormTableView)?.veil?.dress()
        guard InnerLook.on, dressed else { return }
        InnerLook.background(tableView, holder: &wallpaper)
        tableView.separatorStyle = .none
    }

    /// PTLab 3.32: for a page under the system's own bar — its background under the title in
    /// place of the system's blur and dimming (`TopVeil`).
    func veilTop() { veilTop(dressed: dressed) }

    /// PTLab 3.37 (the owner, on the info of a server and of a subscription: what comes first stands too
    /// far under the title): iOS leaves 35 pt above a group, the first one too; there it is 10 now.
    func raiseTop() { tableView.contentInset.top = -25 }

    override func numberOfSections(in _: UITableView) -> Int { sections.count }
    override func tableView(_: UITableView, numberOfRowsInSection section: Int) -> Int { sections[section].rows.count }
    override func tableView(_: UITableView, titleForHeaderInSection section: Int) -> String? { sections[section].header }
    override func tableView(_: UITableView, titleForFooterInSection section: Int) -> String? { sections[section].footer }

    /// PTLab 3.21 (the owner: the imported font did not reach the new info and settings
    /// rows): the groups' names and the notes under them take it too.
    override func tableView(_: UITableView, willDisplayHeaderView view: UIView, forSection section: Int) {
        Self.applyFont(to: view)
        heights.names[section] = view.frame.height
    }

    override func tableView(_: UITableView, willDisplayFooterView view: UIView, forSection section: Int) {
        Self.applyFont(to: view)
        heights.notes[section] = view.frame.height
    }

    override func tableView(_ tableView: UITableView, estimatedHeightForRowAt indexPath: IndexPath) -> CGFloat {
        heights.rows[indexPath] ?? tableView.estimatedRowHeight
    }

    override func tableView(_: UITableView, estimatedHeightForHeaderInSection section: Int) -> CGFloat {
        heights.names[section] ?? UITableView.automaticDimension
    }

    override func tableView(_: UITableView, estimatedHeightForFooterInSection section: Int) -> CGFloat {
        heights.notes[section] ?? UITableView.automaticDimension
    }

    /// PTLab 3.41: iOS makes a note as tall as it would be in the system's font, and ours stood 8 to 22 pt under its card, on
    /// each page its own; a group's long name kept an empty line over it. A view that holds its text itself is as tall as that.
    override func tableView(_: UITableView, viewForFooterInSection section: Int) -> UIView? {
        dressed ? Self.note(sections[section].footer) : nil
    }

    override func tableView(_ tableView: UITableView, viewForHeaderInSection section: Int) -> UIView? {
        dressed ? Self.name(sections[section].header, in: tableView, first: section == 0, noted: sections[section].footer != nil) : nil
    }

    static func note(_ text: String?) -> UIView? {
        guard Trial.pages, let text else { return nil }
        return caption(text, .groupedFooter())
    }

    /// Only a name for which iOS would take a line more; the rest stay as they are, and it stands as they do: `first` on the
    /// page, or over a group with a note, with more room above it.
    static func name(_ text: String?, in table: UITableView, first: Bool, noted: Bool) -> UIView? {
        guard Trial.pages, let text else { return nil }
        var content = UIListContentConfiguration.groupedHeader()
        let room = table.bounds.width - table.layoutMargins.left - table.layoutMargins.right - 32
        guard (text as NSString).size(withAttributes: [.font: content.textProperties.font]).width > room else { return nil }
        content.directionalLayoutMargins.top = first ? 32 : noted ? 22 : 15
        content.directionalLayoutMargins.bottom = 6
        return caption(text, content)
    }

    static func caption(_ text: String, _ content: UIListContentConfiguration) -> UIView {
        var content = content
        content.text = text
        content.textProperties.font = Theme.font(13)
        content.textProperties.color = .secondaryLabel
        content.textProperties.transform = .none
        let view = UITableViewHeaderFooterView(reuseIdentifier: nil)
        view.contentConfiguration = content
        return view
    }

    static func applyFont(to view: UIView) {
        guard let view = view as? UITableViewHeaderFooterView else { return }
        if var content = view.contentConfiguration as? UIListContentConfiguration {
            content.textProperties.font = Theme.font(13)
            view.contentConfiguration = content
        } else {
            view.textLabel?.font = Theme.font(13)
        }
    }

    /// Б: the cards of one group close together.
    override func tableView(_: UITableView, heightForHeaderInSection section: Int) -> CGFloat {
        guard look == .single, section > 0, sections[section].header == nil else { return UITableView.automaticDimension }
        return 4
    }

    override func tableView(_: UITableView, heightForFooterInSection section: Int) -> CGFloat {
        guard look == .single, section < sections.count - 1, sections[section].footer == nil, sections[section + 1].header == nil else { return UITableView.automaticDimension }
        return 6
    }

    static let cellColor = UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 0.11, alpha: 1) : UIColor(red: 0.95, green: 0.95, blue: 0.97, alpha: 1) }

    static func icon(_ symbol: String, tint: UIColor? = nil) -> UIImage {
        // PTLab 3.23: the outer settings' soft sign on the inner pages too.
        if InnerLook.on { return InnerLook.sign(symbol, tint: tint ?? signTint(symbol)) }
        let size = CGSize(width: 29, height: 29)
        return UIGraphicsImageRenderer(size: size).image { _ in
            let accent = tint ?? Theme.accent
            UIBezierPath(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 7).addClip()
            let colors = [accent.withAlphaComponent(0.82).cgColor, accent.cgColor] as CFArray
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]), let context = UIGraphicsGetCurrentContext() {
                context.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: size.height), options: [])
            }
            let glyph = UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 14, weight: .medium))?.withTintColor(tint == nil ? Theme.onAccent.resolvedColor(with: UITraitCollection.current) : .white, renderingMode: .alwaysOriginal)
            if let glyph {
                glyph.draw(in: CGRect(x: (size.width - glyph.size.width) / 2, y: (size.height - glyph.size.height) / 2, width: glyph.size.width, height: glyph.size.height))
            }
        }
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        var row = sections[indexPath.section].rows[indexPath.row]
        var locked: Bool?, note: String?
        if case let .dimmed(still, inner) = row {
            row = inner
            locked = still
        }
        if case let .noted(text, inner) = row {
            row = inner
            note = text
        }
        let cell = makeCell(row, symbol: nil)
        defer { if let locked { Self.dim(cell, locked: locked) } }
        guard var content = cell.contentConfiguration as? UIListContentConfiguration, let title = content.text else { return cell }
        let look = self.look
        if look == .cards, inner == .compact, case let .picker(title, options, get, set) = row.bare, options.count <= 3 {
            return segmentCell(title: title, options: options, get: get, set: set, info: infos[indexPath] != nil)
        }
        if look == .cards, inner != .big {
            // А: a sign in a colour of its own for every setting.
            if case let .symbol(name, _) = row {
                content.image = Self.icon(name, tint: tints[name] ?? Self.signTint(name))
            } else if Self.isSetting(row) {
                // PTLab 3.46: none in a card of marks, which have none.
                if !sections[indexPath.section].rows.contains(where: \.isMark) {
                    let name = Self.sign(for: title)
                    content.image = Self.icon(name, tint: Self.signTint(name))
                }
            } else if InnerLook.on, case let .button(_, destructive, _) = row.bare, let name = Self.buttonSign(for: title) {
                content.image = Self.icon(name, tint: destructive ? .systemRed : Self.signTint(name))
            }
        }
        if let note { content = Self.noted(content, note, padding: 2, margin: 10) }
        if let info = infos[indexPath] {
            if look == .single || look == .summary {
                // Б, В: the description under the setting, seen at once.
                content = Self.noted(content, info, padding: 3, margin: 11)
            } else {
                content.attributedText = Self.titleWithInfo(title, mark: look == .cards ? "questionmark.circle" : "info.circle")
            }
        }
        cell.contentConfiguration = content
        if let button = cell.accessoryView as? UIButton {
            let info = infos[indexPath] != nil
            fit(button, beside: title, info: info, in: cell)
            // Another value chosen in the menu takes the old one's place without the row being made anew.
            (button as? MenuButton)?.fit = { [weak self, weak button, weak cell] in
                if let button, let cell { self?.fit(button, beside: title, info: info, in: cell) }
            }
        }
        return cell
    }

    /// The same row with a small line under its name.
    private static func noted(_ content: UIListContentConfiguration, _ note: String, padding: CGFloat, margin: CGFloat) -> UIListContentConfiguration {
        var subtitle = UIListContentConfiguration.subtitleCell()
        subtitle.text = content.text
        subtitle.image = content.image
        subtitle.imageProperties = content.imageProperties
        subtitle.textProperties = content.textProperties
        subtitle.secondaryText = note
        subtitle.secondaryTextProperties.font = Theme.font(13)
        subtitle.secondaryTextProperties.color = .secondaryLabel
        subtitle.secondaryTextProperties.numberOfLines = 0
        subtitle.textToSecondaryTextVerticalPadding = padding
        subtitle.directionalLayoutMargins.top = margin
        subtitle.directionalLayoutMargins.bottom = margin
        return subtitle
    }

    /// PTLab 3.41: Medeo is wide, and a long value broke its setting's name in the middle of a word («Примен-ять»). Where the
    /// two all but fit on a line, both are a little smaller; else the value takes two lines, and past that is cut short. The
    /// name gives way last, and by whole words.
    private func fit(_ button: UIButton, beside title: String, info: Bool, in cell: UITableViewCell) {
        guard Trial.pages, var content = cell.contentConfiguration as? UIListContentConfiguration,
              var look = button.configuration, let value = look.title, !value.isEmpty else { return }
        let sign = content.image.map { $0.size.width + content.imageToTextPadding } ?? 0
        // The arrows after the value, and what iOS leaves around it all.
        let arrows: CGFloat = 18
        let room = tableView.bounds.width - tableView.layoutMargins.left - tableView.layoutMargins.right - sign - arrows - 48
        func width(_ text: String, _ size: CGFloat) -> CGFloat { ceil((text as NSString).size(withAttributes: [.font: Theme.font(size)]).width) }
        // PTLab 3.46: the «?» after the name is no smaller beside a smaller name: where the two just fitted it went to a second line.
        func named(_ size: CGFloat) -> CGFloat { width(title, size) + (info ? width(" ", size) + 16 : 0) }
        let name = named(17), said = width(value, 17)
        var size: CGFloat = 17, limit: CGSize?, lines: NSParagraphStyle?
        look.titleLineBreakMode = .byTruncatingTail
        if name + said > room {
            if let smaller = [16.5, 16, 15.5].first(where: { named($0) + width(value, $0) <= room }) {
                size = smaller
            } else {
                let font = Theme.font(17), wide = max(room - name, room * 0.4)
                let box = (value as NSString).boundingRect(with: CGSize(width: wide, height: 1000), options: [.usesLineFragmentOrigin, .usesFontLeading],
                                                           attributes: [.font: font], context: nil)
                let whole = value.split(separator: " ").allSatisfy { width(String($0), 17) <= wide }
                if said > wide, whole, box.height < font.lineHeight * 2.6 {
                    look.titleLineBreakMode = .byWordWrapping
                    let right = NSMutableParagraphStyle()
                    right.alignment = .right
                    right.lineBreakMode = .byWordWrapping
                    lines = right
                    limit = CGSize(width: ceil(box.width) + arrows + 1, height: ceil(box.height) + 2)
                } else {
                    limit = CGSize(width: min(wide, said) + arrows, height: ceil(font.lineHeight) + 2)
                }
            }
        }
        let font = Theme.font(size), paragraph = lines
        look.titleAlignment = .trailing
        look.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var attributes = attributes
            attributes.font = font
            if let paragraph { attributes.paragraphStyle = paragraph }
            return attributes
        }
        button.configuration = look
        if let limit { button.frame.size = limit } else { button.sizeToFit() }
        content.textProperties.font = font
        if info { content.attributedText = Self.titleWithInfo(title, mark: self.look == .cards ? "questionmark.circle" : "info.circle", size: size) }
        cell.contentConfiguration = content
    }

    private static func dim(_ cell: UITableViewCell, locked: Bool) {
        cell.contentView.alpha = 0.45
        if cell.accessoryType == .disclosureIndicator, cell.accessoryView == nil {
            // iOS's own arrow keeps its full strength whatever the row's is.
            let arrow = UIImageView(image: FormEntryRow.chevron)
            arrow.tintColor = UIColor.tertiaryLabel.withAlphaComponent(0.14)
            cell.accessoryView = arrow
            return
        }
        // A switch that is off duty is dimmed by iOS itself.
        if locked, let toggle = cell.accessoryView as? UISwitch { toggle.isEnabled = false } else { cell.accessoryView?.alpha = 0.45 }
    }

    /// The symbol in front of a hand-built row (fields), as `content.image` is for the rest.
    private static func iconView(_ symbol: String?, tinted: Bool = false) -> UIView? {
        guard let symbol else { return nil }
        let view = UIImageView(image: tinted ? icon(symbol, tint: signTint(symbol)) : icon(symbol))
        view.setContentHuggingPriority(.required, for: .horizontal)
        view.setContentCompressionResistancePriority(.required, for: .horizontal)
        return view
    }

    private func makeCell(_ row: FormRow, symbol: String?) -> UITableViewCell {
        if case let .symbol(name, inner) = row { return makeCell(inner, symbol: name) }
        if case let .dimmed(_, inner) = row { return makeCell(inner, symbol: symbol) }
        if case let .noted(_, inner) = row { return makeCell(inner, symbol: symbol) }
        if case let .pressed(inner, _) = row {
            let cell = makeCell(inner, symbol: symbol)
            cell.selectionStyle = .default
            return cell
        }
        let cell = UITableViewCell(style: .value1, reuseIdentifier: nil)
        cell.backgroundColor = FormViewController.cellColor
        cell.selectionStyle = .none
        var content = cell.defaultContentConfiguration()
        content.textProperties.font = Theme.font(17)
        content.textProperties.color = Theme.text
        if let symbol { content.image = FormViewController.icon(symbol) }
        switch row {
        case .symbol, .dimmed, .noted, .pressed: break
        case let .lined(title, note, _):
            let image = content.image
            content = .subtitleCell()
            content.image = image
            content.text = title
            content.textProperties.font = Theme.font(17)
            content.textProperties.color = Theme.text
            content.secondaryText = note
            content.secondaryTextProperties.font = Theme.font(13)
            content.secondaryTextProperties.color = .secondaryLabel
            content.textToSecondaryTextVerticalPadding = 2
            content.directionalLayoutMargins.top = 10
            content.directionalLayoutMargins.bottom = 10
            cell.accessoryType = .disclosureIndicator
            cell.selectionStyle = .default
        case let .entry(title, note, value, warns, action):
            if action != nil { cell.selectionStyle = .default }
            let row = FormEntryRow(title: title, note: note, value: value, warns: warns, leads: action != nil,
                                   width: tableView.bounds.width - tableView.layoutMargins.left - tableView.layoutMargins.right)
            cell.contentView.addSubview(row)
            row.pin(to: cell.contentView, insets: UIEdgeInsets(top: 6, left: 0, bottom: 6, right: 0))
            row.heightAnchor.constraint(equalToConstant: row.contentHeight).isActive = true
            return cell
        case let .crossed(title, remove):
            content.text = title
            cell.accessoryView = FormCross(Lf("Убрать %@", title)) { [weak self, weak cell] in
                Haptics.tap()
                guard let self else { return }
                remove()
                if let cell, let path = self.tableView.indexPath(for: cell) { self.rebuild(removingRowAt: path) } else { self.rebuild() }
            }
        case let .adder(placeholder, keyboard, add):
            return Self.typing(FormAdder(placeholder: placeholder, keyboard: keyboard, add: add), symbol ?? "plus", in: cell)
        case let .asker(placeholder, keyboard, text, ask, cleared):
            let field = FormAdder(placeholder: placeholder, keyboard: keyboard) { ask($0); return true }
            field.keeps = true
            field.returnKeyType = .search
            field.text = text()
            field.cleared = cleared
            return Self.typing(field, symbol ?? "magnifyingglass", in: cell)
        case let .link(own, title, _):
            content.text = title
            if let own { content.image = FormViewController.icon(own) }
            cell.accessoryType = .disclosureIndicator
            cell.selectionStyle = .default
        case let .item(title, detail, _):
            content.text = title
            content.secondaryText = detail
            content.secondaryTextProperties.font = Theme.font(15)
            content.secondaryTextProperties.color = .secondaryLabel
            cell.accessoryType = .disclosureIndicator
            cell.selectionStyle = .default
        case let .toggle(title, get, set):
            content.text = title
            let toggle = AccentSwitch()
            toggle.addTactileToggle()
            toggle.isOn = get()
            toggle.onTintColor = Theme.accent
            toggle.addAction(UIAction { [weak self, weak toggle] _ in
                self?.toggledAt = Date()
                set(toggle?.isOn ?? false)
            }, for: .valueChanged)
            cell.accessoryView = toggle
        case let .picker(title, options, get, set):
            content.text = title
            let button = UIButton(type: .system)
            var configuration = UIButton.Configuration.plain()
            configuration.title = options.first { $0.value == get() }?.title
            configuration.image = UIImage(systemName: "chevron.up.chevron.down", withConfiguration: UIImage.SymbolConfiguration(pointSize: 11, weight: .semibold))
            configuration.imagePlacement = .trailing
            configuration.imagePadding = 4
            configuration.contentInsets = .zero
            configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
                var attributes = attributes
                attributes.font = Theme.font(17)
                return attributes
            }
            button.configuration = configuration
            button.showsMenuAsPrimaryAction = true
            button.menu = UIMenu(children: options.map { option in
                UIAction(title: option.title, state: option.value == get() ? .on : .off) { [weak self] _ in
                    set(option.value)
                    self?.rebuild()
                }
            })
            button.sizeToFit()
            cell.accessoryView = button
        case let .menu(title, value, build):
            content.text = title
            let button = MenuButton(type: .system)
            func configure(_ button: UIButton) {
                var configuration = UIButton.Configuration.plain()
                configuration.title = value()
                configuration.image = UIImage(systemName: "chevron.up.chevron.down", withConfiguration: UIImage.SymbolConfiguration(pointSize: 11, weight: .semibold))
                configuration.imagePlacement = .trailing
                configuration.imagePadding = 4
                configuration.contentInsets = .zero
                configuration.titleLineBreakMode = .byTruncatingTail
                configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
                    var attributes = attributes
                    attributes.font = Theme.font(17)
                    return attributes
                }
                button.configuration = configuration
                button.sizeToFit()
                button.frame.size.width = min(button.frame.width, 220)
            }
            weak var weakButton = button
            func refresh() {
                guard let button = weakButton else { return }
                // 3.8.3 (the owner: a jerk choosing one server): the menu closes into the
                // button; it showed the old value as it landed, then jumped to the new
                // one. Now the value changes at the choice, so the menu lands on it.
                button.needsRedraw = true
                button.onMenuEnd?()
            }
            configure(button)
            button.onMenuEnd = { [weak button] in
                guard let button, button.needsRedraw else { return }
                button.needsRedraw = false
                UIView.performWithoutAnimation {
                    configure(button)
                    button.fit?()
                    button.superview?.setNeedsLayout()
                    button.superview?.layoutIfNeeded()
                }
            }
            button.showsMenuAsPrimaryAction = true
            // Built afresh each time it opens: the marks show what is chosen now.
            button.menu = UIMenu(children: [UIDeferredMenuElement.uncached { completion in completion(build(refresh).children) }])
            cell.accessoryView = button
        case let .card(title, detail, action):
            cell.backgroundColor = .clear
            cell.separatorInset = UIEdgeInsets(top: 0, left: 10_000, bottom: 0, right: 0)
            let row = FormCardRow(title: title, detail: detail, action: action)
            cell.contentView.addSubview(row)
            row.pin(to: cell.contentView, insets: UIEdgeInsets(top: 3, left: 0, bottom: 3, right: 0))
            row.heightAnchor.constraint(equalToConstant: FormCardRow.height).isActive = true
            return cell
        case let .plain(height, make):
            cell.backgroundColor = .clear
            cell.separatorInset = UIEdgeInsets(top: 0, left: 10_000, bottom: 0, right: 0)
            let view = make()
            cell.contentView.addSubview(view)
            view.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                view.topAnchor.constraint(equalTo: cell.contentView.topAnchor),
                view.bottomAnchor.constraint(equalTo: cell.contentView.bottomAnchor),
                view.leadingAnchor.constraint(equalTo: cell.contentView.leadingAnchor),
                view.trailingAnchor.constraint(equalTo: cell.contentView.trailingAnchor),
                view.heightAnchor.constraint(equalToConstant: height),
            ])
            return cell
        case let .custom(height, make):
            let view = make()
            cell.contentView.addSubview(view)
            view.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                view.topAnchor.constraint(equalTo: cell.contentView.topAnchor, constant: 12),
                view.bottomAnchor.constraint(equalTo: cell.contentView.bottomAnchor, constant: -12),
                view.leadingAnchor.constraint(equalTo: cell.contentView.leadingAnchor, constant: 20),
                view.trailingAnchor.constraint(equalTo: cell.contentView.trailingAnchor, constant: -20),
                view.heightAnchor.constraint(equalToConstant: height),
            ])
            return cell
        case let .slider(title, get, set):
            let label = UILabel(title, font: Theme.font(15))
            let slider = UISlider()
            slider.minimumValue = 0.05
            slider.maximumValue = 1
            slider.value = Float(get())
            slider.minimumTrackTintColor = Theme.accentInk
            slider.addAction(UIAction { [weak slider] _ in set(Double(slider?.value ?? 1)) }, for: .touchUpInside)
            let stack = UIStackView(.vertical, spacing: 6, alignment: .fill, [label, slider])
            cell.contentView.addSubview(stack)
            stack.pin(to: cell.contentView, insets: UIEdgeInsets(top: 12, left: 20, bottom: 12, right: 20))
            return cell
        case let .note(text):
            content.text = text
            content.textProperties.font = Theme.font(13)
            content.textProperties.color = .secondaryLabel
        case let .button(title, destructive, _):
            content.text = title
            content.textProperties.color = destructive ? .systemRed : accented ? Theme.accentInk : Theme.text
            cell.selectionStyle = .default
        case let .value(title, detail):
            content.text = title
            content.secondaryText = detail()
            content.secondaryTextProperties.font = Theme.font(15)
        case let .swatch(title, image, _):
            content.text = title
            // 3.5.28 (the owner): just the circle, as the colour rows show theirs.
            let picture = UIImageView(image: image())
            picture.frame = CGRect(origin: .zero, size: picture.image?.size ?? CGSize(width: 28, height: 28))
            // It leads to a page of its own.
            let chevron = UIImageView(image: UIImage(systemName: "chevron.right", withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold)))
            chevron.tintColor = .tertiaryLabel
            let pair = UIView(frame: CGRect(x: 0, y: 0, width: picture.frame.width + 10 + chevron.frame.width, height: picture.frame.height))
            chevron.frame.origin = CGPoint(x: picture.frame.width + 10, y: (pair.frame.height - chevron.frame.height) / 2)
            pair.addSubview(picture)
            pair.addSubview(chevron)
            cell.accessoryView = pair
            cell.selectionStyle = .default
        case let .color(title, get, _), let .paint(title, get, _, _):
            content.text = title
            let well = UIView(frame: CGRect(x: 0, y: 0, width: 28, height: 28))
            well.backgroundColor = get()
            well.layer.cornerRadius = 14
            well.layer.borderWidth = 3
            well.layer.borderColor = UIColor.systemGray4.cgColor
            cell.accessoryView = well
            cell.selectionStyle = .default
        case let .check(title, selected, _):
            content.text = title
            cell.accessoryType = selected() ? .checkmark : .none
            cell.selectionStyle = .default
        case let .field(title, placeholder, get, set, keyboard):
            let stacked = inner == .compact
            let label = UILabel(title, font: stacked ? Theme.font(12) : Theme.font(17), color: stacked ? .secondaryLabel : Theme.text)
            label.setContentHuggingPriority(.required, for: .horizontal)
            label.setContentCompressionResistancePriority(.required, for: .horizontal)
            let field = UITextField()
            field.text = get()
            field.placeholder = placeholder
            field.font = Theme.font(17)
            field.textAlignment = .right
            field.textColor = .secondaryLabel
            field.keyboardType = keyboard
            field.autocapitalizationType = .none
            field.autocorrectionType = .no
            field.spellCheckingType = .no
            field.clearButtonMode = .whileEditing
            field.addAction(UIAction { [weak field] _ in set(field?.text ?? "") }, for: .editingChanged)
            if accented {
                field.textColor = Theme.accentInk
                if keyboard == .default { field.autocapitalizationType = .sentences }
                // «Done» puts the keyboard away: with something to do at that, the field does it itself.
                field.returnKeyType = .done
                field.addAction(UIAction { _ in }, for: .editingDidEndOnExit)
            }
            if stacked {
                // 2: the name small above the value.
                field.textAlignment = .natural
                field.textColor = Theme.text
                let column = UIStackView(.vertical, spacing: 2, alignment: .fill, [label, field])
                cell.contentView.addSubview(column)
                column.pin(to: cell.contentView, insets: UIEdgeInsets(top: 9, left: 20, bottom: 9, right: 16))
                return cell
            }
            let stack = UIStackView(.horizontal, spacing: 12, alignment: .center, [Self.iconView(symbol, tinted: look == .cards && inner != .big), label, field].compactMap { $0 })
            cell.contentView.addSubview(stack)
            stack.pin(to: cell.contentView, insets: UIEdgeInsets(top: 11, left: accented ? 16 : 20, bottom: 11, right: accented ? 20 : 16))
            stack.heightAnchor.constraint(greaterThanOrEqualToConstant: 30).isActive = true
            return cell
        case let .text(title, placeholder, get, set, keyboard):
            let label = UILabel(title, font: Theme.font(17), color: Theme.text)
            let head = UIStackView(.horizontal, spacing: 12, alignment: .center, [Self.iconView(symbol, tinted: look == .cards && inner != .big), label].compactMap { $0 })
            let field = FormTextView(placeholder: placeholder)
            field.text = get()
            field.showPlaceholder()
            field.font = Theme.font(15)
            field.textColor = .secondaryLabel
            field.keyboardType = keyboard
            field.returnKeyType = .done
            field.autocapitalizationType = .none
            field.autocorrectionType = .no
            field.spellCheckingType = .no
            field.smartDashesType = .no
            field.smartQuotesType = .no
            field.onChange = set
            field.onResize = { [weak self] in
                UIView.performWithoutAnimation { self?.tableView.performBatchUpdates(nil) }
            }
            // The value lines up with the title, past the symbol.
            let value = UIView()
            value.addSubview(field)
            field.pin(to: value, insets: UIEdgeInsets(top: 0, left: symbol == nil ? 0 : 41, bottom: 0, right: 0))
            let stack = UIStackView(.vertical, spacing: 6, alignment: .fill, [head, value])
            cell.contentView.addSubview(stack)
            stack.pin(to: cell.contentView, insets: UIEdgeInsets(top: 11, left: 20, bottom: 11, right: 16))
            return cell
        }
        cell.contentConfiguration = content
        return cell
    }

    /// The sign, the text and what ends the row stand where the other rows have them.
    private static func typing(_ field: FormAdder, _ symbol: String, in cell: UITableViewCell) -> UITableViewCell {
        let stack = UIStackView(.horizontal, spacing: 16, alignment: .center, [iconView(symbol, tinted: true), field].compactMap { $0 })
        cell.contentView.addSubview(stack)
        stack.pin(to: cell.contentView, insets: UIEdgeInsets(top: 11, left: 16, bottom: 11, right: 20))
        stack.heightAnchor.constraint(greaterThanOrEqualToConstant: 30).isActive = true
        return cell
    }

    /// 2: a choice of up to three as segments under its name.
    private func segmentCell(title: String, options: [(value: String, title: String)], get: @escaping () -> String, set: @escaping (String) -> Void, info: Bool) -> UITableViewCell {
        let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
        cell.backgroundColor = FormViewController.cellColor
        cell.selectionStyle = .none
        let sign = Self.sign(for: title)
        let icon = UIImageView(image: Self.icon(sign, tint: Self.signTint(sign)))
        icon.setContentHuggingPriority(.required, for: .horizontal)
        let label = UILabel(title, font: Theme.font(17), color: Theme.text)
        if info { label.attributedText = Self.titleWithInfo(title, mark: "questionmark.circle") }
        let head = UIStackView(.horizontal, spacing: 12, alignment: .center, [icon, label])
        let segments = UISegmentedControl(items: options.map { $0.title })
        segments.selectedSegmentIndex = options.firstIndex { $0.value == get() } ?? UISegmentedControl.noSegment
        segments.setTitleTextAttributes([.font: Theme.font(13, .medium)], for: .normal)
        segments.setTitleTextAttributes([.font: Theme.font(13, .semibold)], for: .selected)
        segments.addAction(UIAction { [weak self, weak segments] _ in
            guard let index = segments?.selectedSegmentIndex, options.indices.contains(index) else { return }
            Haptics.selection()
            self?.toggledAt = Date()
            set(options[index].value)
            self?.rebuild()
        }, for: .valueChanged)
        let stack = UIStackView(.vertical, spacing: 10, alignment: .fill, [head, segments])
        cell.contentView.addSubview(stack)
        stack.pin(to: cell.contentView, insets: UIEdgeInsets(top: 11, left: 20, bottom: 12, right: 16))
        return cell
    }

    override func tableView(_ tableView: UITableView, willDisplay cell: UITableViewCell, forRowAt indexPath: IndexPath) {
        if infos[indexPath] != nil, look != .single, look != .summary { cell.selectionStyle = .default }
        if dressed { InnerLook.dress(cell, at: indexPath, in: tableView) }
        heights.rows[indexPath] = cell.frame.height
    }

    /// 3.5.23 (the owner): a small ⓘ after the title of a setting that has a description.
    static func titleWithInfo(_ title: String, mark name: String = "info.circle", size: CGFloat = 17) -> NSAttributedString {
        // The space does not break: where a name takes two lines, its mark goes with the last word and not alone.
        let text = NSMutableAttributedString(string: title + "\u{00A0}", attributes: [.font: Theme.font(size), .foregroundColor: Theme.text])
        if let mark = UIImage(systemName: name, withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .regular))?
            .withTintColor(.tertiaryLabel, renderingMode: .alwaysOriginal) {
            let attachment = NSTextAttachment(image: mark)
            let font = Theme.font(size)
            attachment.bounds = CGRect(x: 0, y: (font.capHeight - mark.size.height) / 2, width: mark.size.width, height: mark.size.height)
            text.append(NSAttributedString(attachment: attachment))
        }
        return text
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        // 3.5.23 (the owner: a row stayed dimmed all the way to the next page): the
        // shade goes the moment the finger lifts, as in iOS's own Settings.
        tableView.deselectRow(at: indexPath, animated: false)
        if let info = infos[indexPath], look != .single, look != .summary, let cell = tableView.cellForRow(at: indexPath), !InfoBubble.isShown {
            Haptics.tap()
            InfoBubble.show(info, under: cell, in: view.window ?? view)
            return
        }
        if case let .pressed(_, action) = sections[indexPath.section].rows[indexPath.row] {
            Haptics.tap()
            action()
            return
        }
        // 3.5.13 (the owner): the settings' buttons answer to the touch.
        switch sections[indexPath.section].rows[indexPath.row].bare {
        case let .link(_, _, action), let .button(_, _, action), let .swatch(_, _, action), let .item(_, _, action),
             let .lined(_, _, action), let .entry(_, _, _, _, action?):
            Haptics.tap()
            action()
        case .adder, .asker:
            // Beside the field, on the plus.
            (tableView.cellForRow(at: indexPath)?.contentView).flatMap(FormAdder.first(in:))?.becomeFirstResponder()
        case let .check(_, _, action):
            Haptics.tap()
            action()
            rebuild()
        case let .paint(title, get, set, reset):
            Haptics.tap()
            let panel = ColorPanelController(title: title, color: get(), pick: { [weak self] in set($0); self?.rebuild() },
                                             reset: { [weak self] in reset(); self?.rebuild() })
            present(panel, animated: true)
        case let .color(_, get, set):
            Haptics.tap()
            colorSetter = set
            let picker = UIColorPickerViewController()
            picker.selectedColor = get()
            picker.supportsAlpha = false
            picker.delegate = self
            picker.view.tintColor = Theme.accentInk
            present(picker, animated: true)
        default: break
        }
    }

    func colorPickerViewControllerDidFinish(_ viewController: UIColorPickerViewController) {
        colorSetter?(viewController.selectedColor)
        colorSetter = nil
        rebuild()
    }
}


/// 3.5.23: a setting's description, a card under the setting (above it when
/// there is no room), in the menus' even tone. Any touch closes it.
final class InfoBubble: UIView {
    private static weak var current: InfoBubble?
    static var isShown: Bool { current?.superview != nil }
    private let card = UIView()
    private let label = UILabel()

    static func show(_ text: String, under anchor: UIView, in host: UIView) {
        current?.close()
        let bubble = InfoBubble(frame: host.bounds)
        bubble.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        host.addSubview(bubble)
        bubble.overrideUserInterfaceStyle = anchor.traitCollection.userInterfaceStyle
        bubble.build(text)
        let row = anchor.convert(anchor.bounds, to: bubble)
        let safe = host.safeAreaInsets
        let width = min(host.bounds.width - 32, 520)
        let size = bubble.card.systemLayoutSizeFitting(CGSize(width: width, height: UIView.layoutFittingCompressedSize.height),
                                                       withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel)
        let below = row.maxY + 6, above = row.minY - 6 - size.height
        let y = below + size.height <= host.bounds.height - safe.bottom - 90 ? below : max(safe.top + 8, above)
        bubble.card.frame = CGRect(x: (host.bounds.width - width) / 2, y: y, width: width, height: size.height)
        let down = y == below
        bubble.card.layer.anchorPoint = CGPoint(x: 0.5, y: down ? 0 : 1)
        bubble.card.frame = CGRect(x: (host.bounds.width - width) / 2, y: y, width: width, height: size.height)
        bubble.card.alpha = 0
        bubble.card.transform = CGAffineTransform(scaleX: 0.92, y: 0.92)
        UIView.animate(withDuration: 0.38, delay: 0, usingSpringWithDamping: 0.82, initialSpringVelocity: 0, options: [.allowUserInteraction]) {
            bubble.card.alpha = 1
            bubble.card.transform = .identity
        }
        UIAccessibility.post(notification: .announcement, argument: text)
        current = bubble
    }

    private func build(_ text: String) {
        backgroundColor = .clear
        card.backgroundColor = HoldMenuView.fill
        card.layer.cornerRadius = 20
        card.layer.cornerCurve = .continuous
        card.layer.shadowColor = UIColor.black.cgColor
        card.layer.shadowOpacity = traitCollection.userInterfaceStyle == .dark ? 0.4 : 0.14
        card.layer.shadowRadius = 18
        card.layer.shadowOffset = CGSize(width: 0, height: 6)
        label.text = text
        label.font = Theme.font(15)
        label.textColor = .label
        label.numberOfLines = 0
        card.addSubview(label)
        label.pin(to: card, insets: UIEdgeInsets(top: 14, left: 16, bottom: 14, right: 16))
        addSubview(card)
        card.isAccessibilityElement = true
        card.accessibilityLabel = text
    }

    /// 3.5.26 (the owner): any touch, anywhere, only closes it — the same row again
    /// closes it rather than opening it once more, another row does not open its
    /// own, and nothing under it is pressed.
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard superview != nil, isUserInteractionEnabled else { return nil }
        return self
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        close()
    }

    func close() {
        guard superview != nil, isUserInteractionEnabled else { return }
        isUserInteractionEnabled = false
        if Self.current === self { Self.current = nil }
        UIView.animate(withDuration: 0.2, delay: 0, options: [.beginFromCurrentState]) {
            self.card.alpha = 0
            self.card.transform = CGAffineTransform(scaleX: 0.96, y: 0.96)
        } completion: { _ in self.removeFromSuperview() }
    }
}


/// The settings' list: a touch that starts on a control still scrolls the list.
final class FormTableView: UITableView {
    /// PTLab 3.19: the page's own bar (`PageBar`) keeps its place as the list lays out.
    var onLayout: (() -> Void)?
    /// PTLab 3.22: the glass bar of actions (inner pages, variant 4) keeps to the bottom.
    var onLayoutDock: (() -> Void)?
    /// A table page's list as iOS makes it: as wide as the screen from the start (the traffic
    /// sheets measure their header before the page is laid out).
    static func page() -> FormTableView { FormTableView(frame: UIScreen.main.bounds, style: .insetGrouped) }

    /// PTLab 3.44 (the owner: the auto-select's page over the servers' panel did not go with it): the page stands on the
    /// panel's plain background and its cards are the panel's, solid and without an outline. Set before the page is dressed.
    var plain = false

    /// PTLab 3.32: the page's background over its top edge, under the bar.
    var veil: TopVeil? {
        didSet {
            guard veil !== oldValue else { return }
            oldValue?.removeFromSuperview()
            if let veil { addSubview(veil) }
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        veil?.place(over: bounds, bar: safeAreaInsets.top)
        onLayout?()
        onLayoutDock?()
    }

    /// PTLab 3.41: the card whose rows are on the move (`InnerLook.together`).
    var card: CardPlate?

    /// The cells there are, in the table itself or in the wrapper iOS keeps them in. `visibleCells` may lay the table out
    /// first, and ask for rows the list has already lost.
    var cells: [UITableViewCell] {
        subviews.flatMap { view in (view as? UITableViewCell).map { [$0] } ?? view.subviews.compactMap { $0 as? UITableViewCell } }
    }

    /// The rows have come to rest and draw their card themselves again.
    func partCard() {
        guard let card else { return }
        self.card = nil
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for cell in cells { (cell.backgroundView as? InnerCellBack)?.bare = false }
        card.removeFromSuperview()
        CATransaction.commit()
    }

    override func reloadData() {
        partCard()
        super.reloadData()
    }

    /// PTLab 3.41: a list being put in order (`LiftWatch`).
    private weak var lift: LiftWatch?

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil, isEditing, InnerLook.on else { return }
        let watch = lift ?? LiftWatch(on: self)
        lift = watch
        watch.watch(for: 1.5)
    }

    override func touchesShouldCancel(in view: UIView) -> Bool {
        view is UISwitch || view is UIButton ? true : super.touchesShouldCancel(in: view)
    }
}

/// 3.5.23 (the owner): the system's colour panel with «Сбросить» for the part it
/// was opened for, under the colours.
final class ColorPanelController: UIViewController, UIColorPickerViewControllerDelegate {
    private let picker = UIColorPickerViewController()
    private let pick: (UIColor) -> Void
    private let reset: () -> Void
    /// What it opened with: closing it unchanged changes nothing (no ✓ to save).
    private var initial = ""

    init(title: String, color: UIColor, pick: @escaping (UIColor) -> Void, reset: @escaping () -> Void) {
        self.pick = pick
        self.reset = reset
        super.init(nibName: nil, bundle: nil)
        picker.title = title
        picker.selectedColor = color
        initial = color.hexString
        picker.supportsAlpha = false
        picker.delegate = self
        // 3.10.2: its marks and selection in the accent, not the built-in red.
        picker.view.tintColor = Theme.accentInk
        modalPresentationStyle = .pageSheet
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        addChild(picker)
        view.addSubview(picker.view)
        picker.didMove(toParent: self)
        var config = UIButton.Configuration.gray()
        config.title = L("Сбросить")
        config.image = UIImage(systemName: "arrow.uturn.backward")
        config.imagePadding = 8
        config.cornerStyle = .capsule
        config.buttonSize = .large
        config.baseForegroundColor = .label
        let resetButton = UIButton(configuration: config, primaryAction: UIAction { [weak self] _ in
            Haptics.tap()
            self?.reset()
            self?.dismiss(animated: true)
        })
        resetButton.accessibilityHint = L("Вернуть исходный цвет")
        for item in [picker.view!, resetButton] as [UIView] { item.translatesAutoresizingMaskIntoConstraints = false }
        view.addSubview(resetButton)
        NSLayoutConstraint.activate([
            picker.view.topAnchor.constraint(equalTo: view.topAnchor),
            picker.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            picker.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            picker.view.bottomAnchor.constraint(equalTo: resetButton.topAnchor, constant: -12),
            resetButton.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 20),
            resetButton.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -20),
            resetButton.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -12),
        ])
    }

    func colorPickerViewController(_ viewController: UIColorPickerViewController, didSelect color: UIColor, continuously: Bool) {
        guard !continuously, color.hexString != initial else { return }
        pick(color)
    }

    func colorPickerViewControllerDidFinish(_: UIColorPickerViewController) {
        if picker.selectedColor.hexString != initial { pick(picker.selectedColor) }
        dismiss(animated: true)
    }
}

/// 3.7.1: a page as a card of its own (`FormRow.card`). PTLab 3.43 (the owner): it is not swiped any more.
final class FormCardRow: TapControl {
    static let height: CGFloat = 54

    init(title: String, detail: String, action: @escaping () -> Void) {
        super.init(frame: .zero)
        // PTLab 3.24 (the owner: a new rule stayed a white plate): the inner pages' veil.
        backgroundColor = InnerLook.on ? TrialGroup.fill : FormViewController.cellColor
        InnerLook.edge(self)
        layer.cornerRadius = 14
        layer.cornerCurve = .continuous
        pressScale = 1
        onTap = {
            Haptics.tap()
            action()
        }
        let name = UILabel(title, font: Theme.font(17), color: Theme.text)
        name.lineBreakMode = .byTruncatingTail
        let value = UILabel(detail, font: Theme.font(15), color: .secondaryLabel)
        value.setContentCompressionResistancePriority(.required, for: .horizontal)
        let chevron = UIImageView(image: UIImage(systemName: "chevron.right", withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold)))
        chevron.tintColor = .tertiaryLabel
        chevron.setContentHuggingPriority(.required, for: .horizontal)
        let line = UIStackView(.horizontal, spacing: 8, alignment: .center, [name, UIView(), value, chevron])
        line.isUserInteractionEnabled = false
        addSubview(line)
        line.pin(to: self, insets: UIEdgeInsets(top: 0, left: 16, bottom: 0, right: 14))
        isAccessibilityElement = true
        accessibilityLabel = title + ", " + detail
        accessibilityTraits = .button
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }
}

/// PTLab 3.41: a line of a card with a small one under it and what is set on the right (`FormRow.entry`). PTLab 3.43
/// (the owner): it is not swiped any more.
final class FormEntryRow: UIView {
    let contentHeight: CGFloat
    static let chevron = UIImage(systemName: "chevron.right", withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold))

    init(title: String, note: String, value: String, warns: Bool, leads: Bool = true, width: CGFloat) {
        let name = UILabel(title, font: Theme.font(17), color: Theme.text)
        name.lineBreakMode = .byTruncatingTail
        let small = UILabel(note, font: Theme.font(13), color: .secondaryLabel)
        small.numberOfLines = 2
        let state = UILabel(value, font: Theme.font(15), color: warns ? .systemOrange : .secondaryLabel)
        state.lineBreakMode = .byTruncatingTail
        state.setContentHuggingPriority(.required, for: .horizontal)
        state.setContentCompressionResistancePriority(UILayoutPriority(751), for: .horizontal)
        let chevron = UIImageView(image: Self.chevron)
        chevron.tintColor = .tertiaryLabel
        chevron.setContentHuggingPriority(.required, for: .horizontal)
        chevron.setContentCompressionResistancePriority(.required, for: .horizontal)
        let texts = UIStackView(.vertical, spacing: 2, alignment: .fill, [name, small])
        let line = UIStackView(.horizontal, spacing: 8, alignment: .center, leads ? [texts, state, chevron] : [texts, state])
        let whole = width - 36
        let open = CGSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        // «Сервера больше нет» is long: a short name leaves it more than its share.
        let after = leads ? ceil(chevron.sizeThatFits(open).width) + 16 : 8
        let side = min(0.6, max(0.45, (whole - ceil(name.sizeThatFits(open).width) - after) / max(whole, 1)))
        // As tall as its two or three lines of text at this width.
        let rest = whole - min(ceil(state.sizeThatFits(open).width), whole * side) - after
        let texted = name.sizeThatFits(open).height + 2 + small.sizeThatFits(CGSize(width: max(60, rest), height: .greatestFiniteMagnitude)).height
        contentHeight = max(48, ceil(texted) + 8)
        super.init(frame: .zero)
        // The touch is the cell's.
        isUserInteractionEnabled = false
        addSubview(line)
        line.pin(to: self, insets: UIEdgeInsets(top: 0, left: 16, bottom: 0, right: 20))
        state.widthAnchor.constraint(lessThanOrEqualTo: line.widthAnchor, multiplier: side).isActive = true
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }
}

/// PTLab 3.41: the ✕ of `FormRow.crossed`: small, and taking the finger as widely as any button.
final class FormCross: UIButton {
    /// Its own picture: the cell keeps an accessory at full strength while the rest of the row goes.
    private let mark = UIImageView(image: UIImage(systemName: "xmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: 14, weight: .semibold)))
    private var goes = false

    init(_ label: String, _ action: @escaping () -> Void) {
        super.init(frame: CGRect(x: 0, y: 0, width: 20, height: 44))
        mark.tintColor = .secondaryLabel
        // The symbol has some air on its right: its edge under the other rows' arrows and switches.
        mark.frame.origin = CGPoint(x: bounds.width - mark.bounds.width + 2, y: (bounds.height - mark.bounds.height) / 2)
        mark.autoresizingMask = [.flexibleLeftMargin, .flexibleTopMargin, .flexibleBottomMargin]
        addSubview(mark)
        accessibilityLabel = label
        addAction(UIAction { _ in action() }, for: .touchUpInside)
    }

    /// With its row; the finger let go after that brings it back no more.
    func fade() {
        goes = true
        mark.alpha = 0
    }

    override var isHighlighted: Bool {
        didSet { if !goes { mark.alpha = isHighlighted ? 0.4 : 1 } }
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    override func point(inside point: CGPoint, with _: UIEvent?) -> Bool { bounds.insetBy(dx: -14, dy: 0).contains(point) }
}

/// PTLab 3.41: the field of `FormRow.adder`. What is typed goes at «Return», and the keyboard stays for the next one; what
/// is left in it goes as the field is left.
final class FormAdder: UITextField, UITextFieldDelegate {
    private let add: (String) -> Bool
    /// Not taken as it stands: it waits to be put right, and is not asked about twice.
    private var refused: String?
    /// 5.0 beta 8 (`FormRow.asker`): what is typed stays, and goes nowhere but by the keyboard's own key.
    var keeps = false
    var cleared: (() -> Void)?

    init(placeholder: String, keyboard: UIKeyboardType, add: @escaping (String) -> Bool) {
        self.add = add
        super.init(frame: .zero)
        self.placeholder = placeholder
        accessibilityLabel = placeholder
        font = Theme.font(17)
        textColor = Theme.accentInk
        keyboardType = keyboard
        returnKeyType = .done
        autocapitalizationType = .none
        autocorrectionType = .no
        spellCheckingType = .no
        smartDashesType = .no
        clearButtonMode = .whileEditing
        delegate = self
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    private func hand() {
        let typed = (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !typed.isEmpty, typed != refused else { return }
        // Emptied first: the list may be drawn anew, and the field left, while it is being taken.
        text = ""
        guard !add(typed) else { return }
        refused = typed
        text = typed
    }

    func textFieldShouldReturn(_: UITextField) -> Bool {
        let typed = (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if keeps || typed.isEmpty { resignFirstResponder() } else { hand() }
        if keeps, !typed.isEmpty { _ = add(typed) }
        return false
    }

    func textFieldDidEndEditing(_: UITextField) { if !keeps { hand() } }

    func textFieldShouldClear(_: UITextField) -> Bool {
        cleared?()
        return true
    }

    static func first(in view: UIView) -> FormAdder? {
        if let field = view as? FormAdder { return field }
        for inner in view.subviews { if let found = first(in: inner) { return found } }
        return nil
    }
}

/// 3.8 beta 6: a menu button that says when its menu closes (to redraw its value
/// then, not while the menu hangs from it).
final class MenuButton: UIButton {
    var onMenuEnd: (() -> Void)?
    /// PTLab 3.41: makes room for the value beside its setting's name.
    var fit: (() -> Void)?
    var needsRedraw = false
    private(set) var isMenuOpen = false

    override func contextMenuInteraction(_ interaction: UIContextMenuInteraction, willDisplayMenuFor configuration: UIContextMenuConfiguration,
                                         animator: (any UIContextMenuInteractionAnimating)?) {
        super.contextMenuInteraction(interaction, willDisplayMenuFor: configuration, animator: animator)
        isMenuOpen = true
    }

    override func contextMenuInteraction(_ interaction: UIContextMenuInteraction, willEndFor configuration: UIContextMenuConfiguration,
                                         animator: (any UIContextMenuInteractionAnimating)?) {
        super.contextMenuInteraction(interaction, willEndFor: configuration, animator: animator)
        if let animator {
            animator.addCompletion { [weak self] in
                self?.isMenuOpen = false
                self?.onMenuEnd?()
            }
        } else {
            isMenuOpen = false
            onMenuEnd?()
        }
    }
}


/// PTLab 3.20, mock-up В: the page's switches as pills — a tap turns one on or off.
final class FormPills: UIView {
    private var pills: [UIButton] = []
    private static var font: UIFont { Theme.font(15, .medium) }
    private static let spacing: CGFloat = 8
    private static let pillHeight: CGFloat = 36

    init(_ switches: [(String, () -> Bool, (Bool) -> Void)], changed: @escaping () -> Void) {
        super.init(frame: .zero)
        for (title, get, set) in switches {
            let pill = UIButton(type: .system)
            func paint() {
                let on = get()
                var configuration = UIButton.Configuration.filled()
                configuration.title = title
                configuration.cornerStyle = .capsule
                configuration.baseBackgroundColor = on ? Theme.accent : FormViewController.cellColor
                configuration.baseForegroundColor = on ? Theme.onAccent : Theme.text
                configuration.image = UIImage(systemName: on ? "checkmark" : "circle", withConfiguration: UIImage.SymbolConfiguration(pointSize: 11, weight: .bold))
                configuration.imagePadding = 6
                configuration.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 14, bottom: 0, trailing: 14)
                configuration.titleLineBreakMode = .byTruncatingTail
                configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
                    var attributes = attributes
                    attributes.font = FormPills.font
                    return attributes
                }
                pill.configuration = configuration
            }
            paint()
            pill.addAction(UIAction { _ in
                Haptics.tap()
                set(!get())
                UIView.performWithoutAnimation { paint() }
                changed()
            }, for: .touchUpInside)
            addSubview(pill)
            pills.append(pill)
        }
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    private static func width(_ title: String, in width: CGFloat) -> CGFloat {
        min(width, ceil((title as NSString).size(withAttributes: [.font: font]).width) + 14 * 2 + 6 + 14)
    }

    /// The rows the pills take at this width.
    static func height(_ titles: [String], width: CGFloat) -> CGFloat {
        var x: CGFloat = 0
        var rows: CGFloat = 1
        for title in titles {
            let w = Self.width(title, in: width)
            if x > 0, x + w > width { rows += 1; x = 0 }
            x += w + spacing
        }
        return rows * pillHeight + (rows - 1) * spacing + 4
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        var x: CGFloat = 0
        var y: CGFloat = 0
        for pill in pills {
            let w = Self.width(pill.configuration?.title ?? "", in: bounds.width)
            if x > 0, x + w > bounds.width { x = 0; y += Self.pillHeight + Self.spacing }
            pill.frame = CGRect(x: x, y: y, width: w, height: Self.pillHeight)
            x += w + Self.spacing
        }
    }
}


/// PTLab 3.22, variant 3: a group's sign and name inside its card.
final class FormGroupHead: UIView {
    init(sign: String, title: String) {
        super.init(frame: .zero)
        let icon = UIImageView(image: FormViewController.icon(sign, tint: FormViewController.signTint(sign)))
        icon.transform = CGAffineTransform(scaleX: 0.76, y: 0.76)
        icon.setContentHuggingPriority(.required, for: .horizontal)
        let label = UILabel(title, font: Theme.font(15, .semibold), color: Theme.text)
        let stack = UIStackView(.horizontal, spacing: 8, alignment: .center, [icon, label, UIView()])
        addSubview(stack)
        stack.pin(to: self)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }
}

/// PTLab 3.22, variant 4: the page's main actions in a glass bar at the bottom.
final class FormDock: UIView {
    static let height: CGFloat = 54
    static let inset: CGFloat = 78
    private let blur = UIVisualEffectView(effect: UIBlurEffect(style: .systemThinMaterial))
    private let row = UIStackView(.horizontal, spacing: 8, alignment: .fill, [])
    private var shown: [String] = []

    override init(frame: CGRect) {
        super.init(frame: frame)
        layer.cornerRadius = 27
        layer.cornerCurve = .continuous
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.12
        layer.shadowRadius = 14
        layer.shadowOffset = CGSize(width: 0, height: 4)
        blur.layer.cornerRadius = 27
        blur.layer.cornerCurve = .continuous
        blur.clipsToBounds = true
        addSubview(blur)
        blur.pin(to: self)
        row.distribution = .fillEqually
        addSubview(row)
        row.pin(to: self, insets: UIEdgeInsets(top: 7, left: 7, bottom: 7, right: 7))
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    /// `plain`: no main action (a choice, the chosen one with a check mark).
    func show(_ actions: [InfoLook.Action], plain: Bool = false) {
        let titles = actions.map { $0.symbol + $0.title }
        guard titles != shown else { return }
        shown = titles
        row.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let main = plain ? nil : actions.lastIndex { !$0.destructive }
        for (index, action) in actions.enumerated() {
            var configuration = UIButton.Configuration.filled()
            configuration.title = action.title
            if !action.symbol.isEmpty {
                configuration.image = UIImage(systemName: action.symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 12, weight: .semibold))
                configuration.imagePadding = 5
            }
            configuration.cornerStyle = .capsule
            configuration.titleLineBreakMode = .byTruncatingTail
            let isMain = index == main
            configuration.baseBackgroundColor = isMain ? Theme.accent : .clear
            configuration.baseForegroundColor = action.destructive ? .systemRed : (isMain ? Theme.onAccent : Theme.text)
            configuration.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 8, bottom: 0, trailing: 8)
            configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
                var attributes = attributes
                attributes.font = Theme.font(14, .semibold)
                return attributes
            }
            row.addArrangedSubview(UIButton(configuration: configuration, primaryAction: UIAction { _ in
                Haptics.tap()
                action.run()
            }))
        }
    }
}
