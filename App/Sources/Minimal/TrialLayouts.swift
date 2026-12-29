import TunnelCore
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// PTLab 2.78–2.79 (the owner, 12.12): trial layouts of the modern style; each had its
/// own switch in the lab menu until it was chosen. 2.79 (the owner's verdict on 2.78): the flat lists of the
/// servers and the settings are gone — the app's rounded rows stay; what is kept is the
/// bar of words (Home and Settings only, rounder, at the app's sizes), the servers of an
/// open subscription in the colour of its card with the chosen one on the accent, and the
/// traffic ring on the subscription. The classic style sees none of it.
enum Trial {
    /// A bar of words at the top in place of the tab bar: «Главная · Настройки».
    enum Bar: String { case off, pill, underline }
    /// The settings root (2.80: on the app's rounded rows).
    /// 2.89 (the owner chose mock-ups 2, 3, 4 and 5 of 12.12): each group one capsule —
    /// «icons» coloured round signs, the value under the name; «mosaic» the group's items as
    /// cells of one rounded shape; «switches» the theme and ad blocking right in the capsules;
    /// «labelled» the group's name inside its capsule, signs in soft squares.
    enum Settings: String { case off, icons, mosaic, switches, labelled }

    static let barKey = "pt.lab.trial.bar"
    static let settingsKey = "pt.lab.trial.settings"
    static let cardRowsKey = "pt.lab.trial.cardRows"
    static let ringKey = "pt.lab.trial.ring"

    /// 2.81 (the owner on 2.80: the underline is perfect): it is what the lab starts with.
    /// 4.0 (the owner's choice of 13.12): the app has the underline, mock-up 5 of the settings,
    /// the «strip» server panel and spring «а».
    /// 5.0 (the owner, 27.12: all there is in PTLab goes into the beta): what is chosen here is the look of
    /// both, PTLab and the app. No `#if LAB` for it: only something still to be chosen may have one.
    static var bar: Bar { .underline }
    static var settings: Settings { .labelled }
    /// PTLab 3.41: «Подключение», «Правила», «Управление подписками» and «Конфиденциальность» by the owner's mock-up
    /// (27.12), in the modern style only: the classic one keeps its own settings and the rules' page as it was.
    /// 5.0 beta 6 (the owner, 29.12: «птл 3.42 … переносить в птб б6»): both, PTLab and the app.
    static var pages: Bool { Prefs.style == .minimal }
    /// The servers of an open subscription in its card's colour; the chosen one on the accent.
    static var cardRows: Bool { true }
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
            // 2.89 (the owner: «a little quicker, the very least»): 0.52 → 0.47.
            case .soft, .calm: return 0.47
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
    static var closeSpring: CloseSpring { .soft }

    /// 2.90 (the owner chose server panel mock-ups 1 and 2 of 13.12; 2.92: 1 and 4): «strip» — a
    /// closed subscription shows its servers' count and best ping, a coloured edge along the
    /// card and a thin traffic bar; «tinted» — each subscription's card in a soft colour of its
    /// own, its server count as a figure, the chosen server filled with the colour.
    enum Servers: String, CaseIterable { case off, strip, tinted }
    static let serversKey = "pt.lab.trial.servers"
    /// PTLab 3.20 (the owner chose mock-ups А, Б, В of 14.12, «settings and info stuff»):
    /// the rows of the settings pages and the info sheets. «off» — as the classic style has them;
    /// «cards» (А) — signed cards, a coloured sign per row, descriptions under «?»;
    /// «single» (Б) — one item, one card, its description under it, the info as a hero card;
    /// «summary» (В) — the page's switches as pills on top, the info as tiles.
    enum Forms: String, CaseIterable { case off, cards, single, summary }
    static let formsKey = "pt.lab.trial.forms"

    /// PTLab 3.22 (the owner, 14.12: «all four variants» of the mock-up of the inner pages):
    /// the settings' inner pages and the edit pages, on look А. 1 «cards» — signed cards,
    /// each subscription's actions in its card; 2 «compact» — one line a subscription, sorting
    /// in segments, fields' names above their values; 3 «big» — big cards, the group's name
    /// and sign inside its card, actions as pills; 4 «dock» — the main actions in a glass bar
    /// at the bottom, the rarer groups folded under «Ещё».
    enum Inner: String, CaseIterable { case cards, compact, big, dock }
    static let innerKey = "pt.lab.trial.inner"
    /// The variant in the modern style; nil — the classic one.
    static var innerOn: Inner? { forms == .cards ? inner : nil }
    static var inner: Inner {
        // PTLab 3.23 (the owner chose 1 «cards» for «Управление подписками», 14.12): no
        // switch any more.
        .cards
    }
    /// PTLab 3.22 (the owner chose А, 14.12): no switch any more. 5.0: in the app too.
    static var forms: Forms { Prefs.style == .minimal ? .cards : .off }
    /// Read on every frame of the list's layout (`headerHeight`).
    static var servers: Servers { .strip }

    /// PTLab 3.43 (the owner, 29.12): «Автовыбор» in the servers' panel, on Home and in the settings. In PTLab only, until
    /// its look is chosen; the classic style keeps its own.
    static var auto: Bool {
        #if LAB
        return Prefs.style == .minimal
        #else
        return false
        #endif
    }

    /// Where it stands in the panel: a card over the subscriptions, chosen as a server is; that card with a switch;
    /// a button in the panel's head.
    enum AutoPanel: String, CaseIterable { case card, toggle, button }
    static let autoPanelKey = "pt.lab.trial.autoPanel"
    static var autoPanel: AutoPanel { UserDefaults.standard.string(forKey: autoPanelKey).flatMap(AutoPanel.init(rawValue:)) ?? .card }

    /// How Home says that the server was chosen by itself: a small sign beside its name; a line of its own under it.
    enum AutoHome: String, CaseIterable { case sign, line }
    static let autoHomeKey = "pt.lab.trial.autoHome"
    static var autoHome: AutoHome { UserDefaults.standard.string(forKey: autoHomeKey).flatMap(AutoHome.init(rawValue:)) ?? .sign }

    /// Whether its page in the settings has the switch too, or it is turned on in the panel only.
    static let autoSwitchKey = "pt.lab.trial.autoSwitch"
    static var autoSwitch: Bool { UserDefaults.standard.bool(forKey: autoSwitchKey) }

    /// A subscription's own colour (the «strip» edge and bar, the «tinted» card).
    static func tint(_ id: Int64) -> UIColor {
        let colors: [UIColor] = [.systemBlue, .systemGreen, .systemOrange, .systemPurple, .systemPink, .systemTeal, .systemIndigo]
        return colors[Int(UInt64(bitPattern: id) % UInt64(colors.count))]
    }

    static var signature: String { "\(bar.rawValue)|\(settings.rawValue)|\(cardRows)|\(ring)|\(autoPanel.rawValue)" }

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
    /// The words' centres in the bar's coordinates (for the finger along it).
    private(set) var wordCenters: [CGFloat] = []

    /// 2.93 (the owner: on a tap or a hold the line should be «alive»): while the bar moves
    /// the pages itself, the line runs on a spring of its own behind its place — it lags
    /// and stretches on a quick move and swings back. PTLab 3.0: a page swiped by hand too.
    var lively = false {
        didSet {
            guard lively != oldValue else { return }
            if lively { startLine() }
        }
    }
    private var lineX: CGFloat = 0
    private var lineVelocity: CGFloat = 0
    private var lineTarget: CGFloat = 0
    private var lineLink: CADisplayLink?

    private func startLine() {
        guard lineLink == nil else { return }
        let link = CADisplayLink(target: self, selector: #selector(lineStep(_:)))
        if #available(iOS 15.0, *) { link.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120) }
        link.add(to: .main, forMode: .common)
        lineLink = link
    }

    @objc private func lineStep(_ link: CADisplayLink) {
        let dt = CGFloat(min(1 / 30, max(1 / 240, link.targetTimestamp - link.timestamp)))
        // Underdamped: a little swing past the word and back.
        let omega = 2 * CGFloat.pi / 0.32
        let damping: CGFloat = 0.62
        let accel = omega * omega * (lineTarget - lineX) - 2 * damping * omega * lineVelocity
        lineVelocity += accel * dt
        lineX += lineVelocity * dt
        if !lively, abs(lineTarget - lineX) < 0.3, abs(lineVelocity) < 6 {
            lineX = lineTarget
            lineVelocity = 0
            link.invalidate()
            lineLink = nil
        }
        placeLine()
    }

    private func placeLine() {
        guard look != .pill else { return }
        let height: CGFloat = 44
        // Stretched along its way by its speed, up to half again its length.
        let line: CGFloat = 28 + min(16, abs(lineVelocity) * 0.018)
        marker.frame = CGRect(x: lineX - line / 2, y: height - 9, width: line, height: 4)
    }

    /// 2.89 (the owner: held and moved along the bar, it should move between the pages):
    /// the page fraction under a finger at `x` — between two words' centres, the share of
    /// the way from one to the other.
    func progress(at x: CGFloat) -> CGFloat {
        guard wordCenters.count > 1 else { return 0 }
        if x <= wordCenters[0] { return 0 }
        for index in 0..<(wordCenters.count - 1) {
            let a = wordCenters[index], b = wordCenters[index + 1]
            if x <= b { return CGFloat(index) + (x - a) / max(1, b - a) }
        }
        return CGFloat(wordCenters.count - 1)
    }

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
        // 4.0.1 (the owner: the line should be black on light and white on dark; on some
        // backgrounds the other word could not be read): both from the colour right under
        // the bar — black or white, whichever reads on it; the chosen word keeps the accent
        // unless that barely shows there.
        let behind = behindColor ?? Theme.background.resolvedColor(with: traitCollection)
        let ink = Theme.isLight(behind) ? UIColor(white: 0.08, alpha: 1) : UIColor.white
        // PTLab 3.0 (the owner): the colour chosen in «Цвета» → «Цвет верхней панели»
        // for the chosen word and its line; none — black or white by the background.
        let dark = traitCollection.userInterfaceStyle == .dark
        let on = UIColor(hex: Prefs.topBarHex(dark: dark)) ?? ink
        let off = ink.withAlphaComponent(0.5)
        if look != .pill, marker.backgroundColor != on { marker.backgroundColor = on }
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
        refreshBehind()
    }

    /// The background's colour under the bar (the owner's colours where they are on).
    private var behindColor: UIColor?
    private var behindY: CGFloat = -1

    func refreshBehind() {
        guard let window else { return }
        let y = convert(CGPoint(x: bounds.midX, y: bounds.midY), to: nil).y / max(1, window.bounds.height)
        behindY = y
        behindColor = Wallpaper.color(at: CGPoint(x: 0.5, y: y), traits: traitCollection)
            ?? Theme.background.resolvedColor(with: traitCollection)
        recolor()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        refreshBehind()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if let window, abs(convert(CGPoint(x: bounds.midX, y: bounds.midY), to: nil).y / max(1, window.bounds.height) - behindY) > 0.001 { refreshBehind() }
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
            wordCenters = frames.map { capsule.frame.minX + $0.midX }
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
            wordCenters = centers.map { capsule.frame.minX + $0 }
            let low = max(0, min(centers.count - 1, Int(progress.rounded(.down))))
            let high = min(centers.count - 1, low + 1)
            let t = progress - CGFloat(low)
            let center = centers.isEmpty ? 0 : centers[low] + (centers[high] - centers[low]) * t
            lineTarget = center
            if lineLink == nil { lineX = center; lineVelocity = 0 }
            marker.layer.cornerRadius = 2
            placeLine()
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
        // PTLab 3.1 (the owner: swiped between Home and the settings and at once up or down,
        // the page went only sideways until the move had ended): caught between two pages,
        // a finger going up or down is the page's own — the pages go on to the nearer one.
        if gesture === panGestureRecognizer, bounds.width > 0 {
            let place = contentOffset.x / bounds.width
            let velocity = panGestureRecognizer.velocity(in: self)
            if abs(place - place.rounded()) > 0.002, abs(velocity.y) > abs(velocity.x) {
                setContentOffset(CGPoint(x: place.rounded() * bounds.width, y: 0), animated: true)
                return false
            }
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

    /// 4.0.1 (the owner): Home's background behind both pages, still as the pages move.
    private var wallpaper: UIImageView?
    /// PTLab 3.0 (the owner: back from a settings page to the settings, the screen was dark
    /// and then lightened, as it once was from the log to analytics): iOS dims the page
    /// under the one leaving; ours has no dimming.
    private var settingsBack: BackSwipe?

    override func viewDidLoad() {
        super.viewDidLoad()
        home.sharedBackdrop = true
        settings.view.backgroundColor = .clear
        settingsBack = BackSwipe.install(on: settings, delegate: true)
        Wallpaper.apply(to: view, holder: &wallpaper)
        pager.backgroundColor = .clear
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
            // PTLab 3.40 (the owner's log: a panel that opened, or closed, held up everything): iOS went over each view
            // of the pages under it to turn what is in the accent grey. Nothing of theirs does so now.
            controller.view.tintAdjustmentMode = .normal
        }
        bar.tintAdjustmentMode = .normal
        bar.onSelect = { [weak self] index in self?.go(to: index) }
        // 2.89 (the owner): held and moved along the bar, the finger carries the pages —
        // from any page, Home included (its own pages take every swipe below the bar).
        // 2.91 (the owner): held — a tick and the bar goes to the place under the finger at
        // once, before any move; then it follows the finger.
        let scrub = UILongPressGestureRecognizer(target: self, action: #selector(scrubbed(_:)))
        scrub.minimumPressDuration = 0.18
        scrub.allowableMovement = .greatestFiniteMagnitude
        bar.addGestureRecognizer(scrub)
        view.addSubview(bar)
        Prefs.appearanceChanged.observe(self) { [weak self] in
            guard let self else { return }
            Wallpaper.apply(to: self.view, holder: &self.wallpaper)
            self.bar.refreshBehind()
        }
    }

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        if previous?.userInterfaceStyle != traitCollection.userInterfaceStyle { Wallpaper.apply(to: view, holder: &wallpaper) }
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
        if !pager.isDragging, !pager.isDecelerating, glideLink == nil {
            pager.contentOffset.x = CGFloat(page) * width
        }
        view.bringSubviewToFront(bar)
    }

    #if LAB
    /// For the film (`LabFilm`).
    func labShow(_ index: Int) { go(to: index) }
    #endif

    private func go(to index: Int) {
        Haptics.click()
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
        glide(to: CGFloat(index), settling: true)
    }

    // MARK: The bar's glide

    /// 2.91 (the owner: the line went «too sharp and quick»): the pages follow a soft,
    /// critically damped spring towards where the finger or the tap points.
    private var glideLink: CADisplayLink?
    private var glideValue: CGFloat = 0
    private var glideVelocity: CGFloat = 0
    private var glideTarget: CGFloat = 0
    private var glideSettling = false
    private var heldWord = 0
    private var lastHold: (x: CGFloat, time: CFTimeInterval)?
    private var holdSpeed: CGFloat = 0

    private func glide(to target: CGFloat, settling: Bool) {
        let width = pager.bounds.width
        guard width > 0 else { return }
        glideTarget = max(0, min(CGFloat(pages.count - 1), target))
        glideSettling = settling
        if glideLink == nil {
            glideValue = pager.contentOffset.x / width
            glideVelocity = 0
            let link = CADisplayLink(target: self, selector: #selector(glideStep(_:)))
            // 2.93 (the owner: «as if in 60 Hz»): a display link runs at 60 unless asked.
            if #available(iOS 15.0, *) { link.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120) }
            link.add(to: .main, forMode: .common)
            glideLink = link
        }
        bar.lively = true
    }

    private func stopGlide() {
        glideLink?.invalidate()
        glideLink = nil
        bar.lively = false
    }

    @objc private func glideStep(_ link: CADisplayLink) {
        let width = pager.bounds.width
        guard width > 0 else { stopGlide(); return }
        let dt = CGFloat(min(1 / 30, max(1 / 240, link.targetTimestamp - link.timestamp)))
        // 2.93 (the owner: too slow): 0.28 s to a word, quicker after the finger (0.16 s);
        // critically damped — the pages arrive without a swing (the line swings on its own).
        let omega = 2 * CGFloat.pi / (glideSettling ? 0.28 : 0.16)
        let accel = omega * omega * (glideTarget - glideValue) - 2 * omega * glideVelocity
        glideVelocity += accel * dt
        glideValue += glideVelocity * dt
        if glideSettling, abs(glideTarget - glideValue) < 0.0015, abs(glideVelocity) < 0.02 {
            glideValue = glideTarget
            pager.contentOffset.x = glideValue * width
            stopGlide()
            settle()
            return
        }
        pager.contentOffset.x = max(0, min(CGFloat(pages.count - 1), glideValue)) * width
    }

    @objc private func scrubbed(_ gesture: UILongPressGestureRecognizer) {
        let width = pager.bounds.width
        guard width > 0 else { return }
        let x = gesture.location(in: bar).x
        let fraction = bar.progress(at: x)
        switch gesture.state {
        case .began:
            Haptics.click()
            heldWord = Int(fraction.rounded())
            lastHold = (x, CACurrentMediaTime())
            holdSpeed = 0
            glide(to: fraction, settling: false)
        case .changed:
            let now = CACurrentMediaTime()
            if let last = lastHold, now - last.time > 0.001 { holdSpeed = (x - last.x) / CGFloat(now - last.time) }
            lastHold = (x, now)
            // A tick as the finger passes onto the other word.
            let word = Int(fraction.rounded())
            if word != heldWord { heldWord = word; Haptics.click() }
            glide(to: fraction, settling: false)
        case .ended, .cancelled, .failed:
            // A flick decides by its direction; a slow release by the nearer word.
            var target = fraction.rounded()
            if abs(holdSpeed) > 300 { target = holdSpeed > 0 ? fraction.rounded(.up) : fraction.rounded(.down) }
            let index = max(0, min(pages.count - 1, Int(target)))
            page = index
            lastHold = nil
            glide(to: CGFloat(index), settling: true)
        default:
            break
        }
    }

    // PTLab 3.0 (the owner: the same «alive» line when the page itself is swiped): the
    // line's spring runs while a finger drags the pages and while they coast after it.
    func scrollViewWillBeginDragging(_: UIScrollView) {
        stopGlide()
        bar.lively = true
    }

    func scrollViewDidEndDragging(_: UIScrollView, willDecelerate decelerate: Bool) {
        if !decelerate, glideLink == nil { bar.lively = false }
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard scrollView.bounds.width > 0 else { return }
        bar.setProgress(scrollView.contentOffset.x / scrollView.bounds.width)
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        if glideLink == nil { bar.lively = false }
        settle()
    }
    func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) {
        if glideLink == nil { bar.lively = false }
        settle()
    }

    private func settle() {
        guard pager.bounds.width > 0 else { return }
        page = Int((pager.contentOffset.x / pager.bounds.width).rounded())
        setNeedsStatusBarAppearanceUpdate()
        if page == 0 { ServersPanel.shared.wake() }
    }
}

// MARK: - Settings

/// 2.85 (the owner on 2.83: «I asked for joined capsules instead of separate ones, not for
/// the original look back»): the release's groups, each one capsule.
/// «capsule» — a group is one round capsule (40 pt corners, far rounder than iOS's), its
/// rows taller and further in, their values on the right; «strip» — a group is one capsule
/// across, its items side by side in it, a sign over a short name.
enum TrialSettings {
    enum Kind {
        case push
        /// A switch in the row (the «switches» look).
        case toggle(get: () -> Bool, set: (Bool) -> Void)
        /// The theme chosen right in the capsule (the «switches» look).
        case themes
        /// PTLab 3.23: the row does the thing itself (the backups): no page, no chevron.
        case action
    }

    struct Item {
        let symbol: String
        let title: String
        let short: String
        let value: String
        let tint: UIColor
        var kind: Kind = .push
        let action: () -> Void
    }

    static func build(push: @escaping (UIViewController) -> Void, host: @escaping () -> UIViewController?, rebuild: @escaping () -> Void) -> [FormSection] {
        let onOff: (Bool) -> String = { $0 ? L("вкл") : L("выкл") }
        let library = App.shared.library
        let subscriptions = library.subscriptions.filter { !$0.isStandalone }.count
        let theme = ["light": L("Светлая"), "dark": L("Тёмная")][Prefs.theme] ?? L("Системная")
        let look = Trial.settings
        func item(_ symbol: String, _ title: String, _ short: String, _ value: String = "", _ tint: UIColor, _ make: @escaping () -> UIViewController) -> Item {
            Item(symbol: symbol, title: title, short: short, value: value, tint: tint) { push(make()) }
        }
        var appearance = item("paintpalette", L("Внешний вид"), L("Вид"), theme, .systemPurple) { LookViewController() }
        var ads = item("shield.lefthalf.filled", L("Блокировка рекламы"), L("Реклама"), onOff(Prefs.adBlocking), .systemRed) { AdBlockViewController() }
        if look == .switches {
            appearance.kind = .themes
            ads.kind = .toggle(get: { Prefs.adBlocking }, set: { on in
                Prefs.adBlocking = on
                App.shared.networkSettingsChanged()
            })
        }
        let groups: [(String, [Item])] = [
            (L("Оформление"), [appearance]),
            // PTLab 3.43 (the owner, 29.12): «Автовыбор сервера» beside the subscriptions; by the approved mock-up the group is «Серверы» then.
            (Trial.auto ? L("Серверы") : L("Данные"), [
                item("folder", L("Управление подписками"), L("Подписки"), subscriptions > 0 ? "\(subscriptions)" : "", .systemBlue) { SubscriptionsViewController() },
            ] + (Trial.auto ? [item("shuffle", L("Автовыбор сервера"), L("Автовыбор"), onOff(App.shared.auto.isOn), .systemTeal) { AutoSelectViewController() }] : [])),
            (L("Соединение"), [
                item("wifi", L("Подключение"), L("Сеть"), "", .systemGreen) { NetworkSettingsViewController() },
                ads,
                item("network", "DNS", "DNS", DNSViewController.currentTitle, .systemIndigo) { DNSViewController() },
                item("arrow.triangle.branch", L("Правила"), L("Правила"), "\(Prefs.ruleGroups.count)", .systemOrange) { RulesViewController() },
            ]),
            // PTLab 3.23 (the owner, 14.12: a page for two buttons is too little): the backups
            // are a group of their own under «Соединение», its two rows the actions themselves.
            (L("Резервные копии"), [
                Item(symbol: "square.and.arrow.up", title: L("Сохранить копию в Файлы"), short: L("Сохранить"), value: "", tint: .systemCyan, kind: .action) {
                    if let host = host() { BackupViewController.export(from: host) }
                },
                Item(symbol: "square.and.arrow.down", title: L("Восстановить из файла"), short: L("Восстановить"), value: "", tint: .systemTeal, kind: .action) {
                    if let host = host() { BackupViewController.restore(from: host) }
                },
            ]),
            (L("Прочее"), [
                item("doc.text.magnifyingglass", L("Журнал службы"), L("Журнал"), "", .systemGray) { ServiceLogViewController() },
                item("hand.raised", L("Конфиденциальность"), L("Приватность"), "", .systemTeal) { PrivacyViewController() },
                item("info.circle", L("О приложении"), L("О нас"), "", .systemBrown) { AboutViewController() },
            ]),
        ]
        var sections: [FormSection] = groups.map { name, items in
            switch look {
            case .mosaic:
                return FormSection([.plain(height: TrialMosaic.height(items.count)) { TrialMosaic(items) }])
            default:
                let style: TrialGroup.Style = look == .labelled ? .labelled : look == .switches ? .switches : .icons
                return FormSection([.plain(height: TrialGroup.height(items, style: style)) { TrialGroup(items, style: style, title: name) }])
            }
        }
        _ = rebuild
        sections.append(FormSection([.plain(height: 24) {
            let label = UILabel(AboutViewController.version, font: Theme.font(12.5), color: .tertiaryLabel)
            label.textAlignment = .center
            return label
        }]))
        return sections
    }

    static func sign(_ symbol: String, size: CGFloat, tint: UIColor = Theme.accentInk) -> UIImageView {
        let view = UIImageView(image: UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: size, weight: .medium)))
        view.tintColor = tint
        view.contentMode = .center
        return view
    }

    static func chevron() -> UIImageView {
        let view = UIImageView(image: UIImage(systemName: "chevron.right", withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold)))
        view.tintColor = .tertiaryLabel
        view.setContentHuggingPriority(.required, for: .horizontal)
        return view
    }

    static func box(_ size: CGFloat, _ view: UIView) -> UIView {
        view.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([view.widthAnchor.constraint(equalToConstant: size), view.heightAnchor.constraint(equalToConstant: size)])
        return view
    }

    /// A pressable row: the content laid in, the tap pushing the item's page.
    static func pressable(_ item: Item, _ content: UIView, insets: UIEdgeInsets, tappable: Bool = true) -> UIView {
        let control = TapControl()
        control.pressScale = 1
        control.ripple = tappable
        control.rippleCornerRadius = 0
        if tappable { control.onTap = { Haptics.item(); item.action() } }
        control.addSubview(content)
        content.pin(to: control, insets: insets)
        control.isAccessibilityElement = tappable
        control.accessibilityLabel = item.value.isEmpty ? item.title : item.title + ", " + item.value
        control.accessibilityTraits = .button
        return control
    }
}

/// «icons», «switches», «labelled»: a group as one capsule, no lines between its rows.
final class TrialGroup: UIView {
    enum Style { case icons, switches, labelled }

    static func rowHeight(_ style: Style) -> CGFloat {
        switch style {
        case .icons: return 56
        case .switches: return 52
        case .labelled: return 50
        }
    }

    static func height(_ items: [TrialSettings.Item], style: Style) -> CGFloat {
        var total: CGFloat = 12
        if style == .labelled { total += 26 }
        for item in items {
            if case .themes = item.kind { total += 52 + 48 } else { total += rowHeight(style) }
        }
        return total
    }

    /// PTLab 2.97 (the owner: the capsules «cut the eye» — too sharp a colour on light, too
    /// dark on dark): a soft veil of the page under them instead of a solid grey — white
    /// over Home's colours, a whisper of grey or white on a plain page — and a hairline edge
    /// so a capsule still shows where the colours run to white.
    static let fill = UIColor { traits in
        let dark = traits.userInterfaceStyle == .dark
        // 2.99 (the owner: dark is right; light still too sharp): light is a thinner veil.
        if Wallpaper.active(traits) { return dark ? UIColor(white: 1, alpha: 0.1) : UIColor(white: 1, alpha: 0.3) }
        return dark ? UIColor(white: 1, alpha: 0.075) : UIColor(white: 0, alpha: 0.035)
    }
    static let edge = UIColor { traits in
        // 2.99: in light a soft white rim, not a dark line — the capsule's edge as glass.
        UIColor(white: 1, alpha: traits.userInterfaceStyle == .dark ? 0.07 : 0.5)
    }

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        layer.borderColor = Self.edge.resolvedColor(with: traitCollection).cgColor
    }

    init(_ items: [TrialSettings.Item], style: Style, title: String) {
        super.init(frame: .zero)
        backgroundColor = Self.fill
        layer.borderWidth = 1 / UIScreen.main.scale
        layer.borderColor = Self.edge.resolvedColor(with: traitCollection).cgColor
        layer.cornerRadius = min(30, Self.height(items, style: style) / 2)
        layer.cornerCurve = .continuous
        clipsToBounds = true
        var views: [UIView] = []
        if style == .labelled {
            let label = UILabel(title.uppercased(), font: Theme.font(12, .semibold), color: .secondaryLabel)
            let holder = UIView()
            holder.addSubview(label)
            label.pin(to: holder, insets: UIEdgeInsets(top: 8, left: 20, bottom: 0, right: 20))
            holder.heightAnchor.constraint(equalToConstant: 26).isActive = true
            views.append(holder)
        }
        for item in items {
            views.append(contentsOf: Self.row(item, style: style))
        }
        let stack = UIStackView(.vertical, spacing: 0, alignment: .fill, views)
        addSubview(stack)
        stack.pin(to: self, insets: UIEdgeInsets(top: 6, left: 0, bottom: 6, right: 0))
        // PTLab 3.5 (the owner: the wave from the finger ran over an invisible rectangle, the
        // row's, cut straight inside the round capsule): it runs over the whole capsule,
        // round like it.
        for case let control as TapControl in views where control.ripple {
            // PTLab 3.24 (the owner, 14.12: the wave within the row it answers, as a rounded
            // plate of its own, like a server's on Home — not over the whole group).
            control.rippleArea = { [weak control] in
                guard let control else { return (.zero, 0) }
                let plate = control.bounds.insetBy(dx: 6, dy: 2)
                return (plate, min(18, plate.height / 2))
            }
        }
    }

    private static func row(_ item: TrialSettings.Item, style: Style) -> [UIView] {
        let name = UILabel(item.title, font: Theme.font(17))
        name.setContentCompressionResistancePriority(.required, for: .horizontal)
        let value = UILabel(item.value, font: Theme.font(style == .icons ? 13 : 17), color: .secondaryLabel)
        value.lineBreakMode = .byTruncatingMiddle
        var parts: [UIView]
        switch style {
        case .icons:
            let circle = UIView()
            circle.backgroundColor = item.tint
            circle.layer.cornerRadius = 17
            let glyph = TrialSettings.sign(item.symbol, size: 15, tint: .white)
            circle.addSubview(glyph)
            glyph.pin(to: circle, insets: .zero)
            let texts = UIStackView(.vertical, spacing: 1, alignment: .leading, item.value.isEmpty ? [name] : [name, value])
            parts = [TrialSettings.box(34, circle), texts, UIView(), TrialSettings.chevron()]
        case .labelled:
            let square = UIView()
            square.backgroundColor = item.tint.withAlphaComponent(0.14)
            square.layer.cornerRadius = 9
            square.layer.cornerCurve = .continuous
            let glyph = TrialSettings.sign(item.symbol, size: 15, tint: item.tint)
            square.addSubview(glyph)
            glyph.pin(to: square, insets: .zero)
            value.textAlignment = .right
            if case .action = item.kind {
                parts = [TrialSettings.box(32, square), name, value]
            } else {
                parts = [TrialSettings.box(32, square), name, value, TrialSettings.chevron()]
            }
        case .switches:
            let sign = TrialSettings.box(26, TrialSettings.sign(item.symbol, size: 16))
            value.textAlignment = .right
            switch item.kind {
            case let .toggle(get, set):
                let toggle = UISwitch()
                toggle.isOn = get()
                toggle.onTintColor = Theme.accent
                toggle.addAction(UIAction { [weak toggle] _ in Haptics.item(); set(toggle?.isOn ?? false) }, for: .valueChanged)
                let line = UIStackView(.horizontal, spacing: 12, alignment: .center, [sign, name, UIView(), toggle])
                let holder = TrialSettings.pressable(item, line, insets: UIEdgeInsets(top: 0, left: 20, bottom: 0, right: 20), tappable: false)
                holder.heightAnchor.constraint(equalToConstant: rowHeight(style)).isActive = true
                return [holder]
            case .themes:
                let line = UIStackView(.horizontal, spacing: 12, alignment: .center, [sign, name, UIView()])
                line.isUserInteractionEnabled = false
                let head = UIView()
                head.addSubview(line)
                line.pin(to: head, insets: UIEdgeInsets(top: 0, left: 20, bottom: 0, right: 20))
                head.heightAnchor.constraint(equalToConstant: 52).isActive = true
                let options = [("light", L("Светлая")), ("dark", L("Тёмная")), ("system", L("Системная"))]
                let picker = UISegmentedControl(items: options.map(\.1))
                picker.selectedSegmentIndex = options.firstIndex { $0.0 == Prefs.theme } ?? 2
                picker.addAction(UIAction { [weak picker] _ in
                    Haptics.item()
                    Prefs.theme = options[max(0, picker?.selectedSegmentIndex ?? 2)].0
                }, for: .valueChanged)
                let holder = UIView()
                holder.addSubview(picker)
                picker.pin(to: holder, insets: UIEdgeInsets(top: 0, left: 14, bottom: 12, right: 14))
                holder.heightAnchor.constraint(equalToConstant: 48).isActive = true
                return [head, holder]
            case .push, .action:
                parts = [sign, name, value, TrialSettings.chevron()]
            }
        }
        let line = UIStackView(.horizontal, spacing: 12, alignment: .center, parts)
        line.isUserInteractionEnabled = false
        let control = TrialSettings.pressable(item, line, insets: UIEdgeInsets(top: 0, left: style == .icons ? 14 : 18, bottom: 0, right: 20))
        control.heightAnchor.constraint(equalToConstant: rowHeight(style)).isActive = true
        return [control]
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }
}

/// «mosaic»: a group as one rounded shape, its items cells inside it, 3 pt apart — one
/// across; two or three side by side; four as a square.
final class TrialMosaic: UIView {
    static let gap: CGFloat = 3
    static let cell: CGFloat = 86
    static let single: CGFloat = 58

    static func height(_ count: Int) -> CGFloat {
        switch count {
        case 1: return single
        case 4: return 2 * cell + gap
        default: return cell
        }
    }

    init(_ items: [TrialSettings.Item]) {
        super.init(frame: .zero)
        layer.cornerRadius = 28
        layer.cornerCurve = .continuous
        clipsToBounds = true
        let cells = items.map { Self.cell(for: $0, single: items.count == 1) }
        let rows: [[UIView]] = items.count == 4 ? [Array(cells[0 ..< 2]), Array(cells[2 ..< 4])] : [cells]
        let lines = rows.map { row -> UIStackView in
            let line = UIStackView(.horizontal, spacing: Self.gap, alignment: .fill, row)
            line.distribution = .fillEqually
            return line
        }
        let stack = UIStackView(.vertical, spacing: Self.gap, alignment: .fill, lines)
        stack.distribution = .fillEqually
        addSubview(stack)
        stack.pin(to: self, insets: .zero)
    }

    private static func cell(for item: TrialSettings.Item, single: Bool) -> UIView {
        let sign = TrialSettings.sign(item.symbol, size: single ? 16 : 19, tint: item.tint)
        sign.contentMode = .left
        let name = UILabel(single ? item.title : item.short, font: Theme.font(single ? 17 : 15.5, .medium))
        name.adjustsFontSizeToFitWidth = true
        name.minimumScaleFactor = 0.8
        let value = UILabel(item.value, font: Theme.font(single ? 17 : 13), color: .secondaryLabel)
        value.lineBreakMode = .byTruncatingMiddle
        let content: UIView
        if single {
            value.textAlignment = .right
            content = UIStackView(.horizontal, spacing: 12, alignment: .center, [TrialSettings.box(26, sign), name, value, TrialSettings.chevron()])
        } else {
            content = UIStackView(.vertical, spacing: 4, alignment: .leading, [sign, UIView(), name] + (item.value.isEmpty ? [] : [value]))
        }
        content.isUserInteractionEnabled = false
        let control = TrialSettings.pressable(item, content, insets: single ? UIEdgeInsets(top: 0, left: 18, bottom: 0, right: 20)
                                                                           : UIEdgeInsets(top: 14, left: 16, bottom: 12, right: 12))
        control.backgroundColor = FormViewController.cellColor
        return control
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }
}

/// PTLab 3.23 (the owner, 14.12: the inner settings are to be redistributed later, not
/// redrawn; for now only their cards and background change): every inner page — the
/// settings' pages, «Изменить», «Порядок серверов», the backups — on Home's background, its
/// cards in the outer settings' veil with the glass hairline and their round corners, its
/// signs as the outer ones (a soft square in the sign's colour).
enum InnerLook {
    static var on: Bool { Trial.forms == .cards }

    /// Home's background (its picture, if any) under the table.
    static func background(_ tableView: UITableView, holder: inout UIImageView?) {
        guard on, !plain(tableView) else { return }
        let back = tableView.backgroundView ?? UIView()
        Wallpaper.apply(to: back, holder: &holder)
        tableView.backgroundView = back
        tableView.backgroundColor = Theme.background
    }

    static func background(_ view: UIView, holder: inout UIImageView?) {
        guard on else { return }
        Wallpaper.apply(to: view, holder: &holder)
    }

    /// The page is on the servers' panel's own background (`FormTableView.plain`).
    static func plain(_ tableView: UITableView) -> Bool { (tableView as? FormTableView)?.plain == true }

    /// The soft sign of the outer settings, as an image (32 pt).
    static func sign(_ symbol: String, tint: UIColor) -> UIImage {
        let size = CGSize(width: 32, height: 32)
        return UIGraphicsImageRenderer(size: size).image { _ in
            tint.withAlphaComponent(0.14).setFill()
            UIBezierPath(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 9).fill()
            if let glyph = UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 15, weight: .medium))?.withTintColor(tint, renderingMode: .alwaysOriginal) {
                glyph.draw(in: CGRect(x: (size.width - glyph.size.width) / 2, y: (size.height - glyph.size.height) / 2, width: glyph.size.width, height: glyph.size.height))
            }
        }
    }

    static let radius: CGFloat = 24

    /// A card drawn by hand (the server order's): the veil and the hairline when on.
    static var card: UIColor { on ? TrialGroup.fill : SurfaceView.card }
    static func edge(_ view: UIView) {
        guard on else { return }
        view.layer.borderWidth = 1 / UIScreen.main.scale
        view.layer.borderColor = TrialGroup.edge.resolvedColor(with: view.traitCollection).cgColor
        view.layer.cornerCurve = .continuous
    }

    /// A cell of a grouped table dressed as part of one capsule: the veil, the corners of
    /// its section's first and last rows rounded, the hairline along the outside only. Drawn
    /// as the cell's background, so it follows the cell's size.
    /// `eased`: a row already on screen takes its new shape in a quick turn.
    static func dress(_ cell: UITableViewCell, at indexPath: IndexPath, in tableView: UITableView, eased: Bool = false) {
        guard on else { return }
        if cell.backgroundColor == .clear, !(cell.backgroundView is InnerCellBack) { return }
        let count = tableView.numberOfRows(inSection: indexPath.section)
        let back = cell.backgroundView as? InnerCellBack ?? InnerCellBack()
        let first = indexPath.row == 0, last = indexPath.row == count - 1
        if eased, back.first != first || back.last != last || back.lifted { back.easeNext = true }
        back.first = first
        back.last = last
        back.lifted = false
        back.plain = plain(tableView)
        back.bare = (tableView as? FormTableView)?.card?.section == indexPath.section
        cell.backgroundColor = .clear
        cell.backgroundConfiguration = nil
        cell.backgroundView = back
        back.setNeedsLayout()
        // The press's shade rounded as the capsule, not a rectangle.
        let shade = cell.selectedBackgroundView as? InnerCellBack ?? InnerCellBack()
        shade.shade = true
        shade.first = back.first
        shade.last = back.last
        cell.selectedBackgroundView = shade
        shade.setNeedsLayout()
        // PTLab 3.28 (the owner: dark lines over and under the first server in «Изменить»
        // until a row was moved): the table's own lines go as soon as a row is shown.
        if tableView.isEditing {
            DispatchQueue.main.async { [weak tableView] in
                if let tableView { clearLift(in: tableView) }
            }
        }
    }
}

extension InnerLook {
    /// PTLab 3.24 (the owner: a server moved in «Изменить» kept its square top and the one
    /// that took the first place stayed square): while a row is moved, each row of its group
    /// is drawn for the place it is about to take; the moved row itself as a card of its own.
    static func reorder(_ tableView: UITableView, from source: IndexPath, to proposed: IndexPath) {
        guard on else { return }
        clearLift(in: tableView)
        guard proposed.section == source.section else { return }
        let count = tableView.numberOfRows(inSection: source.section)
        let s = source.row, p = proposed.row
        for cell in tableView.visibleCells {
            guard let path = tableView.indexPath(for: cell), path.section == source.section,
                  let back = cell.backgroundView as? InnerCellBack else { continue }
            let r = path.row
            let first: Bool, last: Bool
            // PTLab 3.26 (the owner: why does the moved row round at all): the lifted row is
            // a plain slice of the capsule, square, without the outline.
            if back.lifted != (r == s) {
                back.lifted = r == s
                back.easeNext = true
                back.setNeedsLayout()
            }
            if r == s {
                first = false
                last = false
            } else {
                var place = r
                if s < p, r > s, r <= p { place -= 1 }
                if p < s, r >= p, r < s { place += 1 }
                first = place == 0
                last = place == count - 1
            }
            guard back.first != first || back.last != last else { continue }
            back.first = first
            back.last = last
            // PTLab 3.28 (the owner: the corners rounded and straightened at once): a quick turn.
            back.easeNext = true
            back.setNeedsLayout()
            (cell.selectedBackgroundView as? InnerCellBack)?.first = first
            (cell.selectedBackgroundView as? InnerCellBack)?.last = last
        }
    }

    /// PTLab 3.25 (the owner's screenshots: the lifted row was a round plate with straight
    /// lines along its sides): the lift's shadow is the table's own, cast by the whole
    /// rectangle of the cell; it is given the plate's shape.
    /// PTLab 3.26 (the owner, many times: two outlines on the moved row, a rounded one and a
    /// straight one): the table dresses the row it lifts in its own shadow and draws the
    /// separator lines along its top and bottom, whatever `separatorStyle` says. Neither
    /// belongs to this look: the shadow is taken off and the table's lines and shadow pieces
    /// are hidden, on the rows and on the table alike, every time the row moves.
    static func clearLift(in tableView: UITableView) {
        func plain(_ view: UIView, in host: UIView) {
            if view.layer.shadowOpacity > 0 { view.layer.shadowOpacity = 0 }
            if !view.isHidden, dresses(view, host) { view.isHidden = true }
        }
        for view in tableView.subviews {
            plain(view, in: tableView)
            for inner in view.subviews {
                plain(inner, in: view)
                if view is UITableViewCell || inner is UITableViewCell { inner.subviews.forEach { plain($0, in: inner) } }
            }
        }
    }
    /// Whether a view is a line or a shadow of the table's own: by the name of its class or, whatever this iOS calls
    /// it, by its shape — a strip as wide as the row in the row or in the table itself.
    private static func dresses(_ view: UIView, _ host: UIView) -> Bool {
        switch kind(of: view) {
        case .dress: return true
        case .ours: return false
        case .system:
            guard host is UITableViewCell || host is UITableView, !(view is UITableViewHeaderFooterView) else { return false }
            return view.frame.height > 0 && view.frame.height <= 24 && view.frame.width >= host.bounds.width * 0.8
        }
    }

    private enum Kind { case dress, system, ours }
    /// Told once for each class.
    private static var kinds: [ObjectIdentifier: Kind] = [:]

    private static func kind(of view: UIView) -> Kind {
        let id = ObjectIdentifier(type(of: view))
        if let known = kinds[id] { return known }
        let name = NSStringFromClass(type(of: view))
        let kind: Kind = Bundle(for: type(of: view)) == .main ? .ours : name.contains("Separator") || name.contains("Shadow") ? .dress : .system
        kinds[id] = kind
        return kind
    }

    /// PTLab 3.30 (the owner: the corners rounded at once): let go, a row turns its corners on
    /// its way to its place, as the others do while it is moved.
    static func settle(_ tableView: UITableView) {
        guard on else { return }
        DispatchQueue.main.async {
            for cell in tableView.visibleCells {
                if let path = tableView.indexPath(for: cell) { dress(cell, at: path, in: tableView, eased: true) }
            }
        }
    }
}

/// PTLab 3.41: rows come to a card and go from it. Each row draws its own part of the card, and where two of them parted
/// the page showed through, a black stripe in the dark theme. While they move the card is this one plate behind them all,
/// and they draw none of it.
final class CardPlate: UIView {
    let section: Int
    /// Changes under way.
    fileprivate var moves = 0

    init(section: Int, frame: CGRect) {
        self.section = section
        super.init(frame: frame)
        isUserInteractionEnabled = false
        backgroundColor = TrialGroup.fill
        layer.cornerRadius = min(InnerLook.radius, frame.height / 2)
        layer.borderWidth = 1 / UIScreen.main.scale
        // Behind the rows wherever the table puts the new ones; the page's background behind that.
        layer.zPosition = -1
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        layer.borderColor = TrialGroup.edge.resolvedColor(with: traitCollection).cgColor
    }

    /// To its new size in step with the rows: `pace` is how one of them moves.
    fileprivate func move(to new: CGRect, pace: CABasicAnimation?) {
        let old = frame
        UIView.performWithoutAnimation { frame = new }
        let pace = pace ?? {
            let own = CABasicAnimation()
            own.duration = 0.3
            own.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            return own
        }()
        for (path, by) in [("bounds.size.height", old.height - new.height), ("position.y", old.midY - new.midY)] where by != 0 {
            guard let turn = pace.copy() as? CABasicAnimation else { continue }
            turn.delegate = nil
            turn.keyPath = path
            turn.isAdditive = true
            turn.fromValue = by
            turn.toValue = 0
            // No key of its own: one that is still under way goes on, and the two add up.
            layer.add(turn, forKey: nil)
        }
    }
}

extension InnerLook {
    /// `change` animates rows into `section` or out of it, and is given what to call once they have come to rest.
    static func together(_ tableView: UITableView, section: Int, _ change: (@escaping (Bool) -> Void) -> Void) {
        guard Trial.pages, let table = tableView as? FormTableView, table.window != nil, let from = plate(of: section, in: table) else { return change { _ in } }
        if table.card?.section != section { table.partCard() }
        let card = table.card ?? CardPlate(section: section, frame: from)
        if table.card == nil {
            table.card = card
            if let back = table.backgroundView {
                back.layer.zPosition = -2
                table.insertSubview(card, aboveSubview: back)
            } else {
                table.insertSubview(card, at: 0)
            }
            for cell in table.cells where table.indexPath(for: cell)?.section == section {
                (cell.backgroundView as? InnerCellBack)?.bare = true
            }
        }
        card.moves += 1
        change { [weak table, weak card] _ in
            guard let table, let card, table.card === card else { return }
            card.moves -= 1
            if card.moves == 0 { table.partCard() }
        }
        guard table.card === card else { return }
        guard let to = plate(of: section, in: table) else { return table.partCard() }
        // With the last row gone only what is under the card moves.
        let movers = table.cells.map(\.layer) + [table.footerView(forSection: section)?.layer].compactMap { $0 }
        card.move(to: to, pace: movers.lazy.compactMap { $0.animation(forKey: "position") as? CABasicAnimation }.first)
    }

    /// The card of `section`: all its rows.
    private static func plate(of section: Int, in table: FormTableView) -> CGRect? {
        let rows = table.numberOfRows(inSection: section)
        guard rows > 0, let cell = table.cells.first(where: { table.indexPath(for: $0)?.section == section }) else { return nil }
        let top = table.rectForRow(at: IndexPath(row: 0, section: section)).minY, end = table.rectForRow(at: IndexPath(row: rows - 1, section: section)).maxY
        // The wrapper the cells lie in has an indent of its own.
        let across = cell.convert(cell.bounds, to: table)
        return CGRect(x: across.minX, y: top, width: across.width, height: end - top)
    }
}

/// PTLab 3.41 (the owner, for the second time: straight lines over a server in «Изменить» until it is moved to another
/// place): the table dresses a row as it lifts it, and `InnerLook.reorder` is asked only once the row passes
/// another. So while a finger is down on such a list, until the row has come down, and as the list appears, the
/// table's lines and shadow are taken off before every frame. It only listens to the touches and never recognises
/// anything, so it stands in no other gesture's way.
final class LiftWatch: UIGestureRecognizer, UIGestureRecognizerDelegate {
    private var link: CADisplayLink?
    private var ends: CFTimeInterval = 0

    init(on table: UITableView) {
        super.init(target: nil, action: nil)
        cancelsTouchesInView = false
        delaysTouchesEnded = false
        delegate = self
        table.addGestureRecognizer(self)
    }

    func watch(for time: CFTimeInterval) {
        ends = CACurrentMediaTime() + time
        guard link == nil else { return }
        let link = CADisplayLink(target: self, selector: #selector(takeOffLines))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    @objc private func takeOffLines() {
        guard let table = view as? UITableView, table.window != nil, CACurrentMediaTime() < ends else {
            link?.invalidate()
            link = nil
            return
        }
        InnerLook.clearLift(in: table)
    }

    override func touchesBegan(_: Set<UITouch>, with _: UIEvent) { watch(for: .infinity) }

    override func touchesEnded(_: Set<UITouch>, with event: UIEvent) {
        // The last finger is up.
        let down = event.touches(for: self)?.contains { $0.phase != .ended && $0.phase != .cancelled } ?? false
        if !down { state = .failed }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { touchesEnded(touches, with: event) }

    override func reset() {
        super.reset()
        // The row is on its way down yet.
        if link != nil { watch(for: 0.6) }
    }

    func gestureRecognizer(_: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith _: UIGestureRecognizer) -> Bool { true }
}

final class InnerCellBack: UIView {
    var shade = false
    var first = false
    var last = false
    /// The row the finger moves: square, no outline (`InnerLook.reorder`).
    var lifted = false
    /// The next shape comes in a quick turn (a row's corners as rows move past it).
    var easeNext = false
    /// PTLab 3.44: part of a solid card without an outline, as the servers' panel has (`FormTableView.plain`).
    var plain = false
    /// PTLab 3.41: the whole card is drawn behind the rows just now (`CardPlate`).
    var bare = false {
        didSet {
            guard bare != oldValue else { return }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            veilParts()
            CATransaction.commit()
        }
    }

    private func veilParts() {
        fill.isHidden = bare && !shade
        edge.isHidden = shade || lifted || bare || plain
    }

    private let fill = CAShapeLayer()
    private let edge = CAShapeLayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        layer.addSublayer(fill)
        edge.fillColor = nil
        edge.lineWidth = 1 / UIScreen.main.scale
        layer.addSublayer(edge)
        isUserInteractionEnabled = false
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        setNeedsLayout()
    }

    /// The plate with each corner drawn the same way, square ones at a radius of nearly
    /// nothing, so a rounding corner turns smoothly into a square one.
    static func plate(_ rect: CGRect, radius r: CGFloat, top: Bool, bottom: Bool) -> CGPath {
        let flat: CGFloat = 0.01
        let t = top ? r : flat, b = bottom ? r : flat
        let path = UIBezierPath()
        path.move(to: CGPoint(x: rect.minX + t, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - t, y: rect.minY))
        path.addArc(withCenter: CGPoint(x: rect.maxX - t, y: rect.minY + t), radius: t, startAngle: -.pi / 2, endAngle: 0, clockwise: true)
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - b))
        path.addArc(withCenter: CGPoint(x: rect.maxX - b, y: rect.maxY - b), radius: b, startAngle: 0, endAngle: .pi / 2, clockwise: true)
        path.addLine(to: CGPoint(x: rect.minX + b, y: rect.maxY))
        path.addArc(withCenter: CGPoint(x: rect.minX + b, y: rect.maxY - b), radius: b, startAngle: .pi / 2, endAngle: .pi, clockwise: true)
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + t))
        path.addArc(withCenter: CGPoint(x: rect.minX + t, y: rect.minY + t), radius: t, startAngle: .pi, endAngle: 3 * .pi / 2, clockwise: true)
        path.close()
        return path.cgPath
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        // PTLab 3.24 (the owner: moving a row looked like 60 Hz): the shape follows the cell
        // in the same frame, never through the layers' own quarter-second fade.
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let w = bounds.width, h = bounds.height
        let r = min(InnerLook.radius, (first && last) ? h / 2 : h)
        // The table's own shadow and lines on a lifted row go as soon as it lays the row out.
        if let cell = superview as? UITableViewCell, let table = cell.superview?.superview as? UITableView ?? cell.superview as? UITableView, table.isEditing {
            InnerLook.clearLift(in: table)
        }
        fill.frame = bounds
        let ease = easeNext && window != nil && fill.path != nil
        easeNext = false
        let oldFill = fill.presentation()?.path ?? fill.path
        fill.path = Self.plate(bounds, radius: r, top: first, bottom: last)
        if ease, let oldFill {
            let turn = CABasicAnimation(keyPath: "path")
            turn.fromValue = oldFill
            turn.toValue = fill.path
            turn.duration = 0.12
            turn.timingFunction = CAMediaTimingFunction(name: .easeOut)
            fill.add(turn, forKey: "corners")
            let fade = CATransition()
            fade.type = .fade
            fade.duration = 0.12
            edge.add(fade, forKey: "corners")
        }
        fill.fillColor = (shade ? UIColor.label.withAlphaComponent(0.08) : plain ? SurfaceView.card : TrialGroup.fill).resolvedColor(with: traitCollection).cgColor
        veilParts()
        // The hairline along the outside only: none between the rows of one capsule.
        let inset = edge.lineWidth / 2
        let path = UIBezierPath()
        let l = inset, rr = w - inset, t = inset, b = h - inset
        path.move(to: CGPoint(x: l, y: first ? t + r : 0))
        path.addLine(to: CGPoint(x: l, y: last ? b - r : h))
        if last {
            path.addArc(withCenter: CGPoint(x: l + r, y: b - r), radius: r, startAngle: .pi, endAngle: .pi / 2, clockwise: false)
            path.addLine(to: CGPoint(x: rr - r, y: b))
            path.addArc(withCenter: CGPoint(x: rr - r, y: b - r), radius: r, startAngle: .pi / 2, endAngle: 0, clockwise: false)
        } else {
            path.move(to: CGPoint(x: rr, y: h))
        }
        path.addLine(to: CGPoint(x: rr, y: first ? t + r : 0))
        if first {
            path.addArc(withCenter: CGPoint(x: rr - r, y: t + r), radius: r, startAngle: 0, endAngle: -.pi / 2, clockwise: false)
            path.addLine(to: CGPoint(x: l + r, y: t))
            path.addArc(withCenter: CGPoint(x: l + r, y: t + r), radius: r, startAngle: -.pi / 2, endAngle: -.pi, clockwise: false)
        }
        edge.frame = bounds
        edge.path = path.cgPath
        edge.strokeColor = TrialGroup.edge.resolvedColor(with: traitCollection).cgColor
    }
}
