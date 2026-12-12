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
    enum Settings: String { case off, groups }

    static let barKey = "pt.lab.trial.bar"
    static let settingsKey = "pt.lab.trial.settings"
    static let cardRowsKey = "pt.lab.trial.cardRows"
    static let ringKey = "pt.lab.trial.ring"

    /// 2.81 (the owner on 2.80: the underline is perfect): it is what the lab starts with.
    static var bar: Bar { Bar(rawValue: UserDefaults.standard.string(forKey: barKey) ?? "") ?? .underline }
    static var settings: Settings { Settings(rawValue: UserDefaults.standard.string(forKey: settingsKey) ?? "") ?? .groups }
    /// The servers of an open subscription in its card's colour; the chosen one on the accent.
    static var cardRows: Bool { UserDefaults.standard.object(forKey: cardRowsKey) as? Bool ?? true }
    /// 2.81: the ring of used traffic in an open subscription's info (limited ones that report it).
    static var ring: Bool { UserDefaults.standard.object(forKey: ringKey) as? Bool ?? true }

    /// What the root is built from: a change builds the interface again.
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
                button.frame = CGRect(x: x - gap / 2, y: 0, width: text + gap, height: height - 6)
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

/// 2.83 (the owner on 2.82's pills: «the groups must stay whole; this is overloaded»): the
/// release's settings — the same groups and rows, no tiles, no values — each group one round
/// card (rounder than iOS's, the modern style's 26 pt) on the page's background.
enum TrialSettings {
    static let rowHeight: CGFloat = 52
    static let radius: CGFloat = 26

    static func build(push: @escaping (UIViewController) -> Void, rebuild _: @escaping () -> Void) -> [FormSection] {
        typealias Row = TrialGroup.Row
        func row(_ symbol: String, _ title: String, _ make: @escaping () -> UIViewController) -> Row {
            Row(symbol: symbol, title: title) { push(make()) }
        }
        let groups: [[Row]] = [
            [row("paintpalette", L("Внешний вид")) { AppearanceViewController() }],
            [row("folder", L("Управление подписками")) { SubscriptionsViewController() },
             row("externaldrive.badge.icloud", L("Резервные копии")) { BackupViewController() }],
            [row("wifi", L("Подключение")) { NetworkSettingsViewController(.connection) },
             row("shield.lefthalf.filled", L("Блокировка рекламы")) { AdBlockViewController() },
             row("network", "DNS") { DNSViewController() },
             row("arrow.triangle.branch", L("Правила")) { RulesViewController() }],
            [row("doc.text.magnifyingglass", L("Журнал службы")) { ServiceLogViewController() },
             row("hand.raised", L("Конфиденциальность")) { PrivacyViewController() },
             row("info.circle", L("О приложении")) { AboutViewController() }],
        ]
        var sections = groups.map { rows in
            FormSection([.plain(height: CGFloat(rows.count) * rowHeight) { TrialGroup(rows) }])
        }
        sections.append(FormSection([.plain(height: 24) {
            let label = UILabel(AboutViewController.version, font: Theme.font(12.5), color: .tertiaryLabel)
            label.textAlignment = .center
            return label
        }]))
        return sections
    }
}

/// One group of the settings: its rows in one round card, thin lines between them from the
/// text on (as iOS's), a chevron on each.
final class TrialGroup: UIView {
    struct Row {
        let symbol: String
        let title: String
        let action: () -> Void
    }

    init(_ rows: [Row]) {
        super.init(frame: .zero)
        backgroundColor = FormViewController.cellColor
        layer.cornerRadius = TrialSettings.radius
        layer.cornerCurve = .continuous
        clipsToBounds = true
        var views: [UIView] = []
        for (index, row) in rows.enumerated() {
            let control = TapControl()
            control.pressScale = 1
            control.ripple = true
            control.rippleCornerRadius = 0
            control.onTap = { Haptics.item(); row.action() }
            let sign = UIImageView(image: UIImage(systemName: row.symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 16, weight: .medium)))
            sign.tintColor = Theme.accentInk
            sign.contentMode = .center
            sign.widthAnchor.constraint(equalToConstant: 26).isActive = true
            let name = UILabel(row.title, font: Theme.font(17))
            let chevron = UIImageView(image: UIImage(systemName: "chevron.right", withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold)))
            chevron.tintColor = .tertiaryLabel
            chevron.setContentHuggingPriority(.required, for: .horizontal)
            let line = UIStackView(.horizontal, spacing: 14, alignment: .center, [sign, name, chevron])
            line.isUserInteractionEnabled = false
            control.addSubview(line)
            line.pin(to: control, insets: UIEdgeInsets(top: 0, left: 18, bottom: 0, right: 18))
            if index > 0 {
                let rule = UIView()
                rule.backgroundColor = .separator
                rule.isUserInteractionEnabled = false
                control.addSubview(rule)
                rule.translatesAutoresizingMaskIntoConstraints = false
                NSLayoutConstraint.activate([
                    rule.topAnchor.constraint(equalTo: control.topAnchor),
                    rule.leadingAnchor.constraint(equalTo: control.leadingAnchor, constant: 18 + 26 + 14),
                    rule.trailingAnchor.constraint(equalTo: control.trailingAnchor),
                    rule.heightAnchor.constraint(equalToConstant: 1 / UIScreen.main.scale),
                ])
            }
            control.isAccessibilityElement = true
            control.accessibilityLabel = row.title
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

#endif
