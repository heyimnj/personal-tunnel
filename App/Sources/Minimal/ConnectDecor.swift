import UIKit

/// PTLab 2.69 (the owner chose 5 «Жидкость» and 8 «Блик по контуру» from the
/// mock-ups, and both together to compare): what the connect button's plate does
/// with the tunnel, under the mark. The plate and its rim stay as they are.
/// - liquid: connecting, the plate fills from below with a pale green «water» whose
///   surface sways; connected, it is full; going down, it drains away.
/// - rim: connecting, a light runs round the rim, as along glass; connected, the rim
///   turns green, quietly.
final class ConnectDecor: UIView {
    enum Look: String, CaseIterable { case plain, liquid, rim, both }

    static let key = "pt.lab.buttonLook"

    static var look: Look {
        // PTLab 2.81 (the owner): the lab runs as the release does.
        // 3.13 (the owner, after PTLab 2.72): the water and the rim light together.
        .both
    }

    /// 3.13 (the owner: the water and the light sometimes jumped the moment the tunnel came
    /// up): both run in Core Animation now, on the render server — the busy moment of the
    /// connection on the main thread no longer stalls the water (it was drawn frame by
    /// frame there). The water is a wide wave that slides sideways (its surface sways)
    /// and rises or falls on a spring.
    /// PTLab 2.75 (the owner: green water may not go with a red or dark red background):
    /// the water's colour. Red whenever the server does not answer.
    enum Water: String, CaseIterable {
        /// The accent while connecting and going down, flowing into green once up
        /// (the owner's choice, 08.12).
        case accentThenGreen
        /// The accent all the time.
        case accent
        /// A green with grey in it, quieter on coloured backgrounds.
        case muted
        /// Green, as in 3.13.
        case green
        /// Grey (the owner: «it goes with every colour»).
        case grey
    }

    static let waterKey = "pt.lab.waterColour"

    static var water: Water {
        // PTLab 2.81 (the owner): the lab runs as the release does.
        // 3.13.1 (the owner chose 1 of PTLab 2.75's colours).
        .accentThenGreen
    }

    /// The water's colour for a state.
    private static func waterColour(_ state: TunnelGlyph.Look) -> UIColor {
        if state == .failing { return .systemRed }
        switch water {
        case .green: return .systemGreen
        case .grey: return .systemGray
        case .accent: return Theme.accent
        // 3.13.1 (the owner chose 1): the accent while connecting and while going down
        // (the water drains in the accent), green only once up.
        case .accentThenGreen: return state == .on ? .systemGreen : Theme.accent
        case .muted:
            return UIColor { traits in
                var g = (r: CGFloat(0), g: CGFloat(0), b: CGFloat(0), a: CGFloat(0))
                UIColor.systemGreen.resolvedColor(with: traits).getRed(&g.r, green: &g.g, blue: &g.b, alpha: &g.a)
                let grey: CGFloat = traits.userInterfaceStyle == .dark ? 0.62 : 0.5
                return UIColor(red: g.r * 0.5 + grey * 0.5, green: g.g * 0.5 + grey * 0.5, blue: g.b * 0.5 + grey * 0.5, alpha: 1)
            }
        }
    }

    private let wave = CAShapeLayer()
    private let waterClip = CALayer()
    private let sweep = CAGradientLayer()
    private let sweepRing = CAShapeLayer()
    private let litRing = CAShapeLayer()
    /// Where the water is going, 0 empty … 1 full (above 1: the surface is out of sight).
    private var target: CGFloat = 0
    private var state: TunnelGlyph.Look = .off
    private var colour = UIColor.systemGreen
    private static let amplitude: CGFloat = 3.2

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        waterClip.masksToBounds = true
        wave.anchorPoint = .zero
        wave.isHidden = true
        waterClip.addSublayer(wave)
        layer.addSublayer(waterClip)
        sweep.type = .conic
        sweep.startPoint = CGPoint(x: 0.5, y: 0.5)
        sweep.endPoint = CGPoint(x: 0.5, y: 0)
        sweepRing.fillColor = nil
        sweepRing.strokeColor = UIColor.black.cgColor
        sweep.mask = sweepRing
        sweep.opacity = 0
        layer.addSublayer(sweep)
        litRing.fillColor = nil
        litRing.opacity = 0
        layer.addSublayer(litRing)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    private var laidSize: CGSize = .zero

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let side = min(bounds.width, bounds.height)
        waterClip.frame = bounds
        waterClip.cornerRadius = side / 2
        sweep.frame = bounds
        sweepRing.frame = bounds
        litRing.frame = bounds
        let ring = UIBezierPath(ovalIn: bounds.insetBy(dx: 1.2, dy: 1.2)).cgPath
        sweepRing.path = ring
        sweepRing.lineWidth = 2.2
        litRing.path = ring
        litRing.lineWidth = 2
        if bounds.size != laidSize {
            laidSize = bounds.size
            wave.path = Self.wavePath(width: bounds.width, height: bounds.height)
            wave.bounds = CGRect(x: 0, y: 0, width: bounds.width * 2, height: bounds.height * 1.3)
            settle()
        }
        CATransaction.commit()
    }

    /// Where the water stands once nothing moves, and whether there is any. 5.0 beta 8 (the owner: the app opened with the VPN
    /// on already, and the button had not turned green): told that it is up before the first layout, the button kept the
    /// level, but the water stayed hidden, as it was put there while the VPN seemed to be off.
    private func settle() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        wave.position = CGPoint(x: 0, y: surface(for: target))
        // On its way out it is still seen.
        wave.isHidden = target <= 0.001 && wave.animation(forKey: "rise") == nil
        CATransaction.commit()
    }

    /// One wave a width long, twice over (it slides by one width and starts again), the
    /// crests at the top of its layer, filled down below the button.
    private static func wavePath(width: CGFloat, height: CGFloat) -> CGPath {
        let path = UIBezierPath()
        let a = amplitude
        path.move(to: CGPoint(x: 0, y: height * 1.3))
        var x: CGFloat = 0
        while x <= width * 2 {
            path.addLine(to: CGPoint(x: x, y: a + sin(x / width * 2 * .pi) * a))
            x += 3
        }
        path.addLine(to: CGPoint(x: width * 2, y: height * 1.3))
        path.close()
        return path.cgPath
    }

    /// The wave layer's top for a level (its crests a little above the surface).
    private func surface(for level: CGFloat) -> CGFloat {
        bounds.height * (1 - min(1.1, level)) - Self.amplitude
    }

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        restyle()
    }

    func show(_ next: TunnelGlyph.Look, animated: Bool) {
        let look = Self.look
        state = next
        isHidden = look == .plain
        guard look != .plain else { return }
        colour = Self.waterColour(next)
        let still = !animated || UIAccessibility.isReduceMotionEnabled || window == nil
        restyle(animated: !still)
        let liquid = look == .liquid || look == .both
        let rim = look == .rim || look == .both
        // The water: rising while connecting (most of the way, then waiting), full when up.
        let level: CGFloat
        switch next {
        case .connecting: level = liquid ? 0.62 : 0
        case .on, .failing: level = liquid ? 1.08 : 0
        case .off, .stopping: level = 0
        }
        if level != target || still { moveWater(to: level, slow: next == .connecting, still: still) }
        // The light round the rim while connecting. 3.13 (the owner: it jumped from one
        // side to the other as the tunnel came up): it goes out where it is when the
        // tunnel is up — its turn is taken away only once it is out of sight.
        let running = rim && next == .connecting && !still
        if running, sweep.animation(forKey: "sweep") == nil {
            let turn = CABasicAnimation(keyPath: "transform.rotation.z")
            turn.fromValue = 0
            turn.toValue = 2 * CGFloat.pi
            turn.duration = 1.1
            turn.repeatCount = .infinity
            // PTLab 3.40: it goes on after the app has been in the background.
            turn.isRemovedOnCompletion = false
            turn.preferredFrameRateRange = .full
            sweep.add(turn, forKey: "sweep")
        }
        fade(sweep, to: running ? 1 : 0, still: still)
        if still, !running { sweep.removeAnimation(forKey: "sweep") }
        // 2.71 (the owner): no green rim once connected.
        fade(litRing, to: 0, still: still)
    }

    /// The water to `level` on a soft spring (slower on its way up while connecting),
    /// from wherever it shows now; the surface sways while it moves.
    private func moveWater(to level: CGFloat, slow: Bool, still: Bool) {
        target = level
        // Not laid out yet: it will stand where it should once it is.
        guard bounds.height > 0 else { return }
        let to = surface(for: level)
        let from = wave.presentation()?.position.y ?? wave.position.y
        if still { wave.removeAllAnimations() }
        settle()
        guard !still else { return }
        wave.isHidden = false
        let omega: CGFloat = slow ? 2.6 : 4.2
        let rise = CASpringAnimation(keyPath: "position.y")
        rise.fromValue = from
        rise.toValue = to
        rise.mass = 1
        rise.stiffness = omega * omega
        rise.damping = 2 * 0.85 * omega
        rise.duration = rise.settlingDuration
        rise.preferredFrameRateRange = .full
        let token = UUID()
        moveToken = token
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in
            // Settled out of sight (full or empty): the sway stops — nothing moves while
            // the tunnel stands. Waiting half full, it sways on (a stop would jump).
            guard let self, self.moveToken == token, self.target >= 1 || self.target <= 0.001 else { return }
            self.wave.removeAnimation(forKey: "sway")
            if self.target <= 0.001 { self.wave.isHidden = true }
        }
        wave.add(rise, forKey: "rise")
        CATransaction.commit()
        if wave.animation(forKey: "sway") == nil {
            let sway = CABasicAnimation(keyPath: "transform.translation.x")
            sway.fromValue = 0
            sway.toValue = -bounds.width
            sway.duration = 1.85
            sway.repeatCount = .infinity
            sway.isRemovedOnCompletion = false
            sway.preferredFrameRateRange = .full
            wave.add(sway, forKey: "sway")
        }
    }

    private var moveToken = UUID()

    private func fade(_ layer: CALayer, to value: Float, still: Bool) {
        guard layer.opacity != value else { return }
        if !still {
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = layer.presentation()?.opacity ?? layer.opacity
            fade.toValue = value
            fade.duration = 0.45
            fade.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            if value == 0, layer === sweep {
                CATransaction.begin()
                CATransaction.setCompletionBlock { [weak self] in
                    guard let self, self.sweep.opacity == 0 else { return }
                    self.sweep.removeAnimation(forKey: "sweep")
                }
                layer.add(fade, forKey: "fade")
                CATransaction.commit()
            } else {
                layer.add(fade, forKey: "fade")
            }
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.opacity = value
        CATransaction.commit()
    }

    private func restyle(animated: Bool = false) {
        let resolved = colour.resolvedColor(with: traitCollection)
        let fill = resolved.withAlphaComponent(traitCollection.userInterfaceStyle == .dark ? 0.26 : 0.22).cgColor
        // PTLab 2.75: a change of colour (the accent into green) flows, not jumps.
        if animated, let old = wave.presentation()?.fillColor ?? wave.fillColor, old != fill {
            let flow = CABasicAnimation(keyPath: "fillColor")
            flow.fromValue = old
            flow.toValue = fill
            flow.duration = 0.7
            flow.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            wave.add(flow, forKey: "flow")
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        wave.fillColor = fill
        // 3.13 (the owner): the light a little quieter (0.95 → 0.85).
        let light = UIColor.white
        sweep.colors = [light.withAlphaComponent(0).cgColor, light.withAlphaComponent(0).cgColor,
                        light.withAlphaComponent(0.85).cgColor, light.withAlphaComponent(0).cgColor]
        sweep.locations = [0, 0.62, 0.86, 1]
        litRing.strokeColor = resolved.cgColor
        CATransaction.commit()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        // Back on screen (another tab, the background): the water stands where it should.
        if window != nil { settle() }
    }
}

