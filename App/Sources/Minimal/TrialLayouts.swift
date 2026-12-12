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
    enum Settings: String { case off, capsule, strip }

    static let barKey = "pt.lab.trial.bar"
    static let settingsKey = "pt.lab.trial.settings"
    static let cardRowsKey = "pt.lab.trial.cardRows"
    static let ringKey = "pt.lab.trial.ring"

    /// 2.81 (the owner on 2.80: the underline is perfect): it is what the lab starts with.
    static var bar: Bar { Bar(rawValue: UserDefaults.standard.string(forKey: barKey) ?? "") ?? .underline }
    static var settings: Settings { Settings(rawValue: UserDefaults.standard.string(forKey: settingsKey) ?? "") ?? .capsule }
    /// The servers of an open subscription in its card's colour; the chosen one on the accent.
    static var cardRows: Bool { UserDefaults.standard.object(forKey: cardRowsKey) as? Bool ?? true }
    /// 2.81: the ring of used traffic in an open subscription's info (limited ones that report it).
    /// 2.85 (the owner: «the diagram is not needed after all»): off, no switch.
    static var ring: Bool { false }

    /// What the root is built from: a change builds the interface again.
    /// 2.86–2.87 (the owner: the closing «just shuts»): how a subscription closes — the
    /// spring to shut, and how it lands.
    enum CloseSpring: String, CaseIterable {
        /// а — slower, lands with a small bounce of the list below.
        case soft
        /// б — slower, stops at shut.
        case calm
        /// в — slow and long, a barely-there landing.
        case slow
        /// г — quicker, a livelier bounce.
        case lively
        /// As in the app (0.36 s, stops dead).
        case app

        var title: String {
            switch self {
            case .soft: return "а · Мягкая с отскоком"
            case .calm: return "б · Мягкая без отскока"
            case .slow: return "в · Медленная, лёгкое приземление"
            case .lively: return "г · Упругая, заметный отскок"
            case .app: return "Как в приложении"
            }
        }

        /// The spring to shut (s); the landing's spring (s) and damping; the list's furthest move (pt).
        var response: CGFloat {
            switch self {
            case .soft, .calm: return 0.52
            case .slow: return 0.7
            case .lively: return 0.44
            case .app: return 0.36
            }
        }

        var landResponse: CGFloat {
            switch self {
            case .slow: return 0.42
            case .lively: return 0.3
            default: return 0.34
            }
        }

        var landRatio: CGFloat {
            switch self {
            case .soft: return 0.5
            case .slow: return 0.7
            case .lively: return 0.32
            default: return 1
            }
        }

        var bounce: CGFloat {
            switch self {
            case .soft: return 6
            case .slow: return 3
            case .lively: return 10
            default: return 0
            }
        }
    }

    static let closeSpringKey = "pt.lab.trial.closeSpring"
    static var closeSpring: CloseSpring { CloseSpring(rawValue: UserDefaults.standard.string(forKey: closeSpringKey) ?? "") ?? .soft }

    /// 2.84 (the owner): a closing subscription's servers fall apart into particles.
    static let dustKey = "pt.lab.trial.dust"
    static var dust: Bool { UserDefaults.standard.object(forKey: dustKey) as? Bool ?? true }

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
        let next = max(0, min(CGFloat(titles.count - 1), value))
        guard next != progress else { return }
        progress = next
        recolor()
        setNeedsLayout()
    }

    /// 2.83 (the owner, from the Claude app's tab bar): each word takes the accent by how
    /// close the page is to it — the nearer, the stronger, fully at the page itself.
    private func recolor() {
        let current = Int(progress.rounded())
        if look == .pill { capsule.layer.borderColor = UIColor.label.withAlphaComponent(0.14).cgColor }
        let on = Theme.accentInk.resolvedColor(with: traitCollection)
        let off = Theme.text.withAlphaComponent(0.55).resolvedColor(with: traitCollection)
        for (index, button) in buttons.enumerated() {
            let near = max(0, 1 - abs(progress - CGFloat(index)))
            let eased = near * near * (3 - 2 * near)
            button.setTitleColor(SurfaceView.blend(off, on, eased, traits: traitCollection), for: .normal)
            // 2.85 (the owner): while switching, the word grows a little — the one being
            // reached the most — and is back to its size once the page is there.
            if look != .pill {
                let moving = sin(.pi * (progress - progress.rounded(.down)))
                let scale = 1 + 0.12 * near * moving
                let transform = CGAffineTransform(scaleX: scale, y: scale)
                if button.transform != transform { button.transform = transform }
            }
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
            // 2.82 (the owner: the bar looked shifted right): the words, not equal slots,
            // are centred — «Settings» is longer than «Home», so equal slots put more
            // text right of the middle. A fixed gap between the words; each word's
            // touch area reaches half the gap either side.
            let texts = buttons.map { ceil($0.titleLabel?.intrinsicContentSize.width ?? 60) }
            let gap: CGFloat = 52
            let height: CGFloat = 44
            let total = texts.reduce(0, +) + gap * CGFloat(max(0, texts.count - 1))
            capsule.frame = CGRect(x: floor((bounds.width - total) / 2) - gap / 2, y: (bounds.height - height) / 2, width: total + gap, height: height)
            capsule.layer.cornerRadius = 0
            var x = gap / 2
            var centers: [CGFloat] = []
            for (button, text) in zip(buttons, texts) {
                // bounds and center: the word is scaled while switching.
                button.bounds = CGRect(x: 0, y: 0, width: text + gap, height: height - 6)
                button.center = CGPoint(x: x + text / 2, y: (height - 6) / 2)
                centers.append(x + text / 2)
                x += text + gap
            }
            let low = max(0, min(centers.count - 1, Int(progress.rounded(.down))))
            let high = min(centers.count - 1, low + 1)
            let t = progress - CGFloat(low)
            let center = centers.isEmpty ? 0 : centers[low] + (centers[high] - centers[low]) * t
            let line: CGFloat = 28
            marker.frame = CGRect(x: center - line / 2, y: height - 9, width: line, height: 4)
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
    /// Where a swipe may not start (the bar), in the pager's coordinates.
    var excluded: (() -> CGRect)?

    override func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
        if gesture === panGestureRecognizer, blocked?() == true { return false }
        if gesture === panGestureRecognizer, let area = excluded?(), !area.isNull {
            // Where the touch began: the pan's own location has moved on by now.
            let start = panGestureRecognizer.location(in: self).applying(CGAffineTransform(translationX: -panGestureRecognizer.translation(in: self).x,
                                                                                         y: -panGestureRecognizer.translation(in: self).y))
            if area.insetBy(dx: 0, dy: -8).contains(start) { return false }
        }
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
        // 2.88 (the owner: held and moved along the bar, the pages swapped): a swipe that
        // starts on the bar does not page.
        pager.excluded = { [weak self] in self.map { $0.bar.convert($0.bar.bounds, to: $0.pager) } ?? .null }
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
            // 2.88 (the owner: «as the bottom bar did»): a page not at its top goes up first;
            // at its top, one page back — and so on to the start, a tap at a time.
            if index == 0 { home.reselect() }
            if index == 1, let top = settings.topViewController {
                if let scroll = MinimalRootViewController.scrollView(in: top),
                   scroll.contentOffset.y > -scroll.adjustedContentInset.top + 1, !scroll.isSpringingToTop {
                    scroll.springToTop()
                } else if settings.viewControllers.count > 1 {
                    settings.popViewController(animated: true)
                }
            }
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

/// 2.85 (the owner on 2.83: «I asked for joined capsules instead of separate ones, not for
/// the original look back»): the release's groups, each one capsule.
/// «capsule» — a group is one round capsule (40 pt corners, far rounder than iOS's), its
/// rows taller and further in, their values on the right; «strip» — a group is one capsule
/// across, its items side by side in it, a sign over a short name.
enum TrialSettings {
    struct Item {
        let symbol: String
        let title: String
        let short: String
        let value: String
        let action: () -> Void
    }

    static func build(push: @escaping (UIViewController) -> Void, rebuild _: @escaping () -> Void) -> [FormSection] {
        let onOff: (Bool) -> String = { $0 ? L("вкл") : L("выкл") }
        let library = App.shared.library
        let subscriptions = library.subscriptions.filter { !$0.isStandalone }.count
        let theme = ["light": L("Светлая"), "dark": L("Тёмная")][Prefs.theme] ?? L("Системная")
        func item(_ symbol: String, _ title: String, _ short: String, _ value: String = "", _ make: @escaping () -> UIViewController) -> Item {
            Item(symbol: symbol, title: title, short: short, value: value) { push(make()) }
        }
        let groups: [[Item]] = [
            [item("paintpalette", L("Внешний вид"), L("Вид"), theme) { AppearanceViewController() }],
            [item("folder", L("Управление подписками"), L("Подписки"), subscriptions > 0 ? "\(subscriptions)" : "") { SubscriptionsViewController() },
             item("externaldrive.badge.icloud", L("Резервные копии"), L("Копии")) { BackupViewController() }],
            [item("wifi", L("Подключение"), L("Сеть")) { NetworkSettingsViewController(.connection) },
             item("shield.lefthalf.filled", L("Блокировка рекламы"), L("Реклама"), onOff(Prefs.adBlocking)) { AdBlockViewController() },
             item("network", "DNS", "DNS", DNSViewController.currentTitle) { DNSViewController() },
             item("arrow.triangle.branch", L("Правила"), L("Правила"), "\(Prefs.ruleGroups.count)") { RulesViewController() }],
            [item("doc.text.magnifyingglass", L("Журнал службы"), L("Журнал")) { ServiceLogViewController() },
             item("hand.raised", L("Конфиденциальность"), L("Данные")) { PrivacyViewController() },
             item("info.circle", L("О приложении"), L("О нас")) { AboutViewController() }],
        ]
        var sections: [FormSection]
        switch Trial.settings {
        case .strip:
            sections = groups.map { items in FormSection([.plain(height: TrialStrip.height) { TrialStrip(items) }]) }
        case .capsule, .off:
            sections = groups.map { items in
                FormSection([.plain(height: CGFloat(items.count) * TrialCapsuleGroup.rowHeight) { TrialCapsuleGroup(items) }])
            }
        }
        sections.append(FormSection([.plain(height: 24) {
            let label = UILabel(AboutViewController.version, font: Theme.font(12.5), color: .tertiaryLabel)
            label.textAlignment = .center
            return label
        }]))
        return sections
    }

    static func sign(_ symbol: String, size: CGFloat) -> UIImageView {
        let view = UIImageView(image: UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: size, weight: .medium)))
        view.tintColor = Theme.accentInk
        view.contentMode = .center
        return view
    }
}

/// «capsule»: a group as one round capsule; rows 56 pt, from 24 pt in, values on the right.
final class TrialCapsuleGroup: UIView {
    static let rowHeight: CGFloat = 56

    init(_ items: [TrialSettings.Item]) {
        super.init(frame: .zero)
        backgroundColor = FormViewController.cellColor
        layer.cornerRadius = min(40, CGFloat(items.count) * Self.rowHeight / 2)
        layer.cornerCurve = .continuous
        clipsToBounds = true
        var views: [UIView] = []
        for (index, item) in items.enumerated() {
            let control = TapControl()
            control.pressScale = 1
            control.ripple = true
            control.rippleCornerRadius = 0
            control.onTap = { Haptics.item(); item.action() }
            let sign = TrialSettings.sign(item.symbol, size: 16)
            sign.widthAnchor.constraint(equalToConstant: 26).isActive = true
            let name = UILabel(item.title, font: Theme.font(17))
            name.setContentCompressionResistancePriority(.required, for: .horizontal)
            let value = UILabel(item.value, font: Theme.font(17), color: .secondaryLabel)
            value.textAlignment = .right
            value.lineBreakMode = .byTruncatingMiddle
            let chevron = UIImageView(image: UIImage(systemName: "chevron.right", withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold)))
            chevron.tintColor = .tertiaryLabel
            chevron.setContentHuggingPriority(.required, for: .horizontal)
            let line = UIStackView(.horizontal, spacing: 12, alignment: .center, [sign, name, value, chevron])
            line.isUserInteractionEnabled = false
            control.addSubview(line)
            line.pin(to: control, insets: UIEdgeInsets(top: 0, left: 24, bottom: 0, right: 24))
            if index > 0 {
                let rule = UIView()
                rule.backgroundColor = .separator
                rule.isUserInteractionEnabled = false
                control.addSubview(rule)
                rule.translatesAutoresizingMaskIntoConstraints = false
                NSLayoutConstraint.activate([
                    rule.topAnchor.constraint(equalTo: control.topAnchor),
                    rule.leadingAnchor.constraint(equalTo: control.leadingAnchor, constant: 24 + 26 + 12),
                    rule.trailingAnchor.constraint(equalTo: control.trailingAnchor, constant: -24),
                    rule.heightAnchor.constraint(equalToConstant: 1 / UIScreen.main.scale),
                ])
            }
            control.isAccessibilityElement = true
            control.accessibilityLabel = item.value.isEmpty ? item.title : item.title + ", " + item.value
            control.accessibilityTraits = .button
            views.append(control)
        }
        let stack = UIStackView(.vertical, spacing: 0, alignment: .fill, views)
        stack.distribution = .fillEqually
        addSubview(stack)
        stack.pin(to: self, insets: .zero)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }
}

/// «strip»: a group as one capsule across; its items side by side, a sign over a short name,
/// thin lines between them.
final class TrialStrip: UIView {
    static let height: CGFloat = 72

    init(_ items: [TrialSettings.Item]) {
        super.init(frame: .zero)
        backgroundColor = FormViewController.cellColor
        layer.cornerRadius = Self.height / 2
        layer.cornerCurve = .continuous
        clipsToBounds = true
        var views: [UIView] = []
        for (index, item) in items.enumerated() {
            let control = TapControl()
            control.pressScale = 1
            control.ripple = true
            control.rippleCornerRadius = 0
            control.onTap = { Haptics.item(); item.action() }
            let sign = TrialSettings.sign(item.symbol, size: 19)
            let name = UILabel(items.count == 1 ? item.title : item.short, font: Theme.font(12.5, .medium), color: .secondaryLabel)
            name.textAlignment = .center
            name.adjustsFontSizeToFitWidth = true
            name.minimumScaleFactor = 0.8
            let column = UIStackView(.vertical, spacing: 5, alignment: .center, [sign, name])
            column.isUserInteractionEnabled = false
            control.addSubview(column)
            column.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                column.centerXAnchor.constraint(equalTo: control.centerXAnchor),
                column.centerYAnchor.constraint(equalTo: control.centerYAnchor),
                column.leadingAnchor.constraint(greaterThanOrEqualTo: control.leadingAnchor, constant: 4),
                column.trailingAnchor.constraint(lessThanOrEqualTo: control.trailingAnchor, constant: -4),
            ])
            if index > 0 {
                let rule = UIView()
                rule.backgroundColor = .separator
                rule.isUserInteractionEnabled = false
                control.addSubview(rule)
                rule.translatesAutoresizingMaskIntoConstraints = false
                NSLayoutConstraint.activate([
                    rule.leadingAnchor.constraint(equalTo: control.leadingAnchor),
                    rule.centerYAnchor.constraint(equalTo: control.centerYAnchor),
                    rule.heightAnchor.constraint(equalToConstant: 32),
                    rule.widthAnchor.constraint(equalToConstant: 1 / UIScreen.main.scale),
                ])
            }
            control.isAccessibilityElement = true
            control.accessibilityLabel = item.value.isEmpty ? item.title : item.title + ", " + item.value
            control.accessibilityTraits = .button
            views.append(control)
        }
        let stack = UIStackView(.horizontal, spacing: 0, alignment: .fill, views)
        stack.distribution = .fillEqually
        addSubview(stack)
        stack.pin(to: self, insets: UIEdgeInsets(top: 0, left: items.count > 1 ? 10 : 0, bottom: 0, right: items.count > 1 ? 10 : 0))
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }
}

#endif
