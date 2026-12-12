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
        navigationItem.leftBarButtonItem = UIBarButtonItem(systemItem: .close, primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
        App.shared.latency.changed.observe(self, fireNow: false) { [weak self] keys in
            guard let self, keys.contains(LatencyService.key(self.subscriptionID, self.tag)) else { return }
            self.rebuild()
        }
        App.shared.store.library.observe(self, fireNow: false) { [weak self] _ in self?.rebuild() }
    }

    override func build() -> [FormSection] {
        guard let pair = current else { return [FormSection([.note(L("Сервер не найден."))])] }
        let (subscription, node) = pair
        let name = App.shared.store.label(of: node, in: subscription).text
        var facts: [FormRow] = [.value(title: L("Протокол"), detail: { node.facts.summary })]
        for (title, value) in ServerInspection.details(node) { facts.append(.value(title: title, detail: { value })) }
        facts.append(.value(title: L("Задержка"), detail: { [subscriptionID, tag] in
            if App.shared.latency.isTesting(subscriptionID, tag) { return L("проверяется…") }
            switch App.shared.latency.entry(subscriptionID, tag)?.result {
            case let .delay(value)?: return "\(value) ms"
            case let .failed(reason)?: return reason.title
            case nil: return "—"
            }
        }))
        facts.append(.value(title: L("Сертификат"), detail: { ServerInspection.certificateCheck(node) }))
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
                .button(title: L("Проверить пинг этого узла"), destructive: false) { App.shared.ping(node: node, in: subscription) },
            ]),
        ] + reliability() + failure + [
            FormSection(L("Ссылка"), footer: link == nil ? L("У этого сервера нет исходной ссылки: он добавлен из файла или из подписки в формате JSON. Копируется его JSON для импорта.") : nil, [
                // 3.5.20: a server without a link copies its JSON (it imports again).
                copyRow,
                .button(title: L("QR-код сервера"), destructive: false) { [weak self] in self?.showQR(link, name: name) },
            ].filter { row in
                #if LAB
                // PTLab 2.88 (the owner): the link is copied from the server's hold menu; not twice.
                if link != nil, case let .button(title, _, _) = row, title == L("Скопировать ссылку на сервер") { return false }
                #endif
                return true
            }),
            FormSection("JSON", footer: L("Пароли, UUID и ключи заменены на ***."), jsonRows),
        ]
    }

    /// PTLab 2.33 (the owner's note): «Надёжность за сутки» — answered share, median
    /// delay, an hour by hour bar. In PTLab only, until the owner chooses.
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
        let page = UIViewController()
        page.title = "JSON"
        page.view.backgroundColor = Theme.background
        let view = UITextView()
        view.isEditable = false
        view.backgroundColor = .clear
        view.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        view.text = text
        view.textContainerInset = UIEdgeInsets(top: 16, left: 16, bottom: 24, right: 16)
        page.view.addSubview(view)
        view.pin(to: page.view)
        navigationController?.pushViewController(page, animated: true)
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
