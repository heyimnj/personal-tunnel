import TunnelCore
import UIKit

/// «Сервер для каждой сети» (5.0 beta 8, the owner, 29.12): at home one server, on someone else's Wi-Fi another, on cellular a
/// third, or none at all; the server changes by itself as the iPhone goes from one network to another (`NetworkServers`).
final class NetworkServersViewController: FormViewController {
    private var networks: NetworkServers { App.shared.networks }

    init() {
        super.init(title: L("Сервер для каждой сети"))
        accented = true
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        tableView.keyboardDismissMode = .interactive
        networks.changed.observe(self) { [weak self] in
            // Not while a name is being typed, or a menu hangs from its row: what is done here shows itself.
            guard let self, !self.choosing, FormAdder.first(in: self.tableView)?.isFirstResponder != true else { return }
            self.rebuild()
        }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        networks.isOpen = true
        rebuild()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        networks.isOpen = false
    }

    private var choosing = false

    private func change(_ change: () -> Void) {
        choosing = true
        change()
        choosing = false
    }

    /// The Wi-Fi the iPhone is on, when its name can be read.
    private var wifi: String? { if case let .wifi(name)? = networks.network { return name }; return nil }

    override func build() -> [FormSection] {
        let plan = networks.plan
        var sections = [FormSection([.note(L("VPN сам меняет сервер, когда iPhone переходит в другую сеть. Сам он от этого не включается и не выключается."))])]
        if let wifi, !plan.own.contains(where: { $0.name == wifi }) {
            sections.append(FormSection([.symbol("wifi", .button(title: Lf("Добавить текущую сеть «%@»", wifi), destructive: false) { [weak self] in
                self?.add(wifi)
                self?.rebuild()
            })]))
        }
        let place = sections.count
        var rows = plan.own.map { row(.own($0.name), $0.name) }
        rows.append(.adder(placeholder: L("Добавить Wi-Fi по названию"), keyboard: .default) { [weak self] typed in
            guard let self else { return false }
            let before = self.networks.plan.own.count
            self.add(typed)
            // The network the iPhone is on: its button above goes too.
            if typed == self.wifi { self.rebuild() } else {
                self.rebuild(insertingRowsAt: (before ..< self.networks.plan.own.count).map { IndexPath(row: $0, section: place) })
            }
            return true
        })
        sections.append(FormSection(L("Мои Wi-Fi"), rows))
        var footer = L("«Как обычно» — сервер из панели или автовыбор. «Без VPN» — трафик идёт напрямую, с вашим настоящим IP-адресом. Сервер, выбранный вручную, остаётся до смены сети.")
        if networks.isNameless {
            footer += "\n\n" + L("Название текущей сети Wi-Fi прочитать нельзя, поэтому в ней действует «Другие Wi-Fi».")
        } else if !plan.own.isEmpty, AppGroup.defaults.object(forKey: SharedKey.networkNames) as? Bool == false {
            footer += "\n\n" + L("Когда приложение закрыто, VPN не видит названий Wi-Fi. Тогда в ваших сетях действует «Другие Wi-Fi», пока вы не откроете приложение; если там стоит «Без VPN», VPN работает как обычно.")
        }
        sections.append(FormSection(L("Остальные сети"), footer: footer, [
            row(.wifi, plan.own.isEmpty ? L("Любой Wi-Fi") : L("Другие Wi-Fi")),
            row(.cellular, L("Сотовая связь")),
        ]))
        return sections
    }

    private func row(_ place: NetworkPlan.Place, _ title: String) -> FormRow {
        let row = FormRow.symbol(NetworkServers.sign(place), .menu(title: title, value: { [weak self] in Self.title(self?.networks.plan[place]) },
                                                                 menu: { [weak self] refresh in self?.menu(place, refresh) ?? UIMenu() }))
        guard place == networks.here else { return row }
        // Which network that is, where the line is for several.
        var note = L("Сейчас")
        if place == .wifi, let wifi { note = Lf("Сейчас: %@", wifi) }
        if let way = networks.plan[place], !Self.isGone(way) {
            // What puts the line aside: the traffic's mode, or the owner's own hand.
            if networks.mode == .direct || networks.mode == .vpn && way == .direct {
                note += " · " + Lf("режим «%@»", networks.mode.title)
            } else if networks.way == nil {
                note += " · " + (networks.isByHand ? L("сервер выбран вручную") : networks.isGuess ? L("как обычно: названия сети не видно") : L("первого сервера цепочки больше нет"))
            }
        }
        return .noted(note, row)
    }

    private static func isGone(_ way: NetworkPlan.Way) -> Bool {
        if case let .server(key) = way { return ServerMenu.title(key) == nil }
        return false
    }

    static func title(_ way: NetworkPlan.Way?) -> String {
        switch way {
        case nil: return L("Как обычно")
        case .direct?: return L("Без VPN")
        case let .server(key)?: return ServerMenu.title(key) ?? L("Сервера больше нет")
        }
    }

    private func menu(_ place: NetworkPlan.Place, _ refresh: @escaping () -> Void) -> UIMenu {
        let current = networks.plan[place]
        func choose(_ way: NetworkPlan.Way?) {
            change { networks.set(way, for: place) }
            refresh()
            // The small lines follow once the menu is gone.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.rebuild() }
        }
        var chosen: NetworkPlan.Key?
        if case let .server(key)? = current { chosen = key }
        var children: [UIMenuElement] = [
            UIMenu(options: .displayInline, children: [
                UIAction(title: L("Как обычно"), state: current == nil ? .on : .off) { _ in choose(nil) },
                UIAction(title: L("Без VPN"), state: current == .direct ? .on : .off) { _ in choose(.direct) },
            ]),
            UIMenu(title: L("Свой сервер"), options: .displayInline, children: ServerMenu.children(chosen: chosen) { choose(.server($0)) }),
        ]
        if case let .own(name) = place {
            children.append(UIMenu(options: .displayInline, children: [
                UIAction(title: L("Убрать из списка"), image: UIImage(systemName: "trash"), attributes: .destructive) { [weak self] _ in
                    // The menu closes into its row first.
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { self?.remove(name) }
                },
            ]))
        }
        return UIMenu(children: children)
    }

    private func add(_ name: String) { change { networks.plan.add(name) } }

    private func remove(_ name: String) {
        guard let row = networks.plan.own.firstIndex(where: { $0.name == name }) else { return }
        change { networks.plan.remove(name) }
        // Its network may be added again by the button above, and the names of the lines below change with the last one.
        if name == wifi || networks.plan.own.isEmpty { rebuild() } else {
            rebuild(removingRowAt: IndexPath(row: row, section: sections.count - 2))
        }
    }
}
