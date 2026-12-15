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
                     keep: [UIView] = [], detail: String? = nil, onDismiss: (() -> Void)? = nil) {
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
                // PTLab 2.80 (the owner): a held subscription rises as a held server does,
                // its description coming in under it.
                // 2.85 (the owner): an open subscription is lit as in the release — nothing else on
                // the screen to stand out from, so no rise; the menu under its title, as there.
                if let surface = source.view as? SurfaceView, surface.bounds.height <= surface.header.frame.height + 1,
                   let end = menu.liftSubscription(surface, detail: detail, lift: source.lift) {
                    row = end
                } else {
                    menu.lift(source.view, source.lift)
                }
            }
        }
        if menu.dims { menu.keep(keep) }
        menu.place(at: point, row: row)
        // PTLab 3.29 (the owner: about one opening in five, dark bits flashed at the top left,
        // the «Информация» sign among them): the items were first laid out inside the
        // opening's springs, so they flew in from the corner. Laid out before, at rest.
        UIView.performWithoutAnimation {
            menu.setNeedsLayout()
            menu.layoutIfNeeded()
            menu.items.setNeedsLayout()
            menu.items.layoutIfNeeded()
        }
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
        let start = view.convert(CGRect(x: 0, y: 0, width: view.bounds.width, height: min(view.bounds.height, ServerListView.rowHeight)), to: self)
        let end = raise(card, height: height, layout: layout, from: start, source: view)
        // 3.11.3 (the owner: the top server's own card showed behind its lifted one): hidden,
        // not made clear — the list sets its rows' alpha as it lays them out.
        row.isHidden = true
        hiddenRow = row
        return end
    }

    /// PTLab 2.80: a card of the subscription's head (its picture) that rises 4 % larger with a
    /// shadow, as a server's does, and grows to show the provider's description under it.
    ///
    /// 2.82 (the owner): only a closed subscription grows to show its description — it is
    /// hidden under its card meanwhile, so no copy of it stays behind when the card moves to
    /// make room for the menu. 2.83 (the owner): an open one lifts the whole part that is lit
    /// (`lift`: the title, the provider's lines, the filters), as before, rising in place; the
    /// description's lines come in as a held server's protocols do — each springs in after
    /// the one before it — and go as they do.
    private func liftSubscription(_ surface: SurfaceView, detail: String?, lift: CGRect) -> CGRect? {
        let open = surface.bounds.height > surface.header.frame.height + 1
        let detail = open ? nil : detail
        let head = open ? lift.intersection(surface.bounds)
            : CGRect(x: 0, y: 0, width: surface.bounds.width, height: min(surface.bounds.height, surface.headLightHeight))
        // 4.0 (the owner: the head's own edge stayed in the picture, its round end showing on
        // the grown card): with the «strip» edge the head is pictured without it — the card
        // draws its own, from top to bottom.
        let ownEdge = Trial.servers == .strip && surface.accent != nil && !open
        // PTLab 3.1 (the owner: something dark jerked as the menu closed): the pressed head is
        // at 85 % (`TapControl`) and the picture took it so — grey words that turned black at
        // once when the row came back. Pictured at full strength.
        // PTLab 3.3 (the owner: the words blinked once as the menu came, a server's do not):
        // only the control the finger holds — 3.2 took every control under the head, the
        // hidden ones (alpha 0) too, and the picture began empty.
        let pressed = Self.controls(in: surface).filter { $0.isHighlighted && !$0.isHidden && $0.alpha > 0.01 && $0.alpha < 1 }
        let alphas = pressed.map(\.alpha)
        // PTLab 3.2 (the owner: in 3.1 the dark jerk came at the start instead): the picture
        // starts as pressed and comes to full strength as the card rises.
        let pressedAlpha = pressed.map { $0.layer.presentation()?.opacity ?? Float($0.alpha) }.min().map { CGFloat($0) } ?? 1
        for control in pressed {
            control.layer.removeAnimation(forKey: "opacity")
            control.alpha = 1
        }
        if ownEdge { surface.edgeHeld = true }
        let snapshot = surface.resizableSnapshotView(from: head, afterScreenUpdates: ownEdge || !pressed.isEmpty, withCapInsets: .zero)
        if ownEdge { surface.edgeHeld = false }
        for (control, alpha) in zip(pressed, alphas) { control.alpha = alpha }
        guard head.width > 1, head.height > 1, let picture = snapshot else { return nil }
        let card = UIView(frame: CGRect(origin: .zero, size: head.size))
        card.backgroundColor = SurfaceView.card
        card.layer.cornerRadius = 22
        card.layer.cornerCurve = .continuous
        card.clipsToBounds = true
        picture.frame = CGRect(origin: .zero, size: head.size)
        picture.autoresizingMask = []
        /// What holds the picture and the description's lines.
        var content = card
        var inset: CGFloat = 0
        var height = head.height
        // PTLab 3.1 (the owner: the edge still jerked as the card rose, and in 3.0 its ends
        // were redrawn in pieces): the card is the edge's colour under a card 4 pt in from the
        // left with the same circular corners — the crescent between them is the list's edge
        // exactly (`edgePath`), and it grows with the card as one shape, no pieces to join.
        if ownEdge, let accent = surface.accent {
            let radius = surface.shownCornerRadius
            card.backgroundColor = .clear
            card.layer.cornerCurve = .circular
            card.layer.cornerRadius = radius
            let colour = UIView(frame: CGRect(x: 0, y: 0, width: radius * 2 + 8, height: head.height))
            colour.backgroundColor = accent
            colour.autoresizingMask = [.flexibleHeight]
            colour.isUserInteractionEnabled = false
            card.addSubview(colour)
            // 4 pt wider than the card: its right corners lie past the card's clip, so only
            // the card's own right corners show — no rim of the edge's colour there.
            let inner = UIView(frame: CGRect(x: 4, y: 0, width: head.width, height: head.height))
            inner.backgroundColor = SurfaceView.card
            inner.layer.cornerCurve = .circular
            inner.layer.cornerRadius = radius
            inner.clipsToBounds = true
            inner.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            inner.isUserInteractionEnabled = false
            card.addSubview(inner)
            content = inner
            inset = 4
            picture.frame.origin.x = -4
        }
        content.addSubview(picture)
        // PTLab 3.4 (the owner's frames: as the card rose, the edge's ends grew longer for a
        // frame and its body seemed to leave the card's side): the edge's thin ends were drawn
        // anew on every frame of the rise at a new fraction of a pixel, longer or shorter each
        // time. The card is drawn once into a picture and that picture moves and grows — the
        // same shape all the way up; at the scale it ends at, so its words stay sharp.
        if ownEdge {
            card.layer.shouldRasterize = true
            card.layer.rasterizationScale = (surface.window?.screen.scale ?? UIScreen.main.scale) * 1.04
        }
        if pressedAlpha < 0.99 {
            picture.alpha = pressedAlpha
            UIView.animate(withDuration: 0.25, delay: 0, options: [.curveEaseOut, .allowUserInteraction]) { picture.alpha = 1 }
        }
        var lines: [UILabel] = []
        if let detail, !detail.isEmpty {
            let font = ServerListView.noteFont
            let width = head.width - 40
            let all = Self.lines(of: detail, font: font, width: width)
            let most = max(1, Int(220 / ceil(font.lineHeight)))
            var shown = Array(all.prefix(most))
            if all.count > most, let last = shown.last { shown[shown.count - 1] = last.trimmingCharacters(in: .whitespaces) + "…" }
            let step = ceil(font.lineHeight)
            for (index, text) in shown.enumerated() {
                let label = UILabel(text, font: font, color: .secondaryLabel)
                label.frame = CGRect(x: 20 - inset, y: head.height + CGFloat(index) * step, width: width, height: step)
                label.autoresizingMask = []
                content.addSubview(label)
                lines.append(label)
            }
            height += CGFloat(shown.count) * step + 14
        }
        // Gone on the way back, as the protocols past a row's line are.
        let layout: (Bool) -> Void = { open in
            if !open { for line in lines { line.alpha = 0 } }
        }
        // As a held server's protocols: each line springs in after the one before it.
        for (index, line) in lines.enumerated() {
            line.alpha = 0
            line.transform = CGAffineTransform(translationX: -10, y: 0).scaledBy(x: 0.92, y: 0.92)
            UIView.animate(withDuration: 0.5, delay: 0.1 + Double(index) * 0.07, usingSpringWithDamping: 0.68, initialSpringVelocity: 0.4,
                           options: [.allowUserInteraction, .beginFromCurrentState]) {
                line.alpha = 1
                line.transform = .identity
            }
        }
        let end = raise(card, height: height, layout: layout, from: surface.convert(head, to: self), source: surface, stay: open, holdPlace: !open)
        if !open {
            surface.isHidden = true
            hiddenRow = surface
        }
        return end
    }

    /// Every pressable control in `view`, deepest included.
    private static func controls(in view: UIView) -> [UIControl] {
        view.subviews.flatMap { sub -> [UIControl] in (sub is UIControl ? [sub as! UIControl] : []) + controls(in: sub) }
    }

    /// The text broken into the lines it takes at this width.
    private static func lines(of text: String, font: UIFont, width: CGFloat) -> [String] {
        let storage = NSTextStorage(string: text, attributes: [.font: font])
        let manager = NSLayoutManager()
        let container = NSTextContainer(size: CGSize(width: width, height: .greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        manager.addTextContainer(container)
        storage.addLayoutManager(manager)
        var result: [String] = []
        var glyph = 0
        while glyph < manager.numberOfGlyphs {
            var range = NSRange()
            manager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: &range)
            let characters = manager.characterRange(forGlyphRange: range, actualGlyphRange: nil)
            result.append((text as NSString).substring(with: characters).trimmingCharacters(in: .newlines))
            glyph = max(glyph + 1, NSMaxRange(range))
        }
        return result
    }

    /// The lifted card rises from `start` — 4 % larger, a soft shadow under it — and grows
    /// to `height`; returns where it ends, for the menu.
    /// `stay`: it rises where it is (an open subscription's head over its own servers).
    private func raise(_ card: UIView, height: CGFloat, layout: @escaping (Bool) -> Void, from start: CGRect, source view: UIView, stay: Bool = false,
                       holdPlace: Bool = false) -> CGRect {
        liftedLayout = layout
        var end = start
        end.size.height = height
        let menu = ceil(max(44, items.systemLayoutSizeFitting(CGSize(width: HoldMenuMetrics.width, height: UIView.layoutFittingCompressedSize.height),
                                                             withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel).height))
        let grown = end.height * 0.02
        let top = bounds.minY + safeAreaInsets.top + 8, bottom = bounds.maxY - safeAreaInsets.bottom - 8
        if holdPlace {
            // 4.0.1 (the owner: «why does the subscription move, not the menu?»): a held
            // subscription stays where it is, growing down with its description; the menu goes
            // below it, or above it if it fits there. Only when it fits on neither side does the
            // card go up — as little as lets the menu fit under it, never over its description.
            if end.maxY + grown > bottom { end.origin.y = max(top + grown, bottom - grown - end.height) }
            let below = end.maxY + grown + HoldMenuMetrics.gap + menu <= bottom
            let above = end.minY - grown - HoldMenuMetrics.gap - menu >= top
            if !below, !above {
                let need = end.maxY + grown + HoldMenuMetrics.gap + menu - bottom
                end.origin.y = max(top + grown, end.minY - need)
            }
        } else {
            if !stay, end.maxY > bounds.height - safeAreaInsets.bottom - 80 { end.origin.y = start.maxY - height }
            raisePlace(&end, menu: menu, grown: grown, top: top, bottom: bottom, stay: stay)
        }
        return lift(card, to: end, from: start, source: view)
    }

    private func raisePlace(_ end: inout CGRect, menu: CGFloat, grown: CGFloat, top: CGFloat, bottom: CGFloat, stay: Bool) {
        // 3.10.8 (the owner: with the menu above, it covered the top of a tall card; below
        // it was fine): the menu goes below if it fits there; otherwise the card moves down
        // as far as it takes for the menu to fit above it, as a card at the bottom moves up.
        if !stay, end.maxY + grown + HoldMenuMetrics.gap + menu > bottom {
            let lowest = top + menu + HoldMenuMetrics.gap + grown
            if end.minY < lowest { end.origin.y = min(lowest, bottom - grown - end.height) }
        }
    }

    private func lift(_ card: UIView, to end: CGRect, from start: CGRect, source view: UIView) -> CGRect {
        let layout = liftedLayout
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
        let dark = traitCollection.userInterfaceStyle == .dark
        let rise = UIViewPropertyAnimator(duration: 0.42, timingParameters: UISpringTimingParameters(dampingRatio: 0.78, initialVelocity: .zero))
        rise.addAnimations {
            holder.frame = end
            holder.transform = CGAffineTransform(scaleX: 1.04, y: 1.04)
            layout?(true)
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
            self?.hiddenRow?.isHidden = false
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
            guard !reduce else { return }
            self.items.alpha = 0
            self.card.transform = CGAffineTransform(scaleX: 0.4, y: 1)
            self.stretch.transform = CGAffineTransform(scaleX: 1, y: 0.12)
        }
        // The row is shown again when the card has settled onto it (`settleServerCard`).
        if liftedFrom == nil { hiddenRow?.isHidden = false }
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
