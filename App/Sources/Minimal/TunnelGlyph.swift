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
/// 3.13 (the owner, after PTLab 2.72: «the green water and the light round the rim
/// together, but without the coloured mark»): the plate shows the state (`ConnectDecor`),
/// the mark keeps its plain colour in every one of them. Only its shape moves; where the
/// server does not answer, it breathes.
///
/// 3.6.7 (the owner: quick connect/disconnect jerked): no phase is replayed from
/// a snapshot. Every part — the opening of the arch, each light's place and
/// presence — is a value that springs towards its target and keeps its speed, so
/// a change of mind half way simply turns the motion round.
///
/// PTLab 3.40 (the owner's log: each time the servers' panel opened while the VPN was coming up, the app had 50–60 ms
/// of work, and the mark, which the app drew frame by frame, stood still for as long): Core Animation plays it, as it
/// does the water and the light round the rim. Where everything goes is worked out once, as the look changes (`Motion`,
/// the same springs as before), and handed over; whatever the app is busy with from then on, the mark goes its way.
///
/// Drawn in a 100 × 100 box (the ring: radius 22 round (50, 52)) with a few shape layers.
final class TunnelGlyph: UIView {
    enum Look: Equatable { case off, connecting, on, failing, stopping }

    static let size = CGSize(width: 84, height: 84)
    /// Line width in box units (2.5 pt).
    private static let line: CGFloat = 3.0

    private let body = CAShapeLayer()
    private let stem = CAShapeLayer()
    /// The lights that go one way once.
    private var lights: [CAShapeLayer] = []
    /// Those that come one after another for as long as it connects: three are on their way at any time.
    private let belt = [CAShapeLayer(), CAShapeLayer(), CAShapeLayer()]

    /// The look it was asked for, and the one it has, or is on its way to.
    private var asked = Look.off, look = Look.off
    private var motion = Motion()
    /// The moment `motion` is at, and the one from which on it all stands.
    private var clock: CFTimeInterval = 0, rest: CFTimeInterval = 0
    private var drawn = CGSize.zero
    /// Core Animation does not know yet where it all goes.
    private var stale = true

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        for item in [body, stem] + belt { add(item) }
        for item in belt { item.opacity = 0 }
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    private func add(_ item: CAShapeLayer) {
        item.fillColor = nil
        item.strokeColor = colour
        item.lineCap = .round
        item.lineJoin = .round
        item.frame = bounds
        layer.addSublayer(item)
    }

    private var colour: CGColor { UIColor.label.resolvedColor(with: traitCollection).cgColor }

    override var intrinsicContentSize: CGSize { Self.size }

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        // A theme change is not a motion: the colour goes there at once.
        let colour = colour
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for item in [body, stem] + belt + lights { item.strokeColor = colour }
        CATransaction.commit()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil else { return }
        // Away from the screen the layers have forgotten it.
        stale = true
        setNeedsLayout()
        breathe()
    }

    // MARK: State

    /// What is to be seen going there sets off with the frame this turn of the run loop ends in (`layoutSubviews`): a
    /// connection that has just come up means work for the whole app, and none of that way is to be lost to it.
    func show(_ next: Look, animated: Bool) {
        asked = next
        if !animated || UIAccessibility.isReduceMotionEnabled {
            motion.run(for: CACurrentMediaTime() - clock)
            clock = CACurrentMediaTime()
            motion.turn(to: next, from: look)
            motion.snap()
            look = next
            stale = true
        }
        if stale || asked != look { setNeedsLayout() }
        breathe()
    }

    /// PTLab 3.39: it is on its way somewhere.
    var isRunning: Bool { asked != look || motion.goesOn || CACurrentMediaTime() < rest }

    /// A hung server is noticed: the mark breathes softly.
    private func breathe() {
        let pulsing = asked == .failing && !UIAccessibility.isReduceMotionEnabled
        if pulsing, layer.animation(forKey: "pulse") == nil {
            let breath = CABasicAnimation(keyPath: "opacity")
            breath.fromValue = 1
            breath.toValue = 0.45
            breath.duration = 1.1
            breath.autoreverses = true
            breath.repeatCount = .infinity
            breath.isRemovedOnCompletion = false
            breath.beginTime = CACurrentMediaTime() + 0.6
            layer.add(breath, forKey: "pulse")
        } else if !pulsing {
            layer.removeAnimation(forKey: "pulse")
        }
    }

    // MARK: Playing

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0 else { return }
        if drawn != bounds.size {
            drawn = bounds.size
            stale = true
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            for item in [body, stem] + belt + lights { item.frame = bounds }
            CATransaction.commit()
        }
        guard stale || asked != look else { return }
        // What plays now is where `motion` is at this moment: from there it goes on, at the speed it has.
        let now = CACurrentMediaTime()
        motion.run(for: now - clock)
        clock = now
        if asked != look {
            if motion.turn(to: asked, from: look) { stale = true }
            look = asked
        }
        if stale { play() }
    }

    /// Hands Core Animation the way of everything from `clock` on.
    private func play() {
        stale = false
        let course = motion.course(), unit = bounds.width / 100, line = Self.line * unit
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let open = course.opening, at = Self.moments(open.count), turns = open.contains { abs($0 - open[0]) > 0.001 }
        body.path = Self.mark(course.last.opening.x, unit)
        body.lineWidth = line
        lead(body, along: turns ? at : [], [("path", { Self.mark(open[$0], unit) })])
        stem.path = Self.stroke(course.last.opening.x, unit)
        stem.lineWidth = line
        stem.opacity = Float(Self.strokeShown(course.last.opening.x))
        lead(stem, along: turns ? at : [], [("path", { Self.stroke(open[$0], unit) }),
                                            ("opacity", { NSNumber(value: Double(Self.strokeShown(open[$0]))) })])
        while lights.count < course.lights.count {
            let light = CAShapeLayer()
            add(light)
            lights.append(light)
        }
        for (index, light) in lights.enumerated() {
            guard index < course.lights.count, let last = course.lights[index].last else {
                light.opacity = 0
                lead(light, along: [], [])
                continue
            }
            let way = course.lights[index]
            light.path = Self.arch(last.scale, unit)
            light.lineWidth = Self.width(last.scale) * unit
            light.opacity = Float(last.shown)
            lead(light, along: Self.moments(way.count), [
                ("path", { Self.arch(way[$0].scale, unit) }),
                ("lineWidth", { NSNumber(value: Double(Self.width(way[$0].scale) * unit)) }),
                ("opacity", { NSNumber(value: Double(way[$0].shown)) }),
            ])
        }
        for (index, light) in belt.enumerated() { follow(light, after: course.belt.map { $0 + CGFloat(index) * Motion.pace }, unit) }
        CATransaction.commit()
        rest = clock + Double(max(open.count, course.lights.map(\.count).max() ?? 0) - 1) * Double(Motion.tick)
        #if LAB
        log.watch(until: motion.goesOn ? .infinity : rest)
        #endif
    }

    /// The layer's way from `clock` on, given at the moments `at` of it. It has the look it ends with already.
    private func lead(_ item: CAShapeLayer, along at: [Int], _ ways: [(path: String, at: (Int) -> Any)]) {
        item.removeAnimation(forKey: "way")
        guard let last = at.last, last > 0 else { return }
        let time = Double(last) * Double(Motion.tick), times = at.map { NSNumber(value: Double($0) / Double(last)) }
        let group = CAAnimationGroup()
        group.animations = ways.map { path, value in
            let way = CAKeyframeAnimation(keyPath: path)
            way.values = at.map(value)
            way.keyTimes = times
            way.duration = time
            return way
        }
        group.duration = time
        group.beginTime = clock
        group.fillMode = .backwards
        group.preferredFrameRateRange = .full
        item.add(group, forKey: "way")
    }

    /// One light after another, from the depth to the arch, the first of this layer so long after `clock`; nil: none.
    private func follow(_ item: CAShapeLayer, after start: CGFloat?, _ unit: CGFloat) {
        item.removeAnimation(forKey: "way")
        guard let start else { return }
        // Between these places everything about a light changes evenly.
        let time = 3 * Double(Motion.pace)
        func way(_ path: String, _ places: [CGFloat], _ value: (CGFloat) -> Any) -> CAAnimation {
            let way = CAKeyframeAnimation(keyPath: path)
            way.values = places.map(value)
            way.keyTimes = places.map { NSNumber(value: Double($0 / 3)) }
            way.duration = time
            return way
        }
        let group = CAAnimationGroup()
        group.animations = [
            way("path", [0, 1, 2, 3]) { Self.arch(Motion.scale($0), unit) },
            way("lineWidth", [0, 1, 2, 3]) { NSNumber(value: Double(Self.width(Motion.scale($0)) * unit)) },
            way("opacity", [0, 1, 2, 2.6, 3]) { NSNumber(value: Double(Motion.shown($0, echo: false))) },
        ]
        group.duration = time
        group.beginTime = clock + Double(start)
        group.repeatCount = .infinity
        // It goes on after the app has been in the background.
        group.isRemovedOnCompletion = false
        group.preferredFrameRateRange = .full
        item.add(group, forKey: "way")
    }

    /// The moments of a way that are enough to go by: every one while it turns, and fewer and fewer as it comes to rest.
    private static func moments(_ count: Int) -> [Int] {
        var at: [Int] = [], next = 0
        while next < count - 1 {
            at.append(next)
            next += next < 24 ? 1 : next < 72 ? 2 : 4
        }
        return at + [count - 1]
    }

    #if LAB
    private let log = LabMotionLog(L("Кнопка подключения"))
    #endif

    // MARK: Shapes (box units × `unit`)

    /// The ring at `t` 0, the arch at 1: each half a true arc from the top down to `to` and a leg along its tangent; the
    /// right half is the mirror. Of the same parts at any `t`, so that Core Animation can go from one to the next.
    private static func mark(_ t: CGFloat, _ unit: CGFloat) -> CGPath {
        let t = max(0, min(1, t)), from = (240 + 30 * t) * .pi / 180, to = (90 + 90 * t) * .pi / 180
        let foot = CGPoint(x: 50 + 22 * cos(to) + sin(to) * 22 * t, y: 52 + 22 * sin(to) - cos(to) * 22 * t)
        let path = CGMutablePath()
        for side in [CGFloat(1), -1] {
            func place(_ point: CGPoint) -> CGPoint { CGPoint(x: (50 + (point.x - 50) * side) * unit, y: point.y * unit) }
            arc(path, center: CGPoint(x: 50, y: 52), radius: 22, from: from, to: to, begins: true, place)
            path.addLine(to: place(foot))
        }
        return path
    }

    /// The arch (∩) scaled `scale` round the point it runs to, (50, 63).
    private static func arch(_ scale: CGFloat, _ unit: CGFloat) -> CGPath {
        let radius = 22 * scale, foot = 63 + 11 * scale
        func place(_ point: CGPoint) -> CGPoint { CGPoint(x: point.x * unit, y: point.y * unit) }
        let path = CGMutablePath()
        path.move(to: place(CGPoint(x: 50 - radius, y: foot)))
        arc(path, center: CGPoint(x: 50, y: 63 - 11 * scale), radius: radius, from: .pi, to: 2 * .pi, begins: false, place)
        path.addLine(to: place(CGPoint(x: 50 + radius, y: foot)))
        return path
    }

    /// In two pieces, however long it is.
    private static func arc(_ path: CGMutablePath, center: CGPoint, radius: CGFloat, from: CGFloat, to: CGFloat, begins: Bool,
                            _ place: (CGPoint) -> CGPoint) {
        func point(_ angle: CGFloat, _ ahead: CGFloat = 0) -> CGPoint {
            place(CGPoint(x: center.x + radius * (cos(angle) - sin(angle) * ahead), y: center.y + radius * (sin(angle) + cos(angle) * ahead)))
        }
        if begins { path.move(to: point(from)) } else { path.addLine(to: point(from)) }
        let half = (to - from) / 2, reach = 4 / 3 * tan(half / 4)
        for start in [from, from + half] {
            path.addCurve(to: point(start + half), control1: point(start, reach), control2: point(start + half, -reach))
        }
    }

    /// The power mark's stroke, on its way down under the arch.
    private static func stroke(_ t: CGFloat, _ unit: CGFloat) -> CGPath {
        let t = max(0, min(1, t)), path = CGMutablePath()
        path.move(to: CGPoint(x: 50 * unit, y: (24 + 28 * t) * unit))
        path.addLine(to: CGPoint(x: 50 * unit, y: (50 + 24 * t) * unit))
        return path
    }

    private static func strokeShown(_ t: CGFloat) -> CGFloat { 1 - max(0, min(1, t * 1.4)) }

    private static func width(_ scale: CGFloat) -> CGFloat { line * (0.6 + 0.3 * min(scale, 1)) }

    /// The mark as it stands once connected, for a picture of it (`LookMiniature`).
    static func connected(_ side: CGFloat) -> [(path: CGPath, width: CGFloat, shown: CGFloat)] {
        let unit = side / 100
        return [(mark(1, unit), line * unit, 1)] + [CGFloat(2), 1].map { place in
            let scale = Motion.scale(place)
            return (arch(scale, unit), width(scale) * unit, Motion.shown(place, echo: false))
        }
    }
}

extension TunnelGlyph {
    /// What moves in the mark, and how: from where it all is at one moment follows where it is at any later one.
    struct Motion {
        /// The time from one moment of a `Course` to the next (s).
        static let tick: CGFloat = 1.0 / 120
        /// Connecting, the lights run one place per so much time (s).
        static let pace: CGFloat = 0.36

        /// A critically damped spring: no overshoot, speed kept across target changes.
        struct Spring {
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

        struct Light {
            /// Place: 0 depth, 1 small arch, 2 first arch, 3 the arch itself, 4 gone outside.
            var p: Spring
            /// Presence: 1 shown, 0 gone.
            var alive = Spring(1, omega: 12)
            /// Moving one after another (connecting) rather than springing to a place.
            var running = true
            /// Running out past the arch (the echo when connected).
            var echo = false
            var retiring = false
            /// Its place in a `Course`; nil: it is one of those that come one after another.
            var own: Int?

            init(at place: CGFloat) { p = Spring(place, omega: 9) }
        }

        private enum Mode { case idle, conveyor, settled }

        private var mode = Mode.idle
        /// No motion is wanted: connecting, too, it stands.
        private var still = false
        /// 0: the power ring, 1: the arch.
        private(set) var opening = Spring(0, omega: 10)
        private(set) var lights: [Light] = []

        /// There is no end to it by itself: it connects.
        var goesOn: Bool { mode == .conveyor && !still }

        private var moves: Bool {
            goesOn || !opening.settled || lights.contains { !$0.p.settled || !$0.alive.settled || $0.running }
        }

        /// Where it goes from here on; false: there it was going already.
        @discardableResult
        mutating func turn(to look: Look, from old: Look) -> Bool {
            let was = (opening.target, mode)
            switch look {
            case .off, .stopping:
                opening.target = 0
                mode = .idle
                for index in lights.indices { Self.retire(&lights[index]) }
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
                    settle(echoArch: old == .connecting || old == .off || old == .stopping)
                }
            }
            guard was != (opening.target, mode) else { return false }
            still = false
            return true
        }

        private static func retire(_ light: inout Light) {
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
        private mutating func settle(echoArch: Bool) {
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
                if rank < 2 { lights[index].p.target = rank == 0 ? 2 : 1 } else { Self.retire(&lights[index]) }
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

        /// There at once, with no way to be seen.
        mutating func snap() {
            still = true
            opening.snap()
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

        /// So much later.
        mutating func run(for time: CFTimeInterval) {
            var left = CGFloat(time)
            // It has long been the same lights one after another: every `pace` it is all as it was.
            if goesOn, left > 4 { left = 4 + (left - 4).truncatingRemainder(dividingBy: Self.pace) }
            while left > 0, moves {
                step(min(left, Self.tick))
                left -= Self.tick
            }
        }

        private mutating func step(_ dt: CGFloat) {
            opening.step(dt)
            for index in lights.indices {
                if lights[index].running {
                    lights[index].p.x += dt / Self.pace
                    lights[index].p.v = 1 / Self.pace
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
            // one has moved a place on, and stays exactly that place behind it.
            guard goesOn, opening.x > 0.55 else { return }
            let ahead = (lights.filter(\.running).map(\.p.x).min() ?? 1) - 1
            if ahead >= 0 { lights.append(Light(at: ahead < 1.5 * dt / Self.pace ? ahead : 0)) }
        }

        // MARK: What is seen of it

        struct Spot: Equatable {
            let scale: CGFloat
            let shown: CGFloat
        }

        /// All that is still to be seen, moment by moment.
        struct Course {
            /// How far the arch is open.
            var opening: [CGFloat]
            /// Each of the lights there are, until it is gone, or stands.
            var lights: [[Spot]]
            /// So long from now the first of those comes that then follow one another, `pace` after `pace`; nil: none does.
            var belt: CGFloat?
            /// How it stands in the end. (As long as it connects: but for those.)
            var last: Motion
        }

        func course() -> Course {
            var ahead = self
            for index in lights.indices { ahead.lights[index].own = index }
            var course = Course(opening: [opening.x], lights: lights.map { [$0.spot] }, belt: nil, last: self)
            var moment = 0
            while ahead.moves, moment < 1200 {
                ahead.step(Self.tick)
                moment += 1
                let settled = ahead.opening.settled
                if course.opening.count == moment { course.opening.append(ahead.opening.x) }
                for index in lights.indices {
                    if let light = ahead.lights.first(where: { $0.own == index }) {
                        course.lights[index].append(light.spot)
                    } else if course.lights[index].count == moment {
                        course.lights[index].append(Spot(scale: course.lights[index][moment - 1].scale, shown: 0))
                    }
                }
                if course.belt == nil, let first = ahead.lights.first(where: { $0.own == nil }) {
                    course.belt = CGFloat(moment) * Self.tick - first.p.x * Self.pace
                }
                if settled, course.belt != nil, !ahead.lights.contains(where: { $0.own != nil }) { break }
            }
            course.last = ahead
            course.last.opening.snap()
            return course
        }

        static func shown(_ p: CGFloat, echo: Bool) -> CGFloat {
            echo ? keys(p, [0, 1, 2, 2.6, 3, 4], [0, 0.55, 0.8, 0.55, 0.6, 0]) : keys(p, [0, 1, 2, 2.6, 3], [0, 0.55, 0.8, 0.45, 0])
        }

        static func scale(_ p: CGFloat) -> CGFloat { keys(p, [0, 1, 2, 3, 4], [0.12, 0.44, 0.7, 1.0, 1.3]) }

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
}

extension TunnelGlyph.Motion.Light {
    var spot: TunnelGlyph.Motion.Spot {
        let place = max(0, p.x)
        return .init(scale: TunnelGlyph.Motion.scale(place),
                     shown: TunnelGlyph.Motion.shown(place, echo: echo) * max(0, min(1, alive.x)))
    }
}
