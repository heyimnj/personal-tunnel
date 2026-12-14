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

    /// PTLab 3.19: pages past the first carry their own bar (`PageBar`); iOS's bar stays
    /// hidden in these stacks and is never pictured, hidden or shown on the way.
    static let pageBars = true

    static var enabled: Bool {
        UserDefaults.standard.object(forKey: key) == nil ? true : UserDefaults.standard.bool(forKey: key)
    }

    private weak var navigation: UINavigationController?
    /// The first page has no bar (analytics, the settings): going back to it, the bar
    /// leaves with the page (PTLab 3.1).
    var rootHasNoBar = true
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
        if delegate { navigation.delegate = swipe }
        if pageBars {
            navigation.setNavigationBarHidden(true, animated: false)
            navigation.viewControllers.forEach { PageBar.install(on: $0, in: navigation) }
        }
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
    func animator(for operation: UINavigationController.Operation, from: UIViewController, to: UIViewController) -> UIViewControllerAnimatedTransitioning? {
        // PTLab 3.9 (the owner's video: going into a page, its title and back button slid in
        // after it, as iOS moves them on their own): ours also going in from the first page,
        // the bar's picture riding on the page coming in.
        if operation == .push { return pushesBar(from: from) ? self : nil }
        // Ours for our swipe (any depth) and for a way back to the first page; a tap on
        // «back» deeper keeps iOS's move.
        return operation == .pop && (interaction != nil || to === navigation?.viewControllers.first) ? self : nil
    }

    /// Going in from the first page (no bar) to one with a bar, animated: the bar is shown
    /// by our move, not by the page (`MinimalHome`, `MinimalSettingsViewController`).
    func pushesBar(from: UIViewController) -> Bool {
        guard rootHasNoBar, !UIAccessibility.isReduceMotionEnabled, let navigation else { return false }
        return from === navigation.viewControllers.first
    }

    // MARK: UINavigationControllerDelegate (when it is the delegate)

    func navigationController(_: UINavigationController, animationControllerFor operation: UINavigationController.Operation,
                              from: UIViewController, to: UIViewController) -> UIViewControllerAnimatedTransitioning? {
        animator(for: operation, from: from, to: to)
    }

    func navigationController(_ navigation: UINavigationController, willShow shown: UIViewController, animated _: Bool) {
        if Self.pageBars { PageBar.install(on: shown, in: navigation) }
    }

    func navigationController(_ navigation: UINavigationController, didShow shown: UIViewController, animated _: Bool) {
        refresh()
        if Self.pageBars {
            if !navigation.isNavigationBarHidden { navigation.setNavigationBarHidden(true, animated: false) }
            return
        }
        // A page past the first always has its bar (if our move did not show it).
        if shown !== navigation.viewControllers.first, navigation.isNavigationBarHidden {
            UIView.performWithoutAnimation { navigation.setNavigationBarHidden(false, animated: false) }
        }
    }

    func navigationController(_: UINavigationController, interactionControllerFor _: UIViewControllerAnimatedTransitioning) -> UIViewControllerInteractiveTransitioning? {
        interaction
    }

    // MARK: The swipe

    func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
        guard let navigation, navigation.viewControllers.count > 1, navigation.transitionCoordinator == nil else { return false }
        let velocity = pan.velocity(in: navigation.view)
        return velocity.x > 0 && velocity.x > abs(velocity.y) * 1.2
    }

    /// PTLab 2.68 (the owner: «only from the left edge»): a page's vertical scrolling took
    /// the touch first. Its pan now waits for ours, which gives up at once unless the
    /// finger goes right (`gestureRecognizerShouldBegin`).
    /// PTLab 2.76: every drag on the page waits for ours (not only a scroll's), unless it
    /// scrolls sideways and can still go left.
    func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
        guard gesture === pan, other is UIPanGestureRecognizer,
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
        var view = touch.view
        while let current = view, current !== navigation?.view {
            if let scroll = current as? UIScrollView, Self.canGoLeft(scroll) { return false }
            view = current.superview
        }
        return true
    }

    /// 4.0.1 (the owner: at first the way back felt like 60 Hz): a page moved by the
    /// finger is drawn at the rate the system picks, which can start at 60. A display link
    /// asking for 120 while the page moves keeps the screen at its full rate.
    private var fast: CADisplayLink?

    private func keepFast(_ on: Bool) {
        if on, fast == nil {
            let link = CADisplayLink(target: self, selector: #selector(tick))
            if #available(iOS 15.0, *) { link.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120) }
            link.add(to: .main, forMode: .common)
            fast = link
        } else if !on {
            fast?.invalidate()
            fast = nil
        }
    }

    @objc private func tick() {}

    @objc private func panned(_ gesture: UIPanGestureRecognizer) {
        guard let navigation else { return }
        let width = max(1, navigation.view.bounds.width)
        let progress = max(0, min(1, gesture.translation(in: navigation.view).x / width))
        switch gesture.state {
        case .began:
            keepFast(true)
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
            // Through the rest of the way, which runs on by itself.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                if self?.interaction == nil { self?.keepFast(false) }
            }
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
        if let navigation, let fromController = context.viewController(forKey: .from),
           let toAt = navigation.viewControllers.firstIndex(of: toController),
           let fromAt = navigation.viewControllers.firstIndex(of: fromController), toAt > fromAt {
            return pushAnimator(animator, context, navigation: navigation, from: from, to: to, toController: toController, width: width)
        }
        to.frame = context.finalFrame(for: toController)
        container.insertSubview(to, belowSubview: from)
        to.transform = CGAffineTransform(translationX: -width * 0.3, y: 0)
        // A soft shadow at the leaving page's left edge — no dimming over the page under it.
        from.layer.shadowColor = UIColor.black.cgColor
        from.layer.shadowOpacity = 0.14
        from.layer.shadowRadius = 14
        from.layer.shadowOffset = CGSize(width: -3, height: 0)
        from.layer.shadowPath = UIBezierPath(rect: from.bounds).cgPath
        // PTLab 3.2 (the owner: the title and the back button stayed where they were, doubled,
        // and in 3.1 jumped about): the bar is not part of the page — it lies over the whole
        // stack, and in a move of our own iOS only cross-fades its contents (in 3.1 the bar
        // was made invisible, but iOS went on animating it — hence the double and the jumps).
        // Back to a first page without a bar, the bar is now taken away at the start for good
        // and a picture of it rides on the leaving page; the page keeps its place under where
        // the bar was (its safe area made up by the bar's height).
        var barPicture: UIView?
        var keptInset: (UIViewController, CGFloat)?
        if rootHasNoBar, let navigation, toController === navigation.viewControllers.first, !navigation.isNavigationBarHidden,
           let fromController = context.viewController(forKey: .from) {
            let bar = navigation.navigationBar
            if let picture = bar.snapshotView(afterScreenUpdates: false) {
                picture.frame = bar.convert(bar.bounds, to: from)
                picture.isUserInteractionEnabled = false
                from.addSubview(picture)
                barPicture = picture
            }
            let height = bar.frame.height
            let before = fromController.additionalSafeAreaInsets.top
            keptInset = (fromController, before)
            UIView.performWithoutAnimation {
                navigation.setNavigationBarHidden(true, animated: false)
                fromController.additionalSafeAreaInsets.top = before + height
                from.layoutIfNeeded()
                to.layoutIfNeeded()
            }
        }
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
            if done, let kept = keptInset {
                UIView.performWithoutAnimation {
                    barPicture?.removeFromSuperview()
                    kept.0.additionalSafeAreaInsets.top = kept.1
                }
            }
            self?.running = nil
            context.completeTransition(done)
            // PTLab 3.17 (the owner's video: a swipe back let go short, the page jumped and the
            // bar came back with the first page's title and no back button): the bar was shown
            // again before iOS had undone the pop, and kept the first page's item. Let go short,
            // the bar is shown once the pop is undone, in the same frame as the page's own inset.
            if !done, let kept = keptInset {
                UIView.performWithoutAnimation {
                    self?.navigation?.setNavigationBarHidden(false, animated: false)
                    kept.0.additionalSafeAreaInsets.top = kept.1
                    self?.navigation?.view.layoutIfNeeded()
                    barPicture?.removeFromSuperview()
                }
            }
        }
        running = animator
        return animator
    }

    /// PTLab 3.9: in from the first page. The bar is shown at once (no iOS move of its
    /// items), pictured, and taken away again for the move; its picture rides on the page
    /// coming in from the right (the page keeps its place under it by its safe area), and
    /// the real bar is back as the page lands.
    private func pushAnimator(_ animator: UIViewPropertyAnimator, _ context: UIViewControllerContextTransitioning, navigation: UINavigationController,
                              from: UIView, to: UIView, toController: UIViewController, width: CGFloat) -> UIViewPropertyAnimator {
        let container = context.containerView
        var picture: UIView?
        var kept: CGFloat?
        if !Self.pageBars, navigation.isNavigationBarHidden {
            let bar = navigation.navigationBar
            UIView.performWithoutAnimation {
                navigation.setNavigationBarHidden(false, animated: false)
                navigation.view.layoutIfNeeded()
                bar.layoutIfNeeded()
            }
            let barFrame = bar.frame
            // PTLab 3.17 (the owner's video, frame by frame: the dark disc is the bar's picture
            // riding in — its glass pictured with nothing behind it; the real bar, once it is
            // back, is light): the picture is taken with the glass's backdrop layers hidden, so
            // it shows the chevron and the title only, as the light glass on the page looks.
            // PTLab 3.18 (the owner: still dark): the picture is drawn from the bar's layers
            // rather than snapshotted — a drawing takes the chevron and the title, and leaves out
            // the glass, which only the screen's compositor draws.
            let backdrops = Self.backdropLayers(in: bar.layer)
            backdrops.forEach { $0.isHidden = true }
            let format = UIGraphicsImageRendererFormat()
            format.scale = bar.window?.screen.scale ?? UIScreen.main.scale
            format.opaque = false
            let drawn = UIGraphicsImageRenderer(bounds: bar.bounds, format: format).image { context in
                bar.layer.render(in: context.cgContext)
            }
            backdrops.forEach { $0.isHidden = false }
            picture = UIImageView(image: drawn)
            picture?.frame = CGRect(origin: .zero, size: bar.bounds.size)
            #if LAB
            BackSwipe.listGlass(in: bar, hidden: backdrops.count)
            #endif
            let before = toController.additionalSafeAreaInsets.top
            kept = before
            // PTLab 3.12 (the owner's video: going in, the page stood a little low, and the
            // first touch — or, in 3.11, the end of the move — dropped it into place under a
            // sudden blur): the stand-in inset was the bar's height, not what the bar really
            // takes from the page. It is measured: the page's top inset with the bar, less
            // without it.
            to.frame = context.finalFrame(for: toController)
            container.addSubview(to)
            var withBar: CGFloat = 0, without: CGFloat = 0
            UIView.performWithoutAnimation {
                to.setNeedsLayout()
                to.layoutIfNeeded()
                withBar = toController.view.safeAreaInsets.top
                navigation.setNavigationBarHidden(true, animated: false)
                navigation.view.layoutIfNeeded()
                to.setNeedsLayout()
                to.layoutIfNeeded()
                without = toController.view.safeAreaInsets.top
                let taken = withBar - without > 1 ? withBar - without : barFrame.height
                toController.additionalSafeAreaInsets.top = before + taken
            }
            to.frame = context.finalFrame(for: toController)
            // PTLab 3.10 (the owner: going in, the title and the back button stood about the
            // middle of the page and jumped up as it settled): the picture rode inside the page,
            // a table, whose content offset moved as the page took the bar's height — the
            // picture moved with it. Now it rides beside the page, in the container, with the
            // same move.
            if let picture {
                picture.frame = navigation.view.convert(barFrame, to: container)
                picture.isUserInteractionEnabled = false
            }
        } else {
            to.frame = context.finalFrame(for: toController)
        }
        container.addSubview(to)
        if let picture { container.addSubview(picture) }
        UIView.performWithoutAnimation { to.layoutIfNeeded() }
        to.transform = CGAffineTransform(translationX: width, y: 0)
        picture?.transform = to.transform
        to.layer.shadowColor = UIColor.black.cgColor
        to.layer.shadowOpacity = 0.14
        to.layer.shadowRadius = 14
        to.layer.shadowOffset = CGSize(width: -3, height: 0)
        to.layer.shadowPath = UIBezierPath(rect: to.bounds).cgPath
        animator.addAnimations {
            to.transform = .identity
            picture?.transform = .identity
            from.transform = CGAffineTransform(translationX: -width * 0.3, y: 0)
        }
        animator.addCompletion { [weak self, weak navigation] position in
            let done = position == .end && !context.transitionWasCancelled
            // PTLab 3.13 (the owner: right after going in, the first touch moved the page by a
            // few points at once): the bar came back and the stand-in inset went away while the
            // move was still unfinished — iOS put off the bar's share of the page's inset, the
            // table's offset was left a few points off its top, and the first drag set it right.
            // Now the move is finished first; then the bar comes back and the stand-in goes, and a
            // page that stood at its top is kept at its top once iOS has laid it out.
            let scroll = (to as? UIScrollView) ?? to.subviews.compactMap { $0 as? UIScrollView }.first
            let fromTop = scroll.map { $0.contentOffset.y + $0.adjustedContentInset.top }
            #if LAB
            if done, kept != nil, let scroll { BackSwipe.report(scroll, L("конец перехода")) }
            #endif
            // PTLab 3.18 (the owner: in 3.16–3.17 the page jerked again at the first touch): 3.16
            // brought back 3.12's order on a wrong guess — the dark button was the bar's picture
            // (3.17's frames), not the order. 3.13–3.15's order is back: the bar in the move's last
            // frame, the page's own inset after the move is complete.
            UIView.performWithoutAnimation {
                picture?.removeFromSuperview()
                if done, kept != nil { navigation?.setNavigationBarHidden(false, animated: false) }
            }
            from.transform = .identity
            to.transform = .identity
            to.layer.shadowOpacity = 0
            to.layer.shadowPath = nil
            if !done { to.removeFromSuperview() }
            self?.running = nil
            context.completeTransition(done)
            UIView.performWithoutAnimation {
                if let kept { toController.additionalSafeAreaInsets.top = kept }
                if done, kept != nil, let navigation {
                    navigation.view.setNeedsLayout()
                    navigation.view.layoutIfNeeded()
                }
            }
            guard done, kept != nil, let scroll, let fromTop, fromTop < 1 else { return }
            let settle = { [weak scroll, weak navigation] in
                guard let scroll, !scroll.isTracking, !scroll.isDragging, !scroll.isDecelerating else { return }
                navigation?.view.layoutIfNeeded()
                scroll.layoutIfNeeded()
                let top = -scroll.adjustedContentInset.top
                if abs(scroll.contentOffset.y - top) > 0.5 {
                    scroll.setContentOffset(CGPoint(x: scroll.contentOffset.x, y: top), animated: false)
                }
            }
            settle()
            DispatchQueue.main.async {
                settle()
                #if LAB
                BackSwipe.report(scroll, L("после перехода"))
                #endif
            }
        }
        running = animator
        return animator
    }

    func animationEnded(_: Bool) { running = nil }

    /// The layers that draw a bar's glass (backdrops and the glass's own shapes): hidden
    /// for its picture, where they would show as a dark disc.
    private static func backdropLayers(in layer: CALayer) -> [CALayer] {
        var found: [CALayer] = []
        for sub in layer.sublayers ?? [] {
            let name = String(describing: type(of: sub))
            let glass = name.contains("Backdrop") || name.contains("Glass") || name.contains("SDF") || name.contains("Portal")
            // Only a layer with nothing drawn on it: the chevron and the title stay.
            if !sub.isHidden, glass, sub.sublayers?.isEmpty ?? true {
                found.append(sub)
            } else {
                found += backdropLayers(in: sub)
            }
        }
        return found
    }

    #if LAB
    /// PTLab 3.16: what the bar is made of, once, so its glass can be found by name
    /// if the button still comes in dark (3.15 looked for effect views: there were none).
    private static var glassListed = false
    static func listGlass(in bar: UIView, hidden: Int) {
        guard !glassListed else { return }
        glassListed = true
        var names: [String] = []
        func walk(_ view: UIView, _ depth: Int) {
            let name = String(describing: type(of: view))
            let layer = String(describing: type(of: view.layer))
            if !names.contains(name) { names.append(layer == "CALayer" ? name : name + "/" + layer) }
            if depth < 8 { view.subviews.forEach { walk($0, depth + 1) } }
        }
        walk(bar, 0)
        App.shared.core.note(Lf("[lab] Панель состоит из: %@; скрыто слоёв стекла: %@", names.joined(separator: ", "), "\(hidden)"), level: 4)
    }

    /// PTLab 3.13: what a page entered stands at, in the log, so a jump can be measured.
    static weak var watched: UIScrollView?
    static func report(_ scroll: UIScrollView, _ stage: String) {
        watched = scroll
        let bar = scroll.window.flatMap { window in
            sequence(first: scroll as UIResponder, next: { $0.next }).compactMap { $0 as? UINavigationController }.first
                .map { $0.isNavigationBarHidden ? L("скрыта") : String(format: "%.1f", $0.navigationBar.convert($0.navigationBar.bounds, to: window).maxY) }
        } ?? "-"
        let number = { (value: CGFloat) in String(format: "%.1f", value) }
        App.shared.core.note(Lf("[lab] Вход в раздел, %@: отступ сверху %@, смещение %@, безопасная зона %@, низ панели %@",
                                stage, number(scroll.adjustedContentInset.top), number(scroll.contentOffset.y),
                                number(scroll.safeAreaInsets.top), bar), level: 4)
    }
    #endif
}
