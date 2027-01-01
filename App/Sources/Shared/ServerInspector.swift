import CoreImage.CIFilterBuiltins
import TunnelCore
import UIKit

/// «Ссылка, QR и JSON» (1.5.0's server page): protocol facts, the server's own
/// link and its QR code, the configuration without secrets. Both styles open it.
final class ServerInspectorViewController: FormViewController {
    private let subscriptionID: Int64
    private let tag: String

    init(node: ServerNode, subscription: Subscription) {
        subscriptionID = subscription.id
        tag = node.id
        super.init(title: L("Информация"))
    }

    private var current: (Subscription, ServerNode)? {
        guard let subscription = App.shared.library.subscription(subscriptionID), let node = subscription.node(tag) else { return nil }
        return (subscription, node)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        veilTop()
        raiseTop()
        navigationItem.leftBarButtonItem = UIBarButtonItem(systemItem: .close, primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
        App.shared.latency.changed.observe(self, fireNow: false) { [weak self] keys in
            guard let self, keys.contains(LatencyService.key(self.subscriptionID, self.tag)) else { return }
            self.rebuild()
        }
        App.shared.store.library.observe(self, fireNow: false) { [weak self] _ in self?.rebuild() }
        App.shared.chainsChanged.observe(self) { [weak self] in self?.rebuild() }
    }

    /// 5.0 beta 8: the server that goes before this one; nil: none.
    private var first: String? {
        Prefs.chains[.init(subscription: subscriptionID, server: tag)].map { ServerMenu.title($0) ?? L("Сервера больше нет") }
    }

    /// 5.0 beta 9: what its connections begin like in place of its own fingerprint; nil: of that.
    private var fingerprint: String? { Prefs.ownFingerprints[.init(subscription: subscriptionID, server: tag)] ?? Prefs.tlsFingerprint }

    override func build() -> [FormSection] {
        guard let pair = current else { return [FormSection([.note(L("Сервер не найден."))])] }
        let (subscription, node) = pair
        let name = App.shared.store.label(of: node, in: subscription).text
        let look = InfoLook.look
        // PTLab 3.20, А: a coloured sign for every row.
        func sign(_ symbol: String, _ row: FormRow) -> FormRow { look == .cards ? .symbol(symbol, row) : row }
        // PTLab 3.21 (the owner chose А for everything but the server's info, which is Б).
        if look != .off { return composed(subscription, node, name: name, tiles: look == .summary) }
        var facts: [FormRow] = [sign("network", .value(title: L("Протокол"), detail: { node.facts.summary }))]
        for (title, value) in ServerInspection.details(node, fingerprint: fingerprint) { facts.append(sign("tag", .value(title: title, detail: { value }))) }
        if let first { facts.append(sign("link", .value(title: L("Первый сервер"), detail: { first }))) }
        facts.append(sign("timer", .value(title: L("Задержка"), detail: { [subscriptionID, tag] in
            if App.shared.latency.isTesting(subscriptionID, tag) { return L("проверяется…") }
            switch App.shared.latency.entry(subscriptionID, tag)?.result {
            case let .delay(value)?: return "\(value) ms"
            case let .failed(reason)?: return reason.title
            case nil: return "—"
            }
        })))
        facts.append(sign("checkmark.seal", .value(title: L("Сертификат"), detail: { ServerInspection.certificateCheck(node) })))
        let link = node.link
        // 3.1.2: the core's own words for the last failed test, so a «certificate»
        // or a «timeout» says what exactly went wrong.
        var failure: [FormSection] = []
        if case .failed? = App.shared.latency.entry(subscriptionID, tag)?.result,
           let note = FailureNotes.shared.note(LatencyService.key(subscriptionID, tag)) {
            failure = [FormSection(L("Ошибка последней проверки"), [.note(note)])]
        }
        var jsonRows: [FormRow] = [
            .button(title: L("Показать JSON без секретов"), destructive: false) { [weak self] in self?.showJSON(ServerInspection.safeJSON(node)) },
        ]
        // 3.1.2: what the provider gave (its Xray JSON or link), secrets and
        // addresses hidden, to compare with what the app made of it.
        if let source = ServerInspection.safeSource(node) {
            jsonRows.append(.button(title: L("Как сервер пришёл от провайдера"), destructive: false) { [weak self] in self?.showJSON(source) })
        }
        jsonRows.append(.button(title: L("Скопировать JSON без секретов"), destructive: false) { [weak self] in
            self?.copy(ServerInspection.safeJSON(node), done: L("JSON скопирован."))
        })
        let copyRow: FormRow
        if link != nil {
            copyRow = .button(title: L("Скопировать ссылку на сервер"), destructive: false) { [weak self] in self?.copy(link, done: L("Ссылка скопирована.")) }
        } else {
            copyRow = .button(title: L("Скопировать JSON сервера"), destructive: false) { [weak self] in self?.copy(ServerExport.text([node])?.text, done: L("JSON сервера скопирован.")) }
        }
        return [
            FormSection(name, facts + [
                sign("bolt", .button(title: L("Проверить пинг этого узла"), destructive: false) { App.shared.ping(node: node, in: subscription) }),
            ]),
        ] + reliability() + failure + [
            FormSection(L("Ссылка"), footer: link == nil ? L("У этого сервера нет исходной ссылки: он добавлен из файла или из подписки в формате JSON. Копируется его JSON для импорта.") : nil, [
                // 3.5.20: a server without a link copies its JSON (it imports again).
                sign("doc.on.doc", copyRow),
                sign("qrcode", .button(title: L("QR-код сервера"), destructive: false) { [weak self] in self?.showQR(link, name: name) }),
            ].filter { row in
                // PTLab 2.88, 4.0 (the owner): the link is copied from the server's hold menu; not twice.
                if link != nil, case let .button(title, _, _) = row.bare, title == L("Скопировать ссылку на сервер") { return false }
                return true
            }),
            FormSection("JSON", footer: L("Пароли, UUID и ключи заменены на ***."), jsonRows.map { sign("curlybraces", $0) }),
        ]
    }

    /// PTLab 3.20 — Б: a hero card of the delay with the protocol's chips, the actions as
    /// pills; В: tiles of the numbers, the day's bars, the actions as buttons.
    private func composed(_ subscription: Subscription, _ node: ServerNode, name: String, tiles: Bool) -> [FormSection] {
        let key = LatencyService.key(subscriptionID, tag)
        #if LAB
        ReliabilityStore.seedIfEmpty(key)
        #endif
        let summary = ReliabilityStore.log.summary(key)
        let testing = App.shared.latency.isTesting(subscriptionID, tag)
        var delay: Int?
        var failed: String?
        switch App.shared.latency.entry(subscriptionID, tag)?.result {
        case let .delay(value)?: delay = value
        case let .failed(reason)?: failed = reason.title
        case nil: break
        }
        let link = node.link
        var actions = [InfoLook.Action(symbol: "bolt", title: L("Пинг")) { App.shared.ping(node: node, in: subscription) }]
        if link != nil { actions.append(InfoLook.Action(symbol: "qrcode", title: "QR") { [weak self] in self?.showQR(link, name: name) }) }
        actions.append(InfoLook.Action(symbol: "curlybraces", title: "JSON") { [weak self] in
            // Without a link this is the server itself, its keys in it: it imports again. The words tell the two apart.
            guard link == nil else { self?.copy(ServerInspection.safeJSON(node), done: L("JSON скопирован.")); return }
            self?.copy(ServerExport.text([node])?.text, done: L("JSON сервера скопирован."))
        })
        var sections: [FormSection] = []
        let delayText = testing ? "…" : (delay.map { "\($0)" } ?? (failed ?? "—"))
        if tiles {
            var list = [InfoLook.Tile(symbol: "timer", title: L("Задержка"), value: delay != nil && !testing ? delayText + " ms" : delayText,
                                      tint: delay.map { $0 < 250 ? UIColor.systemGreen : ($0 < 500 ? .systemOrange : .systemRed) } ?? .systemRed)]
            if let summary {
                list.append(InfoLook.Tile(symbol: "chart.bar", title: L("Медиана"), value: summary.median.map { "\($0) ms" } ?? "—", tint: .systemBlue))
                list.append(InfoLook.Tile(symbol: "checkmark.circle", title: L("Отвечал"), value: "\(summary.percent) %",
                                          share: CGFloat(summary.percent) / 100, tint: summary.percent >= 95 ? .systemGreen : .systemOrange))
            }
            list.append(InfoLook.Tile(symbol: "network", title: L("Протокол"), value: node.facts.badges.prefix(2).joined(separator: " · "), tint: .systemPurple))
            sections.append(FormSection([.plain(height: InfoLook.tilesHeight(list.count)) { InfoLook.tiles(list) }]))
            if let summary {
                sections.append(FormSection(L("Надёжность за сутки"), [.custom(height: 44) { ReliabilityBars(hours: summary.hours) }]))
            }
            sections.append(FormSection([.plain(height: InfoLook.actionsHeight(tall: true)) { InfoLook.actions(actions, tall: true) }]))
        } else {
            let caption = summary.map { Lf("Отвечал %@ %% · медиана %@", "\($0.percent)", $0.median.map { "\($0) ms" } ?? "—") } ?? node.facts.summary
            let isNumber = delay != nil && !testing
            sections.append(FormSection([.custom(height: InfoLook.heroHeight(share: false, chips: true, note: false)) {
                InfoLook.hero(big: delayText, unit: isNumber ? "ms" : nil, caption: caption, share: nil, chips: node.facts.badges, note: nil)
            }]))
            sections.append(FormSection([.plain(height: InfoLook.actionsHeight(tall: false)) { InfoLook.actions(actions, tall: false) }]))
            if let summary {
                sections.append(FormSection(L("Надёжность за сутки"), [.custom(height: 44) { ReliabilityBars(hours: summary.hours) }]))
            }
        }
        var facts: [FormRow] = ServerInspection.details(node, fingerprint: fingerprint).map { title, value in .value(title: title, detail: { value }) }
        if let first { facts.append(.value(title: L("Первый сервер"), detail: { first })) }
        facts.append(.value(title: L("Сертификат"), detail: { ServerInspection.certificateCheck(node) }))
        sections.append(FormSection(name, facts))
        if failed != nil, let note = FailureNotes.shared.note(key) {
            sections.append(FormSection(L("Ошибка последней проверки"), [.note(note)]))
        }
        var json: [FormRow] = [.button(title: L("Показать JSON без секретов"), destructive: false) { [weak self] in self?.showJSON(ServerInspection.safeJSON(node)) }]
        if let source = ServerInspection.safeSource(node) {
            json.append(.button(title: L("Как сервер пришёл от провайдера"), destructive: false) { [weak self] in self?.showJSON(source) })
        }
        sections.append(FormSection("JSON", footer: L("Пароли, UUID и ключи заменены на ***."), json))
        return sections
    }

    /// PTLab 2.33 (the owner's note): «Надёжность за сутки» — answered share, median
    /// delay, an hour by hour bar. The classic style's; the modern one has it in `composed`.
    private func reliability() -> [FormSection] {
        let key = LatencyService.key(subscriptionID, tag)
        #if LAB
        ReliabilityStore.seedIfEmpty(key)
        #endif
        guard let summary = ReliabilityStore.log.summary(key) else { return [] }
        return [FormSection(L("Надёжность за сутки"), footer: L("Каждая проверка пинга за последние 24 часа. Столбик — час: высота — доля ответов, красный — были отказы."), [
            .value(title: L("Отвечал"), detail: { Lf("%@ %% · %@ из %@", "\(summary.percent)", "\(summary.answered)", "\(summary.total)") }),
            .value(title: L("Медианная задержка"), detail: { summary.median.map { "\($0) ms" } ?? "—" }),
            .custom(height: 44) { ReliabilityBars(hours: summary.hours) },
        ])]
    }

    private func copy(_ text: String?, done: String) {
        guard let text, !text.isEmpty else {
            App.shared.notice.value = L("У этого сервера нет исходной ссылки: он добавлен из файла или из подписки в формате JSON.")
            return
        }
        Clipboard.copySecret(text)
        Haptics.result(true)
        App.shared.notice.value = done
    }

    private func showJSON(_ text: String) {
        let view = UITextView()
        view.isEditable = false
        view.backgroundColor = .clear
        view.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        view.text = text
        view.textContainerInset = UIEdgeInsets(top: 16, left: 16, bottom: 24, right: 16)
        navigationController?.pushViewController(VeiledPage(title: "JSON", view), animated: true)
    }

    private func showQR(_ link: String?, name: String) {
        guard let link, !link.isEmpty, let image = Self.qr(link) else {
            App.shared.notice.value = L("У этого сервера нет исходной ссылки: он добавлен из файла или из подписки в формате JSON.")
            return
        }
        let page = UIViewController()
        page.title = name
        page.view.backgroundColor = Theme.background
        let code = UIImageView(image: image)
        code.contentMode = .scaleAspectFit
        code.layer.magnificationFilter = .nearest
        // The quiet zone a scanner needs: white around the code.
        let picture = UIView()
        picture.backgroundColor = .white
        picture.layer.cornerRadius = 20
        picture.layer.cornerCurve = .continuous
        picture.addSubview(code)
        code.pin(to: picture, insets: UIEdgeInsets(top: 20, left: 20, bottom: 20, right: 20))
        let note = UILabel(L("Отсканируйте в другом клиенте. В коде — полная ссылка с ключом: не показывайте его посторонним."),
                           font: Theme.font(.footnote), color: .secondaryLabel, lines: 0)
        note.textAlignment = .center
        let stack = UIStackView(.vertical, spacing: 20, alignment: .center, [picture, note])
        page.view.addSubview(stack)
        stack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            stack.centerYAnchor.constraint(equalTo: page.view.safeAreaLayoutGuide.centerYAnchor),
            stack.leadingAnchor.constraint(equalTo: page.view.leadingAnchor, constant: 32),
            stack.trailingAnchor.constraint(equalTo: page.view.trailingAnchor, constant: -32),
            picture.widthAnchor.constraint(equalTo: stack.widthAnchor),
            picture.heightAnchor.constraint(equalTo: picture.widthAnchor),
        ])
        navigationController?.pushViewController(page, animated: true)
    }

    private static func qr(_ text: String) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: 12, y: 12)),
              let cgImage = CIContext().createCGImage(output, from: output.extent) else { return nil }
        return UIImage(cgImage: cgImage)
    }
}

/// 24 thin bars, the oldest hour on the left: height — the share of answers;
/// green when all answered, orange with some failures, red under half; a dot without pings.
final class ReliabilityBars: UIView {
    init(hours: [Double?]) {
        super.init(frame: .zero)
        let stack = UIStackView(.horizontal, spacing: 3, alignment: .bottom, [])
        stack.distribution = .fillEqually
        for share in hours {
            let holder = UIView()
            let bar = UIView()
            bar.layer.cornerRadius = 2
            bar.translatesAutoresizingMaskIntoConstraints = false
            holder.addSubview(bar)
            let fraction = CGFloat(share ?? 0.06)
            bar.backgroundColor = share == nil ? UIColor.label.withAlphaComponent(0.12)
                : (share! >= 0.999 ? .systemGreen : (share! >= 0.5 ? .systemOrange : .systemRed))
            NSLayoutConstraint.activate([
                bar.leadingAnchor.constraint(equalTo: holder.leadingAnchor), bar.trailingAnchor.constraint(equalTo: holder.trailingAnchor),
                bar.bottomAnchor.constraint(equalTo: holder.bottomAnchor),
                bar.heightAnchor.constraint(equalTo: holder.heightAnchor, multiplier: max(0.06, fraction)),
            ])
            holder.heightAnchor.constraint(equalToConstant: 44).isActive = true
            stack.addArrangedSubview(holder)
        }
        addSubview(stack)
        stack.pin(to: self)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }
}
