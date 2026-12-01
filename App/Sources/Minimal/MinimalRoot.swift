import UIKit

enum MinimalIcons {
    /// 3.6.6 (the owner: the connection button now draws the logo's arch, and two
    /// app marks on one screen will not do): the Home tab is a signal — a dot with
    /// two waves either side.
    static let homeTab: UIImage = {
        let size = CGSize(width: 30, height: 30)
        return UIGraphicsImageRenderer(size: size).image { context in
            let c = context.cgContext
            c.setStrokeColor(UIColor.black.cgColor)
            c.setFillColor(UIColor.black.cgColor)
            c.setLineWidth(2.3)
            c.setLineCap(.round)
            let centre = CGPoint(x: 15, y: 15)
            c.fillEllipse(in: CGRect(x: 15 - 2.9, y: 15 - 2.9, width: 5.8, height: 5.8))
            for radius in [7.6, 12.7] as [CGFloat] {
                for side in [CGFloat.pi, 0] {
                    c.addArc(center: centre, radius: radius, startAngle: side - .pi / 4, endAngle: side + .pi / 4, clockwise: false)
                    c.strokePath()
                }
            }
        }.withRenderingMode(.alwaysTemplate)
    }()

    /// PTLab 2.51: the Home glyph in parts, to move them apart — the dot, the near
    /// waves, the far waves (the same drawing as `homeTab`).
    static func homePart(_ part: Int) -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: 30, height: 30)).image { context in
            let c = context.cgContext
            c.setStrokeColor(UIColor.black.cgColor)
            c.setFillColor(UIColor.black.cgColor)
            c.setLineWidth(2.3)
            c.setLineCap(.round)
            let centre = CGPoint(x: 15, y: 15)
            if part == 0 {
                c.fillEllipse(in: CGRect(x: 15 - 2.9, y: 15 - 2.9, width: 5.8, height: 5.8))
                return
            }
            let radius: CGFloat = part == 1 ? 7.6 : 12.7
            for side in [CGFloat.pi, 0] {
                c.addArc(center: centre, radius: radius, startAngle: side - .pi / 4, endAngle: side + .pi / 4, clockwise: false)
                c.strokePath()
            }
        }.withRenderingMode(.alwaysTemplate)
    }

    /// PTLab 2.51: the Settings glyph in parts — the crossed wrenches (with the clear
    /// ring round the gear) and the gear (the same drawing as `settings`).
    static func settingsPart(gear: Bool) -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: 30, height: 30)).image { context in
            let c = context.cgContext
            c.setFillColor(UIColor.black.cgColor)
            let center = CGPoint(x: 15, y: 15)
            if !gear {
                let diagonal = 1 / CGFloat(2).squareRoot()
                let ends: [(CGFloat, CGFloat, CGFloat, CGFloat, Bool)] = [
                    (-1, -1, 11.3, 3.4, true), (1, -1, 11.3, 3.4, true),
                    (-1, 1, 11.45, 3.25, false), (1, 1, 11.45, 3.25, false),
                ]
                for (dx, dy, distance, radius, _) in ends {
                    let point = CGPoint(x: center.x + dx * diagonal * distance, y: center.y + dy * diagonal * distance)
                    c.fillEllipse(in: CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2))
                }
                c.setBlendMode(.clear)
                for (dx, dy, distance, radius, open) in ends {
                    let point = CGPoint(x: center.x + dx * diagonal * distance, y: center.y + dy * diagonal * distance)
                    if open {
                        c.saveGState()
                        c.translateBy(x: point.x, y: point.y)
                        c.rotate(by: atan2(dy, dx))
                        c.fill(CGRect(x: radius - 2.9, y: -1.0, width: 4.9, height: 2.0))
                        c.restoreGState()
                    } else {
                        c.fillEllipse(in: CGRect(x: point.x - 1.35, y: point.y - 1.35, width: 2.7, height: 2.7))
                    }
                }
                c.fillEllipse(in: CGRect(x: center.x - 8.2, y: center.y - 8.2, width: 16.4, height: 16.4))
                return
            }
            let teeth = 10, inner: CGFloat = 5.6, outer: CGFloat = 7.3
            let pitch = 2 * CGFloat.pi / CGFloat(teeth)
            let path = UIBezierPath()
            for index in 0 ..< teeth {
                let angle = CGFloat(index) * pitch - .pi / 2
                for (fraction, radius) in [(-0.31, inner), (-0.21, outer), (0.21, outer), (0.31, inner)] as [(CGFloat, CGFloat)] {
                    let point = CGPoint(x: center.x + radius * cos(angle + fraction * pitch), y: center.y + radius * sin(angle + fraction * pitch))
                    if path.isEmpty { path.move(to: point) } else { path.addLine(to: point) }
                }
            }
            path.close()
            path.append(UIBezierPath(arcCenter: center, radius: 2.2, startAngle: 0, endAngle: 2 * .pi, clockwise: false))
            path.usesEvenOddFillRule = true
            path.lineWidth = 0.6
            path.lineJoinStyle = .round
            UIColor.black.setFill()
            UIColor.black.setStroke()
            path.fill()
            path.stroke()
        }.withRenderingMode(.alwaysTemplate)
    }

    /// 3.6.7 (the owner): a server whose country is not known. 3.6.10 (the owner: the
    /// orbit looked unfinished, like an eye): a map pin drawn dashed, with its dot —
    /// «the place is not known».
    static func unplaced(_ side: CGFloat) -> UIImage {
        if let cached = unplacedCache[side] { return cached }
        let image = UIGraphicsImageRenderer(size: CGSize(width: side, height: side)).image { context in
            let c = context.cgContext
            c.scaleBy(x: side / 30, y: side / 30)
            c.setStrokeColor(UIColor.black.cgColor)
            c.setFillColor(UIColor.black.cgColor)
            let pin = UIBezierPath()
            pin.move(to: CGPoint(x: 15, y: 26.5))
            pin.addCurve(to: CGPoint(x: 6.5, y: 12.6), controlPoint1: CGPoint(x: 15, y: 26.5), controlPoint2: CGPoint(x: 6.5, y: 18.6))
            pin.addArc(withCenter: CGPoint(x: 15, y: 12.6), radius: 8.5, startAngle: .pi, endAngle: 0, clockwise: true)
            pin.addCurve(to: CGPoint(x: 15, y: 26.5), controlPoint1: CGPoint(x: 23.5, y: 18.6), controlPoint2: CGPoint(x: 15, y: 26.5))
            pin.close()
            c.addPath(pin.cgPath)
            c.setLineWidth(2)
            c.setLineJoin(.round)
            c.setLineCap(.round)
            c.setLineDash(phase: 0, lengths: [3.2, 2.4])
            c.strokePath()
            c.fillEllipse(in: CGRect(x: 15 - 2.8, y: 12.6 - 2.8, width: 5.6, height: 5.6))
        }.withRenderingMode(.alwaysTemplate)
        unplacedCache[side] = image
        return image
    }

    private static var unplacedCache: [CGFloat: UIImage] = [:]

    /// The Settings tab glyph (3.5, drawn for the owner): a gear over two
    /// crossed wrenches, as the bones lie under the skull of a pirate flag —
    /// the open ends at the top, the ring ends at the bottom. A clear ring round
    /// the gear keeps the shapes apart.
    static let settings: UIImage = {
        let size = CGSize(width: 30, height: 30)
        return UIGraphicsImageRenderer(size: size).image { context in
            let c = context.cgContext
            c.setFillColor(UIColor.black.cgColor)
            let center = CGPoint(x: 15, y: 15)
            let diagonal = 1 / CGFloat(2).squareRoot()
            // Ends of the wrenches: (direction from the centre, distance, radius, open).
            let ends: [(CGFloat, CGFloat, CGFloat, CGFloat, Bool)] = [
                (-1, -1, 11.3, 3.4, true), (1, -1, 11.3, 3.4, true),
                (-1, 1, 11.45, 3.25, false), (1, 1, 11.45, 3.25, false),
            ]
            for (dx, dy, distance, radius, _) in ends {
                let point = CGPoint(x: center.x + dx * diagonal * distance, y: center.y + dy * diagonal * distance)
                c.fillEllipse(in: CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2))
            }
            // Cut out: the open ends' jaws, the rings' holes, the ring round the gear.
            c.setBlendMode(.clear)
            for (dx, dy, distance, radius, open) in ends {
                let point = CGPoint(x: center.x + dx * diagonal * distance, y: center.y + dy * diagonal * distance)
                if open {
                    c.saveGState()
                    c.translateBy(x: point.x, y: point.y)
                    c.rotate(by: atan2(dy, dx))
                    c.fill(CGRect(x: radius - 2.9, y: -1.0, width: 4.9, height: 2.0))
                    c.restoreGState()
                } else {
                    c.fillEllipse(in: CGRect(x: point.x - 1.35, y: point.y - 1.35, width: 2.7, height: 2.7))
                }
            }
            c.fillEllipse(in: CGRect(x: center.x - 8.2, y: center.y - 8.2, width: 16.4, height: 16.4))
            c.setBlendMode(.normal)
            // The gear: ten teeth, a hole in the middle.
            let teeth = 10, inner: CGFloat = 5.6, outer: CGFloat = 7.3
            let pitch = 2 * CGFloat.pi / CGFloat(teeth)
            let gear = UIBezierPath()
            for index in 0 ..< teeth {
                let angle = CGFloat(index) * pitch - .pi / 2
                for (fraction, radius) in [(-0.31, inner), (-0.21, outer), (0.21, outer), (0.31, inner)] as [(CGFloat, CGFloat)] {
                    let point = CGPoint(x: center.x + radius * cos(angle + fraction * pitch), y: center.y + radius * sin(angle + fraction * pitch))
                    if gear.isEmpty { gear.move(to: point) } else { gear.addLine(to: point) }
                }
            }
            gear.close()
            gear.append(UIBezierPath(arcCenter: center, radius: 2.2, startAngle: 0, endAngle: 2 * .pi, clockwise: false))
            gear.usesEvenOddFillRule = true
            gear.lineWidth = 0.6
            gear.lineJoinStyle = .round
            UIColor.black.setFill()
            UIColor.black.setStroke()
            gear.fill()
            // A thin outline rounds the teeth's corners.
            gear.stroke()
        }.withRenderingMode(.alwaysTemplate)
    }()
}

/// «Минималистичный»: Home (connection + analytics pager) and Settings in the
/// system tab bar, as 1.5.0 had it (`ModernTabContainer`): on iOS 26 and later it
/// is the system's Liquid Glass bar, before that the standard translucent one.
final class MinimalRootViewController: UITabBarController, UITabBarControllerDelegate {
    private let home = MinimalHomeViewController()
    /// PTLab 2.67: our own way back in the settings (`BackSwipe`).
    private var settingsBackSwipe: BackSwipe?
    private let settings: UINavigationController = {
        let controller = UINavigationController(rootViewController: MinimalSettingsViewController())
        controller.navigationBar.prefersLargeTitles = true
        return controller
    }()

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.background
        setViewControllers([home, settings], animated: false)
        delegate = self
        settingsBackSwipe = BackSwipe.install(on: settings, delegate: true)
        installFlatBar()
        updateItems()
        Prefs.appearanceChanged.observe(self) { [weak self] in
            self?.view.backgroundColor = Theme.background
            self?.updateItems()
        }
    }

    /// Icons, captions («Только иконки вкладок» removes them), accent tint and the imported font.
    private func updateItems() {
        let labels = !Prefs.hideTabLabels
        home.tabBarItem.image = MinimalIcons.homeTab
        home.tabBarItem.title = labels ? L("Главная") : nil
        home.tabBarItem.accessibilityLabel = L("Главная")
        settings.tabBarItem.image = MinimalIcons.settings.withRenderingMode(.alwaysTemplate)
        settings.tabBarItem.title = labels ? L("Настройки") : nil
        settings.tabBarItem.accessibilityLabel = L("Настройки")
        tabBar.tintColor = Theme.accent
        let custom = !(Prefs.fontFile ?? "").isEmpty
        let attributes: [NSAttributedString.Key: Any]? = custom ? [.font: Theme.fixed(10, .medium)] : nil
        for item in [home.tabBarItem, settings.tabBarItem].compactMap({ $0 }) {
            item.setTitleTextAttributes(attributes, for: .normal)
            item.setTitleTextAttributes(attributes, for: .selected)
        }
        flatBar?.update(items: [home.tabBarItem, settings.tabBarItem], selected: selectedIndex)
    }

    /// 3.9 (the owner: the system's Liquid Glass bar does not fit the new look; of the
    /// mock-ups — «Г»): the tabs right on the background, no plate; the chosen one in the
    /// accent, the other paler. Captions follow «Только иконки вкладок». The system bar
    /// is hidden; the pages keep the same room at the bottom.
    private var flatBar: FlatTabBar?

    private func installFlatBar() {
        if #available(iOS 18.0, *) { setTabBarHidden(true, animated: false) } else { tabBar.isHidden = true }
        let bar = FlatTabBar()
        bar.onSelect = { [weak self] index in self?.choose(index) }
        view.addSubview(bar)
        bar.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            bar.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            // 3.10 (the owner): 1 pt lower — without the system bar's edge it looked high.
            bar.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -1),
            // 3.10.1 (the owner: the tabs a touch closer): 212 (was 220).
            bar.widthAnchor.constraint(equalToConstant: 212),
            bar.heightAnchor.constraint(equalToConstant: FlatTabBar.height),
        ])
        flatBar = bar
        // The pages' room, not the controller's own (its safe area places the bar).
        for page in [home as UIViewController, settings] { page.additionalSafeAreaInsets.bottom = FlatTabBar.height + 8 }
    }

    private func choose(_ index: Int) {
        guard let controllers = viewControllers, controllers.indices.contains(index) else { return }
        let controller = controllers[index]
        guard tabBarController(self, shouldSelect: controller) else { return }
        selectedIndex = index
        flatBar?.update(items: [home.tabBarItem, settings.tabBarItem], selected: index)
        tabBarController(self, didSelect: controller)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        if let flatBar { view.bringSubviewToFront(flatBar) }
    }

    /// Settings tapped again (3.1.4): a page that is not at its top goes back to
    /// it first; one already at its top goes back one page, not to the root.
    /// 3.5.7: the way up on a quick spring; a tap while it runs counts as at the top.
    func tabBarController(_: UITabBarController, shouldSelect controller: UIViewController) -> Bool {
        // 3.5.14 (the owner): every tap on the bar, as a server or a subscription answers.
        Haptics.item()
        // Home tapped again: ours alone (3.5.8). Let through, UIKit ran its own
        // reselect on the tab (its way to the top of the first scroll view it
        // finds) against the page's spring: a frozen frame, then a jump.
        if controller === home, selectedViewController === home {
            home.reselect()
            return false
        }
        guard controller === settings, selectedViewController === settings, let page = settings.topViewController else { return true }
        if let scroll = Self.scrollView(in: page) {
            let top = -scroll.adjustedContentInset.top
            if scroll.contentOffset.y > top + 1, !scroll.isSpringingToTop {
                scroll.springToTop()
                return false
            }
        }
        if settings.viewControllers.count > 1 { settings.popViewController(animated: true) }
        return false
    }

    /// The page's own scrolling view: the view itself, or the first one in it.
    private static func scrollView(in page: UIViewController) -> UIScrollView? {
        if let scroll = page.view as? UIScrollView { return scroll }
        var queue: [UIView] = [page.view]
        while !queue.isEmpty {
            let view = queue.removeFirst()
            if let scroll = view as? UIScrollView, !(view is UITextView), scroll.isScrollEnabled { return scroll }
            queue.append(contentsOf: view.subviews)
        }
        return nil
    }

    func tabBarController(_: UITabBarController, didSelect _: UIViewController) {
        setNeedsStatusBarAppearanceUpdate()
    }

    /// Settings → «Подписки и серверы» opens the same panel as the Home capsule.
    func showServers() {
        present(MinimalServersViewController.wrapped(), animated: true)
    }
}

/// 3.9 («Г»): two tabs right on the background — no plate. The chosen one in the
/// accent; the other in the text colour, paler. Captions only while they are on.
final class FlatTabBar: UIView {
    static let height: CGFloat = 56
    var onSelect: ((Int) -> Void)?
    private var buttons: [UIButton] = []
    private var selected = 0
    /// PTLab 2.51–2.55, 3.10.6 (the owner: «make the interface alive»): the glyphs in parts over the
    /// buttons — Home's waves leave and new ones come from the dot; the gear turns and
    /// the wrenches shake.
    private var icons: [[UIImageView]] = []
    private static let blank = UIGraphicsImageRenderer(size: CGSize(width: 30, height: 30)).image { _ in }

    init() {
        super.init(frame: .zero)
        for index in 0 ..< 2 {
            let button = UIButton(type: .custom)
            button.addAction(UIAction { [weak self] _ in
                // A slide that changed the tab is not also a tap (a second tap on a tab
                // takes its page back to the top).
                guard let self, !self.slideMoved else { return }
                self.onSelect?(index)
            }, for: .touchUpInside)
            // PTLab 2.53 (the owner): the glyph comes alive as the finger lands on it
            // (a hold too), not when it lifts; a slide across the bar does not play it.
            button.addAction(UIAction { [weak self] _ in self?.play(index) }, for: .touchDown)
            addSubview(button)
            buttons.append(button)
            let parts: [UIImage] = index == 0 ? [MinimalIcons.homePart(0), MinimalIcons.homePart(1), MinimalIcons.homePart(2)]
                : [MinimalIcons.settingsPart(gear: false), MinimalIcons.settingsPart(gear: true)]
            let views = parts.map { image -> UIImageView in
                let view = UIImageView(image: image)
                view.isUserInteractionEnabled = false
                view.contentMode = .scaleAspectFit
                addSubview(view)
                return view
            }
            icons.append(views)
        }
        // 3.10 (the owner): hold a tab and slide — the bar is two halves, the half under
        // the finger is the tab shown; each page stays where it was.
        let slide = UIPanGestureRecognizer(target: self, action: #selector(slid(_:)))
        slide.cancelsTouchesInView = false
        addGestureRecognizer(slide)
    }

    private var slideMoved = false

    @objc private func slid(_ pan: UIPanGestureRecognizer) {
        if pan.state == .ended || pan.state == .cancelled || pan.state == .failed {
            DispatchQueue.main.async { self.slideMoved = false }
            return
        }
        guard pan.state == .began || pan.state == .changed, bounds.width > 0, !buttons.isEmpty else { return }
        let x = pan.location(in: self).x
        let index = max(0, min(buttons.count - 1, Int(x / (bounds.width / CGFloat(buttons.count)))))
        guard index != selected else { return }
        slideMoved = true
        onSelect?(index)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    func update(items: [UITabBarItem?], selected: Int) {
        self.selected = selected
        for (index, button) in buttons.enumerated() {
            let item = items.indices.contains(index) ? items[index] : nil
            var configuration = UIButton.Configuration.plain()
            configuration.image = item?.image?.withRenderingMode(.alwaysTemplate)
            // The room of the glyph; the parts are drawn over it.
            configuration.image = Self.blank
            configuration.imagePlacement = .top
            configuration.imagePadding = 3
            configuration.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(pointSize: 22, weight: .medium)
            if let title = item?.title, !title.isEmpty {
                var text = AttributedString(title)
                text.font = (Prefs.fontFile ?? "").isEmpty ? UIFont.systemFont(ofSize: 10, weight: .semibold) : Theme.fixed(10, .medium)
                configuration.attributedTitle = text
            }
            let chosen = index == selected
            configuration.baseForegroundColor = chosen ? Theme.accent : UIColor.label.withAlphaComponent(0.55)
            configuration.contentInsets = .zero
            UIView.performWithoutAnimation {
                button.configuration = configuration
                button.layoutIfNeeded()
            }
            button.accessibilityLabel = item?.accessibilityLabel
            button.accessibilityTraits = chosen ? [.button, .selected] : .button
            if icons.indices.contains(index) {
                for view in icons[index] { view.tintColor = configuration.baseForegroundColor }
            }
        }
        setNeedsLayout()
    }

    private func play(_ index: Int) {
        guard icons.indices.contains(index), !UIAccessibility.isReduceMotionEnabled else { return }
        let parts = icons[index]
        if index == 0, parts.count == 3 {
            // The dot gives a beat; each wave leaves outwards and a new one grows from
            // the dot — the near one first, then the far one.
            parts[0].layer.add(Self.keyframes("transform.scale", [1, 0.72, 1.12, 1], 0.42), forKey: "beat")
            for (offset, wave) in parts[1...].enumerated() {
                let delay = Double(offset) * 0.07
                let leave = CAAnimationGroup()
                leave.animations = [Self.keyframes("transform.scale", [1, 1.55], 0.3), Self.keyframes("opacity", [1, 0], 0.3)]
                leave.duration = 0.3
                leave.beginTime = CACurrentMediaTime() + delay
                wave.layer.add(leave, forKey: "leave")
                let come = CAAnimationGroup()
                come.animations = [Self.keyframes("transform.scale", [0.25, 1.08, 1], 0.42), Self.keyframes("opacity", [0, 1, 1], 0.42)]
                come.duration = 0.42
                // Starts as the old one is nearly gone (and takes over from it).
                come.beginTime = CACurrentMediaTime() + delay + 0.22
                wave.layer.add(come, forKey: "come")
            }
        } else if parts.count == 2 {
            if Self.gearLook != .shipped {
                playGear(parts, Self.gearLook)
                return
            }
            // The gear turns half a turn and settles; the wrenches shake.
            // 3.11.1 (the owner: the gear stopped before the wrenches and turned too
            // fast): longer than the ringing, and gentler at its start.
            let turn = CABasicAnimation(keyPath: "transform.rotation.z")
            turn.fromValue = 0
            turn.toValue = CGFloat.pi
            turn.duration = 0.95
            turn.timingFunction = CAMediaTimingFunction(controlPoints: 0.3, 0.35, 0.2, 1)
            parts[1].layer.add(turn, forKey: "turn")
            // PTLab 2.55 (the owner: «like an old alarm clock ringing»): the wrenches grow
            // and rattle fast and small from side to side, the ringing dies down, and they
            // settle back as they were.
            let degree = CGFloat.pi / 180
            let ring = CAAnimationGroup()
            let grow = CAKeyframeAnimation(keyPath: "transform.scale")
            grow.values = [1, 1.18, 1.18, 1]
            grow.keyTimes = [0, 0.12, 0.78, 1]
            grow.timingFunctions = [CAMediaTimingFunction(name: .easeOut), CAMediaTimingFunction(name: .linear), CAMediaTimingFunction(name: .easeInEaseOut)]
            let rattle = CAKeyframeAnimation(keyPath: "transform.rotation.z")
            let beats = 16
            var angles: [CGFloat] = [0]
            for beat in 0 ..< beats {
                let fade = 1 - CGFloat(beat) / CGFloat(beats)
                angles.append((beat % 2 == 0 ? 1 : -1) * 6 * degree * (0.35 + 0.65 * fade))
            }
            angles.append(0)
            rattle.values = angles
            rattle.calculationMode = .linear
            ring.animations = [grow, rattle]
            ring.duration = 0.7
            parts[0].layer.add(ring, forKey: "ring")
        }
    }

    /// PTLab 2.61 (the owner: «try a new animation of the settings icon»).
    enum GearLook: String, CaseIterable {
        /// The app's: the gear turns half a turn, the wrenches ring like an alarm clock.
        case shipped
        /// Wound up: the gear goes back a little, then spins a turn and a half with a
        /// spring; the wrenches lean against it, as if holding it.
        case windUp
        /// A jump: the icon crouches, jumps up while the gear spins a whole turn in the
        /// air, and lands with a little squash.
        case jump
        /// Tightening: the wrenches turn round the gear, as if tightening a nut, twice;
        /// the gear gives a small turn with each.
        case tighten
    }

    static let gearLookKey = "pt.lab.gearLook"

    static var gearLook: GearLook {
        #if LAB
        GearLook(rawValue: UserDefaults.standard.string(forKey: gearLookKey) ?? "") ?? .windUp
        #else
        // 3.11.2 (the owner, after PTLab 2.61): wound up.
        .windUp
        #endif
    }

    private func playGear(_ parts: [UIView], _ look: GearLook) {
        let wrenches = parts[0].layer, gear = parts[1].layer
        let degree = CGFloat.pi / 180
        switch look {
        case .shipped:
            break
        case .windUp:
            let back = CABasicAnimation(keyPath: "transform.rotation.z")
            back.fromValue = 0
            back.toValue = -25 * degree
            back.duration = 0.16
            back.timingFunction = CAMediaTimingFunction(name: .easeOut)
            let spin = CASpringAnimation(keyPath: "transform.rotation.z")
            spin.fromValue = -25 * degree
            spin.toValue = 3 * CGFloat.pi
            spin.mass = 1
            spin.stiffness = 90
            spin.damping = 11
            spin.initialVelocity = 0
            spin.beginTime = 0.16
            spin.duration = spin.settlingDuration
            let group = CAAnimationGroup()
            group.animations = [back, spin]
            group.duration = 0.16 + spin.settlingDuration
            gear.add(group, forKey: "turn")
            let lean = CAKeyframeAnimation(keyPath: "transform.rotation.z")
            lean.values = [0, 8 * degree, -10 * degree, 4 * degree, -1.5 * degree, 0]
            lean.keyTimes = [0, 0.12, 0.3, 0.55, 0.78, 1]
            lean.duration = 0.9
            lean.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            wrenches.add(lean, forKey: "ring")
        case .jump:
            for layer in [wrenches, gear] {
                let hop = CAKeyframeAnimation(keyPath: "transform.translation.y")
                hop.values = [0, 2, -7, -7.5, 0, 1.2, 0]
                hop.keyTimes = [0, 0.12, 0.38, 0.5, 0.74, 0.84, 1]
                hop.timingFunctions = [CAMediaTimingFunction(name: .easeOut), CAMediaTimingFunction(name: .easeOut), CAMediaTimingFunction(name: .linear),
                                       CAMediaTimingFunction(name: .easeIn), CAMediaTimingFunction(name: .easeOut), CAMediaTimingFunction(name: .easeInEaseOut)]
                let squashX = CAKeyframeAnimation(keyPath: "transform.scale.x")
                squashX.values = [1, 1.14, 0.92, 1, 1.12, 1]
                squashX.keyTimes = [0, 0.12, 0.3, 0.7, 0.8, 1]
                let squashY = CAKeyframeAnimation(keyPath: "transform.scale.y")
                squashY.values = [1, 0.84, 1.1, 1, 0.88, 1]
                squashY.keyTimes = [0, 0.12, 0.3, 0.7, 0.8, 1]
                let group = CAAnimationGroup()
                group.animations = [hop, squashX, squashY]
                group.duration = 0.85
                layer.add(group, forKey: layer === gear ? "hop" : "ring")
            }
            let spin = CABasicAnimation(keyPath: "transform.rotation.z")
            spin.fromValue = 0
            spin.toValue = 2 * CGFloat.pi
            spin.beginTime = CACurrentMediaTime() + 0.12
            spin.duration = 0.6
            spin.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            gear.add(spin, forKey: "turn")
        case .tighten:
            let twist = CAKeyframeAnimation(keyPath: "transform.rotation.z")
            twist.values = [0, 40 * degree, 0, 40 * degree, 0]
            twist.keyTimes = [0, 0.28, 0.5, 0.78, 1]
            twist.timingFunctions = [CAMediaTimingFunction(name: .easeInEaseOut), CAMediaTimingFunction(name: .easeOut),
                                     CAMediaTimingFunction(name: .easeInEaseOut), CAMediaTimingFunction(name: .easeOut)]
            twist.duration = 0.9
            wrenches.add(twist, forKey: "ring")
            let turn = CAKeyframeAnimation(keyPath: "transform.rotation.z")
            turn.values = [0, 36 * degree, 36 * degree, 72 * degree, 72 * degree]
            turn.keyTimes = [0, 0.28, 0.5, 0.78, 1]
            turn.timingFunctions = [CAMediaTimingFunction(name: .easeInEaseOut), CAMediaTimingFunction(name: .linear),
                                    CAMediaTimingFunction(name: .easeInEaseOut), CAMediaTimingFunction(name: .linear)]
            turn.duration = 0.9
            gear.add(turn, forKey: "turn")
        }
    }

    private static func keyframes(_ path: String, _ values: [CGFloat], _ duration: CFTimeInterval) -> CAKeyframeAnimation {
        let animation = CAKeyframeAnimation(keyPath: path)
        animation.values = values
        animation.duration = duration
        animation.timingFunction = CAMediaTimingFunction(name: .easeOut)
        return animation
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let width = bounds.width / CGFloat(max(1, buttons.count))
        for (index, button) in buttons.enumerated() {
            button.frame = CGRect(x: width * CGFloat(index), y: 0, width: width, height: bounds.height)
            button.layoutIfNeeded()
            if icons.indices.contains(index), let image = button.imageView {
                let frame = image.convert(image.bounds, to: self)
                for view in icons[index] { view.bounds = CGRect(origin: .zero, size: frame.size); view.center = CGPoint(x: frame.midX, y: frame.midY) }
            }
        }
    }
}
