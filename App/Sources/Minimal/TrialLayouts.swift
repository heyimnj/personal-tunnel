#if LAB
import TunnelCore
import UIKit

/// PTLab 2.78–2.79 (the owner, 12.12): trial layouts of the modern style, each behind its
/// own switch in the lab menu. 2.79 (the owner's verdict on 2.78): the flat lists of the
/// servers and the settings are gone — the app's rounded rows stay; what is kept is the
/// bar of words (Home and Settings only, rounder, at the app's sizes), the servers of an
/// open subscription in the colour of its card with the chosen one on the accent, and the
/// traffic ring on the subscription. The shipped app and the classic style see none of it.
enum Trial {
    /// A bar of words at the top in place of the tab bar: «Главная · Настройки».
    enum Bar: String { case off, pill, underline }
    /// The settings root (2.80: on the app's rounded rows).
    enum Settings: String { case off, tiles, sections }

    static let barKey = "pt.lab.trial.bar"
    static let settingsKey = "pt.lab.trial.settings"
    static let sectionKey = "pt.lab.trial.settingsSection"
    static let cardRowsKey = "pt.lab.trial.cardRows"
    static let ringKey = "pt.lab.trial.ring"

    static var bar: Bar { Bar(rawValue: UserDefaults.standard.string(forKey: barKey) ?? "") ?? .off }
    static var settings: Settings { Settings(rawValue: UserDefaults.standard.string(forKey: settingsKey) ?? "") ?? .off }
    /// The servers of an open subscription in its card's colour; the chosen one on the accent.
    static var cardRows: Bool { UserDefaults.standard.object(forKey: cardRowsKey) as? Bool ?? true }
    /// The small ring of used traffic at the start of a subscription's head.
    static var ring: Bool { UserDefaults.standard.object(forKey: ringKey) as? Bool ?? true }

    /// What the root is built from: a change builds the interface again.
    static var signature: String { "\(bar.rawValue)|\(settings.rawValue)|\(cardRows)|\(ring)" }

    static func set(_ value: Any, for key: String) {
        UserDefaults.standard.set(value, forKey: key)
        Prefs.appearanceChanged.fire()
    }
}

// MARK: - Top bar

/// The words at the top. «pill»: a round outlined capsule, the current word in the accent
/// on a round capsule of its own. «underline»: the words on the background, a short accent
/// line with round ends under the current one that follows the swipe.
final class TrialTopBar: UIView {
    static let height: CGFloat = 52
    var onSelect: ((Int) -> Void)?
    private let look: Trial.Bar
    private let titles: [String]
    private var buttons: [UIButton] = []
    private let capsule = UIView()
    private let marker = UIView()
    private var progress: CGFloat = 0

    init(look: Trial.Bar, titles: [String]) {
        self.look = look
        self.titles = titles
        super.init(frame: .zero)
        capsule.layer.cornerCurve = .continuous
        marker.layer.cornerCurve = .continuous
        addSubview(capsule)
        capsule.addSubview(marker)
        for (index, title) in titles.enumerated() {
            let button = UIButton(type: .custom)
            button.setTitle(title, for: .normal)
            button.titleLabel?.font = Theme.font(16, .semibold)
            button.accessibilityTraits = .button
            button.addAction(UIAction { [weak self] _ in self?.onSelect?(index) }, for: .touchUpInside)
            capsule.addSubview(button)
            buttons.append(button)
        }
        switch look {
        case .pill:
            capsule.layer.borderWidth = 1
            marker.backgroundColor = Theme.accent.withAlphaComponent(0.16)
        case .underline, .off:
            // 2.80 (the owner): no capsule behind the words — only the line has round ends.
            marker.backgroundColor = Theme.accentInk
        }
        recolor()
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    /// The page as a fraction: 0 Home, 1 Settings, in between while swiping.
    func setProgress(_ value: CGFloat) {
        let rounded = Int(progress.rounded())
        progress = max(0, min(CGFloat(titles.count - 1), value))
        if Int(progress.rounded()) != rounded { recolor() }
        setNeedsLayout()
    }

    private func recolor() {
        let current = Int(progress.rounded())
        if look == .pill { capsule.layer.borderColor = UIColor.label.withAlphaComponent(0.14).cgColor }
        for (index, button) in buttons.enumerated() {
            button.setTitleColor(index == current ? Theme.accentInk : Theme.text.withAlphaComponent(0.55), for: .normal)
            if index == current { button.accessibilityTraits.insert(.selected) } else { button.accessibilityTraits.remove(.selected) }
        }
    }

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        recolor()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let widths = buttons.map { ceil(($0.titleLabel?.intrinsicContentSize.width ?? 60) + 36) }
        switch look {
        case .pill:
            let inset: CGFloat = 4
            let height: CGFloat = 42
            let total = widths.reduce(0, +) + 2 * inset
            capsule.frame = CGRect(x: (bounds.width - total) / 2, y: (bounds.height - height) / 2, width: total, height: height)
            capsule.layer.cornerRadius = height / 2
            var x = inset
            var frames: [CGRect] = []
            for (button, width) in zip(buttons, widths) {
                let frame = CGRect(x: x, y: inset, width: width, height: height - 2 * inset)
                button.frame = frame
                frames.append(frame)
                x += width
            }
            marker.frame = Self.blend(frames, progress)
            marker.layer.cornerRadius = marker.bounds.height / 2
        case .underline, .off:
            let width = max(widths.max() ?? 100, 104)
            let height: CGFloat = 44
            let total = width * CGFloat(buttons.count) + 8
            capsule.frame = CGRect(x: (bounds.width - total) / 2, y: (bounds.height - height) / 2, width: total, height: height)
            capsule.layer.cornerRadius = height / 2
            for (index, button) in buttons.enumerated() {
                button.frame = CGRect(x: 4 + CGFloat(index) * width, y: 0, width: width, height: height - 6)
            }
            let line: CGFloat = 28
            marker.frame = CGRect(x: 4 + progress * width + (width - line) / 2, y: height - 9, width: line, height: 4)
            marker.layer.cornerRadius = 2
        }
    }

    private static func blend(_ frames: [CGRect], _ progress: CGFloat) -> CGRect {
        guard !frames.isEmpty else { return .zero }
        let low = max(0, min(frames.count - 1, Int(progress.rounded(.down))))
        let high = min(frames.count - 1, low + 1)
        let t = progress - CGFloat(low)
        let a = frames[low], b = frames[high]
        return CGRect(x: a.minX + (b.minX - a.minX) * t, y: a.minY, width: a.width + (b.width - a.width) * t, height: a.height)
    }
}

/// The pager's own pan stays out while a page inside has pages pushed (their swipe back wins).
private final class TrialPager: UIScrollView {
    var blocked: (() -> Bool)?

    override func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
        if gesture === panGestureRecognizer, blocked?() == true { return false }
        return super.gestureRecognizerShouldBegin(gesture)
    }
}

/// The root with the bar of words: Home and Settings side by side; a tap on a word or a
/// swipe changes the page. The servers open from Home's capsule, as in the app.
final class TrialRootViewController: UIViewController, UIScrollViewDelegate {
    private let home = MinimalHomeViewController()
    private let settings: UINavigationController = {
        let controller = UINavigationController(rootViewController: MinimalSettingsViewController())
        controller.navigationBar.prefersLargeTitles = true
        return controller
    }()
    private let pager = TrialPager()
    private lazy var bar = TrialTopBar(look: Trial.bar, titles: [L("Главная"), L("Настройки")])
    private var pages: [UIViewController] { [home, settings] }
    private var page = 0

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.background
        pager.isPagingEnabled = true
        pager.showsHorizontalScrollIndicator = false
        pager.contentInsetAdjustmentBehavior = .never
        pager.bounces = false
        pager.delegate = self
        pager.blocked = { [weak self] in self?.pushedInside() ?? false }
        view.addSubview(pager)
        for controller in pages {
            addChild(controller)
            pager.addSubview(controller.view)
            controller.didMove(toParent: self)
            controller.additionalSafeAreaInsets.top = TrialTopBar.height
        }
        bar.onSelect = { [weak self] index in self?.go(to: index) }
        view.addSubview(bar)
        Prefs.appearanceChanged.observe(self) { [weak self] in self?.view.backgroundColor = Theme.background }
    }

    /// The page shown has a navigation stack deeper than its root.
    private func pushedInside() -> Bool {
        var queue: [UIViewController] = [pages[page]]
        while !queue.isEmpty {
            let controller = queue.removeFirst()
            if let navigation = controller as? UINavigationController, navigation.viewControllers.count > 1 { return true }
            queue.append(contentsOf: controller.children)
        }
        return false
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let top = view.safeAreaInsets.top
        bar.frame = CGRect(x: 0, y: top, width: view.bounds.width, height: TrialTopBar.height)
        pager.frame = view.bounds
        let width = view.bounds.width
        pager.contentSize = CGSize(width: width * CGFloat(pages.count), height: view.bounds.height)
        for (index, controller) in pages.enumerated() {
            controller.view.frame = CGRect(x: CGFloat(index) * width, y: 0, width: width, height: view.bounds.height)
        }
        if !pager.isDragging, !pager.isDecelerating {
            pager.contentOffset.x = CGFloat(page) * width
        }
        view.bringSubviewToFront(bar)
    }

    private func go(to index: Int) {
        Haptics.item()
        if index == page {
            if index == 1, settings.viewControllers.count > 1 { settings.popToRootViewController(animated: true) }
            if index == 0 { home.reselect() }
            return
        }
        page = index
        pager.setContentOffset(CGPoint(x: CGFloat(index) * pager.bounds.width, y: 0), animated: true)
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard scrollView.bounds.width > 0 else { return }
        bar.setProgress(scrollView.contentOffset.x / scrollView.bounds.width)
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) { settle() }
    func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) { settle() }

    private func settle() {
        guard pager.bounds.width > 0 else { return }
        page = Int((pager.contentOffset.x / pager.bounds.width).rounded())
        setNeedsStatusBarAppearanceUpdate()
    }
}

// MARK: - Settings

/// 2.80 (the owner: «keep the variants, but with the app's rounded rows and buttons at the
/// app's sizes»): «tiles» — four rounded tiles with their values, then the app's rows with
/// the version as a row of its own in the middle; «sections» — the version, the switch
/// «Общие · Сеть · Данные» and only that part's rows, with their values.
enum TrialSettings {
    static func build(push: @escaping (UIViewController) -> Void, rebuild: @escaping () -> Void) -> [FormSection] {
        let library = App.shared.library
        let subscriptions = library.subscriptions.filter { !$0.isStandalone }.count
        let servers = library.subscriptions.reduce(0) { $0 + $1.nodes.count }
        let subscriptionsValue = [subscriptions > 0 ? Format.plural(subscriptions, L("подписка"), L("подписки"), L("подписок")) : nil,
                                  Format.plural(servers, L("сервер"), L("сервера"), L("серверов"))].compactMap { $0 }.joined(separator: " · ")
        let theme = ["light": L("Светлая"), "dark": L("Тёмная")][Prefs.theme] ?? L("Системная")
        let language = ["ru": "Русский", "en": "English"][Prefs.language] ?? L("Системный")
        let pingMode = ["classic": L("Классика"), "alternative": L("Альтернативный")][Prefs.pingMode] ?? L("Основной")
        let updateHour = Prefs.subscriptionUpdateOptions.first { $0.value == String(Prefs.subscriptionUpdateHour) }?.title ?? ""
        let onOff: (Bool) -> String = { $0 ? L("вкл") : L("выкл") }
        let version = AboutViewController.version
        func item(_ symbol: String, _ title: String, _ detail: String = "", _ make: @escaping () -> UIViewController) -> FormRow {
            .symbol(symbol, .item(title: title, detail: detail) { push(make()) })
        }

        switch Trial.settings {
        case .tiles:
            let tiles: [SettingsTile] = [
                SettingsTile(symbol: "paintpalette", title: L("Тема"), value: theme) { push(AppearanceViewController()) },
                SettingsTile(symbol: "globe", title: L("Язык"), value: language) { push(LanguageViewController()) },
                SettingsTile(symbol: "folder", title: L("Подписки"), value: subscriptionsValue) { push(SubscriptionsViewController()) },
                SettingsTile(symbol: "wifi", title: "Kill switch", value: onOff(Prefs.killSwitch)) { push(NetworkSettingsViewController(.connection)) },
            ]
            return [
                FormSection([.plain(height: TrialSettingsTiles.height) { TrialSettingsTiles(tiles) }]),
                FormSection([
                    item("wifi", L("Подключение")) { NetworkSettingsViewController(.connection) },
                    item("shield.lefthalf.filled", L("Блокировка рекламы"), onOff(Prefs.adBlocking)) { AdBlockViewController() },
                    item("network", "DNS", DNSViewController.currentTitle) { DNSViewController() },
                    item("arrow.triangle.branch", L("Правила"), "\(Prefs.ruleGroups.count)") { RulesViewController() },
                ]),
                FormSection([.symbol("info.circle", .value(title: L("Версия"), detail: { version }))]),
                FormSection([
                    item("externaldrive.badge.icloud", L("Резервные копии")) { BackupViewController() },
                    item("doc.text.magnifyingglass", L("Журнал службы")) { ServiceLogViewController() },
                    item("hand.raised", L("Конфиденциальность")) { PrivacyViewController() },
                    item("info.circle", L("О приложении")) { AboutViewController() },
                ]),
            ]
        case .sections, .off:
            let index = min(max(UserDefaults.standard.integer(forKey: Trial.sectionKey), 0), 2)
            var result: [FormSection] = [
                FormSection([.plain(height: 22) {
                    let label = UILabel(version, font: Theme.font(13), color: .secondaryLabel)
                    label.textAlignment = .center
                    return label
                }]),
                FormSection([.plain(height: SettingsSegments.height) {
                    SettingsSegments([L("Общие"), L("Сеть"), L("Данные")], selected: index) { chosen in
                        UserDefaults.standard.set(chosen, forKey: Trial.sectionKey)
                        Haptics.tap()
                        rebuild()
                    }
                }]),
            ]
            switch index {
            case 1:
                result.append(FormSection(L("Подключение"), [
                    item("wifi", "Kill switch", onOff(Prefs.killSwitch)) { NetworkSettingsViewController(.connection) },
                    item("shield.lefthalf.filled", L("Блокировка рекламы"), onOff(Prefs.adBlocking)) { AdBlockViewController() },
                ]))
                result.append(FormSection(L("Маршрутизация"), [
                    item("arrow.triangle.swap", L("Маршрутизация и DNS")) { NetworkSettingsViewController(.routing) },
                    item("network", "DNS", DNSViewController.currentTitle) { DNSViewController() },
                    item("arrow.triangle.branch", L("Правила"), "\(Prefs.ruleGroups.count)") { RulesViewController() },
                ]))
                result.append(FormSection(L("Пинг"), [
                    item("waveform.path.ecg", L("Пинг"), pingMode) { NetworkSettingsViewController(.ping) },
                ]))
            case 2:
                result.append(FormSection([
                    item("folder", L("Подписки"), subscriptionsValue) { SubscriptionsViewController() },
                    item("arrow.clockwise", L("Обновление подписок"), Prefs.autoUpdateSubscriptions ? updateHour : onOff(false)) { NetworkSettingsViewController(.updates) },
                    item("externaldrive.badge.icloud", L("Резервные копии")) { BackupViewController() },
                    item("hand.raised", L("Конфиденциальность")) { PrivacyViewController() },
                ]))
            default:
                result.append(FormSection([
                    item("circle.lefthalf.filled", L("Тема"), theme) { AppearanceViewController() },
                    item("globe", L("Язык"), language) { LanguageViewController() },
                    item("paintpalette", L("Внешний вид")) { AppearanceViewController() },
                    item("doc.text.magnifyingglass", L("Журнал службы")) { ServiceLogViewController() },
                    item("info.circle", L("О приложении")) { AboutViewController() },
                ]))
            }
            return result
        }
    }
}

/// Four rounded tiles, two by two, on the app's card colour: the sign, the name and the value.
final class TrialSettingsTiles: UIView {
    static let height: CGFloat = 2 * 74 + 10

    init(_ tiles: [SettingsTile]) {
        super.init(frame: .zero)
        var lines: [UIView] = []
        for start in stride(from: 0, to: tiles.count, by: 2) {
            let line = UIStackView(.horizontal, spacing: 10, alignment: .fill, tiles[start ..< min(start + 2, tiles.count)].map(Self.tile))
            line.distribution = .fillEqually
            lines.append(line)
        }
        let stack = UIStackView(.vertical, spacing: 10, alignment: .fill, lines)
        stack.distribution = .fillEqually
        addSubview(stack)
        stack.pin(to: self, insets: .zero)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    private static func tile(_ tile: SettingsTile) -> UIView {
        let control = TapControl()
        control.backgroundColor = .secondarySystemGroupedBackground
        control.layer.cornerRadius = 16
        control.layer.cornerCurve = .continuous
        control.onTap = { Haptics.item(); tile.action() }
        let sign = UIImageView(image: UIImage(systemName: tile.symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold)))
        sign.tintColor = Theme.accentInk
        let name = UILabel(tile.title, font: Theme.font(13), color: .secondaryLabel)
        let value = UILabel(tile.value, font: Theme.font(17, .semibold))
        value.adjustsFontSizeToFitWidth = true
        value.minimumScaleFactor = 0.75
        let top = UIStackView(.horizontal, spacing: 6, alignment: .center, [sign, name])
        let stack = UIStackView(.vertical, spacing: 6, alignment: .leading, [top, value])
        stack.isUserInteractionEnabled = false
        control.addSubview(stack)
        stack.pin(to: control, insets: UIEdgeInsets(top: 12, left: 14, bottom: 12, right: 12))
        control.isAccessibilityElement = true
        control.accessibilityLabel = tile.title + ", " + tile.value
        control.accessibilityTraits = .button
        return control
    }
}
#endif
