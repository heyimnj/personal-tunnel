import TunnelCore
import UIKit

/// 3.7 beta 6 (the owner: its own item beside «Подключение» and «Правила»):
/// «Фрагментация мимо VPN» — zapret's way. The chosen sites go past the VPN, and the
/// start of their TLS connection is split, so a filter that reads the site's name
/// from one packet (the slowing of YouTube) does not see it. Shared by both styles.
final class DirectFragmentViewController: FormViewController {
    /// Ready-made lists: a name and its domains.
    private static let presets: [(name: String, domains: [String])] = [
        ("YouTube", ["youtube.com", "googlevideo.com", "ytimg.com", "youtu.be", "ggpht.com", "youtube-nocookie.com", "youtubei.googleapis.com"]),
        ("Discord", ["discord.com", "discord.gg", "discordapp.com", "discordapp.net", "discord.media", "discordcdn.com"]),
    ]

    init() { super.init(title: L("Фрагментация мимо VPN")) }

    private func changed() {
        App.shared.networkSettingsChanged()
        rebuild()
    }

    override func build() -> [FormSection] {
        let domains = Prefs.directFragmentDomains
        var sites: [FormRow] = domains.map { domain in .button(title: domain, destructive: false) { [weak self] in self?.confirmRemove(domain) } }
        for preset in Self.presets where !preset.domains.allSatisfy(domains.contains) {
            sites.append(.button(title: Lf("Добавить %@", preset.name), destructive: false) { [weak self] in
                Prefs.directFragmentDomains = domains + preset.domains.filter { !domains.contains($0) }
                Haptics.result(true)
                self?.changed()
            })
        }
        sites.append(.button(title: L("Добавить сайты"), destructive: false) { [weak self] in self?.askDomains() })
        return [
            FormSection(footer: L("Выбранные сайты идут мимо VPN, а начало их TLS-соединения делится на части, чтобы провайдер не узнал сайт по имени и не замедлил его. Так работает zapret. Сайт видит ваш настоящий IP, скорость — вашего интернета, трафик VPN не тратится."), [
                .toggle(title: L("Фрагментация мимо VPN"), get: { Prefs.directFragmentOn }, set: { [weak self] in Prefs.directFragmentOn = $0; self?.changed() }),
                .picker(title: L("Способ"), options: [(DirectFragment.Mode.records.rawValue, L("Записи TLS")), (DirectFragment.Mode.packets.rawValue, L("Пакеты"))],
                        get: { Prefs.directFragmentMode.rawValue }, set: { [weak self] in Prefs.directFragmentMode = DirectFragment.Mode(rawValue: $0) ?? .records; self?.changed() }),
                .note(L("«Записи TLS» почти ничего не стоит. «Пакеты» сильнее, но соединение устанавливается медленнее. Не помогает один способ — попробуйте другой.")),
            ]),
            FormSection(L("Сайты"), footer: L("Домен включает поддомены. Нажмите на сайт, чтобы убрать его. Работает не у всех провайдеров: если сайт так не открывается или тормозит, выключите фрагментацию — он снова пойдёт через VPN. QUIC к этим сайтам отключается: так фрагментация срабатывает. Свои «Правила» важнее этого списка."), sites),
        ]
    }

    private func askDomains() {
        let alert = UIAlertController(title: L("Добавить сайты"), message: L("Домены через пробел или запятую."), preferredStyle: .alert)
        alert.addTextField { field in
            field.placeholder = "youtube.com"
            field.keyboardType = .URL
            field.autocapitalizationType = .none
            field.autocorrectionType = .no
        }
        alert.addAction(UIAlertAction(title: L("Отмена"), style: .cancel))
        alert.addAction(UIAlertAction(title: L("Добавить"), style: .default) { [weak self, weak alert] _ in
            self?.add(alert?.textFields?.first?.text ?? "")
        })
        present(alert, animated: true)
    }

    private func add(_ text: String) {
        switch RuleInput.parse(text) {
        case let .failure(failure):
            let alert = UIAlertController(title: L("Не добавлено"), message: failure.title, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "OK", style: .cancel))
            present(alert, animated: true)
        case let .success(entries):
            // Only names: the split works on the site's name, an address has none.
            let names = entries.filter { !RuleInput.isAddress($0) }
            let domains = Prefs.directFragmentDomains
            Prefs.directFragmentDomains = domains + names.filter { !domains.contains($0) }
            Haptics.result(true)
            changed()
        }
    }

    private func confirmRemove(_ domain: String) {
        let alert = UIAlertController(title: nil, message: Lf("Убрать «%@»?", domain), preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: L("Отмена"), style: .cancel))
        alert.addAction(UIAlertAction(title: L("Убрать"), style: .destructive) { [weak self] _ in
            Prefs.directFragmentDomains = Prefs.directFragmentDomains.filter { $0 != domain }
            self?.changed()
        })
        present(alert, animated: true)
    }
}
