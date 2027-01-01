import TunnelCore
import UIKit

/// A scroll view that hands a downward drag at its top edge to the pager outside it.
final class HandoffScrollView: UIScrollView {
    /// While this list is dragged and already at its top, how far the finger pulls
    /// past the top (points, 0 when back). The list holds still; the page follows.
    var onPull: ((CGFloat) -> Void)?
    /// The pull ended; the finger's speed in points per second (positive downwards).
    var onPullEnd: ((CGFloat) -> Void)?
    /// 3.5: whether the list may take a drag now. While the page is still moving
    /// (or heading back to the connection page) a swipe belongs to the pager: the
    /// list used to take it, scrolled to its end, and the page swipe was lost.
    /// 3.5.7: told which way the finger goes (`upward`: into the list).
    var acceptsDrag: ((_ upward: Bool) -> Bool)?
    /// PTLab 2.12: the list moved (analytics keeps the charts' windows onto the
    /// background in place).
    var onScroll: (() -> Void)?

    override var contentOffset: CGPoint {
        didSet { if contentOffset != oldValue { onScroll?() } }
    }

    #if LAB
    /// The film moves the list itself, as a finger would (`LabFilm`).
    var labScrolls = false
    override var isDragging: Bool { labScrolls || super.isDragging }
    #endif

    private var anchor: CGFloat?
    /// How far past its top the list stood when the pull began (a drag that
    /// caught it in the bounce after a flick); the pull starts from there.
    private var base: CGFloat = 0
    private var pulling = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        panGestureRecognizer.addTarget(self, action: #selector(tracked(_:)))
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    /// The hand-off inside the drag itself. A touch that lands while the list is
    /// still settling is given to the list by iOS (to stop it); so once the list
    /// is at its top, pulling further moves the page instead, whoever got the touch.
    ///
    /// 3.0.5: a drag that catches the list in its bounce past the top keeps it
    /// (see gestureRecognizerShouldBegin), and the page starts as far down as the
    /// bounce showed: the list returns to its top and the page moves down by the
    /// same amount in the same frame, so nothing on screen moves. 3.0.4 gave such
    /// a drag to the pager, which started from its own resting place a moment
    /// later: the screen jumped about 30 pt up and then slid down under the finger.
    @objc private func tracked(_ pan: UIPanGestureRecognizer) {
        guard onPull != nil else { return }
        let top = -adjustedContentInset.top
        let translation = pan.translation(in: self).y
        switch pan.state {
        case .began, .changed:
            if anchor == nil, contentOffset.y <= top + 1 { anchor = translation }
            guard var start = anchor else { return }
            if !pulling {
                guard translation > start else {
                    // A drag up (in the bounce or not) stays the list's own.
                    if contentOffset.y > top + 1 { anchor = nil }
                    return
                }
                // From here the page follows the finger. When the list stands past
                // its top (the bounce this drag caught, or its own stretch), the
                // page starts as far down as the list shows.
                pulling = true
                base = max(0, top - contentOffset.y)
                if base > 0.5 {
                    start = translation
                    anchor = start
                }
            }
            let pull = base + translation - start
            if pull > 0 {
                if contentOffset.y != top { contentOffset.y = top }
                onPull?(pull)
            } else {
                pulling = false
                onPull?(0)
                anchor = nil
                base = 0
            }
        case .ended, .cancelled, .failed:
            if pulling {
                // No bounce of the list: the page takes the motion from here.
                setContentOffset(CGPoint(x: contentOffset.x, y: top), animated: false)
                onPullEnd?(pan.velocity(in: self).y)
            }
            pulling = false
            anchor = nil
            base = 0
        default:
            break
        }
    }

    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        if gestureRecognizer === panGestureRecognizer {
            if let acceptsDrag {
                let velocity = panGestureRecognizer.velocity(in: self).y
                let motion = velocity != 0 ? velocity : panGestureRecognizer.translation(in: self).y
                if !acceptsDrag(motion < 0) { return false }
            }
            let top = -adjustedContentInset.top
            let velocity = panGestureRecognizer.velocity(in: self)
            let downward = velocity.y > 0 && abs(velocity.y) > abs(velocity.x)
            // Resting at the top edge, a pull down belongs to the page's own drag.
            // In the bounce past the top the list keeps it: `tracked` hands the
            // motion to the page from exactly where the content shows. A drag up
            // stays with the list, bounce or not.
            if contentOffset.y <= top + 1, downward, top - contentOffset.y <= 0.5 {
                return false
            }
        }
        return super.gestureRecognizerShouldBegin(gestureRecognizer)
    }
}

/// Reports every change of its safe area, so Home can keep the pages pushed on
/// analytics (diagnostics, the log) clear of the status bar.
final class AnalyticsNavigationController: UINavigationController {
    var onSafeAreaChange: (() -> Void)?

    override func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()
        onSafeAreaChange?()
    }
}

/// The Home tab: the connection page and, one swipe up, analytics.
final class MinimalHomeViewController: UIViewController, UIScrollViewDelegate, UINavigationControllerDelegate, UIGestureRecognizerDelegate {
    private let pager = UIScrollView()
    private let connection = MinimalConnectionView()
    private let analytics = MinimalAnalyticsViewController()
    private lazy var analyticsNavigation: AnalyticsNavigationController = {
        let navigation = AnalyticsNavigationController(rootViewController: analytics)
        // UIKit may change its part of the insets at any time; follow it at once.
        navigation.onSafeAreaChange = { [weak self] in self?.applyAnalyticsInsets() }
        return navigation
    }()
    private var page = 0
    /// A programmatic page change is running its spring.
    private var animatingPage = false

    /// 3.5: the owner's own colours behind both pages (`Wallpaper`).
    private var wallpaper: UIImageView?
    /// 4.0.1 (the owner: Home's colours and the plain settings side by side were too sharp a
    /// change): under the bar of words one background lies behind both pages
    /// (`TrialRootViewController`), and Home draws none of its own.
    var sharedBackdrop = false

    private func applyWallpaper() {
        if sharedBackdrop {
            wallpaper?.removeFromSuperview()
            wallpaper = nil
            view.backgroundColor = .clear
        } else {
            Wallpaper.apply(to: view, holder: &wallpaper)
        }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        applyWallpaper()
        // 3.5: the connection events come while Home is up, so analytics has its
        // data the first time it is opened (they are prepared off the main thread
        // and drawn only while the page shows).
        App.shared.core.setConnectionsStreamed(true)
        // Paging is ours (see scrollViewWillEndDragging): the page settles with a
        // spring that carries the finger's speed, and while it does the new page
        // already takes touches, so a second swipe scrolls analytics at once
        // instead of being spent on stopping the pager's deceleration.
        pager.isPagingEnabled = false
        pager.decelerationRate = .fast
        pager.showsVerticalScrollIndicator = false
        pager.contentInsetAdjustmentBehavior = .never
        pager.delegate = self
        pager.bounces = false
        pager.delaysContentTouches = false
        let press = UILongPressGestureRecognizer(target: self, action: #selector(touchDown(_:)))
        press.minimumPressDuration = 0
        press.cancelsTouchesInView = false
        press.delaysTouchesBegan = false
        press.delaysTouchesEnded = false
        press.delegate = self
        pager.addGestureRecognizer(press)
        view.addSubview(pager)
        pager.addSubview(connection)
        analyticsNavigation.delegate = self
        backSwipe = BackSwipe.install(on: analyticsNavigation, delegate: false)
        // 3.13 (the owner: no swipe back from diagnostics to the log): iOS's own check of
        // its back swipe refused it here (the bar hidden at the root, a delegate of our
        // own); ours lets it begin whenever there is a page to go back to.
        analyticsNavigation.interactivePopGestureRecognizer?.delegate = popGate
        popGate.navigation = analyticsNavigation
        // PTLab 2.75 (the owner: back from diagnostics only from the edge): iOS 26's swipe
        // from anywhere on the page refused to begin for the same reason; the gate decides
        // only whether it begins, the rest (the page's scrolling) stays iOS's.
        if #available(iOS 26.0, *), let content = analyticsNavigation.interactiveContentPopGestureRecognizer {
            contentGate.navigation = analyticsNavigation
            contentGate.original = content.delegate
            contentGate.directional = true
            content.delegate = contentGate
        }
        analyticsNavigation.setNavigationBarHidden(true, animated: false)
        // The wallpaper shows through analytics too.
        analyticsNavigation.view.backgroundColor = .clear
        // PTLab 3.40: as `TrialRootViewController` has it.
        analyticsNavigation.view.tintAdjustmentMode = .normal
        addChild(analyticsNavigation)
        pager.addSubview(analyticsNavigation.view)
        analyticsNavigation.didMove(toParent: self)
        analytics.onPull = { [weak self] pull in self?.pullPage(pull) }
        analytics.onPullEnd = { [weak self] velocity in self?.releasePage(velocity) }
        analytics.acceptsDrag = { [weak self] upward in self?.analyticsTakesDrag(upward: upward) ?? true }
        analytics.isHeld = { [weak self] in self.map { $0.pullingPage || $0.pager.isDragging } ?? false }
        connection.onChooseServer = { [weak self] in
            self?.present(MinimalServersViewController.wrapped(), animated: true)
        }
        // PTLab 3.5 (the owner): the two page dots and their scrubber are gone — the bar of
        // words says where you are, and the dots did not go with it.
        Prefs.appearanceChanged.observe(self) { [weak self] in
            guard let self else { return }
            self.applyWallpaper()
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        ServersPanel.shared.home = self
        // What the app has to do as it starts comes first.
        ServersPanel.shared.wake(after: 1)
    }

    /// PTLab 3.39: it is what the screen shows, and nothing on it moves: there is time for something else (`ServersPanel`).
    /// 5.0 beta 10: nor is a finger on it, or has only just left it: what comes next may be a tap or a swipe.
    var isCalm: Bool {
        guard !touched, CACurrentMediaTime() - untouched > 0.5 else { return false }
        guard let window = viewIfLoaded?.window, presentedViewController == nil, page == 0, !pageMoving, meter == nil,
              pageAnimator == nil, !pageSpring.isRunning, !connection.isBusy else { return false }
        // Beside the settings: all of it is there.
        return abs(view.convert(view.bounds, to: window).minX) < 1
    }

    /// 3.6.21: the light and the dark theme have their own backgrounds.
    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        if previous?.userInterfaceStyle != traitCollection.userInterfaceStyle { applyWallpaper() }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        connection.safeInsets = view.safeAreaInsets
        analytics.pageInsets = view.safeAreaInsets
        let size = view.bounds.size
        if pager.frame.size != size {
            pager.frame = view.bounds
            pager.contentSize = CGSize(width: size.width, height: size.height * 2)
            connection.frame = CGRect(origin: .zero, size: size)
            analyticsNavigation.view.frame = CGRect(x: 0, y: size.height, width: size.width, height: size.height)
            pager.contentOffset = CGPoint(x: 0, y: CGFloat(page) * size.height)
        }
        applyAnalyticsInsets()
    }

    override func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()
        analytics.pageInsets = view.safeAreaInsets
        applyAnalyticsInsets()
    }

    /// The analytics list takes a drag only once its page is (nearly) in place
    /// and staying: a swipe while the page still moves, or while it heads back to
    /// the connection page, goes to the pager, which catches the page mid-way.
    ///
    /// 3.5.7 (the owner: after a quick swipe up from Home the page stopped dead
    /// at the top of analytics and the list did not move until the finger was
    /// lifted — the pager, already at its end, took the next swipe up): while the
    /// page still rises to analytics, a swipe up is the list's and scrolls on with
    /// its own momentum, as before 3.5; the page finishes its way meanwhile.
    private func analyticsTakesDrag(upward: Bool) -> Bool {
        let height = pager.bounds.height
        guard height > 0 else { return true }
        if pullingPage || pager.isDragging { return false }
        guard page == 1 else { return false }
        return upward || pager.contentOffset.y >= height * 0.92
    }

    private var pageMoving: Bool { animatingPage || pullingPage || pager.isDragging || pager.isDecelerating }
    /// The page follows a pull handed over by the analytics list.
    private var pullingPage = false

    /// PTLab 2.38: a pull from the analytics list while the page already springs home
    /// is left alone (it used to put the page back where the pull began).
    private var pullIgnored = false

    private func pullPage(_ pull: CGFloat) {
        let height = pager.bounds.height
        guard height > 0 else { return }
        if Self.keepsWayHome, !pullingPage, pull > 0, pageSpring.isRunning, pageSpring.target < 1 { pullIgnored = true }
        if pullIgnored { return }
        stopPageAnimator()
        if pageSpring.isRunning {
            pageSpring.stop()
            animatingPage = false
        }
        // The finger went back up past where the pull began: the list scrolls again,
        // and the page is settled (3.0.4 stayed «pulling» here until the next pull,
        // so the dots never faded and the page's insets were not applied).
        if pull <= 0 {
            guard pullingPage else { return }
            pullingPage = false
            pager.contentOffset = CGPoint(x: 0, y: height)
            setPage(1)
            settled()
            return
        }
        if !pullingPage {
            pullingPage = true
        }
        pager.contentOffset = CGPoint(x: 0, y: max(0, height - pull))
    }

    private func releasePage(_ velocity: CGFloat) {
        if pullIgnored {
            pullIgnored = false
            return
        }
        let height = pager.bounds.height
        guard pullingPage, height > 0 else { return }
        pullingPage = false
        let position = pager.contentOffset.y / height
        let next: Int
        if velocity > 300 { next = 0 } else if velocity < -300 { next = 1 } else { next = position < 0.5 ? 0 : 1 }
        // The page's offset moves against the finger.
        go(to: next, animated: true, velocity: -velocity)
    }

    /// The analytics page lives inside the pager, below the screen, so UIKit does
    /// not give it the status bar and tab bar insets of the screen. They are made
    /// up explicitly (as 1.5.0 did): only the part UIKit did not provide, and
    /// never while the page moves, so nothing shifts during the transition.
    private func applyAnalyticsInsets() {
        guard !pageMoving, view.window != nil else { return }
        let desired = view.safeAreaInsets
        let applied = analyticsNavigation.additionalSafeAreaInsets
        let actual = analyticsNavigation.view.safeAreaInsets
        let next = UIEdgeInsets(top: max(0, desired.top - (actual.top - applied.top)), left: 0,
                                bottom: max(0, desired.bottom - (actual.bottom - applied.bottom)), right: 0)
        guard abs(next.top - applied.top) > 0.5 || abs(next.bottom - applied.bottom) > 0.5 else { return }
        analyticsNavigation.additionalSafeAreaInsets = next
    }

    private func settled() {
        // The page stands: analytics may draw again (before it is told it shows).
        moveEnded()
        applyAnalyticsInsets()
        applyVisibility()
        if page == 0 { ServersPanel.shared.wake() }
    }

    /// The page's offset, stepped every frame (3.0.4; was a Core Animation spring,
    /// whose speed was lost when a finger caught the page mid-way and which jumped
    /// to its end value under a touch). Bounded to the two pages: no overshoot
    /// shows the wallpaper past the edge.
    private lazy var pageSpring = SpringDriver { [weak self] y in
        guard let self else { return }
        let limit = self.pager.contentSize.height - self.pager.bounds.height
        self.pager.contentOffset = CGPoint(x: 0, y: max(0, min(limit, y)))
    }

    #if LAB
    /// For the film (`LabFilm`).
    func labShow(_ page: Int) { go(to: page, animated: true, byTap: true) }
    #endif

    /// `velocity`: the page offset's speed in points per second (from the finger),
    /// carried into the spring.
    /// `byTap`: the tab's tap (see animatePage).
    private func go(to next: Int, animated: Bool, velocity: CGFloat = 0, feel: SpringDriver.Feel = .page, byTap: Bool = false) {
        guard pager.bounds.height > 0 else { return }
        // A Core Animation move still running stops where it shows; whatever comes
        // next starts from there.
        stopPageAnimator()
        // 3.5: leaving analytics, a fling of its list stops where it is (it ran on
        // to the end of the page under the moving page).
        if next == 0 { analytics.stopScrolling() }
        let target = CGFloat(next) * pager.bounds.height
        if animated, !UIAccessibility.isReduceMotionEnabled {
            animatingPage = true
            // A flick may be faster than the page can take without looking thrown.
            // 3.5.7: a page already moving keeps its speed into the new spring (a
            // second tap on the tab restarted it from rest).
            let carried = velocity == 0 && pageSpring.isRunning ? pageSpring.velocity : velocity
            let speed = max(-6000, min(6000, carried))
            let done: () -> Void = { [weak self] in
                guard let self else { return }
                self.animatingPage = false
                self.settled()
            }
            if byTap, carried == 0 {
                pageSpring.stop()
                animatePage(to: target, completion: done)
            } else {
                pageSpring.run(from: pager.contentOffset.y, to: target, velocity: speed, feel: feel, completion: done)
            }
        } else {
            pageSpring.stop()
            animatingPage = false
            pager.contentOffset = CGPoint(x: 0, y: target)
        }
        setPage(next)
    }

    /// 3.5.9 (the owner: the tab's way to Home still stuttered; the recording lost
    /// frames all through the page's move, while the list's own way up beside it
    /// ran clean): a move set off by a tap is a Core Animation spring, run by the
    /// render server, so no busy moment of the app's main thread can drop its
    /// frames. A finger stops it where it shows (`touchDown`); swipes keep the
    /// per-frame spring, which carries the finger's speed.
    private var pageAnimator: UIViewPropertyAnimator?

    private func animatePage(to target: CGFloat, completion: @escaping () -> Void) {
        let distance = target - pager.contentOffset.y
        guard abs(distance) > 0.5 else {
            pager.contentOffset = CGPoint(x: 0, y: target)
            completion()
            return
        }
        // Under way from the first frame, settling without a bounce.
        // 3.5.12 (the owner: too fast, it seemed to stutter): longer and gentler at its start.
        let timing = UISpringTimingParameters(dampingRatio: 1, initialVelocity: CGVector(dx: 0, dy: 0.6))
        let animator = UIViewPropertyAnimator(duration: 0.58, timingParameters: timing)
        animator.addAnimations { [weak self] in
            self?.pager.contentOffset = CGPoint(x: 0, y: target)
        }
        animator.addCompletion { [weak self, weak animator] _ in
            guard let self, let animator, self.pageAnimator === animator else { return }
            self.pageAnimator = nil
            completion()
        }
        pageAnimator = animator
        animator.startAnimation()
    }

    /// Ends a Core Animation move where it shows (no completion: whoever stops it goes on).
    private func stopPageAnimator() {
        guard let animator = pageAnimator else { return }
        pageAnimator = nil
        animator.stopAnimation(true)
        animatingPage = false
    }

    /// A finger came down anywhere on the pages: a tap's move stops under it
    /// before any drag reads the page's place.
    @objc private func touchDown(_ press: UILongPressGestureRecognizer) {
        touched = press.state == .began || press.state == .changed
        if !touched {
            untouched = CACurrentMediaTime()
            if page == 0 { ServersPanel.shared.wake(after: 0.55) }
        }
        switch press.state {
        case .began:
            if page == 0 { analytics.aboutToShow(onControl: connection.hasControl(at: press.location(in: connection))) }
            guard pageAnimator != nil else { return }
            stopPageAnimator()
            caughtPage = true
        case .ended, .cancelled, .failed:
            guard caughtPage else { return }
            caughtPage = false
            // A finger that held the page and let go without a swipe: the page goes
            // on to where it was heading (a swipe settles it itself).
            DispatchQueue.main.async { [weak self] in
                guard let self, !self.pageMoving, !self.pageSpring.isRunning, self.pageAnimator == nil else { return }
                let height = self.pager.bounds.height
                guard height > 0 else { return }
                if abs(self.pager.contentOffset.y - CGFloat(self.page) * height) > 0.5 {
                    self.go(to: self.page, animated: true)
                } else {
                    self.settled()
                }
            }
        default:
            break
        }
    }

    private var caughtPage = false
    /// A finger is on one of the two pages; when the last one left.
    private var touched = false, untouched: CFTimeInterval = 0

    // MARK: 3.5.10 — a page change: analytics holds still until the page stands

    /// Watches for the page to stand still. 3.6.12: it no longer times the frames
    /// nor writes «Переход страницы…» to the service log (that measurement found
    /// the jerks long ago).
    private var meter: CADisplayLink?

    /// The page began to move: analytics stops updating until it stands still.
    /// PTLab 2.60: the pages fall apart into particles and gather while they move.
    private var particles: PageParticles?
    /// PTLab 2.67: our own way back in analytics (`BackSwipe`).
    private var backSwipe: BackSwipe?

    func navigationController(_: UINavigationController, animationControllerFor operation: UINavigationController.Operation,
                              from: UIViewController, to: UIViewController) -> UIViewControllerAnimatedTransitioning? {
        backSwipe?.animator(for: operation, from: from, to: to)
    }

    func navigationController(_: UINavigationController, interactionControllerFor _: UIViewControllerAnimatedTransitioning) -> UIViewControllerInteractiveTransitioning? {
        backSwipe?.interaction
    }
    /// The page the particles' page was (0 Home, 1 analytics).
    private var particlesFrom = 0

    private func moveStarted() {
        guard meter == nil else { return }
        if PageParticles.enabled, particles == nil, analyticsNavigation.viewControllers.count == 1 {
            // The page that was standing (the move has only just begun).
            let height = max(1, pager.bounds.height)
            particlesFrom = pager.contentOffset.y < height / 2 ? 0 : 1
            particles = PageParticles(in: view, above: pager, top: connection, bottom: analyticsNavigation.view, from: particlesFrom)
            updateParticles()
        }
        analytics.moving = true
        let link = CADisplayLink(target: FrameMeterProxy(self), selector: #selector(FrameMeterProxy.tick(_:)))
        link.preferredFrameRateRange = .full
        link.add(to: .main, forMode: .common)
        meter = link
    }

    fileprivate func meterTick(_: CADisplayLink) {
        updateParticles()
        if !pageMoving { moveEnded() }
    }

    private func updateParticles() {
        guard let particles, pager.bounds.height > 0 else { return }
        // A tap's move runs in Core Animation: where the page shows, not where it is going.
        let y = pager.layer.presentation()?.bounds.origin.y ?? pager.contentOffset.y
        particles.update(y / pager.bounds.height)
    }

    private func moveEnded() {
        particles?.finish()
        particles = nil
        guard let link = meter else { return }
        link.invalidate()
        meter = nil
        analytics.moving = false
    }

    /// During a page change only the page moves; the analytics streams and timer
    /// switch when the page has settled, so the core's reconnect and the first
    /// redraws never land in the middle of the motion.
    private func setPage(_ next: Int) {
        guard next != page else { return }
        page = next
        if !pageMoving { applyVisibility() }
    }

    private var analyticsShown = false

    private func applyVisibility() {
        let visible = page == 1
        guard visible != analyticsShown else { return }
        analyticsShown = visible
        analytics.setVisible(visible)
    }

    /// PTLab 2.38 (the owner's recording: a second swipe down while the page was already
    /// on its way home dragged its last stretch with the finger in a frame — a jolt):
    /// a swipe the way the page already goes leaves the spring to finish (a little
    /// faster for it); only a swipe back the other way catches the page, where it shows.
    /// 3.8: in the app too.
    static let keepsWayHome = true

    /// The page is springing home and this swipe goes home too.
    private func swipeFollowsWayHome(_ pan: UIPanGestureRecognizer) -> Bool {
        guard Self.keepsWayHome, pageSpring.isRunning, pageSpring.target < 1 else { return false }
        return pan.velocity(in: pager).y > 0
    }

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        guard scrollView === pager else { return }
        if swipeFollowsWayHome(pager.panGestureRecognizer) {
            // Not taken: the drag is cancelled, the spring goes on with its speed.
            pager.panGestureRecognizer.isEnabled = false
            pager.panGestureRecognizer.isEnabled = true
            pageSpring.run(from: pager.contentOffset.y, to: 0, velocity: min(pageSpring.velocity, -1200), feel: .page) { [weak self] in
                guard let self else { return }
                self.animatingPage = false
                self.settled()
            }
            return
        }
        // Caught mid-way: the page is where it shows; the finger takes it from there.
        stopPageAnimator()
        if pageSpring.isRunning {
            pageSpring.stop()
            animatingPage = false
        }
    }

    func scrollViewWillEndDragging(_ scrollView: UIScrollView, withVelocity velocity: CGPoint, targetContentOffset: UnsafeMutablePointer<CGPoint>) {
        guard scrollView === pager, pager.bounds.height > 0 else { return }
        // velocity is in points per millisecond here.
        let speed = velocity.y * 1000
        let position = pager.contentOffset.y / pager.bounds.height
        let next: Int
        if speed > 300 { next = 1 } else if speed < -300 { next = 0 } else { next = position > 0.5 ? 1 : 0 }
        // No deceleration: the spring takes it from here, on the next turn (the
        // scroll view finishes its own end of drag first).
        targetContentOffset.pointee = pager.contentOffset
        DispatchQueue.main.async { self.go(to: next, animated: true, velocity: speed) }
    }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        guard scrollView === pager, !decelerate, !animatingPage, !pageSpring.isRunning, pageAnimator == nil else { return }
        // A drag that ended exactly on a page.
        if pager.contentOffset.y.truncatingRemainder(dividingBy: max(1, pager.bounds.height)) == 0 { settled() }
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        guard scrollView === pager else { return }
        settled()
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        if scrollView === pager, pageMoving { moveStarted() }
        guard scrollView === pager, pager.bounds.height > 0, pager.isDragging || pullingPage else { return }
        setPage(pager.contentOffset.y > pager.bounds.height / 2 ? 1 : 0)
    }

    /// Tapping Home again: close an open analytics child page, then scroll
    /// analytics to the top, then return to the connection page.
    ///
    /// 3.5.7: both quick (the owner: slow, and two quick taps jerked). A second
    /// tap while the list is still on its way up goes to the connection page at
    /// once; the list finishes its way up under the leaving page.
    func reselect() {
        // 3.13 (the owner: from diagnostics a tap went to analytics, not back to the log):
        // a page opened from analytics is treated as Settings treats its pages — not at its
        // top, it goes up first; at its top, one page back, not to the root.
        if analyticsNavigation.viewControllers.count > 1 {
            if let page = analyticsNavigation.topViewController, let scroll = MinimalRootViewController.scrollView(in: page),
               scroll.contentOffset.y > -scroll.adjustedContentInset.top + 1, !scroll.isSpringingToTop {
                scroll.springToTop()
            } else {
                analyticsNavigation.popViewController(animated: true)
            }
        } else if page == 1, !analytics.isAtTop, !analytics.isScrollingToTop {
            analytics.scrollToTop()
        } else if page == 1 {
            go(to: 0, animated: true, byTap: true)
        }
    }

    private let popGate = BackPopGate()
    private let contentGate = BackPopGate()

    /// The touch-down watcher never takes a touch from anyone.
    func gestureRecognizer(_: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith _: UIGestureRecognizer) -> Bool { true }

    func navigationController(_ navigationController: UINavigationController, willShow viewController: UIViewController, animated: Bool) {
        let isRoot = viewController === analytics
        pager.isScrollEnabled = isRoot
        // PTLab 3.19: a page past analytics has its own bar (`PageBar`); iOS's stays hidden.
        if BackSwipe.pageBars, backSwipe != nil {
            PageBar.install(on: viewController, in: navigationController)
            if !navigationController.isNavigationBarHidden { navigationController.setNavigationBarHidden(true, animated: false) }
            return
        }
        // 3.8 beta 5 (the owner: two quick swipes back left the back arrow on analytics;
        // iOS's own apps never do): the bar is not hidden as a move back begins — iOS
        // takes the arrow away itself, as in Settings — only once analytics is shown
        // (`didShow`). Going in, it shows at once.
        // PTLab 3.9: going in from analytics, our move shows the bar (its picture rides on the page).
        let ours = animated && backSwipe?.pushesBar(from: analytics) == true && navigationController.viewControllers.count == 2
            && navigationController.isNavigationBarHidden
        if !isRoot, !ours { navigationController.setNavigationBarHidden(false, animated: animated) }
        // 3.8.1 (the owner: analytics came in dimmed for its first second, and brightened
        // with a jump): the bar now fades with the move back, still there (not hidden
        // in the middle of it — that left the arrow behind), and goes when it ends.
        if isRoot, !navigationController.isNavigationBarHidden, let coordinator = navigationController.transitionCoordinator {
            let bar = navigationController.navigationBar
            coordinator.animate(alongsideTransition: { _ in bar.alpha = 0 }, completion: { [weak navigationController] context in
                if !context.isCancelled, navigationController?.topViewController === viewController {
                    navigationController?.setNavigationBarHidden(true, animated: false)
                }
                bar.alpha = 1
            })
        }
        // 3.8.5: 3.8.4 hid iOS's dimming view going back to analytics — in iOS 26 it also
        // holds the page leaving (the log vanished at the first touch of a swipe). Undone.
        // 3.10.3 (the owner, after three tries and the logs of PTLab 2.46–2.49): the dimming
        // going back is iOS's own — its dimming view also holds the leaving page, and
        // hiding or clearing it took the log away. Left as iOS draws it; a back swipe of
        // our own is for later.
    }

    /// 3.8 beta 5 (the owner: two quick swipes back from diagnostics left the log's back
    /// button standing on analytics): once a move has ended (or a swipe back was let go),
    /// the bar is as the page shown wants it. Swipes are never held back (the owner).
    func navigationController(_ navigationController: UINavigationController, didShow viewController: UIViewController, animated _: Bool) {
        let isRoot = viewController === analytics
        backSwipe?.refresh()
        let hidden = isRoot || (BackSwipe.pageBars && backSwipe != nil)
        if navigationController.isNavigationBarHidden != hidden { navigationController.setNavigationBarHidden(hidden, animated: false) }
        pager.isScrollEnabled = isRoot
    }
}

/// Keeps the frame meter's display link from holding Home.
private final class FrameMeterProxy: NSObject {
    weak var owner: MinimalHomeViewController?
    init(_ owner: MinimalHomeViewController) {
        self.owner = owner
        super.init()
    }

    @objc func tick(_ link: CADisplayLink) {
        guard let owner else { link.invalidate(); return }
        owner.meterTick(link)
    }
}

/// Big round power button, state line and the server capsule, as 1.5.0's
/// `AnywhereConnectionView`: glass controls, centred on the screen.
final class MinimalConnectionView: UIView {
    var onChooseServer: (() -> Void)?
    /// Safe area of the page (status bar, tab bar).
    var safeInsets: UIEdgeInsets = .zero {
        didSet { if safeInsets != oldValue { setNeedsLayout() } }
    }

    private let button = TapControl()
    private let buttonGlass = ControlGlassView(circle: true)
    /// 3.6.6 (the owner, chosen in PTLab): the power mark that opens into the
    /// logo's tunnel arch (`TunnelGlyph`); 3.5–3.6.5 had `SwitchGlyph`.
    private let power = TunnelGlyph()
    /// PTLab 2.69: the plate's water and rim light (`ConnectDecor`).
    private let decor = ConnectDecor()
    private let spinner = UIActivityIndicatorView(style: .medium)
    private let status = UILabel(font: Theme.font(.headline), color: .secondaryLabel)
    private lazy var statusRow = UIStackView(.horizontal, spacing: 8, alignment: .center, [spinner, status])
    private let capsule = TapControl()
    private let capsuleGlass = ControlGlassView(circle: false)
    private let flag = UILabel(font: .systemFont(ofSize: 21))
    private let mark = UIImageView(image: MinimalIcons.unplaced(26))
    private let name = UILabel(font: Theme.font(17, .medium))
    /// 3.5 beta 2 (the owner: the capsule wanted something at its end, not the
    /// old up-and-down chevrons): the server's delay, and a small chevron up — the
    /// servers come up from below.
    private let delay = UILabel(font: Theme.digits(15, .regular), color: .secondaryLabel)
    private let opener = UIImageView(image: UIImage(systemName: "chevron.up", withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold)))
    private lazy var capsuleRow = UIStackView(.horizontal, spacing: 8, alignment: .center, [flag, mark, name, autoSign, chainSign, Self.filler(), delay, opener])
    /// PTLab 3.43 (the owner, 29.12): the server was chosen by «Автовыбор»: its sign after the name.
    private let autoSign = UIImageView(image: shuffle)
    private static let shuffle = sign("shuffle", 13)
    /// 5.0 beta 8 (the owner): the server goes through another one first (`ServerChains`).
    private let chainSign = UIImageView(image: sign("link", 13))

    private static func sign(_ name: String, _ size: CGFloat) -> UIImage? {
        UIImage(systemName: name, withConfiguration: UIImage.SymbolConfiguration(pointSize: size, weight: .semibold))
    }

    /// «Автовыбор» with the VPN off: the server is chosen as it connects.
    private var waits: Bool { App.shared.auto.isOn && !App.shared.auto.rests && shown == .disconnected }

    /// Takes all the room that is left, so that the sign stands right after the name.
    private static func filler() -> UIView {
        let view = UIView()
        let wide = view.widthAnchor.constraint(equalToConstant: 2000)
        wide.priority = UILayoutPriority(100)
        wide.isActive = true
        return view
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        button.ripple = true
        // 3.9 (the owner): 40 % was a little small — 60 %. 3.11.4 (the owner: much bigger,
        // a little less than before 3.8.5, which reached ~1.3 of the button): 1.05.
        button.rippleSpot = 1.05
        button.addSubview(buttonGlass)
        button.addSubview(decor)
        for view in [power] as [UIView] {
            view.isUserInteractionEnabled = false
            button.addSubview(view)
        }
        button.accessibilityLabel = L("Подключение")
        button.onTap = { [weak self] in
            // Without a subscription the button leads to the server panel, as in 1.5.0.
            if App.shared.library.activeSubscription == nil { self?.onChooseServer?() } else { App.shared.toggleConnection() }
        }
        spinner.transform = CGAffineTransform(scaleX: 0.7, y: 0.7)
        spinner.hidesWhenStopped = true
        status.textAlignment = .center

        capsule.ripple = true
        capsule.addSubview(capsuleGlass)
        mark.tintColor = .label
        mark.contentMode = .scaleAspectFit
        flag.textAlignment = .center
        for view in [flag, mark] as [UIView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([view.widthAnchor.constraint(equalToConstant: 26), view.heightAnchor.constraint(equalToConstant: 26)])
        }
        name.lineBreakMode = .byTruncatingTail
        name.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        delay.setContentHuggingPriority(.required, for: .horizontal)
        delay.setContentCompressionResistancePriority(.required, for: .horizontal)
        opener.tintColor = .tertiaryLabel
        opener.contentMode = .center
        opener.setContentHuggingPriority(.required, for: .horizontal)
        capsuleRow.setCustomSpacing(10, after: delay)
        for sign in [autoSign, chainSign] {
            sign.tintColor = .secondaryLabel
            sign.setContentHuggingPriority(.required, for: .horizontal)
            sign.setContentCompressionResistancePriority(.required, for: .horizontal)
            sign.isHidden = true
        }
        capsuleRow.isUserInteractionEnabled = false
        capsule.addSubview(capsuleRow)
        capsule.onTap = { [weak self] in Haptics.tap(); self?.onChooseServer?() }

        for view in [button, statusRow, capsule] as [UIView] { addSubview(view) }
        restyle()
        App.shared.tunnel.state.observe(self) { [weak self] _ in self?.show() }
        App.shared.tunnel.loaded.observe(self, fireNow: false) { [weak self] _ in self?.show() }
        App.shared.health.state.observe(self, fireNow: false) { [weak self] _ in self?.showRing(animated: true) }
        App.shared.store.library.observe(self) { [weak self] _ in self?.showServer() }
        App.shared.latency.changed.observe(self, fireNow: false) { [weak self] _ in self?.showDelay() }
        App.shared.auto.changed.observe(self) { [weak self] in self?.showServer() }
        App.shared.auto.told.observe(self, fireNow: false) { [weak self] _ in self?.showRing(animated: true) }
        App.shared.networks.changed.observe(self) { [weak self] in
            self?.showServer()
            self?.showRing(animated: true)
        }
        App.shared.networks.told.observe(self, fireNow: false) { [weak self] _ in self?.showRing(animated: true) }
        App.shared.chainsChanged.observe(self) { [weak self] in self?.showServer() }
        // 3.5 beta 4 (the owner): the chevron points down while the servers are open.
        MinimalServersViewController.shown.observe(self) { [weak self] open in self?.pointOpener(down: open) }
        Prefs.appearanceChanged.observe(self) { [weak self] in
            self?.restyle()
            self?.showServer()
        }
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    private func restyle() {
        status.font = Theme.font(.headline)
        name.font = Theme.font(17, .medium)
        name.textColor = Theme.text
        setNeedsLayout()
    }

    /// The connect button or the server is there.
    func hasControl(at point: CGPoint) -> Bool { button.frame.contains(point) || capsule.frame.contains(point) }

    /// The mark on the button moves, the VPN comes or goes, or a finger is on one of the two.
    var isBusy: Bool { power.isRunning || App.shared.tunnel.state.value.isBusy || button.isTracking || capsule.isTracking }

    /// 1.5.0 `AnywhereControlLayout`: the group and the capsule, `12 %` of the height
    /// apart (20…100 pt), centred on the screen and kept inside the safe area.
    override func layoutSubviews() {
        super.layoutSubviews()
        let side: CGFloat = 140
        var statusSize = statusRow.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
        // What «Автовыбор» tells is longer than the rest.
        statusSize.width = min(statusSize.width, bounds.width - 32)
        let groupHeight = side + 20 + statusSize.height
        let capsuleWidth = min(bounds.width - 32, 500)
        let capsuleHeight = 16 + max(26, ceil(name.font.lineHeight)) + 16
        let area = bounds.inset(by: safeInsets)
        let room = area.height - groupHeight - capsuleHeight
        let ideal = min(max(area.height * 0.12, 20), 100)
        let spacing = max(min(ideal, room), 20)
        let contentHeight = groupHeight + spacing + capsuleHeight
        var top = max(area.minY, min(bounds.midY - contentHeight / 2, area.maxY - contentHeight))
        // PTLab 2.85 (the owner: with the bar of words on top, the page looked gathered at its
        // top): the button and the capsule a little lower.
        if Trial.bar != .off { top = min(top + 32, area.maxY - contentHeight) }

        button.bounds = CGRect(x: 0, y: 0, width: side, height: side)
        button.center = CGPoint(x: bounds.midX, y: top + side / 2)
        buttonGlass.frame = button.bounds
        decor.frame = button.bounds
        let glyph = TunnelGlyph.size
        power.frame = CGRect(x: (side - glyph.width) / 2, y: (side - glyph.height) / 2, width: glyph.width, height: glyph.height)
        statusRow.frame = CGRect(x: bounds.midX - statusSize.width / 2, y: top + side + 20, width: statusSize.width, height: statusSize.height)
        // bounds and center, never frame: the press scales the capsule, and a frame
        // set under a transform moved it (the jump on tap).
        capsule.bounds = CGRect(x: 0, y: 0, width: capsuleWidth, height: capsuleHeight)
        capsule.center = CGPoint(x: bounds.midX, y: top + groupHeight + spacing + capsuleHeight / 2)
        capsuleGlass.frame = capsule.bounds
        capsuleRow.frame = capsule.bounds.insetBy(dx: 16, dy: 16)
    }

    /// What the button says; nil: nothing yet.
    private var shown: TunnelState?

    /// PTLab 3.36 (the owner: with the VPN long on, the button played its animation each time the app
    /// was opened): only what happens now is seen happening. What the app finds as it starts, after it
    /// was unloaded, say, or as it comes back is there at once.
    private func show() {
        let tunnel = App.shared.tunnel
        var state = tunnel.state.value
        // Until the system tells: as the VPN was left.
        if state == .disconnected, !tunnel.loaded.value, tunnel.leftOn { state = .connected }
        guard state != shown else { return }
        let found = shown == nil || tunnel.catchingUp && !state.isBusy || shown == .disconnected && state == .connected
        shown = state
        switch state {
        case .connected: status.text = L("Подключено")
        case .connecting: status.text = L("Подключение…")
        case .disconnecting: status.text = L("Отключение…")
        case .reasserting: status.text = L("Смена сервера…")
        case .disconnected: status.text = L("Не подключено")
        }
        showRing(animated: !found && window != nil)
        if state.isBusy { spinner.startAnimating() } else { spinner.stopAnimating() }
        button.accessibilityLabel = state.isOn ? L("Отключить") : L("Подключить")
        button.accessibilityValue = status.text
        setNeedsLayout()
        // Off, «Автовыбор» has not chosen its server yet.
        showServer()
    }

    private func showRing(animated: Bool) {
        let look: TunnelGlyph.Look
        switch shown ?? .disconnected {
        case .disconnected: look = .off
        // Yellow while it comes up or changes server (the mark's colours since 3.5 beta 4).
        case .connecting, .reasserting: look = .connecting
        case .disconnecting: look = .stopping
        // 3.5.4 (the owner: «Подключено» stood beside a running ring for seconds):
        // green as soon as the system says connected; red only when tests through
        // the server fail (two in a row).
        case .connected:
            // 5.0 beta 8: on, and nothing is hidden on this network: it must not look as though it were.
            let direct = App.shared.networks.isDirect, failing = !direct && App.shared.health.state.value == .failing
            look = direct ? .off : failing ? .failing : .on
            let text = direct ? L("Трафик идёт напрямую") : failing ? L("Сервер не отвечает") : Self.told ?? L("Подключено")
            if status.text != text {
                // What «Автовыбор» tells comes and goes in sight.
                if animated, window != nil {
                    UIView.transition(with: statusRow, duration: 0.3, options: [.transitionCrossDissolve, .allowUserInteraction]) {
                        self.status.text = text
                        self.setNeedsLayout()
                        self.layoutIfNeeded()
                    }
                } else {
                    status.text = text
                    setNeedsLayout()
                }
                button.accessibilityValue = text
            }
        }
        power.show(look, animated: animated)
        decor.show(look, animated: animated)
    }

    /// Why the server has just changed by itself, under the button for a few seconds.
    private static var told: String? {
        if App.shared.networks.told.value { return L("Сменилась сеть") }
        switch App.shared.auto.told.value {
        case .silent: return L("Прежний сервер не отвечал")
        case .faster: return L("Нашёлся сервер быстрее")
        case .out, nil: return nil
        }
    }

    /// Whose the capsule's words are, as shown (PTLab 3.43).
    private var shownServer: (words: String, auto: Bool)?

    private func showServer() {
        // Chosen by itself, in sight: it is seen changing. One chosen by hand is there at once, as before.
        let networks = App.shared.networks, library = App.shared.library, was = shownServer
        let auto = App.shared.auto.isOn || networks.way != nil
        let words = networks.isDirect ? "direct" : waits ? "" : "\(library.activeSubscriptionID ?? 0)|\(library.activeNode?.id ?? "")"
        shownServer = (words, auto)
        guard let was, was != (words, auto), was.auto || auto, window != nil else {
            fillServer()
            return
        }
        UIView.transition(with: capsuleRow, duration: 0.25, options: [.transitionCrossDissolve, .allowUserInteraction]) {
            self.fillServer()
            self.capsuleRow.layoutIfNeeded()
        }
    }

    private func fillServer() {
        let library = App.shared.library
        // Set again, the same text would be laid out and drawn once more.
        func show(name text: String, flag emoji: String?) {
            if name.text != text { name.text = text }
            if flag.text != emoji { flag.text = emoji }
            flag.hide(emoji == nil)
            mark.hide(emoji != nil)
        }
        guard let subscription = library.activeSubscription, let node = library.activeNode else {
            show(name: L("Выбрать сервер"), flag: nil)
            autoSign.hide(true)
            chainSign.hide(true)
            mark.image = UIImage(systemName: "plus.circle.fill")
            mark.tintColor = Theme.accentInk
            showDelay()
            return
        }
        let label = App.shared.store.label(of: node, in: subscription)
        // One that goes through another is no choice of «Автовыбор»: it rests while that one is in use.
        let chained = App.shared.store.isChained, auto = App.shared.auto.isOn && !chained, networks = App.shared.networks, place = networks.place
        // 5.0 beta 8: past the VPN on this network, whose sign it is, or by the traffic's mode.
        if networks.isDirect {
            autoSign.hide(true)
            chainSign.hide(true)
            capsule.accessibilityValue = place == nil ? L("Режим трафика") : L("Сервер для каждой сети")
            show(name: L("Без VPN"), flag: nil)
            mark.image = Self.sign(place.map(NetworkServers.sign) ?? TrafficMode.sign, 18)
            mark.tintColor = .secondaryLabel
            showDelay()
            return
        }
        // The network's own server: the network's sign in the place of «Автовыбор»'s.
        let own = place != nil && networks.way != .direct
        if own, let place { autoSign.image = Self.sign(NetworkServers.sign(place), 13) } else if autoSign.image != Self.shuffle { autoSign.image = Self.shuffle }
        autoSign.hide(waits || !(own || auto))
        // 5.0 beta 8: it goes through another server first.
        chainSign.hide(waits || !chained)
        capsule.accessibilityValue = own ? L("Сервер для каждой сети") : auto && !waits ? L("Автовыбор") : chained ? L("Цепочка серверов") : nil
        guard !waits else {
            show(name: L("Автовыбор"), flag: nil)
            mark.image = Self.sign("shuffle", 18)
            mark.tintColor = AutoSelectCard.tint
            showDelay()
            return
        }
        show(name: label.text, flag: Theme.flag(label.countryCode))
        // No flag: 3.6.7 (the owner) the mark of a server whose country is
        // unknown (the app's mark is on the connection button now).
        if !mark.isHidden {
            mark.image = MinimalIcons.unplaced(26)
            mark.tintColor = .label
        }
        showDelay()
    }

    private func pointOpener(down: Bool) {
        let turn = down ? CGAffineTransform(rotationAngle: .pi) : .identity
        guard opener.transform != turn else { return }
        guard window != nil, !UIAccessibility.isReduceMotionEnabled else { opener.transform = turn; return }
        UIView.animate(withDuration: 0.45, delay: 0, usingSpringWithDamping: 0.8, initialSpringVelocity: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
            // A hair off the half turn, so it turns the same way (clockwise) each time.
            self.opener.transform = down ? CGAffineTransform(rotationAngle: .pi - 0.0001) : .identity
        }
    }

    /// The chosen server's last delay; nothing until it has one.
    private func showDelay() {
        let library = App.shared.library
        var text: String?
        if !waits, !App.shared.networks.isDirect, let subscription = library.activeSubscription, let node = library.activeNode,
           case let .delay(value)? = App.shared.latency.entry(subscription.id, node.id)?.result {
            text = "\(value) ms"
        }
        guard delay.text != text else { return }
        delay.text = text
        delay.hide(text == nil)
    }
}

/// 3.13: lets iOS's back swipe begin whenever there is a page to go back to and no
/// move is running (iOS's own check refused it from diagnostics).
final class BackPopGate: NSObject, UIGestureRecognizerDelegate {
    weak var navigation: UINavigationController?
    /// iOS's own delegate of the gesture: everything but the start is handed to it.
    weak var original: UIGestureRecognizerDelegate?
    /// Only a finger going right (the swipe from anywhere on the page).
    var directional = false

    func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
        guard let navigation, navigation.viewControllers.count > 1, navigation.transitionCoordinator == nil else { return false }
        guard directional, let pan = gesture as? UIPanGestureRecognizer else { return true }
        let velocity = pan.velocity(in: navigation.view)
        return velocity.x > 0 && velocity.x > abs(velocity.y) * 1.2
    }

    override func responds(to selector: Selector!) -> Bool {
        if super.responds(to: selector) { return true }
        return original?.responds(to: selector) ?? false
    }

    override func forwardingTarget(for selector: Selector!) -> Any? {
        if let original, original.responds(to: selector) { return original }
        return super.forwardingTarget(for: selector)
    }

}
