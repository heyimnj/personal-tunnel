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
/// PTLab 3.36: the bits are as wide as the marker all the way (the owner: at the marker's ends they
/// narrowed); only the accent that stays in the marker is cut by its shape.
///
/// PTLab 3.37 (the owner: rather slow, and it still seems to lag). The recordings told why, though no
/// frame of either came late. 3.35's bits were shorter than the way they went between two refreshes of the
/// screen: the eye saw them jump. 3.36 took the ring round a loading story for its model, places that hardly move
/// and a wave through them: the front of such a wave goes a whole place at a time, 25 pt fourteen
/// times a second, and that looks like a lag of its own. Now it is one train (`Train`): all of it runs, its
/// bits no nearer to each other than what they go in two refreshes, and each end is as soft as a
/// camera would take it — spread over the way it goes in one refresh, so that there are no steps
/// for the eye to see.
///
/// While the card stands, all that is to come is drawn ahead, as one picture: along it the way round the
/// card, down it the time. Each piece of the rim looks at its own stretch of the way through a slit
/// as high as one moment, and the slits go down the picture together. That is Core Animation's: no
/// code of the app runs while it plays, and nothing is drawn anew at a refresh (until 3.36 the system drew
/// every line again, eight thousandths of a second each time to do it in).
///
/// And it runs on while the card opens or closes (the owner: that had always been trouble — it was cut
/// short, was gone, began anew). `Train` knows where everything is and how it goes on from there on a
/// card of any height, and the height of the card is the list's, new at every frame: so for these
/// frames the picture has a single row, drawn for each. Once the card stands, the rest of
/// the run is drawn ahead again.
final class AccentFlow: NSObject {
    /// Over the card, of its shape by itself. The card's marker is to be hidden meanwhile: it
    /// is drawn here.
    let layer = CALayer()

    private var train: Train
    private let paint: Paint
    private var height: CGFloat
    private let seen: () -> ClosedRange<CGFloat>
    /// The marker as it was, for the accent to come into; the rest of the rim.
    private let ground = CALayer(), rim = CALayer()
    private let shape = CAShapeLayer(), frame = CALayer()
    /// The corners of both and what lies between them: at the card's upper end, at its lower one.
    private let highs = [CALayer(), CALayer()], lows = [CALayer(), CALayer()]
    /// What of the marker is out of sight keeps its colour.
    private let rests = [CALayer(), CALayer()]
    private var pieces: [Piece] = []

    /// The marker's.
    private static let width: CGFloat = 4

    /// `seen`: the part of the card's height in sight, whenever it is asked for: the list may be
    /// scrolled, and an end of a long card out of sight is left out of the way.
    init(size: CGSize, radius: CGFloat, from own: CGColor, to accent: CGColor, seen: @escaping () -> ClosedRange<CGFloat>) {
        let way = Way(size, radius: radius, seen: seen())
        train = Train(way)
        paint = Paint(own, accent, corner: way.corner)
        height = size.height
        self.seen = seen
        super.init()
        for rest in rests {
            let edge = CAShapeLayer()
            edge.fillColor = own
            rest.masksToBounds = true
            rest.addSublayer(edge)
            layer.addSublayer(rest)
        }
        ground.backgroundColor = own
        shape.fillColor = accent
        ground.mask = shape
        // The pieces are deeper than the rim is wide; a frame over them leaves it alone.
        let side = 2 * radius + 2
        frame.contents = Self.frame(radius)
        frame.contentsScale = UIScreen.main.scale
        frame.contentsCenter = CGRect(x: radius / side, y: radius / side, width: 2 / side, height: 2 / side)
        rim.mask = frame
        for (holder, high, low) in [(rim, highs[0], lows[0]), (ground, highs[1], lows[1])] {
            layer.addSublayer(holder)
            holder.addSublayer(high)
            holder.addSublayer(low)
        }
        build()
        place()
        draw()
    }

    /// All of a card but what is further in than the marker is wide, for a card of any size: the corners as they
    /// are, the sides between them drawn out.
    private static func frame(_ radius: CGFloat) -> CGImage? {
        if let last = lastFrame, last.radius == radius { return last.image }
        let all = CGRect(x: 0, y: 0, width: 2 * radius + 2, height: 2 * radius + 2), format = UIGraphicsImageRendererFormat()
        format.scale = UIScreen.main.scale
        format.opaque = false
        format.preferredRange = .standard
        let image = UIGraphicsImageRenderer(size: all.size, format: format).image { context in
            let inner = max(0, radius - width)
            context.cgContext.addPath(CGPath(roundedRect: all, cornerWidth: radius, cornerHeight: radius, transform: nil))
            context.cgContext.addPath(CGPath(roundedRect: all.insetBy(dx: width, dy: width), cornerWidth: inner, cornerHeight: inner, transform: nil))
            context.cgContext.fillPath(using: .evenOdd)
        }
        guard let image = image.cgImage else { return nil }
        lastFrame = (radius, image)
        return image
    }

    private static var lastFrame: (radius: CGFloat, image: CGImage)?

    // MARK: The way

    /// The way on a card, along the middle of its rim: from the marker's lower corner along the bottom, up the
    /// right side and back along the top to the marker's upper tip, and down the marker.
    private struct Way: Equatable {
        let width: CGFloat, radius: CGFloat
        /// The card's height, and what of it the way takes in: an end that is out of sight is left out until it
        /// comes into sight. (The way has a lower end all the same, out of sight.)
        private(set) var card: CGFloat, top: CGFloat, foot: CGFloat

        static let inset = AccentFlow.width / 2
        /// Past what is seen, and past the ends of the way: nothing is left in sight.
        static let past: CGFloat = 6

        init(_ size: CGSize, radius: CGFloat, seen: ClosedRange<CGFloat>) {
            width = size.width
            self.radius = radius
            card = size.height
            top = size.height
            foot = 0
            let now = on(size.height, seen: seen)
            (top, foot) = (now.top, now.foot)
        }

        /// The same on the card as it is now.
        func on(_ height: CGFloat, seen: ClosedRange<CGFloat>) -> Way {
            var next = self
            next.card = height
            // An end out of sight by less than its corner is taken for one that is seen.
            next.top = min(top, seen.lowerBound < radius ? 0 : (seen.lowerBound - Self.past).rounded(.down))
            next.foot = min(height, max(foot, (seen.upperBound + radius + Self.past).rounded(.up)))
            return next
        }

        /// The card's upper end is on it; its lower one.
        var head: Bool { top <= 0 }
        var whole: Bool { foot >= card }
        var corner: CGFloat { (radius - Self.inset) * .pi / 2 }
        /// Where the sides begin and end on the card.
        var upper: CGFloat { head ? radius : top }
        var lower: CGFloat { max(upper, foot - radius) }
        var side: CGFloat { lower - upper }
        /// The bottom with its corners; the top is as long.
        var bottom: CGFloat { 2 * corner + width - 2 * radius }
        /// All round to the marker's side. Its upper tip and corner are on both.
        var round: CGFloat { bottom + side + (head ? bottom : 0) }
        var lead: CGFloat { head ? AccentFlow.width + corner : 0 }
        var tip: CGFloat { round - lead }
        var marker: CGFloat { lead + side + corner + AccentFlow.width }
        var all: CGFloat { tip + marker + Self.past }

        /// The height on the card of a place in the marker's side.
        func depth(_ at: CGFloat) -> CGFloat { upper + at - tip - lead }

        /// Where a place of it is when the card has another height. The bottom goes with the card's lower end and
        /// takes what is on it along; everything else stays where it is on the screen, as the servers do
        /// that the card's end uncovers. What the lower corner comes past on its way up is at the corner.
        func moved(_ at: CGFloat, to next: Way) -> CGFloat {
            if at <= bottom { return at }
            let up = at - bottom
            if up < side { return next.bottom + max(0, min(next.side, next.lower - lower + up)) }
            return min(next.all, next.tip + next.lead + depth(at) - next.upper)
        }
    }

    // MARK: The train

    /// How fast it goes on a way, and how large its bits are.
    private struct Pace {
        let speed: CGFloat, size: CGFloat
        /// The front's: the time it takes to its full speed, and the way it stops over.
        let start: CGFloat, stop: CGFloat
        /// The gaps open and close over these.
        let opening: CGFloat, closing: CGFloat
        /// The end of the line sets off when the front has gone so far, takes so long to its full speed and to
        /// stop, and is there so much later.
        let wait: CGFloat, ramp: CGFloat, lag: CGFloat

        init(_ way: Way, from start: CGFloat, screen: CGFloat) {
            // A closed card's 875 pt; a longer way takes longer, though not in proportion.
            let all = way.all - start, tip = way.tip - start
            let time = min(1.95, max(1.1, 1.35 * (all / 875).squareRoot())), run = 0.9 * time
            speed = all / run / 0.78
            self.start = 0.16 * run
            stop = 0.14 * run * speed
            // On a screen that shows every other moment of it only, larger.
            size = speed / 750 * (screen < 100 ? 1.35 : 1)
            opening = min(240 * size, tip * 0.35)
            closing = min(340 * size, tip * 0.45)
            wait = 0.3 * all
            ramp = 0.216 * time
            lag = 0.1 * time
        }

        /// The time the front needs for what is left of its way.
        func time(for left: CGFloat) -> CGFloat {
            let last = min(1, left / stop)
            return (max(0, left - stop) + stop * 2.1213 * atanh(cbrt(last) / 1.41421)) / speed
        }

        /// The share of its speed with so much left of the way it stops over: it stops softly, and in good time.
        static func brake(_ left: CGFloat) -> CGFloat {
            guard left < 1 else { return 1 }
            let more = 1 - pow(max(0, left), 2 / 3)
            return 1 - more * more
        }
    }

    /// Short bits in front, longer and longer ones behind them and a line last. The gaps open as it leaves the
    /// marker, the shortest bits a little ahead of the rest, and close before it comes to the marker again:
    /// the long ones catch up, and one line goes in. The end of the line leaves the marker later and
    /// follows all the way.
    private struct Train {
        /// Where an end is, and over what width it is spread.
        typealias End = (at: CGFloat, width: CGFloat)

        /// From the front: a bit, and the gap behind it at its widest.
        private static let bits: [(long: CGFloat, gap: CGFloat)] = [(8, 17), (13, 16), (21, 14), (34, 12), (55, 9)]
        /// How many moments of a second it is worked out for: evenly for a 120 Hz screen, and for a 60 Hz one.
        static let rate: CGFloat = 240
        /// No end is sharper than this.
        private static let softest: CGFloat = 3

        private(set) var way: Way
        private var pace: Pace
        private let start: CGFloat, screen: CGFloat
        private var front: CGFloat, rear: CGFloat = -Way.past
        /// Since the front set off, since the end of the line did, and since the front came to its end.
        private var age: CGFloat = 0, since: CGFloat = 0, rest: CGFloat = 0
        /// How far each end is from its place behind the front: the card has changed its height meanwhile.
        private var slips = [CGFloat](repeating: 0, count: 2 * bits.count + 1)
        /// The bits' from the first one's front on, the line's front, the line's end.
        private(set) var ends: [End]

        init(_ way: Way) {
            self.way = way
            // Along the marker's corner nothing of it is to be seen yet, nor along a bottom that is out of sight.
            start = way.whole ? way.corner : way.bottom
            screen = ProcessInfo.processInfo.isLowPowerModeEnabled ? 60 : CGFloat(min(120, max(60, UIScreen.main.maximumFramesPerSecond)))
            pace = Pace(way, from: start, screen: screen)
            front = start
            ends = []
            ends = places().map { ($0, Self.softest) } + [(rear, Self.softest)]
        }

        /// All of it is in the marker.
        var isIn: Bool { front >= way.all && rear >= way.round + Way.past }
        /// The accent's front on the card on its way down the marker, and its speed.
        var depth: CGFloat { front < way.tip ? -.infinity : way.depth(front) }
        var speed: CGFloat { ends[0].width * screen }

        mutating func run(for time: CFTimeInterval) {
            var left = CGFloat(min(4, time))
            while left > 0.0001, !isIn {
                step(min(left, 1 / Self.rate))
                left -= 1 / Self.rate
            }
        }

        mutating func step(_ time: CGFloat) {
            age += time
            let left = way.all - front
            if left > 0.2 {
                front = min(way.all, front + pace.speed * Self.ease(age / pace.start) * Pace.brake(left / pace.stop) * time)
            } else {
                front = way.all
                rest += time
            }
            follow(time)
            let places = places()
            var ahead = CGFloat.infinity
            for index in places.indices {
                // Each goes on to its place, none of them back or past the one in front.
                let most = (slips[index] > 0 ? 0.65 : 0.45) * pace.speed * time
                slips[index] -= max(-most, min(most, slips[index] * min(1, time / 0.09)))
                let at = min(ahead, max(ends[index].at, places[index] + slips[index]))
                slips[index] = at - places[index]
                ends[index] = (at, softness(at - ends[index].at, time))
                ahead = at
            }
            ends[places.count] = (rear, softness(rear - ends[places.count].at, time))
        }

        private func softness(_ way: CGFloat, _ time: CGFloat) -> CGFloat { max(Self.softest, way / time / screen) }

        /// The end of the line. It goes as fast as it takes to be there a little after the front.
        private mutating func follow(_ time: CGFloat) {
            if since == 0 {
                // Not before all in front of it has come out, and from where that can be seen.
                let origin = way.whole ? 0 : way.bottom
                guard front - start >= pace.wait, ends[ends.count - 2].at >= origin + 10 else { return }
                if !way.whole { rear = max(rear, origin) }
            }
            since += time
            let end = way.round + Way.past, left = end - rear
            guard left > 0.2 else { rear = end; return }
            // Some of the time it has goes into its start and its stop.
            let has = max(0.001, pace.time(for: way.all - front) + pace.lag - rest), begun = min(1, since / pace.ramp), last = min(1, has / pace.ramp)
            let wanted = last < 1 ? left * (3 - 2 * last) / (has * (1 - last / 2))
                : left / max(0.02, has - pace.ramp * (1 - begun + begun * begun * begun * (1 - begun / 2)))
            func atMost(_ speed: CGFloat) -> CGFloat { speed * Pace.brake(left / (speed * pace.ramp / 2)) }
            rear = min(end, rear + Self.ease(begun) * max(atMost(0.6 * pace.speed), min(wanted, atMost(1.6 * pace.speed))) * time)
        }

        /// Where the ends belong behind the front.
        private func places() -> [CGFloat] {
            let open = Self.ease((front - start - 20) / pace.opening) * (1 - Self.ease((front - way.tip + pace.closing) / pace.closing))
            var places: [CGFloat] = [], place = front
            for bit in Self.bits {
                places.append(place)
                place -= bit.long * pace.size
                places.append(place)
                place -= bit.gap * pace.size * open
            }
            places.append(place)
            return places
        }

        /// The card has another height.
        mutating func go(on next: Way) {
            var at = ends.map { way.moved($0.at, to: next) }
            // The lower corner on its way down draws out the bit that lies across it, never the gap between two.
            for index in stride(from: 2, to: at.count - 1, by: 2) {
                at[index] = max(at[index], at[index - 1] - (ends[index - 1].at - ends[index].at))
            }
            way = next
            pace = Pace(next, from: start, screen: screen)
            front = at[0]
            rear = at[at.count - 1]
            for (index, place) in places().enumerated() { slips[index] = at[index] - place }
            for index in at.indices { ends[index].at = at[index] }
        }

        private static func ease(_ share: CGFloat) -> CGFloat {
            let x = max(0, min(1, share))
            return x * x * (3 - 2 * x)
        }
    }

    // MARK: The picture

    /// The accent at every strength; and along the bottom, where the marker's own colour turns into it, the colour of
    /// each point of the way.
    private struct Paint {
        let shades: [UInt32], turning: [SIMD4<Float>]
        /// How far from the marker's corner it begins to turn, and over how much of the way.
        private static let turn: (after: CGFloat, over: CGFloat) = (10, 70)

        init(_ own: CGColor, _ accent: CGColor, corner: CGFloat) {
            let old = Self.parts(own), new = Self.parts(accent), after = corner + Self.turn.after
            shades = (0 ... 255).map { Self.pixel(new, Float($0) / 255) }
            turning = (0 ..< Int(after + Self.turn.over) + 2 * Picture.margin).map { column in
                let share = Float(max(0, min(1, (CGFloat(column - Picture.margin) + 0.5 - after) / Self.turn.over)))
                return old + (new - old) * share * share * (3 - 2 * share)
            }
        }

        static func pixel(_ colour: SIMD4<Float>, _ strength: Float) -> UInt32 {
            let alpha = colour.w * strength
            func byte(_ part: Float) -> UInt32 { UInt32(part * 255 + 0.5) }
            return byte(alpha) << 24 | byte(colour.x * alpha) << 16 | byte(colour.y * alpha) << 8 | byte(colour.z * alpha)
        }

        private static func parts(_ colour: CGColor) -> SIMD4<Float> {
            let plain = CGColorSpace(name: CGColorSpace.sRGB).flatMap { colour.converted(to: $0, intent: .defaultIntent, options: nil) } ?? colour
            guard let parts = plain.components, parts.count == 4 else { return [0, 0, 0, 1] }
            return SIMD4(parts.map { Float(max(0, min(1, $0))) })
        }
    }

    /// The run, or one moment of it: a point of the way to a column, a moment to a row. The marker has its own
    /// columns after the way round.
    private struct Picture {
        let image: CGImage?
        /// The columns at which the way round the card and the marker begin.
        private let round: CGFloat, marker: CGFloat
        private let columns: Int, rows: Int
        /// Some of the way past its ends, for what is between two columns there.
        static let margin = 2

        init(_ moments: [[Train.End]], _ way: Way, _ paint: Paint) {
            // The bottom is not in it while it is out of sight.
            let first = (way.whole ? 0 : Int(way.bottom)) - Self.margin, turning = way.whole ? paint.turning.count : 0
            let along = Int(way.round.rounded(.up)) + Self.margin - first, down = Int(way.marker.rounded(.up)) + 2 * Self.margin
            let columns = along + down, rows = moments.count
            self.columns = columns
            self.rows = rows
            round = -CGFloat(first)
            marker = CGFloat(along + Self.margin)
            var data = Data(count: columns * rows * 4)
            var cover = [Float](repeating: 0, count: along)
            data.withUnsafeMutableBytes { raw in
                let pixels = raw.bindMemory(to: UInt32.self)
                /// How much of the way at `place` lies before an end.
                func before(_ end: Train.End, _ place: Float) -> Float {
                    max(0, min(1, (Float(end.at) - place) / Float(end.width) + 0.5))
                }
                func place(_ column: Int) -> Float { Float(column + first) + 0.5 }
                func column(_ at: CGFloat) -> Int { Int(max(-1, min(CGFloat(along), at - CGFloat(first)))) }
                for (row, ends) in moments.enumerated() {
                    let base = row * columns, rear = ends[ends.count - 1]
                    var low = along, high = 0
                    for bit in stride(from: 0, to: ends.count - 1, by: 2) {
                        // The line has no end of its own but the rear one, and that is every bit's.
                        let front = ends[bit], back = bit + 2 < ends.count ? ends[bit + 1] : (at: rear.at - 1000, width: 1)
                        let from = max(0, column(max(back.at - back.width / 2, rear.at - rear.width / 2)) - 1)
                        let to = min(along, column(front.at + front.width / 2) + 2)
                        guard from < to else { continue }
                        for column in from ..< to { cover[column] += max(0, before(front, place(column)) - before(back, place(column))) }
                        low = min(low, from)
                        high = max(high, to)
                    }
                    if low < high {
                        for column in low ..< high {
                            let strength = min(1, cover[column]) * (1 - before(rear, place(column)))
                            cover[column] = 0
                            guard strength > 0 else { continue }
                            pixels[base + column] = column < turning ? Paint.pixel(paint.turning[column], strength) : paint.shades[Int(strength * 255 + 0.5)]
                        }
                    }
                    let filled: Train.End = (ends[0].at - way.tip, ends[0].width), full = filled.at + filled.width / 2
                    guard full > -CGFloat(Self.margin) else { continue }
                    for column in 0 ..< min(down, Int(full) + Self.margin + 2) {
                        pixels[base + along + column] = paint.shades[Int(before(filled, Float(column - Self.margin) + 0.5) * 255 + 0.5)]
                    }
                }
            }
            guard let space = CGColorSpace(name: CGColorSpace.sRGB), let provider = CGDataProvider(data: data as CFData) else { image = nil; return }
            image = CGImage(width: columns, height: rows, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: columns * 4, space: space,
                            bitmapInfo: CGBitmapInfo(rawValue: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue),
                            provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        }

        /// What a piece of the way sees of it at a moment.
        func slit(_ from: CGFloat, _ long: CGFloat, inMarker: Bool, at moment: Int) -> CGRect {
            let high = 1 / CGFloat(rows) / 64
            return CGRect(x: (from + (inMarker ? marker : round)) / CGFloat(columns), y: (CGFloat(moment) + 0.5) / CGFloat(rows) - high / 2,
                          width: long / CGFloat(columns), height: high)
        }
    }

    // MARK: The pieces

    /// A piece of the rim: one along a side, a few round a corner. Its own x goes along the way, its own y out
    /// of the card.
    private struct Piece {
        enum Part { case bottom, side, top, tip, left, end }

        let layer: CALayer, part: Part
        /// The stretch of its part of the way that it shows; nil: all of it, a side is as long as the card has it.
        let from: CGFloat, long: CGFloat?
    }

    /// How far a piece reaches across the way, and how many of them make a corner.
    private static let depth: CGFloat = 8, slices = 6

    private func build() {
        let way = train.way, r = way.radius - Way.inset, left = way.radius, right = way.width - way.radius, tip = left + Self.width, corner = way.corner
        func add(_ part: Piece.Part, _ from: CGFloat, _ long: CGFloat?, _ place: CGPoint, _ shape: CATransform3D, in holder: CALayer) {
            let piece = CALayer()
            piece.bounds = CGRect(x: 0, y: 0, width: long ?? 0, height: Self.depth)
            piece.position = place
            piece.transform = shape
            holder.addSublayer(piece)
            pieces.append(Piece(layer: piece, part: part, from: from, long: long))
        }
        // Along the top or the bottom, in a holder with the corners' centres at its height 0.
        func line(_ part: Piece.Part, _ from: CGFloat, _ start: CGFloat, _ end: CGFloat, _ y: CGFloat, in holder: CALayer) {
            add(part, from, abs(end - start), CGPoint(x: (start + end) / 2, y: y), CATransform3DMakeRotation(end > start ? 0 : .pi, 0, 0, 1), in: holder)
        }
        /// A quarter of a circle from an angle on, against the clock's hands as the card is seen.
        func turn(_ part: Piece.Part, _ from: CGFloat, _ centre: CGFloat, _ angle: CGFloat, in holder: CALayer) {
            let turn = CGFloat.pi / 2 / CGFloat(Self.slices), long = corner / CGFloat(Self.slices)
            for slice in 0 ..< Self.slices {
                let at = angle - (CGFloat(slice) + 0.5) * turn - .pi / 2
                add(part, from + CGFloat(slice) * long, long, CGPoint(x: centre, y: 0), CATransform3DConcat(Self.wedge(long, r, turn), CATransform3DMakeRotation(at, 0, 0, 1)), in: holder)
            }
        }
        turn(.bottom, 0, left, .pi, in: lows[0])
        line(.bottom, corner, left, right, r, in: lows[0])
        turn(.bottom, corner + right - left, right, .pi / 2, in: lows[0])
        add(.side, 0, nil, CGPoint(x: right + r, y: 0), CATransform3DMakeRotation(-.pi / 2, 0, 0, 1), in: rim)
        turn(.top, 0, right, 0, in: highs[0])
        line(.top, corner, right, left, -r, in: highs[0])
        turn(.top, corner + right - left, left, -.pi / 2, in: highs[0])
        line(.tip, 0, tip, left, -r, in: highs[1])
        turn(.tip, Self.width, left, -.pi / 2, in: highs[1])
        add(.left, 0, nil, CGPoint(x: left - r, y: 0), CATransform3DMakeRotation(.pi / 2, 0, 0, 1), in: ground)
        turn(.end, 0, left, .pi, in: lows[1])
        line(.end, corner, left, tip, r, in: lows[1])
    }

    /// A piece of a corner, seen from the corner's centre: its two ends lie on the card's radii, and so do its
    /// neighbours'. Nothing between them is drawn twice, as it was between straight ones laid over
    /// each other — a comb of darker lines in the soft ends of the bits — and nothing is left out.
    private static func wedge(_ long: CGFloat, _ radius: CGFloat, _ turn: CGFloat) -> CATransform3D {
        let near = radius - depth / 2 + 0.5, far = radius + depth / 2 - 0.5
        let middle = 2 * near * far / (near + far)
        var shape = CATransform3DIdentity
        shape.m11 = middle * 2 * tan(turn / 2) / long
        shape.m22 = 0
        shape.m24 = middle * (1 / far - 1 / near) / depth
        shape.m42 = middle
        return shape
    }

    /// Everything to its place on the card as it is now.
    private func place() {
        let way = train.way, tip = way.radius + Self.width, side = 2 * way.radius + 2
        let room = CGRect(x: 0, y: way.top, width: way.width, height: way.foot - way.top)
        // (Not its frame: a swiped card takes it aside.)
        layer.bounds = CGRect(x: 0, y: 0, width: way.width, height: way.card)
        layer.position = CGPoint(x: way.width / 2, y: way.card / 2)
        // Both in the card's own coordinates.
        rim.frame = room
        ground.frame = CGRect(x: 0, y: room.minY, width: tip, height: room.height)
        for holder in [rim, ground] { holder.bounds.origin = CGPoint(x: 0, y: room.minY) }
        shape.frame = ground.bounds
        shape.path = SurfaceView.edgePath(height: room.height, top: way.head ? way.radius : 0, bottom: way.whole ? way.radius : 0)
        // Its corners are at the ends of the card that are on the way; at the others it has only its sides.
        let over = way.head ? 0 : side, under = way.whole ? 0 : side
        frame.frame = CGRect(x: 0, y: room.minY - over, width: room.width, height: room.height + over + under)
        for high in highs {
            high.isHidden = !way.head
            high.position = CGPoint(x: 0, y: way.radius)
        }
        for low in lows {
            low.isHidden = !way.whole
            low.position = CGPoint(x: 0, y: way.lower)
        }
        for piece in pieces where piece.long == nil {
            piece.layer.bounds.size.width = way.side
            piece.layer.position.y = (way.upper + way.lower) / 2
        }
        for (rest, from, to) in [(rests[0], 0, way.top), (rests[1], way.foot, way.card)] {
            rest.isHidden = to <= from
            guard to > from, let edge = rest.sublayers?.first as? CAShapeLayer else { continue }
            rest.frame = CGRect(x: 0, y: from, width: tip, height: to - from)
            edge.frame = CGRect(x: 0, y: -from, width: tip, height: way.card)
            edge.path = SurfaceView.edgePath(height: way.card, radius: way.radius)
        }
    }

    /// The pieces that can be seen, each with its slit in the picture at a moment.
    private func slits(_ picture: Picture, at moment: Int) -> [(layer: CALayer, slit: CGRect)] {
        let way = train.way
        return pieces.compactMap { piece in
            let start: CGFloat, inMarker: Bool
            switch piece.part {
            case .bottom: (start, inMarker) = (0, false)
            case .side: (start, inMarker) = (way.bottom, false)
            case .top: (start, inMarker) = (way.bottom + way.side, false)
            case .tip: (start, inMarker) = (0, true)
            case .left: (start, inMarker) = (way.lead, true)
            case .end: (start, inMarker) = (way.lead + way.side, true)
            }
            if piece.layer.superlayer?.isHidden == true { return nil }
            return (piece.layer, picture.slit(start + piece.from, piece.long ?? way.side, inMarker: inMarker, at: moment))
        }
    }

    // MARK: Running

    /// The moment `train` is at.
    private var clock: CFTimeInterval = 0
    /// The rest of the run is drawn ahead and plays by itself; how many frames the card has stood still for. (Nor is it
    /// drawn ahead at the start, while the app is busy with what else the connection changes.)
    private var plays = false, still = 0
    private var done: (() -> Void)?
    /// What is beside the marker, and is to be told as the accent comes past.
    private var marks: [(place: () -> ClosedRange<CGFloat>?, told: (CFTimeInterval) -> Void)] = []

    /// `told` as the accent on its way down the marker comes to `place`, heights of the card: it is past them in so
    /// long a time.
    func tell(at place: @escaping () -> ClosedRange<CGFloat>?, _ told: @escaping (CFTimeInterval) -> Void) {
        marks.append((place, told))
    }

    /// Sets off after `delay`; `done` once all of it is in.
    func run(after delay: CFTimeInterval, done: @escaping () -> Void) {
        self.done = done
        clock = CACurrentMediaTime() + delay
        let pulse = CADisplayLink(target: self, selector: #selector(beat(_:)))
        pulse.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
        pulse.add(to: .main, forMode: .common)
        self.pulse = pulse
        #if LAB
        motion.begin()
        #endif
    }

    /// The card stands so far aside: it is being swiped.
    func move(aside: CGFloat) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.transform = CATransform3DMakeTranslation(aside, 0, 0)
        CATransaction.commit()
    }

    /// The card is this high now. What runs round it goes on from where it is.
    func fit(_ height: CGFloat) {
        self.height = height
        if follow() { draw() }
    }

    /// To the card as it is now; false: as it was.
    private func follow() -> Bool {
        let way = train.way.on(height, seen: seen())
        guard way != train.way else { return false }
        train.go(on: way)
        still = 0
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if plays {
            plays = false
            for piece in pieces { piece.layer.removeAnimation(forKey: "run") }
        }
        place()
        CATransaction.commit()
        return true
    }

    /// Where everything is at this moment, for this frame alone.
    private func draw() {
        let picture = Picture([train.ends], train.way, paint)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (piece, slit) in slits(picture, at: 0) {
            piece.contents = picture.image
            piece.contentsRect = slit
        }
        CATransaction.commit()
    }

    /// The rest of the run, drawn ahead: Core Animation plays it from here on.
    private func play() {
        var ahead = train, moments = [ahead.ends]
        while !ahead.isIn, moments.count < 1200 {
            ahead.step(1 / Train.rate)
            moments.append(ahead.ends)
        }
        let picture = Picture(moments, train.way, paint), last = moments.count - 1
        plays = true
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for ((piece, first), (_, slit)) in zip(slits(picture, at: 0), slits(picture, at: last)) {
            piece.contents = picture.image
            piece.contentsRect = slit
            let run = CABasicAnimation(keyPath: "contentsRect")
            run.fromValue = NSValue(cgRect: first)
            run.toValue = NSValue(cgRect: slit)
            run.duration = Double(last) / Double(Train.rate)
            run.beginTime = clock
            run.fillMode = .backwards
            run.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
            piece.add(run, forKey: "run")
        }
        CATransaction.commit()
    }

    /// Asks for the screen's full rate as long as it runs. (The link keeps its target: `stop` lets go of it.)
    private var pulse: CADisplayLink?

    @objc private func beat(_ link: CADisplayLink) {
        #if LAB
        motion.frame(link)
        #endif
        // What is drawn here is on the screen between one refresh and two after `timestamp`, and what plays by
        // itself is where it belongs at that time: half-way there is no jump between them to be seen.
        let now = link.targetTimestamp + (link.targetTimestamp - link.timestamp) / 2
        let turned = follow(), runs = now > clock
        if runs {
            train.run(for: now - clock)
            clock = now
        }
        let depth = train.depth, speed = max(100, train.speed)
        for (index, mark) in marks.enumerated().reversed() {
            guard let place = mark.place(), depth >= place.lowerBound else { continue }
            marks.remove(at: index)
            mark.told(Double((place.upperBound - place.lowerBound) / speed))
        }
        if train.isIn {
            stop()
            let done = done
            self.done = nil
            done?()
            return
        }
        guard !plays else { return }
        still += 1
        if still > 3 { play() } else if runs || turned { draw() }
    }

    #if LAB
    private let motion = LabMotionLog(L("Обводка подписки"))
    #endif

    private func stop() {
        guard let pulse else { return }
        pulse.invalidate()
        self.pulse = nil
        #if LAB
        motion.end()
        #endif
    }

    /// Cut short: what shows of it fades, over the edge that is whole already.
    func fade() {
        stop()
        done = nil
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
    func easeColour(_ path: String, from old: CGColor?, to new: CGColor?, over time: CFTimeInterval) {
        // Turned back half-way: `old` is what showed then.
        removeAnimation(forKey: "ease." + path)
        guard let old, let new, old != new else { return }
        let ease = CABasicAnimation(keyPath: path)
        ease.fromValue = old
        ease.toValue = new
        ease.duration = time
        ease.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        add(ease, forKey: "ease." + path)
    }
}
