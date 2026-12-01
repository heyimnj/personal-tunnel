import TunnelCore
import UIKit

/// 3.8.4 (the owner): «DNS» (both styles, between «Блокировка рекламы» and «Правила»):
/// which server looks up the sites' names through the VPN. Cloudflare by default, as
/// it always was; a few public ones; or the owner's own by address.
final class DNSViewController: FormViewController {
    init() { super.init(title: "DNS") }

    private static var choices: [(id: String, title: String, note: String)] { [
        ("cloudflare", "Cloudflare", L("1.1.1.1 — быстрый, без фильтров. Так было всегда.")),
        ("google", "Google", L("8.8.8.8 — без фильтров.")),
        ("quad9", "Quad9", L("9.9.9.9 — не открывает известные вредоносные и фишинговые сайты.")),
        ("adguard", "AdGuard", L("94.140.14.14 — сам блокирует рекламу и трекеры (вместе с блокировкой рекламы приложения или вместо неё).")),
    ] }

    /// PTLab 2.70: the resolver by name, for the settings' tile.
    static var currentTitle: String {
        let id = Prefs.tunnelDNS
        if id == TunnelDNS.customID { return TunnelDNS.validated(Prefs.tunnelDNSCustom) ?? L("Свой…") }
        return choices.first { $0.id == id }?.title ?? "Cloudflare"
    }

    override func build() -> [FormSection] {
        let current = Prefs.tunnelDNS
        let custom = TunnelDNS.validated(Prefs.tunnelDNSCustom)
        var rows: [FormRow] = Self.choices.map { choice in
            .check(title: choice.title, selected: { Prefs.tunnelDNS == choice.id }, action: { [weak self] in self?.choose(choice.id) })
        }
        rows.append(.check(title: custom.map { Lf("Свой: %@", $0) } ?? L("Свой…"), selected: { Prefs.tunnelDNS == TunnelDNS.customID && custom != nil },
                           action: { [weak self] in self?.askCustom() }))
        let note = current == TunnelDNS.customID
            ? L("Ваш сервер: сначала обычный DNS по TCP, затем DNS over HTTPS по адресу, если сервер его поддерживает.")
            : Self.choices.first { $0.id == current }?.note
        // 3.9 (the owner): «DNS вне туннеля» is here too, under the tunnel's own.
        let outside: [FormRow] = DirectResolvers.presets.map { preset in
            .check(title: Prefs.resolverTitle(preset.id), selected: { Prefs.directResolvers == preset.id }, action: { [weak self] in
                guard Prefs.directResolvers != preset.id else { return }
                Prefs.directResolvers = preset.id
                Haptics.tap()
                App.shared.networkSettingsChanged()
                self?.rebuild()
            })
        }
        return [
            FormSection(L("DNS через VPN"), footer: note, rows),
            FormSection(footer: L("Через этот сервер узнаются адреса сайтов, когда VPN включён: запрос идёт через сервер VPN, ваш провайдер его не видит. Российские сайты при обходе по-прежнему узнаются через Яндекс. Изменение применяется сразу."), []),
            FormSection(L("DNS вне туннеля"), footer: L("Адреса серверов находятся вне туннеля, по DNS over HTTPS через выбранные резолверы, а если сеть его не пропускает — обычным DNS через них же. Российские сайты при обходе — через Яндекс."), outside),
        ]
    }

    private func choose(_ id: String) {
        guard Prefs.tunnelDNS != id else { return }
        Prefs.tunnelDNS = id
        Haptics.tap()
        App.shared.networkSettingsChanged()
        rebuild()
    }

    private func askCustom() {
        let alert = UIAlertController(title: L("Свой DNS"), message: L("IPv4- или IPv6-адрес сервера DNS."), preferredStyle: .alert)
        alert.addTextField { field in
            field.placeholder = "1.1.1.1"
            field.text = Prefs.tunnelDNSCustom
            field.keyboardType = .numbersAndPunctuation
            field.autocapitalizationType = .none
            field.autocorrectionType = .no
        }
        alert.addAction(UIAlertAction(title: L("Отмена"), style: .cancel))
        alert.addAction(UIAlertAction(title: L("Сохранить"), style: .default) { [weak self, weak alert] _ in
            guard let address = TunnelDNS.validated(alert?.textFields?.first?.text ?? "") else {
                App.shared.notice.value = L("Это не адрес: нужен IPv4 (например, 1.1.1.1) или IPv6.")
                return
            }
            Prefs.tunnelDNSCustom = address
            Prefs.tunnelDNS = ""
            self?.choose(TunnelDNS.customID)
        })
        present(alert, animated: true)
    }
}
