import TunnelCore
import UIKit

/// PTLab 2.25 (the owner: the card version of 2.22 «looked AI-made»; of four mockups,
/// «А» or «Г», and every warning back): «Диагностика» for the Modern style in two
/// looks to compare — `summary` (А: rows of a key and a value, as the service log
/// reads) and `steps` (Г: the check as a chain — tunnel, server, internet, memory —
/// a mark and a figure each). No cards, no accent plates. The information is the
/// Classic page's. In PTLab only, until the owner chooses.
final class ModernDiagnosticsViewController: UIViewController {
    enum Look: String, CaseIterable { case summary, steps }

    static let lookKey = "pt.lab.diagnosticsLook"

    static var look: Look {
        Look(rawValue: UserDefaults.standard.string(forKey: lookKey) ?? "") ?? .steps
    }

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

    private let style = ModernDiagnosticsViewController.look
    private let scroll = UIScrollView()
    private let content = UIStackView(.vertical, spacing: 0, alignment: .fill, [])
    private var proxy: Probe = .idle
    private var internet: Probe = .idle
    private var checking = false
    /// Redrawn whole on every change: a handful of rows.
    private let body = UIStackView(.vertical, spacing: 0, alignment: .fill, [])
    private let checkButton = UIButton(type: .system)

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.background
        navigationItem.largeTitleDisplayMode = .never
        scroll.alwaysBounceVertical = true
        view.addSubview(scroll)
        scroll.pin(to: view)
        scroll.addSubview(content)
        content.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            content.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 8),
            content.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -40),
            content.leadingAnchor.constraint(equalTo: scroll.frameLayoutGuide.leadingAnchor, constant: 20),
            content.trailingAnchor.constraint(equalTo: scroll.frameLayoutGuide.trailingAnchor, constant: -20),
        ])

        // The title and what the page is.
        let note = UILabel(L("Результаты измерений, а не состояние переключателя"), font: Theme.font(.footnote), color: .secondaryLabel, lines: 0)
        switch style {
        case .summary:
            let title = UILabel(font: Theme.font(15, .semibold), color: .secondaryLabel)
            title.attributedText = NSAttributedString(string: L("Диагностика").uppercased(), attributes: [.kern: 1.8])
            content.addArrangedSubview(title)
            content.setCustomSpacing(6, after: title)
        case .steps:
            let title = UILabel(L("Диагностика"), font: Theme.font(28, .bold))
            content.addArrangedSubview(title)
            content.setCustomSpacing(4, after: title)
        }
        content.addArrangedSubview(note)
        content.setCustomSpacing(18, after: note)
        content.addArrangedSubview(body)
        content.setCustomSpacing(26, after: body)

        // The check, what it asks, the copy.
        checkButton.addTarget(self, action: #selector(check), for: .touchUpInside)
        checkButton.contentHorizontalAlignment = style == .summary ? .leading : .center
        let copy = UIButton(type: .system)
        copy.setTitle(L("Скопировать отчёт"), for: .normal)
        copy.addTarget(self, action: #selector(copyReport), for: .touchUpInside)
        let probeNote = UILabel(L("Проверка обращается к www.gstatic.com/generate_204: через выбранный outbound и через системный маршрут; таймаут до 8 секунд."),
                                font: Theme.font(.caption1), color: .secondaryLabel, lines: 0)
        switch style {
        case .summary:
            copy.titleLabel?.font = Theme.font(.body)
            copy.tintColor = .secondaryLabel
            copy.contentHorizontalAlignment = .leading
        case .steps:
            checkButton.layer.cornerRadius = 25
            checkButton.layer.borderWidth = 1.5
            checkButton.layer.borderColor = Theme.accent.cgColor
            checkButton.heightAnchor.constraint(equalToConstant: 50).isActive = true
            // PTLab 2.27 (the owner): an outline as the check's, grey.
            copy.titleLabel?.font = Theme.font(.body, .semibold)
            copy.tintColor = .secondaryLabel
            copy.layer.cornerRadius = 25
            copy.layer.borderWidth = 1.5
            copy.layer.borderColor = UIColor.separator.resolvedColor(with: traitCollection).cgColor
            copy.heightAnchor.constraint(equalToConstant: 50).isActive = true
            probeNote.textAlignment = .center
        }
        for item in [checkButton, probeNote, copy] as [UIView] { content.addArrangedSubview(item) }
        content.setCustomSpacing(8, after: checkButton)
        content.setCustomSpacing(style == .summary ? 14 : 12, after: probeNote)
        content.setCustomSpacing(30, after: copy)

        // The warnings, as the Classic page has them. PTLab 2.27 (the owner: they drew
        // too much attention): the hints fold into one quiet line that opens them.
        let hints = UIStackView(.vertical, spacing: 10, alignment: .fill, [])
        for (tag, text) in [
            ("REALITY", L("SNI, ключ, short ID, время и ограничения версии Xray на сервере. Журнал показывает конкретную причину отказа.")),
            ("TLS", L("Сертификат, SNI и доступность маскировочного сайта.")),
            ("DNS", L("Резолвер и маршрут к нему.")),
            (L("Транспорт"), L("Соответствие TCP/WS/gRPC и пути серверу.")),
        ] {
            hints.addArrangedSubview(hint(tag, text))
        }
        hints.isHidden = true
        hints.alpha = 0
        let fold = UIButton(type: .system)
        var config = UIButton.Configuration.plain()
        config.attributedTitle = AttributedString(L("Если не подключается"), attributes: AttributeContainer([.font: Theme.font(.footnote, .medium)]))
        config.image = UIImage(systemName: "chevron.right", withConfiguration: UIImage.SymbolConfiguration(font: Theme.font(.caption2, .semibold)))
        config.imagePlacement = .trailing
        config.imagePadding = 6
        config.contentInsets = .zero
        config.baseForegroundColor = .secondaryLabel
        fold.configuration = config
        fold.contentHorizontalAlignment = .leading
        fold.addAction(UIAction { [weak self, weak fold] _ in
            let open = hints.isHidden
            UIView.animate(withDuration: 0.25) {
                hints.isHidden = !open
                hints.alpha = open ? 1 : 0
                fold?.imageView?.transform = open ? CGAffineTransform(rotationAngle: .pi / 2) : .identity
                self?.content.layoutIfNeeded()
            }
        }, for: .touchUpInside)
        content.addArrangedSubview(fold)
        content.setCustomSpacing(12, after: fold)
        content.addArrangedSubview(hints)
        content.setCustomSpacing(18, after: hints)
        let warning = UILabel(L("При раздельной маршрутизации успешный системный запрос не доказывает работу прокси. DNS-утечки этой проверкой не измеряются."),
                              font: Theme.font(.caption2), color: .tertiaryLabel, lines: 0)
        content.addArrangedSubview(warning)

        App.shared.tunnel.state.observe(self) { [weak self] _ in self?.show() }
    }

    /// A small heading: spaced capitals in the summary, a quiet line in the steps.
    private func header(_ text: String) -> UILabel {
        let label = UILabel(font: style == .summary ? Theme.font(11, .semibold) : Theme.font(.footnote, .medium), color: .secondaryLabel)
        if style == .summary {
            label.attributedText = NSAttributedString(string: text.uppercased(), attributes: [.kern: 1.2])
        } else {
            label.text = text
        }
        return label
    }

    private func hint(_ tag: String, _ text: String) -> UIView {
        let body = UILabel(text, font: Theme.font(.caption1), color: .secondaryLabel, lines: 0)
        switch style {
        case .summary:
            let key = UILabel(font: Theme.font(11, .semibold), color: .secondaryLabel)
            key.attributedText = NSAttributedString(string: tag.uppercased(), attributes: [.kern: 1.2])
            key.widthAnchor.constraint(equalToConstant: 96).isActive = true
            return UIStackView(.horizontal, spacing: 8, alignment: .firstBaseline, [key, body])
        case .steps:
            let key = UILabel(tag, font: Theme.font(.caption1, .semibold), color: .secondaryLabel)
            return UIStackView(.vertical, spacing: 2, alignment: .fill, [key, body])
        }
    }

    // MARK: State

    private struct Memory {
        let used: Double
        let peak: Double
        let limit: Double
        let near: Bool
        let date: Date
    }

    private var memory: Memory? {
        guard let sample = MemorySample.decode(AppGroup.defaults.data(forKey: SharedKey.tunnelMemory)) else { return nil }
        return Memory(used: sample.used, peak: sample.peak, limit: sample.available > 0 ? sample.used + sample.available : 50,
                      near: sample.isNearLimit, date: sample.date)
    }

    private var serverLine: String {
        guard let node = App.shared.library.activeNode else { return "—" }
        let name = App.shared.library.activeSubscription.map { App.shared.store.label(of: node, in: $0).text } ?? node.name
        return name + " · " + node.facts.summary
    }

    private func show() {
        for view in body.arrangedSubviews { view.removeFromSuperview() }
        switch style {
        case .summary: showSummary()
        case .steps: showSteps()
        }
        let title = checking ? L("Проверяется…") : L("Проверить соединение")
        checkButton.setTitle(title, for: .normal)
        checkButton.isEnabled = !checking
        checkButton.titleLabel?.font = style == .summary ? Theme.font(.body) : Theme.font(.body, .semibold)
        checkButton.tintColor = Theme.accent
    }

    // MARK: А · Summary

    private func showSummary() {
        let on = App.shared.tunnel.state.value.isOn
        func value(_ text: String, color: UIColor = .label, mono: Bool = false) -> UILabel {
            let label = UILabel(text, font: mono ? Theme.digits(Theme.font(.body).pointSize, .regular) : Theme.font(.body), color: color, lines: 0)
            label.textAlignment = .right
            return label
        }
        func row(_ key: String, _ value: UIView) {
            let line = UIStackView(.horizontal, spacing: 12, alignment: .firstBaseline, [header(key), UIView(), value])
            let box = UIView()
            box.addSubview(line)
            line.pin(to: box, insets: UIEdgeInsets(top: 12, left: 0, bottom: 12, right: 0))
            let rule = UIView()
            rule.backgroundColor = UIColor.separator.withAlphaComponent(0.5)
            rule.translatesAutoresizingMaskIntoConstraints = false
            box.addSubview(rule)
            NSLayoutConstraint.activate([
                rule.leadingAnchor.constraint(equalTo: box.leadingAnchor), rule.trailingAnchor.constraint(equalTo: box.trailingAnchor),
                rule.bottomAnchor.constraint(equalTo: box.bottomAnchor), rule.heightAnchor.constraint(equalToConstant: 1 / UIScreen.main.scale),
            ])
            body.addArrangedSubview(box)
        }
        func probe(_ probe: Probe) -> UILabel {
            switch probe {
            case .idle: return value(L("Не проверено"), color: .secondaryLabel)
            case .checking: return value(L("Проверяется…"), color: .secondaryLabel)
            case let .passed(figure, caption): return value(figure + " · " + caption, mono: true)
            case let .failed(reason): return value(Lf("Не отвечает: %@", reason), color: .systemRed)
            }
        }
        let tunnel = NSMutableAttributedString(string: "● ", attributes: [.foregroundColor: on ? UIColor.systemGreen : UIColor.tertiaryLabel])
        tunnel.append(NSAttributedString(string: on ? L("запущен") : L("остановлен"), attributes: [.foregroundColor: UIColor.label]))
        let tunnelValue = value("")
        tunnelValue.attributedText = tunnel
        row(L("Туннель"), tunnelValue)
        row(L("Сервер"), value(on ? serverLine : "—", color: on ? .label : .secondaryLabel))
        row(L("Прокси"), probe(proxy))
        row(L("Интернет"), probe(internet))
        if let memory {
            row(L("Память"), value(String(format: "%.1f / %.0f MiB", memory.used, memory.limit), color: memory.near ? .systemOrange : .label, mono: true))
            let cells = 20
            let filled = max(0, min(cells, Int((memory.used / memory.limit * Double(cells)).rounded())))
            let meter = UILabel(String(repeating: "▮", count: filled) + String(repeating: "▯", count: cells - filled),
                                font: Theme.digits(Theme.font(.caption1).pointSize, .regular), color: memory.near ? .systemOrange : .secondaryLabel)
            meter.textAlignment = .right
            let time = DateFormatter.localizedString(from: memory.date, dateStyle: .none, timeStyle: .short)
            let peak = UILabel(Lf("пик %@", String(format: "%.1f", memory.peak)) + " · " + time,
                               font: Theme.font(.caption1), color: .secondaryLabel)
            let line = UIStackView(.horizontal, spacing: 8, alignment: .center, [peak, UIView(), meter])
            let box = UIView()
            box.addSubview(line)
            line.pin(to: box, insets: UIEdgeInsets(top: 8, left: 0, bottom: 4, right: 0))
            body.addArrangedSubview(box)
        } else {
            row(L("Память"), value(L("ещё не измерялась"), color: .secondaryLabel))
        }
    }

    // MARK: Г · Steps

    private enum Mark { case ok, failed, idle, busy, warn }

    private func step(_ mark: Mark, _ title: String, _ detail: String, _ figure: String?) {
        let circle = UIView()
        circle.layer.cornerRadius = 13
        circle.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([circle.widthAnchor.constraint(equalToConstant: 26), circle.heightAnchor.constraint(equalToConstant: 26)])
        var symbol: String?
        switch mark {
        case .ok: circle.backgroundColor = .systemGreen; symbol = "checkmark"
        case .failed: circle.backgroundColor = .systemRed; symbol = "xmark"
        case .warn: circle.backgroundColor = .systemOrange; symbol = "exclamationmark"
        case .idle: circle.backgroundColor = UIColor.label.withAlphaComponent(0.12)
        case .busy: circle.backgroundColor = UIColor.label.withAlphaComponent(0.08)
        }
        if let symbol {
            let icon = UIImageView(image: UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 12, weight: .bold)))
            icon.tintColor = .white
            icon.translatesAutoresizingMaskIntoConstraints = false
            circle.addSubview(icon)
            NSLayoutConstraint.activate([icon.centerXAnchor.constraint(equalTo: circle.centerXAnchor), icon.centerYAnchor.constraint(equalTo: circle.centerYAnchor)])
        } else if case .busy = mark {
            let spinner = UIActivityIndicatorView(style: .medium)
            spinner.transform = CGAffineTransform(scaleX: 0.7, y: 0.7)
            spinner.startAnimating()
            spinner.translatesAutoresizingMaskIntoConstraints = false
            circle.addSubview(spinner)
            NSLayoutConstraint.activate([spinner.centerXAnchor.constraint(equalTo: circle.centerXAnchor), spinner.centerYAnchor.constraint(equalTo: circle.centerYAnchor)])
        }
        let column = UIStackView(.vertical, spacing: 0, alignment: .center, [circle, UIView()])
        // PTLab 2.27 (the owner: the marks stood crooked): the mark's column is its width.
        column.widthAnchor.constraint(equalToConstant: 26).isActive = true
        column.setContentHuggingPriority(.required, for: .horizontal)
        var failed = false
        if case .failed = mark { failed = true }
        let text = UIStackView(.vertical, spacing: 2, alignment: .fill, [
            UILabel(title, font: Theme.font(.body, .semibold), lines: 0),
            UILabel(detail, font: Theme.font(.footnote), color: failed ? .systemRed : .secondaryLabel, lines: 0),
        ])
        var items: [UIView] = [column, text]
        if let figure {
            let value = UILabel(figure, font: Theme.digits(Theme.font(.body).pointSize, .regular))
            value.setContentHuggingPriority(.required, for: .horizontal)
            value.setContentCompressionResistancePriority(.required, for: .horizontal)
            items.append(value)
        }
        let line = UIStackView(.horizontal, spacing: 14, alignment: .top, items)
        text.setContentHuggingPriority(.defaultLow, for: .horizontal)
        if !body.arrangedSubviews.isEmpty {
            // The rail from the step before.
            let rail = UIView()
            rail.backgroundColor = UIColor.label.withAlphaComponent(0.12)
            rail.translatesAutoresizingMaskIntoConstraints = false
            let holder = UIView()
            holder.addSubview(rail)
            NSLayoutConstraint.activate([
                holder.heightAnchor.constraint(equalToConstant: 16),
                rail.widthAnchor.constraint(equalToConstant: 2), rail.topAnchor.constraint(equalTo: holder.topAnchor, constant: 3),
                rail.bottomAnchor.constraint(equalTo: holder.bottomAnchor, constant: -3), rail.leadingAnchor.constraint(equalTo: holder.leadingAnchor, constant: 12),
            ])
            body.addArrangedSubview(holder)
        }
        body.addArrangedSubview(line)
    }

    private func probeStep(_ probe: Probe, _ title: String) {
        switch probe {
        case .idle: step(.idle, title, L("Не проверено"), nil)
        case .checking: step(.busy, title, L("Проверяется…"), nil)
        case let .passed(figure, caption): step(.ok, title, caption, figure)
        case let .failed(reason): step(.failed, title, Lf("Не отвечает: %@", reason), nil)
        }
    }

    private func showSteps() {
        let on = App.shared.tunnel.state.value.isOn
        step(on ? .ok : .idle, L("Туннель"), on ? L("запущен") + " · " + serverLine : L("Туннель остановлен"), nil)
        probeStep(proxy, L("Сервер отвечает"))
        probeStep(internet, L("Интернет"))
        if let memory {
            let time = DateFormatter.localizedString(from: memory.date, dateStyle: .none, timeStyle: .short)
            step(memory.near ? .warn : .idle, L("Память расширения"),
                 Lf("пик %@", String(format: "%.1f", memory.peak)) + " · " + Lf("Предел расширения ≈ %@ МиБ.", String(format: "%.0f", memory.limit)) + " · " + time,
                 String(format: "%.1f ", memory.used) + L("МиБ"))
        } else {
            step(.idle, L("Память расширения"), L("ещё не измерялась"), nil)
        }
    }

    // MARK: Actions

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
            "\(TunnelController.appName) \(AboutViewController.version)",
            App.shared.tunnel.state.value.isOn ? L("Туннель запущен") : L("Туннель остановлен"),
            Lf("Прокси: %@", Self.text(proxy)), Lf("Интернет: %@", Self.text(internet)),
            Lf("Протокол: %@", "\(library.activeNode?.facts.summary ?? "—")"), Lf("Режим пинга: %@", "\(Prefs.pingMode)"),
            L("Ядро туннеля") + ": " + CoreInfo.tunnelCore,
            MemorySample.decode(AppGroup.defaults.data(forKey: SharedKey.tunnelMemory)).map { $0.line } ?? "",
        ].joined(separator: "\n")
        UIPasteboard.general.string = Redactor.forSharing(report, hosts: library.serverHosts)
        Haptics.result(true)
        App.shared.notice.value = L("Отчёт скопирован")
    }
}
