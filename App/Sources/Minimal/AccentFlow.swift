import UIKit

/// PTLab 3.32 (the owner: the chosen subscription and its server should flow from their own
/// colour into the accent as the VPN connects — the subscription «from the upper right corner,
/// along its contour, not as a plain line: short bits in front, almost balls, and longer and
/// longer behind»).
///
/// PTLab 3.34 (the owner's videos: the accent came into the edge from its upper corner instead
/// of its lower end; the pieces ran over one another's ends, as if each had a speed of its own;
/// at its lower end the accent was wider than the edge). One train of pieces now, as Google's
/// loading lines are made: the space between two of them is a distance that does not change with
/// their speed (SmoothProgressBar's «separator», Material's «indicator gap»), so none can reach
/// another; the front runs ahead of the back and the back catches it up at the end (Material
/// moves a line's head and tail on two curves). It leaves the card's upper right corner, goes
/// down the right side and along the bottom, comes into the coloured edge from its lower end and
/// closes up in it, the spaces closing one after another from the front.
///
/// One outline cuts all of it: a line along the rim that thins out to the edge's lower tip, and
/// from there the edge itself — so the accent is nowhere wider than the edge, at either end.
///
/// All of it is Core Animation's: no code of the app runs while it plays, nothing is left after.
final class AccentFlow {
    /// Over the card's edge, inside its rounded corners.
    let layer = CALayer()
    /// How long it runs.
    let time: CFTimeInterval

    private var pieces: [CAShapeLayer] = []
    private let way: Way
    private let plan: [Frame]
    private let own: UIColor
    private let accent: UIColor

    private static let count = 8
    /// As wide as the edge.
    private static let width: CGFloat = 4
    /// Drawn a little wider: the outline cuts it.
    private static let stroke: CGFloat = 4.6
    /// So many places a second are worked out ahead; Core Animation fills in between.
    private static let rate: Double = 60

    /// `down`: how much of a tall open card can be seen; the way turns back just below it.
    /// `edge`: the outline of the card's coloured edge.
    init(size: CGSize, radius: CGFloat, down: CGFloat, edge: CGPath?, from own: UIColor, to accent: UIColor) {
        self.own = own
        self.accent = accent
        let whole = down >= size.height
        let room = CGRect(x: 0, y: 0, width: size.width, height: whole ? size.height : max(2 * radius, down))
        way = Way(room.size, radius: radius, whole: whole, inset: Self.width / 2)
        // A longer way takes longer, though not in proportion: 1.15 s round a closed card.
        time = min(1.75, max(1, 1.15 * pow(Double(way.length) / 490, 0.32)))
        plan = Self.plan(way, time: time)
        layer.frame = room
        layer.masksToBounds = !whole
        let outline = CAShapeLayer()
        outline.frame = layer.bounds
        outline.path = Self.outline(way, edge: edge)
        outline.fillColor = UIColor.black.cgColor
        layer.mask = outline
        for _ in 0 ..< Self.count {
            let piece = CAShapeLayer()
            piece.frame = layer.bounds
            piece.path = way.path
            piece.fillColor = nil
            piece.lineWidth = Self.stroke
            piece.lineCap = .round
            piece.lineJoin = .round
            layer.addSublayer(piece)
            pieces.append(piece)
        }
    }

    // MARK: The way

    /// Clockwise from the top's right end: round the right side and the bottom, up the edge.
    private struct Way {
        let path: CGPath
        /// The card it goes round (its bottom out of sight for one seen in part), and its corners.
        let size: CGSize, radius: CGFloat
        /// All of it, to the edge's upper tip.
        let length: CGFloat
        /// Where the edge begins (seen in part: where it comes into sight, or a little before).
        let low: CGFloat

        init(_ seen: CGSize, radius: CGFloat, whole: Bool, inset: CGFloat) {
            // A card seen in part: the way turns back out of sight, its corners as well.
            let size = CGSize(width: seen.width, height: whole ? seen.height : seen.height + radius + 8)
            let r = max(1, radius - inset), arc = r * .pi / 2
            let across = max(0, size.width - 2 * radius), side = max(0, size.height - 2 * radius)
            let right = size.width - radius, foot = size.height - radius
            let path = CGMutablePath()
            path.move(to: CGPoint(x: right, y: inset))
            path.addArc(center: CGPoint(x: right, y: radius), radius: r, startAngle: -.pi / 2, endAngle: 0, clockwise: false)
            path.addArc(center: CGPoint(x: right, y: foot), radius: r, startAngle: 0, endAngle: .pi / 2, clockwise: false)
            path.addArc(center: CGPoint(x: radius, y: foot), radius: r, startAngle: .pi / 2, endAngle: .pi, clockwise: false)
            path.addArc(center: CGPoint(x: radius, y: radius), radius: r, startAngle: .pi, endAngle: .pi * 1.5, clockwise: false)
            // On to the very tip of the edge, as wide as the edge is past the corner.
            path.addLine(to: CGPoint(x: radius + AccentFlow.width, y: inset))
            self.path = path
            self.size = size
            self.radius = radius
            let corner = arc + side + arc + across
            length = corner + arc + side + arc + AccentFlow.width
            low = whole ? corner - AccentFlow.width : corner + arc
        }
    }

    /// What shows of the pieces: a line along the rim, as wide as the edge, thinning out to
    /// nothing at the edge's lower tip — and the edge.
    private static func outline(_ way: Way, edge: CGPath?) -> CGPath {
        let w = way.size.width, h = way.size.height, r = way.radius, line = width
        let right = w - r, foot = h - r, inner = max(0, r - line)
        let tip = CGPoint(x: r + line, y: h)
        let thin = min(44, max(0, right - tip.x))
        let path = CGMutablePath()
        path.move(to: tip)
        path.addLine(to: CGPoint(x: right, y: h))
        path.addArc(center: CGPoint(x: right, y: foot), radius: r, startAngle: .pi / 2, endAngle: 0, clockwise: true)
        path.addArc(center: CGPoint(x: right, y: r), radius: r, startAngle: 0, endAngle: -.pi / 2, clockwise: true)
        // The first of a piece comes out from nothing here (`run`), its round end behind it.
        path.addLine(to: CGPoint(x: right - line, y: 0))
        path.addLine(to: CGPoint(x: right - line, y: line))
        path.addLine(to: CGPoint(x: right, y: line))
        path.addArc(center: CGPoint(x: right, y: r), radius: inner, startAngle: -.pi / 2, endAngle: 0, clockwise: false)
        path.addArc(center: CGPoint(x: right, y: foot), radius: inner, startAngle: 0, endAngle: .pi / 2, clockwise: false)
        path.addLine(to: CGPoint(x: tip.x + thin, y: h - line))
        path.addQuadCurve(to: tip, control: CGPoint(x: tip.x + thin / 2, y: h - line))
        path.closeSubpath()
        if let edge { path.addPath(edge) }
        return path
    }

    // MARK: The train

    /// Where every piece is at one moment: along the way, its line without the round ends.
    private struct Frame {
        var pieces: [(from: CGFloat, to: CGFloat)]
    }

    private static func plan(_ way: Way, time: CFTimeInterval) -> [Frame] {
        let steps = max(2, Int((time * rate).rounded(.up)))
        // The first is a ball; each next one is longer by the same factor.
        let longest = min(260, max(90, way.length * 0.2))
        let units: [CGFloat] = (0 ..< count).map { $0 == 0 ? 0.4 : 3 * pow(longest / 3, CGFloat($0) / CGFloat(count - 1)) }
        let sum = units.reduce(0, +)
        // The clear space between two, and what their round ends take.
        let space = (way.length > 800 ? 9 : 7) + width
        let spaces = space * CGFloat(count - 1)
        // The last one's round end comes to rest on the edge's lower tip.
        let rest = way.low + stroke / 2
        // All of it waits behind the start.
        let behind = way.length * 0.3
        let ahead = Pace(0.38, 0, 0.3, 1), after = Pace(0.5, 0, 0.45, 1)
        let ends: [(head: CGFloat, tail: CGFloat)] = (0 ... steps).map { step in
            let t = CGFloat(step) / CGFloat(steps)
            return (way.length * ahead.at(t / 0.82), -behind + (rest + behind) * after.at(t))
        }
        // The spaces begin to close, the front one first, as the train draws in to what fits
        // the edge: the pieces are then never pressed shorter than they come to rest.
        let widest = ends.indices.max { ends[$0].head - ends[$0].tail < ends[$1].head - ends[$1].tail } ?? 0
        let room = way.length - rest + 2.35 * spaces
        let turn = ends.indices.first { $0 > widest && ends[$0].head - ends[$0].tail < room } ?? steps / 2
        let closing = CGFloat(turn) / CGFloat(steps), span = (1 - closing) * 0.48
        return ends.indices.map { step in
            let t = CGFloat(step) / CGFloat(steps)
            let gaps: [CGFloat] = (0 ..< count - 1).map { index in
                let from = closing + (1 - closing - span) * CGFloat(index) / CGFloat(count - 2)
                return space * (1 - smooth((t - from) / span))
            }
            let scale = max(0, ends[step].head - ends[step].tail - gaps.reduce(0, +)) / sum
            var front = ends[step].head
            var pieces: [(from: CGFloat, to: CGFloat)] = []
            for index in 0 ..< count {
                let back = front - units[index] * scale
                pieces.append((back, front))
                if index < count - 1 { front = back - gaps[index] }
            }
            return Frame(pieces: pieces)
        }
    }

    private static func smooth(_ value: CGFloat) -> CGFloat {
        let x = max(0, min(1, value))
        return x * x * (3 - 2 * x)
    }

    /// A timing curve, worked out here.
    private struct Pace {
        let x1, y1, x2, y2: CGFloat

        init(_ x1: CGFloat, _ y1: CGFloat, _ x2: CGFloat, _ y2: CGFloat) {
            (self.x1, self.y1, self.x2, self.y2) = (x1, y1, x2, y2)
        }

        func at(_ time: CGFloat) -> CGFloat {
            if time <= 0 { return 0 }
            if time >= 1 { return 1 }
            var low: CGFloat = 0, high: CGFloat = 1
            for _ in 0 ..< 24 {
                let middle = (low + high) / 2
                if Self.curve(middle, x1, x2) < time { low = middle } else { high = middle }
            }
            return Self.curve((low + high) / 2, y1, y2)
        }

        private static func curve(_ u: CGFloat, _ a: CGFloat, _ b: CGFloat) -> CGFloat {
            let v = 1 - u
            return 3 * v * v * u * a + 3 * v * u * u * b + u * u * u
        }
    }

    // MARK: Running

    /// Sets off after `delay`; `done` once the last piece is there (or the animation was cut:
    /// the app left the screen).
    func run(after delay: CFTimeInterval, done: @escaping () -> Void) {
        let start = CACurrentMediaTime() + delay
        let whole = way.length
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setCompletionBlock(done)
        for (index, piece) in pieces.enumerated() {
            let places = plan.map { $0.pieces[index] }
            // Each is nearer to the accent than the one before it, and all are there as they
            // come into the edge.
            let share = CGFloat(index) / CGFloat(Self.count - 1)
            let colours = (0 ... 24).map { step in
                let front = places[step * (places.count - 1) / 24].to
                return ColourPath.mix(own, accent, share + (1 - share) * Self.smooth(front / way.low)).cgColor
            }
            // It comes out of the corner from nothing, over its first points.
            let from = places.map { max(0, $0.from) / whole }, to = places.map { min(whole, max(0, $0.to)) / whole }
            let light = places.map { max(0, min(1, $0.to / 10)) }
            piece.strokeStart = from.last ?? 0
            piece.strokeEnd = to.last ?? 0
            piece.strokeColor = accent.cgColor
            func move(_ key: String, _ values: [Any]) {
                let move = CAKeyframeAnimation(keyPath: key)
                move.values = values
                move.duration = time
                move.beginTime = start
                move.fillMode = .backwards
                move.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
                piece.add(move, forKey: key)
            }
            move("strokeStart", from)
            move("strokeEnd", to)
            move("opacity", light)
            move("strokeColor", colours)
        }
        CATransaction.commit()
    }

    /// Cut short: what shows of it fades, over the edge that is whole already.
    func fade() {
        let layer = layer
        CATransaction.begin()
        CATransaction.setCompletionBlock { layer.removeFromSuperlayer() }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 1
        fade.toValue = 0
        fade.duration = 0.18
        layer.add(fade, forKey: "fade")
        layer.opacity = 0
        CATransaction.commit()
    }
}

/// From one colour to another by way of the hues between them (the shorter way round), not
/// through the grey that lies between two far colours otherwise.
enum ColourPath {
    static func mix(_ from: UIColor, _ to: UIColor, _ share: CGFloat) -> UIColor {
        var a = parts(from), b = parts(to)
        // White, grey and black have no hue of their own: they take the other's.
        if a.saturation < 0.08 { a.hue = b.hue }
        if b.saturation < 0.08 { b.hue = a.hue }
        var turn = b.hue - a.hue
        if turn > 0.5 { turn -= 1 }
        if turn < -0.5 { turn += 1 }
        let t = max(0, min(1, share))
        let hue = a.hue + turn * t
        return UIColor(hue: hue - floor(hue), saturation: a.saturation + (b.saturation - a.saturation) * t,
                       brightness: a.brightness + (b.brightness - a.brightness) * t, alpha: a.alpha + (b.alpha - a.alpha) * t)
    }

    private static func parts(_ colour: UIColor) -> (hue: CGFloat, saturation: CGFloat, brightness: CGFloat, alpha: CGFloat) {
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 1
        colour.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        return (h, max(0, min(1, s)), max(0, min(1, b)), a)
    }
}

extension CALayer {
    /// The colour at `path` — the layer holds `new` already — is seen going there from `old`.
    func easeColour(_ path: String, from old: CGColor?, to new: CGColor?, after delay: CFTimeInterval, over time: CFTimeInterval) {
        // Turned back half-way: `old` is what showed then.
        removeAnimation(forKey: "ease." + path)
        guard let old, let new, old != new else { return }
        let from = UIColor(cgColor: old), to = UIColor(cgColor: new)
        let ease = CAKeyframeAnimation(keyPath: path)
        // The ends exactly as they are.
        var colours: [CGColor] = [old]
        for step in 1 ... 9 { colours.append(ColourPath.mix(from, to, CGFloat(step) / 10).cgColor) }
        colours.append(new)
        ease.values = colours
        ease.duration = time
        ease.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        ease.beginTime = CACurrentMediaTime() + delay
        ease.fillMode = .backwards
        add(ease, forKey: "ease." + path)
    }
}
