import CoreText
import UniformTypeIdentifiers
import TunnelCore
import UIKit

/// Settings root (3.5: five groups by what they do; 1.5.0 had four).
final class MinimalSettingsViewController: FormViewController {
    init() {
        super.init(title: L("Настройки"))
        largeTitle = true
    }

    private func push(_ controller: UIViewController) {
        navigationController?.pushViewController(controller, animated: true)
    }

    override func viewWillAppear(_ animated: Bool) {
        // The rows' values (a rule added, the DNS changed) as they are now.
        rebuild()
        // PTLab 2.80: no large title on this page (the version is at the top).
        // PTLab 3.2: coming back, our way back (`BackSwipe`) takes the bar away as the move
        // begins and its picture leaves with the page; an animated hide here as well made iOS
        // animate the bar over it. Otherwise (or if nothing took it) — hidden as it ends.
        if let navigation = navigationController {
            if animated, let coordinator = navigation.transitionCoordinator {
                coordinator.animate(alongsideTransition: nil) { [weak self, weak navigation] context in
                    guard !context.isCancelled, let self, navigation?.topViewController === self else { return }
                    navigation?.setNavigationBarHidden(true, animated: false)
                }
            } else {
                navigation.setNavigationBarHidden(true, animated: false)
            }
        }
        super.viewWillAppear(animated)
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        // PTLab 3.9: going in, our move (`BackSwipe`) shows the bar with its picture riding on
        // the page coming in; iOS's own showing slid the title and back button in after it.
        let ours = animated && BackSwipe.enabled && !UIAccessibility.isReduceMotionEnabled
        if navigationController?.topViewController !== self, !ours, !BackSwipe.pageBars {
            navigationController?.setNavigationBarHidden(false, animated: animated)
        }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        // Turned on in the panel, over this page: it says so here.
        App.shared.auto.changed.observe(self) { [weak self] in self?.rebuild() }
        // A server chosen there ends «Всё напрямую».
        App.shared.networks.changed.observe(self) { [weak self] in self?.rebuild() }
    }

    override func build() -> [FormSection] {
        tableView.backgroundView = nil
        // 4.0.1 (the owner): on Home's background, which lies under both pages.
        tableView.backgroundColor = .clear
        navigationController?.view.backgroundColor = .clear
        // 2.91 (the owner: too far below the bar): the first capsule closer to it.
        if tableView.contentInset.top != -22 { tableView.contentInset.top = -22 }
        // PTLab 3.25 (the owner: from the top screen the picker opened only on the second
        // tap): shown from this page again, as before 3.24.
        return TrialSettings.build(push: { [weak self] in self?.push($0) }, host: { [weak self] in self })
    }
}

/// «Подключение» of the modern style, by the mock-up the owner approved (PTLab 3.41, 27.12): each group under its own
/// name, the two protections side by side. «Обход российских сайтов» and «Локальная сеть» are in «Правила»: they say what
/// goes past the VPN. Classic has all of these among its own settings.
final class NetworkSettingsViewController: FormViewController {
    init() {
        super.init(title: L("Подключение"))
        accented = true
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        // Back from «Мои сети»: how many there are.
        rebuild()
    }

    private static var modeNote: String {
        switch Prefs.pingMode {
        case "classic":
            return L("Классика: активный узел проверяется по HTTPS раз в минуту. Список: generate_204 по HTTPS через каждый узел, до 8 одновременно, ожидание до 5 с; без VPN — то же ядром приложения, 4 с, до 10 одновременно. Не уложившийся по времени узел сразу проверяется ещё раз.")
        case "alternative":
            return L("Альтернативный: короткая HTTP-проверка через узел, до 12 одновременно, ожидание до 2,5 с; без VPN — ядром приложения. HTTP-проверка не подтверждает доступность HTTPS-сайтов.")
        default:
            return L("Основной: generate_204 через каждый узел подключённой подписки (4 с), до 20 одновременно. Серверы остальных подписок и все серверы без VPN проверяет ядро приложения: generate_204 через каждый сервер (4 с), до 10 одновременно; с VPN их задержка включает туннель. Не уложившийся по времени узел сразу проверяется ещё раз.")
        }
    }

    /// On «Автовыбор сервера» from PTLab 3.43 on, here again since 5.0 beta 10 (the owner, 01.01.2027): it is not about that.
    private var pingSection: FormSection {
        FormSection(L("Пинг"), [
            .picker(title: L("Режим пинга"), options: [("primary", L("Основной")), ("classic", L("Классика")), ("alternative", L("Альтернативный"))], get: { Prefs.pingMode }, set: { Prefs.pingMode = $0 }),
            .note(Self.modeNote),
            // PTLab 3.46 (the owner, 01.01.2027): an hour unless another term is chosen.
            .symbol("clock", .picker(title: L("Хранить результаты"), options: KeptPings.terms.map { ("\($0)", Self.time($0)) }, get: { "\(Prefs.pingTerm)" }, set: {
                Prefs.pingTerm = Int($0) ?? KeptPings.usualTerm
                App.shared.latency.refresh()
            })),
            .note(L("Сколько времени после проверки пинг виден в списках серверов, даже если приложение закрывали. Потом результат исчезает, и сервер нужно проверить снова.")),
        ])
    }

    /// «10 минут», «3 часа».
    static func time(_ minutes: Int) -> String {
        minutes % 60 == 0 ? Format.plural(minutes / 60, L("час"), L("часа"), L("часов")) : Format.plural(minutes, L("минута"), L("минуты"), L("минут"))
    }

    /// What goes past the VPN: for «Правила».
    static var bypassNote: String { L("Российские сайты открываются мимо VPN, с вашим настоящим IP. Сайт, который подгружает что-то с российского адреса, может увидеть настоящий IP рядом с IP VPN.") }
    static var localNote: String { L("Принтеры, AirPlay, роутер и другие устройства домашней сети доступны мимо VPN. После изменения переподключите VPN.") }

    override func build() -> [FormSection] {
        let changed = { App.shared.networkSettingsChanged() }
        let kill = Prefs.killSwitch
        let networks = FormRow.symbol("house", .item(title: L("Мои сети"), detail: "\(Prefs.trustedNetworks.count)") { [weak self] in
            self?.navigationController?.pushViewController(TrustedNetworksViewController(), animated: true)
        })
        // With the kill switch on everything goes through the VPN anyway; its own value waits underneath.
        let only = FormRow.symbol("lock.shield", .toggle(title: L("Не пускать мимо VPN"), get: { Prefs.killSwitch || Prefs.secureDNS },
                                                         set: { Prefs.secureDNS = $0; App.shared.tunnel.applySettings() }))
        return [
            FormSection(L("Автоподключение"), [
                .symbol("wifi", .toggle(title: L("В неизвестных Wi-Fi"), get: { Prefs.autoConnect }, set: { [weak self] in
                    Prefs.autoConnect = $0
                    App.shared.tunnel.applySettings()
                    self?.rebuild()
                })),
                .note(L("VPN включается сам при подключении к Wi-Fi не из «Моих сетей». В своих сетях и по сотовой связи сам не включается. Выключили VPN кнопкой в неизвестной сети — в ней он не включится сам, пока вы снова не включите его.")),
                Prefs.autoConnect ? networks : .dimmed(locked: false, networks),
            ]),
            FormSection(L("Защита"), footer: kill ? L("Kill switch уже включает «Не пускать мимо VPN».") : nil, [
                .symbol("power", .toggle(title: L("Kill switch"), get: { Prefs.killSwitch }, set: { [weak self] in
                    Prefs.killSwitch = $0
                    App.shared.tunnel.applySettings()
                    self?.rebuild()
                })),
                .note(L("Пока VPN включён, но не подключён (переподключение, сбой), приложения не выходят в интернет напрямую. Исключения iOS: push-уведомления Apple и службы оператора (звонки, SMS) iOS может пускать мимо VPN. При большом трафике (видео) тратит больше батареи: каждый пакет обрабатывает ядро туннеля. Действует со следующего подключения.")),
                kill ? .dimmed(locked: true, only) : only,
                .note(L("iOS не даёт приложениям обойти VPN для адресов, которые идут через туннель: например, отправить DNS-запрос напрямую в сеть Wi-Fi или оператора. Защищает от утечек DNS. С Kill switch и так всё идёт через VPN. Действует со следующего подключения.")),
            ]),
            FormSection(L("Трафик через VPN"), [
                .symbol("scissors", .picker(title: L("Фрагментация TLS"), options: Prefs.tlsFragmentOptions, get: { Prefs.tlsFragment.rawValue },
                                            set: { Prefs.tlsFragment = TLSFragment(rawValue: $0) ?? .off; changed() })),
                .note(Prefs.tlsFragmentNote),
                // 5.0 beta 8 (the owner, 30.12): off unless chosen.
                .symbol("hand.raised", .picker(title: L("Общий отпечаток TLS"), options: Prefs.tlsFingerprintOptions, get: { Prefs.tlsFingerprint ?? "" },
                                               set: { Prefs.tlsFingerprint = $0.isEmpty ? nil : $0; changed() })),
                .note(Prefs.tlsFingerprintNote),
                .symbol("bolt.slash", .toggle(title: L("Без QUIC"), get: { Prefs.blockQUIC }, set: { Prefs.blockQUIC = $0; changed() })),
                .note(L("Видео и сайты, которые идут через VPN, грузятся по обычному HTTPS вместо QUIC: так туннель тратит заметно меньше батареи. Звонки, игры, Siri и сайты мимо VPN не затрагиваются.")),
            ]),
            pingSection,
        ]
    }
}

/// «Цвета и шрифт», Classic's page (the modern style's is `LookViewController`). 3.5.23 (the
/// owner): a colour changes nothing until the ✓ at the top right — it shows while
/// something waits — and the colour panel has «Сбросить» for its own part.
final class ColorsViewController: FormViewController {
    private enum Part: Hashable { case accent, text, panel }
    private enum Change { case color(UIColor), reset }

    private var pending: [Part: Change] = [:] { didSet { showSave() } }
    private lazy var saveItem: UIBarButtonItem = {
        var config = UIButton.Configuration.filled()
        config.image = UIImage(systemName: "checkmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: 15, weight: .bold))
        config.baseBackgroundColor = Theme.accent
        config.baseForegroundColor = Theme.onAccent
        config.cornerStyle = .capsule
        let button = UIButton(configuration: config, primaryAction: UIAction { [weak self] _ in self?.save() })
        button.accessibilityLabel = L("Сохранить")
        // 3.10.2 (the owner: the ✓ was never filled to its edge): iOS 26 set it on a glass
        // circle of its own, a ring around it; that is off, and the ✓ is the circle.
        button.frame = CGRect(x: 0, y: 0, width: 44, height: 44)
        let item = UIBarButtonItem(customView: button)
        if #available(iOS 26.0, *) { item.hidesSharedBackground = true }
        return item
    }()

    init() { super.init(title: L("Цвета и шрифт")) }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        rebuild()
        showSave()
    }

    override func build() -> [FormSection] {
        [FormSection(L("Цвета"), footer: L("Цвет выбирается для темы, которая сейчас включена: светлой или тёмной. Акцент и цвет панелей действуют и в другой теме, пока для неё не выбран свой."), colorRows() + [
            .toggle(title: L("AMOLED — чёрный фон в тёмной теме"), get: { Prefs.amoled }, set: { Prefs.amoled = $0 }),
        ]), fontSection()]
    }

    /// One row a part; a tap opens the colour panel with «Сбросить».
    private func colorRows() -> [FormRow] {
        let parts: [(Part, String)] = [(.accent, L("Акцентный цвет")), (.text, L("Цвет текста")), (.panel, L("Цвет панелей"))]
        return parts.map { part, title in
            .paint(title: title, get: { [weak self] in self?.shown(part) ?? .clear }, set: { [weak self] in self?.pending[part] = .color($0) },
                   reset: { [weak self] in self?.pending[part] = .reset })
        }
    }

    /// The part's colour as it would be saved: the change waiting, or what is stored.
    private func shown(_ part: Part) -> UIColor {
        switch pending[part] {
        case let .color(color)?: return color
        case .reset?: return Self.standard(part, traits: traitCollection)
        case nil: return Self.stored(part)
        }
    }

    private static func stored(_ part: Part) -> UIColor {
        switch part {
        case .accent: return Theme.accent
        case .text: return Theme.text
        case .panel: return Theme.panel
        }
    }

    private static func standard(_ part: Part, traits: UITraitCollection) -> UIColor {
        switch part {
        case .accent: return UIColor(hex: "3478F6") ?? .systemBlue
        case .text: return UIColor.label.resolvedColor(with: traits)
        case .panel: return UIColor(red: 0.15, green: 0.17, blue: 0.21, alpha: 1)
        }
    }

    private func showSave() {
        // 3.10.1 (the owner: the ✓ kept the first accent for good): its colour is the
        // accent as it would be saved — the one waiting, or the one stored now.
        if let button = saveItem.customView as? UIButton, var config = button.configuration {
            if case let .color(color)? = pending[.accent] { config.baseBackgroundColor = color } else { config.baseBackgroundColor = Theme.accent }
            button.configuration = config
        }
        var items = (navigationItem.rightBarButtonItems ?? []).filter { $0 !== saveItem }
        if !pending.isEmpty { items.insert(saveItem, at: 0) }
        navigationItem.setRightBarButtonItems(items, animated: true)
        PageBar.refresh(self)
    }

    private func save() {
        Haptics.result(true)
        let changes = pending
        pending = [:]
        // 3.10.1: for the theme this page is drawn in — the one the owner sees.
        let dark = traitCollection.userInterfaceStyle == .dark
        for (part, change) in changes {
            let hex: String? = { if case let .color(color) = change { return color.hexString }; return nil }()
            switch part {
            case .accent: Prefs.setAccentHex(hex, dark: dark)
            case .text: Prefs.setThemedHex(hex, "personal.textHex", dark: dark)
            case .panel: Prefs.setThemedHex(hex, "personal.panelHex", dark: dark)
            }
        }
        rebuild()
    }

    /// The font: import, its name, and «Сбросить шрифт» while one is imported.
    private func fontSection() -> FormSection {
        var rows: [FormRow] = [
            .button(title: L("Импорт шрифта TTF / OTF"), destructive: false) { [weak self] in self?.importFont() },
            .value(title: L("Шрифт"), detail: { Prefs.fontName.isEmpty ? L("системный") : Prefs.fontName }),
        ]
        if !(Prefs.fontFile ?? "").isEmpty {
            rows.append(.button(title: L("Сбросить шрифт"), destructive: false) { [weak self] in
                Prefs.fontName = ""
                Prefs.fontFile = ""
                self?.rebuild()
            })
        }
        return FormSection(L("Шрифт"), rows)
    }

    private func importFont() {
        FontImporter.shared.present(from: self) { [weak self] in self?.rebuild() }
    }
}

final class FontImporter: NSObject, UIDocumentPickerDelegate {
    static let shared = FontImporter()
    private var done: (() -> Void)?

    func present(from host: UIViewController, done: @escaping () -> Void) {
        self.done = done
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.font, .data], asCopy: true)
        picker.delegate = self
        host.present(picker, animated: true)
    }

    func documentPicker(_: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let url = urls.first else { return }
        guard let descriptors = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor], let first = descriptors.first else {
            App.shared.notice.value = L("Этот файл не удалось прочитать как шрифт.")
            return
        }
        let directory = Theme.fontsDirectory
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let name = "imported-\(Int(Date().timeIntervalSince1970)).\(url.pathExtension.isEmpty ? "ttf" : url.pathExtension)"
        do {
            try FileManager.default.copyItem(at: url, to: directory.appendingPathComponent(name))
        } catch {
            App.shared.notice.value = Lf("Шрифт не сохранён: %@", "\(error.localizedDescription)")
            return
        }
        Prefs.fontName = (CTFontDescriptorCopyAttribute(first, kCTFontDisplayNameAttribute) as? String) ?? url.deletingPathExtension().lastPathComponent
        Prefs.fontFile = name
        done?()
    }
}
