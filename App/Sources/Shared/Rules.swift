import TunnelCore
import UIKit

/// 3.7 beta 3 (the owner): «Правила» — the owner's own domains and addresses,
/// through the VPN or straight past it, under «Подключение». Shared by both styles.
/// A change reloads the core without reconnecting.
final class RulesViewController: FormViewController {
    init() { super.init(title: L("Правила")) }

    override func build() -> [FormSection] {
        let rules = Prefs.routingRules
        func list(_ target: RoutingRule.Target) -> [FormRow] {
            let entries = rules.filter { $0.target == target }
            guard !entries.isEmpty else { return [.value(title: L("Пока пусто"), detail: { "" })] }
            return entries.map { rule in .button(title: rule.value, destructive: false) { [weak self] in self?.edit(rule) } }
        }
        return [
            FormSection(footer: L("Домен включает поддомены: ozon.ru — это и www.ozon.ru. Можно указать IP-адрес или подсеть (10.0.0.0/8). Несколько — через пробел или запятую."), [
                .button(title: L("Добавить через VPN"), destructive: false) { [weak self] in self?.ask(.proxy) },
                .button(title: L("Добавить напрямую"), destructive: false) { [weak self] in self?.ask(.direct) },
            ]),
            FormSection(L("Через VPN"), footer: L("Всегда через VPN, даже если сайт в списке обхода российских сайтов."), list(.proxy)),
            FormSection(L("Напрямую"), footer: L("Мимо VPN, с вашим настоящим IP. Реклама блокируется и здесь."), list(.direct)),
            FormSection(footer: L("Свои правила важнее встроенных. Из двух правил действует более точное: music.yandex.ru важнее yandex.ru. Изменения применяются сразу, без переподключения."), []),
        ]
    }

    private func ask(_ target: RoutingRule.Target) {
        let alert = UIAlertController(title: target == .proxy ? L("Через VPN") : L("Напрямую"),
                                      message: L("Домен, IP-адрес или подсеть."), preferredStyle: .alert)
        alert.addTextField { field in
            field.placeholder = "ozon.ru"
            field.keyboardType = .URL
            field.autocapitalizationType = .none
            field.autocorrectionType = .no
        }
        alert.addAction(UIAlertAction(title: L("Отмена"), style: .cancel))
        alert.addAction(UIAlertAction(title: L("Добавить"), style: .default) { [weak self, weak alert] _ in
            self?.add(alert?.textFields?.first?.text ?? "", target)
        })
        present(alert, animated: true)
    }

    private func add(_ text: String, _ target: RoutingRule.Target) {
        switch RuleInput.parse(text) {
        case let .failure(failure):
            let alert = UIAlertController(title: L("Не добавлено"), message: failure.title, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "OK", style: .cancel))
            present(alert, animated: true)
        case let .success(entries):
            // An entry already in the other list moves here.
            var rules = Prefs.routingRules.filter { !entries.contains($0.value) }
            rules += entries.map { RoutingRule($0, target) }
            save(rules)
            Haptics.result(true)
        }
    }

    private func edit(_ rule: RoutingRule) {
        let other: RoutingRule.Target = rule.target == .proxy ? .direct : .proxy
        let sheet = UIAlertController(title: rule.value, message: nil, preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: other == .proxy ? L("Перенести в «Через VPN»") : L("Перенести в «Напрямую»"), style: .default) { [weak self] _ in
            self?.save(Prefs.routingRules.map { $0.value == rule.value ? RoutingRule($0.value, other) : $0 })
        })
        sheet.addAction(UIAlertAction(title: L("Удалить"), style: .destructive) { [weak self] _ in
            self?.save(Prefs.routingRules.filter { $0.value != rule.value })
        })
        sheet.addAction(UIAlertAction(title: L("Отмена"), style: .cancel))
        present(sheet, animated: true)
    }

    private func save(_ rules: [RoutingRule]) {
        Prefs.routingRules = rules
        App.shared.networkSettingsChanged()
        rebuild()
    }
}
