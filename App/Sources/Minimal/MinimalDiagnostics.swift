import TunnelCore
import UIKit

/// PTLab 2.25 (the owner: the card version of 2.22 «looked AI-made»; of four mockups
/// «Г», and every warning back; 2.28: «А» dropped): «Диагностика» for the Modern
/// style — the check as a chain (tunnel, server, DNS, internet), a mark and a
/// figure each. No cards, no accent plates. The information is the Classic page's.
/// In PTLab only, until the owner chooses.
final class ModernDiagnosticsViewController: UIViewController {
    /// 3.6.25: the Modern style's page in the app too.
    static var enabled: Bool { Prefs.style == .minimal }

    private enum Probe {
        case idle
        case checking
        case passed(figure: String, caption: String)
        case failed(String)
        /// The speed test's figure while it runs.
        case running(String)
        /// 3.8 beta 6: answered, but something to look at (a possible leak).
        case warning(figure: String, caption: String)
        /// 5.0 beta 5: there is nothing to check — why, in a word.
        case off(String)
    }

    private let scroll = UIScrollView()
    private let content = UIStackView(.vertical, spacing: 0, alignment: .fill, [])
    private var proxy: Probe = .idle
    private var internet: Probe = .idle
    /// PTLab 2.29 (the owner: memory is no check — always measured, never a mark, and
    /// in the log already): DNS instead — how long a name takes to resolve.
    private var dns: Probe = .idle
    /// 5.0 beta 2 (Claude's voice mode did not answer through the VPN): calls and voice go over
    /// UDP, and nothing else here does — a server that passes TCP alone passed every check.
    private var udp: Probe = .idle
    /// 5.0 beta 4: the country sites take the VPN server to be in.
    private var place: Probe = .idle
    /// For the copied report alone: what the server of the last call said to a TCP connection, and whether UDP leaves the
    /// VPN server by the address the sites see.
    private var callServer: String?
    private var callsExit: String?
    private var checking = false
    /// Redrawn whole on every change: a handful of rows.
    private let body = UIStackView(.vertical, spacing: 0, alignment: .fill, [])
    private let checkButton = UIButton(type: .system)
    private let allButton = UIButton(type: .system)
    private let serverLabel = UILabel("", font: Theme.font(.footnote), color: .secondaryLabel, lines: 2)
    /// 3.7 beta 1 (the owner: the first of the 3.7 notes): the speed test, its own
    /// button — it spends traffic, so it is never part of the check.
    private var download: Probe = .idle
    private var upload: Probe = .idle
    private var measuring = false
    private var speedTest: SpeedTest?
    private let speedBody = UIStackView(.vertical, spacing: 0, alignment: .fill, [])
    private let speedButton = UIButton(type: .system)
    /// 3.8 beta 6 (the owner): «Утечки» — DNS and IPv6, on their own button.
    private var dnsLeak: Probe = .idle
    private var ipv6Leak: Probe = .idle
    /// 5.0 beta 5 (the owner): whether iOS lets the app out past the tunnel.
    private var killSwitch: Probe = .idle
    private var leakChecking = false
    private let leakBody = UIStackView(.vertical, spacing: 0, alignment: .fill, [])
    private let leakButton = UIButton(type: .system)
    private weak var copyButton: UIButton?

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        // Layer colours are fixed values: the frames follow the theme here.
        copyButton?.layer.borderColor = UIColor.label.resolvedColor(with: traitCollection).cgColor
        checkButton.layer.borderColor = Theme.accentInk.resolvedColor(with: traitCollection).cgColor
        speedButton.layer.borderColor = Theme.accentInk.resolvedColor(with: traitCollection).cgColor
        leakButton.layer.borderColor = Theme.accentInk.resolvedColor(with: traitCollection).cgColor
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        // Off the page, the test stops: it spends traffic.
        if isMovingFromParent || navigationController?.isBeingDismissed == true || isBeingDismissed { speedTest?.cancel() }
    }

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

        // 3.9 (the owner: the page took too much room; of the mock-ups — «А»): one
        // summary of every check — its mark, its name, its result — a button for all of
        // them in turn and three small ones for a part; no notes. The report is in «…».
        let title = UILabel(L("Диагностика"), font: Theme.font(28, .bold))
        content.addArrangedSubview(title)
        content.setCustomSpacing(2, after: title)
        content.addArrangedSubview(serverLabel)
        content.setCustomSpacing(14, after: serverLabel)
        let card = UIView()
        card.backgroundColor = .secondarySystemGroupedBackground
        card.layer.cornerRadius = 18
        card.layer.cornerCurve = .continuous
        card.addSubview(body)
        body.pin(to: card, insets: UIEdgeInsets(top: 4, left: 14, bottom: 4, right: 14))
        content.addArrangedSubview(card)
        content.setCustomSpacing(14, after: card)

        allButton.addTarget(self, action: #selector(checkAll), for: .touchUpInside)
        allButton.layer.cornerRadius = 25
        allButton.layer.cornerCurve = .continuous
        allButton.heightAnchor.constraint(equalToConstant: 50).isActive = true
        content.addArrangedSubview(allButton)
        content.setCustomSpacing(10, after: allButton)
        checkButton.addTarget(self, action: #selector(check), for: .touchUpInside)
        speedButton.addTarget(self, action: #selector(measureSpeed), for: .touchUpInside)
        leakButton.addTarget(self, action: #selector(checkLeaks), for: .touchUpInside)
        for button in [checkButton, speedButton, leakButton] {
            button.backgroundColor = .secondarySystemGroupedBackground
            button.layer.cornerRadius = 18
            button.layer.cornerCurve = .continuous
            button.heightAnchor.constraint(equalToConstant: 36).isActive = true
        }
        // 3.10.5 (the owner): in the order of the list — the leaks, then the speed.
        let parts = UIStackView(.horizontal, spacing: 8, alignment: .fill, [checkButton, leakButton, speedButton])
        parts.distribution = .fillEqually
        content.addArrangedSubview(parts)
        // PTLab 2.88 (the owner): the warnings back at the bottom, small and grey, as in
        // PTLab 2.28 — the hints always open, the note on split routing under them.
        content.setCustomSpacing(30, after: parts)
        let hints = UIStackView(.vertical, spacing: 10, alignment: .fill, [])
        for (tag, text) in [
            ("REALITY", L("SNI, ключ, short ID, время и ограничения версии Xray на сервере. Журнал показывает конкретную причину отказа.")),
            ("TLS", L("Сертификат, SNI и доступность маскировочного сайта.")),
            ("DNS", L("Резолвер и маршрут к нему.")),
            (L("Транспорт"), L("Соответствие TCP/WS/gRPC и пути серверу.")),
        ] {
            hints.addArrangedSubview(hint(tag, text))
        }
        let hintsTitle = header(L("Если не подключается"))
        content.addArrangedSubview(hintsTitle)
        content.setCustomSpacing(10, after: hintsTitle)
        content.addArrangedSubview(hints)
        content.setCustomSpacing(18, after: hints)
        // Without 2.28's «DNS leaks are not measured»: the page checks them now.
        let warning = UILabel(L("При раздельной маршрутизации успешный системный запрос не доказывает работу прокси."),
                              font: Theme.font(.caption2), color: .tertiaryLabel, lines: 0)
        content.addArrangedSubview(warning)
        let menu = UIMenu(children: [UIAction(title: L("Скопировать отчёт"), image: UIImage(systemName: "doc.on.doc")) { [weak self] _ in self?.copyReport() }])
        navigationItem.rightBarButtonItem = UIBarButtonItem(image: UIImage(systemName: "ellipsis"), menu: menu)

        App.shared.tunnel.state.observe(self) { [weak self] _ in self?.show() }
    }

    /// A quiet heading.
    private func header(_ text: String) -> UILabel {
        UILabel(text, font: Theme.font(.footnote, .medium), color: .secondaryLabel)
    }

    /// A hint: its tag and its line, small and grey (2.27: they drew too much attention).
    private func hint(_ tag: String, _ text: String) -> UIView {
        let body = UILabel(text, font: Theme.font(.caption1), color: .secondaryLabel, lines: 0)
        let key = UILabel(tag, font: Theme.font(.caption1, .semibold), color: .secondaryLabel)
        return UIStackView(.vertical, spacing: 2, alignment: .fill, [key, body])
    }

    // MARK: State

    private var serverLine: String {
        guard let node = App.shared.library.activeNode else { return "—" }
        let name = App.shared.library.activeSubscription.map { App.shared.store.label(of: node, in: $0).text } ?? node.name
        return name + " · " + node.facts.summary
    }

    private func show() {
        for view in body.arrangedSubviews { view.removeFromSuperview() }
        serverLabel.text = App.shared.tunnel.state.value.isOn ? serverLine : L("Туннель остановлен")
        let on = App.shared.tunnel.state.value.isOn
        row(on ? .ok : .idle, L("Туннель"), on ? L("работает") : L("остановлен"), nil)
        probeRow(proxy, L("Сервер отвечает"))
        probeRow(dns, "DNS")
        probeRow(internet, L("Интернет"))
        probeRow(udp, L("Звонки (UDP)"))
        probeRow(place, L("Страна сервера"))
        // 3.10.1 (the owner): the speed last in the list, as it runs last.
        probeRow(dnsLeak, L("Утечка DNS"))
        probeRow(ipv6Leak, "IPv6")
        probeRow(killSwitch, L("Kill switch"))
        probeRow(download, L("Загрузка"))
        probeRow(upload, L("Отдача"))
        let busy = checking || measuring || leakChecking
        var filled = UIButton.Configuration.filled()
        filled.baseBackgroundColor = Theme.accent
        filled.baseForegroundColor = Theme.onAccent
        filled.cornerStyle = .capsule
        // 3.10 (the owner): while anything runs — from here or from a small button —
        // the big one calls it off, as the ping button does.
        filled.image = UIImage(systemName: busy ? "stop.fill" : "checkmark.circle", withConfiguration: UIImage.SymbolConfiguration(pointSize: 14, weight: .semibold))
        filled.imagePadding = 8
        var title = AttributedString(busy ? L("Отменить") : L("Проверить всё"))
        title.font = Theme.font(.body, .semibold)
        filled.attributedTitle = title
        allButton.configuration = filled
        allButton.isEnabled = true
        for (button, text) in [(checkButton, L("Соединение")), (speedButton, L("Скорость")), (leakButton, L("Утечки"))] {
            var plain = UIButton.Configuration.plain()
            var label = AttributedString(text)
            label.font = Theme.font(.footnote, .semibold)
            plain.attributedTitle = label
            plain.baseForegroundColor = Theme.accentInk
            button.configuration = plain
            button.isEnabled = !busy
        }
    }

    /// 3.9 («А»): one line of the summary — mark, name, result; a caption under it only
    /// when something is wrong or worth a look.
    private func row(_ mark: Mark, _ title: String, _ figure: String?, _ caption: String?) {
        let circle = UIView()
        circle.layer.cornerRadius = 11
        circle.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([circle.widthAnchor.constraint(equalToConstant: 22), circle.heightAnchor.constraint(equalToConstant: 22)])
        var symbol: String?
        switch mark {
        case .ok: circle.backgroundColor = .systemGreen; symbol = "checkmark"
        case .failed: circle.backgroundColor = .systemRed; symbol = "xmark"
        case .warn: circle.backgroundColor = .systemOrange; symbol = "exclamationmark"
        case .idle: circle.backgroundColor = UIColor.label.withAlphaComponent(0.12)
        case .busy: circle.backgroundColor = UIColor.label.withAlphaComponent(0.08)
        }
        if let symbol {
            let icon = UIImageView(image: UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 10, weight: .bold)))
            icon.tintColor = .white
            icon.translatesAutoresizingMaskIntoConstraints = false
            circle.addSubview(icon)
            NSLayoutConstraint.activate([icon.centerXAnchor.constraint(equalTo: circle.centerXAnchor), icon.centerYAnchor.constraint(equalTo: circle.centerYAnchor)])
        } else if case .busy = mark {
            let spinner = UIActivityIndicatorView(style: .medium)
            spinner.transform = CGAffineTransform(scaleX: 0.6, y: 0.6)
            spinner.startAnimating()
            spinner.translatesAutoresizingMaskIntoConstraints = false
            circle.addSubview(spinner)
            NSLayoutConstraint.activate([spinner.centerXAnchor.constraint(equalTo: circle.centerXAnchor), spinner.centerYAnchor.constraint(equalTo: circle.centerYAnchor)])
        }
        let name = UILabel(title, font: Theme.font(.body))
        name.setContentHuggingPriority(.defaultLow, for: .horizontal)
        name.setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)
        let value = UILabel(figure ?? "—", font: Theme.digits(Theme.font(.subheadline).pointSize, .regular), color: .secondaryLabel)
        value.textAlignment = .right
        value.setContentHuggingPriority(.required, for: .horizontal)
        let line = UIStackView(.horizontal, spacing: 10, alignment: .center, [circle, name, value])
        var items: [UIView] = [line]
        if let caption, !caption.isEmpty {
            var failed = false
            if case .failed = mark { failed = true }
            let note = UILabel(caption, font: Theme.font(.caption1), color: failed ? .systemRed : .secondaryLabel, lines: 0)
            let indent = UIStackView(.horizontal, spacing: 0, alignment: .fill, [note])
            indent.isLayoutMarginsRelativeArrangement = true
            indent.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 0, leading: 32, bottom: 0, trailing: 0)
            items.append(indent)
        }
        let cell = UIStackView(.vertical, spacing: 3, alignment: .fill, items)
        cell.isLayoutMarginsRelativeArrangement = true
        cell.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 9, leading: 0, bottom: 9, trailing: 0)
        if !body.arrangedSubviews.isEmpty {
            let rule = UIView()
            rule.backgroundColor = UIColor.separator
            rule.heightAnchor.constraint(equalToConstant: 1 / UIScreen.main.scale).isActive = true
            body.addArrangedSubview(rule)
        }
        body.addArrangedSubview(cell)
    }

    private func probeRow(_ probe: Probe, _ title: String) {
        switch probe {
        case .idle: row(.idle, title, nil, nil)
        case .checking: row(.busy, title, "…", nil)
        case let .running(figure): row(.busy, title, figure, nil)
        case let .warning(figure, caption): row(.warn, title, figure, caption)
        case let .off(reason): row(.idle, title, reason, nil)
        case let .passed(figure, _): row(.ok, title, figure, nil)
        case let .failed(reason): row(.failed, title, L("нет ответа"), reason)
        }
    }

    /// «Проверить всё»: the connection, the leaks, then the speed (it spends traffic — last).
    @objc private func checkAll() {
        let busy = checking || measuring || leakChecking
        if busy { cancelAll(); return }
        start { page in
            await page.runCheck()
            guard !Task.isCancelled else { return }
            await page.runLeaks()
            guard !Task.isCancelled else { return }
            await page.runSpeed()
        }
    }

    // MARK: Г · Steps

    private enum Mark { case ok, failed, idle, busy, warn }

    private func step(_ mark: Mark, _ title: String, _ detail: String, _ figure: String?, into target: UIStackView? = nil) {
        let body = target ?? self.body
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

    private func probeStep(_ probe: Probe, _ title: String, into target: UIStackView? = nil) {
        switch probe {
        case .idle: step(.idle, title, L("Не проверено"), nil, into: target)
        case .checking: step(.busy, title, L("Проверяется…"), nil, into: target)
        case let .running(figure): step(.busy, title, L("Измеряется…"), figure, into: target)
        case let .warning(figure, caption): step(.warn, title, caption, figure, into: target)
        case let .off(reason): step(.idle, title, reason, nil, into: target)
        case let .passed(figure, caption): step(.ok, title, caption, figure, into: target)
        case let .failed(reason): step(.failed, title, Lf("Не отвечает: %@", reason), nil, into: target)
        }
    }

    private func showSteps() {
        let on = App.shared.tunnel.state.value.isOn
        step(on ? .ok : .idle, L("Туннель"), on ? L("запущен") + " · " + serverLine : L("Туннель остановлен"), nil)
        probeStep(proxy, L("Сервер отвечает"))
        probeStep(dns, "DNS")
        probeStep(internet, L("Интернет"))
        probeStep(udp, L("Звонки (UDP)"))
        probeStep(place, L("Страна сервера"))
    }

    // MARK: Actions

    @objc private func check() { start { await $0.runCheck() } }

    /// 3.10 (the owner): what runs, so the big button can call it off.
    private var running: Task<Void, Never>?

    private func start(_ work: @escaping (ModernDiagnosticsViewController) async -> Void) {
        running = Task { @MainActor [weak self] in
            guard let self else { return }
            await work(self)
        }
    }

    /// «Отменить»: every check stops; what had no answer yet goes back to «not checked».
    private func cancelAll() {
        Haptics.tap()
        running?.cancel()
        running = nil
        speedTest?.cancel()
        speedTest = nil
        checking = false
        measuring = false
        leakChecking = false
        func calm(_ probe: inout Probe) {
            switch probe {
            case .checking, .running: probe = .idle
            default: break
            }
        }
        for keyPath in [\ModernDiagnosticsViewController.proxy, \.dns, \.internet, \.udp, \.place, \.download, \.upload, \.dnsLeak, \.ipv6Leak, \.killSwitch] {
            calm(&self[keyPath: keyPath])
        }
        show()
    }

    private func runCheck() async {
        guard !checking else { return }
        Haptics.tap()
        checking = true
        proxy = .checking
        dns = .checking
        internet = .checking
        udp = .checking
        // Without the VPN there is no server to place.
        let on = App.shared.tunnel.state.value.isOn
        place = on ? .checking : .idle
        callServer = nil
        callsExit = nil
        show()
        do {
            let probes = NetworkProbes()
            if App.shared.tunnel.state.value == .connected, let node = App.shared.library.activeNode {
                switch await LatencyRunner.deadline(seconds: 9, { await probes.url(tag: node.id, link: ConfigBuilder.probeURL, timeoutMs: 8000) }) {
                case let .delay(value): self.proxy = .passed(figure: "\(value) ms", caption: Lf("через «%@»", node.name))
                case let .failed(reason): self.proxy = .failed(reason.title)
                }
            } else {
                self.proxy = .failed(L("Туннель не запущен"))
            }
            // 3.10: called off meanwhile — the answer is not shown.
            guard !Task.isCancelled else { self.proxy = .idle; return }
            self.show()
            // The name the checks ask for, through the system's resolver (the tunnel's DNS while it runs).
            let host = URL(string: ConfigBuilder.probeURL)?.host ?? "www.gstatic.com"
            switch await Self.resolve(host) {
            case let .success(ms, count): self.dns = .passed(figure: "\(ms) ms", caption: Lf("%@ · адресов: %@", host, "\(count)"))
            case let .failure(reason): self.dns = .failed(reason)
            }
            // 3.10: called off meanwhile — the answer is not shown.
            guard !Task.isCancelled else { self.dns = .idle; return }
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
            // 3.10: called off meanwhile — the answer is not shown.
            guard !Task.isCancelled else { self.internet = .idle; return }
            self.show()
            async let seen = on ? ServerPlaceCheck.run() : nil
            let answer = await UDPProbe.run()
            guard !Task.isCancelled else { self.udp = .idle; self.place = .idle; return }
            if let answer {
                self.udp = await self.lastCall(answer) ?? .passed(figure: "\(answer.milliseconds) ms", caption: L("Звонки и голосовые режимы проходят"))
            } else {
                self.udp = .failed(L("Звонки и голосовые режимы могут не работать"))
            }
            guard !Task.isCancelled else { self.udp = .idle; self.place = .idle; return }
            self.show()
            if let sites = await seen {
                self.place = Self.place(sites)
                if let own = sites.address, let calls = answer?.address {
                    self.callsExit = own == calls ? L("звонки выходят с того же адреса") : L("звонки выходят с другого адреса")
                }
            }
            guard !Task.isCancelled else { self.place = .idle; return }
            self.checking = false
            Haptics.result(true)
            self.show()
        }
    }

    /// 5.0 beta 4 (the owner: Claude's voice mode stays silent, and this page said that calls get through): UDP comes back,
    /// but the last call by this very server had no answer from its own. Nil: there was no such call.
    private func lastCall(_ answer: UDPProbe.Answer) async -> Probe? {
        guard App.shared.tunnel.state.value == .connected, let node = App.shared.library.activeNode,
              let call = App.shared.core.silentCall, call.chain.contains(node.id) else { return nil }
        callServer = await CallServerCheck.answer(call.host).map { "TCP \($0) ms" } ?? "TCP —"
        return .warning(figure: "\(answer.milliseconds) ms",
                        caption: Lf("UDP проходит, но звонок в %@ остался без ответа: его сервер молчит. Попробуйте другой VPN-сервер.", Language.dates("HH:mm").string(from: call.started)))
    }

    private static func place(_ seen: ServerPlaceCheck.Result) -> Probe {
        guard let country = seen.country else { return .failed(L("Сервис проверки не ответил.")) }
        func name(_ code: String) -> String { Language.locale.localizedString(forRegionCode: code) ?? code }
        if let google = seen.google, google != country {
            return .warning(figure: name(country), caption: Lf("Google считает, что это %@: часть его сервисов и сайтов в его облаке может не работать.", name(google)))
        }
        return .passed(figure: name(country), caption: seen.google == nil ? "Cloudflare" : "Cloudflare, Google")
    }

    /// Download, then upload; each step's figure follows the last second while it runs.
    @objc private func measureSpeed() { start { await $0.runSpeed() } }

    private func runSpeed() async {
        guard !measuring, !checking else { return }
        Haptics.tap()
        measuring = true
        download = .checking
        upload = .idle
        show()
        let route: String
        if App.shared.tunnel.state.value.isOn, let node = App.shared.library.activeNode {
            let name = App.shared.library.activeSubscription.map { App.shared.store.label(of: node, in: $0).text } ?? node.name
            route = Lf("через «%@»", name)
        } else {
            route = L("без VPN")
        }
        do {
            var passed = true
            for direction in [SpeedTest.Direction.download, .upload] {
                let test = SpeedTest(direction) { [weak self] mbps in
                    guard let self, self.measuring else { return }
                    self.set(direction, .running(Lf("%@ Мбит/с", SpeedMeter.format(mbps))))
                    self.show()
                }
                self.speedTest = test
                self.set(direction, .checking)
                self.show()
                do {
                    let result = try await test.run()
                    let caption = Format.bytes(result.bytes) + " · " + Lf("%@ с", String(format: "%.1f", result.seconds)) + " · " + route
                    self.set(direction, .passed(figure: Lf("%@ Мбит/с", SpeedMeter.format(result.mbps)), caption: caption))
                } catch let failure as SpeedTest.Failure where failure.refused {
                    // 5.0 beta 3: the service's refusal read as a line that does not answer.
                    passed = false
                    self.set(direction, .warning(figure: L("отказ"), caption: Lf("Сервис проверки скорости отказал (%@). Дело не в соединении: попробуйте позже", failure.reason)))
                } catch {
                    passed = false
                    self.set(direction, .failed((error as? SpeedTest.Failure)?.reason ?? error.localizedDescription))
                }
                guard !Task.isCancelled else { self.set(direction, .idle); return }
                self.show()
                if self.viewIfLoaded?.window == nil { break }
            }
            self.speedTest = nil
            self.measuring = false
            Haptics.result(passed)
            self.show()
        }
    }

    /// 3.8 beta 6: who resolves the names (one network, as the VPN's, is fine), and
    /// whether IPv6 goes out past the VPN (another country or network than the VPN's).
    @objc private func checkLeaks() { start { await $0.runLeaks() } }

    private func runLeaks() async {
        guard !leakChecking else { return }
        Haptics.tap()
        leakChecking = true
        dnsLeak = .checking
        ipv6Leak = .checking
        killSwitch = .checking
        show()
        do {
            var vpn: DNSLeakReport.Entry?
            do {
                let report = try await LeakTest.dns()
                vpn = report.addresses.first
                // 3.8.1 (the owner: «2 resolvers» meant nothing, and a leak was shown for
                // Cloudflare — the tunnel's own DNS): the DNS servers that looked the names
                // up; a leak only for one that is not public and not in the VPN's country.
                // 3.8.3 (the owner): the verdict on the right, as for IPv6; who answered —
                // a note under it.
                let count = Format.plural(report.resolvers.count, L("сервер DNS"), L("сервера DNS"), L("серверов DNS"))
                let summary = report.resolverSummary.isEmpty ? "—" : report.resolverSummary
                let leaks = report.leaks
                if !leaks.isEmpty {
                    self.dnsLeak = .warning(figure: L("проверьте"), caption: Lf("Адреса сайтов узнаёт %@ (%@) — не через VPN: возможна утечка", count, DNSLeakReport.summary(leaks)))
                } else {
                    self.dnsLeak = .passed(figure: L("через VPN"), caption: Lf("Адреса сайтов узнаёт %@ (%@) через VPN — так и должно быть", count, summary))
                }
            } catch {
                self.dnsLeak = .failed(error.localizedDescription)
            }
            // 3.10: called off meanwhile — the answer is not shown.
            guard !Task.isCancelled else { self.dnsLeak = .idle; return }
            self.show()
            let ipv6 = await LeakTest.ipv6()
            if let address = ipv6.address {
                let place = [ipv6.network, ipv6.country].filter { !$0.isEmpty }.joined(separator: ", ")
                let same = vpn.map { !$0.country.isEmpty && $0.country == ipv6.country } ?? false
                self.ipv6Leak = same
                    ? .passed(figure: L("через VPN"), caption: place.isEmpty ? address : place)
                    : .warning(figure: L("проверьте"), caption: Lf("IPv6 %@ (%@) — не там же, где VPN: возможно, идёт мимо него", address, place.isEmpty ? "?" : place))
            } else {
                self.ipv6Leak = .passed(figure: L("нет"), caption: L("IPv6 до сайтов не доходит — утекать нечему"))
            }
            // 3.10: called off meanwhile — the answer is not shown.
            guard !Task.isCancelled else { self.ipv6Leak = .idle; return }
            self.show()
            self.killSwitch = await Self.killSwitch()
            guard !Task.isCancelled else { self.killSwitch = .idle; return }
            self.leakChecking = false
            Haptics.result(true)
            self.show()
        }
    }

    private static func killSwitch() async -> Probe {
        guard Prefs.killSwitch else { return .off(L("выключен")) }
        guard App.shared.tunnel.state.value == .connected else { return .off(L("VPN не включён")) }
        let verdict = await KillSwitchProbe.run()
        return verdict == .holds ? .passed(figure: verdict.figure, caption: L("мимо VPN не выпускает")) : .warning(figure: verdict.figure, caption: verdict.note)
    }

    private func set(_ direction: SpeedTest.Direction, _ probe: Probe) {
        switch direction {
        case .download: download = probe
        case .upload: upload = probe
        }
    }

    #if LAB
    /// The film's (`LabFilm`): a figure of the speed test, as one comes while it runs.
    func labMeasure(_ mbps: Double) {
        measuring = true
        set(.download, .running(Lf("%@ Мбит/с", SpeedMeter.format(mbps))))
        show()
    }

    var labBusy: Bool { checking || measuring || leakChecking }
    #endif

    private enum Resolved {
        case success(Int, Int)
        case failure(String)
    }

    /// The name resolved with `getaddrinfo` off the main thread: how long, how many
    /// addresses; at most 8 s.
    private static func resolve(_ host: String) async -> Resolved {
        await withCheckedContinuation { continuation in
            let lock = NSLock()
            var done = false
            func finish(_ result: Resolved) {
                lock.lock()
                defer { lock.unlock() }
                guard !done else { return }
                done = true
                continuation.resume(returning: result)
            }
            DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 8) {
                finish(.failure(ProbeFailure.timeout.title))
            }
            DispatchQueue.global(qos: .userInitiated).async {
                let start = Date()
                var hints = addrinfo()
                hints.ai_family = AF_UNSPEC
                hints.ai_socktype = SOCK_STREAM
                var list: UnsafeMutablePointer<addrinfo>?
                let code = getaddrinfo(host, "443", &hints, &list)
                let ms = Int(Date().timeIntervalSince(start) * 1000)
                var count = 0
                var item = list
                while let current = item { count += 1; item = current.pointee.ai_next }
                if list != nil { freeaddrinfo(list) }
                finish(code == 0 ? .success(ms, count) : .failure(String(cString: gai_strerror(code))))
            }
        }
    }

    private static func text(_ probe: Probe) -> String {
        switch probe {
        case .idle: return L("Не проверено")
        case .checking: return L("Проверяется…")
        case let .passed(figure, caption): return figure + " · " + caption
        case let .failed(reason): return Lf("Не отвечает: %@", reason)
        case let .running(figure): return figure
        case let .warning(figure, caption): return figure + " · " + caption
        case let .off(reason): return reason
        }
    }

    @objc private func copyReport() {
        let library = App.shared.library
        let report = [
            "\(TunnelController.appName) \(AboutViewController.version)",
            App.shared.tunnel.state.value.isOn ? L("Туннель запущен") : L("Туннель остановлен"),
            Lf("Прокси: %@", Self.text(proxy)), "DNS: " + Self.text(dns), Lf("Интернет: %@", Self.text(internet)), "UDP: " + ([Self.text(udp)] + [callServer].compactMap { $0 }).joined(separator: " · "),
            Lf("Страна сервера: %@", ([Self.text(place)] + [callsExit].compactMap { $0 }).joined(separator: " · ")),
            Lf("Загрузка: %@", Self.text(download)), Lf("Отдача: %@", Self.text(upload)),
            Lf("Утечка DNS: %@", Self.text(dnsLeak)), Lf("IPv6: %@", Self.text(ipv6Leak)),
            "Kill switch: " + Self.text(killSwitch),
            Lf("Протокол: %@", "\(library.activeNode?.facts.summary ?? "—")"), Lf("Режим пинга: %@", "\(Prefs.pingMode)"),
            L("Ядро туннеля") + ": " + CoreInfo.tunnelCore,
            MemorySample.decode(AppGroup.defaults.data(forKey: SharedKey.tunnelMemory)).map { $0.line } ?? "",
        ].joined(separator: "\n")
        UIPasteboard.general.string = Redactor.forSharing(report, hosts: library.serverHosts)
        Haptics.result(true)
        App.shared.notice.value = L("Отчёт скопирован")
    }
}
