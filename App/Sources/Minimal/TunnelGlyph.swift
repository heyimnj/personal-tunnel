import UIKit

/// 3.6.6 (the owner, chosen in PTLab — «1 · Туннель»): the connection button's
/// glyph. Off it is the power mark. Connecting, the ring opens into the logo's
/// arch — in every frame a true arc and a straight leg along its tangent, both
/// halves mirrored — the stroke falls in under it and is gone, and inner arches
/// come out of the depth one after another, like the lights of a tunnel.
/// Connected: the front light runs out past the arch as an echo, the second
/// takes the first place and a new one the second — the logo's stripes.
/// Stopping: the arches go back into the depth, the arch closes into the ring
/// and the stroke comes back up.
///
/// Colours, as the mark had them since 3.5 beta 4 (the owner): yellow while the
/// tunnel comes up or goes down or changes server (3.6.14 beta 1: a yellow stretch
/// running along the mark), green when it is up and the
/// server answers, red (breathing) when it does not, grey when off.
///
/// 3.6.7 (the owner: quick connect/disconnect jerked): no phase is replayed from
/// a snapshot any more. Every part — the opening of the arch, the colour, each
/// light's place and presence — is a value that springs towards its target and
/// keeps its speed, so a change of mind half way simply turns the motion round.
///
/// Drawn in a 100 × 100 box (the ring: radius 22 round (50, 52)) with a few
/// shape layers, set every display frame only while something moves.
final class TunnelGlyph: UIView {
    enum Look: Equatable { case off, connecting, on, failing, stopping }

    static let size = CGSize(width: 84, height: 84)
    /// Line width in box units (2.5 pt).
    private static let line: CGFloat = 3.0
    /// Lights run one place per this many seconds while connecting.
    private static let step: CGFloat = 0.36

    /// A critically damped spring: no overshoot, speed kept across target changes.
    private struct Spring {
        var x: CGFloat
        var v: CGFloat = 0
        var target: CGFloat
        let omega: CGFloat

        init(_ value: CGFloat, omega: CGFloat) {
            x = value
            target = value
            self.omega = omega
        }

        mutating func step(_ dt: CGFloat) {
            var left = dt
            while left > 0 {
                let h = min(left, 1 / 240)
                let a = omega * omega * (target - x) - 2 * omega * v
                v += a * h
                x += v * h
                left -= h
            }
        }

        var settled: Bool { abs(target - x) < 0.0005 && abs(v) < 0.002 }

        mutating func snap() {
            x = target
            v = 0
        }
    }

    private struct Light {
        /// Place: 0 depth, 1 small arch, 2 first arch, 3 the arch itself, 4 gone outside.
        var p: Spring
        /// Presence: 1 shown, 0 gone.
        var alive: Spring
        /// Moving with the conveyor (connecting) rather than springing to a place.
        var running = true
        /// Running out past the arch (the echo when connected).
        var echo = false
        var retiring = false

        init(at place: CGFloat) {
            p = Spring(place, omega: 9)
            alive = Spring(1, omega: 12)
        }
    }

    private enum Mode { case idle, conveyor, settled }

    private(set) var look: Look = .off
    private var mode: Mode = .idle
    /// 0: the power ring, 1: the arch.
    private var opening = Spring(0, omega: 10)
    /// The colour as RGBA springs.
    private var tint = [Spring(0, omega: 9), Spring(0, omega: 9), Spring(0, omega: 9), Spring(1, omega: 9)]
    private var tintSet = false
    private var lights: [Light] = []
    private var still = false

    private let body = CAShapeLayer()
    private let stem = CAShapeLayer()
    /// 3.6.14 beta 1 (the owner): while the tunnel comes up, goes down or changes
    /// server, a yellow stretch runs along the mark — as the 3.5 mark's ran round its
    /// ring — instead of the whole mark turning yellow. Up, it fades and the mark is
    /// green (red if the server does not answer); it never runs while the tunnel stands.
    private let runner = CAShapeLayer()
    /// 3.6.15 (the owner: going down, the stretch broke in the middle, where the
    /// mark changes shape): the ring's own way — from one end of its gap down round
    /// the bottom to the other end — as the 3.5 mark's stretch ran. The arch's way
    /// (foot, top, foot) fades into it as the arch closes, and back.
    private let ringRunner = CAShapeLayer()
    private var runnerShown = Spring(0, omega: 10)
    /// 3.6.18 (the owner: «as in 3.5.x»): going down, the stroke «|» is yellow the
    /// whole time; it turns back to the mark's colour once the tunnel is off.
    private var stemYellow = Spring(0, omega: 10)
    /// When the stretches started running: all of them run in step.
    private var runStart: CFTimeInterval?
    /// PTLab 2.18 (the owner, for 3.6.23): once the tunnel is off, the stretch no
    /// longer melts where it is — it runs on, the way it was going, to the ring's
    /// gap at the stroke «|», and goes out into it there.
    /// 3.6.23: in the app too.
    static let finishesIntoGap = true
    /// The stretch is running its last way into the gap.
    private var finishing = false
    private var finishToken = 0
    private var archLayers: [CAShapeLayer] = []
    /// The stretch's colour (yellow, as since 3.6.14 beta 1).
    private let runnerColour: UIColor = .systemYellow
    /// 3.13 (the owner, after PTLab 2.72: «the green water and the light round the rim
    /// together, but without the coloured mark»): the plate shows the state, so the
    /// mark keeps its plain colour in every state — no stretch along it, no green or
    /// red, nothing drained off it going down. Only its shape moves.
    var plain = false {
        didSet {
            guard plain != oldValue else { return }
            if plain { endWipe() }
            setTint(for: look, snap: true)
            render()
        }
    }

    /// PTLab 2.64 (the owner: the yellow going down «clumsy, not in our style»): what
    /// the mark does as the tunnel goes down, instead of the yellow stretch.
    enum StopLook: String, CaseIterable {
        /// The app's: a yellow stretch runs along the mark, the stroke yellow.
        case shipped
        /// The green drains back up the mark to its top; grey stays behind it.
        case drain
        /// The green is rubbed out along the line, and the plain mark is drawn after
        /// it along the same way, like handwriting.
        case erase
        /// The mark breathes out — shrinks a little — fading from green to grey, and
        /// opens again with a spring.
        case exhale
        /// One soft ring goes out from the button, like a sonar, and the mark loses
        /// its colour with it.
        case sonar
        /// PTLab 2.65 (the owner meant 1, 2, 4, 5): the line falls into dashes, the
        /// gaps grow and the dashes fade, while the plain mark is drawn in their place.
        case dashes
    }

    static let stopLookKey = "pt.lab.stopLook"

    static var stopLook: StopLook {
        // PTLab 2.81 (the owner): the lab runs as the release does.
        // 3.12 (the owner, after PTLab 2.66): the green drains away.
        .drain
    }

    /// While `drain` or `erase` runs: for how long already, its look and the colour it takes away.
    private var wiped: CFTimeInterval?
    private var wipeLook: StopLook = .drain
    private var wipeColour: CGColor = UIColor.systemGreen.cgColor
    /// The going colour on both halves; the plain mark drawn after it (`erase`).
    private let oldHalves = [CAShapeLayer(), CAShapeLayer()]
    private let newHalves = [CAShapeLayer(), CAShapeLayer()]
    private static let wipeTime: CFTimeInterval = 0.7
    private var link: CADisplayLink?
    private var lastTick: CFTimeInterval = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        for item in [body, stem, runner, ringRunner] {
            item.fillColor = nil
            item.lineCap = .round
            item.lineJoin = .round
            layer.addSublayer(item)
        }
        runner.opacity = 0
        ringRunner.opacity = 0
        for item in oldHalves + newHalves {
            item.fillColor = nil
            item.lineCap = .round
            item.lineJoin = .round
            item.isHidden = true
            layer.addSublayer(item)
        }
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    override var intrinsicContentSize: CGSize { Self.size }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for item in [body, stem, runner, ringRunner] + archLayers + oldHalves + newHalves { item.frame = bounds }
        CATransaction.commit()
        render()
    }

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        // A theme change is not a motion: the colour goes there at once.
        setTint(for: look, snap: true)
        render()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { stopLink() } else { runIfMoving() }
    }

    // MARK: State

    func show(_ next: Look, animated: Bool) {
        let previous = look
        look = next
        still = !animated || UIAccessibility.isReduceMotionEnabled
        switch next {
        case .off, .stopping:
            opening.target = 0
            mode = .idle
            for index in lights.indices { retire(&lights[index]) }
        case .connecting:
            opening.target = 1
            if mode != .conveyor {
                mode = .conveyor
                for index in lights.indices where !lights[index].retiring {
                    lights[index].running = true
                    lights[index].echo = false
                }
            }
        case .on, .failing:
            opening.target = 1
            if mode != .settled {
                mode = .settled
                settleLights(echoArch: previous == .connecting || previous == .off || previous == .stopping)
            }
        }
        let stopLook = Self.stopLook
        if next == .stopping, previous != .stopping, stopLook != .shipped, !plain, !still, tintSet {
            beginStop(stopLook)
        } else if next != .stopping, next != .off {
            endWipe()
        }
        setTint(for: next, snap: still || !tintSet || (wiped != nil && next == .stopping))
        tintSet = true
        if finishing { endFinish() }
        let yellowStop = stopLook == .shipped && !plain
        runnerShown.target = !plain && (next == .connecting || (next == .stopping && yellowStop)) && !UIAccessibility.isReduceMotionEnabled ? 1 : 0
        if next == .off, previous == .stopping, Self.finishesIntoGap, !plain, !still, runnerShown.x > 0.5, finishRun() {
            runnerShown.target = 1
        }
        stemYellow.target = next == .stopping && yellowStop ? 1 : 0
        if still { snapAll() }
        updatePulse()
        render()
        runIfMoving()
    }

    /// The colour the mark has now.
    private var currentColour: CGColor {
        UIColor(red: tint[0].x, green: tint[1].x, blue: tint[2].x, alpha: max(0, min(1, tint[3].x))).cgColor
    }

    private func beginStop(_ look: StopLook) {
        let colour = currentColour
        switch look {
        case .shipped:
            break
        case .drain, .erase, .dashes:
            wiped = 0
            wipeLook = look
            wipeColour = colour
        case .exhale:
            let breathe = CAKeyframeAnimation(keyPath: "transform.scale")
            breathe.values = [1, 0.84, 1.06, 0.98, 1]
            breathe.keyTimes = [0, 0.34, 0.66, 0.84, 1]
            breathe.timingFunctions = [CAMediaTimingFunction(name: .easeOut), CAMediaTimingFunction(name: .easeInEaseOut),
                                       CAMediaTimingFunction(name: .easeInEaseOut), CAMediaTimingFunction(name: .easeInEaseOut)]
            breathe.duration = 0.8
            layer.add(breathe, forKey: "exhale")
        case .sonar:
            let unit = bounds.width / 100
            guard unit > 0 else { return }
            let ring = CAShapeLayer()
            ring.frame = bounds
            var transform = CGAffineTransform(scaleX: unit, y: unit)
            ring.path = CGPath(ellipseIn: CGRect(x: 28, y: 30, width: 44, height: 44), transform: &transform)
            ring.fillColor = nil
            ring.strokeColor = colour
            ring.lineWidth = Self.line * unit
            // Round the ring's own centre.
            ring.anchorPoint = CGPoint(x: 0.5, y: 0.52)
            ring.frame = bounds
            layer.addSublayer(ring)
            let grow = CABasicAnimation(keyPath: "transform.scale")
            grow.fromValue = 1
            grow.toValue = 2.3
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 0.75
            fade.toValue = 0
            let thin = CABasicAnimation(keyPath: "lineWidth")
            thin.fromValue = Self.line * unit
            thin.toValue = Self.line * unit * 0.3
            let wave = CAAnimationGroup()
            wave.animations = [grow, fade, thin]
            wave.duration = 0.95
            wave.timingFunction = CAMediaTimingFunction(name: .easeOut)
            ring.opacity = 0
            CATransaction.begin()
            CATransaction.setCompletionBlock { ring.removeFromSuperlayer() }
            ring.add(wave, forKey: "sonar")
            CATransaction.commit()
        }
    }

    private func endWipe() {
        guard wiped != nil else { return }
        wiped = nil
        for item in oldHalves + newHalves {
            item.isHidden = true
            item.lineDashPattern = nil
            item.opacity = 1
        }
        body.isHidden = false
    }

    private func retire(_ light: inout Light) {
        light.retiring = true
        light.running = false
        light.echo = false
        light.p.target = 0
        light.alive.target = 0
    }

    /// Connected: the front light (if it is past the first place) runs out as the
    /// echo; the next two take the first and the small place; any others go back.
    /// Missing ones come out of the depth. With no light out front, an echo of the
    /// arch itself runs out.
    private func settleLights(echoArch: Bool) {
        var active = lights.indices.filter { !lights[$0].retiring }.sorted { lights[$0].p.x > lights[$1].p.x }
        var echoed = false
        if let front = active.first, lights[front].p.x >= 2.15 {
            lights[front].echo = true
            lights[front].running = false
            lights[front].p.target = 4
            active.removeFirst()
            echoed = true
        }
        for (rank, index) in active.enumerated() {
            lights[index].running = false
            if rank < 2 {
                lights[index].p.target = rank == 0 ? 2 : 1
            } else {
                retire(&lights[index])
            }
        }
        for target in [CGFloat(2), 1].dropFirst(min(active.count, 2)) {
            var light = Light(at: 0)
            light.running = false
            light.p.target = target
            lights.append(light)
        }
        if !echoed, echoArch {
            var echo = Light(at: 3)
            echo.running = false
            echo.echo = true
            echo.p.target = 4
            lights.append(echo)
        }
    }

    private func setTint(for look: Look, snap: Bool) {
        let colour: UIColor
        switch plain ? Look.off : look {
        case .off: colour = .label
        // 3.6.14 beta 1: the mark keeps its plain colour; the yellow runs along it.
        case .connecting, .stopping: colour = .label
        case .on: colour = .systemGreen
        case .failing: colour = .systemRed
        }
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        colour.resolvedColor(with: traitCollection).getRed(&r, green: &g, blue: &b, alpha: &a)
        for (index, value) in [r, g, b, a].enumerated() {
            tint[index].target = value
            if snap { tint[index].snap() }
        }
    }

    private func snapAll() {
        opening.snap()
        runnerShown.snap()
        stemYellow.snap()
        for index in tint.indices { tint[index].snap() }
        switch mode {
        case .idle:
            lights.removeAll()
        case .conveyor:
            // No motion: two still arches inside.
            lights = [CGFloat(2), 1].map { place in
                var light = Light(at: place)
                light.running = false
                return light
            }
        case .settled:
            lights.removeAll { $0.echo || $0.retiring }
            for index in lights.indices {
                lights[index].p.snap()
                lights[index].alive.snap()
            }
        }
    }

    /// Red breathes softly, so a hung server is noticed.
    private func updatePulse() {
        let pulsing = look == .failing && !UIAccessibility.isReduceMotionEnabled
        if pulsing, layer.animation(forKey: "pulse") == nil {
            let breathe = CABasicAnimation(keyPath: "opacity")
            breathe.fromValue = 1
            breathe.toValue = 0.45
            breathe.duration = 1.1
            breathe.autoreverses = true
            breathe.repeatCount = .infinity
            breathe.beginTime = CACurrentMediaTime() + 0.6
            layer.add(breathe, forKey: "pulse")
        } else if !pulsing {
            layer.removeAnimation(forKey: "pulse")
        }
    }

    // MARK: Motion

    private var moving: Bool {
        if mode == .conveyor, !still { return true }
        if wiped != nil { return true }
        if !opening.settled || !runnerShown.settled || !stemYellow.settled || tint.contains(where: { !$0.settled }) { return true }
        return lights.contains { !$0.p.settled || !$0.alive.settled || $0.running }
    }

    /// PTLab 3.39: it is drawn anew with every frame.
    var isRunning: Bool { link != nil }

    private func runIfMoving() {
        guard window != nil, moving, link == nil else { return }
        let link = CADisplayLink(target: TunnelGlyphTicker(self), selector: #selector(TunnelGlyphTicker.tick(_:)))
        link.preferredFrameRateRange = .full
        link.add(to: .main, forMode: .common)
        self.link = link
        lastTick = 0
        #if LAB
        motion.begin()
        #endif
    }

    #if LAB
    private let motion = LabMotionLog(L("Кнопка подключения"))
    #endif

    private func stopLink() {
        guard let link else { return }
        link.invalidate()
        self.link = nil
        #if LAB
        motion.end()
        #endif
    }

    /// PTLab 3.38: by the times its frames are shown at. By when the app got round to each, the mark went unevenly as
    /// soon as the app had something else to do first, as it has when a connection comes up. A frame that comes late
    /// goes on from where the last one was.
    fileprivate func tick(_ link: CADisplayLink) {
        #if LAB
        motion.frame(link)
        #endif
        let now = link.targetTimestamp, frame = min(1.0 / 30, max(1.0 / 240, now - link.timestamp))
        let dt = CGFloat(lastTick == 0 ? frame : min(max(0, now - lastTick), max(frame, 1.0 / 48)))
        lastTick = now
        advance(dt)
        render()
        if !moving { stopLink() }
    }

    private func advance(_ dt: CGFloat) {
        if let wiped { self.wiped = wiped + CFTimeInterval(dt) }
        opening.step(dt)
        runnerShown.step(dt)
        stemYellow.step(dt)
        for index in tint.indices { tint[index].step(dt) }
        for index in lights.indices {
            if lights[index].running {
                lights[index].p.x += dt / Self.step
                lights[index].p.v = 1 / Self.step
                lights[index].p.target = lights[index].p.x
            } else {
                lights[index].p.step(dt)
            }
            lights[index].alive.step(dt)
        }
        lights.removeAll { light in
            (light.running && light.p.x >= 3) || (light.echo && light.p.x >= 3.97)
                || (light.retiring && light.alive.x < 0.01)
        }
        // A new light comes out of the depth once the arch stands and the last
        // one has moved a place on.
        if mode == .conveyor, opening.x > 0.55 {
            let nearest = lights.filter { $0.running }.map(\.p.x).min() ?? .infinity
            if nearest >= 1 { lights.append(Light(at: 0)) }
        }
    }

    // MARK: Drawing

    private func render() {
        let unit = bounds.width / 100
        guard unit > 0 else { return }
        let t = max(0, min(1, opening.x))
        let colour = UIColor(red: tint[0].x, green: tint[1].x, blue: tint[2].x, alpha: max(0, min(1, tint[3].x))).cgColor
        var transform = CGAffineTransform(scaleX: unit, y: unit)

        while archLayers.count < lights.count {
            let arch = CAShapeLayer()
            arch.fillColor = nil
            arch.lineCap = .round
            arch.lineJoin = .round
            arch.frame = bounds
            layer.addSublayer(arch)
            archLayers.append(arch)
        }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        body.path = Self.body(t).copy(using: &transform)
        body.lineWidth = Self.line * unit
        body.strokeColor = colour
        let shown = max(0, min(1, runnerShown.x))
        let yellow = runnerColour.resolvedColor(with: traitCollection).cgColor
        if shown < 0.01 { runStart = nil }
        // The arch's way at the arch, the ring's at the ring; between, one fades
        // into the other.
        let archWay = Self.smooth((t - 0.3) / 0.4)
        for (layer, weight, way) in [(runner, archWay, Self.runnerPath(t)), (ringRunner, 1 - archWay, Self.ringPath(t, feetJoined: feetJoined))] {
            let opacity = shown * weight
            layer.isHidden = opacity < 0.01
            if layer.isHidden { layer.removeAnimation(forKey: "run"); continue }
            layer.path = Self.twice(way).copy(using: &transform)
            layer.lineWidth = Self.line * unit
            layer.strokeColor = yellow
            layer.opacity = Float(opacity)
            if !finishing { startRunning(layer) }
        }
        let stroke = 1 - min(1, t * 1.4)
        stem.isHidden = stroke <= 0
        stem.path = Self.segment(50, 24 + 28 * t, 50, 50 + 24 * t).copy(using: &transform)
        stem.lineWidth = Self.line * unit
        let warm = max(0, min(1, stemYellow.x))
        if warm > 0.001 {
            var y = (r: CGFloat(0), g: CGFloat(0), b: CGFloat(0), a: CGFloat(0))
            runnerColour.resolvedColor(with: traitCollection).getRed(&y.r, green: &y.g, blue: &y.b, alpha: &y.a)
            let mix = { (from: CGFloat, to: CGFloat) in from + (to - from) * warm }
            stem.strokeColor = UIColor(red: mix(tint[0].x, y.r), green: mix(tint[1].x, y.g), blue: mix(tint[2].x, y.b),
                                       alpha: mix(max(0, min(1, tint[3].x)), y.a)).cgColor
        } else {
            stem.strokeColor = colour
        }
        stem.opacity = Float(stroke)
        renderWipe(t, transform: transform, unit: unit)
        for (index, arch) in archLayers.enumerated() {
            guard index < lights.count else { arch.isHidden = true; continue }
            let light = lights[index]
            let place = max(0, light.p.x)
            let shown = (light.echo ? Self.echoOpacity(place) : Self.lightOpacity(place)) * max(0, min(1, light.alive.x))
            guard shown > 0.001 else { arch.isHidden = true; continue }
            let scale = Self.scale(place)
            arch.isHidden = false
            arch.path = Self.arch(scale).copy(using: &transform)
            arch.lineWidth = Self.width(scale) * unit
            arch.strokeColor = colour
            arch.opacity = Float(min(1, shown))
        }
        CATransaction.commit()
    }

    /// `drain`: the going colour over the plain mark, from each half's top to as far
    /// down as is left of it. `erase`: the going colour from the rubbed-out point to
    /// the foot; the plain mark drawn after it from the top.
    private func renderWipe(_ t: CGFloat, transform: CGAffineTransform, unit: CGFloat) {
        guard let wiped else { return }
        let done = CGFloat(wiped / Self.wipeTime)
        guard done < 1 else {
            endWipe()
            return
        }
        let e = Self.smooth(done)
        var transform = transform
        var mirror = CGAffineTransform(translationX: 100, y: 0).scaledBy(x: -1, y: 1).concatenating(transform)
        let left = Self.half(t)
        let paths = [left.copy(using: &transform), left.copy(using: &mirror)]
        let plain = body.strokeColor
        for (index, item) in oldHalves.enumerated() {
            item.isHidden = false
            item.path = paths[index]
            item.lineWidth = Self.line * unit
            item.strokeColor = wipeColour
            if wipeLook == .dashes {
                item.strokeStart = 0
                item.strokeEnd = 1
                let dash = max(0.4, 7 * (1 - e)) * unit, gap = (0.6 + 9 * e) * unit
                item.lineDashPattern = [NSNumber(value: Double(dash)), NSNumber(value: Double(gap))]
                item.opacity = Float(1 - Self.smooth((done - 0.25) / 0.75))
            } else if wipeLook == .drain {
                item.strokeStart = 0
                item.strokeEnd = 1 - e
            } else {
                item.strokeStart = e
                item.strokeEnd = 1
            }
        }
        for (index, item) in newHalves.enumerated() {
            item.isHidden = wipeLook == .drain
            guard wipeLook != .drain else { continue }
            item.path = paths[index]
            item.lineWidth = Self.line * unit
            item.strokeColor = plain
            item.strokeStart = 0
            item.strokeEnd = wipeLook == .dashes ? Self.smooth((done - 0.3) / 0.7) : max(0, min(1, (e - 0.18) / 0.82))
        }
        body.isHidden = wipeLook != .drain
    }

    // MARK: Shapes (box units)

    /// The left half of `body(t)`: from the top of the ring (by its gap) down to the foot.
    private static func half(_ t: CGFloat) -> CGPath {
        let a0 = (240 + 30 * t) * .pi / 180
        let a1 = (90 + 90 * t) * .pi / 180
        let end = CGPoint(x: 50 + 22 * cos(a1), y: 52 + 22 * sin(a1))
        let leg = 22 * t
        let half = CGMutablePath()
        half.addArc(center: CGPoint(x: 50, y: 52), radius: 22, startAngle: a0, endAngle: a1, clockwise: true)
        if leg > 0.01 { half.addLine(to: CGPoint(x: end.x + sin(a1) * leg, y: end.y - cos(a1) * leg)) }
        return half
    }

    private static func lightOpacity(_ p: CGFloat) -> CGFloat {
        keys(p, [0, 1, 2, 2.6, 3], [0, 0.55, 0.8, 0.45, 0])
    }

    private static func echoOpacity(_ p: CGFloat) -> CGFloat {
        keys(p, [0, 1, 2, 2.6, 3, 4], [0, 0.55, 0.8, 0.55, 0.6, 0])
    }

    private static func scale(_ p: CGFloat) -> CGFloat {
        keys(p, [0, 1, 2, 3, 4], [0.12, 0.44, 0.7, 1.0, 1.3])
    }

    private static func width(_ scale: CGFloat) -> CGFloat { line * (0.6 + 0.3 * min(scale, 1)) }

    /// The ring at `t` 0, the arch at 1: each half a true arc from `a0` down to
    /// `a1` and a leg along its tangent; the right half is the mirror.
    private static func body(_ t: CGFloat) -> CGPath {
        let a0 = (240 + 30 * t) * .pi / 180
        let a1 = (90 + 90 * t) * .pi / 180
        let end = CGPoint(x: 50 + 22 * cos(a1), y: 52 + 22 * sin(a1))
        let leg = 22 * t
        let half = CGMutablePath()
        half.addArc(center: CGPoint(x: 50, y: 52), radius: 22, startAngle: a0, endAngle: a1, clockwise: true)
        if leg > 0.01 { half.addLine(to: CGPoint(x: end.x + sin(a1) * leg, y: end.y - cos(a1) * leg)) }
        let path = CGMutablePath()
        path.addPath(half)
        path.addPath(half, transform: CGAffineTransform(translationX: 100, y: 0).scaledBy(x: -1, y: 1))
        return path
    }

    /// The mark as one way for the runner: up the left half from its foot over
    /// the top (across the ring's gap) and down the right half to its foot.
    private static func runnerPath(_ t: CGFloat) -> CGPath {
        let a0 = (240 + 30 * t) * .pi / 180
        let a1 = (90 + 90 * t) * .pi / 180
        let leg = 22 * t
        let point = { (angle: CGFloat) in CGPoint(x: 50 + 22 * cos(angle), y: 52 + 22 * sin(angle)) }
        let left = point(a1)
        let path = CGMutablePath()
        path.move(to: CGPoint(x: left.x + sin(a1) * leg, y: left.y - cos(a1) * leg))
        path.addLine(to: left)
        path.addArc(center: CGPoint(x: 50, y: 52), radius: 22, startAngle: a1, endAngle: a0, clockwise: false)
        // The right half mirrors the left: angle θ ↔ π − θ.
        let r0 = .pi - a0, r1 = .pi - a1
        path.move(to: point(r0))
        path.addArc(center: CGPoint(x: 50, y: 52), radius: 22, startAngle: r0, endAngle: r1, clockwise: false)
        let right = point(r1)
        path.addLine(to: CGPoint(x: right.x - sin(a1) * leg, y: right.y - cos(a1) * leg))
        return path
    }

    /// PTLab 2.23 (the owner: going down, where the feet meet at the bottom as the
    /// arch closes into the ring, the stretch jumped over the parting — the top gap
    /// at the stroke stays as it is): going down, the ring's way runs on across the
    /// parting between the feet, so the stretch crosses it and hides the joining.
    /// Coming up, as before.
    /// 3.6.25: in the app too.
    static let crossesFeetGoingDown = true

    private var feetJoined: Bool { Self.crossesFeetGoingDown && (look == .stopping || finishing) }

    /// The ring's way: from the left end of its gap down the left half, round the
    /// bottom (across the feet once they part) and up the right half to the gap;
    /// `feetJoined`: the way crosses the parting between the feet as a line.
    private static func ringPath(_ t: CGFloat, feetJoined: Bool = false) -> CGPath {
        let a0 = (240 + 30 * t) * .pi / 180
        let a1 = (90 + 90 * t) * .pi / 180
        let leg = 22 * t
        let center = CGPoint(x: 50, y: 52)
        let point = { (angle: CGFloat) in CGPoint(x: 50 + 22 * cos(angle), y: 52 + 22 * sin(angle)) }
        let path = CGMutablePath()
        path.move(to: point(a0))
        path.addArc(center: center, radius: 22, startAngle: a0, endAngle: a1, clockwise: true)
        let left = point(a1)
        if leg > 0.01 { path.addLine(to: CGPoint(x: left.x + sin(a1) * leg, y: left.y - cos(a1) * leg)) }
        let r0 = .pi - a0, r1 = .pi - a1
        let right = point(r1)
        let rightFoot = CGPoint(x: right.x - sin(a1) * leg, y: right.y - cos(a1) * leg)
        if feetJoined { path.addLine(to: rightFoot) } else { path.move(to: rightFoot) }
        if leg > 0.01 { path.addLine(to: right) }
        path.addArc(center: center, radius: 22, startAngle: r1, endAngle: r0, clockwise: true)
        return path
    }

    /// A way drawn twice over itself: the stretch's window slides along the first
    /// copy into the second, so while its tail leaves at one end its head already
    /// comes in at the other.
    private static func twice(_ way: CGPath) -> CGPath {
        let path = CGMutablePath()
        path.addPath(way)
        path.addPath(way)
        return path
    }

    private static func smooth(_ x: CGFloat) -> CGFloat {
        let k = max(0, min(1, x))
        return k * k * (3 - 2 * k)
    }

    /// A quarter of the way runs round it at an even speed, 1.2 s a lap (as the
    /// 3.5 mark's stretch ran round its ring). 3.6.15 (the owner: it came in whole,
    /// then went out whole): one stretch going on round — as it leaves at one foot
    /// it comes in at the other. All stretches run in step.
    private func startRunning(_ layer: CAShapeLayer) {
        guard layer.animation(forKey: "run") == nil else { return }
        let start = runStart ?? CACurrentMediaTime()
        runStart = start
        let tail = CABasicAnimation(keyPath: "strokeStart")
        tail.fromValue = 0.0
        tail.toValue = 0.5
        let head = CABasicAnimation(keyPath: "strokeEnd")
        head.fromValue = 0.125
        head.toValue = 0.625
        let run = CAAnimationGroup()
        run.animations = [tail, head]
        run.duration = 1.2
        run.timingFunction = CAMediaTimingFunction(name: .linear)
        run.repeatCount = .infinity
        run.isRemovedOnCompletion = false
        run.beginTime = layer.convertTime(start, from: nil)
        run.fillMode = .backwards
        run.preferredFrameRateRange = .full
        layer.add(run, forKey: "run")
    }

    /// PTLab 2.18: the stretch's last way. Where the running stretch stands now
    /// (its lap's phase), its head runs on at the same speed to the next end of
    /// the way — the ring's gap at the stroke — and stops there; the tail follows
    /// it in, so the stretch shortens into the gap and is gone. false: nothing runs.
    private func finishRun() -> Bool {
        guard let start = runStart else { return false }
        let layers = [runner, ringRunner].filter { !$0.isHidden && $0.animation(forKey: "run") != nil }
        guard !layers.isEmpty else { return false }
        let lap = 1.2
        let phase = CGFloat((CACurrentMediaTime() - start) / lap).truncatingRemainder(dividingBy: 1)
        let tail = 0.5 * phase
        let head = 0.125 + 0.5 * phase
        // The way is drawn twice: its end (the gap at the stroke) is at 0.5 and at 1.
        let end: CGFloat = head <= 0.5 ? 0.5 : 1
        let speed = 0.5 / CGFloat(lap)
        let headTime = Double((end - head) / speed)
        let tailTime = Double((end - tail) / speed)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for layer in layers {
            layer.removeAnimation(forKey: "run")
            let headRun = CABasicAnimation(keyPath: "strokeEnd")
            headRun.fromValue = head
            headRun.toValue = end
            headRun.duration = headTime
            let tailRun = CABasicAnimation(keyPath: "strokeStart")
            tailRun.fromValue = tail
            tailRun.toValue = end
            tailRun.duration = tailTime
            for run in [headRun, tailRun] {
                run.timingFunction = CAMediaTimingFunction(name: .linear)
                run.fillMode = .forwards
                run.isRemovedOnCompletion = false
                run.preferredFrameRateRange = .full
            }
            layer.strokeStart = end
            layer.strokeEnd = end
            layer.add(headRun, forKey: "finishHead")
            layer.add(tailRun, forKey: "finishTail")
        }
        CATransaction.commit()
        finishing = true
        finishToken += 1
        let token = finishToken
        DispatchQueue.main.asyncAfter(deadline: .now() + tailTime) { [weak self] in
            guard let self, self.finishing, self.finishToken == token else { return }
            self.endFinish()
            self.runnerShown.target = 0
            self.runnerShown.snap()
            self.render()
            self.runIfMoving()
        }
        return true
    }

    /// The last way is over (or a new state cut it short): the stretches are as before it.
    private func endFinish() {
        finishing = false
        finishToken += 1
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for layer in [runner, ringRunner] {
            layer.removeAnimation(forKey: "finishHead")
            layer.removeAnimation(forKey: "finishTail")
            layer.strokeStart = 0
            layer.strokeEnd = 1
        }
        CATransaction.commit()
    }

    /// The arch (∩) scaled `scale` round the point it runs to, (50, 63).
    private static func arch(_ scale: CGFloat) -> CGPath {
        let r = 22 * scale
        let cy = 63 + (52 - 63) * scale
        let bottom = 63 + (74 - 63) * scale
        let path = CGMutablePath()
        path.move(to: CGPoint(x: 50 - r, y: bottom))
        path.addLine(to: CGPoint(x: 50 - r, y: cy))
        path.addArc(center: CGPoint(x: 50, y: cy), radius: r, startAngle: .pi, endAngle: 2 * .pi, clockwise: false)
        path.addLine(to: CGPoint(x: 50 + r, y: bottom))
        return path
    }

    private static func segment(_ x1: CGFloat, _ y1: CGFloat, _ x2: CGFloat, _ y2: CGFloat) -> CGPath {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: x1, y: y1))
        path.addLine(to: CGPoint(x: x2, y: y2))
        return path
    }

    private static func keys(_ t: CGFloat, _ times: [CGFloat], _ values: [CGFloat]) -> CGFloat {
        guard let first = times.first, t > first else { return values[0] }
        for index in 1 ..< times.count where t <= times[index] {
            let span = times[index] - times[index - 1]
            let k = span > 0 ? (t - times[index - 1]) / span : 1
            return values[index - 1] + (values[index] - values[index - 1]) * k
        }
        return values[values.count - 1]
    }
}

/// Holds the glyph weakly for its display link (which retains its target).
private final class TunnelGlyphTicker: NSObject {
    weak var owner: TunnelGlyph?
    init(_ owner: TunnelGlyph) { self.owner = owner }

    @objc func tick(_ link: CADisplayLink) {
        guard let owner else { link.invalidate(); return }
        owner.tick(link)
    }
}
