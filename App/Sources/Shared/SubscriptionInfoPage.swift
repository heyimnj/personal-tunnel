import TunnelCore
import UIKit

/// 3.10.3 (the owner): a subscription's «Информация» — the provider's description in
/// full (the card shows five lines of it), and what else the provider reports: traffic,
/// the date it runs to, devices, how often to update, the support and web pages.
final class SubscriptionInfoViewController: FormViewController {
    private let id: Int64

    init(_ id: Int64) {
        self.id = id
        super.init(title: App.shared.library.subscription(id)?.name ?? L("Информация"))
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.rightBarButtonItem = UIBarButtonItem(systemItem: .done, primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
    }

    override func build() -> [FormSection] {
        guard let subscription = App.shared.library.subscription(id) else { return [] }
        let info = subscription.info
        var sections: [FormSection] = []
        let note = (info.announcement ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        var facts: [FormRow] = [.value(title: L("Серверов"), detail: { "\(subscription.nodes.count)" })]
        if let traffic = MinimalServersViewController.trafficText(info) { facts.append(.value(title: L("Трафик"), detail: { traffic })) }
        if let expiry = MinimalServersViewController.expiryText(info) { facts.append(.value(title: L("Срок"), detail: { expiry })) }
        if let limit = info.deviceLimit, limit > 0 {
            facts.append(.value(title: L("Устройства"), detail: { info.devicesUsed.map { Lf("%@ из %@", "\($0)", "\(limit)") } ?? "\(limit)" }))
        }
        if let hours = info.updateIntervalHours, hours > 0 {
            facts.append(.value(title: L("Обновлять каждые"), detail: { Format.plural(hours, L("час"), L("часа"), L("часов")) }))
        }
        sections.append(FormSection(L("От провайдера"), facts))
        var links: [FormRow] = []
        for (title, address) in [(L("Поддержка"), info.supportURL), (L("Сайт провайдера"), info.webPageURL)] {
            guard let address, let url = URL(string: address), url.scheme != nil else { continue }
            links.append(.button(title: title, destructive: false) { UIApplication.shared.open(url) })
        }
        if !links.isEmpty { sections.append(FormSection(links)) }
        // 4.0.1 (the owner: the held subscription already shows the description in full):
        // at the very bottom, for reading it with the rest in one place.
        if !note.isEmpty { sections.append(FormSection(L("Описание"), [.note(note)])) }
        return sections
    }
}
