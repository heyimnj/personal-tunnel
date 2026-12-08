import UIKit

/// PTLab 2.67 (the owner: «our own back swipe, in PTLab»): going back is ours, not
/// iOS's — iOS dims the page under the one leaving, and its dimming view also holds the
/// page that leaves, so it could not be taken away (3.8.4–3.10.3). Ours has no dimming:
/// the page leaves to the right with a soft shadow at its edge, the page under it comes
/// out from a little to the left. A swipe to the right anywhere on the page takes it
/// back (as iOS 26 does), unless it starts on something that scrolls sideways and can
/// still go left; let go, it finishes or goes back with the finger's speed.
final class BackSwipe: NSObject, UIViewControllerAnimatedTransitioning, UIGestureRecognizerDelegate, UINavigationControllerDelegate {
    static let key = "pt.lab.backSwipe"

    static var enabled: Bool {
        #if LAB
        UserDefaults.standard.object(forKey: key) == nil ? true : UserDefaults.standard.bool(forKey: key)
        #else
        false
        #endif
    }

    private weak var navigation: UINavigationController?
    private let pan = UIPanGestureRecognizer()
    /// The finger's going back, while it holds.
    private(set) var interaction: UIPercentDrivenInteractiveTransition?

    /// Puts our way back on `navigation`; nil when it is off (iOS's own stays).
    /// `delegate`: it becomes the controller's delegate (when nothing else is).
    static func install(on navigation: UINavigationController, delegate: Bool) -> BackSwipe? {
        guard enabled else { return nil }
        let swipe = BackSwipe()
        swipe.navigation = navigation
        swipe.pan.addTarget(swipe, action: #selector(panned(_:)))
        swipe.pan.delegate = swipe
        swipe.pan.maximumNumberOfTouches = 1
        navigation.view.addGestureRecognizer(swipe.pan)
        swipe.probe.addTarget(swipe, action: #selector(probed(_:)))
        swipe.probe.delegate = swipe
        swipe.probe.cancelsTouchesInView = false
        swipe.probe.delaysTouchesBegan = false
        swipe.probe.delaysTouchesEnded = false
        navigation.view.addGestureRecognizer(swipe.probe)
        if delegate { navigation.delegate = swipe }
        swipe.refresh()
        return swipe
    }

    /// PTLab 2.68 (the owner: only where iOS dims — back to analytics from the log): ours
    /// only for the way back to the first page; deeper, iOS's own as everywhere else.
    /// Called as the pages change (`willShow` / `didShow`).
    /// PTLab 2.76 (the owner: in 2.75 neither diagnostics → log nor log → analytics went
    /// back from the middle of the page): ours on every page with one to go back to.
    func refresh() {
        guard let navigation else { return }
        let ours = navigation.viewControllers.count >= 2
        pan.isEnabled = ours
        navigation.interactivePopGestureRecognizer?.isEnabled = !ours
        if #available(iOS 26.0, *) { navigation.interactiveContentPopGestureRecognizer?.isEnabled = !ours }
    }

    /// For a delegate of its own to hand on (`navigationController(_:animationControllerFor:…)`):
    /// ours for a way back to the first page, iOS's for any other.
    func animator(for operation: UINavigationController.Operation, to: UIViewController) -> UIViewControllerAnimatedTransitioning? {
        // Ours for our swipe (any depth) and for a way back to the first page; a tap on
        // «back» deeper keeps iOS's move.
        operation == .pop && (interaction != nil || to === navigation?.viewControllers.first) ? self : nil
    }

    // MARK: UINavigationControllerDelegate (when it is the delegate)

    func navigationController(_: UINavigationController, animationControllerFor operation: UINavigationController.Operation,
                              from _: UIViewController, to: UIViewController) -> UIViewControllerAnimatedTransitioning? {
        animator(for: operation, to: to)
    }

    func navigationController(_: UINavigationController, didShow _: UIViewController, animated _: Bool) { refresh() }

    func navigationController(_: UINavigationController, interactionControllerFor _: UIViewControllerAnimatedTransitioning) -> UIViewControllerInteractiveTransitioning? {
        interaction
    }

    // MARK: The swipe

    func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
        if gesture === probe { return true }
        guard let navigation, navigation.viewControllers.count > 1, navigation.transitionCoordinator == nil else {
            probeNote = "нет страницы для возврата или идёт переход"
            return false
        }
        let velocity = pan.velocity(in: navigation.view)
        let begins = velocity.x > 0 && velocity.x > abs(velocity.y) * 1.2
        probeNote = begins ? "наш жест начался" : String(format: "наш жест не начался: скорость x %.0f, y %.0f", velocity.x, velocity.y)
        return begins
    }

    // MARK: PTLab 2.76 — why a swipe to the right did not go back

    /// Watches every touch with the page's own gestures (never takes one): a swipe to the
    /// right that did not go back writes to the service log what took it instead.
    private let probe = UIPanGestureRecognizer()
    private var probeNote: String?
    private var probeStart: (pages: Int, view: UIView?)?
    private var probeRivals: Set<String> = []

    func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith _: UIGestureRecognizer) -> Bool {
        gesture === probe
    }

    @objc private func probed(_ gesture: UIPanGestureRecognizer) {
        guard let navigation else { return }
        switch gesture.state {
        case .began:
            probeNote = probeNote ?? "наш жест не спрошен"
            let point = gesture.location(in: navigation.view)
            probeStart = (navigation.viewControllers.count, navigation.view.hitTest(point, with: nil))
            probeRivals = []
            noteRivals(from: probeStart?.view)
        case .changed:
            noteRivals(from: probeStart?.view)
        case .ended, .cancelled:
            defer { probeStart = nil; probeNote = nil }
            guard let start = probeStart, start.pages > 1 else { return }
            let move = gesture.translation(in: navigation.view)
            guard move.x > 60, move.x > abs(move.y) * 1.5 else { return }
            // Went back: nothing to say.
            if navigation.viewControllers.count < start.pages || navigation.transitionCoordinator != nil { return }
            let page = navigation.topViewController?.title ?? String(describing: type(of: navigation.topViewController as Any))
            let rivals = probeRivals.isEmpty ? "никто" : probeRivals.sorted().joined(separator: ", ")
            let edge = gesture.location(in: navigation.view).x - move.x
            App.shared.core.note(String(format: "[свайп] вправо на «%@» с x=%.0f не стал «назад»: %@; жест взяли: %@", page, edge, probeNote ?? "—", rivals), level: 3)
        default:
            break
        }
    }

    /// The gestures that have begun on the way from the touched view up to the window.
    private func noteRivals(from view: UIView?) {
        var current = view
        while let view = current {
            for other in view.gestureRecognizers ?? [] where other !== probe && other !== pan {
                if other.state == .began || other.state == .changed || other.state == .ended {
                    probeRivals.insert("\(type(of: other)) на \(type(of: view))")
                }
            }
            current = view.superview
        }
    }

    /// PTLab 2.68 (the owner: «only from the left edge»): a page's vertical scrolling took
    /// the touch first. Its pan now waits for ours, which gives up at once unless the
    /// finger goes right (`gestureRecognizerShouldBegin`).
    /// PTLab 2.76: every drag on the page waits for ours (not only a scroll's), unless it
    /// scrolls sideways and can still go left.
    func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
        guard gesture === pan, other !== probe, other is UIPanGestureRecognizer,
              let view = other.view, let root = navigation?.view, view.isDescendant(of: root) else { return false }
        if let scroll = view as? UIScrollView, other === scroll.panGestureRecognizer, Self.canGoLeft(scroll) { return false }
        return true
    }

    private static func canGoLeft(_ scroll: UIScrollView) -> Bool {
        scroll.isScrollEnabled && scroll.contentSize.width > scroll.bounds.width + 1
            && scroll.contentOffset.x > -scroll.adjustedContentInset.left + 1
    }

    /// Not from something that scrolls sideways and can still go left (a chart's pages).
    func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        if gesture === probe { return true }
        var view = touch.view
        while let current = view, current !== navigation?.view {
            if let scroll = current as? UIScrollView, Self.canGoLeft(scroll) {
                probeNote = "касание на прокрутке вбок (\(type(of: scroll)))"
                return false
            }
            view = current.superview
        }
        probeNote = nil
        return true
    }

    @objc private func panned(_ gesture: UIPanGestureRecognizer) {
        guard let navigation else { return }
        let width = max(1, navigation.view.bounds.width)
        let progress = max(0, min(1, gesture.translation(in: navigation.view).x / width))
        switch gesture.state {
        case .began:
            let interaction = UIPercentDrivenInteractiveTransition()
            self.interaction = interaction
            navigation.popViewController(animated: true)
        case .changed:
            interaction?.update(progress)
        case .ended, .cancelled, .failed:
            guard let interaction else { return }
            let speed = gesture.velocity(in: navigation.view).x
            let finish = gesture.state == .ended && (speed > 500 || (progress > 0.35 && speed > -120))
            // 2.71 (the owner: let go slowly, the rest went slowly too): the rest of the way
            // is a spring of its own length, carrying the finger's speed only when it helps.
            let left = max(0.02, (finish ? 1 - progress : progress) * width)
            let along = finish ? speed : -speed
            let push = along > 0 ? min(12, along / left) : 0
            interaction.timingCurve = UISpringTimingParameters(dampingRatio: 1, initialVelocity: CGVector(dx: push, dy: 0))
            interaction.completionSpeed = 1
            if finish { interaction.finish() } else { interaction.cancel() }
            self.interaction = nil
        default:
            break
        }
    }

    // MARK: UIViewControllerAnimatedTransitioning

    func transitionDuration(using _: UIViewControllerContextTransitioning?) -> TimeInterval { 0.42 }

    /// 2.71 (the owner: now and then it stuttered): one property animator for the whole
    /// way, scrubbed by the finger and then let run on (instead of a block animation driven
    /// by the percentage).
    private var running: UIViewPropertyAnimator?

    func animateTransition(using context: UIViewControllerContextTransitioning) {
        interruptibleAnimator(using: context).startAnimation()
    }

    func interruptibleAnimator(using context: UIViewControllerContextTransitioning) -> UIViewImplicitlyAnimating {
        if let running { return running }
        let animator = UIViewPropertyAnimator(duration: transitionDuration(using: context),
                                              timingParameters: context.isInteractive ? UICubicTimingParameters(animationCurve: .linear)
                                                                                      : UISpringTimingParameters(dampingRatio: 1))
        guard let from = context.view(forKey: .from), let to = context.view(forKey: .to),
              let toController = context.viewController(forKey: .to) else {
            animator.addCompletion { _ in context.completeTransition(!context.transitionWasCancelled) }
            running = animator
            return animator
        }
        let container = context.containerView
        let width = container.bounds.width
        to.frame = context.finalFrame(for: toController)
        container.insertSubview(to, belowSubview: from)
        to.transform = CGAffineTransform(translationX: -width * 0.3, y: 0)
        // A soft shadow at the leaving page's left edge — no dimming over the page under it.
        from.layer.shadowColor = UIColor.black.cgColor
        from.layer.shadowOpacity = 0.14
        from.layer.shadowRadius = 14
        from.layer.shadowOffset = CGSize(width: -3, height: 0)
        from.layer.shadowPath = UIBezierPath(rect: from.bounds).cgPath
        animator.addAnimations {
            from.transform = CGAffineTransform(translationX: width, y: 0)
            to.transform = .identity
        }
        animator.addCompletion { [weak self] position in
            let done = position == .end && !context.transitionWasCancelled
            from.transform = .identity
            to.transform = .identity
            from.layer.shadowOpacity = 0
            from.layer.shadowPath = nil
            if !done { to.removeFromSuperview() }
            self?.running = nil
            context.completeTransition(done)
        }
        running = animator
        return animator
    }

    func animationEnded(_: Bool) { running = nil }
}
