import TunnelCore
import UIKit

// The list of the «Серверы» panel, laid out by hand so that opening and closing a
// subscription is one motion computed every frame (1.5.0 did the same): a spring
// drives how much of the subscription is open, and from that single value follow
// the container's height, the subscriptions below it, the server cards it
// uncovers, the surface colour and the chevron. Server rows are reused and exist
// only for the visible part of the list.

// MARK: - Spring

/// A damped spring towards `target`, stepped by the display link.
struct DisclosureSpring {
    var value: CGFloat
    var velocity: CGFloat = 0
    var target: CGFloat

    init(_ value: CGFloat) {
        self.value = value
        target = value
    }

    var isSettled: Bool { abs(value - target) < 0.0005 && abs(velocity) < 0.002 }

    /// 3.10.2 (the owner's videos: the end of a closing dragged — half a second of the
    /// filter strip standing, then gone): a closing runs on a clock, not the spring —
    /// 0.34 s, fast at first and slowing to a stop, with no long tail.
    var closeTime: CGFloat?
    var closeFrom: CGFloat = 1
    /// PTLab 2.86: the closing has reached shut and is settling (the value briefly below 0).
    var landed = false
    /// PTLab 2.94 (the owner: a subscription of many servers opened quicker and sharper than
    /// one of a few): the spring is in parts of the way, so a longer way was run as fast —
    /// more points a second. `pace` stretches its time with the way's length (`pace(for:)`).
    var pace: CGFloat = 1

    /// How much longer a way of `distance` points takes than the usual one: by the square
    /// root for an opening (as far as the eye goes, the same speed), less for a closing.
    static func pace(for distance: CGFloat, opening: Bool) -> CGFloat {
        let ratio = max(0.1, distance / 420)
        return opening ? min(1.45, max(0.8, ratio.squareRoot())) : min(1.2, max(0.92, pow(ratio, 0.25)))
    }

    /// The system's own feel: opening is the "snappy" spring (a hint of bounce as the
    /// container lands), closing the "smooth" one (no bounce) and a little quicker.
    mutating func step(_ dt: CGFloat) {
        let dt = dt / max(0.5, pace)
        // PTLab 2.86 (the owner: «the closing is too quick — it just shuts, nothing to it»):
        // a slower spring to shut (0.52 s), and at shut it does not stop dead: it carries on
        // a little past (the list below comes up a few points into the gap) and settles back
        // with a small bounce, like a lid that lands.
        // 2.87 (the owner: «a few variants would be better»): the closing spring is a choice
        // in the lab menu (`Trial.CloseSpring`); «as in the app» runs the release's below.
        let feel = Trial.closeSpring
        if target == 0, closeTime != nil, feel != .app {
            let response: CGFloat = landed ? feel.landResponse : feel.response
            let ratio: CGFloat = landed ? feel.landRatio : 1
            let goal: CGFloat = landed ? 0 : -0.05
            let omega = 2 * .pi / response
            let stiffness = omega * omega
            let damping = 2 * ratio * omega
            var left = min(dt, 1.0 / 30)
            while left > 0 {
                let h = min(left, 1.0 / 240)
                velocity += (stiffness * (goal - value) - damping * velocity) * h
                value += velocity * h
                left -= h
            }
            if !landed, value <= 0 {
                // Without a bounce it stops at shut, as the release does.
                if feel.bounce == 0 {
                    value = 0
                    velocity = 0
                    closeTime = nil
                    return
                }
                landed = true
            }
            if landed, abs(value) < 0.0006, abs(velocity) < 0.01 {
                value = 0
                velocity = 0
                closeTime = nil
                landed = false
            }
            return
        }
        if target == 0, closeTime != nil {
            // 3.10.8 (the owner: still a drag at the end — «try a new shape, imitate a
            // spring»): a real spring again, aimed a little past shut (4 %), and it stops
            // the moment it gets there — it lands with some speed left, like a lid
            // shutting, instead of creeping its last points over many frames. About 0.3 s.
            let response: CGFloat = 0.36
            let omega = 2 * .pi / response
            let stiffness = omega * omega
            let damping = 2 * omega
            let goal: CGFloat = -0.04
            var left = min(dt, 1.0 / 30)
            while left > 0 {
                let h = min(left, 1.0 / 240)
                velocity += (stiffness * (goal - value) - damping * velocity) * h
                value += velocity * h
                left -= h
            }
            if value <= 0 {
                value = 0
                velocity = 0
                closeTime = nil
            }
            return
        }
        let opening = target > 0.5
        // PTLab 3.8 (the owner's frames: opening, the card all but changed in one frame at the
        // start — 40 pt a frame by the third): a softer spring to open, about half the speed in
        // its first frames, the same small bounce as it lands.
        let response: CGFloat = opening ? 0.54 : 0.36
        let ratio: CGFloat = opening ? 0.88 : 1
        let omega = 2 * .pi / response
        let stiffness = omega * omega
        let damping = 2 * ratio * omega
        var left = min(dt, 1.0 / 30)
        while left > 0 {
            let h = min(left, 1.0 / 240)
            velocity += (stiffness * (target - value) - damping * velocity) * h
            value += velocity * h
            left -= h
        }
        if isSettled {
            value = target
            velocity = 0
        }
    }
}

// MARK: - Swipe

/// An action behind a row: a round button with its symbol (the title is for VoiceOver).
struct SwipeAction {
    var symbol: String
    var color: UIColor
    var title: String
    var handler: () -> Void
}

/// One action on the plate: its symbol in the action's colour over a slot of
/// the plate's full height.
final class PlateButton: UIControl {
    /// Replaced in place when the list hands the row the same actions again (3.1.7).
    var action: SwipeAction
    private let icon = UIImageView()
    /// Made as a finger is first on it (PTLab 3.40).
    private var shade: UIView?
    static let width: CGFloat = 50

    /// 3.1.6: symbols are drawn once and kept. The first swipe built them while
    /// the finger moved and the drop stuttered; the list warms them up front.
    private static var symbols: [String: UIImage] = [:]
    /// Draws the list's action symbols once, off screen (the sheet calls it as it opens).
    static func warmUp(_ names: [String] = ["pencil", "arrow.clockwise", "trash", "waveform.path.ecg"]) {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 24, height: 24))
        _ = renderer.image { _ in
            for name in names { symbol(name)?.withTintColor(.label).draw(in: CGRect(x: 0, y: 0, width: 24, height: 24)) }
        }
    }

    static func symbol(_ name: String) -> UIImage? {
        if let image = symbols[name] { return image }
        let image = UIImage(systemName: name, withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .semibold))
        symbols[name] = image
        return image
    }

    init(_ action: SwipeAction) {
        self.action = action
        super.init(frame: .zero)
        icon.image = Self.symbol(action.symbol)
        icon.contentMode = .center
        icon.tintColor = action.color
        icon.isUserInteractionEnabled = false
        addSubview(icon)
        accessibilityLabel = action.title
        isAccessibilityElement = true
        accessibilityTraits = .button
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    /// 3.2.7: the press is a whole round button around the symbol — a circle
    /// centred on it, as wide as the plate allows — not a tall tinted strip cut
    /// from the plate (the owner: «как будто обрывок»).
    override func layoutSubviews() {
        super.layoutSubviews()
        icon.bounds = CGRect(origin: .zero, size: bounds.size)
        icon.center = CGPoint(x: bounds.midX, y: bounds.midY)
        placeShade()
    }

    private func placeShade() {
        guard let shade else { return }
        let side = max(0, min(bounds.width - 4, bounds.height - 12, 44))
        shade.bounds = CGRect(x: 0, y: 0, width: side, height: side)
        shade.center = CGPoint(x: bounds.midX, y: bounds.midY)
        shade.layer.cornerRadius = side / 2
    }

    private func makeShade() -> UIView {
        if let shade { return shade }
        let shade = UIView()
        shade.isUserInteractionEnabled = false
        shade.backgroundColor = action.color.withAlphaComponent(0.18)
        shade.layer.cornerCurve = .continuous
        shade.alpha = 0
        insertSubview(shade, at: 0)
        self.shade = shade
        placeShade()
        return shade
    }

    override var isHighlighted: Bool {
        didSet {
            guard isHighlighted != oldValue else { return }
            let shade = makeShade()
            if isHighlighted {
                // Grows out of the symbol, which sinks a little under the finger.
                if shade.alpha < 0.05 { shade.transform = CGAffineTransform(scaleX: 0.55, y: 0.55) }
                UIView.animate(withDuration: 0.28, delay: 0, usingSpringWithDamping: 0.72, initialSpringVelocity: 0,
                               options: [.beginFromCurrentState, .allowUserInteraction]) {
                    shade.alpha = 1
                    shade.transform = .identity
                    self.icon.transform = CGAffineTransform(scaleX: 0.86, y: 0.86)
                }
            } else {
                // Lets go: the symbol springs back, the circle swells slightly and fades.
                UIView.animate(withDuration: 0.42, delay: 0, usingSpringWithDamping: 0.6, initialSpringVelocity: 0,
                               options: [.beginFromCurrentState, .allowUserInteraction]) {
                    self.icon.transform = .identity
                }
                UIView.animate(withDuration: 0.26, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction, .curveEaseOut]) {
                    shade.alpha = 0
                    shade.transform = CGAffineTransform(scaleX: 1.08, y: 1.08)
                }
            }
        }
    }
}

/// The actions behind a row (3.1.2): one plate of the card's colour, height and
/// rounding that comes out of the card's right side as the card moves away —
/// a thin capsule first, then wider with the finger. The symbols sit at their
/// final places against the right end and are uncovered as the plate widens
/// (it clips them), as in the reference the owner gave.
private final class ActionPlate: UIView {
    private(set) var buttons: [PlateButton] = []
    /// The card's colour. 3.5 beta 4 (the owner): the plate takes it gradually over
    /// the swipe, as the open head's card does (`SurfaceView.cardShown`), not at once.
    var tint: UIColor = SurfaceView.card {
        didSet { shownTint = -1 }
    }
    /// PTLab 3.41: the colour is a see-through veil and stays one (drawn at full strength it was a white plate).
    var veiled = false
    private var shownTint: CGFloat = -1

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = true
        layer.cornerCurve = .continuous
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    var fullWidth: CGFloat { CGFloat(buttons.count) * PlateButton.width + 8 }

    /// 3.1.7: the same actions again (every ping or traffic update hands them
    /// over) keep the buttons that are already built and drawn; only their
    /// handlers change.
    func set(_ actions: [SwipeAction], tap: @escaping (SwipeAction) -> Void) {
        if buttons.count == actions.count, zip(buttons, actions).allSatisfy({ Self.same($0.action, $1) }) {
            for (button, action) in zip(buttons, actions) { button.action = action }
            return
        }
        buttons.forEach { $0.removeFromSuperview() }
        buttons = actions.map { action in
            let button = PlateButton(action)
            button.addAction(UIAction { [weak button] _ in
                if let button { tap(button.action) }
            }, for: .touchUpInside)
            addSubview(button)
            return button
        }
    }

    private static func same(_ a: SwipeAction, _ b: SwipeAction) -> Bool {
        a.symbol == b.symbol && a.title == b.title && a.color == b.color
    }

    /// The plate's frame for this frame of the swipe; the buttons keep their
    /// places against its right end.
    ///
    /// 3.1.5: while it is narrower than the card is tall, the plate is a drop —
    /// a circle as tall as it is wide, centred on the card — so it flows out of
    /// the card's edge round, grows into a capsule and then into the full plate,
    /// and goes back the same way. A full-height sliver had no room to round
    /// its ends and looked like a sharp-edged strip.
    func place(_ frame: CGRect, radius: CGFloat) {
        let full = frame.height
        // PTLab 3.16 (the owner: by a long description the head's card stood taller than its
        // actions): a card taller than the plate is wide never let the drop reach its height —
        // the drop was only as tall as the plate was wide. Over the opening the drop now grows
        // to the card's full height by the time the plate is out.
        let grown: CGFloat = fullWidth > 0 && full > fullWidth ? frame.width * (full / fullWidth) : frame.width
        let height = min(full, max(0, grown))
        let shaped = CGRect(x: frame.minX, y: frame.minY + (full - height) / 2, width: frame.width, height: height)
        if self.frame != shaped { self.frame = shaped }
        // 3.1.9: the rounding goes from the capsule's (half the height) to the
        // card's over the rest of the opening. It used to drop to the card's at
        // once when the drop reached full height: the plate's ends took their
        // final corners while its left side was still growing, and the first
        // opening looked as if the whole plate had appeared at once.
        // (A plate of one action is narrower than the card is tall: it rounds
        // off over its second half.)
        let start = min(full, fullWidth / 2)
        let corner: CGFloat
        let half = min(height, frame.width) / 2
        if frame.width <= start {
            corner = half
        } else {
            let t = max(0, min(1, (frame.width - start) / max(1, fullWidth - start)))
            let eased = t * t * (3 - 2 * t)
            corner = min(half, half + (radius - half) * eased)
        }
        if layer.cornerRadius != corner { layer.cornerRadius = corner }
        // The first points come in as the drop grows, not as a hard-edged speck.
        let fade = max(0, min(1, frame.width / 14))
        if alpha != fade { alpha = fade }
        // Its colour comes in over two thirds of the way out, with the same easing
        // as the open head's card.
        let colour = SurfaceView.cardShown(frame.width, travel: fullWidth)
        if abs(colour - shownTint) > 0.004 {
            shownTint = colour
            backgroundColor = tint.withAlphaComponent(veiled ? colour * tint.resolvedColor(with: traitCollection).cgColor.alpha : colour)
        }
        var right = frame.width - 4
        for button in buttons.reversed() {
            // The symbols keep their place on the card while the drop is shorter.
            let slot = CGRect(x: right - PlateButton.width, y: -(full - height) / 2, width: PlateButton.width, height: full)
            if button.frame != slot { button.frame = slot }
            // A symbol shows once most of its slot is uncovered (3.5 beta 4: back as
            // it was — beta 2 lit it earlier and a cut sliver of it showed).
            let shown = max(0, min(1, (slot.maxX - max(0, slot.minX)) / PlateButton.width))
            let alpha = max(0, min(1, (shown - 0.45) / 0.45))
            if button.alpha != alpha { button.alpha = alpha }
            right -= PlateButton.width
        }
        let hidden = frame.width < 1
        if isHidden != hidden { isHidden = hidden }
    }
}

/// A row whose card moves aside for its actions. A full swipe only opens them:
/// nothing is ever deleted by a swipe alone.
///
/// The motion is one spring stepped every frame (`SpringDriver`, 3.0.4), so a
/// row caught mid-way continues from where it is, with the finger's speed both
/// ways.
///
/// 3.1.2: the card moves left as a whole (it slides under the edge of the
/// subscription, or of the screen), and the actions come out of its right side
/// as one plate of its own colour, height and rounding (`ActionPlate`): a thin
/// capsule that widens with the finger and uncovers the symbols, which wait at
/// their places against its right end. 3.0.6 shrank the card and grew round
/// buttons beside it; 3.0.5 slid only the content; 3.0.4 slid the card with
/// circles behind it.
class SwipeRow: UIView, UIGestureRecognizerDelegate {
    /// What stays in place: it holds `host` (the card, or the head's tap area).
    /// The list scales it while a card is being uncovered.
    let front = UIView()
    /// The card or tap area in `front`: it moves aside as a whole.
    var host: UIView? {
        didSet {
            guard host !== oldValue else { return }
            clip.removeFromSuperview()
            host?.addSubview(clip)
            setNeedsLayout()
        }
    }
    /// The content of the card; subclasses put it here.
    let sliding = PassThroughView()
    /// Keeps the content inside the card (a plain rectangle).
    private let clip = PassThroughView()

    /// PTLab 3.34: the width of what a stack may hide. Hidden, the stack takes it down to nothing;
    /// were both required, each hiding would cost Auto Layout a conflict to report and to undo.
    static func room(_ width: NSLayoutConstraint) {
        width.priority = UILayoutPriority(999)
        width.isActive = true
    }

    /// Height of the content; the view itself may be shorter while it is uncovered.
    var contentHeight: CGFloat = 63
    /// PTLab 3.10: how much shorter than the content the actions' plate is (an open
    /// subscription's swiped head is shorter than the head, so the description stays clear).
    var plateTrim: CGFloat = 0
    /// How far out the card was when a let-go close began (nil while the finger
    /// holds it, opening, or at rest).
    private(set) var closingFrom: CGFloat?
    /// The card's distance from the row's sides: a row spans its whole
    /// subscription, so a card moving aside slides under the subscription's edge.
    var cardInset: CGFloat = 0 {
        didSet { if cardInset != oldValue { setNeedsLayout() } }
    }
    /// The card's rounding, which the plate takes.
    var tileRadius: CGFloat = 14
    /// The card's colour, which the plate takes.
    var tileColor: UIColor = SurfaceView.card {
        didSet { if tileColor != oldValue { plate.tint = tileColor } }
    }
    /// It is a see-through veil (`TrialGroup.fill`).
    var tileVeiled = false {
        didSet { plate.veiled = tileVeiled }
    }
    var onOpen: ((SwipeRow) -> Void)?
    /// 3.8 beta 4 (the owner, for the rules): with this, a long swipe (past half the
    /// row, or a fast flick past the actions) takes the card off to the left and calls
    /// it — deleted in one move. Nil (the servers): the swipe stops at the actions.
    var fullSwipe: (() -> Void)?
    private var fullArmed = false
    private var flying = false
    /// Every placement (the swipe offset), on every frame: the list moves the
    /// surface with a card that has none of its own.
    var onSlide: ((CGFloat) -> Void)?
    /// PTLab 2.80–2.82: how far the plate has taken its colour (0…1), on every frame of a
    /// swipe — the card changes its own colour by the same share (2.82, the owner: the row
    /// went grey at once while the plate greyed with the finger, and came back late and hard).
    var onTint: ((CGFloat) -> Void)?
    /// The actions' plate, beside the card; touches outside it reach the row. It stands in the row once its buttons are
    /// about to be needed (PTLab 3.40), and not while the servers' panel is away.
    private let rail = PassThroughView()
    private let plate = ActionPlate()
    /// The actions are fully out (a light tap of the haptics when they get there).
    private var fullyOut = false
    private(set) var offset: CGFloat = 0
    private var panStart: CGFloat = 0
    /// PTLab 3.27: the pin and the grip while ordering, and the room they take.
    ///
    /// PTLab 3.40 (the owner's log: a row that came into view, or left it, took most of a frame): iOS has so much to do
    /// for each view that comes and goes. What a row does without as a rule is made when it is first asked for.
    private(set) var order: OrderTools?
    var onPin: (() -> Void)?
    var onGrip: ((UILongPressGestureRecognizer) -> Void)?

    fileprivate func makeOrder(from edge: CGFloat, level: UIView) -> OrderTools {
        if let order { return order }
        let tools = OrderTools()
        tools.onPin = { [weak self] in self?.onPin?() }
        tools.onGrip = { [weak self] press in self?.onGrip?(press) }
        // In its place from the first: what comes next may be a motion.
        UIView.performWithoutAnimation {
            sliding.addSubview(tools)
            NSLayoutConstraint.activate([
                tools.trailingAnchor.constraint(equalTo: sliding.trailingAnchor, constant: -edge),
                tools.centerYAnchor.constraint(equalTo: level.centerYAnchor),
            ])
            if bounds.width > 0 { layoutIfNeeded() }
        }
        order = tools
        return tools
    }
    private lazy var spring = SpringDriver { [weak self] value in
        guard let self else { return }
        self.offset = value
        self.placeFront()
    }
    private static let gap: CGFloat = 6

    /// The buttons are built when a swipe first needs them, not with the row: rows
    /// appear by the dozen as a subscription opens.
    var actions: [SwipeAction] = [] {
        didSet {
            railStale = true
            if !plate.buttons.isEmpty || offset != 0 { rebuildRail() }
            if offset == 0 { wantPlate() }
        }
    }

    /// 3.1.6: the plate is built just after the row appears, between frames of
    /// nothing, so the first swipe only moves views that already exist.
    ///
    /// PTLab 3.34 (the owner's video: closing subscriptions, something jerked now and then): just
    /// after was in the middle of the very motion that had brought the row. The list is asked to
    /// find the time (`ServerListView.lookAhead`); without one it is a moment later, as before.
    func wantPlate() {
        guard !wantsPlate, !actions.isEmpty, railStale || !prepared else { return }
        wantsPlate = true
        if let onPlateWanted { onPlateWanted(); return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in self?.preparePlate() }
    }

    private(set) var wantsPlate = false
    var onPlateWanted: (() -> Void)?

    /// The current buttons have been drawn once.
    private var prepared = false

    /// Above the card: it lets every touch outside the plate through.
    private func putRail() {
        guard rail.superview == nil else { return }
        rail.frame = cardRect
        addSubview(rail)
    }

    /// The panel is away: nobody swipes anything there (`preparePlate` puts the buttons back), nor sets an order. False:
    /// nothing of that is here.
    func putAway() -> Bool {
        var any = false
        if let order, order.shown == nil {
            order.removeFromSuperview()
            self.order = nil
            any = true
        }
        if rail.superview != nil, offset == 0, !panning, !spring.isRunning {
            rail.removeFromSuperview()
            prepared = false
            wantsPlate = !actions.isEmpty
            any = true
        }
        return any
    }

    func preparePlate() {
        wantsPlate = false
        guard window != nil, !isHidden, !actions.isEmpty, offset == 0, !panning else { return }
        putRail()
        if railStale { rebuildRail() }
        guard !prepared else { return }
        prepared = true
        // The new buttons' own layout first: it folds the plate away.
        layoutIfNeeded()
        warmPlate()
    }

    /// 3.1.7: the plate is really drawn once before the first swipe, at full width
    /// and all but transparent, for one frame. 3.1.6 laid it out and hid it again
    /// in the same transaction, so nothing reached the screen: the first swipe
    /// still made Core Animation render the plate, its rounded clip and the
    /// symbols for the first time, and the drop jumped. The second swipe was smooth.
    private func warmPlate() {
        plate.place(CGRect(x: rail.bounds.width - railWidth, y: 0, width: railWidth, height: contentHeight), radius: tileRadius)
        // PTLab 3.39 (the owner's screenshot): 0.012 was three shades of 255, and on a dark card the symbols showed.
        plate.alpha = 0.0025
        plate.isUserInteractionEnabled = false
        plate.layoutIfNeeded()
        // A few frames later, unless a swipe has taken the plate meanwhile.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
            guard let self else { return }
            self.plate.isUserInteractionEnabled = true
            guard !self.panning, !self.spring.isRunning else { return }
            self.placeFront()
        }
    }
    private var railStale = false

    /// How far the card moves to show every action: the plate and the gap before it.
    var railWidth: CGFloat {
        plate.buttons.isEmpty ? 0 : plate.fullWidth + Self.gap
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        addSubview(front)
        plate.tint = tileColor
        plate.isHidden = true
        rail.addSubview(plate)
        clip.clipsToBounds = true
        clip.addSubview(sliding)
        let pan = UIPanGestureRecognizer(target: self, action: #selector(panned(_:)))
        pan.delegate = self
        addGestureRecognizer(pan)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    private func rebuildRail() {
        railStale = false
        let built = plate.buttons.map(ObjectIdentifier.init)
        plate.set(actions) { [weak self] action in
            Haptics.tap()
            self?.close(animated: true)
            action.handler()
        }
        // The same buttons, doing the same for another server: nothing to lay out or to draw.
        guard plate.buttons.map(ObjectIdentifier.init) != built else { return }
        prepared = false
        setNeedsLayout()
    }

    /// The card's place in the row when it is at rest.
    private var cardRect: CGRect {
        CGRect(x: cardInset, y: 0, width: max(0, bounds.width - 2 * cardInset), height: contentHeight)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let rect = cardRect
        if rail.frame != rect { rail.frame = rect }
        // bounds and center, never frame: the list scales the front of a card being
        // uncovered, and a frame set under a transform moves it.
        let size = CGRect(origin: .zero, size: rect.size)
        if front.bounds != size { front.bounds = size }
        let center = CGPoint(x: rect.midX, y: rect.midY)
        if front.center != center { front.center = center }
        if let host {
            if host.bounds != size { host.bounds = size }
            let middle = CGPoint(x: size.midX, y: size.midY)
            if host.center != middle { host.center = middle }
        }
        if clip.frame != size { clip.frame = size }
        if sliding.frame != size { sliding.frame = size }
        placeFront()
    }

    /// The card at the offset and the plate in the room it leaves. Called on every
    /// frame of a swipe: a transform and the plate's frame change, nothing else.
    private func placeFront() {
        let move = offset == 0 ? CGAffineTransform.identity : CGAffineTransform(translationX: offset, y: 0)
        if let host, host.transform != move { host.transform = move }
        onSlide?(offset)
        // 3.6.17 (the owner: «Выбрать несколько» from the swipe left long names cut,
        // the ping gone): the action emptied the buttons (none while selecting) while
        // the plate stood open, and an empty plate was never placed again — it stayed
        // over the row's right part in the card's colour. Without buttons it folds away.
        guard !plate.buttons.isEmpty else {
            if plate.frame.width > 0 { plate.place(CGRect(x: rail.bounds.width, y: 0, width: 0, height: contentHeight), radius: tileRadius) }
            onTint?(0)
            return
        }
        let pulled = max(0, -offset)
        let full = railWidth
        // The gap opens with the swipe, so the plate starts as a sliver right away.
        let gap = Self.gap * min(1, pulled / max(1, full))
        let width = max(0, pulled - gap)
        let height = max(0, contentHeight - plateTrim)
        plate.place(CGRect(x: rail.bounds.width - width, y: 0, width: width, height: height), radius: tileRadius)
        onTint?(width < 1 ? 0 : SurfaceView.cardShown(width, travel: plate.fullWidth))
        let out = pulled > full - 2
        if out != fullyOut {
            fullyOut = out
            if out, panning { Haptics.soft(0.45) }
        }
    }

    #if LAB
    /// For `LabFilm`, which has no fingers: swiped aside, as by a flick, or back.
    func labSwipe(_ out: Bool) {
        guard out else { close(animated: true); return }
        putRail()
        if railStale { rebuildRail() }
        onOpen?(self)
        set(offset: -railWidth, animated: true, velocity: -900)
    }
    #endif

    var isOpen: Bool { offset < -1 || (spring.isRunning && spring.target < -1) }
    /// In the finger's hand, or on its way after it.
    var isMoving: Bool { panning || spring.isRunning }

    func close(animated: Bool) { set(offset: 0, animated: animated, velocity: 0) }

    private var panning = false

    private func set(offset target: CGFloat, animated: Bool, velocity: CGFloat) {
        pendingOffset = nil
        guard animated, window != nil else {
            spring.stop()
            closingFrom = nil
            offset = target
            placeFront()
            return
        }
        // Opening lands with a hint of give; closing glides home without it.
        // PTLab 3.9 (the owner's video: a hard swipe carried the card well past its actions):
        // the flick's speed is taken only up to an ordinary one.
        let velocity = max(-1100, min(1100, velocity))
        // PTLab 3.17: a let-go close tells the card where it started, so the parted head and
        // body can meet in step with the card's way home, however fast it goes.
        closingFrom = target == 0 && offset < -1 ? -offset : nil
        spring.run(from: offset, to: target, velocity: velocity, feel: target < 0 ? .snappy : .smooth)
    }

    /// The finger's latest place, applied by the pacer on the next frame.
    private var pendingOffset: CGFloat?
    private lazy var pacer = FramePacer { [weak self] in
        guard let self else { return false }
        if let pending = self.pendingOffset {
            self.pendingOffset = nil
            self.offset = pending
            self.placeFront()
            return true
        }
        return self.panning
    }

    /// 3.1.9: the display is brought to 120 Hz as the finger lands on a row,
    /// before the swipe is even recognised; it falls back on its own
    /// when the touch turns out to be a tap or a scroll.
    /// PTLab 3.30 (the owner: in «Порядок серверов» opening a subscription looked like
    /// 60 Hz): rows have no actions there, and only a row with actions woke the display. A tap
    /// that opens a subscription needs the full rate as much as a swipe does.
    func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldReceive _: UITouch) -> Bool {
        if gesture is UIPanGestureRecognizer, !UIAccessibility.isReduceMotionEnabled { pacer.start() }
        return true
    }

    override func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
        // PTLab 3.35 (the owner: held, the description did not bring up the menu): the view a finger
        // lands on is asked about the gestures of those above it as well. On the description that is
        // the row itself, and it answered all of them for its own swipe: the list was neither held
        // nor scrolled from there.
        guard gesture.view === self else { return super.gestureRecognizerShouldBegin(gesture) }
        guard let pan = gesture as? UIPanGestureRecognizer, !actions.isEmpty, !flying else { return false }
        // A swipe from the very edge of the screen belongs to the sheet (it closes
        // it), while that gesture is on.
        if MinimalServersViewController.edgeCloseEnabled, let window {
            let edge = MinimalServersViewController.edgeWidth
            let start = pan.location(in: window).x - pan.translation(in: window).x
            if start < edge || start > window.bounds.width - edge { return false }
        }
        let velocity = pan.velocity(in: self)
        return abs(velocity.x) > abs(velocity.y) * 1.2 && (velocity.x < 0 || isOpen)
    }

    @objc private func panned(_ pan: UIPanGestureRecognizer) {
        let width = railWidth
        switch pan.state {
        case .began:
            putRail()
            if railStale { rebuildRail() }
            Haptics.prepare()
            // Caught mid-way: the finger takes the row where it shows.
            spring.stop()
            closingFrom = nil
            panStart = offset
            // 3.1.7: the pan is recognised only after the finger has gone some way
            // (more on the first touch of a list); that distance used to land in one
            // frame and the card jumped. The card now starts from where it is.
            pan.setTranslation(.zero, in: self)
            panning = true
            onOpen?(self)
        case .changed:
            var next = panStart + pan.translation(in: self).x
            // Past the actions and past the resting place the row resists, softly —
            // unless a long swipe deletes (`fullSwipe`): then it follows the finger.
            if fullSwipe == nil, next < -width { next = -width - rubber(-width - next, limit: 90) }
            if fullSwipe != nil {
                let armed = next < -bounds.width * 0.5
                if armed != fullArmed {
                    fullArmed = armed
                    Haptics.soft(0.55)
                }
            }
            if next > 0 { next = rubber(next, limit: 30) }
            // 3.1.9: placed on the display's next frame, at 120 Hz (`FramePacer`).
            pendingOffset = next
            pacer.start()
        case .ended, .cancelled:
            panning = false
            if let pending = pendingOffset {
                pendingOffset = nil
                offset = pending
                placeFront()
            }
            pacer.stop()
            let velocity = pan.velocity(in: self).x
            fullArmed = false
            if pan.state == .ended, fullSwipe != nil, offset < -bounds.width * 0.5 || (velocity < -1500 && offset < -width) {
                flyAway(velocity: velocity)
                return
            }
            // Where a free flick would come to rest decides, as the system's lists do.
            let projected = offset + velocity * 0.1
            let open = pan.state == .ended && (velocity < -500 || (velocity < 500 && projected < -width / 2))
            set(offset: open ? -width : 0, animated: true, velocity: velocity)
        default: break
        }
    }

    /// 3.8 beta 4: the card goes off to the left, then `fullSwipe` (the list takes the row away).
    func flyAway(velocity: CGFloat = 0) {
        guard !flying, let done = fullSwipe else { return }
        flying = true
        Haptics.tap()
        set(offset: -bounds.width - 12, animated: true, velocity: min(velocity, -600))
        // 3.8 beta 5 (the owner: a jerk after the delete): the red plate goes with the
        // card, so no empty plate is left standing until the list takes the row away.
        UIView.animate(withDuration: 0.2, delay: 0.04, options: [.curveEaseIn]) { self.rail.alpha = 0 }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.24) { done() }
    }

    /// iOS's rubber band: the further past, the less it follows, never beyond `limit`.
    private func rubber(_ distance: CGFloat, limit: CGFloat) -> CGFloat {
        guard distance > 0 else { return 0 }
        return limit * (1 - 1 / (distance * 0.55 / limit + 1))
    }

    /// How far past its own bottom the card takes touches: an open subscription's head has its
    /// description there, down to the filters. The description is a part of that card (3.14: swiped,
    /// it can be dragged back by it; 4.0.4: a swipe begins on it as well).
    var reach: CGFloat = 0

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        if super.point(inside: point, with: event) { return true }
        return point.y >= 0 && point.y < bounds.height + reach && point.x >= 0 && point.x <= bounds.width
    }

    /// The actions are as tall as the whole card (PTLab 3.13). Past the row's own bottom, where the
    /// views holding them end, they are looked for here.
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        guard hit === self, point.y > bounds.height, rail.superview != nil else { return hit }
        return plate.hitTest(convert(point, to: plate), with: event) ?? hit
    }

    /// Where a finger landed on the description, and whether it may still be a tap.
    private var below: (start: CGPoint, tap: Bool)?

    /// PTLab 3.35 (the owner: a tap on the description did not close the subscription): a touch
    /// there is a touch on the head, which dims under it and takes the tap (a swipe that is open is
    /// closed first). It stays with the row: passed on, it reached the list, and that closes an open
    /// swipe at once, under a finger that means to drag it back.
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first, touch.location(in: self).y > bounds.height else {
            super.touchesBegan(touches, with: event)
            return
        }
        below = (touch.location(in: nil), true)
        (host as? TapControl)?.isHighlighted = true
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let below, let touch = touches.first else {
            super.touchesMoved(touches, with: event)
            return
        }
        let here = touch.location(in: nil)
        guard below.tap, hypot(here.x - below.start.x, here.y - below.start.y) >= TapControl.slack else { return }
        self.below?.tap = false
        (host as? TapControl)?.isHighlighted = false
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let below else {
            super.touchesEnded(touches, with: event)
            return
        }
        self.below = nil
        (host as? TapControl)?.isHighlighted = false
        if below.tap, !panning { (host as? TapControl)?.onTap?() }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard below != nil else {
            super.touchesCancelled(touches, with: event)
            return
        }
        below = nil
        (host as? TapControl)?.isHighlighted = false
    }
}

// MARK: - Rows

/// Holds other views without taking touches itself: those between its
/// subviews reach the view behind (the row's card).
final class PassThroughView: UIView {
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        return hit === self ? nil : hit
    }
}

/// Lets touches between its controls through to the view behind (the row's card).
final class PassThroughStackView: UIStackView {
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        return hit === self ? nil : hit
    }
}

/// One server: flag, name, protocol badges and the latency (tap it to test again).
/// PTLab 3.27 (the owner): the server order on the panel itself, no page of its own —
/// More → «Порядок серверов» puts a pin and a grip at the right of every subscription
/// and server; the grip, held, carries the row.
final class OrderTools: UIView {
    static let width: CGFloat = 76
    let pin = UIButton(type: .system)
    let grip = UIImageView(image: UIImage(systemName: "line.3.horizontal", withConfiguration: UIImage.SymbolConfiguration(pointSize: 16, weight: .medium)))
    var onPin: (() -> Void)?
    var onGrip: ((UILongPressGestureRecognizer) -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        translatesAutoresizingMaskIntoConstraints = false
        isUserInteractionEnabled = false
        pin.alpha = 0
        grip.alpha = 0
        pin.addAction(UIAction { [weak self] _ in
            Haptics.selection()
            self?.onPin?()
        }, for: .touchUpInside)
        pin.accessibilityLabel = L("Закрепить")
        grip.tintColor = .tertiaryLabel
        grip.contentMode = .center
        grip.isUserInteractionEnabled = true
        grip.accessibilityLabel = L("Переместить")
        let press = UILongPressGestureRecognizer(target: self, action: #selector(pressed(_:)))
        press.minimumPressDuration = 0.12
        grip.addGestureRecognizer(press)
        for part in [pin, grip] as [UIView] {
            part.translatesAutoresizingMaskIntoConstraints = false
            addSubview(part)
        }
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: Self.width), heightAnchor.constraint(equalToConstant: 48),
            pin.leadingAnchor.constraint(equalTo: leadingAnchor), pin.topAnchor.constraint(equalTo: topAnchor),
            pin.bottomAnchor.constraint(equalTo: bottomAnchor), pin.widthAnchor.constraint(equalToConstant: 34),
            grip.leadingAnchor.constraint(equalTo: pin.trailingAnchor), grip.trailingAnchor.constraint(equalTo: trailingAnchor),
            grip.topAnchor.constraint(equalTo: topAnchor), grip.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    @objc private func pressed(_ press: UILongPressGestureRecognizer) { onGrip?(press) }

    /// nil: not ordering; otherwise whether the row is pinned, as shown.
    private(set) var shown: Bool?
    private var drawnPinned: Bool?

    /// nil: not ordering (hidden); otherwise whether the row is pinned.
    func show(pinned: Bool?) {
        shown = pinned
        // Each on its own: they come and go one after the other (`OrderFan`).
        for part in [pin, grip] as [UIView] { part.alpha = pinned == nil ? 0 : 1 }
        isUserInteractionEnabled = pinned != nil
        guard let pinned, pinned != drawnPinned else { return }
        drawnPinned = pinned
        let symbol = pinned ? "pin.fill" : "pin"
        pin.setImage(UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .medium)), for: .normal)
        pin.tintColor = pinned ? Theme.text : UIColor.tertiaryLabel.withAlphaComponent(0.5)
        pin.accessibilityLabel = pinned ? L("Открепить") : L("Закрепить")
    }
}

final class ServerRowView: SwipeRow {
    let card = TapControl()
    let flag = UILabel(font: .systemFont(ofSize: 22))
    /// 3.6.7 (the owner): a server whose country is unknown (was the globe); a dashed pin since 3.6.10.
    private var globe: UIImageView?
    private let leading = UIView()
    let name = UILabel(font: Theme.font(16, .medium))
    let badges = BadgeRow()
    let check = UIImageView(image: UIImage(systemName: "checkmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: 12, weight: .bold)))
    let ping = UILabel(font: Theme.font(13), color: .secondaryLabel)
    /// The figure, and in its place the spinner while it is tested.
    private let latency = UIStackView(.horizontal, spacing: 0, alignment: .center, [])
    private var spinner: UIActivityIndicatorView?
    let pingButton = TapControl()
    /// «Выбрать несколько»: the selection circle in front of the row.
    let mark = UIImageView()
    /// Where the row ends: at its card's side, or, while ordering, short of the pin and the grip.
    private var rowEnd: NSLayoutConstraint?
    private(set) var key: (subscription: Int64, node: String) = (0, "")
    /// PTLab 3.34: the state of the list it was filled at (`ServerListView.edition`).
    var edition = -1
    /// A single server shown on its own: the subscription surface is its card.
    /// The plate takes the subscription's rounding then (3.1.2), and the surface lets
    /// the card's content move out past its sides.
    var plain = false {
        didSet {
            card.backgroundColor = plain ? .clear : (restColor ?? SurfaceView.card)
            tileRadius = plain ? 24 : 14
        }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        // Cut at the container's edge by the surface (`SurfaceView.body`); faded without
        // an offscreen group pass (each layer fades on its own).
        layer.allowsGroupOpacity = false
        // A plain dim when pressed: the spreading shade is kept for the two big
        // buttons of Home (it cost frames as the list moved under it).
        card.pressScale = 1
        card.backgroundColor = SurfaceView.card
        card.layer.cornerRadius = 14
        card.layer.cornerCurve = .continuous
        front.addSubview(card)
        host = card
        // PTLab 2.80 (the owner: swiped, the row and its actions ran together): with the
        // rows in the card's colour, a swiped row and its plate each take a colour of their own.
        if Trial.cardRows || Trial.servers != .off {
            tileColor = SurfaceView.container
            onTint = { [weak self] share in self?.showTint(share) }
        }
        check.tintColor = Theme.accentInk
        check.setContentHuggingPriority(.required, for: .horizontal)
        // 3.1.12: a long name gives way (…) and the checkmark stays whole beside it.
        // (Short of required, as `room`: hidden, it takes none.)
        check.setContentCompressionResistancePriority(UILayoutPriority(999), for: .horizontal)
        name.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        ping.textAlignment = .right
        // 3.6.16 (the owner: a jerk going into and out of a selection, with a
        // subscription open): the ping column narrows for the circle; the label drew
        // its text for the new width at once while its frame was still on the way, so
        // «171 ms» jumped left and came back. Kept at the right edge as it moves.
        ping.contentMode = .right
        name.lineBreakMode = .byTruncatingTail
        lead(with: flag)
        leading.widthAnchor.constraint(equalToConstant: 30).isActive = true
        let titleRow = UIStackView(.horizontal, spacing: 6, alignment: .center, [name, check, UIView()])
        let text = UIStackView(.vertical, spacing: 5, alignment: .fill, [titleRow, badges])
        latency.addArrangedSubview(ping)
        latency.isUserInteractionEnabled = false
        pingButton.addSubview(latency)
        // 3.5.19 (the owner: a tap meant for the ping chose the server): the button
        // reaches the card's right edge and is wider; the figure stays where it was.
        // 3.8.1 (the owner: names cut short by the ping's wide tap room): the button keeps
        // its room, but over the row — the name and badges go under its empty part, up
        // to the figure itself (`pingSpace`: what the figure takes).
        latency.translatesAutoresizingMaskIntoConstraints = false
        ping.setContentHuggingPriority(.required, for: .horizontal)
        ping.setContentCompressionResistancePriority(.required, for: .horizontal)
        NSLayoutConstraint.activate([
            latency.trailingAnchor.constraint(equalTo: pingButton.trailingAnchor, constant: -16),
            latency.topAnchor.constraint(equalTo: pingButton.topAnchor), latency.bottomAnchor.constraint(equalTo: pingButton.bottomAnchor),
            latency.leadingAnchor.constraint(greaterThanOrEqualTo: pingButton.leadingAnchor, constant: 8),
        ])
        pingWidth = pingButton.widthAnchor.constraint(greaterThanOrEqualToConstant: 96)
        pingWidth?.isActive = true
        let fit = pingButton.widthAnchor.constraint(equalToConstant: 0)
        fit.priority = .defaultLow
        fit.isActive = true
        // 3.8.3 (the owner: names still cut short): the room is the figure itself (no
        // reserve for «1234 ms»), 8 pt from the name.
        let pingSpace = UIView()
        pingSpace.isUserInteractionEnabled = false
        let snug = pingSpace.widthAnchor.constraint(equalTo: latency.widthAnchor, constant: 16)
        snug.priority = .defaultHigh
        mark.contentMode = .center
        mark.isHidden = true
        mark.setContentHuggingPriority(.required, for: .horizontal)
        let row = PassThroughStackView(.horizontal, spacing: 12, alignment: .center, [mark, leading, text, pingSpace])
        row.setCustomSpacing(8, after: text)
        text.isUserInteractionEnabled = false
        leading.isUserInteractionEnabled = false
        sliding.addSubview(row)
        row.translatesAutoresizingMaskIntoConstraints = false
        let end = row.trailingAnchor.constraint(equalTo: sliding.trailingAnchor)
        rowEnd = end
        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: sliding.topAnchor), row.bottomAnchor.constraint(equalTo: sliding.bottomAnchor),
            row.leadingAnchor.constraint(equalTo: sliding.leadingAnchor, constant: 14), end,
        ])
        pingButton.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(pingButton)
        // 3.8.1 crashed opening the servers: the figure and its room were tied before
        // they were in one view (no common ancestor). Tied once both are in the row.
        NSLayoutConstraint.activate([
            snug, pingSpace.widthAnchor.constraint(greaterThanOrEqualTo: latency.widthAnchor, constant: 16),
            pingSpace.heightAnchor.constraint(equalTo: row.heightAnchor),
            pingButton.topAnchor.constraint(equalTo: row.topAnchor), pingButton.bottomAnchor.constraint(equalTo: row.bottomAnchor),
            pingButton.trailingAnchor.constraint(equalTo: pingSpace.trailingAnchor),
        ])
    }

    /// In the middle of the place in front of the name.
    private func lead(with sign: UIView) {
        sign.translatesAutoresizingMaskIntoConstraints = false
        leading.addSubview(sign)
        NSLayoutConstraint.activate([sign.centerXAnchor.constraint(equalTo: leading.centerXAnchor), sign.centerYAnchor.constraint(equalTo: leading.centerYAnchor)])
    }

    /// The country's flag; nil: it is not known.
    func show(flag emoji: String?) {
        if flag.text != emoji { flag.text = emoji }
        flag.isHidden = emoji == nil
        if emoji == nil, globe == nil {
            let globe = UIImageView(image: MinimalIcons.unplaced(26))
            globe.tintColor = .label
            lead(with: globe)
            self.globe = globe
        }
        globe?.isHidden = emoji != nil
    }

    /// Its ping is being tested.
    var isTesting: Bool {
        get { spinner?.isAnimating == true }
        set {
            guard newValue != isTesting else { return }
            guard newValue else { spinner?.stopAnimating(); return }
            let spinner = spinner ?? UIActivityIndicatorView(style: .medium)
            if spinner.superview == nil {
                spinner.color = Theme.accentInk
                spinner.hidesWhenStopped = true
                latency.addArrangedSubview(spinner)
                self.spinner = spinner
            }
            spinner.startAnimating()
        }
    }

    /// nil: not ordering; otherwise whether this row is pinned. The name and the ping
    /// make room on the right for the pin and the grip.
    func setOrdering(_ pinned: Bool?) {
        let change = {
            let end: CGFloat = pinned == nil ? 0 : 10 - OrderTools.width
            if let rowEnd = self.rowEnd, rowEnd.constant != end { rowEnd.constant = end }
            self.order?.show(pinned: pinned)
        }
        guard (pinned == nil) != (order?.shown == nil) else { change(); return }
        let tools = makeOrder(from: 6, level: sliding)
        guard OrderFan.plays(in: self) else { change(); return }
        OrderFan.turn(self, tools: tools, opening: pinned != nil, home: nil, aside: [pingButton, check], names: [name], chips: badges, change: change)
    }

    /// PTLab 3.32: `change` gives the chosen server's outline another colour (and its tick, 3.35);
    /// it is seen going there.
    func easeOutline(over time: CFTimeInterval, _ change: () -> Void) {
        let old = card.layer.borderWidth > 0 ? card.layer.presentation()?.borderColor ?? card.layer.borderColor : nil
        let tick = check.tintColor
        change()
        guard let old, card.layer.borderWidth > 0 else { return }
        card.layer.easeColour("borderColor", from: old, to: card.layer.borderColor, over: time)
        let next = check.tintColor
        check.tintColor = tick
        UIView.animate(withDuration: time, delay: 0, options: [.allowUserInteraction]) { self.check.tintColor = next }
    }

    func bind(_ subscription: Int64, _ node: String) { key = (subscription, node) }

    /// PTLab 3.39: it has been drawn as it is, or will be with this frame.
    var isDrawn = false

    /// PTLab 3.38: what it shows, in short. Filled anew with the same, it needs neither laying out nor drawing.
    var face: Int {
        var hasher = Hasher()
        for label in [name, flag, ping] {
            hasher.combine(label.text)
            hasher.combine(label.textColor)
        }
        hasher.combine(badges.badges)
        for view in [flag, check, mark] as [UIView] { hasher.combine(view.isHidden) }
        hasher.combine(isTesting)
        hasher.combine(order?.shown != nil)
        hasher.combine(card.layer.borderWidth > 0)
        hasher.combine(plain)
        hasher.combine(actions.count)
        return hasher.finalize()
    }

    private var pingWidth: NSLayoutConstraint?

    /// nil: not selecting; otherwise whether this row is selected. 3.5.21: while
    /// selecting the ping column gives up its extra tap room to the circle, so
    /// the name keeps its width (it shrank at the end of the way in).
    func setMark(_ selected: Bool?) {
        SelectionMark.apply(selected, to: mark)
        let width: CGFloat = selected != nil ? 60 : 96
        if let pingWidth, pingWidth.constant != width { pingWidth.constant = width }
    }

    /// PTLab 2.44 (the owner: the lifted picture lay over the row — two names, two sets of
    /// edges; and it only stretched): a card of its own, everything in full — the whole
    /// name, every badge, the ping — as tall as that takes. `HoldMenuView` lifts it.
    /// 3.10.7 (the owner: the way back was torn — the card faded over the row with its
    /// texts elsewhere, two of everything, the edges cut): `layout(false)` puts every
    /// text where the row has it, `layout(true)` where the open card has it; the card
    /// moves between the two with its frame, and ends exactly as the row is.
    func liftedCard() -> (card: UIView, height: CGFloat, layout: (Bool) -> Void) {
        let width = card.bounds.width
        // 3.10.6: the row as it shows — its card reaches further down than the row
        // lets it be seen.
        let base = min(card.bounds.height, ServerListView.rowHeight)
        let view = UIView(frame: CGRect(x: 0, y: 0, width: width, height: base))
        // The card's own surface (the held row is tinted by now).
        // PTLab 2.98 (the owner: let go, the server went white only after a while, and the
        // chosen one's outline came back late): the card is the row's own colour at rest and
        // keeps its outline — the same as the row it settles onto.
        view.backgroundColor = restColor ?? SurfaceView.card
        view.layer.borderWidth = card.layer.borderWidth
        view.layer.borderColor = card.layer.borderColor
        view.layer.cornerRadius = card.layer.cornerRadius
        view.layer.cornerCurve = .continuous
        view.clipsToBounds = true
        layoutIfNeeded()
        func inRow(_ item: UIView) -> CGRect { item.convert(item.bounds, to: card) }
        let left: CGFloat = 14 + 30 + 12
        let figure = UILabel(ping.text ?? "", font: ping.font, color: ping.textColor)
        figure.sizeToFit()
        let right: CGFloat = 16 + (figure.text?.isEmpty == false ? figure.bounds.width + 10 : 0)
        let textWidth = max(60, width - left - right)
        let title = UILabel(name.text ?? "", font: name.font, color: name.textColor, lines: 0)
        title.lineBreakMode = .byTruncatingTail
        // 3.11.3 (the owner: in a name of two lines the checkmark sat on its last letters —
        // the label breaks its lines its own way): the open card's checkmark is part of the
        // name's text, so it always follows its last word.
        if !check.isHidden, let image = check.image?.withTintColor(check.tintColor, renderingMode: .alwaysOriginal), let font = name.font {
            let text = NSMutableAttributedString(string: (name.text ?? "") + "\u{00A0}", attributes: [.font: font, .foregroundColor: name.textColor as Any])
            let attachment = NSTextAttachment()
            attachment.image = image
            attachment.bounds = CGRect(x: 0, y: (font.capHeight - image.size.height) / 2, width: image.size.width, height: image.size.height)
            text.append(NSAttributedString(attachment: attachment))
            title.attributedText = text
            title.lineBreakMode = .byTruncatingTail
        }
        let titleHeight = ceil(title.sizeThatFits(CGSize(width: textWidth, height: .greatestFiniteMagnitude)).height)
        // 3.10.8 (the owner: the name slid on letting go): a label squeezed to one line's
        // height redraws at once. The row's one line and the card's whole name are two
        // labels, each its own size, crossfading as they move.
        let line = UILabel(name.text ?? "", font: name.font, color: name.textColor)
        line.lineBreakMode = .byTruncatingTail
        line.numberOfLines = name.numberOfLines
        let wrapped = BadgeRow()
        wrapped.wraps = true
        wrapped.set(badges.badges)
        let badgeHeight = wrapped.wrappedHeight(for: textWidth)
        let content = titleHeight + (badgeHeight > 0 ? 5 + badgeHeight : 0)
        let height = max(base, ceil(content + 24))
        let top = (height - content) / 2
        let mark = UILabel(flag.isHidden ? "" : (flag.text ?? ""), font: flag.font)
        mark.textAlignment = .center
        var pin: UIImageView?
        if flag.isHidden, let globe, let image = globe.image {
            let view = UIImageView(image: image)
            view.tintColor = globe.tintColor
            pin = view
        }
        // 3.11.1 (the owner: the checkmark was gone from a held server): it goes along.
        var tick: UIImageView?
        if !check.isHidden {
            let copy = UIImageView(image: check.image)
            copy.tintColor = check.tintColor
            copy.contentMode = .center
            tick = copy
        }
        for item in [title, line, wrapped, mark, figure] + [pin, tick].compactMap({ $0 }) as [UIView] { view.addSubview(item) }

        // Where each text is, in the row and in the open card.
        let rowName = inRow(name), rowBadges = inRow(badges), rowPing = inRow(ping), rowFlag = inRow(flag.isHidden ? globe ?? flag : flag)
        let openTitle = CGRect(x: left, y: top, width: textWidth, height: titleHeight)
        let openBadges = CGRect(x: left, y: top + titleHeight + 5, width: textWidth, height: badgeHeight)
        let openFigure = CGRect(x: width - 16 - figure.bounds.width, y: (height - figure.bounds.height) / 2, width: figure.bounds.width, height: figure.bounds.height)
        let rowTick = tick == nil ? CGRect.zero : inRow(check)
        // 3.10.8 (the owner: on closing, the protocols of the second line just vanished):
        // the badges the row does not show fade out on the way back.
        var beyond: [UIView] = []
        let layout: (Bool) -> Void = { open in
            if !open { for part in beyond { part.alpha = 0 } }
            // The title keeps its width (no new line breaks mid-way); it shows one line in the row.
            title.frame = open ? openTitle : CGRect(x: rowName.minX, y: rowName.minY, width: textWidth, height: titleHeight)
            line.frame = open ? CGRect(x: left, y: top, width: rowName.width, height: rowName.height) : rowName
            title.alpha = open ? 1 : 0
            line.alpha = open ? 0 : 1
            // The row's checkmark stays in the row's place and gives way to the name's.
            tick?.frame = rowTick
            tick?.alpha = open ? 0 : 1
            // The badges keep their width too: those past the row's line lie below it, cut by the edge.
            wrapped.frame = open ? openBadges : CGRect(x: rowBadges.minX, y: rowBadges.minY, width: textWidth, height: badgeHeight)
            figure.frame = open ? openFigure : CGRect(x: rowPing.maxX - figure.bounds.width, y: rowPing.midY - figure.bounds.height / 2, width: figure.bounds.width, height: figure.bounds.height)
            let flagCenter = open ? CGPoint(x: 29, y: height / 2) : CGPoint(x: rowFlag.midX, y: rowFlag.midY)
            mark.bounds = CGRect(x: 0, y: 0, width: 30, height: 30)
            mark.center = flagCenter
            pin?.center = flagCenter
        }
        layout(false)
        // PTLab 2.46 (the owner: «the protocols jump out — keep it, left to right, a
        // little slower»): each badge springs in after the one before it.
        wrapped.frame = openBadges
        wrapped.layoutIfNeeded()
        let parts = wrapped.subviews.filter { !$0.isHidden }.sorted { ($0.frame.minY, $0.frame.minX) < ($1.frame.minY, $1.frame.minX) }
        beyond = badges.isHidden ? parts : parts.filter { $0.frame.minY > 0.5 || $0.frame.maxX > rowBadges.width + 0.5 }
        layout(false)
        var order: [CGFloat] = []
        for part in parts where !order.contains(part.frame.minX + part.frame.minY * 1000) { order.append(part.frame.minX + part.frame.minY * 1000) }
        for part in parts {
            let index = order.firstIndex(of: part.frame.minX + part.frame.minY * 1000) ?? 0
            part.alpha = 0
            part.transform = CGAffineTransform(translationX: -10, y: 0).scaledBy(x: 0.6, y: 0.6)
            UIView.animate(withDuration: 0.5, delay: 0.1 + Double(index) * 0.07, usingSpringWithDamping: 0.68, initialSpringVelocity: 0.4, options: [.allowUserInteraction, .beginFromCurrentState]) {
                part.alpha = 1
                part.transform = .identity
            }
        }
        return (view, height, layout)
    }

    /// PTLab 2.40: a name cut short takes two lines while the server is held (its
    /// badges step aside for it); back to one line after.
    func showWholeName(_ whole: Bool) {
        if whole {
            name.layoutIfNeeded()
            let needed = name.sizeThatFits(CGSize(width: CGFloat.greatestFiniteMagnitude, height: name.bounds.height)).width
            guard needed > name.bounds.width + 0.5 else { return }
            name.numberOfLines = 2
            badges.isHidden = true
        } else {
            guard name.numberOfLines != 1 else { return }
            name.numberOfLines = 1
            badges.isHidden = false
        }
        layoutIfNeeded()
    }

    /// PTLab 2.79: the card's colour at rest when it is not the default (the chosen
    /// server on the accent).
    var restColor: UIColor? {
        didSet { if restColor != oldValue { applyTint() } }
    }
    /// The share of the swiped colour the card has now (the plate's own).
    private var tint: CGFloat = 0

    /// PTLab 2.82 (the owner): the chosen server on the accent, and the deeper accent it
    /// and its plate take together as it is swiped (not a sudden grey).
    /// PTLab 2.92: a server's card in the mock-ups' looks — white in the subscription's grey card.
    static let white = UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 0.17, alpha: 1) : .white }
    static let accentRest = UIColor { SurfaceView.blend(SurfaceView.card, Theme.accent, 0.16, traits: $0) }
    static let accentDeep = UIColor { SurfaceView.blend(SurfaceView.card, Theme.accent, 0.34, traits: $0) }

    private func showTint(_ share: CGFloat) {
        guard share != tint, !plain else { return }
        if abs(share - tint) < 0.004, share > 0, share < 1 { return }
        tint = share
        applyTint()
    }

    private func applyTint() {
        guard !plain else { return }
        let rest = restColor ?? SurfaceView.card
        let swiped = tileColor
        card.backgroundColor = tint <= 0 ? rest : tint >= 1 ? swiped : SurfaceView.blend(rest, swiped, tint, traits: traitCollection)
    }

    func setHeld(_ held: Bool) {
        UIView.animate(withDuration: 0.18) {
            self.card.backgroundColor = held ? UIColor.label.withAlphaComponent(0.09) : (self.restColor ?? (self.plain ? .clear : SurfaceView.card))
        }
    }

    private var carried: CGFloat = 0

    /// PTLab 3.30: how far the row has risen into the finger's hand while it is moved
    /// (0…1): a touch larger, with a soft shadow. Set on every frame, never animated.
    func setCarried(_ rise: CGFloat) {
        guard rise != carried else { return }
        carried = rise
        CarryLook.withoutActions {
            front.transform = rise <= 0 ? .identity : CGAffineTransform(scaleX: CarryLook.scale(rise), y: CarryLook.scale(rise))
            CarryLook.shade(card.layer, rise: rise, shape: card.bounds, radius: card.layer.cornerRadius)
        }
    }
}

/// What the finger carries in «Порядок серверов» (PTLab 3.30): 3 % larger, a soft shadow under it.
enum CarryLook {
    static func scale(_ rise: CGFloat) -> CGFloat { 1 + 0.03 * rise }

    /// The shadow of a card of `shape`, given its outline: drawn from the shape alone, it costs
    /// a moving card nothing. nil: none.
    static func shade(_ layer: CALayer, rise: CGFloat, shape: CGRect?, radius: CGFloat = 0) {
        guard let shape, rise > 0 else {
            layer.shadowOpacity = 0
            layer.shadowPath = nil
            return
        }
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowRadius = 14
        layer.shadowOffset = CGSize(width: 0, height: 6)
        layer.shadowOpacity = Float(0.16 * min(1, rise))
        let corner = max(0, min(radius, shape.width / 2, shape.height / 2))
        layer.shadowPath = UIBezierPath(roundedRect: shape, cornerRadius: corner).cgPath
    }

    static func withoutActions(_ change: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        change()
        CATransaction.commit()
    }
}

/// PTLab 2.79–2.81: a small ring of a subscription's traffic used, in the open
/// subscription's info line (2.81, the owner) — only with a limit and figures reported.
final class TrafficRing: UIView {
    private let track = CAShapeLayer()
    private let fill = CAShapeLayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        for layer in [track, fill] {
            layer.fillColor = UIColor.clear.cgColor
            layer.lineWidth = 2.5
            layer.lineCap = .round
            self.layer.addSublayer(layer)
        }
        isUserInteractionEnabled = false
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    /// `share` 0…1 of the limit used; nil hides the ring.
    func show(_ share: CGFloat?) {
        isHidden = share == nil
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        fill.strokeEnd = share ?? 0
        CATransaction.commit()
        recolor()
    }

    private func recolor() {
        track.strokeColor = UIColor.label.withAlphaComponent(0.12).resolvedColor(with: traitCollection).cgColor
        fill.strokeColor = Theme.accentInk.resolvedColor(with: traitCollection).cgColor
    }

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        recolor()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let path = UIBezierPath(arcCenter: CGPoint(x: bounds.midX, y: bounds.midY), radius: min(bounds.width, bounds.height) / 2 - 2,
                                startAngle: -.pi / 2, endAngle: .pi * 1.5, clockwise: true).cgPath
        track.frame = bounds
        fill.frame = bounds
        track.path = path
        fill.path = path
    }
}

/// The used part of a subscription's traffic bar.
final class TrafficFill: UIView {
    override class var layerClass: AnyClass { CAGradientLayer.self }
    private var paint: CAGradientLayer? { layer as? CAGradientLayer }
    /// How soft the new colour's front is.
    private static let soft: CGFloat = 40

    override init(frame: CGRect) {
        super.init(frame: frame)
        layer.cornerRadius = 2
        paint?.startPoint = CGPoint(x: 0, y: 0.5)
        paint?.endPoint = CGPoint(x: 1, y: 0.5)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    /// Another colour, at once. (The same one again leaves the way to it alone.)
    func show(_ colour: UIColor) {
        let old = layer.backgroundColor
        backgroundColor = colour
        if layer.backgroundColor != old { finish() }
    }

    /// `change` gives it another colour. PTLab 3.38 (the owner: as the VPN connects it only changed its colour, and it is to
    /// be painted smoothly from left to right): `wipes` — the accent, down the marker to the bar's height by then,
    /// goes on along it; otherwise all of it changes where it is.
    func turn(wipes: Bool, over time: CFTimeInterval, _ change: () -> Void) {
        let old = layer.presentation()?.backgroundColor ?? layer.backgroundColor
        // Turned back on its way: what is painted already is.
        let half = paint?.colors as? [CGColor], painted = half == nil ? nil : (layer.presentation() as? CAGradientLayer)?.locations
        change()
        guard let new = layer.backgroundColor, window != nil, bounds.width > 1 else { return }
        if let half, let painted {
            guard new != half[0] else { return }
            paint?.locations = painted
            run("colors", from: half, to: [new, new], over: time)
        } else if wipes, let old, old != new {
            let soft = Double(Self.soft / bounds.width)
            paint?.colors = [new, old]
            run("locations", from: [-soft, 0.0], to: [1.0, 1 + soft], over: 0.32 + 0.26 * Double(min(1, bounds.width / 320)))
        } else {
            layer.easeColour("backgroundColor", from: old, to: new, over: time)
        }
    }

    private func run(_ path: String, from: [Any], to: [Any], over time: CFTimeInterval) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        turns += 1
        let turn = turns
        // Plain again once it is there: its colour follows the theme by itself.
        CATransaction.setCompletionBlock { [weak self] in
            if let self, self.turns == turn { self.finish() }
        }
        let run = CABasicAnimation(keyPath: path)
        run.fromValue = from
        run.toValue = to
        run.duration = time
        run.timingFunction = CAMediaTimingFunction(controlPoints: 0.3, 0.1, 0.3, 1)
        run.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
        paint?.setValue(to, forKey: path)
        paint?.add(run, forKey: "turn")
        CATransaction.commit()
    }

    private var turns = 0

    private func finish() {
        guard paint?.colors != nil else { return }
        turns += 1
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        paint?.removeAnimation(forKey: "turn")
        paint?.colors = nil
        paint?.locations = nil
        CATransaction.commit()
    }
}

/// The head of a subscription: name, pin, refresh spinner, server count, chevron.
final class SubscriptionHeaderView: SwipeRow {
    let tap = TapControl()
    let title = UILabel(font: Theme.font(17, .semibold))
    let pin = UIImageView(image: UIImage(systemName: "pin.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 12, weight: .semibold)))
    let count = UILabel(font: Theme.font(13, .medium), color: .secondaryLabel)
    let chevron = UIImageView(image: UIImage(systemName: "chevron.down", withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold)))
    private var spinner: UIActivityIndicatorView?
    let mark = UIImageView()
    /// Where the row ends: at its card's side, or, while ordering, short of the pin and the grip.
    private var rowEnd: NSLayoutConstraint?
    private static let end: CGFloat = -20
    /// The pin by the name, as configured (it gives way to the order's own pin).
    var pinShown = false
    /// PTLab 3.34: the room of that pin. The pin itself stands over it: it can be seen going
    /// while the row has already given its room away (`OrderFan`).
    private let pinSpace = UIView()
    /// The count's pill, a plain layer behind it (no masking).
    private let countPill = UIView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentHeight = ServerListView.headerHeight
        tap.pressScale = 1
        front.addSubview(tap)
        host = tap
        pin.tintColor = Theme.accentInk
        pin.alpha = 0
        pinSpace.isHidden = true
        chevron.tintColor = .secondaryLabel
        chevron.setContentHuggingPriority(.required, for: .horizontal)
        count.textAlignment = .center
        countPill.layer.cornerRadius = 12
        countPill.isUserInteractionEnabled = false
        title.lineBreakMode = .byTruncatingTail
        title.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        mark.contentMode = .center
        mark.isHidden = true
        mark.setContentHuggingPriority(.required, for: .horizontal)
        var titled: UIView = title
        var lead: [UIView] = []
        var fixedTop = false
        if Trial.servers != .off {
            // PTLab 2.92 (the owner's mock-ups 1 and 4): the name over a second line.
            let names = UIStackView(.vertical, spacing: 1, alignment: .leading, [title, summary])
            names.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            titled = names
            summary.lineBreakMode = .byTruncatingTail
            countPill.isHidden = true
        }
        if Trial.servers == .strip {
            // «strip»: under the names, a thin traffic bar across and its line under it.
            count.isHidden = true
            fixedTop = true
            track.layer.cornerRadius = 2
            track.backgroundColor = UIColor.label.withAlphaComponent(0.08)
            track.isUserInteractionEnabled = false
            track.addSubview(fill)
            meterLine.isUserInteractionEnabled = false
            meterLine.lineBreakMode = .byTruncatingTail
            for part in [track, meterLine] as [UIView] { sliding.addSubview(part) }
        }
        if Trial.servers == .tinted {
            // «tinted»: a dot of the subscription's colour, its server count as a big figure.
            dot.layer.cornerRadius = 5
            dot.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([dot.widthAnchor.constraint(equalToConstant: 10), dot.heightAnchor.constraint(equalToConstant: 10)])
            lead = [dot]
            count.font = Theme.font(22, .bold)
            chevron.isHidden = true
        }
        // «strip» shows no count: it does without the label and its pill.
        let counted = Trial.servers != .strip
        let row = UIStackView(.horizontal, spacing: 8, alignment: .center, [mark] + lead + [titled, pinSpace, UIView()] + (counted ? [count] : []) + [chevron])
        if let first = lead.first { row.setCustomSpacing(12, after: first) }
        if counted { row.setCustomSpacing(12, after: count) }
        row.setCustomSpacing(6, after: mark)
        headRow = row
        row.isUserInteractionEnabled = false
        sliding.addSubview(row)
        row.translatesAutoresizingMaskIntoConstraints = false
        let end = row.trailingAnchor.constraint(equalTo: sliding.trailingAnchor, constant: Self.end)
        rowEnd = end
        // «strip»: the names keep the top 62 pt whatever the head's height; the bar goes under them.
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: sliding.leadingAnchor, constant: fixedTop ? 22 : 20), end,
            row.topAnchor.constraint(equalTo: sliding.topAnchor, constant: fixedTop ? 2 : 0),
            fixedTop ? row.heightAnchor.constraint(equalToConstant: 60) : row.bottomAnchor.constraint(equalTo: sliding.bottomAnchor),
        ])
        pin.translatesAutoresizingMaskIntoConstraints = false
        sliding.addSubview(pin)
        NSLayoutConstraint.activate([
            pin.leadingAnchor.constraint(equalTo: titled.trailingAnchor, constant: 8), pin.centerYAnchor.constraint(equalTo: row.centerYAnchor),
        ])
        Self.room(pinSpace.widthAnchor.constraint(equalToConstant: ceil(pin.intrinsicContentSize.width)))
        tileRadius = 24
        guard counted else { return }
        count.heightAnchor.constraint(equalToConstant: 24).isActive = true
        Self.room(count.widthAnchor.constraint(greaterThanOrEqualToConstant: 34))
        // With the count it belongs to: both move with the card.
        sliding.insertSubview(countPill, at: 0)
        countPill.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            countPill.leadingAnchor.constraint(equalTo: count.leadingAnchor), countPill.trailingAnchor.constraint(equalTo: count.trailingAnchor),
            countPill.topAnchor.constraint(equalTo: count.topAnchor), countPill.bottomAnchor.constraint(equalTo: count.bottomAnchor),
        ])
    }

    private weak var headRow: UIStackView?

    /// PTLab 2.90–2.92: the second line; «strip»: the traffic bar and its line; «tinted»: the dot.
    let summary = UILabel(font: Theme.font(13), color: .secondaryLabel)
    private let dot = UIView()
    private let track = UIView()
    private let fill = TrafficFill()
    private let meterLine = UILabel(font: Theme.font(12), color: .secondaryLabel)
    private var share: CGFloat?

    func showSummary(_ text: String, tint: UIColor, share: CGFloat?, line: String?) {
        if summary.text != text { summary.text = text }
        summary.hide(text.isEmpty)
        dot.backgroundColor = tint
        fill.show(tint)
        if Trial.servers == .tinted { count.textColor = tint }
        track.hide(share == nil)
        if meterLine.text != line { meterLine.text = line }
        meterLine.hide(line == nil)
        guard share != self.share else { return }
        self.share = share
        setNeedsLayout()
    }

    /// The «strip» head's height: the names, then the bar and its line when there are figures.
    static func stripHead(share: CGFloat?, line: String?) -> CGFloat {
        if share != nil { return 98 }
        return line == nil ? ServerListView.headerHeight : 84
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard Trial.servers == .strip else { return }
        let width = sliding.bounds.width
        var y: CGFloat = 62
        if share != nil {
            track.frame = CGRect(x: 22, y: y, width: max(0, width - 42), height: 4)
            fill.frame = CGRect(x: 0, y: 0, width: track.bounds.width * max(0.02, min(1, share ?? 0)), height: 4)
            y += 10
        } else {
            y -= 4
        }
        meterLine.frame = CGRect(x: 22, y: y, width: max(0, width - 42), height: 16)
    }

    /// 3.5.21 (the owner: the name shrank at the end of the way into a selection):
    /// while selecting the chevron gives its room to the circle — a tap selects
    /// there, it does not open — so the name keeps its width.
    func setMark(_ selected: Bool?) {
        SelectionMark.apply(selected, to: mark)
        chevron.hide(selected != nil || Trial.servers == .tinted)
        if count.superview != nil { headRow?.setCustomSpacing(selected != nil ? 0 : 12, after: count) }
    }

    /// The subscription is being fetched again.
    var isRefreshing: Bool {
        get { spinner?.isAnimating == true }
        set {
            guard newValue != isRefreshing else { return }
            guard newValue else { spinner?.stopAnimating(); return }
            let spinner = spinner ?? UIActivityIndicatorView(style: .medium)
            if spinner.superview == nil, let row = headRow {
                spinner.hidesWhenStopped = true
                row.insertArrangedSubview(spinner, at: row.arrangedSubviews.firstIndex(of: count) ?? row.arrangedSubviews.firstIndex(of: chevron) ?? 0)
                self.spinner = spinner
            }
            spinner.startAnimating()
        }
    }

    /// PTLab 3.27: nil — not ordering; otherwise whether the subscription is pinned.
    func setOrdering(_ pinned: Bool?) {
        let change = {
            let end = pinned == nil ? Self.end : Self.end - (Trial.servers == .tinted ? 12 : 8) - (OrderTools.width - 10)
            if let rowEnd = self.rowEnd, rowEnd.constant != end { rowEnd.constant = end }
            let inline = self.pinShown && pinned == nil
            if self.pinSpace.isHidden == inline { self.pinSpace.isHidden = !inline }
            self.pin.alpha = inline ? 1 : 0
            self.order?.show(pinned: pinned)
        }
        guard (pinned == nil) != (order?.shown == nil), let headRow else { change(); return }
        let tools = makeOrder(from: 10, level: headRow)
        guard OrderFan.plays(in: self) else { change(); return }
        OrderFan.turn(self, tools: tools, opening: pinned != nil, home: chevron.isHidden ? nil : chevron, aside: [chevron, spinner].compactMap { $0 },
                      names: [title, summary], inline: pin, change: change)
    }

    /// The traffic bar's place in the subscription.
    var barFrame: CGRect { convert(track.bounds, from: track) }

    /// PTLab 3.32: `change` gives the traffic bar another colour (`showSummary`); it is seen going there, or coming in
    /// from the left.
    func turnBar(wipes: Bool, over time: CFTimeInterval, _ change: () -> Void) {
        fill.turn(wipes: wipes, over: time, change)
    }

    /// `progress`: how open the subscription is, 0…1, straight from the spring.
    func show(progress: CGFloat) {
        chevron.transform = CGAffineTransform(rotationAngle: .pi * progress)
        // The count in its pill is the release's old head's; the others do not show it.
        if Trial.servers == .tinted || count.isHidden { return }
        countPill.backgroundColor = SurfaceView.blend(UIColor.label.withAlphaComponent(0.06), Theme.accent.withAlphaComponent(0.14), progress, traits: traitCollection)
        count.textColor = SurfaceView.blend(.secondaryLabel, Theme.accentInk, progress, traits: traitCollection)
    }
}

/// The tags an open subscription can be narrowed by (protocol, security,
/// transport, Vision, Xray): «Все» and the subscription's own, several at once.
///
/// PTLab 3.34 (the owner's video): the bar is the window the tags are seen through. It is
/// uncovered and covered again by a subscription's moving edge; the tags keep their full height
/// (`room`) and their place meanwhile, as the servers do. The bar itself was the scroll view: each
/// frame of an opening and a closing gave it another height, and Auto Layout squeezed every tag anew.
///
/// PTLab 3.39 (the owner's screenshot: a subscription opened for the first time right after the accent had run
/// round it had its tags in one heap, without their plates): 3.38 added the buttons one at a time, and Auto Layout
/// had seen the first of them before the rest were there. What a tag's place is now follows from the tags alone:
/// they are measured and placed at once, whoever asks and whenever. As wide as the widest of them, as before.
final class FilterBar: UIView {
    var onPick: ((String?) -> Void)?
    private let strip = UIScrollView()
    /// The tags stand in the bar (`SurfaceView.furnish`).
    var holds = false {
        didSet {
            guard holds != oldValue else { return }
            if holds { addSubview(strip) } else { strip.removeFromSuperview() }
        }
    }
    /// They have been drawn, as they are, for the time they are needed.
    var isDrawn = false
    private var tags: [FilterTag] = []
    private var shown: (tags: [String], selected: Set<String>) = ([], [])
    /// One tag's size: the widest one's.
    private var size: CGSize = .zero
    private static let gap: CGFloat = 6
    /// The height the tags are laid out for, however little of the bar there is to see.
    var room: CGFloat = 40 {
        didSet { if room != oldValue { place() } }
    }
    var contentInset: UIEdgeInsets {
        get { strip.contentInset }
        set {
            strip.contentInset = newValue
            strip.contentOffset.x = -newValue.left
        }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = true
        strip.showsHorizontalScrollIndicator = false
        strip.alwaysBounceHorizontal = true
        strip.contentInsetAdjustmentBehavior = .never
        contentInset = UIEdgeInsets(top: 0, left: 14, bottom: 0, right: 14)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        place()
    }

    func shows(tags: [String], selected: Set<String>) -> Bool { tags == shown.tags && selected == shown.selected }

    /// Those that stand nowhere are to be drawn anew. `gone`: they give up what was drawn of them.
    func drawAnew(gone: Bool) {
        guard !holds else { return }
        isDrawn = false
        if gone { DrawnAhead.undo(strip) }
    }

    func show(tags names: [String], selected: Set<String>) {
        guard !shows(tags: names, selected: selected) else { return }
        let new = names != shown.tags || tags.isEmpty
        shown = (names, selected)
        if new {
            let titles = [L("Все")] + names
            while tags.count > titles.count { tags.removeLast().removeFromSuperview() }
            while tags.count < titles.count {
                let tag = FilterTag()
                tag.addTarget(self, action: #selector(picked(_:)), for: .touchUpInside)
                strip.addSubview(tag)
                tags.append(tag)
            }
            let font = Theme.font(14, .semibold)
            for (tag, title) in zip(tags, titles) { tag.show(title, font) }
            size = CGSize(width: (tags.map(\.width).max() ?? 0) + 24, height: FilterTag.pixel(font.lineHeight) + 12)
            place()
            strip.contentOffset.x = -strip.contentInset.left
        }
        for (index, tag) in tags.enumerated() { tag.isOn = index == 0 ? selected.isEmpty : selected.contains(names[index - 1]) }
    }

    /// Everything of it is where it belongs, however much of the bar there is.
    private func place() {
        let whole = CGRect(x: 0, y: 0, width: bounds.width, height: max(room, bounds.height))
        if strip.frame != whole { strip.frame = whole }
        let y = FilterTag.pixel((whole.height - size.height) / 2)
        for (index, tag) in tags.enumerated() {
            let frame = CGRect(origin: CGPoint(x: CGFloat(index) * (size.width + Self.gap), y: y), size: size)
            if tag.frame != frame { tag.frame = frame }
        }
        let content = CGSize(width: max(0, CGFloat(tags.count) * (size.width + Self.gap) - Self.gap), height: whole.height)
        if strip.contentSize != content { strip.contentSize = content }
    }

    @objc private func picked(_ tag: FilterTag) {
        guard let index = tags.firstIndex(where: { $0 === tag }) else { return }
        onPick?(index == 0 ? nil : shown.tags[index - 1])
    }
}

/// One tag of the filters: its name on a capsule, in the accent when it is chosen.
private final class FilterTag: UIControl {
    private let name = UILabel()
    /// The name's own width.
    private(set) var width: CGFloat = 0

    var isOn = false {
        didSet { if isOn != oldValue { colour() } }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        name.textAlignment = .center
        addSubview(name)
        isAccessibilityElement = true
        colour()
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    static func pixel(_ value: CGFloat) -> CGFloat { (value * UIScreen.main.scale).rounded() / UIScreen.main.scale }

    func show(_ title: String, _ font: UIFont) {
        name.font = font
        name.text = title
        accessibilityLabel = title
        width = ceil((title as NSString).size(withAttributes: [.font: font]).width * UIScreen.main.scale) / UIScreen.main.scale
    }

    private func colour() {
        backgroundColor = isOn ? Theme.accent : UIColor.label.withAlphaComponent(0.06)
        name.textColor = isOn ? Theme.onAccent : .label
        accessibilityTraits = isOn ? [.button, .selected] : .button
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        name.frame = bounds
        layer.cornerRadius = bounds.height / 2
    }

    override var isHighlighted: Bool {
        didSet {
            guard isHighlighted != oldValue else { return }
            UIView.animate(withDuration: isHighlighted ? 0.08 : 0.25, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
                self.alpha = self.isHighlighted ? 0.6 : 1
            }
        }
    }
}

/// The circle «Выбрать несколько» puts in front of rows and subscriptions.
enum SelectionMark {
    /// 3.6.11 (the owner: leaving the selection, names ran over the circles): the
    /// circle collapses with its row, but stayed fully drawn while the name slid
    /// over it. Now it fades and shrinks in 0.12 s — gone before the name arrives —
    /// and comes in faded and small, growing with the row's way in.
    static func apply(_ selected: Bool?, to view: UIImageView) {
        let small = CGAffineTransform(scaleX: 0.5, y: 0.5)
        guard let selected else {
            // 5.0: hidden once more on the way into «Порядок серверов» and out of it, the circles of the next
            // selection lay over the flags (`hide`).
            guard !view.isHidden else { return }
            UIView.animate(withDuration: 0.12, delay: 0, options: [.beginFromCurrentState, .curveEaseOut, .overrideInheritedDuration, .overrideInheritedCurve]) {
                view.alpha = 0
                view.transform = small
            }
            view.isHidden = true
            return
        }
        if view.isHidden {
            UIView.performWithoutAnimation {
                view.alpha = 0
                view.transform = small
            }
        }
        view.hide(false)
        view.alpha = 1
        view.transform = .identity
        view.image = UIImage(systemName: selected ? "checkmark.circle.fill" : "circle", withConfiguration: UIImage.SymbolConfiguration(textStyle: .title3))
        view.tintColor = selected ? Theme.accentInk : .secondaryLabel
    }
}

/// The provider's line under an open subscription's head, one line from the
/// left: «⇅ 84.1 GB из ∞ | 📅 Активна до 28.11.2026 (16 дней)». It slides with
/// the head when the head is swiped (`slide`), clipped at the card's edge.
final class SubscriptionInfoStrip: UIView {
    private let label = UILabel()
    private var shown: (String?, String?) = (nil, nil)
    /// PTLab 2.81: the traffic ring before the line; it moves with it.
    private let ring = TrafficRing()
    private var ringShare: CGFloat?

    /// The open head's swipe offset (≤ 0): the line moves with the head's card
    /// (3.1.2), so the plate beside the head never stands over it.
    var slide: CGFloat = 0 {
        didSet { if slide != oldValue { placeLabel() } }
    }

    /// Vertical offset while the subscription opens or closes (≤ 0: tucked under the title).
    var lift: CGFloat = 0 {
        didSet { if lift != oldValue { placeLabel() } }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = true
        isUserInteractionEnabled = false
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.75
        label.lineBreakMode = .byTruncatingTail
        addSubview(label)
        ring.isHidden = true
        addSubview(ring)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    /// The share of the limit used (0…1) for the ring; nil: no ring.
    func show(ring share: CGFloat?) {
        guard share != ringShare else { return }
        ringShare = share
        ring.show(share)
        setNeedsLayout()
    }

    func show(traffic text: String?, expiry date: String?) {
        guard shown.0 != text || shown.1 != date else { return }
        shown = (text, date)
        let font = Theme.font(.footnote)
        let color = UIColor.secondaryLabel
        let line = NSMutableAttributedString()
        func part(_ symbol: String, _ value: String) {
            let configuration = UIImage.SymbolConfiguration(font: Theme.font(.caption1, .medium))
            if let image = UIImage(systemName: symbol, withConfiguration: configuration)?.withTintColor(color, renderingMode: .alwaysOriginal) {
                let attachment = NSTextAttachment(image: image)
                line.append(NSAttributedString(attachment: attachment))
                line.append(NSAttributedString(string: " "))
            }
            line.append(NSAttributedString(string: value, attributes: [.font: font, .foregroundColor: color]))
        }
        if let text { part("arrow.up.arrow.down", text) }
        if text != nil, date != nil {
            line.append(NSAttributedString(string: "  |  ", attributes: [.font: font, .foregroundColor: UIColor.tertiaryLabel]))
        }
        if let date { part("calendar", date) }
        label.attributedText = line
        accessibilityLabel = [text, date].compactMap { $0 }.joined(separator: ", ")
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        placeLabel()
    }

    /// Only the label moves (a transform), so following the spring and the swipe
    /// costs no text layout per frame.
    private func placeLabel() {
        let inset: CGFloat = 20
        let side: CGFloat = 16
        let lead: CGFloat = ringShare == nil ? 0 : side + 7
        let frame = CGRect(x: inset + lead, y: 0, width: max(0, bounds.width - 2 * inset - lead), height: ServerListView.infoHeight)
        if label.bounds.size != frame.size || label.center != CGPoint(x: frame.midX, y: frame.midY) {
            label.bounds = CGRect(origin: .zero, size: frame.size)
            label.center = CGPoint(x: frame.midX, y: frame.midY)
        }
        let ringCenter = CGPoint(x: inset + side / 2, y: ServerListView.infoHeight / 2)
        if ring.bounds.size.width != side || ring.center != ringCenter {
            ring.bounds = CGRect(x: 0, y: 0, width: side, height: side)
            ring.center = ringCenter
        }
        let transform = CGAffineTransform(translationX: slide, y: lift)
        if label.transform != transform { label.transform = transform }
        if ring.transform != transform { ring.transform = transform }
    }
}

/// The surface of one subscription: the card when closed, the container when open.
/// It clips what it holds, so its moving bottom edge uncovers the server cards.
final class SurfaceView: UIView {
    let header = SubscriptionHeaderView()
    let info = SubscriptionInfoStrip()
    /// 3.10.3: the provider's description (`ServerListView.Section.note`).
    let note = UILabel("", font: ServerListView.noteFont, color: .secondaryLabel, lines: ServerListView.noteLines)
    /// 3.10.4 (the owner's video: closing, the description spilled over the next
    /// subscription): it shows through a frame that ends at the moving edge.
    let noteClip = UIView()
    let filters = FilterBar()
    /// PTLab 3.32 (the owner's video: several subscriptions closed one after another jerked):
    /// the server rows, in the surface's own coordinates, seen through one plain rectangle
    /// that ends at the moving edge. The rows used to be cut one by one (a new height, a new
    /// layout, on every frame), and a closing drew a picture of them all first — 25–35 ms on
    /// the main thread, in which everything on the screen stood still, the subscription still
    /// closing from the tap before included.
    let body = PassThroughView()
    private let swipeClip = UIView()
    private let swipeCard = UIView()
    /// PTLab 3.7 (the owner: swiped, an open subscription's head should part from its
    /// body as a closed card parts from its actions): the page's colour comes in under the
    /// head and a gap below it, its lower corners hollowed as the body's top corners — the
    /// head and the actions stand as cards of their own over the body.
    private let band = CAShapeLayer()
    private var bandKey: CGRect = .zero
    /// PTLab 3.10: the swiped head's outline while it parts (its lower corners round as the gap opens).
    private let swipeMask = CAShapeLayer()
    private let partMask = CAShapeLayer()
    /// The head stands apart (PTLab 3.14): the list leaves the filters' mask to the surface.
    var isParting: Bool { filters.layer.mask === partMask }
    private var swipeKey: CGRect = .zero
    private static let bandGap: CGFloat = 8
    /// The head card's own coloured edge («strip»), so the head keeps it as it parts.
    private let swipeEdge = CAShapeLayer()
    private var swipeEdgeSize: CGSize = .zero
    /// PTLab 3.8 (the owner: the body below a swiped head is a card with the same round
    /// corners and all): its edge starts again at its own top corner, over the band.
    private let bodyEdge = CAShapeLayer()
    private var bodyEdgeKey: CGRect = .zero

    /// 3.5.3 (the owner): what lights when an open subscription is held or
    /// swiped — the title and the provider's line, down to the filters.
    var headLightHeight: CGFloat {
        let head = header.frame.height > 1 ? header.frame.height : ServerListView.headerHeight
        if !filters.isHidden, filters.frame.height > 1 { return max(head, filters.frame.minY) }
        if !info.isHidden { return max(head, info.frame.maxY) }
        return head
    }
    static var card: UIColor {
        // PTLab 2.81 (the owner: the sheet grey while Home is white): the cards take the
        // settings rows' colour on the page's own background.
        FormViewController.cellColor
    }
    static let container = UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(red: 0.067, green: 0.067, blue: 0.075, alpha: 1) : UIColor(red: 0.914, green: 0.914, blue: 0.933, alpha: 1)
    }

    private var shownProgress: CGFloat = -1
    /// PTLab 3.12 (the owner's video: swiped, an open subscription moved aside whole, as a
    /// closed card): a new colour or a change of traits used to forget the progress
    /// (`shownProgress = -1`) until the list showed it again, and a swipe in between found the
    /// surface «closed». Now they only ask for the next `show` to be done in full.
    private var shownStale = false
    private var shownStandalone: Bool?
    /// 3.5.11 (the owner's video): the subscription is folding shut. The fold's
    /// spring runs on for about a second with the body all but gone, and a swipe
    /// then took the open head's way: the surface stood whole behind the actions,
    /// with no gap between them and the card. Folding, it gives way as a closed card.
    private var shownClosing = false
    /// The surface's colour and shape, apart from the view: a closed subscription
    /// or a lone server is a card that moves aside for its actions (3.1.2) while
    /// what it holds stays where the list put it.
    private let plate = UIView()
    private var plateColor = SurfaceView.card
    /// PTLab 2.92: the subscription's own colour — «strip»: an edge along the card's left
    /// side, as a CSS border-left on a rounded card (a shape, no clipping); «tinted»: the card's tint.
    var accent: UIColor? {
        didSet { shownStale = true; paintEdge(); setNeedsLayout() }
    }
    private let edge = CAShapeLayer()
    /// PTLab 3.32 (the owner): the VPN goes through this subscription — its edge is in the
    /// accent colour, not its own.
    private(set) var isLive = false
    /// PTLab 3.35: what the VPN goes through is marked in it — the accent, told from the page, a
    /// subscription's card and a server's.
    static var liveColour: UIColor { Theme.accentMark(on: [MinimalServersViewController.page, card, ServerRowView.white]) }
    /// The colour of its edge now. PTLab 3.41 (the owner, 27.12): the edge is in the accent as it is chosen, even
    /// where that all but matches the background; the rest keeps to `liveColour`.
    var edgeColour: UIColor? { isLive ? Theme.accent : accent }
    private var edgeInk: CGColor? { edgeColour?.resolvedColor(with: traitCollection).cgColor }
    /// The accent on its way round the card (`AccentFlow`), and whom to tell of its end.
    private var flow: (run: AccentFlow, done: () -> Void)?
    var isFlowing: Bool { flow != nil }
    /// Something beside the edge: where it is now, heights of the card; and whom to tell as the accent comes
    /// past it, in so long a time.
    typealias Pass = (place: () -> ClosedRange<CGFloat>?, told: (CFTimeInterval) -> Void)

    /// How the edge takes its new colour.
    enum Turn {
        case atOnce
        /// From one colour to the other where it is.
        case fade
        /// The accent runs once round the card and into the edge; `seen`: the part of the card's
        /// height in sight, whenever it is asked for; `done`: it is in, or was cut short.
        case flow(after: CFTimeInterval, seen: () -> ClosedRange<CGFloat>, passes: [Pass], done: () -> Void)
    }

    func setLive(_ live: Bool, _ turn: Turn) {
        guard live != isLive else { return }
        endFlow(cut: true)
        isLive = live
        let old = edge.presentation()?.fillColor ?? edge.fillColor
        guard showsEdge, window != nil else { paintEdge(); return }
        switch turn {
        case .atOnce:
            paintEdge()
        case .fade:
            paintEdge()
            edge.easeColour("fillColor", from: old, to: edge.fillColor, over: 0.45)
        case let .flow(delay, seen, passes, done):
            guard let own = accent?.resolvedColor(with: traitCollection).cgColor, let ink = edgeInk else { return }
            let run = AccentFlow(size: plate.bounds.size, radius: edgeRadius, from: own, to: ink, seen: seen)
            for pass in passes { run.tell(at: pass.place, pass.told) }
            flow = (run, done)
            CarryLook.withoutActions {
                // Over the filters, whose last one lay on it at the card's right side, under the servers.
                layer.insertSublayer(run.layer, above: filters.layer)
                edge.isHidden = true
            }
            if plate.frame.minX != 0 { run.move(aside: plate.frame.minX) }
            run.run(after: delay) { [weak self, weak run] in
                guard let self, let run, self.flow?.run === run else { return }
                self.endFlow(cut: false)
            }
        }
    }

    /// The accent is in, or the card is swiped open meanwhile, or the VPN gone: the edge itself is in
    /// the accent colour from here on.
    private func endFlow(cut: Bool) {
        guard let flow else { return }
        self.flow = nil
        let old = edge.fillColor
        CarryLook.withoutActions { edge.isHidden = !showsEdge }
        paintEdge()
        if cut {
            edge.easeColour("fillColor", from: old, to: edge.fillColor, over: 0.2)
            flow.run.fade()
        } else {
            flow.run.layer.removeFromSuperlayer()
        }
        flow.done()
    }

    /// PTLab 3.39: nobody sees it run any more: it is in.
    func endFlowUnseen() {
        guard let flow else { return }
        self.flow = nil
        flow.run.stop()
        CarryLook.withoutActions {
            flow.run.layer.removeFromSuperlayer()
            edge.isHidden = !showsEdge
        }
        paintEdge()
        flow.done()
    }

    private func paintEdge() {
        // While the accent runs round, the edge — hidden, `AccentFlow` draws it — keeps its own colour.
        guard flow == nil else { return }
        CarryLook.withoutActions { edge.fillColor = edgeInk }
    }
    /// The coloured edge shows: the «strip» look, not a lone server.
    var showsEdge: Bool { Trial.servers == .strip && accent != nil && shownStandalone == false }
    /// PTLab 3.0 (the owner: a held subscription's corners were cut and came back on letting
    /// go): the corner its card has now — the lifted card takes the same.
    var shownCornerRadius: CGFloat { min(plate.layer.cornerRadius, plate.bounds.height / 2, plate.bounds.width / 2) }
    /// The card's colour now.
    var shownColor: UIColor { plateColor }
    /// PTLab 3.30: what the closed surface holds — a subscription's head, a lone server's
    /// row — built and filled again by the list in the view given, for the hold menu's card.
    var restingCopy: ((UIView) -> UIView?)?
    private var edgeSize: CGSize = .zero
    private var edgeRadius: CGFloat = 0
    /// How far the card has moved aside (≥ 0).
    private(set) var pull: CGFloat = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        // No clipping: a rounded mask over moving content renders offscreen every
        // frame. The server rows are cut by a plain rectangle of their own (`body`).
        layer.cornerCurve = .continuous
        plate.isUserInteractionEnabled = false
        plate.layer.cornerCurve = .continuous
        addSubview(plate)
        plate.layer.addSublayer(edge)
        // 3.5.3: an open head swiped lights as a card from its title to the
        // provider's line (not the filters), clipped at the surface's edge.
        swipeClip.isUserInteractionEnabled = false
        swipeClip.clipsToBounds = true
        swipeClip.isHidden = true
        swipeCard.backgroundColor = Self.card
        swipeCard.layer.cornerRadius = 22
        swipeCard.layer.cornerCurve = .continuous
        swipeClip.addSubview(swipeCard)
        swipeEdge.isHidden = true
        swipeCard.layer.addSublayer(swipeEdge)
        band.opacity = 0
        band.isHidden = true
        band.actions = ["opacity": NSNull(), "path": NSNull(), "frame": NSNull(), "bounds": NSNull(), "position": NSNull(), "fillColor": NSNull(), "hidden": NSNull()]
        swipeEdge.actions = band.actions
        layer.insertSublayer(band, above: plate.layer)
        bodyEdge.actions = band.actions
        swipeMask.actions = band.actions
        partMask.actions = band.actions
        bodyEdge.isHidden = true
        layer.insertSublayer(bodyEdge, above: band)
        addSubview(filters)
        addSubview(header)
        note.isUserInteractionEnabled = false
        note.lineBreakMode = .byTruncatingTail
        noteClip.isUserInteractionEnabled = false
        noteClip.clipsToBounds = true
        noteClip.isHidden = true
        noteClip.addSubview(note)
        filters.room = ServerListView.filterHeight
        // Over everything: a server's card carried or swiped is never under the head.
        addSubview(body)
        filters.isHidden = true
        info.isHidden = true
    }

    /// PTLab 3.40 (the owner's log: as the panel opened, the main thread was busy for 50–60 ms with it): iOS goes over every
    /// view of a panel that comes, and of the sixty a closed subscription had it showed ten. The tags and the
    /// description, which only an open one shows, stand in it from the moment it opens, or, with the panel up and
    /// nothing moving, from before that (`ServerListView.prepareNext`).
    private(set) var isFurnished = false

    func furnish(_ wanted: Bool) {
        guard wanted != isFurnished else { return }
        isFurnished = wanted
        filters.holds = wanted
        if wanted { insertSubview(noteClip, belowSubview: body) } else { noteClip.removeFromSuperview() }
    }

    /// The provider's line. Over the head (it takes no touches): the open head's own card, while it is swiped, lies
    /// under it, not over it.
    func putInfo() {
        if info.superview == nil { insertSubview(info, aboveSubview: header) }
    }

    /// The part of the surface its rows are seen through. `clipped`: false for a lone server
    /// (its content moves out past the sides with the surface) and while the finger carries a row.
    func showRows(from top: CGFloat, to bottom: CGFloat, clipped: Bool) {
        // The window's own coordinates are the surface's, so a row's frame is its place there.
        let window = CGRect(x: 0, y: top, width: bounds.width, height: max(0, bottom - top))
        if body.bounds != window { body.bounds = window }
        let center = CGPoint(x: window.midX, y: window.midY)
        if body.center != center { body.center = center }
        if body.clipsToBounds != clipped { body.clipsToBounds = clipped }
    }

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        shownStale = true
        paintEdge()
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    /// Restyles only when something changed: still subscriptions cost nothing per frame.
    func show(progress: CGFloat, standalone: Bool, closing: Bool = false) {
        guard shownStale || abs(progress - shownProgress) > 0.001 || standalone != shownStandalone || closing != shownClosing else { return }
        shownStale = false
        shownProgress = progress
        shownStandalone = standalone
        shownClosing = closing
        header.isHidden = standalone
        plateColor = standalone ? Self.card : Self.blend(Self.card, Self.container, progress, traits: traitCollection)
        // PTLab 2.79 (the owner): an open subscription keeps its card's colour; its servers share it.
        if Trial.cardRows || Trial.servers == .strip { plateColor = Self.card }
        // 2.93: circular corners in «strip», for the edge to lie exactly along them.
        let curve: CALayerCornerCurve = Trial.servers == .strip && !standalone ? .circular : .continuous
        if plate.layer.cornerCurve != curve { plate.layer.cornerCurve = curve }
        if Trial.servers == .tinted, let accent, !standalone {
            plateColor = Self.blend(MinimalServersViewController.page, accent, 0.13, traits: traitCollection)
        }
        plate.backgroundColor = plateColor
        // 3.5.3 (the owner's video): the radius follows the fold, 24 closed to 22
        // open. It used to change once, at the end of the spring: the closed card
        // seemed to shrink a little in its last frame as its corners rounded at once.
        // PTLab 3.4 (the owner: the top corners grew by a pixel or two as it opened): in «strip»
        // the card keeps its closed corners, 24, all the way open.
        let radius: CGFloat = standalone || Trial.servers == .strip ? 24 : ((24 - 2 * max(0, min(1, progress))) * 4).rounded() / 4
        if layer.cornerRadius != radius { layer.cornerRadius = radius; plate.layer.cornerRadius = radius }
        if !standalone { header.show(progress: progress) }
        placePlates()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        placePlates()
        if carried > 0 { placeCarried() }
    }

    private var carried: CGFloat = 0

    /// PTLab 3.30: how far the subscription has risen into the finger's hand while it is
    /// moved (0…1). The surface itself is carried (3.27–3.29 carried a picture of its head): its
    /// corners, its edge and its words are the list's own all the way.
    func setCarried(_ rise: CGFloat) {
        guard rise != carried else { return }
        carried = rise
        placeCarried()
    }

    /// It grows about its head, which the finger holds: an open subscription is still folding
    /// under it. The growth is the content's (`sublayerTransform`), so the list goes on
    /// reading and setting the surface's frame as ever.
    private func placeCarried() {
        CarryLook.withoutActions {
            guard carried > 0 else {
                layer.sublayerTransform = CATransform3DIdentity
                CarryLook.shade(layer, rise: 0, shape: nil)
                return
            }
            let scale = CarryLook.scale(carried)
            let head = min(bounds.height, header.frame.height > 1 ? header.frame.height : ServerListView.headerHeight)
            let shift = (scale - 1) * (bounds.height - head) / 2
            layer.sublayerTransform = CATransform3DScale(CATransform3DMakeTranslation(0, shift, 0), scale, scale, 1)
            let grown = CGRect(x: -(scale - 1) * bounds.width / 2, y: -(scale - 1) * head / 2, width: bounds.width * scale, height: bounds.height * scale)
            CarryLook.shade(layer, rise: carried, shape: grown, radius: plate.layer.cornerRadius * scale)
        }
    }

    /// Sets how far the card gives way; every frame of a swipe.
    func setPull(_ value: CGFloat) {
        let value = max(0, value)
        guard value != pull else { return }
        pull = value
        placePlates()
    }

    /// The «strip» look's coloured edge (PTLab 2.94): the crescent between the card's left side
    /// and the same side 4 pt in, as one outline of circular arcs; `outset` moves its outer
    /// side out past the card's.
    static func edgePath(height: CGFloat, radius: CGFloat, outset: CGFloat = 0, width: CGFloat = 4) -> CGPath {
        edgePath(height: height, top: radius, bottom: radius, outset: outset, width: width)
    }

    /// The same with its own radius at each end (PTLab 3.10: the swiped head's and the body's
    /// edges round their parting ends as the gap opens).
    static func edgePath(height: CGFloat, top: CGFloat, bottom: CGFloat, outset: CGFloat = 0, width: CGFloat = 4) -> CGPath {
        let rt = max(0, min(top, height / 2)), rb = max(0, min(bottom, height / 2))
        let o = outset
        let path = CGMutablePath()
        path.move(to: CGPoint(x: rt + width, y: -o))
        path.addArc(tangent1End: CGPoint(x: -o, y: -o), tangent2End: CGPoint(x: -o, y: height + o), radius: rt + o)
        path.addArc(tangent1End: CGPoint(x: -o, y: height + o), tangent2End: CGPoint(x: rb + width, y: height + o), radius: rb + o)
        path.addLine(to: CGPoint(x: rb + width, y: height + o))
        path.addLine(to: CGPoint(x: rb + width, y: height))
        path.addArc(tangent1End: CGPoint(x: width, y: height), tangent2End: CGPoint(x: width, y: 0), radius: rb)
        path.addArc(tangent1End: CGPoint(x: width, y: 0), tangent2End: CGPoint(x: rt + width, y: 0), radius: rt)
        path.addLine(to: CGPoint(x: rt + width, y: 0))
        path.closeSubpath()
        return path
    }

    /// A card's outline with circular corners of one radius on top and another below.
    static func cardPath(_ size: CGSize, top: CGFloat, bottom: CGFloat) -> CGPath {
        let w = size.width, h = size.height
        let rt = max(0, min(top, h / 2, w / 2)), rb = max(0, min(bottom, h / 2, w / 2))
        let path = CGMutablePath()
        path.move(to: CGPoint(x: rt, y: 0))
        path.addArc(tangent1End: CGPoint(x: w, y: 0), tangent2End: CGPoint(x: w, y: h), radius: rt)
        path.addArc(tangent1End: CGPoint(x: w, y: h), tangent2End: CGPoint(x: 0, y: h), radius: rb)
        path.addArc(tangent1End: CGPoint(x: 0, y: h), tangent2End: CGPoint(x: 0, y: 0), radius: rb)
        path.addArc(tangent1End: CGPoint(x: 0, y: 0), tangent2End: CGPoint(x: w, y: 0), radius: rt)
        path.closeSubpath()
        return path
    }

    private func placePlates() {
        let open = shownStandalone == false && shownProgress > 0.001 && !shownClosing
        // Closed (or a lone server): the whole card moves aside, out past the
        // surface's side (the list clips it at the screen's edge).
        let shift = open ? 0 : pull
        let plateFrame = CGRect(x: -shift, y: 0, width: bounds.width, height: bounds.height)
        if plate.frame.minX != plateFrame.minX { flow?.run.move(aside: plateFrame.minX) }
        if plate.frame != plateFrame { plate.frame = plateFrame }
        let showEdge = showsEdge
        // PTLab 3.10 (the owner: swiped, the edge stood in three pieces at once — the card's
        // whole edge still showing through the fading gap, the head's and the body's): while an
        // open head parts, the card's own edge is gone; the head's and the body's edges meet
        // where the card's was and part, their ends rounding, as the gap opens.
        let parting = open && pull > 0.5 && Trial.servers == .strip
        // PTLab 3.13 (the owner: as they met again, the edge blinked): the card's own edge no
        // longer goes away while the head parts — over the head the band and the head's card
        // cover it, and the body's edge lies on it exactly; as they meet, only the head's card
        // goes, over the same edge, so nothing changes in that frame.
        let hideEdge = !showEdge || flow != nil
        if edge.isHidden != hideEdge { edge.isHidden = hideEdge }
        // PTLab 3.2 (the owner's screenshots: let go, the edge grew its ends and its body
        // thickened): the half-point outset (against a rim of the card's colour) went past the
        // card's top and bottom as a hairline, and made the curve a third thicker than on the
        // lifted card, which its corners clip. Now the card clips its edge the same way: one
        // shape, the card's own corner outside, the inner arc 4 pt in — and no rim, since the
        // card and its edge are smoothed together at that one corner.
        if plate.clipsToBounds != showEdge { plate.clipsToBounds = showEdge }
        if showEdge, plate.bounds.size != edgeSize || plate.layer.cornerRadius != edgeRadius {
            // PTLab 3.37 (the owner: the accent is to run on while a subscription opens or closes): it
            // goes round the card as high as that is now. Only a card of another width is another one.
            if plate.bounds.width != edgeSize.width || plate.layer.cornerRadius != edgeRadius { endFlow(cut: true) }
            flow?.run.fit(plate.bounds.height)
            edgeSize = plate.bounds.size
            edgeRadius = plate.layer.cornerRadius
            // 2.93 (the owner: the edge jumped as the card opened and closed, and on the thin
            // cards it was rounder than the card, its ends uncovered): UIBezierPath's rounded
            // rect changes its corner's shape with the card's height and is not the layer's
            // continuous corner. Now both are plain circular arcs of the same radius — the
            // card's corners (`cornerCurve = .circular` in this look) and the edge's path.
            // 2.94 (the owner: traces of the edge at the right of a closed card, lines of its
            // colour along the top and bottom as it closed, its rim not quite covered): the even-odd
            // pair of rects had coinciding top, bottom and right sides, each smoothed on its own —
            // a faint line where they cancel. Now one outline of the crescent alone
            // (`edgePath`), its outer side half a point past the card's so no rim shows.
            let bounds = plate.bounds
            let path = Self.edgePath(height: bounds.height, radius: min(edgeRadius, bounds.height / 2, bounds.width / 2), outset: 0.5)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            edge.frame = bounds
            edge.path = path
            CATransaction.commit()
        }
        // Open: the head becomes a card of its own as it moves, inside the
        // container, and the provider's line goes with it.
        // Clipped only while it moves: a rounded clip at rest would cost every frame
        // of a scroll for nothing.
        // 3.5: the head's card comes in over most of the swipe, not in its first
        // 24 points: at an ordinary speed that was two frames, and the colour seemed to jump.
        let shown = open ? Self.cardShown(pull, travel: header.railWidth) : 0
        // The head's own card covers the title only; the taller one below it
        // takes the provider's line too (3.5.3).
        // PTLab 3.9 (the owner: swiped, the head's card turned square on its left): the head
        // is no longer clipped at the surface's side, nor its card — they go out past it,
        // round, as a closed card does (the list clips them at the screen's edge).
        info.slide = open ? -pull : 0
        // PTLab 3.8 (the owner: the swiped head was taller than its actions — it took the
        // description): the head's card is the head alone, as tall as the actions' plate;
        // the description goes with the body below.
        var height = header.frame.height > 1 ? header.frame.height : ServerListView.headerHeight
        if !info.isHidden, info.alpha > 0.01 { height = max(height, info.frame.maxY) }
        // PTLab 3.10 (the owner: the description must not move, nor cross the body's round
        // top): the head's card ends a gap above what comes first in the body, so the body's
        // top is where the description (or the filters) begins; the actions take that height.
        // PTLab 3.13 (the owner: the description belongs with the rest of the
        // subscription's information — in the head's card): the head's card takes the
        // description too and ends a gap above the filters; the description goes with it.
        let noteShown = !noteClip.isHidden && noteClip.frame.height > 0.5
        if Trial.servers == .strip {
            var first: CGFloat?
            if !filters.isHidden, filters.frame.height > 0.5 { first = filters.frame.minY }
            else if noteShown { first = noteClip.frame.maxY + ServerListView.noteRoom }
            if let first { height = first - Self.bandGap }
            let scale = window?.screen.scale ?? UIScreen.main.scale
            height = (height * scale).rounded(.down) / scale
        }
        let trim = open ? header.contentHeight - height : 0
        if header.plateTrim != trim { header.plateTrim = trim }
        // The description and the gap under it are the head's to touch.
        header.reach = open && noteShown ? max(0, height + Self.bandGap - header.contentHeight) : 0
        let noteSlide = open && Trial.servers == .strip && noteShown ? pull : 0
        if noteClip.bounds.origin.x != noteSlide {
            noteClip.bounds.origin.x = noteSlide
            noteClip.clipsToBounds = noteSlide == 0
        }
        if open, pull > 0.5 {
            endFlow(cut: true)
            if swipeClip.superview == nil { insertSubview(swipeClip, belowSubview: filters) }
            let clip = CGRect(x: -bounds.width, y: 0, width: 2 * bounds.width, height: height)
            if swipeClip.frame != clip { swipeClip.frame = clip }
            swipeCard.frame = CGRect(x: bounds.width - pull, y: 0, width: bounds.width, height: height)
            // PTLab 3.9 (the owner: the edge stood in two places at once as it faded): the
            // head's card and its edge are whole from the first point and move as one; only
            // the gap around them (the band) comes in with the swipe.
            swipeClip.alpha = 1
            swipeClip.isHidden = false
            // The parting is done over the first 40 % of the way to the actions, from the first
            // point (PTLab 3.13: 3.11 held it back for the first tenth, and a short swipe seemed
            // to do nothing until let go).
            // PTLab 3.15 (the owner: closing, the corners and the edge were still meeting after
            // the cards had come together): the gap and the corners follow one curve — quick at
            // first (the corners round in the first points), and done 3 pt before the card is
            // back, ahead of the spring's slow last points.
            let reach = max(20, header.railWidth * 0.3)
            let t: CGFloat = max(0, min(1, (pull - 0.5) / (reach - 0.5)))
            // PTLab 3.19 (the owner's screenshots: at the start the parting corners were still
            // sharp, all the movement came in the middle and at the end): the gap opens from the
            // first point, quickest at first and easing out to its full width (3.18 started it
            // slowly, and the corners, held to the gap, waited for it).
            var part: CGFloat = 1 - (1 - t) * (1 - t)
            // PTLab 3.17 (the owner: closing with a flick, the head and the body met slowly, after
            // the card — on the spring's slow last points): let go to close, they meet in step
            // with the card's own way home, done 2 pt before it is back.
            if let from = header.closingFrom, from > 4 {
                let along: CGFloat = max(0, min(1, (pull - 2) / (from - 2)))
                part = min(part, along)
            }
            // PTLab 3.17 (the owner: 3.16's corners, round from the first point, had no way in;
            // they are to start square, as before, and round sooner): the corners take their own
            // quicker curve — round within 10 pt — and never lag the gap.
            let quick: CGFloat = max(0, min(1, (pull - 0.5) / 10))
            let rest: CGFloat = (1 - quick) * (1 - quick) * (1 - quick)
            var round: CGFloat = max(part, 1 - rest)
            // PTLab 3.18 (the owner: the left edge came together crooked): the corners round no
            // further than the gap allows — at most four times its width — so the two edges' ends bend
            // apart as the gap opens and straighten into one line exactly as it closes, rather
            // than meeting as two round ends that turn square in the last frame.
            let corner: CGFloat = max(1, plate.layer.cornerRadius)
            let gapNow: CGFloat = Self.bandGap * part
            round = min(round, min(1, 4 * gapNow / corner))
            if let from = header.closingFrom, from > 4 { round = min(round, max(0, min(1, (pull - 2) / (from - 2))) * 1.6) }
            placeBand(height: height, shown: parting ? part : shown, round: parting ? round : 1, edge: showEdge, parting: parting)
        } else if !swipeClip.isHidden {
            swipeClip.isHidden = true
            if filters.layer.mask === partMask { filters.layer.mask = nil; superview?.setNeedsLayout() }
            band.isHidden = true
            swipeEdge.isHidden = true
            bodyEdge.isHidden = true
        }
    }

    /// The page-coloured band behind the swiped head (PTLab 3.7): one outline — the
    /// head's height and a gap, its lower corners hollowed by the body's corner radius.
    private func placeBand(height: CGFloat, shown: CGFloat, round: CGFloat, edge: Bool, parting: Bool) {
        let bodyRadius = max(0, min(plate.layer.cornerRadius, (bounds.height - height) / 2))
        // Parting (PTLab 3.10), the gap and the body's top corners grow with the swipe and
        // the band is whole from the start; otherwise the band fades in at its full size.
        let gap = parting ? Self.bandGap * shown : Self.bandGap
        let hollow = parting ? bodyRadius * round : bodyRadius
        let top = height + gap
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let key = CGRect(x: hollow, y: top, width: bounds.width, height: bounds.height)
        if key != bandKey {
            bandKey = key
            let w = bounds.width, r = hollow
            let path = CGMutablePath()
            path.move(to: CGPoint(x: 0, y: 0))
            path.addLine(to: CGPoint(x: w, y: 0))
            path.addLine(to: CGPoint(x: w, y: top + r))
            path.addArc(tangent1End: CGPoint(x: w, y: top), tangent2End: CGPoint(x: w - r, y: top), radius: r)
            path.addLine(to: CGPoint(x: r, y: top))
            path.addArc(tangent1End: CGPoint(x: 0, y: top), tangent2End: CGPoint(x: 0, y: top + r), radius: r)
            path.closeSubpath()
            band.frame = bounds
            band.path = path
        }
        band.fillColor = MinimalServersViewController.page.resolvedColor(with: traitCollection).cgColor
        band.opacity = parting ? 1 : Float(shown)
        band.isHidden = false
        if edge {
            let edgeKey = CGRect(x: hollow, y: top, width: bounds.width, height: bounds.height - top)
            if edgeKey != bodyEdgeKey {
                bodyEdgeKey = edgeKey
                bodyEdge.frame = CGRect(x: 0, y: top, width: bounds.width, height: max(0, bounds.height - top))
                bodyEdge.path = Self.edgePath(height: bodyEdge.frame.height, top: hollow, bottom: bodyRadius)
            }
            bodyEdge.fillColor = edgeInk
            bodyEdge.opacity = 1
        }
        bodyEdge.isHidden = !edge
        // PTLab 3.14 (the owner's screenshot: parting, the rightmost tag stood past the body's
        // round top): the filters are masked by the body's outline while it parts.
        if parting, !filters.isHidden, filters.frame.height > 0.5 {
            let body = CGSize(width: bounds.width, height: max(0, bounds.height - top))
            var move = CGAffineTransform(translationX: -filters.frame.minX, y: top - filters.frame.minY)
            let outline = Self.cardPath(body, top: hollow, bottom: bodyRadius).copy(using: &move)
            partMask.frame = filters.bounds
            partMask.path = outline
            if filters.layer.mask !== partMask { filters.layer.mask = partMask }
        } else if filters.layer.mask === partMask {
            filters.layer.mask = nil
        }
        // The head card takes the body's corners and, in «strip», its own edge.
        let corner = edge || parting ? min(plate.layer.cornerRadius, height / 2) : 22
        if parting {
            // Its lower corners round as the gap opens: square where it still meets the body.
            let bottom = corner * round
            if swipeCard.layer.cornerRadius != 0 { swipeCard.layer.cornerRadius = 0 }
            if swipeCard.clipsToBounds { swipeCard.clipsToBounds = false }
            if swipeCard.layer.mask !== swipeMask { swipeCard.layer.mask = swipeMask }
            let cardKey = CGRect(x: bottom, y: corner, width: swipeCard.bounds.width, height: swipeCard.bounds.height)
            if cardKey != swipeKey {
                swipeKey = cardKey
                swipeMask.frame = swipeCard.bounds
                swipeMask.path = Self.cardPath(swipeCard.bounds.size, top: corner, bottom: bottom)
                swipeEdge.frame = swipeCard.bounds
                swipeEdge.path = Self.edgePath(height: swipeCard.bounds.height, top: corner, bottom: bottom, outset: 0.5)
                swipeEdgeSize = .zero
            }
        } else {
            if swipeCard.layer.mask != nil { swipeCard.layer.mask = nil; swipeKey = .zero }
            if swipeCard.layer.cornerRadius != corner { swipeCard.layer.cornerRadius = corner }
            let curve: CALayerCornerCurve = edge ? .circular : .continuous
            if swipeCard.layer.cornerCurve != curve { swipeCard.layer.cornerCurve = curve }
            if swipeCard.clipsToBounds != edge { swipeCard.clipsToBounds = edge }
            if edge, swipeCard.bounds.size != swipeEdgeSize {
                swipeEdgeSize = swipeCard.bounds.size
                swipeEdge.frame = swipeCard.bounds
                swipeEdge.path = Self.edgePath(height: swipeEdgeSize.height, radius: corner, outset: 0.5)
            }
        }
        if edge { swipeEdge.fillColor = edgeInk }
        swipeEdge.isHidden = !edge
        CATransaction.commit()
    }

    /// How much of the open head's card shows at `pull`: eased in over the first
    /// two thirds of the way to the actions.
    static func cardShown(_ pull: CGFloat, travel: CGFloat) -> CGFloat {
        let t = max(0, min(1, pull / max(48, travel * 0.66)))
        return t * t * (3 - 2 * t)
    }

    static func blend(_ from: UIColor, _ to: UIColor, _ t: CGFloat, traits: UITraitCollection) -> UIColor {
        var a = (r: CGFloat(0), g: CGFloat(0), b: CGFloat(0), a: CGFloat(0)), b = a
        from.resolvedColor(with: traits).getRed(&a.r, green: &a.g, blue: &a.b, alpha: &a.a)
        to.resolvedColor(with: traits).getRed(&b.r, green: &b.g, blue: &b.b, alpha: &b.a)
        let t = max(0, min(1, t))
        return UIColor(red: a.r + (b.r - a.r) * t, green: a.g + (b.g - a.g) * t, blue: a.b + (b.b - a.b) * t, alpha: a.a + (b.a - a.a) * t)
    }
}

// MARK: - List

final class ServerListView: UIScrollView {
    struct Section: Equatable {
        var id: Int64
        var standalone: Bool
        var nodes: [String]
        /// Tags to narrow the open subscription by; empty: no filter bar.
        var tags: [String] = []
        var selected: Set<String> = []
        /// What the provider reports: traffic used of the limit, and until when.
        var traffic: String?
        var expiry: String?
        /// PTLab 2.81: the share of a limited subscription's traffic used, for the ring.
        var share: CGFloat?
        /// PTLab 2.92: the head's height (the «strip» look: a traffic bar and line under the
        /// name) and the subscription's own colour (its edge, or its card's tint).
        var head: CGFloat = ServerListView.headerHeight
        var accent: UIColor?
        /// 3.10.3 (the owner): the provider's own description, at most five lines here
        /// (in full on the subscription's «Информация»).
        var note: String?

        var hasInfo: Bool { !standalone && (traffic != nil || expiry != nil) }
        var hasNote: Bool { !standalone && !(note ?? "").isEmpty }
    }

    static let noteFont = Theme.font(.footnote)
    static let noteInset: CGFloat = 20
    /// Under the description, to the filters. PTLab 3.35 (the owner: swiped, the head's card ended
    /// right under its last line): 5 pt of it are that card's, the rest the gap below it (`bandGap`).
    static let noteRoom: CGFloat = 13
    static let noteLines = 5
    private var noteHeights: [Int64: (text: String, width: CGFloat, height: CGFloat)] = [:]

    /// The description's height at this width (five lines at most), and the room under it.
    private func noteHeight(_ section: Section) -> CGFloat {
        guard section.hasNote, let text = section.note else { return 0 }
        let width = max(40, bounds.width - 2 * Self.margin - 2 * Self.noteInset)
        if let cached = noteHeights[section.id], cached.text == text, cached.width == width { return cached.height }
        let label = UILabel(text, font: Self.noteFont, color: .secondaryLabel, lines: Self.noteLines)
        let height = ceil(label.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height) + Self.noteRoom
        noteHeights[section.id] = (text, width, height)
        return height
    }

    static let filterHeight: CGFloat = 44
    static let infoHeight: CGFloat = 22
    /// The provider's line rises into the head's lower padding, so it sits close
    /// under the title (the head is 66 pt with its 17 pt title centred: about 5 pt between them).
    static let infoRise: CGFloat = 21
    /// Over how much of the opening body the provider's line fades in (about the
    /// first server card, so the two come and go together).
    static let infoFade: CGFloat = 54

    /// Height of the strip under the open head: the provider's line, then the filters.
    private func stripHeight(_ section: Section) -> CGFloat {
        (section.hasInfo ? Self.infoHeight - Self.infoRise : 0) + noteHeight(section) + (section.tags.isEmpty ? 0 : Self.filterHeight)
    }

    /// Where the open subscription's server rows begin, under the head, its line and its filters.
    private func rowsTop(_ section: Section) -> CGFloat {
        section.head + stripHeight(section)
    }

    static let margin: CGFloat = 16
    /// A closed subscription's head; PTLab 2.92: a section can have a taller one (`Section.head`).
    static let headerHeight: CGFloat = 66
    static let rowPitch: CGFloat = 69
    static let rowHeight: CGFloat = 63
    static let rowInset: CGFloat = 8
    static let tail: CGFloat = 5
    /// What is left under the last card at rest: what an opening card is cut at (PTLab 3.5).
    static let bottomRoom: CGFloat = rowPitch - rowHeight - 3 + tail
    /// How far past the screen the rows are in place.
    static let beyond: CGFloat = 120
    static let gap: CGFloat = 10

    /// Room above the first subscription (the search field lives there).
    var leading: CGFloat = 0 {
        didSet { if leading != oldValue { layoutList() } }
    }

    var configureHeader: ((SubscriptionHeaderView, Int64) -> Void)?
    var configureRow: ((ServerRowView, Int64, String) -> Void)?
    var actionsForHeader: ((Int64) -> [SwipeAction])?
    var actionsForRow: ((Int64, String) -> [SwipeAction])?
    var onToggle: ((Int64) -> Void)?
    /// A filter tag tapped (nil: «Все»).
    var onFilter: ((Int64, String?) -> Void)?
    var onSelect: ((Int64, String) -> Void)?
    var onPing: ((Int64, String) -> Void)?
    /// What a long press lifts above the dim under the menu: a view, the pressed
    /// part (the menu is placed by it) and the part kept bright (`.null`: nothing
    /// dims). A subscription keeps its whole card bright (3.5.14).
    typealias HoldSource = (view: UIView, rect: CGRect, lift: CGRect)
    /// A long press: the subscription, the server (nil for the head), the pressed
    /// row and how to undo the highlight.
    var onHold: ((Int64, String?, CGPoint, HoldSource?, @escaping () -> Void) -> Void)?

    /// PTLab 3.27 (the owner): the order set on the panel itself. While `ordering`, every
    /// subscription and server shows a pin and a grip; the grip carries it among its own
    /// (subscriptions among subscriptions, servers inside their subscription, pinned among
    /// pinned) and the others glide out of its way. PTLab 3.28 (the owner: 60 Hz and torn):
    /// each step only reorders the list here; the order is written once, when it is let go
    /// (`onMoveSubscriptions`, `onMoveServers`).
    var ordering = false {
        didSet {
            guard ordering != oldValue else { return }
            if !ordering { dropLift(animated: false) }
        }
    }
    var onPin: ((Int64, String?) -> Void)?
    var onMoveSubscriptions: (([Int64]) -> Void)?
    var onMoveServers: ((Int64, [String]) -> Void)?
    var isPinned: ((Int64, String?) -> Bool)?

    /// PTLab 3.32 (the owner: the chosen server and its subscription flow from their own colour into
    /// the accent as the VPN connects): what the VPN goes through.
    struct Live: Equatable {
        var subscription: Int64
        var node: String
    }

    private(set) var live: Live?

    /// How what the VPN goes through takes the accent, and gives it back.
    enum Coming {
        case atOnce
        /// Each in its place.
        case fade
        /// The accent runs once round the subscription's card and into its edge.
        case flow
    }

    /// The accent is to run round this subscription, or does.
    private struct Passage {
        let subscription: Int64
        /// On its way. Until then all there is in the subscription has its own colour.
        var runs = false
        /// What stands beside the edge and is still in its own colour: it takes the accent as that comes past.
        /// The traffic bar; and the server, unless the VPN went over to it from another one.
        var bar = true
        var server: Bool
    }

    private var passage: Passage?
    /// The accent leaves the edge a few hundredths later (`AccentFlow`): it is ready by then.
    private static let flowWait: CFTimeInterval = 0.05
    /// The subscriptions are to change places once the accent is in.
    private var orderDue = false
    /// They may now: what the list shows is to be given again.
    var onOrderDue: (() -> Void)?

    /// The subscription's edge is in the accent already, or the accent is on its way round it.
    func isLit(_ subscription: Int64) -> Bool {
        live?.subscription == subscription && (passage?.subscription != subscription || passage?.runs == true)
    }

    /// Its traffic bar.
    func isBarLit(_ subscription: Int64) -> Bool {
        live?.subscription == subscription && !(passage?.subscription == subscription && passage?.bar == true)
    }

    /// A server of it. PTLab 3.37 (the owner: with the subscription open the server seemed to take the accent
    /// sooner): it has its subscription's colour until the accent in the edge has come down to it, unless
    /// the VPN went over to it (3.34: outlined in the accent at once).
    func isLit(_ subscription: Int64, _ node: String) -> Bool {
        live == Live(subscription: subscription, node: node) && !(passage?.subscription == subscription && passage?.server == true)
    }

    func setLive(_ next: Live?, _ coming: Coming) {
        let last = live
        guard next != last else { return }
        live = next
        let coming = window != nil && UIApplication.shared.applicationState == .active ? coming : .atOnce
        // PTLab 3.34 (the owner: another server chosen with the VPN on was outlined in the
        // subscription's colour first, and in the accent only once the VPN went through it): it is
        // outlined in the accent at once.
        let moved = last != nil && next != nil
        if last?.subscription == next?.subscription {
            // Another server of it, with the accent on its way.
            passage?.server = false
        } else {
            passage = nil
            for section in sections where section.id == last?.subscription || section.id == next?.subscription {
                guard let surface = surfaces[section.id] else { continue }
                let on = section.id == next?.subscription
                if on, coming == .flow, !section.standalone, !UIAccessibility.isReduceMotionEnabled {
                    passage = Passage(subscription: section.id, server: !moved)
                } else {
                    light(surface, section.id, on, coming == .atOnce ? .atOnce : .fade)
                }
            }
            // Once all that goes on now is over: a server just connected may be on its way up its subscription.
            if passage != nil { DispatchQueue.main.async { [weak self] in self?.startFlow() } }
            reorderSoon()
        }
        for row in rows.values {
            let was = last?.subscription == row.key.subscription && last?.node == row.key.node
            let now = next?.subscription == row.key.subscription && next?.node == row.key.node
            guard was != now else { continue }
            guard coming != .atOnce, !moved else {
                configureRow?(row, row.key.subscription, row.key.node)
                continue
            }
            row.easeOutline(over: 0.5) { configureRow?(row, row.key.subscription, row.key.node) }
        }
        forget(last)
        forget(next)
        lookAhead()
    }

    /// The rows not in use that show this server are to be filled anew, one on its way into its closing
    /// subscription's head among them.
    ///
    /// PTLab 3.39 (the owner's log: a subscription opened just after the accent had run round it held up a frame, one server
    /// of it filled on the way): those waiting out of sight are, at once. It is an outline and a tick to them.
    private func forget(_ live: Live?) {
        guard let live else { return }
        func shows(_ row: ServerRowView) -> Bool { row.key.subscription == live.subscription && row.key.node == live.node }
        for row in pool where shows(row) && row.edition == edition { configureRow?(row, live.subscription, live.node) }
        for part in leaving[live.subscription]?.parts ?? [] where shows(part.row) { part.row.edition = -1 }
    }

    /// The subscription's edge and its traffic bar.
    private func light(_ surface: SurfaceView, _ id: Int64, _ on: Bool, _ turn: SurfaceView.Turn) {
        surface.setLive(on, turn)
        switch turn {
        case .atOnce: configureHeader?(surface.header, id)
        case .fade: turnBar(id)
        // As the accent comes past it.
        case .flow: break
        }
    }

    /// The traffic bar goes over to the colour it is to have now: the accent comes along it from the left, and goes from
    /// all of it at once.
    private func turnBar(_ id: Int64, over time: CFTimeInterval = 0.45) {
        guard let header = surfaces[id]?.header else { return }
        header.turnBar(wipes: isBarLit(id), over: time) { configureHeader?(header, id) }
    }

    /// The outline of the server the VPN goes through does.
    private func turnServer(over time: CFTimeInterval) {
        guard let live else { return }
        forget(live)
        if let row = shownRow(live) {
            row.easeOutline(over: time) { configureRow?(row, row.key.subscription, row.key.node) }
        }
        lookAhead()
    }

    /// The server's row as it is seen, on its way into its closing subscription's head too.
    private func shownRow(_ live: Live) -> ServerRowView? {
        rows[Self.key(live.subscription, live.node)] ?? leaving[live.subscription]?.parts.first { $0.row.key.node == live.node }?.row
    }

    /// The accent sets off round the subscription that waits for it.
    ///
    /// PTLab 3.37: also while that opens or closes, and it runs on when it does so later (the owner:
    /// the outline was cut short, was gone, began again). What stands beside the edge takes the
    /// accent as it comes past, wherever it is by then.
    private func startFlow() {
        guard let id = passage?.subscription, passage?.runs == false else { return }
        guard let surface = surfaces[id] else { passage = nil; return }
        // The card in it is laid out only as the frame is shown: the accent set off round one of another height.
        surface.layoutIfNeeded()
        let seen = sight(of: surface)
        guard surface.pull <= 0.5, seen.upperBound - seen.lowerBound >= 60 else {
            // Too little of it to run round.
            surface.setLive(true, .fade)
            flowEnded(id)
            return
        }
        passage?.runs = true
        func beside(_ frame: CGRect) -> ClosedRange<CGFloat> { frame.minY - 8 ... frame.maxY + 8 }
        let bar: SurfaceView.Pass = ({ [weak surface] in surface.map { beside($0.header.barFrame) } }, { [weak self] _ in
            guard let self, self.passage?.subscription == id, self.passage?.bar == true else { return }
            self.passage?.bar = false
            self.turnBar(id)
        })
        let server: SurfaceView.Pass = ({ [weak self] in
            // Not there while the subscription is closed.
            guard let self, let live = self.live else { return nil }
            return self.shownRow(live).map { beside($0.frame) }
        }, { [weak self] time in
            guard let self, self.passage?.subscription == id, self.passage?.server == true else { return }
            self.passage?.server = false
            self.turnServer(over: max(0.22, time))
        })
        surface.setLive(true, .flow(after: Self.flowWait, seen: { [weak self, weak surface] in
            guard let self, let surface else { return 0 ... 0 }
            return self.sight(of: surface)
        }, passes: [bar, server], done: { [weak self] in self?.flowEnded(id) }))
        // It has no edge to run into.
        if !surface.isFlowing { flowEnded(id) }
    }

    /// The accent is in, or was cut short: what it has not come past takes it now.
    private func flowEnded(_ id: Int64) {
        guard let last = passage, last.subscription == id else { return }
        passage = nil
        calm = CACurrentMediaTime() + 0.6
        if last.bar { turnBar(id) }
        if last.server { turnServer(over: 0.45) }
        reorderSoon()
    }

    /// PTLab 3.36: only the order is another one. While a subscription opens or closes it waits for that
    /// to end (true; `onOrderDue` then).
    func putsOffOrder() -> Bool {
        guard link != nil, lift == nil, !ordering else { return false }
        orderDue = true
        return true
    }

    /// Not at once: the accent may have been cut short by the list laying itself out.
    private func reorderSoon() {
        guard orderDue else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, self.orderDue, self.passage == nil else { return }
            self.orderDue = false
            self.onOrderDue?()
        }
    }

    /// What of the card's height is in sight.
    private func sight(of surface: SurfaceView) -> ClosedRange<CGFloat> {
        let top = max(0, contentOffset.y + adjustedContentInset.top - 12 - surface.frame.minY)
        let bottom = min(surface.bounds.height, contentOffset.y + bounds.height - surface.frame.minY)
        return top ... max(top, bottom)
    }

    private(set) var sections: [Section] = []
    private var springs: [Int64: DisclosureSpring] = [:]
    /// While a subscription moves, the distance its spring covers. Only what can be
    /// seen is animated: a list of 160 servers opens over the part of it that fits
    /// the screen, at the same pace as a list of five, and the rest is simply there.
    private var travel: [Int64: CGFloat] = [:]
    /// 3.8.1 (the owner's video: a subscription opened down the screen, its head at the
    /// top, folded with two jerks): the list has to come back as the subscription
    /// closes (nothing below it). It stood while the servers past the screen folded,
    /// then was pulled along at full speed and stopped short. Now it moves from where it
    /// is to where it will rest with the closing itself, from the first frame.
    /// PTLab 3.35: so it does as it comes back to a head that is out of sight.
    private var pulls: [Int64: (start: CGFloat, end: CGFloat)] = [:]
    private var surfaces: [Int64: SurfaceView] = [:]
    /// The rows of the subscriptions that are closing, on their way into the head (`Leaving`).
    private var leaving: [Int64: Leaving] = [:]
    private var rows: [String: ServerRowView] = [:]
    /// Rows not in use, hidden where they last were (PTLab 3.32): the longest unused first,
    /// each still filled with the server it showed last, for when that one is wanted again.
    private var pool: [ServerRowView] = []
    /// PTLab 3.34: goes up with everything a row may show otherwise from then on (a ping, the choice, the
    /// accent, the order): one filled since then, for the very server it is wanted for, is right as it is.
    private var edition = 0
    private var link: CADisplayLink?
    private var lastTick: CFTimeInterval = 0
    private weak var openSwipe: SwipeRow?

    override init(frame: CGRect) {
        super.init(frame: frame)
        alwaysBounceVertical = true
        delaysContentTouches = false
        backgroundColor = .clear
        // PTLab 3.39: behind a sheet, an alert, and as it goes itself, iOS takes the accent out of a page: it asks each of its
        // views. The panel's outlines never took part in that; the ticks and the pins stay in the accent now as well.
        tintAdjustmentMode = .normal
        panGestureRecognizer.addTarget(self, action: #selector(dragged(_:)))
        let hold = UILongPressGestureRecognizer(target: self, action: #selector(held(_:)))
        hold.minimumPressDuration = 0.4
        addGestureRecognizer(hold)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    deinit { link?.invalidate() }

    /// A horizontal drag belongs to the row under it (its actions), not to the list.
    override func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
        if gesture === panGestureRecognizer {
            let velocity = panGestureRecognizer.velocity(in: self)
            if abs(velocity.x) > abs(velocity.y) * 1.2 { return false }
        }
        return super.gestureRecognizerShouldBegin(gesture)
    }

    override func touchesShouldCancel(in view: UIView) -> Bool { true }

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        // The chosen server's outline is a plain colour, worked out as its row was filled.
        if let previous, previous.hasDifferentColorAppearance(comparedTo: traitCollection) { reconfigureRows() }
    }

    // MARK: Data

    func isOpen(_ id: Int64) -> Bool { (springs[id]?.target ?? 0) > 0.5 }

    /// The same subscriptions and servers in another order (3.3 beta 3: the
    /// connected server rises and goes back, a connected subscription rises).
    static func isReorder(_ old: [Section], _ new: [Section]) -> Bool {
        guard old.count == new.count else { return false }
        var moved = old.map(\.id) != new.map(\.id)
        let before = Dictionary(old.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for section in new {
            guard let previous = before[section.id], previous.standalone == section.standalone, previous.nodes.count == section.nodes.count else { return false }
            guard previous.nodes != section.nodes else { continue }
            guard Arrangement.isReordered(previous.nodes, section.nodes) else { return false }
            moved = true
        }
        return moved
    }

    /// New content; open subscriptions stay open. 3.3 beta 3: when only the order
    /// changes, subscriptions and servers glide from where they were (a short
    /// spring); anything else is shown at once.
    func set(_ next: [Section], open: Set<Int64>) {
        // PTLab 3.30: nothing is rebuilt under what the finger carries; what comes meanwhile
        // (a ping's order, an update) is shown once it is let go.
        if lift != nil {
            awaited = (next, open)
            return
        }
        // PTLab 3.35: the subscription just connected goes up the list once the accent has run round
        // it, not meanwhile. PTLab 3.36 (the owner's log: frames came late around connecting): nor
        // does anything change places while a subscription opens or closes — every row was taken out
        // and filled again in the middle of the motion, and all of it was in its new place at once.
        if !ordering, link != nil || passage != nil && sections.map(\.id) != next.map(\.id), Self.isReorder(sections, next) {
            orderDue = true
            return
        }
        orderDue = false
        awaited = nil
        edition += 1
        defer { lookAhead() }
        // 3.3 beta 4: the same content again (the list is told twice about one
        // choice: the library and the order) keeps its rows and any glide under
        // way. Recycling them mid-glide sent cards under other servers' names
        // and left gaps and overlaps on the device.
        let unchanged = next == sections && next.allSatisfy { section in
            springs[section.id]?.target == (!section.standalone && open.contains(section.id) ? 1 : 0)
        }
        let reorder = !unchanged && window != nil && link == nil && !UIAccessibility.isReduceMotionEnabled && Self.isReorder(sections, next)
        // Where things are on screen now: a glide that is still running starts
        // the next one from its current point, not from where it was going.
        func shown(_ view: UIView) -> CGFloat { view.layer.presentation()?.frame.minY ?? view.frame.minY }
        let oldSurfaceY = surfaces.mapValues { shown($0) }
        let oldRowY = reorder ? rows.mapValues { shown($0) } : [:]
        let before = sections
        // Where a server stood that comes into sight now. (Of all the servers a dozen are asked about.)
        func place(_ row: ServerRowView) -> CGFloat? {
            guard let section = before.first(where: { $0.id == row.key.subscription }), !section.standalone,
                  let index = section.nodes.firstIndex(of: row.key.node) else { return nil }
            return rowsTop(section) + 3 + CGFloat(index) * Self.rowPitch
        }
        sections = next
        let ids = Set(next.map(\.id))
        for id in Array(surfaces.keys) where !ids.contains(id) {
            if let surface = surfaces[id], surface === risen { settleRisen() }
            if passage?.subscription == id { passage = nil }
            endLeaving(id)
            surfaces[id]?.removeFromSuperview()
            surfaces[id] = nil
            springs[id] = nil
            travel[id] = nil
            pulls[id] = nil
        }
        for section in next {
            let wanted: CGFloat = !section.standalone && open.contains(section.id) ? 1 : 0
            if springs[section.id] == nil { springs[section.id] = DisclosureSpring(wanted) }
            if springs[section.id]?.target != wanted, link == nil { springs[section.id] = DisclosureSpring(wanted) }
            if surfaces[section.id] == nil { addSurface(section.id) }
        }
        if !reorder, !unchanged {
            for (key, row) in rows { recycle(row); rows[key] = nil }
            for surface in surfaces.values { surface.layer.removeAllAnimations() }
        }
        // Rows are built ahead, so the first frames of a disclosure only place them. From then on
        // they are built while nothing moves (`lookAhead`, `prepareAway`).
        if !stocked {
            stocked = true
            while pool.count < Self.first { pool.append(makeRow()) }
        }
        reconfigureHeaders()
        if unchanged {
            reconfigureRows()
            for row in rows.values { row.actions = actionsForRow?(row.key.subscription, row.key.node) ?? [] }
            return
        }
        layoutList()
        guard reorder else { return }
        // Everything is in its new place: put it back where it was and let it glide.
        reconfigureRows()
        let surfaceTargets = surfaces.mapValues(\.frame)
        let rowTargets = rows.mapValues(\.frame)
        for (id, surface) in surfaces {
            surface.layer.removeAllAnimations()
            if let y = oldSurfaceY[id], y != surface.frame.minY { surface.frame.origin.y = y }
        }
        for (key, row) in rows {
            row.layer.removeAllAnimations()
            if let y = oldRowY[key] ?? place(row), y != row.frame.minY { row.frame.origin.y = y }
        }
        // PTLab 3.28 (the owner: a pinned subscription jumped up and bounced): subscriptions
        // glide without the bounce, the one going furthest over the others.
        let subscriptionsMoved = oldSurfaceY.contains { id, y in abs((surfaceTargets[id]?.minY ?? y) - y) > 1 }
        if subscriptionsMoved, let far = surfaceTargets.max(by: { abs($0.value.minY - (oldSurfaceY[$0.key] ?? $0.value.minY)) < abs($1.value.minY - (oldSurfaceY[$1.key] ?? $1.value.minY)) }) {
            if let surface = surfaces[far.key] { insertSubview(surface, at: surfaces.count - 1) }
        }
        calm = CACurrentMediaTime() + 0.6
        UIView.animate(withDuration: subscriptionsMoved ? 0.36 : 0.32, delay: 0, usingSpringWithDamping: subscriptionsMoved ? 1 : 0.9, initialSpringVelocity: 0,
                       options: [.allowUserInteraction]) {
            for (id, frame) in surfaceTargets { self.surfaces[id]?.frame = frame }
            for (key, frame) in rowTargets { self.rows[key]?.frame = frame }
        }
    }

    private func addSurface(_ id: Int64) {
        let surface = SurfaceView()
        surface.header.tap.onTap = { [weak self] in self?.tappedHeader(id) }
        surface.filters.onPick = { [weak self] tag in self?.onFilter?(id, tag) }
        surface.header.onPlateWanted = { [weak self] in self?.beginLooking() }
        surface.header.onOpen = { [weak self] row in self?.swipeStarted(row) }
        // The head's card gives way to its buttons: the surface when the
        // subscription is closed, the head's own card when it is open.
        surface.header.onSlide = { [weak surface] offset in surface?.setPull(-offset) }
        surface.header.onPin = { [weak self] in self?.onPin?(id, nil) }
        surface.header.onGrip = { [weak self] press in self?.gripped(press, subscription: id, node: nil) }
        surface.restingCopy = { [weak self] host in self?.restingCopy(of: id, in: host) }
        insertSubview(surface, at: 0)
        surfaces[id] = surface
    }

    /// Opens or closes a subscription with the spring.
    func setOpen(_ id: Int64, _ open: Bool) {
        guard var spring = springs[id], let section = sections.first(where: { $0.id == id }), let surface = surfaces[id] else { return }
        closeSwipe()
        // A server of it in the finger's hand goes back to its place first.
        if !open, holdsRow(id) { dropLift(animated: false); settleRisen() }
        if UIAccessibility.isReduceMotionEnabled {
            springs[id] = DisclosureSpring(open ? 1 : 0)
            travel[id] = nil
            layoutList()
            return
        }
        let body = bodyHeight(section)
        let shown = revealed(section)
        // What fits between the head and the bottom of the screen.
        let seen = contentOffset.y + bounds.height - surface.frame.minY - section.head
        if open {
            // And a little more, so that the edge is still moving when it leaves the screen.
            let distance = max(1, min(body, max(160, seen + 100, shown)))
            // PTLab 2.88 (the owner: opened again quickly, it would not open): a closing that
            // was still landing kept the subscription shut; opening ends the landing.
            spring.landed = false
            spring.closeTime = nil
            if spring.velocity < 0 { spring.velocity = 0 }
            spring.value = shown / distance
            spring.pace = DisclosureSpring.pace(for: distance, opening: true)
            travel[id] = distance
            pulls[id] = nil
            bringBack(section)
        } else {
            // Everything below the screen goes at once; the spring closes what is seen.
            // PTLab 3.32 (the owner's video: a long subscription stood still for a tenth of a
            // second after the tap): it used to start 100 pt below the screen as well, and its
            // first frames were spent there, where nobody sees them.
            let distance = max(1, min(shown, max(160, seen)))
            if shown > distance { spring.velocity = 0 }
            spring.value = 1
            spring.closeTime = 0
            spring.closeFrom = 1
            spring.pace = DisclosureSpring.pace(for: distance, opening: false)
            travel[id] = distance
            sendAway(section, surface)
            // Where the list will rest once it is closed: no further than it is long then.
            let end = max(-adjustedContentInset.top, settledHeight(closed: id) + adjustedContentInset.bottom - bounds.height)
            var rest = min(contentOffset.y, end)
            // PTLab 3.35 (the owner's video: the topmost subscription, its head a little under the bar,
            // took the list up with it as it closed, with room enough below): any part of the head
            // left in sight is enough, the list stays. It goes back only to a head that would be out
            // of sight (closed by its description).
            let top = surface.frame.minY - adjustedContentInset.top
            if rest > top + section.head - 8 { rest = max(-adjustedContentInset.top, top) }
            pulls[id] = contentOffset.y > rest + 0.5 ? (contentOffset.y, rest) : nil
        }
        spring.target = open ? 1 : 0
        springs[id] = spring
        layoutList()
        startClock()
    }

    /// A closing subscription's servers on their way into its head (3.11, the owner's choice of
    /// eight: drawn into the title).
    ///
    /// PTLab 3.32: the rows themselves fly. Each only gets a transform and a strength on every
    /// frame — nothing is drawn, laid out or made for a closing, however many close at once.
    private struct Leaving {
        struct Part {
            let row: ServerRowView
            /// From its place to the head's title.
            let way: CGPoint
            /// The share of the closing it sets off at, and the share it takes.
            let start: CGFloat
            let span: CGFloat
            /// How strong it showed as the closing began (an opening may have been cut short).
            let alpha: CGFloat
        }

        /// The part of the surface it happens in: from here, this much.
        let top: CGFloat
        let height: CGFloat
        let parts: [Part]
    }

    private func sendAway(_ section: Section, _ surface: SurfaceView) {
        endLeaving(section.id)
        let top = max(rowsTop(section), contentOffset.y - surface.frame.minY)
        let height = min(surface.bounds.height, contentOffset.y + bounds.height - surface.frame.minY) - top
        guard !section.standalone, height > 8 else { return }
        // 3.11 (the owner: they went to the right, to the ping, not to the title): into the
        // head's left part, where its title is.
        let target = CGPoint(x: 64, y: top - 6)
        var parts: [Leaving.Part] = []
        for (key, row) in rows where row.key.subscription == section.id {
            rows[key] = nil
            let frame = row.frame
            // What is off the screen goes at once.
            guard frame.maxY > top, frame.minY < top + height else { recycle(row); continue }
            // Gone as the edge reaches its top: the lowest first.
            let end = max(0.02, 1 - max(0, frame.minY - 3 - top) / height)
            let start = max(0, end - 0.45)
            parts.append(Leaving.Part(row: row, way: CGPoint(x: target.x - frame.midX, y: target.y - frame.midY),
                                      start: start, span: max(0.02, end - start), alpha: row.alpha))
            // The upper ones over the lower.
            row.layer.zPosition = 1 + max(0, 1 - (frame.minY - top) / height)
        }
        guard !parts.isEmpty else { return }
        leaving[section.id] = Leaving(top: top, height: height, parts: parts)
        surface.body.isUserInteractionEnabled = false
    }

    /// The servers follow the edge into the head.
    private func placeLeaving(_ item: Leaving, _ id: Int64, _ surface: SurfaceView) {
        let left = min(item.height, surface.bounds.height - item.top)
        guard left > 0.5, (springs[id]?.target ?? 0) < 0.5 else { endLeaving(id); return }
        let gone = 1 - left / item.height
        // Cut short of the edge, as an open card's rows are: gradually, so nothing jumps as it starts.
        surface.showRows(from: item.top, to: item.top + left - Self.bottomRoom * min(1, gone * 10), clipped: true)
        for part in item.parts {
            let share = max(0, min(1, (gone - part.start) / part.span))
            let pull = share * share
            let scale = max(0.05, 1 - 0.92 * pull)
            part.row.transform = CGAffineTransform(a: scale, b: 0, c: 0, d: scale, tx: part.way.x * pull, ty: part.way.y * pull)
            part.row.alpha = part.alpha * (1 - max(0, min(1, (share - 0.6) / 0.4)))
        }
    }

    private func endLeaving(_ id: Int64) {
        guard let item = leaving.removeValue(forKey: id) else { return }
        for part in item.parts { recycle(part.row) }
        surfaces[id]?.body.isUserInteractionEnabled = true
    }

    /// Opened again while its servers were still on their way: they turn round.
    private func bringBack(_ section: Section) {
        guard let item = leaving.removeValue(forKey: section.id) else { return }
        surfaces[section.id]?.body.isUserInteractionEnabled = true
        let nodes = Set(section.nodes)
        for part in item.parts {
            let row = part.row
            let key = Self.key(section.id, row.key.node)
            guard nodes.contains(row.key.node), rows[key] == nil else { recycle(row); continue }
            rows[key] = row
            row.layer.zPosition = 0
            if row.edition != edition { fill(row, section.id, row.key.node) }
            // Its place is its own at once (the list sets it), what is seen glides there.
            UIView.animate(withDuration: 0.3, delay: 0, options: [.curveEaseOut, .allowUserInteraction]) {
                row.transform = .identity
                row.alpha = 1
            }
        }
    }

    func reconfigureHeaders() {
        for section in sections {
            guard let surface = surfaces[section.id] else { continue }
            configureHeader?(surface.header, section.id)
            surface.header.actions = actionsForHeader?(section.id) ?? []
        }
    }

    /// Swipe actions again (none while selecting), for every row and head.
    func reloadActions() {
        closeSwipe()
        renew { row in row.actions = actionsForRow?(row.key.subscription, row.key.node) ?? [] }
        reconfigureHeaders()
    }

    func reconfigureRows(_ match: (Int64, String) -> Bool = { _, _ in true }) {
        renew(match) { row in configureRow?(row, row.key.subscription, row.key.node) }
    }

    /// What some rows show has changed: those in use take it at once (they are never out of date),
    /// those waiting before they are shown next. The others are as good as they were.
    private func renew(_ match: (Int64, String) -> Bool = { _, _ in true }, _ change: (ServerRowView) -> Void) {
        let last = edition
        edition += 1
        for row in rows.values {
            if match(row.key.subscription, row.key.node) { change(row) }
            row.edition = edition
        }
        for row in pool where row.edition == last && !match(row.key.subscription, row.key.node) { row.edition = edition }
        lookAhead()
    }

    func row(for subscription: Int64, node: String) -> ServerRowView? { rows[Self.key(subscription, node)] }

    /// PTLab 3.30: what a closed card holds — a subscription's head, a lone server's row —
    /// built and filled once more in `host`, for the hold menu to lift instead of a picture.
    private func restingCopy(of id: Int64, in host: UIView) -> UIView? {
        guard let section = sections.first(where: { $0.id == id }), let surface = surfaces[id] else { return nil }
        let copy: SwipeRow = section.standalone ? ServerRowView() : SubscriptionHeaderView()
        // In the menu before it is filled: some of its colours are worked out as they are set.
        copy.overrideUserInterfaceStyle = traitCollection.userInterfaceStyle
        copy.isUserInteractionEnabled = false
        host.addSubview(copy)
        if #available(iOS 17.0, *) { copy.updateTraitsIfNeeded() }
        let height = section.standalone ? Self.headerHeight : section.head
        copy.frame = CGRect(x: 0, y: 0, width: surface.bounds.width, height: height)
        copy.contentHeight = height
        if let row = copy as? ServerRowView, let node = section.nodes.first {
            row.bind(id, node)
            row.plain = true
            configureRow?(row, id, node)
        } else if let head = copy as? SubscriptionHeaderView {
            configureHeader?(head, id)
            head.show(progress: 0)
        }
        copy.setNeedsLayout()
        copy.layoutIfNeeded()
        return copy
    }

    /// The subscription's head in its surface: the title, and when open the
    /// provider's line and the filters under it.
    private func headRect(_ id: Int64) -> CGRect {
        guard let surface = surfaces[id] else { return .zero }
        let section = sections.first { $0.id == id }
        let head = section?.head ?? Self.headerHeight
        var height = head
        if isOpen(id), let section, !section.standalone {
            height = min(surface.bounds.height, rowsTop(section))
        }
        return CGRect(x: 0, y: 0, width: surface.bounds.width, height: max(head, height))
    }

    private static func key(_ subscription: Int64, _ node: String) -> String { "\(subscription):\(node)" }

    /// The finger takes the list: a closing no longer brings it back.
    ///
    /// PTLab 3.35 (the owner's video: a subscription opened right after a scroll was open within two
    /// frames): a drag used to complete every opening at once, for a flick to go on through the
    /// servers — and a touch on a list still settling after a scroll begins one, the very tap that
    /// opens. The list has its full length from an opening's first frame now (`layoutList`), so
    /// there is nothing to complete: the opening plays on under the finger (`reach`). And it is a
    /// drag once the finger has moved.
    @objc private func dragged(_ pan: UIPanGestureRecognizer) {
        guard pan.state == .changed, !pulls.isEmpty, abs(pan.translation(in: self).y) > 3 else { return }
        pulls = [:]
    }

    // MARK: Clock

    private func startClock() {
        guard link == nil else { return }
        let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
        if #available(iOS 15.0, *) {
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        }
        link.add(to: .main, forMode: .common)
        self.link = link
        lastTick = 0
        #if LAB
        motion.begin()
        #endif
    }

    #if LAB
    private let motion = LabMotionLog(L("Список серверов"))
    #endif

    @objc private func tick(_ link: CADisplayLink) {
        #if LAB
        motion.frame(link)
        #endif
        let now = link.targetTimestamp
        // PTLab 3.32 (the owner's video: a closing's first frame was already 60 pt on): the
        // clock counted from the tap, so whatever the tap itself took was made up for in one
        // jump. The first frame now goes one frame's way, and a frame that comes late goes on
        // from where the last one was, not from where it would have been.
        let frame = min(1.0 / 30, max(1.0 / 240, now - link.timestamp))
        let dt = CGFloat(lastTick == 0 ? frame : min(max(0, now - lastTick), max(frame, 1.0 / 48)))
        lastTick = now
        var moving = false
        for (id, var spring) in springs where !spring.isSettled || spring.value != spring.target {
            reach(id, &spring)
            spring.step(dt)
            if spring.target == 0, spring.value < 0, !spring.landed { spring = DisclosureSpring(0) }

            springs[id] = spring
            if spring.isSettled { travel[id] = nil; pulls[id] = nil } else { moving = true }
        }
        layoutList()
        if !moving {
            link.invalidate()
            self.link = nil
            #if LAB
            motion.end()
            #endif
            reorderSoon()
            lookAhead()
        }
    }

    /// PTLab 3.35: an opening covers what of the subscription can be seen (`setOpen`), and that
    /// may change on the way: the finger scrolls the list, a subscription above closes. The way
    /// grows with it, the edge going on from where it is at the speed it has. Once the edge has left
    /// the screen, all of the subscription is there; the spring only turns the chevron to its end.
    private func reach(_ id: Int64, _ spring: inout DisclosureSpring) {
        guard spring.target > 0.5, let distance = travel[id], let surface = surfaces[id],
              let section = sections.first(where: { $0.id == id }) else { return }
        let body = bodyHeight(section)
        guard distance < body - 0.5 else { return }
        let seen = contentOffset.y + bounds.height - surface.frame.minY - section.head
        if spring.value * distance > max(0, seen) + 40 {
            travel[id] = nil
            return
        }
        let wanted = min(body, seen + 100)
        guard wanted > distance + 1 else { return }
        spring.value *= distance / wanted
        spring.velocity *= distance / wanted
        travel[id] = wanted
    }

    // MARK: Layout

    /// The list's length once all that moves has come to rest, this subscription closed: no
    /// shorter than a screen with the search tucked away.
    private func settledHeight(closed id: Int64) -> CGFloat {
        var y = leading
        for section in sections where surfaces[section.id] != nil {
            y += section.head + (section.id != id && isOpen(section.id) ? bodyHeight(section) : 0) + Self.gap
        }
        return lengthened(max(0, y - Self.gap) + 24)
    }

    /// With room above (the search), a short list is still long enough to tuck that room under the bar.
    private func lengthened(_ height: CGFloat) -> CGFloat {
        leading > 0 ? max(height, bounds.height - adjustedContentInset.top - adjustedContentInset.bottom + leading) : height
    }

    private func bodyHeight(_ section: Section) -> CGFloat {
        guard !section.standalone else { return 0 }
        let strip = stripHeight(section)
        if section.nodes.isEmpty { return strip }
        return strip + CGFloat(section.nodes.count) * Self.rowPitch + Self.tail
    }

    /// Height of the open part of a subscription right now.
    private func revealed(_ section: Section) -> CGFloat {
        let value = springs[section.id]?.value ?? 0
        // Landed (PTLab 2.86): shut, whatever the bounce does.
        if springs[section.id]?.landed == true { return 0 }
        let body = bodyHeight(section)
        if let distance = travel[section.id] { return max(0, min(body + 8, value * distance)) }
        return isOpen(section.id) ? body : 0
    }

    private var laidOutWidth: CGFloat = 0

    override func layoutSubviews() {
        super.layoutSubviews()
        if bounds.width != laidOutWidth {
            laidOutWidth = bounds.width
            layoutList()
        } else if link == nil {
            // Scrolling only needs rows placed for the new visible part.
            placeRows()
        }
    }

    private func layoutList() {
        let width = bounds.width - 2 * Self.margin
        var y: CGFloat = leading
        // What the opening subscriptions have still to uncover.
        var ahead: CGFloat = 0
        // How far the closings that have just landed knock what is below them.
        var knock: CGFloat = 0
        for section in sections {
            guard let surface = surfaces[section.id] else { continue }
            let progress = max(0, springs[section.id]?.value ?? 0)
            let head = section.head
            let open = revealed(section)
            let height = head + open
            if isOpen(section.id) { ahead += max(0, bodyHeight(section) - open) }
            // PTLab 3.9 (the owner's video: closing one subscription, the top end of the next
            // one's edge flickered): moving by fractions of a pixel through the close and its
            // landing, the thin edge and the card's clipped corner were smoothed differently
            // on each frame. The cards now stand on whole pixels.
            // PTLab 3.30: the one in the finger's hand has its room here, but not its place.
            let slot = isCarried(section.id) ? surface.frame.minY : onPixel(y + knock)
            let frame = CGRect(x: Self.margin, y: slot, width: width, height: height)
            if surface.frame != frame { surface.frame = frame }
            let headerFrame = CGRect(x: 0, y: 0, width: width, height: head)
            if surface.header.frame != headerFrame { surface.header.frame = headerFrame }
            if surface.header.contentHeight != head { surface.header.contentHeight = head }
            if surface.accent != section.accent { surface.accent = section.accent }
            surface.setLive(isLit(section.id), .atOnce)
            // The provider's line and the filter bar are uncovered by the moving edge like the rows.
            let shown = height - head
            if shown > 0.5 { surface.furnish(true) }
            let hasInfo = section.hasInfo && shown > 0.5
            if surface.info.isHidden == hasInfo { surface.info.isHidden = !hasInfo }
            var stripTop = head
            if hasInfo {
                surface.putInfo()
                surface.info.show(traffic: section.traffic, expiry: section.expiry)
                surface.info.show(ring: section.share)
                let infoFrame = CGRect(x: 0, y: stripTop - Self.infoRise, width: width, height: Self.infoHeight)
                if surface.info.frame != infoFrame { surface.info.frame = infoFrame }
                // 3.0.4: the line takes only 1 pt of the body (it rises into the
                // head), so it used to stay fully drawn until that last point and
                // vanish after the servers had gone. Now it follows the first
                // server card: it fades and settles in over the same distance the
                // card is uncovered in, and leaves with it when closing.
                let reveal = max(0, min(1, shown / Self.infoFade))
                let eased = reveal * reveal * (3 - 2 * reveal)
                if surface.info.alpha != eased { surface.info.alpha = eased }
                surface.info.lift = -4 * (1 - eased)
                // PTLab 2.80 (the owner): the traffic and expiry line comes and goes as the servers do.
                Self.settle(surface.info, shown: shown, over: Self.infoHeight + Self.tail + 3)
            }
            if section.hasInfo { stripTop += Self.infoHeight - Self.infoRise }
            // The provider's description, uncovered by the edge like the rest.
            let noteHeight = noteHeight(section)
            let noteShown = shown - (stripTop - head)
            let hasNote = noteHeight > 0 && noteShown > 0.5
            if surface.noteClip.isHidden == hasNote { surface.noteClip.isHidden = !hasNote }
            if hasNote {
                if surface.note.text != section.note { surface.note.text = section.note }
                let full = CGRect(x: 0, y: 0, width: width - 2 * Self.noteInset, height: noteHeight - Self.noteRoom)
                if surface.note.frame != full { surface.note.frame = full }
                let clip = CGRect(x: Self.noteInset, y: stripTop, width: full.width, height: min(full.height, noteShown))
                if surface.noteClip.frame != clip { surface.noteClip.frame = clip }
                // PTLab 2.80 (the owner): the description comes and goes as the servers do.
                // 2.82 (the owner's video: closing, it stayed after the servers had gone): over
                // a server card's distance, not its own taller one — it goes as one more card.
                Self.settle(surface.noteClip, shown: noteShown, over: min(noteHeight, Self.rowHeight) + Self.tail + 3)
            }
            stripTop += noteHeight
            let filtersShown = shown - (stripTop - head)
            let hasFilters = !section.standalone && !section.tags.isEmpty && filtersShown > 0.5
            if surface.filters.isHidden == hasFilters { surface.filters.isHidden = !hasFilters }
            if hasFilters {
                surface.filters.show(tags: section.tags, selected: section.selected)
                let filterFrame = CGRect(x: 0, y: stripTop, width: width, height: min(Self.filterHeight, filtersShown))
                if surface.filters.frame != filterFrame { surface.filters.frame = filterFrame }
                Self.settle(surface.filters, shown: filtersShown, over: Self.filterHeight + Self.tail + 3)
            }
            surface.show(progress: min(1, progress), standalone: section.standalone, closing: !isOpen(section.id))
            // 3.5.3 (the owner's video): while the card folds, the filters reach its
            // bottom and the last, half-shown tag stuck out past its round corner;
            // there the bar takes the card's bottom corners.
            // PTLab 3.8 (the owner's frames: opening, the rightmost tag stood past the card's
            // round corner): the bar's own rounded bottom matched the card's only when their
            // bottoms met. Now, while the bar is within the card's lower corners, it is masked
            // by the card's own outline (circular corners, as the card's), wherever it stands.
            if hasFilters, !surface.isParting {
                let radius = surface.shownCornerRadius
                let inCorner = surface.filters.frame.maxY > surface.bounds.height - radius - 0.5
                if inCorner {
                    // The card in the bar's own space.
                    let card = CGRect(x: -surface.filters.frame.minX, y: -surface.filters.frame.minY,
                                      width: surface.bounds.width, height: surface.bounds.height)
                    let mask = (surface.filters.layer.mask as? CAShapeLayer) ?? CAShapeLayer()
                    CATransaction.begin()
                    CATransaction.setDisableActions(true)
                    mask.frame = surface.filters.bounds
                    mask.path = CGPath(roundedRect: card, cornerWidth: radius, cornerHeight: radius, transform: nil)
                    CATransaction.commit()
                    if surface.filters.layer.mask !== mask { surface.filters.layer.mask = mask }
                } else if surface.filters.layer.mask != nil {
                    surface.filters.layer.mask = nil
                }
                if surface.filters.layer.cornerRadius != 0 { surface.filters.layer.cornerRadius = 0 }
            }
            if let item = leaving[section.id] { placeLeaving(item, section.id, surface) }
            if leaving[section.id] == nil {
                // PTLab 3.5 (the owner's frames: the edge's lower end grew and shrank as the
                // subscription opened, and once ran over a server's card): a card cut flat at the
                // moving bottom covered the card's rounded corner and the edge's end on some frames
                // and not on others. Cut 8 pt above it — the room under the last card at rest
                // (3 + 5), so the open list is unchanged — the corner and the edge's end are
                // never under a card.
                surface.showRows(from: section.standalone ? 0 : rowsTop(section), to: section.standalone ? height : height - Self.bottomRoom,
                                 clipped: !section.standalone && !holdsRow(section.id))
            }
            y += height + Self.gap
            // PTLab 2.86: a closing that has landed bounces the list below it a few points (the
            // cards only, PTLab 3.35: the list's length has no part in it).
            if let spring = springs[section.id], spring.landed {
                let bounce = Trial.closeSpring.bounce
                knock += max(-bounce, min(bounce * 0.7, spring.value * bounce * 18))
            }
        }
        // PTLab 3.35: as long as it will be once they are open, from the first frame: a flick made
        // meanwhile goes on through the servers.
        let size = CGSize(width: bounds.width, height: lengthened(max(0, y - Self.gap) + ahead + 24))
        if contentSize != size { contentSize = size }
        // A closing subscription near the end pulls the list back with it.
        let maxOffset = max(-adjustedContentInset.top, contentSize.height + adjustedContentInset.bottom - bounds.height)
        if !isDragging, !isDecelerating {
            for (id, pull) in pulls {
                let value = max(0, min(1, springs[id]?.value ?? 0))
                // Several closing at once: back only, never down again.
                let y = pull.end + (pull.start - pull.end) * value
                if y < contentOffset.y { contentOffset.y = y }
            }
        }
        if contentOffset.y > maxOffset, !isDragging { contentOffset.y = maxOffset }
        placeRows()
        followFinger()
    }

    private func onPixel(_ value: CGFloat) -> CGFloat {
        let pixel = window?.screen.scale ?? UIScreen.main.scale
        return (value * pixel).rounded() / pixel
    }

    /// PTLab 2.80: what a server card does as the moving edge uncovers it — it fades in and
    /// comes down the last few points, a touch smaller until in place.
    private static func settle(_ view: UIView, shown: CGFloat, over distance: CGFloat) {
        let t = max(0, min(1, shown / max(1, distance)))
        let eased = t * t * (3 - 2 * t)
        if view.alpha != eased { view.alpha = eased }
        // On the content (the sublayers), not the view: the list sets these views' frames.
        let scale = 0.98 + 0.02 * eased
        let transform = eased < 1 ? CATransform3DScale(CATransform3DMakeTranslation(0, -8 * (1 - eased), 0), scale, scale, 1) : CATransform3DIdentity
        if !CATransform3DEqualToTransform(view.layer.sublayerTransform, transform) {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            view.layer.sublayerTransform = transform
            CATransaction.commit()
        }
    }

    /// Creates, reuses and positions the server rows that are on screen.
    private func placeRows() {
        let visible = CGRect(x: 0, y: contentOffset.y - Self.beyond, width: bounds.width, height: bounds.height + 2 * Self.beyond)
        var used = Set<String>()
        for section in sections {
            guard let surface = surfaces[section.id] else { continue }
            let frame = surface.frame
            guard frame.intersects(visible) else { continue }
            let width = frame.width
            if section.standalone {
                guard let node = section.nodes.first else { continue }
                let row = rowView(section.id, node, in: surface, used: &used, plain: true)
                row.frame = CGRect(x: 0, y: 0, width: width, height: Self.headerHeight)
                row.contentHeight = Self.headerHeight
                row.cardInset = 0
                row.alpha = 1
                row.front.transform = .identity
                continue
            }
            let revealed = frame.height - section.head
            guard revealed > 0.5, leaving[section.id] == nil else { continue }
            let top0 = rowsTop(section)
            let firstTop = visible.minY - frame.minY - top0
            let lastBottom = min(visible.maxY - frame.minY, frame.height) - top0
            let first = max(0, Int(floor(firstTop / Self.rowPitch)))
            let last = min(section.nodes.count - 1, Int(ceil(lastBottom / Self.rowPitch)))
            guard first <= last else { continue }
            for index in first ... last {
                let top = top0 + 3 + CGFloat(index) * Self.rowPitch
                guard top < frame.height else { break }
                if isCarried(section.id, section.nodes[index]) { continue }
                let row = rowView(section.id, section.nodes[index], in: surface, used: &used, plain: false)
                row.contentHeight = Self.rowHeight
                // 3.1.2: the row spans the container and the card sits inset in it, so
                // a card moving aside slides under the container's edge. Always at its full
                // height: the surface cuts it at the moving edge (`SurfaceView.body`).
                row.cardInset = Self.rowInset
                let rowFrame = CGRect(x: 0, y: top, width: width, height: Self.rowHeight)
                if row.frame != rowFrame { row.frame = rowFrame }
                // On its way down from the finger's hand, it still has its own size.
                if row === risen { continue }
                // A card being uncovered settles into place: it fades in and comes
                // down the last few points as the edge passes it.
                let shown = max(0, min(1, (frame.height - top) / (Self.rowHeight + Self.tail + 3)))
                let eased = shown * shown * (3 - 2 * shown)
                if row.alpha != eased { row.alpha = eased }
                let transform = eased < 1 ? CGAffineTransform(translationX: 0, y: -8 * (1 - eased)).scaledBy(x: 0.98 + 0.02 * eased, y: 0.98 + 0.02 * eased) : .identity
                if row.front.transform != transform { row.front.transform = transform }
            }
        }
        // What the finger holds, or has just let go, stays, wherever its own place is.
        if let row = risen as? ServerRowView { used.insert(Self.key(row.key.subscription, row.key.node)) }
        for (key, row) in rows where !used.contains(key) {
            recycle(row)
            rows[key] = nil
        }
    }

    private func rowView(_ subscription: Int64, _ node: String, in surface: SurfaceView, used: inout Set<String>, plain: Bool) -> ServerRowView {
        let key = Self.key(subscription, node)
        used.insert(key)
        if let row = rows[key] {
            if row.superview !== surface.body { surface.body.addSubview(row) }
            if !row.isDrawn, window != nil { row.isDrawn = true }
            return row
        }
        // The one that showed this very server last, if it waits: its texts are drawn already.
        let row: ServerRowView
        if let index = waiting(subscription, node) {
            row = pool.remove(at: index)
        } else {
            row = spareRow(for: subscription)
        }
        // PTLab 3.34 (the owner's video: closing subscriptions, a frame came late each time a server
        // came into view): nothing has changed since it was filled for this server — it is shown as it is.
        let known = row.key.subscription == subscription && row.key.node == node && row.edition == edition && row.plain == plain
        row.bind(subscription, node)
        if !known { row.plain = plain }
        // A lone server has no card of its own: the surface gives way instead.
        if plain {
            row.onSlide = { [weak surface] offset in surface?.setPull(-offset) }
        } else {
            row.onSlide = nil
        }
        row.close(animated: false)
        if known { row.wantPlate() } else { fill(row, subscription, node) }
        if row.superview !== surface.body { surface.body.addSubview(row) }
        row.alpha = 1
        row.isHidden = false
        if window != nil { row.isDrawn = true }
        rows[key] = row
        lookAhead()
        return row
    }

    private func fill(_ row: ServerRowView, _ subscription: Int64, _ node: String) {
        #if LAB
        motion.filled += 1
        #endif
        configureRow?(row, subscription, node)
        row.actions = actionsForRow?(subscription, node) ?? []
        row.edition = edition
    }

    /// A row for a server that none of them shows.
    ///
    /// PTLab 3.35 (the owner's video: subscriptions opened and closed one after another still caught
    /// now and then): the longest unused was taken, and in such a run that was one made ready for
    /// another subscription. It was filled in the middle of the motion, and so was one for its own
    /// server a moment later. Those made ready are left alone now, unless they are of the
    /// very subscription the list is being scrolled through: it has gone past them.
    private func spareRow(for subscription: Int64) -> ServerRowView {
        let index = pool.firstIndex { !isKept($0) } ?? pool.firstIndex { $0.key.subscription == subscription }
        return index.map { pool.remove(at: $0) } ?? makeRow()
    }

    private func isKept(_ row: ServerRowView) -> Bool {
        row.edition == edition && kept.contains(Self.key(row.key.subscription, row.key.node))
    }

    /// The servers a row waits ready for (`prepareNext`).
    private var kept = Set<String>()

    /// The place in the pool of the row that showed this server last.
    private func waiting(_ subscription: Int64, _ node: String) -> Int? {
        pool.lastIndex { $0.key.subscription == subscription && $0.key.node == node }
    }

    // MARK: Ahead

    /// PTLab 3.34 (the owner's video: closing subscriptions one after another, something jerked
    /// now and then): a frame came one refresh late where a server came into view (it was filled there
    /// and then), a quarter of a second after that (its swipe's buttons were built) and while the tags folded
    /// (laid out on every frame). What can be done ahead is done here, once nothing has moved for a moment, a
    /// piece per turn of the run loop: the buttons of the rows in view, the tags and the descriptions
    /// of the closed subscriptions, the servers likely to come into view next.
    ///
    /// The first of it was PTLab 3.3's (the owner's video: a big subscription, tapped the first time after
    /// the panel opened, stood still for about a third of a second before it moved — longer
    /// right after launch): the first open built everything at once, and emoji and flags are slow to
    /// draw the first time.
    ///
    /// PTLab 3.38 (the owner: once the outline has run round, the interface lags a little, the connect button on Home
    /// most of all): all the rows kept ready were filled, laid out and drawn again after it, one every few
    /// hundredths, while the panel was on its way down. Those that show the same are left as they are; nothing is done
    /// while the accent runs round a subscription, nor once the panel goes.
    private func lookAhead(after pause: CFTimeInterval = 0.2) {
        calm = max(calm, CACurrentMediaTime() + pause)
        pieces = 0
        beginLooking()
    }

    /// The panel is on the screen: from here on, and now at once.
    func prewarm() {
        guard bounds.width > 0 else { return }
        up = true
        leaves = false
        calm = 0
        pieces = 0
        beginLooking()
    }

    /// The panel goes.
    ///
    /// PTLab 3.39 (the owner's log: each time it closed, the connect button stood still for 20 ms): the rows that wait out
    /// of sight go ahead of it, a few at a time. What is left as the sheet is gone, iOS takes out all at once.
    func rest() {
        leaves = true
        guard !clearing else { return }
        clearing = true
        clear()
    }

    private var clearing = false

    private func clear() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.008) { [weak self] in
            guard let self else { return }
            let end = CACurrentMediaTime() + 0.0015
            repeat {
                guard self.leaves, self.window != nil else {
                    self.clearing = false
                    return
                }
                if let row = self.pool.last(where: { $0.superview != nil }) {
                    row.removeFromSuperview()
                } else if let closed = self.surfaces.first(where: { $1.isFurnished && !self.isOpen($0) && self.springs[$0]?.isSettled != false }) {
                    closed.value.furnish(false)
                } else if !self.rows.values.contains(where: { $0.putAway() }), !self.surfaces.values.contains(where: { $0.header.putAway() }) {
                    self.clearing = false
                    return
                }
            } while CACurrentMediaTime() < end
            self.clear()
        }
    }

    /// The panel is away, to come back as it opens: nothing of it is on its way anywhere any more.
    func settle() {
        leaves = true
        dropLift(animated: false)
        settleRisen()
        openSwipe?.close(animated: false)
        openSwipe = nil
        if let link {
            link.invalidate()
            self.link = nil
            #if LAB
            motion.end()
            #endif
        }
        for (id, spring) in springs { springs[id] = DisclosureSpring(spring.target) }
        travel = [:]
        pulls = [:]
        for id in Array(leaving.keys) { endLeaving(id) }
        if let id = passage?.subscription {
            surfaces[id]?.endFlowUnseen()
            // It had not set off yet.
            if passage != nil {
                surfaces[id]?.setLive(true, .atOnce)
                flowEnded(id)
            }
        }
        layoutList()
    }

    /// So many rows the list has as it is first filled.
    private static let first = 16
    private var stocked = false

    /// PTLab 3.39: before it is first filled, what that takes, a piece at a time; false: all of it is there.
    func stock(_ subscriptions: [Int64]) -> Bool {
        if pool.count < Self.first {
            pool.append(makeRow())
        } else if let id = subscriptions.first(where: { surfaces[$0] == nil }) {
            addSurface(id)
        } else {
            return false
        }
        return true
    }

    /// PTLab 3.39: the panel is away and Home is at rest: a piece of what the panel, once up, would see to
    /// itself (`lookAhead`). False: there is nothing left to do.
    func prepareAway() -> Bool {
        guard window == nil, bounds.width > 0 else { return false }
        return prepareSome() != .none
    }

    /// Those of the rows that stand nowhere (`DrawnAhead.undo`).
    func giveUpPictures() {
        for row in pool {
            if row.superview == nil { DrawnAhead.undo(row) }
            row.isDrawn = false
            row.edition = -1
        }
        for surface in surfaces.values where !surface.isFurnished {
            surface.filters.drawAnew(gone: true)
            surface.note.text = nil
        }
    }

    /// The theme has changed: the rows that stand nowhere do not hear of it.
    func drawAnew() {
        for row in pool { row.isDrawn = false }
        for surface in surfaces.values { surface.filters.drawAnew(gone: false) }
    }

    /// It is gone, and does not come back.
    ///
    /// PTLab 3.38 (the owner: once the outline has run round, the interface lags a little, the connect button on Home
    /// most of all): all the rows were given back at once as the panel was away, some two thousand views, and Home stood
    /// still for as long as that took. They go one by one now (`Leftovers`).
    func leave() {
        rest()
        for id in Array(leaving.keys) { endLeaving(id) }
        // Taken from the end: the rows before what they stand in.
        Leftovers.add(Array(surfaces.values) + pool + Array(rows.values))
        pool = []
        rows = [:]
    }

    #if LAB
    /// For `LabFilm`: the accent is on its way round a subscription.
    var flows: Bool { passage != nil }
    func labHead(_ id: Int64) -> SwipeRow? { surfaces[id]?.header }
    /// It takes the list along, as a finger would.
    var labScrolls = false
    #endif

    private var up = false
    private var leaves = false
    /// Nothing is prepared before this moment: something has just moved, or changed.
    private var calm: CFTimeInterval = 0
    private var looking = false
    /// Done since then. There are some dozens of them at most: it never goes on and on.
    private var pieces = 0

    private var isMoving: Bool {
        #if LAB
        if labScrolls { return true }
        #endif
        return link != nil || passage != nil || lift != nil || risen != nil || isTracking || isDragging || isDecelerating || openSwipe?.isMoving == true
    }

    private func beginLooking() {
        guard up, !leaves, !looking else { return }
        looking = true
        look(after: calm - CACurrentMediaTime())
    }

    private func look(after time: CFTimeInterval) {
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0.012, time)) { [weak self] in
            guard let self else { return }
            let now = CACurrentMediaTime(), wait = self.calm - now
            if self.window == nil || self.leaves {
                self.looking = false
            } else if wait > 0 || self.isMoving {
                self.look(after: max(0.05, wait))
            } else {
                if self.prepareSome() == .none || self.pieces >= 400 { self.looking = false } else { self.look(after: 0) }
            }
        }
    }

    /// One piece, or, of what takes next to no time, as much as goes unnoticed.
    private func prepareSome() -> Piece {
        let start = CACurrentMediaTime()
        var piece = Piece.light
        while piece == .light, CACurrentMediaTime() - start < 0.0015 {
            piece = prepareNext()
            pieces += 1
        }
        return piece
    }

    /// What there was to do: nothing any more; something nobody has to draw; or some work.
    private enum Piece { case none, light, work }

    /// A row that is filled and laid out, and is still to be drawn: the next piece.
    private weak var undrawn: ServerRowView?

    /// One piece.
    private func prepareNext() -> Piece {
        let width = bounds.width - 2 * Self.margin
        if let row = undrawn {
            undrawn = nil
            if pool.contains(where: { $0 === row }) {
                row.isDrawn = true
                row.drawNow()
                return .work
            }
        }
        // The swipes' buttons of what is on the screen: the screen draws them once, unseen.
        let away = window == nil
        if !away, let row = rows.values.first(where: { $0.wantsPlate }) {
            row.preparePlate()
            return .work
        }
        if !away, let surface = surfaces.values.first(where: { $0.header.wantsPlate }) {
            surface.header.preparePlate()
            return .work
        }
        // PTLab 3.9 (the owner's video: an open subscription's description jumped once as the
        // panel came up): an open one is laid out already — it is left alone; the note is
        // sized as the layout sizes it.
        for section in sections where !section.standalone && !isOpen(section.id) {
            guard let surface = surfaces[section.id] else { continue }
            // In the colours of the place they are to be seen in.
            if !section.tags.isEmpty, !surface.filters.isDrawn || !surface.filters.shows(tags: section.tags, selected: section.selected) {
                surface.furnish(true)
                surface.filters.show(tags: section.tags, selected: section.selected)
                surface.filters.frame.size = CGSize(width: width, height: 0)
                surface.filters.drawNow()
                surface.filters.isDrawn = true
                return .work
            }
            if section.hasNote, surface.note.text != section.note {
                surface.furnish(true)
                surface.note.text = section.note
                surface.note.frame = CGRect(x: 0, y: 0, width: width - 2 * Self.noteInset, height: max(1, noteHeight(section) - Self.noteRoom))
                surface.noteClip.frame.size.height = 0
                surface.noteClip.drawNow()
                return .work
            }
            if surface.isFurnished == away, !section.tags.isEmpty || section.hasNote {
                surface.furnish(!away)
                return .work
            }
        }
        if away, surfaces.values.contains(where: { $0.header.putAway() }) || rows.values.contains(where: { $0.putAway() }) || pool.contains(where: { $0.putAway() }) {
            return .light
        }
        let servers = expected()
        kept = Set(servers.map { Self.key($0.section.id, $0.node) })
        // PTLab 3.39 (the owner's log: each time the panel opened, the connect button stood still for a tenth of a second):
        // as a sheet comes, iOS goes over every view of it, and nine tenths of ours were rows that waited, hidden. While the
        // panel is away they wait by themselves, drawn. Once it is up they take their places one by one, hidden still: put in
        // while a subscription opens, each would take a third of a frame.
        if away, let row = pool.first(where: { $0.superview != nil && isKept($0) }) {
            row.removeFromSuperview()
            return .work
        }
        guard let next = servers.first(where: { !isReady($0) }), let surface = surfaces[next.section.id] else {
            guard away, let row = pool.first(where: { $0.superview != nil }) else { return .none }
            row.removeFromSuperview()
            return .work
        }
        let id = next.section.id
        // It has only its place to take.
        if !away, let index = waiting(id, next.node), pool[index].edition == edition, pool[index].isDrawn {
            surface.body.addSubview(pool[index])
            return .light
        }
        // The row that showed it last; else one of those not expected themselves: best of all, one that stands there already.
        func free(_ row: ServerRowView) -> Bool { !kept.contains(Self.key(row.key.subscription, row.key.node)) }
        let row: ServerRowView
        if let index = waiting(id, next.node) ?? pool.firstIndex(where: { free($0) && $0.superview === surface.body }) ?? pool.firstIndex(where: free) {
            row = pool.remove(at: index)
        } else {
            row = makeRow()
        }
        let face = row.isDrawn && row.key == (id, next.node) ? row.face : nil
        row.bind(id, next.node)
        if row.plain { row.plain = false }
        row.close(animated: false)
        fill(row, id, next.node)
        // In its very place: under the closed subscription's edge, or off the screen.
        row.contentHeight = Self.rowHeight
        row.cardInset = Self.rowInset
        row.frame = CGRect(x: 0, y: rowsTop(next.section) + 3 + CGFloat(next.index) * Self.rowPitch, width: width, height: Self.rowHeight)
        row.isHidden = true
        row.alpha = 0
        pool.append(row)
        // Nothing of it has changed: it was laid out and drawn as it is.
        let same = face != nil && face == row.face
        if same, away { return .light }
        // In the colours of the place it is drawn in as well.
        if row.superview !== surface.body { surface.body.addSubview(row) }
        if same { return .light }
        row.layoutIfNeeded()
        undrawn = row
        return .work
    }

    /// A server that a subscription opening or closing, or a scroll, may bring into view.
    private struct Expected {
        let section: Section
        let index: Int
        var node: String { section.nodes[index] }
    }

    private func isReady(_ server: Expected) -> Bool {
        if rows[Self.key(server.section.id, server.node)] != nil { return true }
        guard let index = waiting(server.section.id, server.node) else { return false }
        return pool[index].edition == edition && (window == nil || pool[index].superview != nil)
    }

    private func expected() -> [Expected] {
        let subscriptions = sections.filter { !$0.standalone }
        var servers: [Expected] = []
        // Past what is laid out already (`placeRows`): more below, where a closing brings them in from.
        for section in subscriptions where isOpen(section.id) {
            guard let surface = surfaces[section.id] else { continue }
            let top = surface.frame.minY + rowsTop(section)
            let first = Int(floor((contentOffset.y - Self.beyond - top) / Self.rowPitch))
            let last = Int(ceil((contentOffset.y + bounds.height + Self.beyond - top) / Self.rowPitch))
            let near = Array(last + 1 ... last + 8) + (first - 4 ..< first).reversed()
            servers += near.filter(section.nodes.indices.contains).map { Expected(section: section, index: $0) }
        }
        // The first servers of each subscription: opened, or moving up as the ones over it close,
        // it shows a screen of them. PTLab 3.35: all that such a screen takes — five of each ran out
        // in the middle of a run of openings and closings, which leaves no time to make more. Of
        // many subscriptions, fewer each; what a short one has no use for goes to the others.
        let screen = Int(ceil((bounds.height - adjustedContentInset.top - Self.headerHeight + Self.beyond) / Self.rowPitch))
        var each = 4
        while each < screen, subscriptions.reduce(0, { $0 + min($1.nodes.count, each + 1) }) <= Self.most { each += 1 }
        let order = subscriptions.filter { isOpen($0.id) } + subscriptions.filter { !isOpen($0.id) }
        servers += (0 ..< each).flatMap { index in order.filter { index < $0.nodes.count }.map { Expected(section: $0, index: index) } }.prefix(Self.most)
        return servers
    }

    /// So many first servers are kept ready, all subscriptions together.
    private static let most = 60

    private func makeRow() -> ServerRowView {
        let row = ServerRowView()
        row.onPlateWanted = { [weak self] in self?.beginLooking() }
        row.card.onTap = { [weak self, weak row] in
            guard let self, let row else { return }
            if self.closeSwipe() { return }
            self.onSelect?(row.key.subscription, row.key.node)
        }
        row.pingButton.onTap = { [weak self, weak row] in
            guard let self, let row else { return }
            if self.closeSwipe() { return }
            self.onPing?(row.key.subscription, row.key.node)
        }
        row.onOpen = { [weak self] row in self?.swipeStarted(row) }
        row.onPin = { [weak self, weak row] in
            guard let self, let row else { return }
            self.onPin?(row.key.subscription, row.key.node)
        }
        row.onGrip = { [weak self, weak row] press in
            guard let self, let row else { return }
            // A lone server is its subscription: it moves among the subscriptions.
            let alone = self.sections.first { $0.id == row.key.subscription }?.standalone == true
            self.gripped(press, subscription: row.key.subscription, node: alone ? nil : row.key.node)
        }
        return row
    }

    // MARK: Order (PTLab 3.27)

    /// What the finger carries.
    ///
    /// PTLab 3.30 (the owner: carrying subscriptions looked like 60 Hz; an open one lost the
    /// round bottom of its edge while it was carried, and it came back at once when let go):
    /// the list's own view is carried, not a picture of it — an open subscription folds in the
    /// hand as it always does, with its corners and its edge. The finger's touches only say
    /// where it is; everything is moved once per frame, at 120 Hz.
    private struct Lift {
        let subscription: Int64
        /// nil: the subscription itself (or a lone server, which is its subscription).
        let node: String?
        /// The finger's distance from the top of what it carries.
        let grab: CGFloat
        /// The order shown is not the stored one yet; it is written when it is let go.
        var moved = false
    }

    private var lift: Lift?
    private var liftLink: CADisplayLink?
    /// The finger's height on the visible list (not the content): what the list scrolls by.
    private var liftScreenY: CGFloat = 0
    /// What the list was given while the finger carried something.
    private var awaited: (sections: [Section], open: Set<Int64>)?
    /// The view in the finger's hand, or on its way down from it: over the others, a touch larger.
    private weak var risen: UIView?
    /// How far it has risen, 0…100.
    private lazy var rise = SpringDriver { [weak self] value in
        (self?.risen as? SurfaceView)?.setCarried(value / 100)
        (self?.risen as? ServerRowView)?.setCarried(value / 100)
    }

    /// Whether this is what the finger carries: a subscription, or a server.
    private func isCarried(_ subscription: Int64, _ node: String? = nil) -> Bool {
        guard let lift else { return false }
        return lift.subscription == subscription && lift.node == node
    }

    private func gripped(_ press: UILongPressGestureRecognizer, subscription: Int64, node: String?) {
        switch press.state {
        case .began:
            guard ordering, lift == nil, let surface = surfaces[subscription] else { return }
            var view: UIView = surface
            if let node {
                guard let row = rows[Self.key(subscription, node)] else { return }
                view = row
            }
            closeSwipe()
            // The list stops where it is while the finger carries a row.
            panGestureRecognizer.isEnabled = false
            panGestureRecognizer.isEnabled = true
            // Taken from where it shows: it may still be gliding from the last move.
            func shown(_ view: UIView) -> CGFloat { view.layer.presentation()?.frame.minY ?? view.frame.minY }
            let top = node == nil ? shown(surface) : shown(surface) + shown(view)
            let finger = press.location(in: self).y
            liftScreenY = finger - contentOffset.y
            raise(view)
            lift = Lift(subscription: subscription, node: node, grab: finger - top)
            if node == nil, isOpen(subscription) {
                // An open subscription folds as it is lifted: its head is what moves (and the
                // list does not go back to it: the finger has it).
                onToggle?(subscription)
                pulls[subscription] = nil
            } else {
                Haptics.item()
            }
            followFinger()
            let link = CADisplayLink(target: self, selector: #selector(liftTick(_:)))
            if #available(iOS 15.0, *) {
                link.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
            }
            link.add(to: .main, forMode: .common)
            liftLink = link
        case .changed:
            guard lift != nil else { return }
            liftScreenY = press.location(in: self).y - contentOffset.y
        default:
            dropLift(animated: true)
        }
    }

    /// Every frame while something is carried: the list scrolls near its ends, the view
    /// follows the finger, the others make room.
    @objc private func liftTick(_ link: CADisplayLink) {
        guard lift != nil else { return }
        scrollUnderLift(for: CGFloat(link.targetTimestamp - link.timestamp))
        followFinger()
        makeRoom()
    }

    /// Near the top or the bottom of the list, it scrolls under the carried row.
    private func scrollUnderLift(for time: CGFloat) {
        let edge: CGFloat = 90
        let height = bounds.height
        var speed: CGFloat = 0
        if liftScreenY < edge { speed = -900 * min(1, (edge - liftScreenY) / edge) }
        if liftScreenY > height - edge { speed = 900 * min(1, (liftScreenY - (height - edge)) / edge) }
        guard speed != 0 else { return }
        let low = -adjustedContentInset.top
        let high = max(low, contentSize.height + adjustedContentInset.bottom - height)
        let y = min(high, max(low, contentOffset.y + speed * time))
        guard abs(y - contentOffset.y) > 0.01 else { return }
        // The finger scrolls the list now, not a subscription still folding.
        pulls = [:]
        contentOffset.y = y
    }

    /// The top of what the finger carries, in the list.
    private func carriedTop(_ lift: Lift) -> CGFloat { onPixel(contentOffset.y + liftScreenY - lift.grab) }

    private func followFinger() {
        guard let lift, let surface = surfaces[lift.subscription] else { return }
        let top = carriedTop(lift)
        if let node = lift.node {
            guard let row = rows[Self.key(lift.subscription, node)] else { return }
            let frame = CGRect(x: 0, y: top - surface.frame.minY, width: surface.bounds.width, height: Self.rowHeight)
            if row.frame != frame { row.frame = frame }
        } else if surface.frame.minY != top {
            surface.frame.origin.y = top
        }
    }

    /// The place the finger has brought it to; the others step aside when it changes.
    private func makeRoom() {
        guard let lift else { return }
        let top = carriedTop(lift)
        if let node = lift.node {
            guard let index = sections.firstIndex(where: { $0.id == lift.subscription }), let surface = surfaces[lift.subscription],
                  let from = sections[index].nodes.firstIndex(of: node) else { return }
            let first = surface.frame.minY + rowsTop(sections[index]) + 3
            let away = top - (first + CGFloat(from) * Self.rowPitch)
            // A little past the half-way point, so a finger resting there does not go to and fro.
            guard abs(away) > Self.rowPitch / 2 + 3 else { return }
            var others = sections[index].nodes
            others.remove(at: from)
            var place = min(others.count, max(0, from + Int((away / Self.rowPitch).rounded())))
            let pinned = others.prefix { isPinned?(lift.subscription, $0) == true }.count
            place = isPinned?(lift.subscription, node) == true ? min(place, pinned) : max(place, pinned)
            guard place != from else { return }
            others.insert(node, at: place)
            var next = sections
            next[index].nodes = others
            step(to: next)
        } else {
            guard let from = sections.firstIndex(where: { $0.id == lift.subscription }) else { return }
            var others = sections
            let carried = others.remove(at: from)
            let bottom = top + carried.head
            // The middle of a neighbour's head: it gives way once the card's edge is past it.
            func middle(_ section: Section) -> CGFloat { (surfaces[section.id]?.frame.minY ?? 0) + section.head / 2 }
            var place = from
            while place < others.count, bottom > middle(others[place]) { place += 1 }
            if place == from {
                while place > 0, top < middle(others[place - 1]) { place -= 1 }
            }
            guard place != from else { return }
            let pinned = others.prefix { isPinned?($0.id, nil) == true }.count
            place = isPinned?(carried.id, nil) == true ? min(place, pinned) : max(place, pinned)
            guard place != from else { return }
            others.insert(carried, at: place)
            step(to: others)
        }
    }

    /// The same content in another order while the finger holds one of it: only places change —
    /// nothing is filled again — and every view glides from where it is.
    private func step(to next: [Section]) {
        lift?.moved = true
        let oldSurfaces = surfaces.mapValues(\.frame.minY)
        let oldRows = rows.mapValues(\.frame.minY)
        sections = next
        layoutList()
        for (id, y) in oldSurfaces where !isCarried(id) {
            if let surface = surfaces[id] { Self.glide(surface, by: y - surface.frame.minY) }
        }
        for (key, y) in oldRows {
            guard let row = rows[key], row !== risen else { continue }
            Self.glide(row, by: y - row.frame.minY)
        }
        Haptics.selection()
    }

    /// The view is in its new place already; it is shown coming to it from `distance` away. Added
    /// to whatever glide is still under way, so a second step carries on at the first one's speed.
    private static func glide(_ view: UIView, by distance: CGFloat) {
        guard abs(distance) > 0.5, !UIAccessibility.isReduceMotionEnabled else { return }
        let omega = 2 * CGFloat.pi / 0.32
        let spring = CASpringAnimation(keyPath: "position.y")
        spring.mass = 1
        spring.stiffness = omega * omega
        spring.damping = 2 * omega
        spring.isAdditive = true
        spring.fromValue = distance
        spring.toValue = 0
        spring.duration = spring.settlingDuration
        if #available(iOS 15.0, *) {
            spring.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
        }
        view.layer.add(spring, forKey: nil)
    }

    /// Lets go: the view goes down to its place, the order is told once.
    private func dropLift(animated: Bool) {
        guard let current = lift else { return }
        liftLink?.invalidate()
        liftLink = nil
        let animated = animated && window != nil
        let view = risen
        let from = view?.frame.minY ?? 0
        lift = nil
        layoutList()
        let section = sections.first { $0.id == current.subscription }
        if let node = current.node, let section, let place = section.nodes.firstIndex(of: node) {
            // Its place may be past what is laid out: it goes there all the same.
            view?.frame.origin.y = rowsTop(section) + 3 + CGFloat(place) * Self.rowPitch
        }
        if animated, let view {
            Self.glide(view, by: from - view.frame.minY)
            lower()
            Haptics.tap()
        } else {
            settleRisen()
        }
        if current.moved {
            // The list shows this order already; what it was given meanwhile had the old one.
            awaited = nil
            if current.node == nil {
                onMoveSubscriptions?(sections.map(\.id))
            } else if let section {
                onMoveServers?(section.id, section.nodes)
            }
        } else if awaited != nil {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                guard let self, let late = self.awaited else { return }
                self.set(late.sections, open: late.open)
            }
        }
    }

    /// Up into the hand, over everything else.
    private func raise(_ view: UIView) {
        let from = view === risen ? rise.value : 0
        if view !== risen { settleRisen() }
        view.layer.removeAllAnimations()
        risen = view
        view.layer.zPosition = 10
        // A server comes out over the next subscription too, past its own one's edges.
        if let row = view as? ServerRowView, let surface = surfaces[row.key.subscription] {
            surface.layer.zPosition = 10
            surface.body.clipsToBounds = false
        }
        rise.run(from: from, to: 100, feel: .snappy)
    }

    private func lower() {
        rise.run(from: rise.value, to: 0, feel: .smooth) { [weak self] in self?.settleRisen() }
    }

    /// Down at once, among the others again.
    private func settleRisen() {
        rise.stop()
        guard let view = risen else { return }
        risen = nil
        (view as? SurfaceView)?.setCarried(0)
        (view as? ServerRowView)?.setCarried(0)
        view.layer.zPosition = 0
        if let row = view as? ServerRowView, let surface = surfaces[row.key.subscription] {
            surface.layer.zPosition = 0
            surface.body.clipsToBounds = true
        }
    }

    /// The server in the finger's hand, or on its way down from it, is this subscription's.
    private func holdsRow(_ id: Int64) -> Bool { (risen as? ServerRowView)?.key.subscription == id }

    private func recycle(_ row: ServerRowView) {
        // 3.3 beta 4: a row taken mid-glide must not carry the glide to its next server.
        if row === risen { settleRisen() }
        row.layer.removeAllAnimations()
        // Nor the cover its name was coming out from (`OrderFan`).
        if row.name.layer.mask != nil { row.name.layer.mask = nil }
        // PTLab 3.32: it stays where it is, hidden: taken out of the list and put back in, a
        // dozen rows took a few milliseconds of the frame a subscription landed or opened in.
        // Clear as well: a hold menu that hid it (`HoldMenuView.hiddenRow`) shows it again later.
        row.isHidden = true
        row.alpha = 0
        row.close(animated: false)
        row.onSlide = nil
        row.transform = .identity
        row.layer.zPosition = 0
        row.front.transform = .identity
        if row.isTesting {
            row.isTesting = false
            row.edition = -1
        }
        if openSwipe === row { openSwipe = nil }
        pool.append(row)
    }

    // MARK: Interaction

    private func tappedHeader(_ id: Int64) {
        if closeSwipe() { return }
        onToggle?(id)
    }

    private func swipeStarted(_ row: SwipeRow) {
        if let open = openSwipe, open !== row { open.close(animated: true) }
        openSwipe = row
    }

    /// Closes an open swipe; true when there was one (the tap only closes it).
    @discardableResult
    func closeSwipe() -> Bool {
        guard let open = openSwipe, open.isOpen else { return false }
        open.close(animated: true)
        openSwipe = nil
        return true
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        closeSwipe()
        super.touchesBegan(touches, with: event)
    }

    @objc private func held(_ gesture: UILongPressGestureRecognizer) {
        guard gesture.state == .began else { return }
        let point = gesture.location(in: self)
        for section in sections {
            guard let surface = surfaces[section.id], surface.frame.contains(point) else { continue }
            let local = convert(point, to: surface)
            let head = section.standalone ? CGRect(x: 0, y: 0, width: surface.bounds.width, height: Self.headerHeight) : headRect(section.id)
            if section.standalone, let node = section.nodes.first, let row = rows[Self.key(section.id, node)] {
                Haptics.holdServer()
                row.setHeld(true)
                onHold?(section.id, node, point, (view: surface as UIView, rect: head, lift: head)) { [weak row] in row?.setHeld(false) }
            } else if local.y < head.maxY {
                // 3.5.14 (the owner): as in 3.5 beta 1–4 — the rest of the sheet
                // dims and the subscription stays bright above it, the whole card,
                // open with its servers or closed (3.5–3.5.13 darkened the card itself).
                // Only the part on screen, below the sheet's bar, is lifted.
                let visible = convert(bounds.inset(by: UIEdgeInsets(top: max(0, contentInset.top - 6), left: 0, bottom: 0, right: 0)), to: surface)
                var lift = surface.bounds.intersection(visible)
                if lift.isNull || lift.height < 1 { lift = head }
                // 3.5.2 (the owner: a little higher): the menu hangs under the title
                // and the provider's line, over the filters.
                var place = head
                if isOpen(section.id), !section.tags.isEmpty, surface.filters.frame.height > 1 {
                    place.size.height = max(section.head, surface.filters.frame.minY)
                }
                Haptics.holdSubscription()
                onHold?(section.id, nil, point, (view: surface as UIView, rect: place, lift: lift)) {}
            } else if let row = rows.values.first(where: { $0.superview === surface.body && $0.frame.contains(local) }) {
                Haptics.holdServer()
                row.setHeld(true)
                onHold?(section.id, row.key.node, point, (view: row.card as UIView, rect: row.card.bounds, lift: row.card.bounds)) { [weak row] in row?.setHeld(false) }
            }
            return
        }
    }
}

/// PTLab 3.38: views nobody needs any more, given back one at a time while the app goes on (`ServerListView.leave`).
private enum Leftovers {
    private static var views: [UIView] = []
    private static var going = false

    static func add(_ more: [UIView]) {
        views += more
        guard !going, !views.isEmpty else { return }
        going = true
        next(after: 0.3)
    }

    private static func next(after time: TimeInterval) {
        DispatchQueue.main.asyncAfter(deadline: .now() + time) {
            autoreleasepool { views.popLast()?.removeFromSuperview() }
            going = !views.isEmpty
            if going { next(after: 0.012) }
        }
    }
}
