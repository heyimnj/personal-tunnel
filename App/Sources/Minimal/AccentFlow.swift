import UIKit

/// PTLab 3.32 (the owner: the chosen subscription and its server should flow from their own
/// colour into the accent as the VPN connects — the subscription along its contour, «not as a
/// plain line: short bits in front, almost balls, and longer and longer behind»).
///
/// PTLab 3.35 (the owner: it was to flow out of the marker's lower left end and go round in one
/// circle; the accent was to push the old colour out, not to lie over it in pieces, with the two
/// colours taking turns in the marker; it did not feel like 120 Hz). What leaves the marker at its
/// lower end, in the subscription's own colour at first, runs along the bottom, up the right side
/// and back along the top in the accent, and comes into the marker at its upper end. There the
/// accent stands in one piece from the first moment and moves down; the old colour is only ever
/// below its front. The marker is whole all the time.
///
/// One stream carries all of the train: quicker in the middle of the way, slower at both ends. So
/// the short pieces in front run ahead first and the long ones behind catch them up at the end
/// (as Google's loading lines do), and none can ever reach another.
///
/// Between two refreshes of the screen a piece must move much less than the distance to the next
/// one, or the eye pairs it with its neighbour and the train flickers, however evenly it is drawn:
/// 3.34's moved up to 0.8 of that distance, this one a quarter of it.
///
/// All of it is Core Animation's: no code of the app runs while it plays, nothing is left after.
final class AccentFlow {
    /// Over the card, inside its rounded corners. The card's marker is to be hidden meanwhile: it
    /// is drawn here, both its colours cut by one outline, so the old one cannot show at the
    /// new one's rim.
    let layer = CALayer()
    /// When the accent begins to come into the marker, and when all of it is in.
    let arrival: CFTimeInterval, time: CFTimeInterval

    private let way: Way
    private let train: Train
    private let pieces: [CAShapeLayer]
    /// The accent in the marker.
    private let filling = CAShapeLayer()
    private let own: CGColor, accent: CGColor

    /// As wide as the marker.
    private static let width: CGFloat = 4
    /// Drawn a little wider: the outline cuts it.
    private static let stroke: CGFloat = 4.6
    /// So many places a second are worked out ahead; Core Animation fills in between.
    private static let rate: Double = 60

    /// `seen`: the part of the card's height that can be seen; the way leaves out what lies past it.
    init(size: CGSize, radius: CGFloat, seen: ClosedRange<CGFloat>, from own: CGColor, to accent: CGColor) {
        self.own = own
        self.accent = accent
        // An end of the card out of sight by less than its corner is taken for one that is seen.
        let top = seen.lowerBound < radius ? 0 : seen.lowerBound.rounded()
        let bottom = max(top, size.height - seen.upperBound < radius ? size.height : seen.upperBound.rounded())
        let room = CGRect(x: 0, y: 0, width: size.width, height: bottom - top)
        // Out of sight, the card goes on far enough for its corners to be there.
        let above = top > 0 ? radius + 8 : 0, below = bottom < size.height ? radius + 8 : 0
        let card = CGRect(x: 0, y: -above, width: size.width, height: room.height + above + below)
        way = Way(card, in: room, radius: radius)
        train = Train(way)
        arrival = train.arrival
        time = train.time
        pieces = train.pieces.map { _ in CAShapeLayer() }
        layer.frame = CGRect(origin: .zero, size: size)
        let tip = radius + Self.width
        // What of the marker is out of sight keeps its colour: the list may be scrolled meanwhile.
        for (from, to) in [(0, top), (bottom, size.height)] where to > from {
            let window = CALayer(), rest = CAShapeLayer()
            window.frame = CGRect(x: 0, y: from, width: tip, height: to - from)
            window.masksToBounds = true
            rest.frame = CGRect(x: 0, y: -from, width: tip, height: size.height)
            rest.path = SurfaceView.edgePath(height: size.height, radius: radius, outset: 0.5)
            rest.fillColor = own
            window.addSublayer(rest)
            layer.addSublayer(window)
        }
        let stage = CALayer(), outline = CAShapeLayer(), ground = CALayer()
        stage.frame = room.offsetBy(dx: 0, dy: top)
        stage.masksToBounds = above + below > 0
        outline.frame = room
        outline.path = Self.outline(card, radius: radius)
        stage.mask = outline
        // The marker as it was, for the accent to come over.
        ground.frame = CGRect(x: 0, y: 0, width: tip, height: room.height)
        ground.backgroundColor = own
        stage.addSublayer(ground)
        for line in [filling] + pieces {
            line.frame = room
            line.path = way.path
            line.fillColor = nil
            line.lineWidth = Self.stroke
            line.lineCap = .round
            line.lineJoin = .round
            line.strokeColor = accent
            stage.addSublayer(line)
        }
        layer.addSublayer(stage)
    }

    // MARK: The way

    /// From the marker's lower tip along the bottom, up the right side and back along the top to its
    /// upper tip; then down the marker.
    private struct Way {
        let path: CGPath
        /// To the marker's upper tip, and all of it.
        let round: CGFloat, length: CGFloat

        /// `room`: what is seen of the card. An end of it out of sight is left out, the way going
        /// on from one side to the other.
        init(_ card: CGRect, in room: CGRect, radius: CGFloat) {
            let inset = AccentFlow.width / 2, r = max(1, radius - inset), arc = r * .pi / 2
            let left = card.minX + radius, right = max(left + AccentFlow.width, card.maxX - radius)
            let up = card.minY + radius, down = max(up, card.maxY - radius)
            let head = card.minY >= room.minY - 0.5, foot = card.maxY <= room.maxY + 0.5
            let top = head ? up : min(down, max(up, room.minY)), bottom = foot ? down : max(top, min(down, room.maxY))
            let tip = left + AccentFlow.width
            let path = CGMutablePath()
            var length: CGFloat = 0
            if foot {
                path.move(to: CGPoint(x: tip, y: card.maxY - inset))
                path.addLine(to: CGPoint(x: right, y: card.maxY - inset))
                path.addArc(center: CGPoint(x: right, y: down), radius: r, startAngle: .pi / 2, endAngle: 0, clockwise: true)
                length += right - tip + arc
            } else {
                path.move(to: CGPoint(x: right + r, y: bottom))
            }
            path.addLine(to: CGPoint(x: right + r, y: top))
            length += bottom - top
            if head {
                path.addArc(center: CGPoint(x: right, y: up), radius: r, startAngle: 0, endAngle: -.pi / 2, clockwise: true)
                path.addLine(to: CGPoint(x: tip, y: card.minY + inset))
                length += arc + right - tip
            }
            round = length
            if head {
                path.addLine(to: CGPoint(x: left, y: card.minY + inset))
                path.addArc(center: CGPoint(x: left, y: up), radius: r, startAngle: -.pi / 2, endAngle: -.pi, clockwise: true)
                length += AccentFlow.width + arc
            } else {
                path.move(to: CGPoint(x: left - r, y: top))
            }
            path.addLine(to: CGPoint(x: left - r, y: bottom))
            length += bottom - top
            if foot {
                path.addArc(center: CGPoint(x: left, y: down), radius: r, startAngle: .pi, endAngle: .pi / 2, clockwise: true)
                path.addLine(to: CGPoint(x: tip, y: card.maxY - inset))
                length += arc + AccentFlow.width
            }
            self.path = path
            self.length = length
        }
    }

    /// What shows: a line along the rim, as wide as the marker, thinning out to nothing at the
    /// marker's two tips — and the marker. So the accent is nowhere wider than the marker.
    private static func outline(_ card: CGRect, radius r: CGFloat) -> CGPath {
        let right = card.maxX - r, up = card.minY + r, down = card.maxY - r
        let tip = card.minX + r + width, thin = min(44, max(0, right - tip)), inner = max(0, r - width)
        let path = CGMutablePath()
        path.move(to: CGPoint(x: tip, y: card.maxY))
        path.addLine(to: CGPoint(x: right, y: card.maxY))
        path.addArc(center: CGPoint(x: right, y: down), radius: r, startAngle: .pi / 2, endAngle: 0, clockwise: true)
        path.addLine(to: CGPoint(x: card.maxX, y: up))
        path.addArc(center: CGPoint(x: right, y: up), radius: r, startAngle: 0, endAngle: -.pi / 2, clockwise: true)
        path.addLine(to: CGPoint(x: tip, y: card.minY))
        path.addQuadCurve(to: CGPoint(x: tip + thin, y: card.minY + width), control: CGPoint(x: tip + thin / 2, y: card.minY + width))
        path.addLine(to: CGPoint(x: right, y: card.minY + width))
        path.addArc(center: CGPoint(x: right, y: up), radius: inner, startAngle: -.pi / 2, endAngle: 0, clockwise: false)
        path.addLine(to: CGPoint(x: card.maxX - width, y: down))
        path.addArc(center: CGPoint(x: right, y: down), radius: inner, startAngle: 0, endAngle: .pi / 2, clockwise: false)
        path.addLine(to: CGPoint(x: tip + thin, y: card.maxY - width))
        path.addQuadCurve(to: CGPoint(x: tip, y: card.maxY), control: CGPoint(x: tip + thin / 2, y: card.maxY - width))
        path.closeSubpath()
        path.addPath(SurfaceView.edgePath(height: card.height, radius: r, outset: 0.5), transform: CGAffineTransform(translationX: card.minX, y: card.minY))
        return path
    }

    // MARK: The train

    /// The pieces, each longer than the one before it, and the stream they are carried by.
    private struct Train {
        /// How far behind the train's front each begins, and its length, where the stream is slow
        /// (at both ends of the way).
        let pieces: [(behind: CGFloat, length: CGFloat)]
        /// The front to the last one's end.
        let length: CGFloat
        let time: CFTimeInterval, arrival: CFTimeInterval
        /// The way round, and what the stream takes for it: a point left to itself goes `round` while
        /// one at the ends' speed would go `course`.
        private let round: CGFloat, course: CGFloat

        /// So much quicker the stream is half-way.
        private static let swell: CGFloat = 0.55
        private static let lengths: [CGFloat] = [5, 8, 12, 18, 27, 40]
        private static let gaps: [CGFloat] = [18, 16, 14, 12, 11]

        init(_ way: Way) {
            // A tall card seen open has a longer marker to fill: so is the train.
            let whole = Self.lengths.reduce(0, +) + Self.gaps.reduce(0, +)
            let scale = max(1, min(2.4, (way.length - way.round) / (1.5 * whole)))
            var behind: CGFloat = 0
            var pieces: [(behind: CGFloat, length: CGFloat)] = []
            for (index, length) in Self.lengths.enumerated() {
                pieces.append((behind, length * scale))
                behind += (length + (index < Self.gaps.count ? Self.gaps[index] : 0)) * scale
            }
            self.pieces = pieces
            length = behind
            round = way.round
            course = way.round / sqrt(1 + Self.swell)
            // 1.6 s round a closed card (760); a longer way takes longer, though not in proportion.
            time = min(2.3, max(1.3, 1.6 * pow(Double(course + length) / 760, 0.5)))
            var share: Double = 0
            while share < 1, Self.pace(CGFloat(share)) * (course + length) < course { share += 1.0 / 240 }
            arrival = time * share
        }

        /// How far the front has come at a share of the time, in the stream's own measure.
        func front(_ share: CGFloat) -> CGFloat { Self.pace(share) * (course + length) }

        /// Where on the way that is (before its start and past the marker's tip: at the ends' speed).
        func place(_ point: CGFloat) -> CGFloat {
            if point <= 0 { return point }
            if point >= course { return round + point - course }
            let turn = CGFloat.pi * point / course
            return round / .pi * atan2(sin(turn), sqrt(1 + Self.swell) * cos(turn))
        }

        /// The share of the marker the accent has taken.
        func filled(_ front: CGFloat) -> CGFloat { max(0, min(1, (front - course) / length)) }

        /// From rest to an even speed and back to rest.
        private static func pace(_ share: CGFloat) -> CGFloat {
            let start: CGFloat = 0.24, stop: CGFloat = 0.3
            func ramp(_ x: CGFloat) -> CGFloat { x * x * x - x * x * x * x / 2 }
            let whole = 1 - (start + stop) / 2
            if share <= 0 { return 0 }
            if share >= 1 { return 1 }
            if share < start { return start * ramp(share / start) / whole }
            if share > 1 - stop { return 1 - stop * ramp((1 - share) / stop) / whole }
            return (share - start / 2) / whole
        }
    }

    // MARK: Running

    /// Sets off after `delay`; `done` once the last piece is in (or the animation was cut: the app
    /// left the screen).
    func run(after delay: CFTimeInterval, done: @escaping () -> Void) {
        let start = CACurrentMediaTime() + delay
        let steps = max(2, Int((time * Self.rate).rounded(.up)))
        let fronts = (0 ... steps).map { train.front(CGFloat($0) / CGFloat(steps)) }
        let round = way.round, whole = way.length, cap = Self.stroke / 2
        func move(_ line: CAShapeLayer, _ key: String, _ values: [Any], at times: [CGFloat]? = nil) {
            let move = CAKeyframeAnimation(keyPath: key)
            move.values = values
            move.keyTimes = times.map { $0.map { NSNumber(value: Double($0)) } }
            move.duration = time
            move.beginTime = start
            move.fillMode = .backwards
            move.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
            line.add(move, forKey: key)
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setCompletionBlock(done)
        for (piece, part) in zip(pieces, train.pieces) {
            // Its line, without the round ends: from the marker's one tip to its other.
            let ends = fronts.map { front -> (from: CGFloat, to: CGFloat) in
                let to = train.place(front - part.behind) - cap, from = train.place(front - part.behind - part.length) + cap
                let middle = (from + to) / 2
                return (min(from, middle), max(to, middle))
            }
            move(piece, "strokeStart", ends.map { max(0, min(round, $0.from)) / whole })
            move(piece, "strokeEnd", ends.map { max(0, min(round, $0.to)) / whole })
            move(piece, "opacity", ends.map { ($0.to > 0 && $0.from < round ? 1 : 0) as CGFloat })
            // Out in the subscription's own colour, in the accent soon after.
            let turn = [0.04, 0.14].map { (share: CGFloat) -> CGFloat in
                CGFloat(ends.firstIndex { ($0.from + $0.to) / 2 > share * round } ?? steps) / CGFloat(steps)
            }
            move(piece, "strokeColor", [own, own, accent, accent], at: [0] + turn + [1])
            piece.strokeStart = round / whole
            piece.strokeEnd = round / whole
            piece.opacity = 0
        }
        let filled = fronts.map { train.filled($0) }
        move(filling, "strokeEnd", filled.map { (round + (whole - round) * $0) / whole })
        move(filling, "opacity", filled.map { ($0 > 0 ? 1 : 0) as CGFloat })
        filling.strokeStart = round / whole
        filling.strokeEnd = 1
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

extension CALayer {
    /// The colour at `path` — the layer holds `new` already — is seen going there from `old`.
    func easeColour(_ path: String, from old: CGColor?, to new: CGColor?, after delay: CFTimeInterval, over time: CFTimeInterval) {
        // Turned back half-way: `old` is what showed then.
        removeAnimation(forKey: "ease." + path)
        guard let old, let new, old != new else { return }
        let ease = CABasicAnimation(keyPath: path)
        ease.fromValue = old
        ease.toValue = new
        ease.duration = time
        ease.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        ease.beginTime = CACurrentMediaTime() + delay
        ease.fillMode = .backwards
        add(ease, forKey: "ease." + path)
    }
}
