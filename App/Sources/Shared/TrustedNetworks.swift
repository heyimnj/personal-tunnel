import TunnelCore
import UIKit

/// 3.2.11: «Мои сети» — the Wi-Fi networks where the VPN does not start by itself
/// (automatic start on unknown Wi-Fi). Shared by both styles.
final class TrustedNetworksViewController: FormViewController {
    /// The network the device is on, when the app may read its name.
    private var current: String?
    private var currentChecked = false

    init() {
        super.init(title: L("Мои сети"))
        accented = Trial.pages
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        if accented { tableView.keyboardDismissMode = .interactive }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        CurrentWiFi.fetch { [weak self] ssid, _ in
            guard let self else { return }
            self.current = ssid
            self.currentChecked = true
            // Not while a name is being typed: the next change shows it.
            if FormAdder.first(in: self.tableView)?.isFirstResponder != true { self.rebuild() }
        }
    }

    /// PTLab 3.41, by the mock-up the owner approved (27.12): each network with its ✕, and a field to add one in the list
    /// itself. The network the iPhone is on stays above, when its name can be read.
    private func page() -> [FormSection] {
        let list = Prefs.trustedNetworks
        var sections: [FormSection] = []
        if let current, !list.contains(current) {
            sections.append(FormSection([.symbol("wifi", .button(title: Lf("Добавить текущую сеть «%@»", current), destructive: false) { [weak self] in
                self?.add(current)
                self?.rebuild()
            })]))
        } else if let current {
            sections.append(FormSection([.symbol("wifi", .value(title: Lf("Текущая сеть «%@»", current), detail: { L("в списке") }))]))
        }
        let place = sections.count
        var rows: [FormRow] = list.map { name in
            .crossed(title: name) { [weak self] in
                self?.save(Prefs.trustedNetworks.filter { $0 != name })
                // The network the iPhone is on may be added again, once its row has gone.
                if name == self?.current { DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { self?.rebuild() } }
            }
        }
        rows.append(.adder(placeholder: L("Добавить по названию"), keyboard: .default) { [weak self] typed in
            guard let self else { return false }
            let before = Prefs.trustedNetworks.count
            self.add(typed)
            let after = Prefs.trustedNetworks.count
            if typed == self.current { self.rebuild() } else { self.rebuild(insertingRowsAt: (before..<after).map { IndexPath(row: $0, section: place) }) }
            return true
        })
        var footer = L("В этих сетях VPN сам не включается. В любой другой сети Wi-Fi он включится сам, если включено автоподключение «В неизвестных Wi-Fi».")
        if currentChecked, current == nil { footer += "\n\n" + unreadable }
        sections.append(FormSection(L("Сети"), footer: footer, rows))
        return sections
    }

    private var unreadable: String {
        L("Название текущей сети недоступно: нет подключения к Wi-Fi или у приложения нет доступа к информации о Wi-Fi (это задаётся при подписи). Сеть можно добавить по названию, как оно написано в настройках Wi-Fi.")
    }

    override func build() -> [FormSection] {
        if accented { return page() }
        let list = Prefs.trustedNetworks
        var top: [FormRow] = []
        if let current, !list.contains(current) {
            top.append(.button(title: Lf("Добавить текущую сеть «%@»", current), destructive: false) { [weak self] in
                self?.add(current)
                self?.rebuild()
            })
        } else if let current {
            top.append(.value(title: Lf("Текущая сеть «%@»", current), detail: { L("в списке") }))
        }
        top.append(.button(title: L("Добавить сеть по названию"), destructive: false) { [weak self] in self?.askName() })
        let hint = currentChecked && current == nil ? unreadable : nil
        var sections = [FormSection(footer: hint, top)]
        sections.append(FormSection(L("Сети"), footer: L("В этих сетях VPN сам не включается. В любой другой сети Wi-Fi он включится сам, если включено «Автоподключение в неизвестных Wi-Fi». Нажмите на сеть, чтобы убрать её."),
                                    list.isEmpty ? [.value(title: L("Пока нет сетей"), detail: { "" })] : list.map { name in
                                        .button(title: name, destructive: false) { [weak self] in self?.confirmRemove(name) }
                                    }))
        return sections
    }

    private func add(_ name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        if Prefs.pausedNetwork == name { Prefs.pausedNetwork = nil }
        save(Prefs.trustedNetworks + [name])
    }

    /// The page follows by itself.
    private func save(_ networks: [String]) {
        Prefs.trustedNetworks = networks
        App.shared.tunnel.applySettings()
    }

    private func askName() {
        let alert = UIAlertController(title: L("Название сети"), message: L("Как в настройках Wi-Fi, с учётом регистра."), preferredStyle: .alert)
        alert.addTextField { field in
            field.placeholder = "Home Wi-Fi"
            field.autocapitalizationType = .none
            field.autocorrectionType = .no
        }
        alert.addAction(UIAlertAction(title: L("Отмена"), style: .cancel))
        alert.addAction(UIAlertAction(title: L("Добавить"), style: .default) { [weak self, weak alert] _ in
            self?.add(alert?.textFields?.first?.text ?? "")
            self?.rebuild()
        })
        present(alert, animated: true)
    }

    private func confirmRemove(_ name: String) {
        let alert = UIAlertController(title: nil, message: Lf("Убрать «%@» из моих сетей?", name), preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: L("Отмена"), style: .cancel))
        alert.addAction(UIAlertAction(title: L("Убрать"), style: .destructive) { [weak self] _ in
            self?.save(Prefs.trustedNetworks.filter { $0 != name })
            self?.rebuild()
        })
        present(alert, animated: true)
    }
}
