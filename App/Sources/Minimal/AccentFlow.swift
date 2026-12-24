import UIKit

/// PTLab 3.32 (the owner: the chosen subscription and its server should flow from their own
/// colour into the accent as the VPN connects — the subscription «from the upper right corner,
/// along its contour, not as a plain line: short bits in front, almost balls, and longer and
/// longer behind»): the pieces run on one path over the card's rim and down its coloured edge,
/// each a little nearer to the accent than the one before it, and the edge is in the accent
/// colour behind the last of them.
///
/// All of it is Core Animation's: no code of the app runs while it plays, nothing is left after.
final class AccentFlow {
    /// Over the card's edge, inside its rounded corners.
    let layer = CALayer()
    /// The edge in the accent colour, uncovered along the way.
    private let mark = CAShapeLayer()
    private let cover = CAShapeLayer()
    private var pieces: [CAShapeLayer] = []
    private let length: CGFloat

    /// How long each piece is, in seconds of the way: so they stretch as they gather speed and
    /// draw in as they arrive. The gap between two of them.
    private static let lengths: [CFTimeInterval] = [0.004, 0.006, 0.012, 0.02, 0.032, 0.05, 0.08, 0.13]
    private static let gap: CFTimeInterval = 0.02
    /// As wide as the edge.
    private static let width: CGFloat = 4
    /// How far round the lower left corner the pieces go (the edge narrows to nothing there).
    private static let turn: CGFloat = .pi * 0.36

    /// `down`: how much of a tall open card can be seen; the way ends there. `edge`: the
    /// outline of the card's coloured edge.
    init(size: CGSize, radius: CGFloat, down: CGFloat, edge: CGPath?, from own: UIColor, to accent: UIColor) {
        let whole = down >= size.height
        let height = whole ? size.height : max(2 * radius, down)
        let room = CGRect(x: 0, y: 0, width: size.width, height: height)
        let way = AccentFlow.way(room.size, radius: radius, whole: whole, past: 0)
        length = way.length
        layer.frame = room
        layer.masksToBounds = !whole
        mark.frame = room
        mark.path = edge
        mark.fillColor = accent.cgColor
        cover.frame = room
        // On past the pieces' end, to the very tip of the edge.
        cover.path = AccentFlow.way(room.size, radius: radius, whole: whole, past: 10).path
        cover.fillColor = nil
        cover.strokeColor = UIColor.black.cgColor
        cover.lineWidth = 12
        mark.mask = cover
        layer.addSublayer(mark)
        let last = CGFloat(Self.lengths.count - 1)
        for index in Self.lengths.indices {
            let piece = CAShapeLayer()
            piece.frame = room
            piece.path = way.path
            piece.fillColor = nil
            piece.strokeColor = ColourPath.mix(own, accent, CGFloat(index) / last).cgColor
            piece.lineWidth = Self.width
            piece.lineCap = .round
            // Nothing of it before it sets off and once it is there.
            piece.strokeStart = 1
            piece.opacity = 0
            layer.addSublayer(piece)
            pieces.append(piece)
        }
    }

    /// From the foot of the upper right corner over the top and down the left side.
    private static func way(_ size: CGSize, radius: CGFloat, whole: Bool, past: CGFloat) -> (path: CGPath, length: CGFloat) {
        let inset = width / 2
        let r = max(1, radius - inset)
        let path = CGMutablePath()
        path.move(to: CGPoint(x: size.width - inset, y: radius))
        path.addArc(tangent1End: CGPoint(x: size.width - inset, y: inset), tangent2End: CGPoint(x: radius, y: inset), radius: r)
        path.addLine(to: CGPoint(x: radius, y: inset))
        path.addArc(tangent1End: CGPoint(x: inset, y: inset), tangent2End: CGPoint(x: inset, y: radius), radius: r)
        var length = r * .pi + max(0, size.width - 2 * radius)
        guard whole else {
            path.addLine(to: CGPoint(x: inset, y: size.height + past))
            return (path, length + size.height + past - radius)
        }
        path.addLine(to: CGPoint(x: inset, y: size.height - radius))
        length += max(0, size.height - 2 * radius)
        if past > 0 {
            path.addArc(tangent1End: CGPoint(x: inset, y: size.height - inset), tangent2End: CGPoint(x: radius, y: size.height - inset), radius: r)
            path.addLine(to: CGPoint(x: radius + past, y: size.height - inset))
            length += r * .pi / 2 + past
        } else {
            path.addArc(center: CGPoint(x: radius, y: size.height - radius), radius: r, startAngle: .pi, endAngle: .pi - turn, clockwise: true)
            length += r * turn
        }
        return (path, length)
    }

    /// Sets off after `delay`; `done` once the last piece is there (or the animation was cut:
    /// the app left the screen).
    func run(after delay: CFTimeInterval, done: @escaping () -> Void) {
        let start = CACurrentMediaTime() + delay
        // A longer way takes longer, though not in proportion: 0.9 s round a closed card.
        let time = min(1.25, max(0.8, 0.9 * pow(Double(length) / 460, 0.35)))
        var offset: CFTimeInterval = 0
        CATransaction.begin()
        CATransaction.setCompletionBlock(done)
        for (piece, long) in zip(pieces, Self.lengths) {
            piece.add(Self.move("strokeEnd", at: start + offset, for: time), forKey: "end")
            piece.add(Self.move("strokeStart", at: start + offset + long, for: time), forKey: "start")
            let life = time + long
            let light = CAKeyframeAnimation(keyPath: "opacity")
            light.values = [0, 1, 1, 0]
            light.keyTimes = [0, NSNumber(value: 0.07 / life), NSNumber(value: 1 - 0.05 / life), 1]
            light.duration = life
            light.beginTime = start + offset
            piece.add(light, forKey: "light")
            if piece === pieces.last { cover.add(Self.move("strokeEnd", at: start + offset, for: time), forKey: "end") }
            offset += long + Self.gap
        }
        CATransaction.commit()
    }

    private static func move(_ path: String, at start: CFTimeInterval, for time: CFTimeInterval) -> CABasicAnimation {
        let move = CABasicAnimation(keyPath: path)
        move.fromValue = 0
        move.toValue = 1
        move.duration = time
        move.beginTime = start
        move.fillMode = .backwards
        move.timingFunction = CAMediaTimingFunction(controlPoints: 0.45, 0, 0.2, 1)
        move.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
        return move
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
