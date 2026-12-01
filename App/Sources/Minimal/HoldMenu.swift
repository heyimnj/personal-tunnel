import UIKit

struct HoldMenuItem {
    var title: String
    var symbol: String
    var destructive = false
    var action: () -> Void
}

/// Sizes of the hold menu: a 268 pt card with 26 pt corners. It has no arrow:
/// like the system's context menus it stands a little apart from the lifted row,
/// under it (or over it when there is no room), and grows out of the point of
/// its edge nearest to the finger.
enum HoldMenuMetrics {
    static let width: CGFloat = 268
    static let radius: CGFloat = 26
    static let margin: CGFloat = 12
    static let rowHeight: CGFloat = 46
    static let padding: CGFloat = 6
    /// Space between the lifted row and the menu.
    static let gap: CGFloat = 8

    struct Placement {
        /// The card, in the host's coordinates.
        var frame: CGRect
        /// The menu hangs below the row (it grows downwards).
        var below: Bool
        /// Where it grows from, on its edge facing the row: x inside the card.
        var originX: CGFloat
    }

    /// A press in the left third gets a menu running right from the finger, the
    /// right third the mirror image, the middle a centred menu. Below the row,
    /// above it without room, always inside the safe area.
    /// `row`: the pressed row's frame (the finger's point when there is none).
    static func placement(content: CGSize, touch: CGPoint, row: CGRect, bounds: CGRect, safe: UIEdgeInsets) -> Placement {
        let size = content
        let minX = bounds.minX + max(margin, safe.left + 8)
        let maxX = bounds.maxX - max(margin, safe.right + 8) - size.width
        let minY = bounds.minY + safe.top + 8
        let maxY = bounds.maxY - safe.bottom - 8 - size.height
        let edge = radius + 10
        let third = bounds.width / 3
        let preferredX: CGFloat
        if touch.x < bounds.minX + third { preferredX = touch.x - edge }
        else if touch.x > bounds.maxX - third { preferredX = touch.x - size.width + edge }
        else { preferredX = touch.x - size.width / 2 }
        let x = min(max(minX, preferredX), max(minX, maxX))
        let below = row.maxY + gap, above = row.minY - gap - size.height
        let down: Bool, y: CGFloat
        if below <= maxY { down = true; y = below }
        else if above >= minY { down = false; y = above }
        else {
            // 3.10.7 (the owner: the menu lay over a tall held card): no room on either
            // side — the side where it covers less of the row.
            let coverBelow = below - maxY, coverAbove = minY - above
            if coverAbove < coverBelow { down = false; y = minY } else { down = true; y = max(minY, maxY) }
        }
        let originX = min(max(radius, touch.x - x), size.width - radius)
        return Placement(frame: CGRect(x: x, y: y, width: size.width, height: size.height), below: down, originX: originX)
    }
}

/// One action: icon in a fixed column, the title, a rounded press shade that comes
/// in quickly and leaves slowly.
private final class HoldMenuRow: UIControl {
    private let shade = UIView()

    init(_ item: HoldMenuItem) {
        super.init(frame: .zero)
        let color: UIColor = item.destructive ? .systemRed : .label
        shade.backgroundColor = UIColor.label.withAlphaComponent(0.08)
        shade.alpha = 0
        shade.layer.cornerRadius = 16
        shade.layer.cornerCurve = .continuous
        shade.isUserInteractionEnabled = false
        addSubview(shade)
        shade.pin(to: self)
        let icon = UIImageView(image: UIImage(systemName: item.symbol, withConfiguration: UIImage.SymbolConfiguration(textStyle: .body)))
        icon.tintColor = color
        icon.contentMode = .center
        icon.widthAnchor.constraint(equalToConstant: 24).isActive = true
        let title = UILabel(item.title, font: Theme.font(.body), color: color)
        title.lineBreakMode = .byTruncatingTail
        let row = UIStackView(.horizontal, spacing: 12, alignment: .center, [icon, title, UIView()])
        row.isUserInteractionEnabled = false
        addSubview(row)
        row.pin(to: self, insets: UIEdgeInsets(top: 0, left: 14, bottom: 0, right: 14))
        heightAnchor.constraint(equalToConstant: HoldMenuMetrics.rowHeight).isActive = true
        accessibilityLabel = item.title
        accessibilityTraits = .button
        isAccessibilityElement = true
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    override var isHighlighted: Bool {
        didSet {
            guard isHighlighted != oldValue else { return }
            UIView.animate(withDuration: isHighlighted ? 0.08 : 0.25, delay: 0, options: [.curveEaseOut, .beginFromCurrentState, .allowUserInteraction]) {
                self.shade.alpha = self.isHighlighted ? 1 : 0
            }
        }
    }
}

/// The menu a long press opens, as in 1.5.0: a card that pours out of the pressed
/// row (down first, then sideways, the items settling a beat later) and drains
/// back into it. A touch outside closes it.
///
/// The card is one even surface in the cards' own tone (glass took its colour from
/// whatever lay under each part of it, so the menu looked patchy and sat on a layer
/// of its own). The rest of the sheet dims, and the pressed row is lifted above the
/// dim together with the menu: the two read as one piece.
final class HoldMenuView: UIView {
    /// Horizontal half of the pour (scale X), anchored at the point it grows from.
    private let card = UIView()
    /// Vertical half of the pour (scale Y); carries the shadow and the surface.
    private let stretch = UIView()
    private let items = UIStackView(.vertical, spacing: 0, alignment: .fill, [])
    private let surface = CAShapeLayer()
    private let backdrop = UIControl()
    /// A picture of the pressed row, above the dim.
    private var lifted: UIView?
    private var animators: [UIViewPropertyAnimator] = []
    private var direction: CGFloat = 1
    private var leaving = false
    private var onDismiss: (() -> Void)?
    /// The sheet dims under the menu.
    private var dims = true
    /// Pictures of views that stay bright above the dim (the servers sheet's bottom
    /// bar, 3.6.15), with the lifted row.

    /// The menu's surface: the cards' colour, a step lighter in dark mode so it
    /// stands off the cards it covers.
    static let fill = UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(red: 0.173, green: 0.173, blue: 0.180, alpha: 1) : .white
    }

    /// `source`: the pressed row, the part the menu is placed by, and the part
    /// lifted above the dim (`.null`: nothing dims).
    /// `keep`: views shown bright above the dim as they are (3.6.15, the owner: the
    /// servers sheet's bottom bar stayed under a held server but vanished under a
    /// held subscription, whose lifted picture covered it — now it stays in both).
    static func show(in host: UIView, at point: CGPoint, title: String, items: [HoldMenuItem], source: (view: UIView, rect: CGRect, lift: CGRect)? = nil,
                     keep: [UIView] = [], onDismiss: (() -> Void)? = nil) {
        let menu = HoldMenuView(frame: host.bounds)
        menu.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        menu.onDismiss = onDismiss
        menu.accessibilityLabel = title
        // 3.5: in the host first, so the menu takes the app's theme: built outside
        // the window it resolved its colours with the system's (a dark menu over
        // the light theme on a phone set to dark).
        host.addSubview(menu)
        menu.overrideUserInterfaceStyle = host.traitCollection.userInterfaceStyle
        // Nothing to lift (.null): nothing dims either.
        menu.dims = !(source?.lift.isNull ?? false)
        menu.build(items)
        var row = CGRect(origin: point, size: .zero)
        if let source {
            row = source.view.convert(source.rect, to: menu)
            // 3.10.2 (PTLab 2.45–2.46, the owner: «great, into the release»).
            if !source.lift.isNull, let server = sequence(first: source.view, next: { $0.superview }).compactMap({ $0 as? ServerRowView }).first,
               let end = menu.liftServer(server, from: source.view) {
                row = end
            } else if !source.lift.isNull {
                menu.lift(source.view, source.lift)
                #if LAB
                if let surface = source.view as? SurfaceView { row.size.height += menu.unfoldNote(surface, lift: source.lift) }
                #endif
            }
        }
        if menu.dims { menu.keep(keep) }
        menu.place(at: point, row: row)
        menu.animateIn()
    }

    private func build(_ list: [HoldMenuItem]) {
        backdrop.addTarget(self, action: #selector(backdropTouched), for: .touchDown)
        // Clear when it does not dim: it still takes the touch that closes the menu.
        backdrop.backgroundColor = dims ? UIColor.black.withAlphaComponent(traitCollection.userInterfaceStyle == .dark ? 0.55 : 0.16) : UIColor.black.withAlphaComponent(0.001)
        backdrop.alpha = 0
        addSubview(backdrop)
        backdrop.pin(to: self)

        let dark = traitCollection.userInterfaceStyle == .dark
        surface.fillColor = Self.fill.resolvedColor(with: traitCollection).cgColor
        surface.strokeColor = UIColor.label.withAlphaComponent(dark ? 0.08 : 0.04).resolvedColor(with: traitCollection).cgColor
        surface.lineWidth = 0.5
        stretch.layer.addSublayer(surface)
        stretch.layer.shadowColor = UIColor.black.cgColor
        stretch.layer.shadowOffset = CGSize(width: 0, height: 8)
        stretch.layer.shadowRadius = 24
        stretch.layer.shadowOpacity = dark ? 0.4 : 0.12
        card.addSubview(stretch)
        card.accessibilityViewIsModal = true
        addSubview(card)

        for item in list {
            if item.destructive { items.addArrangedSubview(rule()) }
            let row = HoldMenuRow(item)
            row.addAction(UIAction { [weak self] _ in self?.close(then: item.action) }, for: .touchUpInside)
            items.addArrangedSubview(row)
        }
        items.isLayoutMarginsRelativeArrangement = true
        items.directionalLayoutMargins = NSDirectionalEdgeInsets(top: HoldMenuMetrics.padding, leading: HoldMenuMetrics.padding,
                                                                 bottom: HoldMenuMetrics.padding, trailing: HoldMenuMetrics.padding)
        stretch.addSubview(items)
    }

    /// The held server's row while its own card is up (hidden under it, shown again after).
    private weak var hiddenRow: UIView?

    /// PTLab 2.44 (the owner: «as if it rose towards you — and grew to show everything:
    /// the whole name, every protocol, the ping»): the row itself hides; a card of its
    /// own rises from its place — 4 % larger, a soft shadow under it — and grows to its
    /// content (down, or up near the bottom). Returns where it ends, for the menu.
    private func liftServer(_ row: ServerRowView, from view: UIView) -> CGRect? {
        let (card, height, layout) = row.liftedCard()
        liftedLayout = layout
        let start = view.convert(CGRect(x: 0, y: 0, width: view.bounds.width, height: min(view.bounds.height, ServerListView.rowHeight)), to: self)
        var end = start
        end.size.height = height
        if end.maxY > bounds.height - safeAreaInsets.bottom - 80 { end.origin.y = start.maxY - height }
        // 3.10.8 (the owner: with the menu above, it covered the top of a tall card; below
        // it was fine): the menu goes below if it fits there; otherwise the card moves down
        // as far as it takes for the menu to fit above it, as a card at the bottom moves up.
        let menu = ceil(max(44, items.systemLayoutSizeFitting(CGSize(width: HoldMenuMetrics.width, height: UIView.layoutFittingCompressedSize.height),
                                                             withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel).height))
        let grown = end.height * 0.02
        let top = bounds.minY + safeAreaInsets.top + 8, bottom = bounds.maxY - safeAreaInsets.bottom - 8
        if end.maxY + grown + HoldMenuMetrics.gap + menu > bottom {
            let lowest = top + menu + HoldMenuMetrics.gap + grown
            if end.minY < lowest { end.origin.y = min(lowest, bottom - grown - end.height) }
        }
        let holder = UIView(frame: start)
        holder.isUserInteractionEnabled = false
        holder.layer.shadowColor = UIColor.black.cgColor
        holder.layer.shadowOffset = CGSize(width: 0, height: 8)
        holder.layer.shadowRadius = 18
        holder.layer.shadowOpacity = 0
        card.frame = holder.bounds
        card.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        holder.addSubview(card)
        insertSubview(holder, aboveSubview: backdrop)
        lifted = holder
        liftedFrom = start
        liftedSource = view
        row.alpha = 0
        hiddenRow = row
        let dark = traitCollection.userInterfaceStyle == .dark
        let rise = UIViewPropertyAnimator(duration: 0.42, timingParameters: UISpringTimingParameters(dampingRatio: 0.78, initialVelocity: .zero))
        rise.addAnimations {
            holder.frame = end
            holder.transform = CGAffineTransform(scaleX: 1.04, y: 1.04)
            layout(true)
        }
        let shade = CABasicAnimation(keyPath: "shadowOpacity")
        shade.fromValue = 0
        shade.toValue = dark ? 0.5 : 0.18
        shade.duration = 0.3
        holder.layer.shadowOpacity = dark ? 0.5 : 0.18
        holder.layer.add(shade, forKey: "rise")
        run(rise)
        return end.insetBy(dx: -end.width * 0.02, dy: -end.height * 0.02)
    }

    /// Where the lifted card came from (it settles back there as the menu closes).
    private var liftedFrom: CGRect?
    /// The row's view the card came from: it may scroll while the card settles.
    private weak var liftedSource: UIView?
    /// Moves the card's texts between the row's places and the open card's.
    private var liftedLayout: ((Bool) -> Void)?

    /// 3.10.7 (the owner: the way back was still torn — the edges cut, the texts
    /// doubled as the card faded over the row): the way up in reverse — the card
    /// shrinks to the row, its texts go back to the row's places, its shadow goes;
    /// then, the same as the row to the point, it is simply taken away and the row is
    /// shown. A badge still springing in carries on from where it is.
    private func settleServerCard(_ holder: UIView, to frame: CGRect) {
        let layout = liftedLayout
        let fade = CABasicAnimation(keyPath: "shadowOpacity")
        fade.fromValue = holder.layer.presentation()?.shadowOpacity ?? holder.layer.shadowOpacity
        fade.toValue = 0
        fade.duration = 0.26
        holder.layer.shadowOpacity = 0
        holder.layer.add(fade, forKey: "settle")
        // 3.10.8 (the owner: a swipe right after closing made the card wander): the
        // card settles inside a layer that follows the row as the list scrolls.
        let track = UIView(frame: bounds)
        track.isUserInteractionEnabled = false
        insertSubview(track, belowSubview: holder)
        track.addSubview(holder)
        let source = liftedSource
        let start = source.map { $0.convert($0.bounds, to: self).origin } ?? frame.origin
        let follow = HoldMenuTicker { [weak track] in
            guard let track, let source, source.window != nil else { return }
            let now = source.convert(source.bounds, to: track.superview).origin
            track.transform = CGAffineTransform(translationX: now.x - start.x, y: now.y - start.y)
        }
        let back = UIViewPropertyAnimator(duration: 0.34, timingParameters: UISpringTimingParameters(dampingRatio: 0.92, initialVelocity: .zero))
        back.addAnimations {
            holder.transform = .identity
            holder.frame = frame
            layout?(false)
        }
        back.addCompletion { [weak self, weak holder] _ in
            follow.stop()
            holder?.isHidden = true
            self?.hiddenRow?.alpha = 1
            self?.removeFromSuperview()
        }
        back.startAnimation()
    }

    /// The pressed row stays bright above the dim, where it is.
    private func lift(_ view: UIView, _ rect: CGRect) {
        guard rect.width > 1, rect.height > 1,
              let picture = view.resizableSnapshotView(from: rect, afterScreenUpdates: false, withCapInsets: .zero) else { return }
        picture.frame = view.convert(rect, to: self)
        picture.isUserInteractionEnabled = false
        // 3.5.27 (the owner): a held subscription (a part of the sheet, not a card of
        // its own) was hard to tell from the dimmed sheet around it. 3.5.29 (the
        // owner): no edge — the rest dims and what is held is lightened, its
        // background with it (in the light theme it is light already).
        if traitCollection.userInterfaceStyle == .dark {
            picture.layer.cornerRadius = view.layer.cornerRadius > 0 ? view.layer.cornerRadius : 18
            picture.layer.cornerCurve = .continuous
            picture.clipsToBounds = true
            let glow = UIView(frame: picture.bounds)
            glow.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            glow.backgroundColor = UIColor.white.withAlphaComponent(0.04)  // 3.6.1 (the owner): 0.08 was too bright
            glow.isUserInteractionEnabled = false
            picture.addSubview(glow)
        }
        insertSubview(picture, aboveSubview: backdrop)
        lifted = picture
    }

    /// 3.10.5 (the owner: a ping under the menu still froze — pictures of the bar,
    /// even taken every frame, did not move): no pictures at all; the dim has holes in
    /// the shape of what stays bright, and the real bar shows through them, live.
    private func keep(_ views: [UIView]) {
        // 3.10.7 (the owner: «+» was gone, the subscription showed in its place): a hole
        // inside another hole filled in again (even-odd) — those are left out.
        let shown = views.filter { $0.window != nil && !$0.isHidden && $0.alpha > 0.01 }
        let frames = shown.map { $0.convert($0.bounds, to: self) }
        var holes: [(CGRect, CGFloat)] = []
        for (index, frame) in frames.enumerated() {
            let inside = frames.enumerated().contains { other in other.offset != index && other.element.contains(frame) && other.element != frame }
            guard !inside else { continue }
            let view = shown[index]
            holes.append((frame, view.layer.cornerRadius > 0 ? view.layer.cornerRadius : min(frame.width, frame.height) / 2))
        }
        let path = UIBezierPath(rect: bounds)
        for (frame, radius) in holes { path.append(UIBezierPath(roundedRect: frame, cornerRadius: radius)) }
        guard !holes.isEmpty else { return }
        let mask = CAShapeLayer()
        mask.frame = bounds
        mask.path = path.cgPath
        mask.fillRule = .evenOdd
        backdrop.layer.mask = mask
        // 3.10.6 (the owner: with a subscription open the bar was gone): the lifted
        // picture of an open subscription reaches the bottom of the screen, over the
        // bar — the same holes are cut in it.
        if let lifted, lifted.transform.isIdentity {
            let origin = lifted.frame.origin
            let own = UIBezierPath(rect: lifted.bounds)
            for (hole, radius) in holes {
                let frame = hole.offsetBy(dx: -origin.x, dy: -origin.y)
                guard frame.intersects(lifted.bounds) else { continue }
                own.append(UIBezierPath(roundedRect: frame, cornerRadius: radius))
            }
            let cut = CAShapeLayer()
            cut.frame = lifted.bounds
            cut.path = own.cgPath
            cut.fillRule = .evenOdd
            lifted.layer.mask = cut
        }
    }

    /// PTLab 2.59: puts the unfolded description back (in the closing animation).
    private var foldNote: (() -> Void)?

    /// PTLab 2.59 (the owner: «on holding a subscription its description unfolds, like the
    /// protocols»): the held subscription's picture is cut at its description; the
    /// description's lines are laid out anew, all of them, and what is under it moves
    /// down as the lines past the fifth spring in one after another. Returns how much
    /// taller the held part has grown.
    private func unfoldNote(_ surface: SurfaceView, lift rect: CGRect) -> CGFloat {
        guard let picture = lifted, !surface.noteClip.isHidden, let text = surface.note.text, !text.isEmpty else { return 0 }
        let clip = surface.noteClip.frame
        guard clip.minY > rect.minY, clip.maxY <= rect.maxY else { return 0 }
        // The lines as a label lays them out.
        let storage = NSTextStorage(string: text, attributes: [.font: surface.note.font as Any])
        let manager = NSLayoutManager()
        let container = NSTextContainer(size: CGSize(width: clip.width, height: .greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        manager.addTextContainer(container)
        storage.addLayoutManager(manager)
        var lines: [(String, CGRect)] = []
        manager.enumerateLineFragments(forGlyphRange: manager.glyphRange(for: container)) { fragment, _, _, range, _ in
            let chars = manager.characterRange(forGlyphRange: range, actualGlyphRange: nil)
            let line = (text as NSString).substring(with: chars).trimmingCharacters(in: .newlines)
            lines.append((line, fragment))
        }
        let full = ceil(lines.last?.1.maxY ?? 0)
        let extra = max(0, full - clip.height)
        guard extra > 1 else { return 0 }
        // The held part again: above the description, its lines, and below it.
        let holder = UIView(frame: picture.frame)
        holder.isUserInteractionEnabled = false
        holder.clipsToBounds = true
        holder.layer.cornerRadius = picture.layer.cornerRadius
        holder.layer.cornerCurve = .continuous
        holder.backgroundColor = surface.surfaceColor
        let above = CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: clip.minY - rect.minY)
        let below = CGRect(x: rect.minX, y: clip.maxY, width: rect.width, height: rect.maxY - clip.maxY)
        if let top = surface.resizableSnapshotView(from: above, afterScreenUpdates: false, withCapInsets: .zero) {
            top.frame = CGRect(x: 0, y: 0, width: above.width, height: above.height)
            holder.addSubview(top)
        }
        let lower = below.height > 0.5 ? surface.resizableSnapshotView(from: below, afterScreenUpdates: false, withCapInsets: .zero) : nil
        let lowerStart = CGRect(x: 0, y: clip.maxY - rect.minY, width: below.width, height: below.height)
        if let lower {
            lower.frame = lowerStart
            holder.addSubview(lower)
        }
        let shown = Int(ServerListView.noteLines)
        var labels: [UILabel] = []
        for (index, line) in lines.enumerated() {
            let label = UILabel(line.0, font: surface.note.font, color: surface.note.textColor)
            label.layer.anchorPoint = CGPoint(x: 0, y: 0.5)
            label.frame = CGRect(x: clip.minX - rect.minX, y: clip.minY - rect.minY + line.1.minY, width: clip.width, height: line.1.height)
            holder.addSubview(label)
            labels.append(label)
            guard index >= shown else { continue }
            // As the protocols: each springs in after the one before it.
            label.alpha = 0
            label.transform = CGAffineTransform(translationX: -10, y: 0).scaledBy(x: 0.85, y: 0.85)
            UIView.animate(withDuration: 0.5, delay: 0.1 + Double(index - shown) * 0.07, usingSpringWithDamping: 0.68, initialSpringVelocity: 0.4,
                           options: [.allowUserInteraction, .beginFromCurrentState]) {
                label.alpha = 1
                label.transform = .identity
            }
        }
        for view in picture.subviews where view.bounds == picture.bounds && view.backgroundColor != nil {
            // The dark theme's glow over the held part.
            view.removeFromSuperview()
            view.frame = holder.bounds
            holder.addSubview(view)
        }
        picture.superview?.insertSubview(holder, aboveSubview: picture)
        picture.removeFromSuperview()
        lifted = holder
        let open = UIViewPropertyAnimator(duration: 0.42, timingParameters: UISpringTimingParameters(dampingRatio: 0.78, initialVelocity: .zero))
        open.addAnimations { lower?.frame = lowerStart.offsetBy(dx: 0, dy: extra) }
        run(open)
        foldNote = {
            lower?.frame = lowerStart
            for label in labels.dropFirst(shown) {
                label.alpha = 0
                label.transform = CGAffineTransform(translationX: -10, y: 0).scaledBy(x: 0.85, y: 0.85)
            }
        }
        return extra
    }

    /// A thin inset rule before the destructive action, as in system menus.
    private func rule() -> UIView {
        let box = UIView()
        let line = UIView()
        line.backgroundColor = UIColor.label.withAlphaComponent(0.1)
        box.addSubview(line)
        line.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            line.heightAnchor.constraint(equalToConstant: 0.5), line.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 14),
            line.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -14), line.topAnchor.constraint(equalTo: box.topAnchor, constant: 5),
            line.bottomAnchor.constraint(equalTo: box.bottomAnchor, constant: -5),
        ])
        return box
    }

    private func place(at touch: CGPoint, row: CGRect) {
        let fitted = items.systemLayoutSizeFitting(CGSize(width: HoldMenuMetrics.width, height: UIView.layoutFittingCompressedSize.height),
                                                   withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel)
        let content = CGSize(width: HoldMenuMetrics.width, height: ceil(max(44, fitted.height)))
        let place = HoldMenuMetrics.placement(content: content, touch: touch, row: row, bounds: bounds, safe: safeAreaInsets)
        let frame = place.frame
        // Both halves of the pour grow out of the edge facing the row, under the finger.
        let origin = CGPoint(x: place.originX, y: place.below ? 0 : frame.height)
        let anchor = CGPoint(x: origin.x / frame.width, y: origin.y / frame.height)
        card.layer.anchorPoint = anchor
        card.bounds = CGRect(origin: .zero, size: frame.size)
        card.layer.position = CGPoint(x: frame.minX + origin.x, y: frame.minY + origin.y)
        stretch.layer.anchorPoint = anchor
        stretch.bounds = card.bounds
        stretch.layer.position = origin
        let outline = UIBezierPath(roundedRect: CGRect(origin: .zero, size: frame.size), cornerRadius: HoldMenuMetrics.radius)
        stretch.layer.shadowPath = outline.cgPath
        surface.frame = stretch.bounds
        surface.path = outline.cgPath
        items.frame = CGRect(origin: .zero, size: frame.size)
        direction = place.below ? 1 : -1
    }

    private func run(_ animator: UIViewPropertyAnimator, delay: TimeInterval = 0) {
        animator.isUserInteractionEnabled = true
        animators.append(animator)
        animator.startAnimation(afterDelay: delay)
    }

    private func animateIn() {
        card.alpha = 0
        run(UIViewPropertyAnimator(duration: 0.22, curve: .easeOut) { self.backdrop.alpha = 1 })
        guard !UIAccessibility.isReduceMotionEnabled else {
            run(UIViewPropertyAnimator(duration: 0.18, curve: .easeOut) { self.card.alpha = 1 })
            return
        }
        card.transform = CGAffineTransform(scaleX: 0.22, y: 1)
        stretch.transform = CGAffineTransform(scaleX: 1, y: 0.06)
        items.alpha = 0
        items.transform = CGAffineTransform(translationX: 0, y: -10 * direction)
        let pour = UIViewPropertyAnimator(duration: 0.46, timingParameters: UISpringTimingParameters(dampingRatio: 0.74, initialVelocity: CGVector(dx: 0, dy: 1.2)))
        pour.addAnimations { self.stretch.transform = .identity }
        let spread = UIViewPropertyAnimator(duration: 0.56, timingParameters: UISpringTimingParameters(dampingRatio: 0.8, initialVelocity: .zero))
        spread.addAnimations { self.card.transform = .identity }
        let appear = UIViewPropertyAnimator(duration: 0.12, curve: .easeOut) { self.card.alpha = 1 }
        let settle = UIViewPropertyAnimator(duration: 0.3, timingParameters: UISpringTimingParameters(dampingRatio: 0.9, initialVelocity: .zero))
        settle.addAnimations { self.items.alpha = 1; self.items.transform = .identity }
        run(appear); run(pour); run(spread, delay: 0.03); run(settle, delay: 0.09)
    }

    @objc private func backdropTouched() { close(then: nil) }

    override func accessibilityPerformEscape() -> Bool { close(then: nil); return true }

    /// Drains back into the row and fades; the chosen action runs once the menu is gone.
    private func close(then action: (() -> Void)?) {
        guard !leaving else { return }
        leaving = true
        isUserInteractionEnabled = false
        onDismiss?()
        for running in animators where running.state == .active { running.stopAnimation(true) }
        animators.removeAll()
        let reduce = UIAccessibility.isReduceMotionEnabled
        let shrink = UIViewPropertyAnimator(duration: 0.24, controlPoint1: CGPoint(x: 0.4, y: 0), controlPoint2: CGPoint(x: 0.2, y: 1)) {
            self.card.alpha = 0
            self.backdrop.alpha = 0
            if self.liftedFrom == nil { self.lifted?.alpha = 0 }
            self.foldNote?()
            guard !reduce else { return }
            self.items.alpha = 0
            self.card.transform = CGAffineTransform(scaleX: 0.4, y: 1)
            self.stretch.transform = CGAffineTransform(scaleX: 1, y: 0.12)
        }
        // The row is shown again when the card has settled onto it (`settleServerCard`).
        if liftedFrom == nil { hiddenRow?.alpha = 1 }
        let serverCard = liftedFrom.flatMap { from in lifted.map { ($0, from) } }
        if let pair = serverCard { settleServerCard(pair.0, to: pair.1) }
        shrink.addCompletion { [weak self] _ in
            guard serverCard != nil else {
                self?.removeFromSuperview()
                if let action { DispatchQueue.main.async(execute: action) }
                return
            }
            // The card takes the menu away when it has settled.
            if let action { DispatchQueue.main.async(execute: action) }
        }
        animators = [shrink]
        shrink.startAnimation()
    }
}

/// Calls back every frame until stopped (keeps itself alive meanwhile).
private final class HoldMenuTicker: NSObject {
    private var link: CADisplayLink?
    private let frame: () -> Void

    init(_ frame: @escaping () -> Void) {
        self.frame = frame
        super.init()
        let link = CADisplayLink(target: self, selector: #selector(tick))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    @objc private func tick() { frame() }

    func stop() {
        link?.invalidate()
        link = nil
    }
}
