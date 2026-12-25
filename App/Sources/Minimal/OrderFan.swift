import UIKit

/// PTLab 3.32 (the owner's video: going into «Порядок серверов» and out of it, the signs at the
/// right «just appear and vanish, out of nowhere»; and the arrow drove straight through the pin):
/// the signs open like a fan. The arrow goes ahead to the left, the pin swings out from where
/// the arrow stood and follows it, the grip unfolds in the place they left; on the way out both
/// fold back into that place ahead of the arrow coming home. Nothing crosses anything.
///
/// The row takes its new layout at once; everything is then shown going there from where it was,
/// by the screen's own clock (springs, 120 Hz), one row a moment after the one above it.
enum OrderFan {
    /// The change in this row is to be seen: it is on the screen, and motion is wanted.
    static func plays(in host: UIView) -> Bool {
        guard let window = host.window, !host.isHidden, !UIAccessibility.isReduceMotionEnabled else { return false }
        return host.convert(host.bounds, to: window).intersects(window.bounds)
    }

    /// `change` lays the row out for the order, or back. `home`: the sign that stands where the
    /// tools come from (nil: the grip's own place). `aside`: what moves to make them room, and
    /// back. `names`: texts it may cut short. `chips`: badges it may leave without room.
    /// `inline`: the pin by the name, which gives way to the tools' own.
    ///
    /// PTLab 3.34 (the owner's videos: the names lay over one another, the protocols blinked,
    /// the pin by the name flew in from the card's corner): pictures of the old texts and of the
    /// pin faded over the new ones. There are none now, everything that is seen is the row's own.
    /// A name that loses its room is cut short at once, ahead of the arrow; on the way back its
    /// end comes out behind the arrow as it leaves. Only the badges without room fade. The pin
    /// by the name folds up where it stands — or, if the arrow is coming there, ahead of it.
    static func turn(_ host: UIView, tools: OrderTools, opening: Bool, home: UIView?, aside: [UIView], names: [UILabel],
                     chips: BadgeRow? = nil, inline: UIView? = nil, change: () -> Void) {
        guard let content = tools.superview else { change(); return }
        func place(_ view: UIView) -> CGFloat { view.superview?.convert(view.center, to: content).x ?? 0 }
        let before = aside.map(place)
        let left = home.map(place)
        let ends = names.map(end)
        let room = chips?.room ?? []
        let stood = inline.map { (x: place($0), seen: $0.alpha > 0) }
        UIView.performWithoutAnimation {
            change()
            host.layoutIfNeeded()
        }
        // Where the arrow stands when there is no order to set: before it, or after.
        let nest = (opening ? left : home.map(place)) ?? place(tools.grip)
        let wave = 0.09 * CFTimeInterval(max(0, min(1, host.convert(CGPoint.zero, to: nil).y / 900)))
        let start = CACurrentMediaTime() + wave

        for (view, x) in zip(aside, before) where !view.isHidden {
            let way = x - place(view)
            guard abs(way) > 0.5 else { continue }
            // Added to whatever is still under way: turned back half-way, it turns back from there.
            let slide = spring("position.x", from: way, to: 0, response: opening ? 0.46 : 0.42, ratio: opening ? 0.76 : 0.88, at: opening ? start : start + 0.04)
            slide.isAdditive = true
            view.layer.add(slide, forKey: nil)
        }
        for (name, old) in zip(names, ends) {
            name.layer.mask = nil
            if !opening, !name.isHidden, end(name) > old + 0.5 { uncover(name, from: old, at: start + 0.04) }
        }
        if let chips {
            for (index, (had, has)) in zip(room, chips.room).enumerated() where had != has {
                for layer in chips.layers(at: index) {
                    if has { ease(layer, "opacity", from: 0, to: 1, for: 0.2, .easeOut, at: start + 0.14) } else { ease(layer, "opacity", from: 1, to: 0, for: 0.14, .easeIn, at: start) }
                }
            }
        }
        if let inline, let stood, stood.seen != (inline.alpha > 0) {
            // As near to the arrow as the pin may stand while there is an order to set.
            let near = ((opening ? home.map(place) : left) ?? place(tools.pin)) - 22
            let layer = inline.layer
            if stood.seen {
                let here = layer.position.x - place(inline)
                slide(layer, from: here + stood.x, to: here + min(stood.x, near), response: 0.46, ratio: 0.76, at: start)
                ease(layer, "transform.scale", from: 1, to: 0.3, for: 0.16, .easeIn, at: start)
                ease(layer, "opacity", from: 1, to: 0, for: 0.15, .easeIn, at: start)
            } else {
                layer.removeAnimation(forKey: key("position.x"))
                // In the arrow's way: once it is past.
                let back = start + (place(inline) > near ? 0.2 : 0.1)
                spring(layer, "transform.scale", from: 0.3, response: 0.4, ratio: 0.66, at: back)
                ease(layer, "opacity", from: 0, to: 1, for: 0.14, .easeOut, at: back)
            }
        }
        let pin = tools.pin.layer, grip = tools.grip.layer
        let toNest = nest - place(tools.pin), gripToNest = nest - place(tools.grip)
        if opening {
            // In a server's row the figure leaves the place first: it is wider than the arrow.
            let second = start + (home == nil ? 0.05 : 0.03), third = start + 0.07
            spring(pin, "position.x", from: pin.position.x + toNest, response: 0.46, ratio: 0.74, at: second)
            spring(pin, "transform.scale", from: 0.3, response: 0.42, ratio: 0.66, at: second)
            spring(pin, "transform.rotation.z", from: -0.8, response: 0.5, ratio: 0.56, at: second)
            ease(pin, "opacity", from: 0, to: 1, for: 0.14, .easeOut, at: second)
            spring(grip, "position.x", from: grip.position.x + gripToNest, response: 0.46, ratio: 0.8, at: third)
            // Three lines out of one.
            spring(grip, "transform.scale.x", from: 0.4, response: 0.42, ratio: 0.7, at: third)
            spring(grip, "transform.scale.y", from: 0.05, response: 0.42, ratio: 0.62, at: third)
            ease(grip, "opacity", from: 0, to: 1, for: 0.12, .easeOut, at: third)
        } else {
            // Off at full speed: the arrow, a moment later, never catches up with them.
            ease(pin, "position.x", from: pin.position.x, to: pin.position.x + toNest, for: 0.22, .easeOut, at: start)
            ease(pin, "transform.scale", from: 1, to: 0.3, for: 0.22, .easeIn, at: start)
            ease(pin, "transform.rotation.z", from: 0, to: 0.8, for: 0.22, .easeOut, at: start)
            ease(pin, "opacity", from: 1, to: 0, for: 0.18, .easeIn, at: start)
            ease(grip, "position.x", from: grip.position.x, to: grip.position.x + gripToNest, for: 0.16, .easeOut, at: start)
            ease(grip, "transform.scale.x", from: 1, to: 0.4, for: 0.16, .easeIn, at: start)
            ease(grip, "transform.scale.y", from: 1, to: 0.05, for: 0.16, .easeIn, at: start)
            ease(grip, "opacity", from: 1, to: 0, for: 0.13, .easeIn, at: start)
        }
    }

    /// Where a name ends: with its last letter, or cut short by its room.
    private static func end(_ name: UILabel) -> CGFloat { min(name.bounds.width, ceil(name.intrinsicContentSize.width)) }

    /// The rest of a name comes out, from where it was cut short, behind the arrow and at its pace.
    private static func uncover(_ name: UILabel, from old: CGFloat, at start: CFTimeInterval) {
        // Whole up to its right end, which is soft; the letters may reach out of the label a little.
        let soft: CGFloat = 14, out: CGFloat = 6
        let area = CGRect(x: -out, y: -out, width: out + name.bounds.width + soft, height: name.bounds.height + 2 * out)
        let cover = CAGradientLayer()
        cover.colors = [UIColor.black.cgColor, UIColor.black.cgColor, UIColor.clear.cgColor]
        cover.locations = [0, NSNumber(value: Double(1 - soft / area.width)), 1]
        cover.startPoint = CGPoint(x: 0, y: 0.5)
        cover.endPoint = CGPoint(x: 1, y: 0.5)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setCompletionBlock { [weak name, weak cover] in
            if let name, name.layer.mask === cover { name.layer.mask = nil }
        }
        cover.frame = area
        name.layer.mask = cover
        cover.add(spring("position.x", from: cover.position.x + old + 4 - area.maxX, to: cover.position.x, response: 0.42, ratio: 0.88, at: start), forKey: "uncover")
        CATransaction.commit()
    }

    /// The layer goes on to a place that is not its own (it is gone by then).
    private static func slide(_ layer: CALayer, from: CGFloat, to: CGFloat, response: CGFloat, ratio: CGFloat, at start: CFTimeInterval) {
        let way = spring("position.x", from: shown(layer, "position.x") ?? from, to: to, response: response, ratio: ratio, at: start)
        layer.add(way, forKey: key("position.x"))
    }

    private static func spring(_ path: String, from: CGFloat, to: CGFloat, response: CGFloat, ratio: CGFloat, at start: CFTimeInterval) -> CASpringAnimation {
        let omega = 2 * CGFloat.pi / response
        let spring = CASpringAnimation(keyPath: path)
        spring.mass = 1
        spring.stiffness = omega * omega
        spring.damping = 2 * ratio * omega
        spring.fromValue = from
        spring.toValue = to
        spring.duration = spring.settlingDuration
        spring.beginTime = start
        spring.fillMode = .backwards
        spring.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
        return spring
    }

    /// To where the layer is now (its own value), from `from` — or from where it shows, turned back half-way.
    private static func spring(_ layer: CALayer, _ path: String, from: CGFloat, response: CGFloat, ratio: CGFloat, at start: CFTimeInterval) {
        let rest = value(layer, path) ?? 0
        let animation = spring(path, from: shown(layer, path) ?? from, to: rest, response: response, ratio: ratio, at: start)
        layer.add(animation, forKey: key(path))
    }

    private static func ease(_ layer: CALayer, _ path: String, from: CGFloat, to: CGFloat, for time: CFTimeInterval,
                             _ curve: CAMediaTimingFunctionName, at start: CFTimeInterval) {
        let ease = CABasicAnimation(keyPath: path)
        ease.fromValue = shown(layer, path) ?? from
        ease.toValue = to
        ease.duration = time
        ease.beginTime = start
        ease.fillMode = .both
        ease.timingFunction = CAMediaTimingFunction(name: curve)
        ease.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
        layer.add(ease, forKey: key(path))
    }

    private static func key(_ path: String) -> String { "fan." + path }

    private static func value(_ layer: CALayer, _ path: String) -> CGFloat? { (layer.value(forKeyPath: path) as? NSNumber).map { CGFloat($0.doubleValue) } }

    /// What shows of a turn still under way; nil: none is.
    private static func shown(_ layer: CALayer, _ path: String) -> CGFloat? {
        guard layer.animation(forKey: key(path)) != nil, let now = layer.presentation() else { return nil }
        return value(now, path)
    }
}
