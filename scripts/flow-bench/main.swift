import UIKit

// PTLab 3.37 (the owner: the accent is to go on round a subscription while that opens or closes: «that has always been
// trouble», it lagged, was gone, began anew). `AccentFlow` as it is goes round a card with another height at every
// frame, the list's own spring moves it, and somebody taps it at any moment. Checked is where every end
// of every bit is from one frame to the next. How it looks is not: see run.sh.

struct Case {
    /// Taps on the card's head and the moment the VPN connects (s).
    var taps: [Double] = [], connect = 0.0
    var isOpen = false
    /// The height of the servers; how much of the card is scrolled past the screen's upper end.
    var body: CGFloat = 438, scrolled: CGFloat = 0
    /// Refreshes in a second: as many as there are, and as many as the screen could have.
    var rate = 120.0, most = 120
    /// The outline's turn in a frame comes before the list's.
    var isFirst = false
}

/// The shapes are not looked at.
enum SurfaceView {
    static func edgePath(height: CGFloat, radius: CGFloat) -> CGPath { CGPath() }
    static func edgePath(height: CGFloat, top: CGFloat, bottom: CGFloat) -> CGPath { CGPath() }
}

/// A subscription as `ServerListView` opens and closes it: `setOpen`, `reach`, `revealed`, `tick`.
struct Card {
    static let head: CGFloat = 98, screen: CGFloat = 700, width: CGFloat = 361 + 1.0 / 3
    let body: CGFloat, scrolled: CGFloat
    private var isOpen: Bool, spring: DisclosureSpring, travel: CGFloat?

    init(_ run: Case) {
        (body, scrolled, isOpen) = (run.body, run.scrolled, run.isOpen)
        spring = DisclosureSpring(isOpen ? 1 : 0)
    }

    var height: CGFloat { Self.head + revealed }
    var seen: ClosedRange<CGFloat> { min(scrolled, height) ... min(height, max(scrolled, scrolled + Self.screen)) }
    private var room: CGFloat { scrolled + Self.screen - Self.head }
    private var revealed: CGFloat {
        if spring.landed { return 0 }
        if let travel { return max(0, min(body + 8, spring.value * travel)) }
        return isOpen ? body : 0
    }

    mutating func tap() {
        let shown = revealed, distance: CGFloat
        isOpen.toggle()
        if isOpen {
            distance = max(1, min(body, max(160, room + 100, shown)))
            spring.landed = false
            spring.closeTime = nil
            spring.velocity = max(0, spring.velocity)
            spring.value = shown / distance
        } else {
            distance = max(1, min(shown, max(160, room)))
            if shown > distance { spring.velocity = 0 }
            spring.value = 1
            spring.closeTime = 0
            spring.closeFrom = 1
        }
        spring.pace = DisclosureSpring.pace(for: distance, opening: isOpen)
        spring.target = isOpen ? 1 : 0
        travel = distance
    }

    mutating func step(_ time: CGFloat) {
        guard !spring.isSettled || spring.value != spring.target else { return }
        if spring.target > 0.5, let distance = travel, distance < body - 0.5, spring.value * distance > max(0, room) + 40 { travel = nil }
        spring.step(time)
        if spring.target == 0, spring.value < 0, !spring.landed { spring = DisclosureSpring(0) }
        if spring.isSettled { travel = nil }
    }
}

/// Where a place of the way is on the card.
func spot(_ at: CGFloat, _ way: AccentFlow.Way) -> CGPoint {
    let r = way.radius - AccentFlow.Way.inset, left = way.radius, right = way.width - way.radius, corner = way.corner
    func turn(_ x: CGFloat, _ y: CGFloat, _ from: CGFloat, _ gone: CGFloat) -> CGPoint { CGPoint(x: x + r * cos(from - gone / r), y: y + r * sin(from - gone / r)) }
    if at <= 0 { return CGPoint(x: left - r, y: way.lower) }
    if at < corner { return turn(left, way.lower, .pi, at) }
    if at < way.bottom - corner { return CGPoint(x: left + at - corner, y: way.lower + r) }
    if at < way.bottom { return turn(right, way.lower, .pi / 2, at - way.bottom + corner) }
    let up = at - way.bottom, over = up - way.side
    if up < way.side { return CGPoint(x: right + r, y: way.lower - up) }
    if !way.head { return CGPoint(x: left - r, y: way.upper) }
    if over < corner { return turn(right, way.upper, 0, over) }
    if over < way.bottom - corner { return CGPoint(x: right - over + corner, y: way.upper - r) }
    if over < way.bottom { return turn(left, way.upper, -.pi / 2, over - way.bottom + corner) }
    return CGPoint(x: left - r, y: way.upper + over - way.bottom)
}

/// Where its front has come up to its full strength, and where its end begins to fade.
func soft(_ train: AccentFlow.Train) -> [CGFloat] { [train.ends[0].at - train.veils.front, train.ends[train.ends.count - 1].at + train.veils.rear] }

/// How much of the way round is in the accent.
func painted(_ train: AccentFlow.Train) -> CGFloat {
    let ends = train.ends, way = train.way, from = max(way.whole ? 0 : way.bottom, ends[ends.count - 1].at)
    return stride(from: 0, to: ends.count - 1, by: 2).reduce(0) { sum, bit in
        let back = bit + 2 < ends.count ? ends[bit + 1].at : from
        return sum + max(0, min(way.round, ends[bit].at) - max(from, back))
    }
}

func faults(in run: Case) -> [String] {
    var faults: [String] = []
    func fault(_ time: Double, _ what: String) { faults.append(String(format: "  %.3f s: ", time) + what) }
    func points(_ value: CGFloat) -> String { String(format: "%.1f pt", value) }

    UIScreen.main.maximumFramesPerSecond = run.most
    let step = 1 / run.rate, link = CADisplayLink()
    var card = Card(run), taps = run.taps[...], time = 0.0, flow: AccentFlow?, ended: Double?, told = 0, last: AccentFlow.Train?
    for frame in 0 ..< Int(4.5 * run.rate) where ended == nil {
        time = Double(frame) * step
        clock = 100 + time
        (link.timestamp, link.targetTimestamp) = (clock, clock + step)
        while let tap = taps.first, tap <= time { card.tap(); taps.removeFirst() }
        if flow == nil, time >= run.connect {
            flow = AccentFlow(size: CGSize(width: Card.width, height: card.height), radius: 24, from: CGColor(1, 0.62, 0), to: CGColor(0.98, 0.14, 0.24)) { card.seen }
            // The traffic bar's place.
            flow?.tell(at: { 74 ... 90 }) { _ in told += 1 }
            flow?.run(after: 0.05) { ended = time }
        }
        if run.isFirst { flow?.beat(link) }
        let height = card.height
        card.step(CGFloat(step))
        if card.height != height {
            flow?.fit(card.height)
            if flow?.plays == true { fault(time, "plays as if the card stood") }
        }
        if !run.isFirst { flow?.beat(link) }
        guard let now = flow?.train else { continue }
        defer { last = now }
        guard let was = last, was.way.whole == now.way.whole else { continue }

        // How far an end goes by itself, at most: one that is behind its place hurries. And the card takes it along.
        let own = max(now.pace.speed, was.pace.speed) * 2 * CGFloat(step), edge = abs(now.way.lower - was.way.lower)
        for index in now.ends.indices where now.way.whole || was.ends[index].at > was.way.bottom {
            let from = was.ends[index].at, to = now.ends[index].at
            if to < was.way.moved(from, to: now.way) - 0.6 { fault(time, "end \(index) goes back") }
            let (a, b) = (spot(from, was.way), spot(to, now.way)), far = hypot(a.x - b.x, a.y - b.y)
            if from > 0, to < now.way.round, far > max(own, 8) + edge + 1 { fault(time, "end \(index) jumps \(points(far)), the card's end moves \(points(edge))") }
            if index > 0, index < now.ends.count - 1, to > now.ends[index - 1].at + 0.01 { fault(time, "end \(index) is past the one in front") }
        }
        // Nor does what is soft of its front and of its end, long at the marker's corners, come or go at once.
        for (what, from, to) in zip(["front", "end"], zip(soft(was), soft(now))).map({ ($0, $1.0, $1.1) }) where from > 0 && to < now.way.round {
            let gone = to - was.way.moved(from, to: now.way)
            if gone < -0.6 || gone > 3 * own + edge + 1 { fault(time, "what is soft of its \(what) goes \(points(gone))") }
        }
        // PTLab 3.40: the marker's ends come out and go back without a jump, and the upper one is out as the front is there: the
        // line never stands wide beside the marker's thin tip.
        let long = AccentFlow.width + now.way.corner + AccentFlow.Train.veil, line = now.ends[now.ends.count - 1].at
        for (what, from, to) in [("lower", was.reach.low, now.reach.low), ("upper", was.reach.high, now.reach.high)] where abs(to - from) > own + 1 {
            if what == "lower", !was.way.whole || !now.way.whole || line <= 0 { continue }
            fault(time, "the marker's \(what) end jumps \(points(to - from))")
        }
        if was.way.head, now.way.head, now.ends[0].at >= now.way.tip, now.reach.high < min(long, now.way.round - line) - 1.5 { fault(time, "the marker's upper end is out \(points(now.reach.high)) only") }
        let change = abs(painted(now) - painted(was))
        if change > 3 * own + 2 * edge + 4 { fault(time, "\(points(change)) of the accent at once") }
        if was.depth > 0, now.depth < was.depth - 0.5, now.way.lower - now.depth > 1 { fault(time, "the accent goes back up the marker") }
        let rear = now.ends[now.ends.count - 1].at
        if rear > 0, now.ends[0].at < now.way.tip, now.ends[0].at - rear < 60 { fault(time, "only \(points(now.ends[0].at - rear)) of it left") }
    }
    if let last, last.reach.low > 0.1 || last.reach.high > 0.1 { fault(time, "the marker's ends are still out") }
    let took = (ended ?? .infinity) - run.connect
    if took < 0.8 || took > 3 { faults.append("  took \(took) s") }
    if told != 1, run.scrolled < 74 { faults.append("  the traffic bar was told \(told) times") }
    return faults
}

var cases: [Case] = []
for (rate, most) in [(120.0, 120), (60, 120), (60, 60)] {
    for body: CGFloat in [220, 438, 2000] {
        for isFirst in [false, true] {
            func add(_ taps: [Double], isOpen: Bool, connect: Double = 0, scrolled: CGFloat = 0) {
                cases.append(Case(taps: taps, connect: connect, isOpen: isOpen, body: body, scrolled: scrolled, rate: rate, most: most, isFirst: isFirst))
            }
            for isOpen in [false, true] {
                add([], isOpen: isOpen)
                // A tap at any moment of the outline's; another soon after it; connected while the card moves already.
                for time in stride(from: 0, to: 2, by: 0.05) { add([time], isOpen: isOpen) }
                for time in stride(from: 0, to: 1.55, by: 0.1) { for pause in [0.08, 0.2, 0.35, 0.6] { add([time, time + pause], isOpen: isOpen) } }
                for time in stride(from: 0.02, to: 0.7, by: 0.06) { add([0], isOpen: isOpen, connect: time) }
            }
            for scrolled in stride(from: 40, to: body, by: 90) { add([], isOpen: true, scrolled: scrolled) }
        }
    }
}
// «часть, всего частей»: run.sh считает их сразу, каждую на своём ядре.
let share = CommandLine.arguments.dropFirst().compactMap { Int($0) }, (part, parts) = share.count == 2 ? (share[0], share[1]) : (0, 1)
var failed = 0
for (index, run) in cases.enumerated() where index % parts == part {
    let found = faults(in: run)
    guard !found.isEmpty else { continue }
    failed += 1
    if failed <= 10 { print(run, found.prefix(6).joined(separator: "\n"), separator: "\n") }
}
print("\(cases.indices.filter { $0 % parts == part }.count) runs, \(failed) with faults")
exit(failed == 0 ? 0 : 1)
