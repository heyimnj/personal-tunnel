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
    }

    private let scroll = UIScrollView()
    private let content = UIStackView(.vertical, spacing: 0, alignment: .fill, [])
    private var proxy: Probe = .idle
    private var internet: Probe = .idle
    /// PTLab 2.29 (the owner: memory is no check — always measured, never a mark, and
    /// in the log already): DNS instead — how long a name takes to resolve.
    private var dns: Probe = .idle
    private var checking = false
    /// Redrawn whole on every change: a handful of rows.
    private let body = UIStackView(.vertical, spacing: 0, alignment: .fill, [])
    private let checkButton = UIButton(type: .system)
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
    private var leakChecking = false
    private let leakBody = UIStackView(.vertical, spacing: 0, alignment: .fill, [])
    private let leakButton = UIButton(type: .system)
    private weak var copyButton: UIButton?

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        // Layer colours are fixed values: the frames follow the theme here.
        copyButton?.layer.borderColor = UIColor.label.resolvedColor(with: traitCollection).cgColor
        checkButton.layer.borderColor = Theme.accent.resolvedColor(with: traitCollection).cgColor
        speedButton.layer.borderColor = Theme.accent.resolvedColor(with: traitCollection).cgColor
        leakButton.layer.borderColor = Theme.accent.resolvedColor(with: traitCollection).cgColor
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

        // The title and what the page is.
        let note = UILabel(L("Результаты измерений, а не состояние переключателя"), font: Theme.font(.footnote), color: .secondaryLabel, lines: 0)
        let title = UILabel(L("Диагностика"), font: Theme.font(28, .bold))
        content.addArrangedSubview(title)
        content.setCustomSpacing(4, after: title)
        content.addArrangedSubview(note)
        content.setCustomSpacing(18, after: note)
        content.addArrangedSubview(body)
        content.setCustomSpacing(26, after: body)

        // The check, what it asks, the copy.
        checkButton.addTarget(self, action: #selector(check), for: .touchUpInside)
        let copy = UIButton(type: .system)
        copy.setTitle(L("Скопировать отчёт"), for: .normal)
        copy.addTarget(self, action: #selector(copyReport), for: .touchUpInside)
        let probeNote = UILabel(L("Проверка обращается к www.gstatic.com/generate_204: через выбранный outbound и через системный маршрут; таймаут до 8 секунд."),
                                font: Theme.font(.caption1), color: .secondaryLabel, lines: 0)
        do {
            checkButton.layer.cornerRadius = 25
            checkButton.layer.borderWidth = 1.5
            checkButton.layer.borderColor = Theme.accent.cgColor
            checkButton.heightAnchor.constraint(equalToConstant: 50).isActive = true
            // PTLab 2.27 (the owner): an outline as the check's; 3.6.26: in the text's
            // colour, frame and title (black in the light theme, white in the dark one).
            copy.titleLabel?.font = Theme.font(.body, .semibold)
            copy.tintColor = .label
            copy.layer.cornerRadius = 25
            copy.layer.borderWidth = 1.5
            copy.layer.borderColor = UIColor.label.resolvedColor(with: traitCollection).cgColor
            copyButton = copy
            copy.heightAnchor.constraint(equalToConstant: 50).isActive = true
            probeNote.textAlignment = .center
        }
        // The speed test: its two steps, its button, what it costs.
        let speedTitle = header(L("Скорость"))
        speedButton.addTarget(self, action: #selector(measureSpeed), for: .touchUpInside)
        speedButton.layer.cornerRadius = 25
        speedButton.layer.borderWidth = 1.5
        speedButton.layer.borderColor = Theme.accent.cgColor
        speedButton.heightAnchor.constraint(equalToConstant: 50).isActive = true
        let speedNote = UILabel(Lf("Загрузка и отдача через %@, до 8 секунд в каждую сторону; расходует до 130 МБ трафика.", SpeedTest.host),
                                font: Theme.font(.caption1), color: .secondaryLabel, lines: 0)
        speedNote.textAlignment = .center
        // 3.8 beta 6: the leak check — DNS and IPv6 — its button and what it asks.
        let leakTitle = header(L("Утечки"))
        leakButton.addTarget(self, action: #selector(checkLeaks), for: .touchUpInside)
        leakButton.layer.cornerRadius = 25
        leakButton.layer.borderWidth = 1.5
        leakButton.layer.borderColor = Theme.accent.cgColor
        leakButton.heightAnchor.constraint(equalToConstant: 50).isActive = true
        let leakNote = UILabel(L("Проверка обращается к bash.ws (кто разрешает имена) и к api6.ipify.org и ipwho.is (адрес IPv6): они видят адрес, с которого пришёл запрос."),
                               font: Theme.font(.caption1), color: .secondaryLabel, lines: 0)
        leakNote.textAlignment = .center
        for item in [checkButton, probeNote, speedTitle, speedBody, speedButton, speedNote, leakTitle, leakBody, leakButton, leakNote, copy] as [UIView] { content.addArrangedSubview(item) }
        content.setCustomSpacing(12, after: leakTitle)
        content.setCustomSpacing(22, after: leakBody)
        content.setCustomSpacing(8, after: leakButton)
        content.setCustomSpacing(18, after: leakNote)
        content.setCustomSpacing(8, after: checkButton)
        content.setCustomSpacing(26, after: probeNote)
        content.setCustomSpacing(12, after: speedTitle)
        content.setCustomSpacing(22, after: speedBody)
        content.setCustomSpacing(8, after: speedButton)
        content.setCustomSpacing(26, after: speedNote)
        content.setCustomSpacing(30, after: copy)

        // The warnings, as the Classic page has them. PTLab 2.27 (the owner: they drew
        // too much attention): small and grey.
        let hints = UIStackView(.vertical, spacing: 10, alignment: .fill, [])
        for (tag, text) in [
            ("REALITY", L("SNI, ключ, short ID, время и ограничения версии Xray на сервере. Журнал показывает конкретную причину отказа.")),
            ("TLS", L("Сертификат, SNI и доступность маскировочного сайта.")),
            ("DNS", L("Резолвер и маршрут к нему.")),
            (L("Транспорт"), L("Соответствие TCP/WS/gRPC и пути серверу.")),
        ] {
            hints.addArrangedSubview(hint(tag, text))
        }
        // 2.28 (the owner: not folded — always open, only quieter; folded, the page looked empty).
        let hintsTitle = header(L("Если не подключается"))
        content.addArrangedSubview(hintsTitle)
        content.setCustomSpacing(10, after: hintsTitle)
        content.addArrangedSubview(hints)
        content.setCustomSpacing(18, after: hints)
        let warning = UILabel(L("При раздельной маршрутизации успешный системный запрос не доказывает работу прокси. DNS-утечки этой проверкой не измеряются."),
                              font: Theme.font(.caption2), color: .tertiaryLabel, lines: 0)
        content.addArrangedSubview(warning)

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
        for view in body.arrangedSubviews + speedBody.arrangedSubviews + leakBody.arrangedSubviews { view.removeFromSuperview() }
        probeStep(dnsLeak, "DNS", into: leakBody)
        probeStep(ipv6Leak, "IPv6", into: leakBody)
        leakButton.setTitle(leakChecking ? L("Проверяется…") : L("Проверить утечки"), for: .normal)
        leakButton.isEnabled = !leakChecking
        leakButton.titleLabel?.font = Theme.font(.body, .semibold)
        leakButton.tintColor = Theme.accent
        showSteps()
        probeStep(download, L("Загрузка"), into: speedBody)
        probeStep(upload, L("Отдача"), into: speedBody)
        let title = checking ? L("Проверяется…") : L("Проверить соединение")
        checkButton.setTitle(title, for: .normal)
        checkButton.isEnabled = !checking && !measuring
        checkButton.titleLabel?.font = Theme.font(.body, .semibold)
        checkButton.tintColor = Theme.accent
        speedButton.setTitle(measuring ? L("Измеряется…") : L("Измерить скорость"), for: .normal)
        speedButton.isEnabled = !checking && !measuring
        speedButton.titleLabel?.font = Theme.font(.body, .semibold)
        speedButton.tintColor = Theme.accent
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
    }

    // MARK: Actions

    @objc private func check() {
        guard !checking else { return }
        Haptics.tap()
        checking = true
        proxy = .checking
        dns = .checking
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
            // The name the checks ask for, through the system's resolver (the tunnel's DNS while it runs).
            let host = URL(string: ConfigBuilder.probeURL)?.host ?? "www.gstatic.com"
            switch await Self.resolve(host) {
            case let .success(ms, count): self.dns = .passed(figure: "\(ms) ms", caption: Lf("%@ · адресов: %@", host, "\(count)"))
            case let .failure(reason): self.dns = .failed(reason)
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

    /// Download, then upload; each step's figure follows the last second while it runs.
    @objc private func measureSpeed() {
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
        Task { @MainActor in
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
                } catch {
                    passed = false
                    self.set(direction, .failed((error as? SpeedTest.Failure)?.reason ?? error.localizedDescription))
                }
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
    @objc private func checkLeaks() {
        guard !leakChecking else { return }
        Haptics.tap()
        leakChecking = true
        dnsLeak = .checking
        ipv6Leak = .checking
        show()
        Task { @MainActor in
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
            self.leakChecking = false
            Haptics.result(true)
            self.show()
        }
    }

    private func set(_ direction: SpeedTest.Direction, _ probe: Probe) {
        switch direction {
        case .download: download = probe
        case .upload: upload = probe
        }
    }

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
        }
    }

    @objc private func copyReport() {
        let library = App.shared.library
        let report = [
            "\(TunnelController.appName) \(AboutViewController.version)",
            App.shared.tunnel.state.value.isOn ? L("Туннель запущен") : L("Туннель остановлен"),
            Lf("Прокси: %@", Self.text(proxy)), "DNS: " + Self.text(dns), Lf("Интернет: %@", Self.text(internet)),
            Lf("Загрузка: %@", Self.text(download)), Lf("Отдача: %@", Self.text(upload)),
            Lf("Утечка DNS: %@", Self.text(dnsLeak)), Lf("IPv6: %@", Self.text(ipv6Leak)),
            Lf("Протокол: %@", "\(library.activeNode?.facts.summary ?? "—")"), Lf("Режим пинга: %@", "\(Prefs.pingMode)"),
            L("Ядро туннеля") + ": " + CoreInfo.tunnelCore,
            MemorySample.decode(AppGroup.defaults.data(forKey: SharedKey.tunnelMemory)).map { $0.line } ?? "",
        ].joined(separator: "\n")
        UIPasteboard.general.string = Redactor.forSharing(report, hosts: library.serverHosts)
        Haptics.result(true)
        App.shared.notice.value = L("Отчёт скопирован")
    }
}
