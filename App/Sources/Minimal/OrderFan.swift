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
    /// back. `texts`: what may be cut short at another place then. `inline`: the pin by the
    /// name, which gives way to the tools' own.
    static func turn(_ host: UIView, tools: OrderTools, opening: Bool, home: UIView?, aside: [UIView], texts: [UIView],
                     inline: UIImageView? = nil, change: () -> Void) {
        guard let content = tools.superview else { change(); return }
        func place(_ view: UIView) -> CGFloat { view.superview?.convert(view.center, to: content).x ?? 0 }
        let before = aside.map(place)
        let left = home.map(place)
        let read = texts.map { (seen: seen($0), frame: $0.convert($0.bounds, to: content)) }
        var ghost: UIImageView?
        if opening, let inline, !inline.isHidden {
            let copy = UIImageView(image: inline.image)
            copy.tintColor = inline.tintColor
            copy.frame = inline.convert(inline.bounds, to: content)
            ghost = copy
        }
        // The texts cut short at another letter now (or a badge more or less): as they were.
        var gone: [(text: UIView, copy: UIView)] = []
        UIView.performWithoutAnimation {
            change()
            host.layoutIfNeeded()
            if let ghost { content.addSubview(ghost) }
            for (text, old) in zip(texts, read) where !text.isHidden && abs(seen(text) - old.seen) > 0.5 {
                guard let copy = copy(of: text) else { continue }
                copy.frame = old.frame
                content.insertSubview(copy, at: 0)
                copy.layoutIfNeeded()
                gone.append((text, copy))
            }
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
        for (text, copy) in gone {
            // One gives way to the other, both whole in between: the letters they share never pale.
            ease(text.layer, "opacity", from: 0, to: 1, for: 0.12, .easeOut, at: start)
            vanish(copy, after: wave + 0.08, for: 0.12)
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
            if let inline, !inline.isHidden {
                let back = start + 0.1
                spring(inline.layer, "transform.scale", from: 0.3, response: 0.4, ratio: 0.66, at: back)
                ease(inline.layer, "opacity", from: 0, to: 1, for: 0.14, .easeOut, at: back)
            }
        }
        if let ghost { vanish(ghost, after: wave, for: 0.16, scale: 0.3) }
    }

    /// How much of a text can be seen: as wide as it is, cut to its room; of badges, how many.
    private static func seen(_ view: UIView) -> CGFloat {
        if let label = view as? UILabel { return min(label.bounds.width, ceil(label.intrinsicContentSize.width)) }
        return CGFloat(view.subviews.filter { !$0.isHidden }.count)
    }

    private static func copy(of view: UIView) -> UIView? {
        if let label = view as? UILabel {
            let copy = UILabel(label.text ?? "", font: label.font, color: label.textColor)
            copy.lineBreakMode = label.lineBreakMode
            return copy
        }
        if let badges = view as? BadgeRow {
            let copy = BadgeRow()
            copy.set(badges.badges)
            return copy
        }
        return nil
    }

    private static func vanish(_ view: UIView, after delay: CFTimeInterval, for time: CFTimeInterval, scale: CGFloat = 1) {
        // Of its own pace: the bar's change around it has another (`selectionChanged`).
        UIView.animate(withDuration: time, delay: delay, options: [.curveEaseIn, .overrideInheritedDuration, .overrideInheritedCurve]) {
            view.alpha = 0
            view.transform = CGAffineTransform(scaleX: scale, y: scale)
        } completion: { _ in view.removeFromSuperview() }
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
