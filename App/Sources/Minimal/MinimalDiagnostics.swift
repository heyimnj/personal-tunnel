import TunnelCore
import UIKit

/// PTLab 2.22 (the owner: «Диагностика» suits the Classic style, not the Modern one;
/// its information is right, its look is not — and not like the settings either):
/// the same checks in the analytics' language — a status card, two tiles with a
/// large figure each (proxy, internet), the extension's memory as a bar, one large
/// button, and the hints as tagged rows. In PTLab only, until the owner chooses.
final class ModernDiagnosticsViewController: UIViewController {
    static var enabled: Bool {
        #if LAB
        Prefs.style == .minimal
        #else
        false
        #endif
    }

    private enum Probe {
        case idle
        case checking
        case passed(figure: String, caption: String)
        case failed(String)
    }

    private let scroll = UIScrollView()
    private let statusDot = UIView()
    private let statusTitle = UILabel(font: Theme.font(.title3, .semibold))
    private let statusDetail = UILabel(font: Theme.font(.footnote), color: .secondaryLabel, lines: 0)
    private let proxyTile = ProbeTile(symbol: "point.3.connected.trianglepath.dotted", title: L("Прокси"))
    private let internetTile = ProbeTile(symbol: "globe", title: L("Интернет"))
    private let memoryTime = UILabel(font: Theme.digits(Theme.font(.caption2).pointSize, .medium), color: .secondaryLabel)
    private let memoryBar = MemoryBarView()
    private let memoryUsed = UILabel(font: Theme.digits(Theme.font(.subheadline).pointSize, .semibold))
    private let memoryFree = UILabel(font: Theme.digits(Theme.font(.footnote).pointSize, .regular), color: .secondaryLabel)
    private let memoryNote = UILabel(font: Theme.font(.caption1), color: .secondaryLabel, lines: 0)
    private let checkButton = UIButton(type: .system)
    private let spinner = UIActivityIndicatorView(style: .medium)
    private var proxy: Probe = .idle
    private var internet: Probe = .idle
    private var checking = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.background
        navigationItem.largeTitleDisplayMode = .never
        scroll.alwaysBounceVertical = true
        view.addSubview(scroll)
        scroll.pin(to: view)

        let title = UILabel(L("Диагностика"), font: Theme.font(28, .bold))
        let subtitle = UILabel(L("Результаты измерений, а не состояние переключателя"), font: Theme.font(.footnote), color: .secondaryLabel, lines: 0)
        let header = UIStackView(.vertical, spacing: 4, alignment: .fill, [title, subtitle])

        // The tunnel: a dot and a line, the server under it.
        statusDot.layer.cornerRadius = 5
        statusDot.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([statusDot.widthAnchor.constraint(equalToConstant: 10), statusDot.heightAnchor.constraint(equalToConstant: 10)])
        let statusLine = UIStackView(.horizontal, spacing: 10, alignment: .center, [statusDot, statusTitle])
        let status = AnalyticsCard(insets: UIEdgeInsets(top: 16, left: 16, bottom: 16, right: 16))
        status.stack.alignment = .fill
        status.stack.spacing = 4
        for item in [statusLine, statusDetail] as [UIView] { status.stack.addArrangedSubview(item) }

        // The two checks side by side.
        let tiles = UIStackView(.horizontal, spacing: 12, alignment: .fill, [proxyTile, internetTile])
        tiles.distribution = .fillEqually

        // The extension's memory against its limit.
        let memoryHead = UIStackView(.horizontal, spacing: 8, alignment: .center, [
            UILabel(L("Память расширения"), font: Theme.font(.footnote, .medium), color: .secondaryLabel), UIView(), memoryTime,
        ])
        memoryBar.heightAnchor.constraint(equalToConstant: 10).isActive = true
        let memoryFigures = UIStackView(.horizontal, spacing: 8, alignment: .firstBaseline, [memoryUsed, UIView(), memoryFree])
        let memory = AnalyticsCard(insets: UIEdgeInsets(top: 14, left: 16, bottom: 14, right: 16))
        memory.stack.alignment = .fill
        memory.stack.spacing = 10
        for item in [memoryHead, memoryBar, memoryFigures, memoryNote] as [UIView] { memory.stack.addArrangedSubview(item) }
        memory.stack.setCustomSpacing(4, after: memoryFigures)

        // One large button, the copy under it.
        var filled = UIButton.Configuration.filled()
        filled.baseBackgroundColor = Theme.accent
        filled.baseForegroundColor = .white
        filled.cornerStyle = .capsule
        filled.attributedTitle = AttributedString(L("Проверить соединение"), attributes: AttributeContainer([.font: Theme.font(.body, .semibold)]))
        checkButton.configuration = filled
        checkButton.heightAnchor.constraint(equalToConstant: 52).isActive = true
        checkButton.addTarget(self, action: #selector(check), for: .touchUpInside)
        spinner.color = .white
        spinner.hidesWhenStopped = true
        spinner.translatesAutoresizingMaskIntoConstraints = false
        checkButton.addSubview(spinner)
        NSLayoutConstraint.activate([
            spinner.centerYAnchor.constraint(equalTo: checkButton.centerYAnchor),
            spinner.trailingAnchor.constraint(equalTo: checkButton.trailingAnchor, constant: -20),
        ])
        let copyButton = UIButton(type: .system)
        var tinted = UIButton.Configuration.tinted()
        tinted.baseBackgroundColor = Theme.accent
        tinted.baseForegroundColor = Theme.accent
        tinted.cornerStyle = .capsule
        tinted.image = UIImage(systemName: "doc.on.doc", withConfiguration: UIImage.SymbolConfiguration(font: Theme.font(.footnote, .semibold)))
        tinted.imagePadding = 8
        tinted.attributedTitle = AttributedString(L("Скопировать отчёт"), attributes: AttributeContainer([.font: Theme.font(.subheadline, .semibold)]))
        copyButton.configuration = tinted
        copyButton.heightAnchor.constraint(equalToConstant: 44).isActive = true
        copyButton.addTarget(self, action: #selector(copyReport), for: .touchUpInside)
        let probeNote = UILabel(L("Проверка обращается к www.gstatic.com/generate_204: через выбранный outbound и через системный маршрут; таймаут до 8 секунд."),
                                font: Theme.font(.caption1), color: .secondaryLabel, lines: 0)
        probeNote.textAlignment = .center
        let actions = UIStackView(.vertical, spacing: 10, alignment: .fill, [checkButton, probeNote, copyButton])
        actions.setCustomSpacing(16, after: probeNote)

        // The hints: a tag and a line each.
        let hints = AnalyticsCard(insets: UIEdgeInsets(top: 14, left: 16, bottom: 16, right: 16))
        hints.stack.alignment = .fill
        hints.stack.spacing = 12
        hints.stack.addArrangedSubview(UILabel(L("Если не подключается"), font: Theme.font(.footnote, .medium), color: .secondaryLabel))
        for (tag, text) in [
            ("REALITY", L("SNI, ключ, short ID, время и ограничения версии Xray на сервере. Журнал показывает конкретную причину отказа.")),
            ("TLS", L("Сертификат, SNI и доступность маскировочного сайта.")),
            ("DNS", L("Резолвер и маршрут к нему.")),
            (L("Транспорт"), L("Соответствие TCP/WS/gRPC и пути серверу.")),
        ] {
            hints.stack.addArrangedSubview(Self.hint(tag, text))
        }
        let footnote = UILabel(L("При раздельной маршрутизации успешный системный запрос не доказывает работу прокси. DNS-утечки этой проверкой не измеряются."),
                               font: Theme.font(.caption2), color: .secondaryLabel, lines: 0)

        let content = UIStackView(.vertical, spacing: 12, alignment: .fill, [header, status, tiles, memory, actions, hints, footnote])
        content.setCustomSpacing(18, after: header)
        content.setCustomSpacing(20, after: memory)
        content.setCustomSpacing(20, after: actions)
        scroll.addSubview(content)
        content.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            content.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 8),
            content.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -32),
            content.leadingAnchor.constraint(equalTo: scroll.frameLayoutGuide.leadingAnchor, constant: 16),
            content.trailingAnchor.constraint(equalTo: scroll.frameLayoutGuide.trailingAnchor, constant: -16),
        ])
        App.shared.tunnel.state.observe(self) { [weak self] _ in self?.show() }
    }

    private static func hint(_ tag: String, _ text: String) -> UIView {
        let label = UILabel(tag, font: Theme.font(.caption2, .semibold), color: Theme.accent)
        label.textAlignment = .center
        let pill = UIView()
        pill.backgroundColor = Theme.accent.withAlphaComponent(0.12)
        pill.layer.cornerRadius = 9
        pill.addSubview(label)
        label.pin(to: pill, insets: UIEdgeInsets(top: 3, left: 8, bottom: 3, right: 8))
        pill.setContentHuggingPriority(.required, for: .horizontal)
        pill.setContentCompressionResistancePriority(.required, for: .horizontal)
        let tagColumn = UIStackView(.vertical, spacing: 0, alignment: .leading, [pill, UIView()])
        tagColumn.widthAnchor.constraint(equalToConstant: 88).isActive = true
        let body = UILabel(text, font: Theme.font(.footnote), lines: 0)
        return UIStackView(.horizontal, spacing: 8, alignment: .top, [tagColumn, body])
    }

    private func show() {
        let on = App.shared.tunnel.state.value.isOn
        statusDot.backgroundColor = on ? .systemGreen : .tertiaryLabel
        statusTitle.text = on ? L("Туннель запущен") : L("Туннель остановлен")
        if on, let node = App.shared.library.activeNode {
            statusDetail.text = (App.shared.library.activeSubscription.map { App.shared.store.label(of: node, in: $0).text } ?? node.name)
                + " · " + node.facts.summary
        } else {
            statusDetail.text = L("VPN выключен")
        }
        proxyTile.show(proxy)
        internetTile.show(internet)
        if let sample = MemorySample.decode(AppGroup.defaults.data(forKey: SharedKey.tunnelMemory)) {
            let limit = sample.available > 0 ? sample.used + sample.available : 50
            memoryBar.show(used: sample.used / limit, peak: sample.peak / limit, warning: sample.isNearLimit)
            memoryUsed.text = String(format: "%.1f ", sample.used) + L("МиБ")
            memoryFree.text = Lf("пик %@", String(format: "%.1f", sample.peak)) + " · " + Lf("свободно %@", String(format: "%.1f", max(0, sample.available)))
            memoryTime.text = DateFormatter.localizedString(from: sample.date, dateStyle: .none, timeStyle: .medium)
            memoryNote.text = Lf("Предел расширения ≈ %@ МиБ.", String(format: "%.0f", limit))
        } else {
            memoryBar.show(used: 0, peak: 0, warning: false)
            memoryUsed.text = "—"
            memoryFree.text = ""
            memoryTime.text = ""
            memoryNote.text = L("Память расширения: ещё не измерялась")
        }
        checkButton.isEnabled = !checking
        if checking { spinner.startAnimating() } else { spinner.stopAnimating() }
    }

    @objc private func check() {
        guard !checking else { return }
        Haptics.tap()
        checking = true
        proxy = .checking
        internet = .checking
        show()
        Task { @MainActor in
            let probes = NetworkProbes()
            if App.shared.tunnel.state.value == .connected, let node = App.shared.library.activeNode {
                switch await LatencyRunner.deadline(seconds: 9, { await probes.url(tag: node.id, link: ConfigBuilder.probeURL, timeoutMs: 8000) }) {
                case let .delay(value): self.proxy = .passed(figure: "\(value) ms", caption: Lf("через «%@»", node.name))
                case let .failed(reason): self.proxy = .failed(reason.title)
                }
            } else {
                self.proxy = .failed(L("Туннель не запущен"))
            }
            self.show()
            var request = URLRequest(url: URL(string: ConfigBuilder.probeURL)!, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8)
            request.httpMethod = "HEAD"
            let start = Date()
            do {
                let (_, response) = try await URLSession.shared.data(for: request)
                let code = (response as? HTTPURLResponse)?.statusCode ?? 0
                self.internet = .passed(figure: "\(Int(Date().timeIntervalSince(start) * 1000)) ms", caption: Lf("HTTP %@ · системный маршрут", "\(code)"))
            } catch {
                self.internet = .failed(error.localizedDescription)
            }
            self.checking = false
            Haptics.result(true)
            self.show()
        }
    }

    private static func text(_ probe: Probe) -> String {
        switch probe {
        case .idle: return L("Не проверено")
        case .checking: return L("Проверяется…")
        case let .passed(figure, caption): return figure + " · " + caption
        case let .failed(reason): return Lf("Не отвечает: %@", reason)
        }
    }

    @objc private func copyReport() {
        let library = App.shared.library
        let report = [
            "\(TunnelController.appName) \(AboutViewController.version)", statusTitle.text ?? "",
            Lf("Прокси: %@", Self.text(proxy)), Lf("Интернет: %@", Self.text(internet)),
            Lf("Протокол: %@", "\(library.activeNode?.facts.summary ?? "—")"), Lf("Режим пинга: %@", "\(Prefs.pingMode)"),
            L("Ядро туннеля") + ": " + CoreInfo.tunnelCore,
            MemorySample.decode(AppGroup.defaults.data(forKey: SharedKey.tunnelMemory)).map { $0.line } ?? "",
        ].joined(separator: "\n")
        UIPasteboard.general.string = Redactor.forSharing(report, hosts: library.serverHosts)
        Haptics.result(true)
        App.shared.notice.value = L("Отчёт скопирован")
    }

    /// One check: its icon and name, a mark of how it went, a large figure and a line.
    private final class ProbeTile: UIView {
        private let card = AnalyticsCard(insets: UIEdgeInsets(top: 14, left: 14, bottom: 14, right: 14))
        private var stack: UIStackView { card.stack }
        private let mark = UIImageView()
        private let figure = UILabel(font: Theme.digits(26, .semibold))
        private let caption = UILabel(font: Theme.font(.caption1), color: .secondaryLabel, lines: 2)

        init(symbol: String, title: String) {
            super.init(frame: .zero)
            addSubview(card)
            card.pin(to: self)
            stack.alignment = .fill
            stack.spacing = 8
            let icon = UIImageView(image: UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(font: Theme.font(.footnote, .semibold))))
            icon.tintColor = .secondaryLabel
            icon.setContentHuggingPriority(.required, for: .horizontal)
            mark.setContentHuggingPriority(.required, for: .horizontal)
            let head = UIStackView(.horizontal, spacing: 6, alignment: .center, [
                icon, UILabel(title, font: Theme.font(.footnote, .medium), color: .secondaryLabel), UIView(), mark,
            ])
            figure.adjustsFontSizeToFitWidth = true
            figure.minimumScaleFactor = 0.5
            for item in [head, figure, caption] as [UIView] { stack.addArrangedSubview(item) }
            stack.setCustomSpacing(12, after: head)
            heightAnchor.constraint(greaterThanOrEqualToConstant: 120).isActive = true
        }

        @available(*, unavailable)
        required init?(coder _: NSCoder) { fatalError() }

        func show(_ probe: Probe) {
            let font = UIImage.SymbolConfiguration(font: Theme.font(.body, .semibold))
            switch probe {
            case .idle:
                figure.text = "—"
                figure.textColor = .tertiaryLabel
                caption.text = L("Не проверено")
                mark.image = UIImage(systemName: "circle.dashed", withConfiguration: font)
                mark.tintColor = .tertiaryLabel
            case .checking:
                figure.text = "…"
                figure.textColor = .secondaryLabel
                caption.text = L("Проверяется…")
                mark.image = UIImage(systemName: "circle.dotted", withConfiguration: font)
                mark.tintColor = .secondaryLabel
            case let .passed(value, line):
                figure.text = value
                figure.textColor = .label
                caption.text = line
                mark.image = UIImage(systemName: "checkmark.circle.fill", withConfiguration: font)
                mark.tintColor = .systemGreen
            case let .failed(reason):
                figure.text = L("Нет ответа")
                figure.textColor = .systemRed
                caption.text = reason
                mark.image = UIImage(systemName: "xmark.circle.fill", withConfiguration: font)
                mark.tintColor = .systemRed
            }
        }
    }
}

/// The extension's memory: the used part filled, the peak a thin mark.
private final class MemoryBarView: UIView {
    private let fill = UIView()
    private let peakMark = UIView()
    private var used: CGFloat = 0
    private var peak: CGFloat = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = UIColor.label.withAlphaComponent(0.08)
        layer.cornerRadius = 5
        clipsToBounds = true
        addSubview(fill)
        addSubview(peakMark)
        peakMark.backgroundColor = UIColor.label.withAlphaComponent(0.35)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    func show(used: Double, peak: Double, warning: Bool) {
        self.used = CGFloat(max(0, min(1, used)))
        self.peak = CGFloat(max(0, min(1, peak)))
        fill.backgroundColor = warning ? .systemOrange : Theme.accent.withAlphaComponent(0.75)
        peakMark.isHidden = peak <= 0
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        fill.frame = CGRect(x: 0, y: 0, width: bounds.width * used, height: bounds.height)
        fill.layer.cornerRadius = bounds.height / 2
        peakMark.frame = CGRect(x: max(0, bounds.width * peak - 1), y: 0, width: 2, height: bounds.height)
    }
}
