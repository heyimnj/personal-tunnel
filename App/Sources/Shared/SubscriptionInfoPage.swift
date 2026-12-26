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
        veilTop()
        raiseTop()
        navigationItem.rightBarButtonItem = UIBarButtonItem(systemItem: .done, primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
    }

    override func build() -> [FormSection] {
        guard let subscription = App.shared.library.subscription(id) else { return [] }
        switch InfoLook.look {
        case .off: break
        case .cards: return cards(subscription)
        case .single, .summary: return composed(subscription, tiles: InfoLook.look == .summary)
        }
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

    // MARK: - PTLab 3.20 trial looks

    private func links(_ info: SubscriptionInfo) -> [(symbol: String, title: String, url: URL?)] {
        let found: [(symbol: String, title: String, url: URL?)] = [("questionmark.bubble", L("Поддержка"), info.supportURL), ("safari", L("Сайт провайдера"), info.webPageURL)].compactMap { symbol, title, address in
            guard let address, let url = URL(string: address), url.scheme != nil else { return nil }
            return (symbol, title, url)
        }
        #if LAB
        // PTLab 3.21 (the owner: to see how they look): both buttons always, doing nothing without an address.
        if found.count < 2 { return [("questionmark.bubble", L("Поддержка"), info.supportURL.flatMap(URL.init)), ("safari", L("Сайт провайдера"), info.webPageURL.flatMap(URL.init))] }
        #endif
        return found
    }

    private static func open(_ url: URL?) {
        guard let url else { return }
        UIApplication.shared.open(url)
    }

    private func daysLeft(_ info: SubscriptionInfo) -> Int? {
        guard let expires = info.expiresAt else { return nil }
        let calendar = Calendar.current
        return max(0, calendar.dateComponents([.day], from: calendar.startOfDay(for: Date()), to: calendar.startOfDay(for: expires)).day ?? 0)
    }

    private func devices(_ info: SubscriptionInfo) -> String? {
        guard let limit = info.deviceLimit, limit > 0 else { return nil }
        return info.devicesUsed.map { Lf("%@ из %@", "\($0)", "\(limit)") } ?? "\(limit)"
    }

    private func description(_ subscription: Subscription) -> [FormSection] {
        let note = (subscription.info.announcement ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return note.isEmpty ? [] : [FormSection(L("Описание"), [.note(note)])]
    }

    /// А: signed cards — a coloured sign for every value, the links with theirs.
    private func cards(_ subscription: Subscription) -> [FormSection] {
        let info = subscription.info
        var facts: [FormRow] = [.symbol("server.rack", .value(title: L("Серверов"), detail: { "\(subscription.nodes.count)" }))]
        if let traffic = MinimalServersViewController.trafficText(info) { facts.append(.symbol("arrow.up.arrow.down", .value(title: L("Трафик"), detail: { traffic }))) }
        if let expiry = MinimalServersViewController.expiryText(info) { facts.append(.symbol("calendar", .value(title: L("Срок"), detail: { expiry }))) }
        if let devices = devices(info) { facts.append(.symbol("iphone", .value(title: L("Устройства"), detail: { devices }))) }
        if let hours = info.updateIntervalHours, hours > 0 {
            facts.append(.symbol("arrow.clockwise", .value(title: L("Обновлять каждые"), detail: { Format.plural(hours, L("час"), L("часа"), L("часов")) })))
        }
        var sections = [FormSection(L("От провайдера"), facts)]
        let links = links(info).map { link -> FormRow in .link(symbol: link.symbol, title: link.title) { Self.open(link.url) } }
        if !links.isEmpty { sections.append(FormSection(links)) }
        return sections + description(subscription)
    }

    /// Б: a hero card of the traffic and the days left, the links as pills;
    /// В: tiles of the numbers, the links as buttons.
    private func composed(_ subscription: Subscription, tiles: Bool) -> [FormSection] {
        let info = subscription.info
        let share = MinimalServersViewController.trafficShare(info)
        let days = daysLeft(info)
        var sections: [FormSection] = []
        let actions = links(info).map { link in InfoLook.Action(symbol: link.symbol, title: link.title) { Self.open(link.url) } }
        if tiles {
            var list: [InfoLook.Tile] = [InfoLook.Tile(symbol: "server.rack", title: L("Серверов"), value: "\(subscription.nodes.count)")]
            if let days { list.append(InfoLook.Tile(symbol: "calendar", title: L("Осталось"), value: Format.plural(days, L("день"), L("дня"), L("дней")), tint: days < 4 ? .systemRed : .systemGreen)) }
            if let used = info.usedBytes {
                list.append(InfoLook.Tile(symbol: "arrow.up.arrow.down", title: L("Трафик"),
                                          value: info.isLimited ? Lf("%@ из %@", Format.traffic(used), Format.traffic(info.totalBytes ?? 0)) : Format.traffic(used),
                                          share: share, tint: (share ?? 0) > 0.85 ? .systemRed : .systemBlue))
            }
            if let devices = devices(info) { list.append(InfoLook.Tile(symbol: "iphone", title: L("Устройства"), value: devices, tint: .systemOrange)) }
            if let hours = info.updateIntervalHours, hours > 0 {
                list.append(InfoLook.Tile(symbol: "arrow.clockwise", title: L("Обновлять каждые"), value: Format.plural(hours, L("час"), L("часа"), L("часов")), tint: .systemTeal))
            }
            sections.append(FormSection([.plain(height: InfoLook.tilesHeight(list.count)) { InfoLook.tiles(list) }]))
            sections += description(subscription)
            if !actions.isEmpty { sections.append(FormSection([.plain(height: InfoLook.actionsHeight(tall: true)) { InfoLook.actions(actions, tall: true) }])) }
            return sections
        }
        let big: String
        let unit: String?
        let caption: String
        if let used = info.usedBytes {
            let parts = Format.traffic(used).split(separator: " ", maxSplits: 1).map(String.init)
            big = parts.first ?? ""
            unit = parts.count > 1 ? parts[1] : nil
            caption = info.isLimited ? Lf("из %@", Format.traffic(info.totalBytes ?? 0)) : L("без ограничения трафика")
        } else {
            big = "\(subscription.nodes.count)"
            unit = nil
            caption = L("Серверов")
        }
        var chips: [String] = [Lf("Серверов: %@", "\(subscription.nodes.count)")]
        if let devices = devices(info) { chips.append(Lf("Устройства: %@", devices)) }
        let note = MinimalServersViewController.expiryText(info)
        sections.append(FormSection([.custom(height: InfoLook.heroHeight(share: share != nil, chips: true, note: note != nil)) {
            InfoLook.hero(big: big, unit: unit, caption: caption, share: share, chips: chips, note: note)
        }]))
        if !actions.isEmpty { sections.append(FormSection([.plain(height: InfoLook.actionsHeight(tall: false)) { InfoLook.actions(actions, tall: false) }])) }
        if let hours = info.updateIntervalHours, hours > 0 {
            sections.append(FormSection([.value(title: L("Обновлять каждые"), detail: { Format.plural(hours, L("час"), L("часа"), L("часов")) })]))
        }
        return sections + description(subscription)
    }
}
