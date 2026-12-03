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
        #if LAB
        Look(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .both
        #else
        // 3.13 (the owner, after PTLab 2.72): the water and the rim light together.
        .both
        #endif
    }

    private let water = CAShapeLayer()
    private let waterClip = CALayer()
    private let sweep = CAGradientLayer()
    private let sweepRing = CAShapeLayer()
    private let litRing = CAShapeLayer()
    private var link: CADisplayLink?
    private var lastTick: CFTimeInterval = 0
    /// The water's level, 0 empty … 1 full, and its speed (a soft spring).
    private var level: CGFloat = 0
    private var speed: CGFloat = 0
    private var target: CGFloat = 0
    /// How much the surface sways (more while it moves).
    private var sway: CGFloat = 0
    private var phase: CGFloat = 0
    private var state: TunnelGlyph.Look = .off
    private var colour = UIColor.systemGreen

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        waterClip.masksToBounds = true
        waterClip.addSublayer(water)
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

    deinit { link?.invalidate() }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let side = min(bounds.width, bounds.height)
        waterClip.frame = bounds
        waterClip.cornerRadius = side / 2
        water.frame = bounds
        sweep.frame = bounds
        sweepRing.frame = bounds
        litRing.frame = bounds
        let ring = UIBezierPath(ovalIn: bounds.insetBy(dx: 1.2, dy: 1.2)).cgPath
        sweepRing.path = ring
        sweepRing.lineWidth = 2.2
        litRing.path = ring
        litRing.lineWidth = 2
        CATransaction.commit()
        drawWater()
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
        colour = next == .failing ? .systemRed : .systemGreen
        restyle()
        let liquid = look == .liquid || look == .both
        let rim = look == .rim || look == .both
        // The water: rising while connecting (most of the way, then waiting), full when up.
        switch next {
        case .connecting: target = liquid ? 0.62 : 0
        case .on, .failing: target = liquid ? 1.08 : 0
        case .off, .stopping: target = 0
        }
        let still = !animated || UIAccessibility.isReduceMotionEnabled
        if still {
            level = target
            speed = 0
        }
        // The light round the rim while connecting; the rim lit once up.
        let running = rim && next == .connecting && !still
        if running, sweep.animation(forKey: "sweep") == nil {
            let turn = CABasicAnimation(keyPath: "transform.rotation.z")
            turn.fromValue = 0
            turn.toValue = 2 * CGFloat.pi
            turn.duration = 1.1
            turn.repeatCount = .infinity
            sweep.add(turn, forKey: "sweep")
        }
        fade(sweep, to: running ? 1 : 0, still: still)
        if !running, sweep.opacity == 0 { sweep.removeAnimation(forKey: "sweep") }
        // 2.71 (the owner): no green rim once connected.
        fade(litRing, to: 0, still: still)
        drawWater()
        if !still { start() }
    }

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

    private func restyle() {
        let resolved = colour.resolvedColor(with: traitCollection)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        water.fillColor = resolved.withAlphaComponent(traitCollection.userInterfaceStyle == .dark ? 0.26 : 0.22).cgColor
        let light = traitCollection.userInterfaceStyle == .dark ? UIColor.white : UIColor.white
        sweep.colors = [light.withAlphaComponent(0).cgColor, light.withAlphaComponent(0).cgColor,
                        light.withAlphaComponent(0.95).cgColor, light.withAlphaComponent(0).cgColor]
        sweep.locations = [0, 0.62, 0.86, 1]
        litRing.strokeColor = resolved.cgColor
        CATransaction.commit()
    }

    // MARK: The water

    private func start() {
        guard link == nil, window != nil else { return }
        let link = CADisplayLink(target: ConnectDecorTicker(self), selector: #selector(ConnectDecorTicker.tick))
        link.add(to: .main, forMode: .common)
        self.link = link
        lastTick = CACurrentMediaTime()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil {
            link?.invalidate()
            link = nil
        } else if abs(level - target) > 0.002 {
            start()
        }
    }

    fileprivate func tick() {
        let now = CACurrentMediaTime()
        let dt = CGFloat(min(0.05, max(0, now - lastTick)))
        lastTick = now
        // Rising slowly while connecting, quicker the last part and when draining.
        let omega: CGFloat = state == .connecting ? 2.6 : 4.2
        var left = dt
        while left > 0 {
            let h = min(left, 1 / 240)
            speed += (omega * omega * (target - level) - 2 * 0.85 * omega * speed) * h
            level += speed * h
            left -= h
        }
        phase += dt * 3.4
        // The surface sways while the water moves, and calms down after.
        let wanted = min(1, abs(speed) * 1.6 + (abs(target - level) > 0.01 ? 0.35 : 0))
        sway += (wanted - sway) * min(1, dt * 4)
        drawWater()
        if abs(level - target) < 0.002, abs(speed) < 0.002, sway < 0.02 {
            level = target
            sway = 0
            drawWater()
            link?.invalidate()
            link = nil
        }
    }

    private func drawWater() {
        let height = bounds.height, width = bounds.width
        guard width > 0 else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        guard level > 0.001 else {
            water.path = nil
            return
        }
        let surface = height * (1 - min(1.1, level))
        let amplitude = 4.5 * sway
        let path = UIBezierPath()
        path.move(to: CGPoint(x: 0, y: height))
        var x: CGFloat = 0
        while x <= width {
            let y = surface + sin(x / width * 2 * .pi * 1.2 + phase) * amplitude + sin(x / width * 2 * .pi * 0.6 - phase * 0.7) * amplitude * 0.5
            path.addLine(to: CGPoint(x: x, y: y))
            x += 4
        }
        path.addLine(to: CGPoint(x: width, y: height))
        path.close()
        water.path = path.cgPath
    }
}

/// The display link's target, weak to the view.
private final class ConnectDecorTicker: NSObject {
    weak var owner: ConnectDecor?
    init(_ owner: ConnectDecor) { self.owner = owner }
    @objc func tick() { owner?.tick() }
}
