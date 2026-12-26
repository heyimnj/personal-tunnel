import UIKit

/// PTLab 3.32 (the owner: the chosen subscription and its server should flow from their own
/// colour into the accent as the VPN connects — the subscription along its contour, «not as a
/// plain line: short bits in front, almost balls, and longer and longer behind»).
///
/// PTLab 3.35 (the owner: it was to flow out of the marker's lower left end and go round in one
/// circle; the accent was to push the old colour out, not to lie over it in pieces). What leaves
/// the marker at its lower end, in the subscription's own colour at first, goes along the bottom, up
/// the right side and back along the top in the accent, and comes into the marker at its upper
/// end. There the accent stands in one piece from the first moment and moves down; the old colour
/// is only ever below its front. The marker is whole all the time.
///
/// PTLab 3.36 (the owner: it lags, its bits are torn; take a known animation's way of working
/// whole): it moves as the ring round a story does while it loads (Instagram, Telegram).
/// Until now each bit ran the whole way by itself. Something that runs round a card in a second and a
/// half goes 6–9 pt between two refreshes of the screen, further than the short bits were long,
/// and the eye saw them jump, however evenly they were drawn. In such a ring the bits hardly
/// move: they stand in places at one distance from each other, all of them drifting on together
/// (1.4 pt a refresh), and what runs is a wave through the places. In each a ball swells as the
/// wave comes, grows into a dash, and the dashes meet in one line; the line is taken up from its
/// other end. So there are balls in front, longer and longer dashes behind them and a line last,
/// the front runs ahead, and the end catches it up at the marker.
///
/// The bits are as wide as the marker all the way (the owner: at the marker's ends they narrowed);
/// only the accent that stays in the marker is cut by its shape.
///
/// All of it is Core Animation's: no code of the app runs while it plays, nothing is left after.
final class AccentFlow {
    /// Over the card, inside its rounded corners. The card's marker is to be hidden meanwhile: it
    /// is drawn here.
    let layer = CALayer()
    /// When the accent begins to come into the marker, and when all of it is in.
    let arrival: CFTimeInterval, time: CFTimeInterval

    private let pieces: [(piece: Wave.Piece, line: CAShapeLayer)]
    /// The accent in the marker, and how much of the marker it has taken.
    private let filling = CAShapeLayer()
    private let filled: Track

    /// The marker's.
    private static let width: CGFloat = 4
    /// So much further out than the card's rim, for the card's own corner to cut: smoothed twice
    /// along one line, the rim would show through.
    private static let over: CGFloat = 0.3
    /// How far from the marker's corner the own colour begins to turn into the accent, and over
    /// how much of the way.
    private static let turn: (after: CGFloat, over: CGFloat) = (10, 70)

    /// `seen`: the part of the card's height that can be seen; the way leaves out what lies past it.
    init(size: CGSize, radius: CGFloat, seen: ClosedRange<CGFloat>, from own: CGColor, to accent: CGColor) {
        // An end of the card out of sight by less than its corner is taken for one that is seen.
        let top = seen.lowerBound < radius ? 0 : seen.lowerBound.rounded()
        let bottom = max(top, size.height - seen.upperBound < radius ? size.height : seen.upperBound.rounded())
        let room = CGRect(x: 0, y: 0, width: size.width, height: bottom - top)
        let head = top <= 0, foot = bottom >= size.height
        let round = Way.round(room, radius: radius, head: head, foot: foot)
        let marker = Way.marker(room, radius: radius, head: head, foot: foot)
        // The marker's upper corner is on both.
        let corner = head ? (radius - Way.inset) * .pi / 2 + Self.width : 0
        let wave = Wave(way: round.length, tip: round.length - corner, marker: marker.length)
        arrival = wave.arrival
        time = wave.time
        filled = wave.filled
        pieces = wave.pieces.map { piece in
            let line = CAShapeLayer()
            // Its own stretch of the way only: the less there is to draw anew at every refresh.
            line.path = round.path(from: piece.reach.lowerBound, to: piece.reach.upperBound)
            line.fillColor = nil
            line.strokeColor = accent
            line.lineWidth = Self.width + Self.over
            line.lineCap = .round
            line.lineJoin = .round
            line.opacity = 0
            return (piece, line)
        }
        layer.frame = CGRect(origin: .zero, size: size)
        let tip = radius + Self.width
        func edge(_ colour: CGColor, from y: CGFloat) -> CAShapeLayer {
            let edge = CAShapeLayer()
            edge.frame = CGRect(x: 0, y: -y, width: tip, height: size.height)
            edge.path = SurfaceView.edgePath(height: size.height, radius: radius, outset: 0.5)
            edge.fillColor = colour
            return edge
        }
        // What of the marker is out of sight keeps its colour: the list may be scrolled meanwhile.
        for (from, to) in [(0, top), (bottom, size.height)] where to > from {
            let window = CALayer()
            window.frame = CGRect(x: 0, y: from, width: tip, height: to - from)
            window.masksToBounds = true
            window.addSublayer(edge(own, from: from))
            layer.addSublayer(window)
        }
        let stage = CALayer()
        stage.frame = room.offsetBy(dx: 0, dy: top)
        stage.masksToBounds = !head || !foot
        // The marker as it was, for the accent to come into.
        let ground = CALayer()
        ground.frame = CGRect(x: 0, y: 0, width: tip, height: room.height)
        ground.backgroundColor = own
        ground.mask = edge(accent, from: top)
        filling.path = marker.path(from: 0, to: marker.length)
        filling.fillColor = nil
        filling.strokeColor = accent
        filling.lineWidth = Self.width + 2
        filling.lineCap = .round
        filling.lineJoin = .round
        ground.addSublayer(filling)
        stage.addSublayer(ground)
        // The bits are holes in a cover: the colours stand behind it, each in its place, so bits that
        // meet are one line, with no seams.
        let stream = CALayer(), holes = CALayer()
        stream.frame = room
        stream.backgroundColor = accent
        if foot {
            let turn = CAGradientLayer(), from = radius + Self.turn.after, width = from + Self.turn.over
            turn.frame = CGRect(x: 0, y: room.height - tip, width: width, height: tip)
            turn.colors = [own, own, accent]
            turn.locations = [0, NSNumber(value: Double(from / width)), 1]
            turn.startPoint = CGPoint(x: 0, y: 0.5)
            turn.endPoint = CGPoint(x: 1, y: 0.5)
            stream.addSublayer(turn)
        }
        holes.frame = room
        for (_, line) in pieces { holes.addSublayer(line) }
        stream.mask = holes
        stage.addSublayer(stream)
        layer.addSublayer(stage)
    }

    // MARK: The way

    /// A line along the card's rim, half a marker's width in.
    private struct Way {
        private enum Part {
            case line(CGPoint, CGPoint)
            /// A quarter of a circle from an angle on, against the clock's hands as the card is seen.
            case corner(CGPoint, CGFloat, CGFloat)
        }

        private var parts: [(part: Part, length: CGFloat)] = []
        private(set) var length: CGFloat = 0

        static let inset = (AccentFlow.width - AccentFlow.over) / 2
        /// An end of the card out of sight: the way goes on past what is seen, round ends and all.
        private static let past: CGFloat = 6

        private mutating func line(_ from: CGPoint, _ to: CGPoint) { add(.line(from, to), hypot(to.x - from.x, to.y - from.y)) }

        private mutating func corner(_ centre: CGPoint, _ radius: CGFloat, from angle: CGFloat) { add(.corner(centre, radius, angle), radius * .pi / 2) }

        private mutating func add(_ part: Part, _ length: CGFloat) {
            guard length > 0 else { return }
            parts.append((part, length))
            self.length += length
        }

        /// From the marker, at its lower corner, along the bottom, up the right side and back along the
        /// top into its upper corner. `head`, `foot`: that end of the card is seen; one that is not
        /// is left out.
        static func round(_ room: CGRect, radius: CGFloat, head: Bool, foot: Bool) -> Way {
            let r = max(1, radius - inset), left = room.minX + radius, right = max(left, room.maxX - radius)
            let up = head ? room.minY + radius : room.minY - past, down = foot ? max(up, room.maxY - radius) : room.maxY + past
            var way = Way()
            if foot {
                way.corner(CGPoint(x: left, y: down), r, from: .pi)
                way.line(CGPoint(x: left, y: down + r), CGPoint(x: right, y: down + r))
                way.corner(CGPoint(x: right, y: down), r, from: .pi / 2)
            }
            way.line(CGPoint(x: right + r, y: down), CGPoint(x: right + r, y: up))
            if head {
                way.corner(CGPoint(x: right, y: up), r, from: 0)
                way.line(CGPoint(x: right, y: up - r), CGPoint(x: left, y: up - r))
                way.corner(CGPoint(x: left, y: up), r, from: -.pi / 2)
            }
            return way
        }

        /// Down the marker, from its upper tip to its lower one.
        static func marker(_ room: CGRect, radius: CGFloat, head: Bool, foot: Bool) -> Way {
            let r = max(1, radius - inset), left = room.minX + radius, tip = left + AccentFlow.width
            let up = head ? room.minY + radius : room.minY - past, down = foot ? max(up, room.maxY - radius) : room.maxY + past
            var way = Way()
            if head {
                way.line(CGPoint(x: tip, y: up - r), CGPoint(x: left, y: up - r))
                way.corner(CGPoint(x: left, y: up), r, from: -.pi / 2)
            }
            way.line(CGPoint(x: left - r, y: up), CGPoint(x: left - r, y: down))
            if foot {
                way.corner(CGPoint(x: left, y: down), r, from: .pi)
                way.line(CGPoint(x: left, y: down + r), CGPoint(x: tip, y: down + r))
            }
            return way
        }

        func path(from: CGFloat, to: CGFloat) -> CGPath {
            let path = CGMutablePath()
            var start: CGFloat = 0
            for (part, length) in parts {
                let a = max(0, from - start), b = min(length, to - start)
                start += length
                guard b > a else { continue }
                switch part {
                case let .line(p, q):
                    func at(_ s: CGFloat) -> CGPoint { CGPoint(x: p.x + (q.x - p.x) * s / length, y: p.y + (q.y - p.y) * s / length) }
                    if path.isEmpty { path.move(to: at(a)) }
                    path.addLine(to: at(b))
                case let .corner(centre, radius, angle):
                    path.addArc(center: centre, radius: radius, startAngle: angle - a / radius, endAngle: angle - b / radius, clockwise: true)
                }
            }
            return path
        }
    }

    // MARK: The wave

    /// A value over a time of its own: the points between which it changes evenly.
    private struct Track {
        private(set) var times: [CFTimeInterval], values: [CGFloat]

        /// Of the values given, those that keep every other within `slack` of the line between them:
        /// there are dozens of bits, and Core Animation has to be told all of it at once.
        init(_ times: [CFTimeInterval], _ values: [CGFloat], slack: CGFloat) {
            var kept = [0]
            func keep(_ from: Int, _ to: Int) {
                var worst = slack, at: Int?
                for index in from + 1 ..< max(from + 1, to) {
                    let share = CGFloat((times[index] - times[from]) / (times[to] - times[from]))
                    let off = abs(values[index] - values[from] - (values[to] - values[from]) * share)
                    if off > worst {
                        worst = off
                        at = index
                    }
                }
                guard let at else { kept.append(to); return }
                keep(from, at)
                keep(at, to)
            }
            if values.count > 1 { keep(0, values.count - 1) }
            self.times = kept.map { times[$0] }
            self.values = kept.map { values[$0] }
        }
    }

    private struct Wave {
        /// One bit, from its first moment to its last. Its ends are shares of `reach`, the stretch of
        /// the way it is ever on.
        struct Piece {
            let birth: CFTimeInterval, life: CFTimeInterval
            let reach: ClosedRange<CGFloat>
            let from: Track, to: Track
            /// Shares of the full width; nil: it has that all along.
            let width: Track?
        }

        private(set) var pieces: [Piece] = []
        let time: CFTimeInterval, arrival: CFTimeInterval
        /// The share of the marker the accent has taken.
        let filled: Track

        /// From one place to the next: the length of a dash as it meets the one before it.
        private static let pitch: CGFloat = 26
        /// All places move on at this speed, and come to it in this time.
        private static let drift: (speed: CGFloat, start: CGFloat) = (170, 0.25)
        /// A ball is there in this time, and in this time begins and ends growing into a dash.
        private static let swell: CGFloat = 0.16, growth: (after: CGFloat, over: CGFloat) = (0.03, 0.5)
        /// A new ball comes from so far behind its place, in this time: the smallest are a little
        /// quicker than those behind them.
        private static let slide: (by: CGFloat, over: CGFloat) = (10, 0.35)
        /// Over the last part of the way, from this share of it, they grow up to so much faster: it is one
        /// line that comes into the marker.
        private static let haste: (from: CGFloat, by: CGFloat) = (0.6, 0.8)
        /// The accent in the marker goes on where the balls would be half there: this far behind the
        /// wave's front.
        private static let late: CFTimeInterval = 0.09
        /// The line begins to be taken up at this share of the time.
        private static let rear: CGFloat = 0.32
        private static let rate: Double = 120

        /// `tip`: where on the way the marker's upper tip is.
        init(way: CGFloat, tip: CGFloat, marker: CGFloat) {
            // 2.2 s for a closed card; a longer way takes longer, though not in proportion.
            let all = tip + marker, time = min(2.8, max(1.9, 2.2 * Double(all / 900).squareRoot()))
            func front(_ t: CFTimeInterval) -> CGFloat { all * Self.pace(CGFloat(t / time), 0.2, 0.42) }
            func rear(_ t: CFTimeInterval) -> CGFloat { way * Self.pace((CGFloat(t / time) - Self.rear) / (1 - Self.rear), 0.36, 0.36) }
            func drift(_ t: CFTimeInterval) -> CGFloat {
                let t = CGFloat(t), start = Self.drift.start
                return Self.drift.speed * (t < start ? t * t / (2 * start) : t - start / 2)
            }
            let steps = Int((time * Self.rate).rounded(.up)), step = time / Double(steps)
            // The line that leaves the marker first; then a bit in every place as the front comes to it.
            if let line = Self.piece(from: 0, to: time, step: step, way: way, rear: rear, { (0, drift($0), 1) }) { pieces.append(line) }
            var place: CGFloat = 0, moment = 0
            while moment < steps {
                let now = Double(moment) * step, short = place + drift(now) - front(now)
                guard short <= 0 else { moment += 1; continue }
                // Between two steps: where exactly.
                let last = max(0, now - step), missed = place + drift(last) - front(last)
                let birth = missed > 0 ? now - step * Double(-short / (missed - short)) : now
                let start = place + drift(birth), first = place == 0
                // None in the marker: there the accent is in one piece.
                guard start < tip else { break }
                let haste = 1 + Self.haste.by * max(0, start / tip - Self.haste.from) / (1 - Self.haste.from)
                let here = place
                let piece = Self.piece(from: birth, to: time, step: step, way: way, rear: rear) { t in
                    let age = CGFloat(t - birth)
                    let from = here + drift(t) - (first ? 0 : Self.slide.by * (1 - Self.ease(age / Self.slide.over)))
                    let length = Self.pitch * Self.ease((age - Self.growth.after) * haste / Self.growth.over)
                    return (from, from + length, first ? 1 : Self.ease(age / Self.swell))
                }
                if let piece { pieces.append(piece) }
                place += Self.pitch
            }
            let times = (0 ... steps).map { Double($0) * step }
            let taken = times.map { max(0, min(1, (front($0 - Self.late * (1 - $0 / time)) - tip) / marker)) }
            filled = Track(times, taken, slack: 0.001)
            arrival = times.last { front($0 - Self.late) <= tip } ?? 0
            self.time = time
        }

        /// `shape`: where the bit begins and ends and how wide it is, a share, at a time. It is
        /// taken up from behind as the line's end, `rear`, comes along, and is gone once it is past.
        private static func piece(from birth: CFTimeInterval, to end: CFTimeInterval, step: CFTimeInterval, way: CGFloat, rear: (CFTimeInterval) -> CGFloat, _ shape: (CFTimeInterval) -> (from: CGFloat, to: CGFloat, width: CGFloat)) -> Piece? {
            var times: [CFTimeInterval] = [], from: [CGFloat] = [], to: [CGFloat] = [], width: [CGFloat] = []
            var t = birth
            while true {
                let now = shape(t), gone = rear(t), start = min(way, max(0, now.from, gone))
                times.append(t - birth)
                from.append(start)
                // A line of no length is not drawn, round ends or not.
                to.append(max(start + 0.2, min(way, now.to)))
                width.append(now.width)
                if t >= end || now.from >= way || gone > 0 && gone >= now.to { break }
                t = min(end, t + step)
            }
            guard times.count > 1, let life = times.last, let low = from.min(), let high = to.max() else { return nil }
            let reach = low ... high, long = high - low
            func track(_ values: [CGFloat]) -> Track { Track(times, values.map { ($0 - low) / long }, slack: 0.05 / long) }
            let full = width.allSatisfy { $0 >= 1 }
            return Piece(birth: birth, life: life, reach: reach, from: track(from), to: track(to), width: full ? nil : Track(times, width, slack: 0.01))
        }

        /// From rest to an even speed over `start` of the time and back to rest over `stop` of it.
        private static func pace(_ share: CGFloat, _ start: CGFloat, _ stop: CGFloat) -> CGFloat {
            func ramp(_ x: CGFloat) -> CGFloat { x * x * x - x * x * x * x / 2 }
            let whole = 1 - (start + stop) / 2
            if share <= 0 { return 0 }
            if share >= 1 { return 1 }
            if share < start { return start * ramp(share / start) / whole }
            if share > 1 - stop { return 1 - stop * ramp((1 - share) / stop) / whole }
            return (share - start / 2) / whole
        }

        private static func ease(_ share: CGFloat) -> CGFloat {
            let x = max(0, min(1, share))
            return x * x * (3 - 2 * x)
        }
    }

    // MARK: Running

    /// Sets off after `delay`; `done` once all of it is in (or the animation was cut: the app left
    /// the screen).
    func run(after delay: CFTimeInterval, done: @escaping () -> Void) {
        let start = CACurrentMediaTime() + delay
        let refresh = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
        func change(_ key: String, _ track: Track, over life: CFTimeInterval, times factor: CGFloat = 1) -> CAKeyframeAnimation {
            let change = CAKeyframeAnimation(keyPath: key)
            change.values = track.values.map { $0 * factor }
            change.keyTimes = track.times.map { NSNumber(value: $0 / life) }
            change.duration = life
            change.preferredFrameRateRange = refresh
            return change
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setCompletionBlock(done)
        for (piece, line) in pieces {
            // It is there for its life only.
            let shown = CABasicAnimation(keyPath: "opacity")
            shown.fromValue = 1
            shown.toValue = 1
            shown.duration = piece.life
            var changes: [CAAnimation] = [shown, change("strokeStart", piece.from, over: piece.life), change("strokeEnd", piece.to, over: piece.life)]
            if let width = piece.width { changes.append(change("lineWidth", width, over: piece.life, times: line.lineWidth)) }
            let life = CAAnimationGroup()
            life.animations = changes
            life.duration = piece.life
            life.beginTime = start + piece.birth
            life.preferredFrameRateRange = refresh
            line.add(life, forKey: "life")
        }
        let fill = change("strokeEnd", filled, over: time)
        fill.beginTime = start
        fill.fillMode = .backwards
        filling.add(fill, forKey: "strokeEnd")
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
