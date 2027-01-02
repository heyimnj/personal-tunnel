import TunnelCore
import UIKit

/// 3.6.21 (the owner: analytics «does not look beautiful and harmonious»): a
/// look under trial in PTLab — one palette from the accent (download the accent,
/// upload its soft shade, servers its shades, the rest grey), cards that hold
/// over a background of one's own, a larger traffic ring, the routes in one
/// ring, the night's empty columns joined into one break. The app keeps the
/// shipped look until the owner chooses.
enum AnalyticsLook {
    /// PTLab 2.9: three looks to compare — as shipped, the accent mockup (2.7–2.8,
    /// «пока оставляем»), and the calm palette with the traffic by the hour.
    enum Style: String, CaseIterable {
        case shipped, unified, calm
    }

    static let key = "pt.lab.analyticsStyle"

    /// 3.6.22 (the owner, after PTLab 2.10–2.16): the app's look is `calm`.
    static var style: Style {
        // PTLab 2.81 (the owner): the lab runs as the release does.
        .calm
    }

    static var unified: Bool { style == .unified }

    /// PTLab 2.19: how «Трафик по времени» spans the session.
    enum TimelineScale: String, CaseIterable { case hourly, growing, day }
    static let timelineScaleKey = "pt.lab.timelineScale"

    /// 3.6.23 (the owner): the app's scale grows with the session.
    static var timelineScale: TimelineScale {
        // PTLab 2.81 (the owner): the lab runs as the release does.
        .growing
    }

    /// PTLab 2.9 (the owner, a variation of its own): in the top card the speed
    /// «сейчас» first, «Трафик по времени» under it.
    static let nowFirstKey = "pt.lab.analyticsNowFirst"

    static var nowFirst: Bool {
        // PTLab 2.81 (the owner): the lab runs as the release does.
        false
    }

    /// PTLab 2.10 (the owner: the calm palette «не пойдёт»; chose «монохром +
    /// акцент»): the text's colour and greys, the accent only on what matters —
    /// the download, the first server, the hours, TCP, the delay's arc.
    enum Calm {
        static var down: UIColor { Theme.accent }
        static let up = UIColor.systemGray
        static var servers: [UIColor] { [Theme.accent, .systemGray2, .systemGray3, .systemGray4] }
        /// The delay in the accent's shades: the darker, the higher (the owner's wish for 2.8).
        static var delayZones: [(upTo: Double, color: UIColor)] { AnalyticsLook.delayZones }
    }

    /// PTLab 2.11 (the owner: red on the red top of the background looks right,
    /// on its white bottom it does not): a card's colour comes from the background
    /// behind it — its hue, a little deeper, dark enough to stand on the card; a
    /// near-white or near-black spot gives a quiet grey. Without a background of
    /// one's own: the accent.
    static func tint(onBackground background: UIColor?, traits: UITraitCollection) -> UIColor {
        guard let background else { return Theme.accent }
        var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0, alpha: CGFloat = 0
        background.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)
        // A pale or dark spot carries little colour: its saturation, not the hue, decides.
        let colourful = min(1, saturation * min(1, brightness * 1.6))
        let dark = traits.userInterfaceStyle == .dark
        return UIColor(hue: hue, saturation: min(0.9, colourful * 1.15),
                       brightness: dark ? 0.78 + 0.17 * colourful : 0.55 + 0.32 * colourful, alpha: 1)
    }

    /// The delay's three zones in shades of `base`: the darker, the higher the delay.
    static func delayZones(_ base: UIColor) -> [(upTo: Double, color: UIColor)] {
        [(250, shade(of: base, 0.62)), (500, shade(of: base, 0.32)), (.infinity, base)]
    }

    /// PTLab 2.8 (the owner: «too many charts»): only the routes ring and the delay
    /// gauge stay charts; the rest are figures.
    /// The delay's three zones in the accent: the darker, the higher the delay.
    static var delayZones: [(upTo: Double, color: UIColor)] {
        [(250, shade(of: Theme.accent, 0.62)), (500, shade(of: Theme.accent, 0.32)), (.infinity, Theme.accent)]
    }

    /// Download: the accent.
    static var download: UIColor { Theme.accent }

    /// Upload: the accent, lighter in the light theme and deeper in the dark one.
    static var upload: UIColor { shade(of: Theme.accent, 0.5) }

    /// The servers of the routes ring: the accent, then its shades.
    static func server(_ index: Int) -> UIColor {
        let amounts: [CGFloat] = [0, 0.35, 0.6, 0.78]
        return shade(of: Theme.accent, amounts[index % amounts.count])
    }

    /// `color` moved towards the card's tone by `amount` (0: itself).
    static func shade(of color: UIColor, _ amount: CGFloat) -> UIColor {
        guard amount > 0 else { return color }
        return UIColor { traits in
            let base = color.resolvedColor(with: traits)
            let toward: UIColor = traits.userInterfaceStyle == .dark ? UIColor(white: 0.16, alpha: 1) : .white
            return mix(base, toward, amount * (traits.userInterfaceStyle == .dark ? 0.85 : 1))
        }
    }

    static func mix(_ a: UIColor, _ b: UIColor, _ t: CGFloat) -> UIColor {
        var r1: CGFloat = 0, g1: CGFloat = 0, b1: CGFloat = 0, a1: CGFloat = 0
        var r2: CGFloat = 0, g2: CGFloat = 0, b2: CGFloat = 0, a2: CGFloat = 0
        a.getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
        b.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
        return UIColor(red: r1 + (r2 - r1) * t, green: g1 + (g2 - g1) * t, blue: b1 + (b2 - b1) * t, alpha: 1)
    }

    /// The cards: as set in «Внешний вид»; over a background of one's own, at
    /// least 85 % solid, so the figures read on any colour.
    static var card: UIColor {
        guard unified else { return Theme.card }
        let plain = Theme.card
        let ownLight = UIColor(hex: Prefs.cardHex(dark: false))
        let ownDark = UIColor(hex: Prefs.cardHex(dark: true))
        let fill = max(CGFloat(Prefs.cardFill), 0.85)
        return UIColor { traits in
            guard Wallpaper.active(traits), !UIAccessibility.isReduceTransparencyEnabled else { return plain.resolvedColor(with: traits) }
            let own = traits.userInterfaceStyle == .dark ? ownDark : ownLight
            return (own ?? .systemBackground).resolvedColor(with: traits).withAlphaComponent(fill)
        }
    }
}

/// PTLab 2.12 (the owner: the cards are see-through and take the colour behind
/// them; the charts' colour must too — red on the red, light on the white, as the
/// list moves): a chart's coloured part is a window onto the background, deepened
/// (`AnalyticsLook.tint(onBackground:)` applied to its colours). The background
/// stays where it is on the screen; `align` moves the window's picture as the
/// chart moves, so only a layer's place changes while the list scrolls.
final class BackdropTint {
    let layer = CALayer()
    let mask = CAShapeLayer()

    init(stroke lineWidth: CGFloat? = nil, cap: CAShapeLayerLineCap = .butt, opacity: Float = 1) {
        layer.mask = mask
        layer.contentsGravity = .resize
        layer.magnificationFilter = .linear
        layer.opacity = opacity
        let still: [String: CAAction] = ["position": NSNull(), "bounds": NSNull(), "contents": NSNull(), "hidden": NSNull(), "opacity": NSNull(), "path": NSNull(), "frame": NSNull()]
        layer.actions = still
        mask.actions = still
        if let lineWidth {
            mask.fillColor = nil
            mask.strokeColor = UIColor.black.cgColor
            mask.lineWidth = lineWidth
            mask.lineCap = cap
        } else {
            mask.fillColor = UIColor.black.cgColor
        }
    }

    /// The picture is the whole screen, placed where the screen is from `view`.
    func align(in view: UIView) {
        guard let window = view.window else { return }
        let screen = view.convert(window.bounds, from: window)
        guard layer.frame != screen else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.frame = screen
        mask.frame = CGRect(x: -screen.minX, y: -screen.minY, width: max(1, view.bounds.width), height: max(1, view.bounds.height))
        CATransaction.commit()
    }

    func set(_ picture: CGImage?, on host: CALayer) {
        if layer.superlayer !== host { host.addSublayer(layer) }
        layer.contents = picture
        layer.isHidden = picture == nil
    }

    func set(path: CGPath?) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        mask.path = path
        CATransaction.commit()
    }
}

/// A chart whose coloured part can be a window onto the background (PTLab 2.12).
protocol BackdropTinted: UIView {
    var backdrop: CGImage? { get set }
    var tints: [BackdropTint] { get }
}

extension BackdropTinted {
    func alignBackdrop() {
        guard backdrop != nil else { return }
        for tint in tints { tint.align(in: self) }
    }

    func showBackdrop() {
        for tint in tints { tint.set(backdrop, on: layer) }
        alignBackdrop()
        setNeedsDisplay()
    }
}

extension AnalyticsLook {
    private static var backdropCache: (key: String, image: CGImage)?

    /// The background's picture with every colour deepened as a chart's colour
    /// (PTLab 2.12, «монохром + акцент» over a background of one's own); nil otherwise.
    static func backdrop(_ traits: UITraitCollection) -> CGImage? {
        guard style == .calm, Wallpaper.active(traits) else { return nil }
        let dark = traits.userInterfaceStyle == .dark
        let hexes = Prefs.backgroundColors(dark: dark).map { hex in
            tint(onBackground: UIColor(hex: hex), traits: traits).hexString
        }
        let key = hexes.joined(separator: "|")
        if let cached = backdropCache, cached.key == key { return cached.image }
        guard let image = Wallpaper.image(hexes).cgImage else { return nil }
        backdropCache = (key, image)
        return image
    }
}

/// A rounded card of the analytics page.
final class AnalyticsCard: UIView {
    let stack = UIStackView(.vertical, spacing: 10, alignment: .leading, [])

    init(insets: UIEdgeInsets = UIEdgeInsets(top: 18, left: 18, bottom: 18, right: 18)) {
        super.init(frame: .zero)
        backgroundColor = AnalyticsLook.card
        layer.cornerRadius = 20
        layer.cornerCurve = .continuous
        addSubview(stack)
        stack.pin(to: self, insets: insets)
        Prefs.appearanceChanged.observe(self) { [weak self] in self?.backgroundColor = AnalyticsLook.card }
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    /// 1.5.0: small cards title in caption medium (6 pt gap), big cards in subheadline medium.
    static func title(_ symbol: String, _ text: String, tint: UIColor = .label, big: Bool = false) -> UIStackView {
        let font = Theme.font(big ? .subheadline : .caption1, .medium)
        let icon = UIImageView(image: UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(font: font)))
        icon.tintColor = tint
        icon.setContentHuggingPriority(.required, for: .horizontal)
        let label = UILabel(text, font: font, lines: 0)
        return UIStackView(.horizontal, spacing: big ? 8 : 6, alignment: .center, [icon, label])
    }
}

/// Download and upload speed over the last two minutes.
///
/// 3.5 (the owner: the graph kept the old look while everything round it
/// changed): drawn as the core's memory line is — smooth lines over soft washes
/// of their own colour, no grid, a dot where each line ends now. It runs from
/// edge to edge of its card, under the figures.
final class SpeedGraphView: UIView, BackdropTinted {
    /// PTLab 2.12: the download's line a window onto the background.
    var backdrop: CGImage? { didSet { if backdrop !== oldValue { showBackdrop(); paint(); drawnSize = nil; setNeedsLayout() } } }
    private let downTint = BackdropTint(stroke: 1.8, cap: .round)
    var tints: [BackdropTint] { [downTint] }

    private let down = CAShapeLayer()
    private let up = CAShapeLayer()
    private let downWash = CAGradientLayer()
    private let downWashShape = CAShapeLayer()
    private let upWash = CAGradientLayer()
    private let upWashShape = CAShapeLayer()
    private let downDot = CAShapeLayer()
    private let upDot = CAShapeLayer()
    static let downColor = UIColor(red: 0.33, green: 0.75, blue: 0.91, alpha: 1)
    static let upColor = UIColor(red: 0.93, green: 0.26, blue: 0.36, alpha: 1)
    /// 3.5.28 (the owner): the line «сейчас» under the session's columns is neutral —
    /// the download in the text's colour, the upload grey and dashed — so the
    /// columns above keep the blue and red to themselves.
    static let liveDownColor = UIColor.label
    static let liveUpColor = UIColor.secondaryLabel
    var history = TrafficHistory() { didSet { drawnSize = nil; setNeedsLayout() } }
    /// 3.5.10: the size the lines were last built for; a layout pass that changes
    /// nothing (the page moving, its insets settling) builds nothing.
    private var drawnSize: CGSize?
    /// The highest speed shown, bytes per second (for the caption).
    private(set) var peak: Int64 = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        for (wash, shape) in [(downWash, downWashShape), (upWash, upWashShape)] {
            wash.mask = shape
            layer.addSublayer(wash)
        }
        for line in [down, up] {
            line.fillColor = nil
            line.lineWidth = 1.8
            line.lineJoin = .round
            line.lineCap = .round
            layer.addSublayer(line)
        }
        up.lineDashPattern = [4, 3]
        for dot in [downDot, upDot] {
            dot.lineWidth = 1.5
            layer.addSublayer(dot)
        }
        paint()
        // Nothing is drawn outside the graph's own box.
        layer.masksToBounds = true
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    /// The neutral colours follow the theme (layers keep a resolved colour).
    private func paint() {
        let style = AnalyticsLook.style
        let downColor = (downOverride ?? (style == .unified ? AnalyticsLook.download : Self.liveDownColor)).resolvedColor(with: traitCollection)
        let upColor = (upOverride ?? (style == .unified ? AnalyticsLook.upload : Self.liveUpColor)).resolvedColor(with: traitCollection)
        downWash.colors = [downColor.withAlphaComponent(0.12).cgColor, downColor.withAlphaComponent(0).cgColor]
        upWash.colors = [upColor.withAlphaComponent(0).cgColor, upColor.withAlphaComponent(0).cgColor]
        down.strokeColor = backdrop != nil ? UIColor.clear.cgColor : downColor.cgColor
        up.strokeColor = upColor.cgColor
        downDot.fillColor = downColor.cgColor
        upDot.fillColor = upColor.cgColor
        let ring = (traitCollection.userInterfaceStyle == .dark ? UIColor.black : UIColor.white).withAlphaComponent(0.9)
        downDot.strokeColor = ring.cgColor
        upDot.strokeColor = ring.cgColor
    }

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        if traitCollection.hasDifferentColorAppearance(comparedTo: previous) { paint() }
    }

    /// A new accent (3.6.21: the unified look draws in it).
    func repaint() { paint() }

    /// PTLab 2.11: the download's colour taken from the background behind the card.
    var downOverride: UIColor? { didSet { paint() } }
    /// PTLab 2.15: the upload's colour, set from outside.
    var upOverride: UIColor? { didSet { paint() } }

    override func layoutSubviews() {
        super.layoutSubviews()
        alignBackdrop()
        guard drawnSize != bounds.size else { return }
        drawnSize = bounds.size
        peak = max(0, (history.down + history.up).max() ?? 0)
        let scale = max(1, peak)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let series: [([Int64], CAShapeLayer, CAGradientLayer, CAShapeLayer, CAShapeLayer)] = [
            (history.down, down, downWash, downWashShape, downDot), (history.up, up, upWash, upWashShape, upDot),
        ]
        for (samples, line, wash, shape, dot) in series {
            let points = self.points(samples, peak: scale)
            let path = Self.smooth(points)
            line.path = path
            wash.frame = bounds
            let area = UIBezierPath(cgPath: path)
            area.addLine(to: CGPoint(x: bounds.width, y: bounds.height))
            area.addLine(to: CGPoint(x: points.first?.x ?? 0, y: bounds.height))
            area.close()
            shape.path = area.cgPath
            if let last = points.last, samples.count > 1 {
                let x = min(last.x, bounds.width - 5)
                dot.path = UIBezierPath(ovalIn: CGRect(x: x - 3.5, y: last.y - 3.5, width: 7, height: 7)).cgPath
            } else {
                dot.path = nil
            }
        }
        downTint.mask.lineJoin = .round
        downTint.set(path: backdrop != nil ? down.path : nil)
        CATransaction.commit()
    }

    private func points(_ samples: [Int64], peak: Int64) -> [CGPoint] {
        let count = TrafficHistory.capacity
        let step = bounds.width / CGFloat(max(1, count - 1))
        // Room for the end dots at the top and the bottom.
        let base = bounds.height - 4
        let room = max(1, bounds.height - 9)
        let offset = count - samples.count
        var points: [CGPoint] = []
        if offset > 0 { points.append(CGPoint(x: 0, y: base)) }
        for (index, sample) in samples.enumerated() {
            let share = min(1, max(0, CGFloat(sample) / CGFloat(peak)))
            points.append(CGPoint(x: CGFloat(offset + index) * step, y: base - share * room))
        }
        return points
    }

    /// Through the midpoints, each point a control: the curve never leaves the
    /// range of its points (no dip under the floor, no peak over the top).
    static func smooth(_ points: [CGPoint]) -> CGPath {
        let path = UIBezierPath()
        guard let first = points.first else { return path.cgPath }
        path.move(to: first)
        guard points.count > 2 else {
            points.dropFirst().forEach { path.addLine(to: $0) }
            return path.cgPath
        }
        for index in 1 ..< points.count - 1 {
            let point = points[index], next = points[index + 1]
            path.addQuadCurve(to: CGPoint(x: (point.x + next.x) / 2, y: (point.y + next.y) / 2), controlPoint: point)
        }
        path.addLine(to: points[points.count - 1])
        return path.cgPath
    }
}

/// A ring split between parts (3.5): the session's traffic, download against
/// upload, with the total in the middle.
final class RingChart: UIView, BackdropTinted {
    /// PTLab 2.12: the first part a window onto the background.
    var backdrop: CGImage? { didSet { if backdrop !== oldValue { showBackdrop() } } }
    private lazy var head = BackdropTint(stroke: lineWidth)
    var tints: [BackdropTint] { [head] }

    override func layoutSubviews() {
        super.layoutSubviews()
        alignBackdrop()
    }

    /// 3.5.10: redrawn only when a value changed (it was redrawn every second).
    var parts: [(value: Double, color: UIColor)] = [] {
        didSet {
            guard parts.map(\.value) != oldValue.map(\.value) || parts.map(\.color) != oldValue.map(\.color) else { return }
            setNeedsDisplay()
        }
    }
    var lineWidth: CGFloat = 11

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        contentMode = .redraw
        isOpaque = false
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    override func draw(_: CGRect) {
        guard let context = UIGraphicsGetCurrentContext() else { return }
        let radius = min(bounds.width, bounds.height) / 2 - lineWidth / 2
        let center = CGPoint(x: bounds.midX, y: bounds.midY)
        context.setLineWidth(lineWidth)
        context.setLineCap(.round)
        let shown = parts.filter { $0.value > 0 }
        let total = shown.reduce(0) { $0 + $1.value }
        guard total > 0, let first = shown.first else {
            head.set(path: nil)
            context.setStrokeColor(UIColor.label.withAlphaComponent(0.07).cgColor)
            context.addArc(center: center, radius: radius, startAngle: 0, endAngle: .pi * 2, clockwise: false)
            context.strokePath()
            return
        }
        if backdrop != nil {
            // PTLab 2.12: the first part through the window, the others drawn as arcs.
            head.mask.lineWidth = lineWidth
            let start = -CGFloat.pi / 2
            var angle = start + CGFloat(first.value / total) * .pi * 2
            head.set(path: shown.count == 1
                ? UIBezierPath(arcCenter: center, radius: radius, startAngle: 0, endAngle: .pi * 2, clockwise: true).cgPath
                : UIBezierPath(arcCenter: center, radius: radius, startAngle: start, endAngle: angle, clockwise: true).cgPath)
            context.setLineCap(.butt)
            for part in shown.dropFirst() {
                let sweep = CGFloat(part.value / total) * .pi * 2
                context.setStrokeColor(part.color.cgColor)
                context.addArc(center: center, radius: radius, startAngle: angle, endAngle: angle + sweep, clockwise: false)
                context.strokePath()
                angle += sweep
            }
            return
        }
        head.set(path: nil)
        // 3.5.11 (the owner): the parts meet edge to edge. 3.6 (the owner: a thin
        // line at the join): the ring is drawn once, whole, and the other parts are
        // painted into it — so nothing of the background shows through where two
        // parts meet, and every part has the same edges.
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        context.setStrokeColor(first.color.cgColor)
        context.addArc(center: center, radius: radius, startAngle: 0, endAngle: .pi * 2, clockwise: false)
        context.strokePath()
        context.setBlendMode(.sourceAtop)
        var angle = -CGFloat.pi / 2 + CGFloat(first.value / total) * .pi * 2
        let reach = radius + lineWidth
        for part in shown.dropFirst() {
            let sweep = CGFloat(part.value / total) * .pi * 2
            context.setFillColor(part.color.cgColor)
            context.move(to: center)
            context.addArc(center: center, radius: reach, startAngle: angle, endAngle: angle + sweep, clockwise: false)
            context.closePath()
            context.fillPath()
            angle += sweep
        }
        context.endTransparencyLayer()
    }
}

/// A half-circle gauge (3.5): the connected server's delay. Its track is
/// tinted green, orange and red where those values lie; the arc fills up to the
/// value in its own colour and a dot marks the end.
final class GaugeView: UIView, BackdropTinted {
    /// PTLab 2.12: the zones and the arc windows onto the background, deeper as
    /// the delay grows (how solid each is).
    var backdrop: CGImage? { didSet { if backdrop !== oldValue { showBackdrop() } } }
    static let zoneDensity: [Float] = [0.4, 0.68, 1]
    private lazy var zoneTints = Self.zoneDensity.map { BackdropTint(stroke: lineWidth, opacity: $0 * 0.5) }
    private lazy var arcTint = BackdropTint(stroke: lineWidth, cap: .round)
    /// The value's white dot, over the windows.
    private let tipDot: CAShapeLayer = {
        let dot = CAShapeLayer()
        dot.fillColor = UIColor.white.cgColor
        dot.actions = ["path": NSNull()]
        return dot
    }()
    var tints: [BackdropTint] { zoneTints + [arcTint] }

    override func layoutSubviews() {
        super.layoutSubviews()
        alignBackdrop()
    }

    /// The value and the scale's end; nil: no value (only the track).
    var value: Double? { didSet { if value != oldValue { setNeedsDisplay() } } }
    var maximum: Double = 800
    /// Where the colours change, ascending, with the colour below each.
    var zones: [(upTo: Double, color: UIColor)] = [(250, .systemGreen), (500, .systemOrange), (.infinity, .systemRed)]
    var lineWidth: CGFloat = 10
    /// 3.6.21 (unified look): one quiet track; only the arc to the value has a colour.
    var neutralTrack = false
    /// How strongly the zones show on the track (PTLab 2.8: stronger in the accent's shades).
    var trackAlpha: CGFloat = 0.38

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        contentMode = .redraw
        isOpaque = false
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    func color(for value: Double) -> UIColor {
        zones.first { value <= $0.upTo }?.color ?? .systemRed
    }

    override func draw(_: CGRect) {
        guard let context = UIGraphicsGetCurrentContext() else { return }
        let radius = min(bounds.width / 2, bounds.height) - lineWidth / 2 - 1
        let center = CGPoint(x: bounds.midX, y: bounds.maxY - 1)
        func angle(_ v: Double) -> CGFloat { .pi + CGFloat(min(max(v / maximum, 0), 1)) * .pi }
        context.setLineWidth(lineWidth)
        context.setLineCap(.round)
        if backdrop != nil {
            // PTLab 2.12: the zones and the arc through the windows.
            var from = 0.0
            for (index, zone) in zones.enumerated() where index < zoneTints.count {
                let end = min(zone.upTo, maximum)
                let tint = zoneTints[index]
                tint.mask.lineWidth = lineWidth
                tint.set(path: end > from ? UIBezierPath(arcCenter: center, radius: radius, startAngle: angle(from), endAngle: angle(end), clockwise: true).cgPath : nil)
                from = max(from, end)
            }
            arcTint.mask.lineWidth = lineWidth
            if let value {
                let zone = zones.firstIndex { value <= $0.upTo } ?? zones.count - 1
                arcTint.layer.opacity = Self.zoneDensity[min(zone, Self.zoneDensity.count - 1)]
                arcTint.set(path: UIBezierPath(arcCenter: center, radius: radius, startAngle: .pi, endAngle: max(.pi + 0.001, angle(value)), clockwise: true).cgPath)
                let tip = CGPoint(x: center.x + radius * cos(angle(value)), y: center.y + radius * sin(angle(value)))
                let dot = lineWidth * 0.42
                if layer.sublayers?.last !== tipDot { layer.addSublayer(tipDot) }
                tipDot.path = UIBezierPath(ovalIn: CGRect(x: tip.x - dot, y: tip.y - dot, width: dot * 2, height: dot * 2)).cgPath
            } else {
                arcTint.set(path: nil)
                tipDot.path = nil
            }
            return
        }
        for tint in tints { tint.set(path: nil) }
        tipDot.path = nil
        // The track, tinted by zone.
        var start = 0.0
        if neutralTrack {
            context.setStrokeColor(UIColor.label.withAlphaComponent(0.09).cgColor)
            context.addArc(center: center, radius: radius, startAngle: .pi, endAngle: 2 * .pi, clockwise: false)
            context.strokePath()
            start = .infinity
        }
        for zone in zones where start.isFinite {
            let end = min(zone.upTo, maximum)
            guard end > start else { continue }
            // 3.5.28 (the owner): the three zones are seen on the track (0.16 was lost).
            context.setStrokeColor(zone.color.resolvedColor(with: traitCollection).withAlphaComponent(trackAlpha).cgColor)
            context.setLineCap(.butt)
            context.addArc(center: center, radius: radius, startAngle: angle(start), endAngle: angle(end), clockwise: false)
            context.strokePath()
            start = end
        }
        guard let value else { return }
        let tint = color(for: value)
        context.setLineCap(.round)
        context.setStrokeColor(tint.cgColor)
        context.addArc(center: center, radius: radius, startAngle: .pi, endAngle: max(.pi + 0.001, angle(value)), clockwise: false)
        context.strokePath()
        let tip = CGPoint(x: center.x + radius * cos(angle(value)), y: center.y + radius * sin(angle(value)))
        let dot = lineWidth * 0.42
        context.setFillColor(UIColor.white.cgColor)
        context.fillEllipse(in: CGRect(x: tip.x - dot, y: tip.y - dot, width: dot * 2, height: dot * 2))
    }
}

/// An area line over time (3.5): the core's memory in the last two minutes,
/// scaled to the extension's limit, which shows as a dashed line when it is near.
final class SparklineView: UIView {
    var values: [Double] = [] { didSet { if values != oldValue { setNeedsDisplay() } } }
    var capacity = 120
    var color: UIColor = .systemPurple { didSet { setNeedsDisplay() } }
    /// The top of the scale; the line of the limit is drawn when values reach half of it.
    var ceiling: Double = 1

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        contentMode = .redraw
        isOpaque = false
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    override func draw(_: CGRect) {
        guard let context = UIGraphicsGetCurrentContext() else { return }
        let peak = values.max() ?? 0
        // Scaled to what is drawn, with room above; the limit only when it matters.
        let top = max(peak * 1.25, ceiling * 0.5, 1)
        let showsLimit = peak > ceiling * 0.5
        let scale = showsLimit ? max(top, ceiling * 1.05) : top
        let height = bounds.height - 2
        func y(_ v: Double) -> CGFloat { bounds.height - 1 - CGFloat(v / scale) * height }
        if showsLimit {
            context.setStrokeColor(UIColor.systemRed.withAlphaComponent(0.5).cgColor)
            context.setLineWidth(1)
            context.setLineDash(phase: 0, lengths: [3, 3])
            context.move(to: CGPoint(x: 0, y: y(ceiling)))
            context.addLine(to: CGPoint(x: bounds.width, y: y(ceiling)))
            context.strokePath()
            context.setLineDash(phase: 0, lengths: [])
        }
        guard values.count > 1 else { return }
        let step = bounds.width / CGFloat(max(1, capacity - 1))
        let offset = CGFloat(capacity - values.count) * step
        let line = UIBezierPath()
        for (index, value) in values.enumerated() {
            let point = CGPoint(x: offset + CGFloat(index) * step, y: y(value))
            if index == 0 { line.move(to: point) } else { line.addLine(to: point) }
        }
        let area = UIBezierPath(cgPath: line.cgPath)
        area.addLine(to: CGPoint(x: bounds.width, y: bounds.height))
        area.addLine(to: CGPoint(x: offset, y: bounds.height))
        area.close()
        context.saveGState()
        context.addPath(area.cgPath)
        context.clip()
        let colors = [color.withAlphaComponent(0.3).cgColor, color.withAlphaComponent(0).cgColor] as CFArray
        if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) {
            context.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: bounds.height), options: [])
        }
        context.restoreGState()
        context.setStrokeColor(color.cgColor)
        context.setLineWidth(2)
        context.setLineJoin(.round)
        context.addPath(line.cgPath)
        context.strokePath()
    }
}

/// 3.5.23: the session's traffic over time, a column per span: download below,
/// upload on it, one shape with one rounding (the owner: the two parts must meet,
/// not stand apart), a thin line of the card's tone between them.
final class TimelineBarsView: UIView {
    /// 3.6.1 (the owner, variant 6): the session's columns grey with the upload in
    /// the app's accent — nothing else on the page uses them; the ring below keeps
    /// the blue and red.
    static let downColor = UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(red: 0.29, green: 0.29, blue: 0.32, alpha: 1) : UIColor(red: 0.78, green: 0.78, blue: 0.8, alpha: 1) }
    static var upColor: UIColor { Theme.accent }
    var buckets: [TrafficTimeline.Bucket] = [] { didSet { if buckets != oldValue { setNeedsDisplay() } } }
    /// 3.6.21 (unified look): the columns' own colours, and the places where a long
    /// quiet spell was joined into one break.
    var downTint: UIColor = TimelineBarsView.downColor { didSet { if downTint != oldValue { setNeedsDisplay() } } }
    var upTint: UIColor { get { upTintStored ?? Self.upColor } set { upTintStored = newValue; setNeedsDisplay() } }
    private var upTintStored: UIColor?
    var gaps: Set<Int> = [] { didSet { if gaps != oldValue { setNeedsDisplay() } } }
    /// 3.5.25: columns the card has room for — the session fills them from the left
    /// (one column at the start of a session no longer took the whole card).
    var slots = 30 { didSet { if slots != oldValue { setNeedsDisplay() } } }
    /// 3.5.25: the height a full column stands for, at least: a few kilobytes no
    /// longer fill the card to the top.
    var minimumPeak: Int64 = 1 { didSet { if minimumPeak != oldValue { setNeedsDisplay() } } }
    var separator: UIColor = .secondarySystemBackground

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        contentMode = .redraw
        isOpaque = false
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        // PTLab 3.39: not for any change: they were drawn anew each time a sheet came or went.
        if traitCollection.hasDifferentColorAppearance(comparedTo: previous) || traitCollection.displayScale != previous?.displayScale { setNeedsDisplay() }
    }

    override func draw(_: CGRect) {
        guard let context = UIGraphicsGetCurrentContext(), bounds.width > 4, bounds.height > 4 else { return }
        let height = bounds.height - 1
        // 3.5.26 (the owner): no guide lines — as clean as the live graph.
        guard !buckets.isEmpty else { return }
        let peak = max(minimumPeak, buckets.map(\.total).max() ?? 1)
        let count = CGFloat(max(slots, buckets.count))
        let gap: CGFloat = count > 40 ? 2 : 4
        let width = max(1.5, (bounds.width - gap * (count - 1)) / count)
        // 3.6 (the owner: the red top looked blurred over the blue, the ring's join is
        // sharp): every edge on the screen's pixel grid, and the two colours meet
        // directly, as in the ring — no blended separator line between them.
        let scale = max(1, window?.screen.scale ?? traitCollection.displayScale)
        func snap(_ value: CGFloat) -> CGFloat { (value * scale).rounded() / scale }
        for (index, bucket) in buckets.enumerated() {
            let left = snap(CGFloat(index) * (width + gap))
            let right = snap(CGFloat(index) * (width + gap) + width)
            let barWidth = max(1 / scale, right - left)
            if gaps.contains(index) {
                // A break: two short slanted strokes on the floor, «//».
                context.saveGState()
                context.setStrokeColor(UIColor.tertiaryLabel.resolvedColor(with: traitCollection).cgColor)
                context.setLineWidth(1.5)
                context.setLineCap(.round)
                let mid = left + barWidth / 2
                for dx in [-2.5, 2.5] as [CGFloat] {
                    context.move(to: CGPoint(x: mid + dx - 2, y: height))
                    context.addLine(to: CGPoint(x: mid + dx + 2, y: height - 9))
                }
                context.strokePath()
                context.restoreGState()
                continue
            }
            // 3.6.19 (the owner: one busy half hour flattened the rest into dashes):
            // heights by the square root of the traffic — a column of a twentieth of
            // the busiest still stands at a fifth of it; «больше всего» keeps the bytes.
            let share = sqrt(CGFloat(bucket.total) / CGFloat(peak))
            let raw = max(bucket.total > 0 ? 3 : 1.5, height * min(1, share))
            let top = snap(height - raw)
            let total = height - top
            let shape = CGRect(x: left, y: top, width: barWidth, height: total)
            let radius = min(barWidth / 2, 4)
            context.saveGState()
            // 3.6 (the owner: the red top looked wider than the blue): the column is
            // drawn once and the upload painted into it, so both parts share one edge
            // (a fill over a fill doubled the edge's soft pixels under the red).
            context.beginTransparencyLayer(auxiliaryInfo: nil)
            // The upload is at least as tall as the corner (a thinner sliver was cut into
            // a crescent), and a column too low for two parts is one colour.
            let low = total < radius * 2 + 4
            let upShare = bucket.total > 0 ? CGFloat(bucket.up) / CGFloat(bucket.total) : 0
            let base: UIColor = bucket.total == 0 ? UIColor.label.withAlphaComponent(0.1)
                : (low && upShare > 0.5 ? upTint : downTint).resolvedColor(with: traitCollection)
            context.setFillColor(base.cgColor)
            context.addPath(UIBezierPath(roundedRect: shape, cornerRadius: radius).cgPath)
            context.fillPath()
            if bucket.up > 0, !low {
                let up = upShare >= 1 ? total : snap(min(total - radius - 2, max(radius + 1, total * upShare)))
                context.setBlendMode(.sourceAtop)
                context.setFillColor(upTint.resolvedColor(with: traitCollection).cgColor)
                context.fill(CGRect(x: left - 1, y: top - 1, width: barWidth + 2, height: up + 1))
            }
            context.endTransparencyLayer()
            context.restoreGState()
        }
    }
}

/// PTLab 2.9 (the owner, «столбики по часам»): the session's traffic as in
/// Screen Time — a column per clock hour, one colour (both ways together), the
/// hour under every third column. Heights by the square root of the traffic,
/// as the session's columns since 3.6.19; an empty hour is a low stub.
final class HourBarsView: UIView, BackdropTinted {
    var backdrop: CGImage? { didSet { if backdrop !== oldValue { showBackdrop() } } }
    private let fill = BackdropTint()
    var tints: [BackdropTint] { [fill] }

    struct Hour: Equatable {
        /// The hour's start, seconds since 1970.
        let start: Int64
        let bytes: Int64
    }

    var hours: [Hour] = [] { didSet { if hours != oldValue { setNeedsDisplay() } } }
    var color: UIColor = AnalyticsLook.Calm.down { didSet { if color != oldValue { setNeedsDisplay() } } }
    /// The height a full column stands for, at least.
    var minimumPeak: Int64 = 60_000_000 { didSet { if minimumPeak != oldValue { setNeedsDisplay() } } }
    /// Columns the card has room for; a short session fills them from the left.
    var slots = 12 { didSet { if slots != oldValue { setNeedsDisplay() } } }
    /// PTLab 2.19: seconds a column stands for (an hour, or less early in a session).
    var width: Int64 = 3600 { didSet { if width != oldValue { setNeedsDisplay() } } }
    static let labelRoom: CGFloat = 18

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        contentMode = .redraw
        isOpaque = false
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        // PTLab 3.39: not for any change: they were drawn anew each time a sheet came or went.
        if traitCollection.hasDifferentColorAppearance(comparedTo: previous) || traitCollection.displayScale != previous?.displayScale { setNeedsDisplay() }
    }

    override func draw(_: CGRect) {
        guard let context = UIGraphicsGetCurrentContext(), bounds.width > 4, bounds.height > Self.labelRoom + 4 else { return }
        let height = bounds.height - Self.labelRoom
        let count = CGFloat(max(slots, hours.count))
        let gap: CGFloat = count > 18 ? 3 : 5
        let width = max(2, (bounds.width - gap * (count - 1)) / count)
        let scale = max(1, window?.screen.scale ?? traitCollection.displayScale)
        func snap(_ value: CGFloat) -> CGFloat { (value * scale).rounded() / scale }
        // PTLab 2.29 (the owner: only the floor line away, as the TCP/UDP columns have
        // none — not their tracks): the columns stand on nothing; the rounding follows
        // the column's width (2.26: a fixed 5 pt made a long session's narrow ones round).
        let radius = max(1.5, min(5, width * 0.24))
        // 3.6.25 (the owner): a dashed line under the columns again.
        context.saveGState()
        context.setStrokeColor(UIColor.label.withAlphaComponent(0.18).resolvedColor(with: traitCollection).cgColor)
        context.setLineWidth(1 / scale)
        context.setLineDash(phase: 0, lengths: [3, 3])
        context.move(to: CGPoint(x: 0, y: height - 0.5 / scale))
        context.addLine(to: CGPoint(x: bounds.width, y: height - 0.5 / scale))
        context.strokePath()
        context.restoreGState()
        let peak = max(minimumPeak, hours.map(\.bytes).max() ?? 1)
        let tint = color.resolvedColor(with: traitCollection)
        let clock = Language.dates(self.width >= 3600 ? "HH" : "HH:mm")
        let font = Theme.digits(Theme.font(.caption2).pointSize, .regular)
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: UIColor.secondaryLabel.resolvedColor(with: traitCollection)]
        var calendar = Calendar.current
        calendar.timeZone = .current
        let windowed = backdrop != nil
        let columns = CGMutablePath()
        for (index, hour) in hours.enumerated() {
            let left = snap(CGFloat(index) * (width + gap))
            let barWidth = max(1 / scale, snap(CGFloat(index) * (width + gap) + width) - left)
            let share = sqrt(CGFloat(hour.bytes) / CGFloat(peak))
            // PTLab 2.23 (the owner: the tallest looked sharp): it stops 2 pt under the
            // top, so its rounding is not cut by the graph's edge.
            // An empty place: a low stub. The tallest stops 2 pt under the top (2.23).
            let raw = hour.bytes > 0 ? max(radius + 2, (height - 3) * min(1, share)) : 2
            let top = snap(height - raw)
            let shape = CGRect(x: left, y: top, width: barWidth, height: height - top)
            let corner = min(radius, barWidth / 2)
            let column = UIBezierPath(roundedRect: shape, byRoundingCorners: [.topLeft, .topRight], cornerRadii: CGSize(width: corner, height: corner)).cgPath
            if windowed, hour.bytes > 0 {
                columns.addPath(column)
            } else {
                context.setFillColor(hour.bytes > 0 ? tint.cgColor : UIColor.label.withAlphaComponent(0.1).cgColor)
                context.addPath(column)
                context.fillPath()
            }
            // Every third hour of the clock (00, 03, … 21) is named under its column.
            let date = Date(timeIntervalSince1970: TimeInterval(hour.start))
            // Hours: every third hour of the clock; shorter columns: every third column
            // of the clock's own steps (12:00, 12:15, 12:30 …).
            if self.width >= 3600 {
                guard calendar.component(.hour, from: date) % 3 == 0 else { continue }
            } else {
                let local = hour.start + Int64(TimeZone.current.secondsFromGMT(for: date))
                guard (local / self.width) % 3 == 0 else { continue }
            }
            let text = clock.string(from: date) as NSString
            let size = text.size(withAttributes: attributes)
            let x = min(max(0, left + barWidth / 2 - size.width / 2), bounds.width - size.width)
            text.draw(at: CGPoint(x: x, y: height + 4), withAttributes: attributes)
        }
        fill.set(path: windowed ? columns : nil)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        alignBackdrop()
    }
}

/// Routes as rings, one inside the other (3.5): each route its own track, its
/// arc as long as its share of the traffic seen; the largest outside.
final class RouteRingsView: UIView, BackdropTinted {
    /// PTLab 2.12: the first route's arc a window onto the background.
    var backdrop: CGImage? { didSet { if backdrop !== oldValue { showBackdrop() } } }
    private let head = BackdropTint(stroke: 10, cap: .round)
    var tints: [BackdropTint] { [head] }

    override func layoutSubviews() {
        super.layoutSubviews()
        alignBackdrop()
    }

    var parts: [(value: Double, color: UIColor)] = [] {
        didSet {
            guard parts.map(\.value) != oldValue.map(\.value) || parts.map(\.color) != oldValue.map(\.color) else { return }
            setNeedsDisplay()
        }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        contentMode = .redraw
        isOpaque = false
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    override func draw(_: CGRect) {
        guard let context = UIGraphicsGetCurrentContext() else { return }
        let side = min(bounds.width, bounds.height)
        guard side > 8 else { return }
        // 3.5.3: as many rings as routes (empty tracks inside looked unfinished).
        let rings = max(1, parts.count)
        let line = max(4, min(10, side / CGFloat(max(3, rings) * 2 + 3)))
        let gap = line * 0.45
        let center = CGPoint(x: bounds.midX, y: bounds.midY)
        let total = parts.reduce(0) { $0 + max(0, $1.value) }
        context.setLineWidth(line)
        context.setLineCap(.round)
        head.set(path: nil)
        head.mask.lineWidth = line
        for ring in 0 ..< rings {
            let radius = side / 2 - line / 2 - CGFloat(ring) * (line + gap)
            guard radius > line / 2 else { break }
            context.setStrokeColor(UIColor.label.withAlphaComponent(0.07).cgColor)
            context.addArc(center: center, radius: radius, startAngle: 0, endAngle: .pi * 2, clockwise: false)
            context.strokePath()
            guard ring < parts.count, total > 0, parts[ring].value > 0 else { continue }
            let share = CGFloat(parts[ring].value / total)
            let start = -CGFloat.pi / 2
            if ring == 0, backdrop != nil {
                head.set(path: UIBezierPath(arcCenter: center, radius: radius, startAngle: start,
                                            endAngle: start + max(0.02, share * .pi * 2 - 0.001), clockwise: true).cgPath)
                continue
            }
            context.setStrokeColor(parts[ring].color.cgColor)
            context.addArc(center: center, radius: radius, startAngle: start, endAngle: start + max(0.02, share * .pi * 2 - 0.001), clockwise: false)
            context.strokePath()
        }
    }
}

/// Columns over time, two series stacked (3.5): the open TCP and UDP
/// connections in the last minute, a column every two seconds.
final class ColumnsView: UIView, BackdropTinted {
    /// PTLab 2.12: the lower series (TCP) a window onto the background.
    var backdrop: CGImage? { didSet { if backdrop !== oldValue { showBackdrop() } } }
    private let lowerTint = BackdropTint()
    var tints: [BackdropTint] { [lowerTint] }

    override func layoutSubviews() {
        super.layoutSubviews()
        alignBackdrop()
    }

    var lower: [Int] = [] { didSet { if lower != oldValue { setNeedsDisplay() } } }
    var upper: [Int] = [] { didSet { if upper != oldValue { setNeedsDisplay() } } }
    var lowerColor: UIColor = .systemIndigo
    var upperColor: UIColor = .systemOrange
    var columns = 30

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        contentMode = .redraw
        isOpaque = false
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    override func draw(_: CGRect) {
        guard let context = UIGraphicsGetCurrentContext() else { return }
        let count = min(lower.count, upper.count)
        let gap: CGFloat = 3
        let width = (bounds.width - gap * CGFloat(columns - 1)) / CGFloat(columns)
        var highest = 4
        for (a, b) in zip(lower, upper) { highest = max(highest, a + b) }
        let peak = CGFloat(highest)
        let windowed = backdrop != nil
        let lowers = CGMutablePath()
        // Empty places first: the columns come in from the right.
        for slot in 0 ..< columns {
            let x = CGFloat(slot) * (width + gap)
            let index = count - columns + slot
            context.setFillColor(UIColor.label.withAlphaComponent(0.05).cgColor)
            context.addPath(UIBezierPath(roundedRect: CGRect(x: x, y: 0, width: width, height: bounds.height), cornerRadius: min(3, width / 2)).cgPath)
            context.fillPath()
            guard index >= 0 else { continue }
            let below = CGFloat(lower[index]) / peak * bounds.height
            let above = CGFloat(upper[index]) / peak * bounds.height
            let column = CGRect(x: x, y: bounds.height - below - above, width: width, height: below + above)
            guard column.height > 0.5 else { continue }
            context.saveGState()
            context.addPath(UIBezierPath(roundedRect: column, cornerRadius: min(3, width / 2)).cgPath)
            context.clip()
            context.setFillColor(upperColor.cgColor)
            context.fill(CGRect(x: x, y: column.minY, width: width, height: above))
            if windowed {
                // The lower part's own shape: the column's rounding where it ends.
                let lower = CGRect(x: x, y: bounds.height - below, width: width, height: below)
                let radius = min(3, width / 2)
                let corners: UIRectCorner = above > 0.5 ? [.bottomLeft, .bottomRight] : .allCorners
                if below > 0.5 { lowers.addPath(UIBezierPath(roundedRect: lower, byRoundingCorners: corners, cornerRadii: CGSize(width: radius, height: radius)).cgPath) }
            } else {
                context.setFillColor(lowerColor.cgColor)
                context.fill(CGRect(x: x, y: bounds.height - below, width: width, height: below))
            }
            context.restoreGState()
        }
        lowerTint.set(path: windowed ? lowers : nil)
    }
}

/// A grouped card of rows, as the settings draw them (3.5, the owner's
/// «вариант A»): a list a glance runs down, with small charts where they help.
final class AnalyticsGroup: UIView {
    let stack = UIStackView(.vertical, spacing: 0, alignment: .fill, [])

    init() {
        super.init(frame: .zero)
        backgroundColor = AnalyticsLook.card
        layer.cornerRadius = 20
        layer.cornerCurve = .continuous
        addSubview(stack)
        stack.pin(to: self, insets: UIEdgeInsets(top: 2, left: 14, bottom: 2, right: 14))
        Prefs.appearanceChanged.observe(self) { [weak self] in self?.backgroundColor = AnalyticsLook.card }
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    /// 3.5 beta 4 (the owner): no lines between the parts.
    func add(_ views: [UIView]) {
        for view in views { stack.addArrangedSubview(view) }
    }

    /// The caption above a group: small capitals in the secondary colour.
    static func caption(_ text: String) -> UIView {
        let label = UILabel(text.uppercased(), font: Theme.font(.caption1), color: .secondaryLabel)
        return Classic.padded(label, UIEdgeInsets(top: 0, left: 6, bottom: 0, right: 6))
    }
}

/// One row: a title and its value, and a
/// chevron when it opens something.
final class AnalyticsRow: UIView {
    let title = UILabel(font: Theme.font(.subheadline))
    let value = UILabel(font: Theme.digits(Theme.font(.subheadline).pointSize, .regular), color: .secondaryLabel)
    private let press = TapControl()

    init(_ text: String, dot: UIColor? = nil, onTap: (() -> Void)? = nil) {
        super.init(frame: .zero)
        title.text = text
        title.lineBreakMode = .byTruncatingTail
        title.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        value.textAlignment = .right
        value.setContentHuggingPriority(.required, for: .horizontal)
        var line: [UIView] = []
        if let dot {
            let mark = UIView()
            mark.backgroundColor = dot
            mark.layer.cornerRadius = 4
            mark.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([mark.widthAnchor.constraint(equalToConstant: 8), mark.heightAnchor.constraint(equalToConstant: 8)])
            line.append(mark)
        }
        line += [title, UIView(), value]
        if onTap != nil {
            let chevron = UIImageView(image: UIImage(systemName: "chevron.right", withConfiguration: UIImage.SymbolConfiguration(font: Theme.font(.footnote, .semibold))))
            chevron.tintColor = .tertiaryLabel
            chevron.setContentHuggingPriority(.required, for: .horizontal)
            line.append(chevron)
        }
        let top = UIStackView(.horizontal, spacing: 10, alignment: .center, line)
        top.heightAnchor.constraint(greaterThanOrEqualToConstant: 20).isActive = true
        let column = UIStackView(.vertical, spacing: 8, alignment: .fill, [top])
        column.isUserInteractionEnabled = false
        press.pressScale = 1
        press.onTap = onTap
        press.isEnabled = onTap != nil
        press.isAccessibilityElement = true
        press.accessibilityTraits = onTap != nil ? .button : .staticText
        addSubview(press)
        press.pin(to: self)
        press.addSubview(column)
        column.pin(to: press, insets: UIEdgeInsets(top: 10, left: 0, bottom: 10, right: 0))
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    override var accessibilityLabel: String? {
        get { [title.text, value.text].compactMap { $0 }.joined(separator: ", ") }
        set {}
    }
}

/// The second Home page (3.5: the owner's «вариант A» — the speed large at the
/// top over its graph, then tiles). 3.5 (release, the owner: the page was too
/// busy): the session's two square tiles; 3.5.2: routes (4:2), connections as in
/// beta 4 (columns and two rows), the core's memory (4:2).
final class MinimalAnalyticsViewController: UIViewController, UIGestureRecognizerDelegate {
    private let scroll = HandoffScrollView()
    // 3.5 beta 2 (the owner: the page was larger than the rest of the app): smaller
    // figures, charts and rows throughout.
    // 3.5.28 (the owner): the speed now is the small part under the session's
    // columns.
    private let downSpeed = UILabel(font: Theme.digits(20, .semibold), color: SpeedGraphView.liveDownColor)
    private let downUnit = UILabel(font: Theme.font(12, .medium), color: .secondaryLabel)
    private let upSpeed = UILabel(font: Theme.digits(20, .semibold), color: SpeedGraphView.liveUpColor)
    private let upUnit = UILabel(font: Theme.font(12, .medium), color: .secondaryLabel)
    private let graph = SpeedGraphView()
    private let graphPeak = UILabel(font: Theme.digits(Theme.font(.caption2).pointSize, .medium), color: .secondaryLabel)
    private let graphHint = UILabel(L("Данные появятся после подключения"), font: Theme.font(.caption1), color: .secondaryLabel)
    private let sessionRow = AnalyticsRow(L("Сеанс"))
    /// 3.5.26 (the owner): the session under the page's title, small: «● Сеанс 00:39:22».
    private let sessionLine = UILabel(font: Theme.digits(Theme.font(.footnote).pointSize, .regular), color: .secondaryLabel)
    private let sessionDot = UIView()
    /// 3.5.26: «● TCP 3   ● UDP 0» under the columns.
    private let tcpCount = UILabel(font: Theme.digits(Theme.font(.subheadline).pointSize, .regular))
    private let udpCount = UILabel(font: Theme.digits(Theme.font(.subheadline).pointSize, .regular))
    // 3.5: each measure drawn its own way — a ring, a gauge, rings, a line.
    private let trafficRing = RingChart()
    private let trafficFigure = UILabel()
    private let trafficTotal = UILabel(font: Theme.digits(Theme.font(.footnote).pointSize, .semibold))
    private let downTotal = UILabel(font: Theme.digits(Theme.font(.subheadline).pointSize, .semibold))
    private let upTotal = UILabel(font: Theme.digits(Theme.font(.subheadline).pointSize, .semibold))
    /// 3.6.8 (the owner, variant «Б»): with the VPN off the tile shows the last
    /// session, greyed, with how long it lasted and when.
    private let trafficTitle = UILabel(L("Трафик за сеанс"), font: Theme.font(.footnote, .medium), color: .secondaryLabel)
    private let trafficNote = UILabel(" ", font: Theme.font(.caption1), color: .secondaryLabel)
    private var legendIcons: [(icon: UIImageView, color: UIColor)] = []
    private var lastSession: SessionSummary?
    private let delayGauge = GaugeView()
    private let delayValue = UILabel(font: Theme.digits(22, .semibold))
    private let delayCaption = UILabel(font: Theme.font(.footnote), color: .secondaryLabel, lines: 2)
    private let columns = ColumnsView()
    private let columnsPeak = UILabel(font: Theme.digits(Theme.font(.caption2).pointSize, .medium), color: .secondaryLabel)
    private var tcpRow: AnalyticsRow!
    private var udpRow: AnalyticsRow!
    private let routeRings = RouteRingsView()
    /// 3.6.21 (unified look): the routes as one ring of shares.
    private let routeRing = RingChart()
    /// The look this page was built with (PTLab switches it; the app keeps the shipped one).
    private let style = AnalyticsLook.style
    private var unified: Bool { style == .unified }
    /// PTLab 2.9: the calm palette and the traffic by the hour.
    private var calm: Bool { style == .calm }
    private let hourBars = HourBarsView()
    /// «Трафик по времени», and (PTLab 2.22, the owner: the marks were unclear) what a column stands for.
    private let timelineTitle = UILabel()
    /// PTLab 2.11: each card's colour from the background behind it (monochrome + accent).
    private weak var heroCard: UIView?
    private weak var trafficCard: UIView?
    private weak var delayCard: UIView?
    private weak var routesCard: UIView?
    private weak var connectionsCardView: UIView?
    private var heroTint: UIColor = Theme.accent
    private var trafficTint: UIColor = Theme.accent
    private var delayTint: UIColor = Theme.accent
    private var routesTint: UIColor = Theme.accent
    private var connectionsTint: UIColor = Theme.accent
    private weak var heroDownIcon: UIImageView?
    private weak var tcpDot: UIView?
    /// The background's colours and the cards' places the tints were taken for.
    private var tintedFor: String?
    /// PTLab 2.13 (the owner): under the top card, the colours of 3.6.21, 18 % more see-through.
    private static let lowerAlpha: CGFloat = 0.82
    private func lower(_ color: UIColor) -> UIColor { calm ? color.withAlphaComponent(Self.lowerAlpha) : color }
    /// PTLab 2.15 (the owner: the delay is the measure; routes and connections looked
    /// more solid than it): those two, the hourly columns and the line «сейчас» fainter.
    private static let fainterAlpha: CGFloat = 0.6
    private static let nowDown = UIColor.systemGray
    private static let nowUp = UIColor.systemGray.withAlphaComponent(0.4)
    private func fainter(_ color: UIColor) -> UIColor { calm ? color.withAlphaComponent(Self.fainterAlpha) : color }
    private var downTint: UIColor { unified ? AnalyticsLook.download : lower(SpeedGraphView.downColor) }
    private var upTint: UIColor { unified ? AnalyticsLook.upload : lower(SpeedGraphView.upColor) }
    /// 3.5.23: «Трафик по времени».
    private let timelineBars = TimelineBarsView()
    /// 3.5.28 (the owner: the «Сейчас | Сеанс» switch did not fit): one card, the
    /// session's columns large above, the speed now small below — no switch.
    private let timelineBox = UIStackView(.vertical, spacing: 4, alignment: .fill, [])
    private let sessionPeak = UILabel(font: Theme.digits(Theme.font(.caption2).pointSize, .medium), color: .secondaryLabel)
    private let timelineAxis = [UILabel(font: Theme.digits(Theme.font(.caption2).pointSize, .regular), color: .secondaryLabel),
                                UILabel(font: Theme.digits(Theme.font(.caption2).pointSize, .regular), color: .secondaryLabel),
                                UILabel(font: Theme.digits(Theme.font(.caption2).pointSize, .regular), color: .secondaryLabel)]
    private var timelineShownAt: Date?
    private let routeLegend = UIStackView(.vertical, spacing: 3, alignment: .fill, [])
    private let routesEmpty = UILabel(L("Данные соединений пока недоступны"), font: Theme.font(.footnote), color: .secondaryLabel, lines: 0)
    private var timer: Timer?
    private var visible = false

    static let tcpColor = UIColor.systemIndigo
    static let udpColor = UIColor.systemOrange
    /// 3.5.28 (the owner: too much blue and red): the servers in turquoise and the
    /// colours after it; the rest by what they are.
    static let serverColors: [UIColor] = [UIColor(red: 0.25, green: 0.82, blue: 0.72, alpha: 1), .systemGreen, .systemYellow, .systemTeal]
    static let directColor = UIColor(red: 0.43, green: 0.39, blue: 0.94, alpha: 1)
    /// Routes in the card: a ring and a line of the legend each.
    private static let routesShown = 4

    /// 3.5: a change of style while the page shows: its clock stops with it.
    deinit {
        timer?.invalidate()
        partsLink?.invalidate()
    }

    var isAtTop: Bool { scroll.contentOffset.y <= -scroll.adjustedContentInset.top + 1 }

    /// A pull past the top, handed to the pager (see HandoffScrollView).
    var onPull: ((CGFloat) -> Void)? {
        get { scroll.onPull }
        set { scroll.onPull = newValue }
    }

    var onPullEnd: ((CGFloat) -> Void)? {
        get { scroll.onPullEnd }
        set { scroll.onPullEnd = newValue }
    }

    /// Whether the list may take a drag now (Home: only while this page stands
    /// on screen; a swipe during the page's move is the pager's).
    var acceptsDrag: ((_ upward: Bool) -> Bool)? {
        get { scroll.acceptsDrag }
        set { scroll.acceptsDrag = newValue }
    }

    /// Stops a fling of the list where it is (the page is leaving).
    func stopScrolling() {
        guard scroll.isDecelerating || scroll.isDragging else { return }
        let top = -scroll.adjustedContentInset.top
        let bottom = max(top, scroll.contentSize.height + scroll.adjustedContentInset.bottom - scroll.bounds.height)
        scroll.setContentOffset(CGPoint(x: 0, y: min(max(top, scroll.contentOffset.y), bottom)), animated: false)
    }

    /// The screen's insets (status bar, tab bar), set by Home.
    var pageInsets: UIEdgeInsets = .zero {
        didSet {
            guard pageInsets != oldValue else { return }
            loadViewIfNeeded()
            let atTop = scroll.contentOffset.y <= -oldValue.top + 1
            let insets = UIEdgeInsets(top: pageInsets.top, left: 0, bottom: pageInsets.bottom, right: 0)
            scroll.contentInset = insets
            scroll.verticalScrollIndicatorInsets = insets
            if atTop { scroll.contentOffset = CGPoint(x: 0, y: -insets.top) }
        }
    }
    /// 3.5.7: on a quick spring (see ScrollTopSpring).
    /// 3.5.13 (the owner: one stutter left, at the start of the way up from low
    /// down the page): a Core Animation spring, run by the render server — the
    /// tab bar's own work on the tap no longer costs its first frames (the
    /// per-frame spring ran on the main thread). As calm as 3.5.12. A finger on
    /// the list stops it where it shows.
    func scrollToTop() {
        stopScrollingToTop()
        let top = -scroll.adjustedContentInset.top
        // A fling still running ends here.
        scroll.setContentOffset(scroll.contentOffset, animated: false)
        guard abs(scroll.contentOffset.y - top) > 0.5 else { return }
        let timing = UISpringTimingParameters(dampingRatio: 1, initialVelocity: CGVector(dx: 0, dy: 0.4))
        let animator = UIViewPropertyAnimator(duration: 0.55, timingParameters: timing)
        animator.addAnimations { [weak self] in
            self?.scroll.contentOffset = CGPoint(x: 0, y: top)
        }
        animator.addCompletion { [weak self, weak animator] _ in
            guard let self, let animator, self.topAnimator === animator else { return }
            self.topAnimator = nil
            self.soon()
        }
        topAnimator = animator
        animator.startAnimation()
    }

    private var topAnimator: UIViewPropertyAnimator?

    private func stopScrollingToTop() {
        guard let animator = topAnimator else { return }
        topAnimator = nil
        animator.stopAnimation(true)
    }

    @objc private func listTouched(_ press: UILongPressGestureRecognizer) {
        if press.state == .began { stopScrollingToTop() }
    }

    func gestureRecognizer(_: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith _: UIGestureRecognizer) -> Bool { true }

    /// The list is on its way to the top after a tap on the tab.
    var isScrollingToTop: Bool { topAnimator != nil }

    /// The page is clear over the owner's background, else the plain one (3.6.21:
    /// the theme decides which).
    private func showBackground() {
        // 3.6.26: clear over Home's picture, which holds both themes (its plain part included).
        view.backgroundColor = Wallpaper.anyActive ? .clear : Theme.background
    }

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        if previous?.userInterfaceStyle != traitCollection.userInterfaceStyle {
            showBackground()
            // PTLab 2.11: the other theme has its own background, so its own tints.
            applyBackdrops()
            view.setNeedsLayout()
        }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        // 3.5: over Home's wallpaper when the owner chose one.
        showBackground()
        Prefs.appearanceChanged.observe(self) { [weak self] in
            guard let self else { return }
            self.showBackground()
            // The unified look draws in the accent: a new one shows at the next turn.
            self.graph.repaint()
            self.timelineShownAt = nil
            self.behind = Self.everything
            // The delay's zones and colour follow the accent at once.
            self.tintedFor = nil
            self.applyBackdrops()
            self.view.setNeedsLayout()
            self.showDelay()
        }
        scroll.alwaysBounceVertical = true
        // The page's insets come from Home (see pageInsets), never from UIKit: inside
        // the pager UIKit hands this page its status-bar inset late, which first
        // left the title under the status bar and then pushed it too low.
        scroll.contentInsetAdjustmentBehavior = .never
        // 3.5.7 (the owner): no scroll bar — at the page change it jumped in length
        // as the list met its top and the page's insets settled.
        scroll.showsVerticalScrollIndicator = false
        let press = UILongPressGestureRecognizer(target: self, action: #selector(listTouched(_:)))
        press.minimumPressDuration = 0
        press.cancelsTouchesInView = false
        press.delaysTouchesBegan = false
        press.delaysTouchesEnded = false
        press.delegate = self
        scroll.addGestureRecognizer(press)
        view.addSubview(scroll)
        scroll.pin(to: view)

        let title = UILabel(L("Аналитика"), font: Theme.font(17, .semibold))
        title.textAlignment = .center
        let more = UIButton(type: .system)
        more.setImage(UIImage(systemName: "ellipsis", withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .bold)), for: .normal)
        more.tintColor = Theme.accentInk
        // 3.9 (the owner: «…» stayed red after the accent changed).
        Prefs.appearanceChanged.observe(more) { [weak more] in more?.tintColor = Theme.accentInk }
        more.showsMenuAsPrimaryAction = true
        more.menu = UIMenu(children: [UIAction(title: L("Сбросить статистику")) { _ in App.shared.core.resetStatistics() }])
        let moreGlass = GlassView()
        moreGlass.isUserInteractionEnabled = false
        let header = UIView()
        for item in [title, moreGlass, more] as [UIView] {
            item.translatesAutoresizingMaskIntoConstraints = false
            header.addSubview(item)
        }
        sessionDot.layer.cornerRadius = 3.5
        sessionDot.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([sessionDot.widthAnchor.constraint(equalToConstant: 7), sessionDot.heightAnchor.constraint(equalToConstant: 7)])
        let sessionStack = UIStackView(.horizontal, spacing: 6, alignment: .center, [sessionDot, sessionLine])
        sessionStack.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(sessionStack)
        NSLayoutConstraint.activate([
            // 3.5.26 (the owner): the session line right under the title, the cards right
            // under it — the header ends at the line.
            title.centerXAnchor.constraint(equalTo: header.centerXAnchor), title.centerYAnchor.constraint(equalTo: header.topAnchor, constant: 24),
            sessionStack.centerXAnchor.constraint(equalTo: header.centerXAnchor), sessionStack.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 2),
            sessionStack.bottomAnchor.constraint(equalTo: header.bottomAnchor),
            more.trailingAnchor.constraint(equalTo: header.trailingAnchor),
            // 3.6.14 (the owner: the title and «…» were not level): «…» centred on the
            // title's capitals, not on its line box (the font's room below the line
            // pulled the box's middle down).
            more.centerYAnchor.constraint(equalTo: title.firstBaselineAnchor, constant: -title.font.capHeight / 2),
            more.widthAnchor.constraint(equalToConstant: 44), more.heightAnchor.constraint(equalToConstant: 44),
            moreGlass.centerXAnchor.constraint(equalTo: more.centerXAnchor), moreGlass.centerYAnchor.constraint(equalTo: more.centerYAnchor),
            moreGlass.widthAnchor.constraint(equalToConstant: 44), moreGlass.heightAnchor.constraint(equalToConstant: 44),
        ])

        let hero = makeHero()
        heroCard = hero

        func small(_ text: String) -> UILabel { UILabel(text, font: Theme.font(.footnote, .medium), color: .secondaryLabel) }
        func tile() -> AnalyticsCard {
            let card = AnalyticsCard(insets: UIEdgeInsets(top: 14, left: 14, bottom: 14, right: 14))
            card.stack.alignment = .center
            card.stack.distribution = .equalSpacing
            return card
        }

        // The session's traffic: a ring, the total inside.
        trafficRing.translatesAutoresizingMaskIntoConstraints = false
        trafficRing.lineWidth = unified ? 10 : 9
        // 3.6.21 (unified look): larger, with room round the figure inside.
        let ringSide: CGFloat = unified ? 96 : 76
        NSLayoutConstraint.activate([trafficRing.widthAnchor.constraint(equalToConstant: ringSide), trafficRing.heightAnchor.constraint(equalToConstant: ringSide)])
        if unified { trafficTotal.font = Theme.digits(Theme.font(.subheadline).pointSize, .semibold) }
        trafficTotal.textAlignment = .center
        trafficTotal.adjustsFontSizeToFitWidth = true
        trafficTotal.minimumScaleFactor = 0.6
        trafficRing.addSubview(trafficTotal)
        trafficTotal.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            trafficTotal.centerXAnchor.constraint(equalTo: trafficRing.centerXAnchor), trafficTotal.centerYAnchor.constraint(equalTo: trafficRing.centerYAnchor),
            trafficTotal.widthAnchor.constraint(equalToConstant: unified ? 62 : 54),
        ])
        // In the tile: «↓ 1.6 MB   ↑ 988 KB» on one line under the ring.
        func amount(_ symbol: String, _ color: UIColor, _ label: UILabel) -> UIView {
            let icon = UIImageView(image: UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(font: Theme.font(.caption1, .bold))))
            icon.tintColor = color
            icon.setContentHuggingPriority(.required, for: .horizontal)
            legendIcons.append((icon, color))
            label.font = Theme.digits(Theme.font(.footnote).pointSize, .semibold)
            label.adjustsFontSizeToFitWidth = true
            label.minimumScaleFactor = 0.7
            return UIStackView(.horizontal, spacing: 3, alignment: .center, [icon, label])
        }
        let tileLegend = UIStackView(.horizontal, spacing: 10, alignment: .center, [
            amount("arrow.down", downTint, downTotal), amount("arrow.up", upTint, upTotal),
        ])
        let traffic = tile()
        trafficCard = traffic
        trafficNote.textAlignment = .center
        trafficNote.adjustsFontSizeToFitWidth = true
        trafficNote.minimumScaleFactor = 0.8
        // 3.6.9 (the owner: «Session traffic» was cut off): the tile grew by the note's
        // line and squeezed the title; the texts keep their height, the tile grows.
        for label in [trafficTitle, trafficNote, downTotal, upTotal] {
            label.setContentCompressionResistancePriority(.required, for: .vertical)
            label.setContentHuggingPriority(.required, for: .vertical)
        }
        // The note keeps its line while connected too (a space), so the tile's
        // height does not change when the VPN goes on or off.
        // PTLab 2.8 (unified look): the total as a large figure, no ring.
        let tileMiddle: UIView = unified ? trafficFigure : trafficRing
        trafficFigure.font = Theme.digits(30, .semibold)
        trafficFigure.textAlignment = .center
        trafficFigure.adjustsFontSizeToFitWidth = true
        trafficFigure.minimumScaleFactor = 0.6
        for item in [trafficTitle, tileMiddle, tileLegend, trafficNote] as [UIView] { traffic.stack.addArrangedSubview(item) }
        if unified { trafficFigure.widthAnchor.constraint(equalTo: traffic.stack.widthAnchor).isActive = true }
        trafficTitle.widthAnchor.constraint(equalTo: traffic.stack.widthAnchor).isActive = true

        // The delay: a half-circle gauge. 3.5: a tap tests the connected server again.
        delayGauge.translatesAutoresizingMaskIntoConstraints = false
        delayGauge.lineWidth = 8
        if unified {
            delayGauge.zones = AnalyticsLook.delayZones
            delayGauge.trackAlpha = 0.5
        }
        if calm { delayGauge.zones = delayGauge.zones.map { (upTo: $0.upTo, color: lower($0.color)) } }
        NSLayoutConstraint.activate([delayGauge.widthAnchor.constraint(equalToConstant: 110), delayGauge.heightAnchor.constraint(equalToConstant: 58)])
        delayValue.adjustsFontSizeToFitWidth = true
        delayValue.minimumScaleFactor = 0.6
        delayValue.textAlignment = .center
        delayCaption.textAlignment = .center
        delayCaption.font = Theme.font(.caption1)
        let delay = tile()
        delayCard = delay
        let delayTitle = small(L("Задержка"))
        let refresh = UIImageView(image: UIImage(systemName: "arrow.clockwise", withConfiguration: UIImage.SymbolConfiguration(font: Theme.font(.caption1, .semibold))))
        refresh.tintColor = .tertiaryLabel
        refresh.setContentHuggingPriority(.required, for: .horizontal)
        let delayHead = UIStackView(.horizontal, spacing: 6, alignment: .center, [delayTitle, UIView(), refresh])
        let reading = UIStackView(.vertical, spacing: 4, alignment: .center, [delayGauge, delayValue, delayCaption])
        for item in [delayHead, reading, UIView()] as [UIView] { delay.stack.addArrangedSubview(item) }
        for item in [delayHead, reading] { item.widthAnchor.constraint(equalTo: delay.stack.widthAnchor).isActive = true }
        delayCaption.widthAnchor.constraint(equalTo: reading.widthAnchor).isActive = true
        // 3.9 (the owner: the delay jumped as it was checked): «Проверка…» and «HTTPS до
        // «⚡ …»» (an emoji makes a taller line) moved the gauge; the caption keeps the
        // height of its two lines.
        delayCaption.heightAnchor.constraint(equalToConstant: ceil(delayCaption.font.lineHeight * 2.3)).isActive = true
        // 5.0 beta 11 (the owner, 02.01.2027: of one size with the VPN on and off, and that size is the one the cards and the
        // figure had with it on in beta 9): the traffic's texts beside them set the tiles' height, and these make room in it:
        // the title first, down to its arrow's height, the figure for the rest.
        delayTitle.setContentCompressionResistancePriority(UILayoutPriority(500), for: .vertical)
        delayValue.setContentCompressionResistancePriority(UILayoutPriority(600), for: .vertical)
        let delayButton = pressable(delay, label: L("Задержка")) { [weak self] in self?.testConnected() }
        delayButton.accessibilityHint = L("Проверить пинг")

        let tiles = UIStackView(.horizontal, spacing: 12, alignment: .fill, [traffic, delayButton])
        tiles.distribution = .fillEqually
        // Square: as tall as each tile is wide. 3.6.15 (the owner, with a font taller
        // than the system's: «Session traffic» still cut at the top): square only as
        // a wish — when the title, ring, figures and note need more, both tiles grow
        // (a required square squeezed the stack out over the tile's top edge).
        // 5.0 beta 11: stronger than the delay's texts. Even with them, it let the tiles and the routes' card with them take
        // one size before the VPN was on and another with it (up to beta 9); weaker than they are, it made them grow (beta 10).
        let square = traffic.heightAnchor.constraint(equalTo: traffic.widthAnchor)
        square.priority = .defaultHigh
        square.isActive = true
        traffic.heightAnchor.constraint(greaterThanOrEqualTo: traffic.widthAnchor).isActive = true

        let session = AnalyticsGroup()
        session.add([sessionRow])

        // Connections (3.5.2, the owner: back as in beta 4): columns of the open
        // TCP and UDP connections over the last minute, then a row for each that
        // opens its list. The highest column's count stands on the right.
        let tcpTint = unified ? downTint : fainter(Self.tcpColor)
        let udpTint = unified ? upTint : fainter(Self.udpColor)
        columns.lowerColor = tcpTint
        columns.upperColor = udpTint
        columns.heightAnchor.constraint(equalToConstant: 40).isActive = true
        columnsPeak.textAlignment = .right
        columnsPeak.setContentHuggingPriority(.required, for: .horizontal)
        // 3.5.26 (the owner): one compact card — the title, the columns, «● TCP 3  ● UDP 0 ›»;
        // a tap opens the open connections.
        func count(_ color: UIColor, _ label: UILabel) -> UIView {
            let dot = UIView()
            if tcpDot == nil { tcpDot = dot }
            dot.backgroundColor = color
            dot.layer.cornerRadius = 4
            dot.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([dot.widthAnchor.constraint(equalToConstant: 8), dot.heightAnchor.constraint(equalToConstant: 8)])
            return UIStackView(.horizontal, spacing: 7, alignment: .center, [dot, label])
        }
        let chevron = UIImageView(image: UIImage(systemName: "chevron.right", withConfiguration: UIImage.SymbolConfiguration(font: Theme.font(.footnote, .semibold))))
        chevron.tintColor = .tertiaryLabel
        let countsRow = UIStackView(.horizontal, spacing: 18, alignment: .center, [count(tcpTint, tcpCount), count(udpTint, udpCount), UIView(), chevron])
        let connectionsHead = UIStackView(.horizontal, spacing: 8, alignment: .center, [small(L("Соединения")), UIView(), columnsPeak])
        let connectionsCard = AnalyticsCard(insets: UIEdgeInsets(top: 14, left: 14, bottom: 12, right: 14))
        connectionsCard.stack.alignment = .fill
        connectionsCard.stack.spacing = 10
        // PTLab 2.8 (unified look): the counts only, no columns.
        for item in (unified ? [connectionsHead, countsRow] : [connectionsHead, columns, countsRow]) as [UIView] { connectionsCard.stack.addArrangedSubview(item) }
        columnsPeak.isHidden = unified
        connectionsCardView = connectionsCard
        let connections = pressable(connectionsCard, label: L("Открытые соединения")) { [weak self] in
            self?.present(ConnectionsViewController.wrapped(udp: nil), animated: true)
        }
        connections.pressScale = 0.98

        // Routes (4:2): the rings on the left, the largest routes beside them.
        let routes = AnalyticsCard(insets: UIEdgeInsets(top: 14, left: 14, bottom: 14, right: 14))
        routesCard = routes
        routes.stack.alignment = .fill
        routes.stack.spacing = 10
        let ringView: UIView = unified ? routeRing : routeRings
        routeRing.lineWidth = 14
        ringView.setContentHuggingPriority(.defaultLow, for: .vertical)
        ringView.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        ringView.widthAnchor.constraint(equalTo: ringView.heightAnchor).isActive = true
        routesEmpty.textAlignment = .left
        routeLegend.spacing = 6
        routeLegend.addArrangedSubview(routesEmpty)
        let above = UIView(), below = UIView()
        let legendColumn = UIStackView(.vertical, spacing: 0, alignment: .fill, [above, routeLegend, below])
        above.heightAnchor.constraint(equalTo: below.heightAnchor).isActive = true
        let routesBody = UIStackView(.horizontal, spacing: unified ? 20 : 16, alignment: .fill, [ringView, legendColumn])
        // 3.6.21 (unified look): the ring no larger than it needs to be beside its legend.
        if unified { routeRing.heightAnchor.constraint(lessThanOrEqualToConstant: 120).isActive = true }
        // 3.5.26 (the owner): no note for the routes at all.
        // PTLab 2.36 (the owner): an arrow, as on the connections card — the card opens «Куда уходит трафик».
        var routesHead: UIView = small(L("Маршруты за сеанс"))
        let routesChevron = UIImageView(image: UIImage(systemName: "chevron.right", withConfiguration: UIImage.SymbolConfiguration(font: Theme.font(.footnote, .semibold))))
        routesChevron.tintColor = .tertiaryLabel
        let routesTitle = small(L("Маршруты за сеанс"))
        routesHead = UIStackView(.horizontal, spacing: 8, alignment: .center, [routesTitle, UIView(), routesChevron])
        // 3.13 (the owner: the rings too small, an empty band over the title): the card's
        // spare height went to the title row (its spacer hugs as loosely as the rings), so
        // the title sank and the rings stayed small. The row is as tall as its title now;
        // the rings take the rest, square.
        routesTitle.setContentHuggingPriority(.required, for: .vertical)
        routesHead.heightAnchor.constraint(equalTo: routesTitle.heightAnchor).isActive = true
        for item in [routesHead, routesBody] as [UIView] { routes.stack.addArrangedSubview(item) }

        // PTLab 2.35 (the owner): «Куда уходит трафик» opens from the routes card, as the
        // open connections open from theirs: every site of the session and its route.
        let routesView: UIView = pressable(routes, label: L("Куда уходит трафик")) { [weak self] in
            self?.present(SitesTrafficViewController.wrapped(), animated: true)
        }

        // 3.6.16 (the owner): the core's memory moved to the log (`ServiceLogViewController`).

        let routesNote = Classic.padded(UILabel(L("Маршруты — куда ушёл трафик сеанса: через какой сервер или напрямую. «Без разбивки» — трафик, пока приложение было закрыто: ядро сохраняет только последние соединения."), font: Theme.font(.caption2), color: .secondaryLabel, lines: 0),
                                        UIEdgeInsets(top: 0, left: 6, bottom: 0, right: 6))

        let links = AnalyticsCard(insets: UIEdgeInsets(top: 0, left: 18, bottom: 0, right: 18))
        links.stack.alignment = .fill
        links.stack.spacing = 0
        // 3.5.24 (the owner): «Проверка соединения» moved to the log's tools.
        links.stack.addArrangedSubview(link("doc.text.magnifyingglass", L("Журнал службы")) { [weak self] in
            self?.navigationController?.pushViewController(ServiceLogViewController(), animated: true)
        })

        _ = session
        _ = routesNote
        let content = UIStackView(.vertical, spacing: 8, alignment: .fill, [
            header, hero, tiles,
            routesView, connections,
            links,
        ])
        // 4:2 — as tall as the square tiles. Only now: the views must already share
        // a parent (3.5 (271) tied two of them earlier and crashed at launch).
        routes.heightAnchor.constraint(equalTo: traffic.heightAnchor).isActive = true
        // 3.5.26 (the owner): the session line close to the cards; even gaps between them.
        content.setCustomSpacing(4, after: header)
        for view in [hero, tiles, routesView, connections] { content.setCustomSpacing(12, after: view) }
        scroll.addSubview(content)
        content.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            // 3.6.13 (the owner: too much room above the title and under the last
            // card): the page starts higher (into the status bar's margin, below the
            // Dynamic Island) and ends 8 pt over the tab bar (was 24). 3.6.14 (the
            // owner: «a little less still»): 18 pt higher than before 3.6.13 (was 12).
            // 3.6.15 (the owner: a bit more room than 3.6.14, less than 3.6.13): 15 pt.
            // 3.6.16 (the owner: the whole page «a little» lower still): 13 pt.
            // 3.6.17 (the owner: more room between the island and the title): 9 pt.
            content.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: -5),
            content.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -8),
            content.leadingAnchor.constraint(equalTo: scroll.frameLayoutGuide.leadingAnchor, constant: 16),
            content.trailingAnchor.constraint(equalTo: scroll.frameLayoutGuide.trailingAnchor, constant: -16),
        ])

        let client = App.shared.core
        // 3.5.11 (the owner: since 3.5 the page changes and the way up stutter; 3.2.11
        // did not): what comes from the core only marks the page as behind; when it is
        // drawn, `flush` tells. 3.2.11 changed a few labels a second; 3.5 redraws charts and
        // lays out a much larger page — at 120 Hz that cost a frame in any motion.
        client.status.observe(self, fireNow: false) { [weak self] value in
            if value == nil { self?.firstPending = true }
            self?.arrived()
        }
        // With the status, a moment after it, and always (the status itself only when it is another).
        client.history.observe(self, fireNow: false) { [weak self] _ in self?.arrived() }
        client.samples.observe(self, fireNow: false) { [weak self] _ in self?.arrived() }
        client.connections.observe(self, fireNow: false) { [weak self] _ in self?.connectionsArrived() }
        App.shared.latency.changed.observe(self) { [weak self] _ in self?.showDelay() }
        App.shared.tunnel.connectedSince.observe(self) { [weak self] _ in
            self?.startClock()
            self?.arrived()
            // 3.6.24: the connection's kept delay shows once its start is known.
            self?.showDelay()
        }
        App.shared.tunnel.state.observe(self, fireNow: false) { [weak self] _ in self?.holdOff(1.4) }
        MinimalServersViewController.shown.observe(self, fireNow: false) { [weak self] open in
            if !open { self?.holdOff(2) }
        }
        showDelay()
        show(client.status.value)
        scroll.onScroll = { [weak self] in self?.alignBackdrops() }
        applyBackdrops()
        // 3.5.12: kept ready off screen from the start (see `everySecond`), and drawn
        // once soon after the app comes back, when the core's data flows again.
        startClock()
        NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            self?.firstPending = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { self?.flush() }
        }
    }

    /// 3.5.14 (the owner: up to 3.2.x analytics opened ready at once; now, right
    /// after a launch, it showed «—» for a second or two): the first data after a
    /// launch, a return to the app or a new session is drawn the moment it comes,
    /// not at the next off-screen turn (every two seconds) or when the page stops.
    private var firstPending = true

    ///
    /// PTLab 3.38 (the owner's log: frames came late just as the VPN connected): unseen, it waits until the connect
    /// button has done showing that; a finger on Home still has it drawn at once (`aboutToShow`).
    ///
    /// 5.0 beta 4 (the owner: «sometimes it refreshes every two seconds, not every second»): seen, the page is drawn when
    /// the core's second comes. It was drawn by a clock of its own; both tick once a second, and side by side the core's
    /// figures came now before the page's turn, now just after it: the same ones for two seconds, then two seconds at once.
    private func arrived() {
        behind = Self.everything
        cameAt = CACurrentMediaTime()
        if visible || moving { soon() } else if firstPending { soon(1.5) }
    }

    /// The connections come apart from the status: their bytes once a second too, and each that opens or closes at any
    /// time. Their card is drawn within a quarter of a second, so it never waits for a second that is not its own.
    private func connectionsArrived() {
        behind.insert(Self.connectionsPart)
        guard visible || moving else { return }
        soon(max(0, connectionsDrawnAt + 0.25 - CACurrentMediaTime()))
    }

    private var cameAt: CFTimeInterval = 0
    private var connectionsDrawnAt: CFTimeInterval = 0
    /// The earliest drawing that is asked for and has not come yet.
    private var dueAt = CFTimeInterval.infinity

    /// Draws what is behind in a moment: on the next turn at the soonest (the history and the samples come right after the status).
    private func soon(_ delay: CFTimeInterval = 0) {
        let time = CACurrentMediaTime() + delay
        guard time < dueAt else { return }
        dueAt = time
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self else { return }
            self.dueAt = .infinity
            if self.visible || self.moving || self.firstPending { self.flush() }
        }
    }

    /// PTLab 3.38 (the owner: the connect button lags a little; their video: two pictures late while «Connecting…»):
    /// unseen, the page is not drawn while the button shows the VPN coming up or going down, nor while the servers are
    /// open over Home (nobody comes here from them), nor for a moment after either.
    private var mayDrawUnseen: Bool {
        !App.shared.tunnel.state.value.isBusy && !MinimalServersViewController.shown.value && !ServersPanel.shared.isComing
            && CACurrentMediaTime() >= quiet
    }

    private var quiet: CFTimeInterval = 0

    private func holdOff(_ time: CFTimeInterval) { quiet = max(quiet, CACurrentMediaTime() + time) }

    /// A finger came down on Home (3.5.14): what came since the last turn is drawn
    /// now, before the page starts to move, so it slides in with today's figures.
    /// PTLab 3.38: `onControl`, a press more likely than a swipe: the button answers first, unless the page has
    /// nothing of this session yet.
    func aboutToShow(onControl: Bool) {
        guard !visible, !onControl || firstPending && App.shared.tunnel.state.value == .connected else { return }
        flush(asked: true)
    }

    /// The parts of the page (`draw`) something came for since they were drawn.
    private var behind = everything
    /// Home's page is moving (set by Home).
    var moving = false {
        didSet {
            guard moving != oldValue else { return }
            // What came on the way is drawn now, not with the next second. The time comes into view right at once: unseen, it
            // may have been up to two seconds behind (5.0 beta 10).
            if moving { tick() } else if visible { soon() }
            guard backdropImage != nil else { return }
            // PTLab 2.12: while Home moves the page, the windows follow it each frame.
            if moving {
                let link = CADisplayLink(target: BackdropTicker(self), selector: #selector(BackdropTicker.tick))
                link.preferredFrameRateRange = .full
                link.add(to: .main, forMode: .common)
                backdropLink = link
            } else {
                backdropLink?.invalidate()
                backdropLink = nil
                alignBackdrops()
            }
        }
    }

    /// PTLab 2.12: the background's deepened picture the charts' coloured parts
    /// show (nil: they are drawn in their colour), and the charts that show it.
    private var backdropImage: CGImage?
    private var backdropLink: CADisplayLink?
    /// PTLab 2.13 (the owner): only the top card's graphs; 2.14 (the owner: the
    /// columns and the line «сейчас» matched one for one): only the columns — the
    /// line is neutral again, as in 3.6.21.
    /// 2.15 (the owner): none — the columns in the accent, see-through like the rest.
    private var backdropCharts: [BackdropTinted] { [] }

    private func applyBackdrops() {
        let image = calm ? AnalyticsLook.backdrop(view.traitCollection) : nil
        backdropImage = image
        for chart in backdropCharts { chart.backdrop = image }
        alignBackdrops()
    }

    fileprivate func alignBackdrops() {
        guard backdropImage != nil else { return }
        for chart in backdropCharts { chart.alignBackdrop() }
    }

    /// The list itself moves, or a finger is on it.
    private var listMoving: Bool { scroll.isTracking || scroll.isDragging || scroll.isDecelerating }

    /// 5.0 beta 3: Home's page is under a finger, which may hold it half way (set by Home).
    var isHeld: () -> Bool = { false }

    /// The page is on a short way of its own, to the top or between Home and analytics: nothing is drawn till it is there.
    private var onItsWay: Bool { topAnimator != nil || moving && !isHeld() }

    /// Draws what came, if the page is on screen and not on its way anywhere (then it is drawn there). `force`:
    /// all of it, whatever came. `asked`: the page is wanted in a moment.
    ///
    /// 5.0 beta 3 (the owner: «until I lift the finger, the data does not refresh»): it used to wait for the list
    /// to stand still too. Now it is drawn while the list moves, a part a frame (`refreshInParts`).
    private func flush(force: Bool = false, asked: Bool = false) {
        guard !onItsWay, force || !behind.isEmpty else { return }
        guard visible || moving || asked || mayDrawUnseen else { return }
        let parts = force ? Self.everything : behind
        behind = []
        if listMoving || moving { refreshInParts(parts) } else { refresh(parts) }
        if App.shared.core.status.value != nil, App.shared.tunnel.connectedSince.value != nil { firstPending = false }
    }

    /// Once a second. 5.0 beta 3: in the common modes; in the default one it stood while a finger was on any list.
    /// 5.0 beta 4: just past the session's own seconds: right at their edge the time shown would skip one now and then.
    private func startClock() {
        let clock = timer ?? Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.everySecond() }
        if let since = App.shared.tunnel.connectedSince.value {
            clock.fireDate = since.addingTimeInterval(floor(Date().timeIntervalSince(since)) + 1.02)
        }
        guard timer == nil else { return }
        RunLoop.main.add(clock, forMode: .common)
        timer = clock
    }

    /// 3.5.12 (the owner: as before 3.5, the page must be ready before it is
    /// opened, with no loading seen): off screen, while Home stands still, the page
    /// is drawn every two seconds, so it shows fresh the moment it slides in.
    /// Not under another tab (Home is out of the window then) or in the background.
    private var offscreenTurn = false

    private func everySecond() {
        // Half way between Home and analytics it is seen too.
        if visible || moving {
            // The session's time goes by this clock, the rest by the core's seconds (`arrived`), while they come.
            // 5.0 beta 10 (the owner, 01.01.2027: that nothing else changes during a swipe is fine, but the time standing
            // still looks odd): on the page's way, too. It is one line of text; the rest waits until the page is there.
            tick()
            if CACurrentMediaTime() - cameAt > 1.5 { flush(force: true) }
            return
        }
        // Unseen, never under a finger on another page: its frames are that page's.
        guard RunLoop.main.currentMode != .tracking else { return }
        offscreenTurn.toggle()
        guard offscreenTurn, viewIfLoaded?.window != nil, UIApplication.shared.applicationState == .active else { return }
        flush()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        if calm { takeTints() }
        alignBackdrops()
    }

    /// PTLab 2.11: each card's colour from the background behind it, where the card
    /// stands with the page at its top (the background stays while the list moves).
    private func takeTints() {
        guard calm, view.bounds.height > 0 else { return }
        let traits = view.traitCollection
        let cards = [heroCard, trafficCard, delayCard, routesCard, connectionsCardView]
        let size = view.bounds.size
        let centres: [CGPoint] = cards.map { card in
            guard let card, card.superview != nil else { return CGPoint(x: 0.5, y: 0.5) }
            let inScroll = card.convert(CGPoint(x: card.bounds.midX, y: card.bounds.midY), to: scroll)
            // As if the list stood at its top: the page's top inset, not the scroll.
            let y = inScroll.y + pageInsets.top
            return CGPoint(x: inScroll.x / max(1, size.width), y: y / max(1, size.height))
        }
        let background = Wallpaper.active(traits) ? Prefs.backgroundColors(dark: traits.userInterfaceStyle == .dark).joined(separator: "|") : "accent " + Theme.accent.hexString
        let key = background + "/" + centres.map { String(format: "%.2f,%.2f", $0.x, $0.y) }.joined(separator: ";") + "/\(traits.userInterfaceStyle.rawValue)"
        guard key != tintedFor else { return }
        tintedFor = key
        let tints = centres.map { AnalyticsLook.tint(onBackground: Wallpaper.color(at: $0, traits: traits), traits: traits) }
        heroTint = tints[0]
        trafficTint = tints[1]
        delayTint = tints[2]
        routesTint = tints[3]
        connectionsTint = tints[4]

        timelineShownAt = nil
        behind = Self.everything
        showDelay()
        DispatchQueue.main.async { [weak self] in self?.flush(force: true) }
    }

    /// 3.6.22: an upward arrow with a dashed shaft, the size of the footnote's
    /// arrow symbol; a template, so it takes the tint.
    static func dashedArrow(_ font: UIFont) -> UIImage {
        let height = ceil(font.capHeight * 1.25)
        let width = ceil(height * 0.78)
        let line = max(1.5, font.pointSize * 0.13)
        let image = UIGraphicsImageRenderer(size: CGSize(width: width, height: height)).image { renderer in
            let context = renderer.cgContext
            context.setStrokeColor(UIColor.black.cgColor)
            context.setLineWidth(line)
            context.setLineCap(.round)
            context.setLineJoin(.round)
            let middle = width / 2
            let top = line / 2
            // The head, solid.
            context.move(to: CGPoint(x: line / 2 + 0.5, y: top + width / 2 - line / 2))
            context.addLine(to: CGPoint(x: middle, y: top))
            context.addLine(to: CGPoint(x: width - line / 2 - 0.5, y: top + width / 2 - line / 2))
            context.strokePath()
            // The shaft, dashed.
            context.setLineCap(.butt)
            context.setLineDash(phase: 0, lengths: [line * 1.4, line * 1.1])
            context.move(to: CGPoint(x: middle, y: height))
            context.addLine(to: CGPoint(x: middle, y: top + line))
            context.strokePath()
        }
        return image.withRenderingMode(.alwaysTemplate)
    }

    /// These parts as they are now, at once, and those that still waited for a frame.
    private func refresh(_ parts: Set<Int>) {
        let now = parts.union(partsLeft)
        dropParts()
        for part in now.sorted() { draw(part) }
    }

    /// The page in parts, each small enough for a 120 Hz frame of a list that moves.
    private static let everything: Set<Int> = [0, 1, 2, connectionsPart, 4]
    private static let connectionsPart = 3

    private func draw(_ part: Int) {
        let client = App.shared.core
        switch part {
        case 0:
            tick()
            show(client.status.value)
        case 1: showGraph(client.history.value)
        case 2: show(client.samples.value)
        case Self.connectionsPart:
            connectionsDrawnAt = CACurrentMediaTime()
            show(client.connections.value)
        default: showTimeline()
        }
    }

    /// The parts still to be drawn, and the frames they go on.
    private var partsLeft: Set<Int> = []
    private var partsLink: CADisplayLink?

    /// 5.0 beta 3: the figures at once, the charts on the next frames. All of them in one frame made it late (3.5.11).
    private func refreshInParts(_ parts: Set<Int>) {
        partsLeft.formUnion(parts)
        nextPart()
        guard partsLink == nil, !partsLeft.isEmpty else { return }
        let link = CADisplayLink(target: PartsTicker(self), selector: #selector(PartsTicker.tick))
        link.preferredFrameRateRange = .full
        link.add(to: .main, forMode: .common)
        partsLink = link
    }

    fileprivate func nextPart() {
        // Let go in the middle: the rest once the page is where it was going.
        guard !onItsWay else { return }
        if let part = partsLeft.min() {
            partsLeft.remove(part)
            draw(part)
        }
        if partsLeft.isEmpty { dropParts() }
    }

    private func dropParts() {
        partsLeft = []
        partsLink?.invalidate()
        partsLink = nil
    }

    /// 3.5.28 (the owner): the session's columns large at the top; under a thin rule
    /// the speed now, small — figures and the last two minutes' line.
    private func makeHero() -> UIView {
        func speed(_ number: UILabel, _ unit: UILabel, _ symbol: String, _ color: UIColor) -> UIView {
            number.adjustsFontSizeToFitWidth = true
            number.minimumScaleFactor = 0.6
            let font = Theme.font(.footnote, .semibold)
            // 3.6.22 (the owner): the upload's arrow dashed, as its line.
            let image = calm && symbol == "arrow.up" ? Self.dashedArrow(font) : UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(font: font))
            let icon = UIImageView(image: image)
            icon.tintColor = color
            if symbol == "arrow.down" { heroDownIcon = icon }
            let figure = UIStackView(.horizontal, spacing: 3, alignment: .firstBaseline, [number, unit])
            let row = UIStackView(.horizontal, spacing: 4, alignment: .center, [icon, figure])
            row.setContentHuggingPriority(.required, for: .horizontal)
            row.setContentCompressionResistancePriority(.required, for: .horizontal)
            return row
        }
        func caption(_ text: String) -> UILabel { UILabel(text, font: Theme.font(.caption1, .medium), color: .secondaryLabel) }
        func small(_ text: String) -> UILabel { UILabel(text, font: Theme.font(.footnote, .medium), color: .secondaryLabel) }
        for label in [sessionPeak, graphPeak] {
            label.textAlignment = .right
            label.adjustsFontSizeToFitWidth = true
            label.minimumScaleFactor = 0.7
        }
        let top = UIStackView(.horizontal, spacing: 8, alignment: .center, [timelineTitle, UIView(), sessionPeak])
        timelineTitle.text = L("Трафик по времени")
        timelineTitle.font = Theme.font(.footnote, .medium)
        timelineTitle.textColor = .secondaryLabel
        // The session's columns with their time axis.
        timelineBars.separator = Theme.card
        timelineBars.heightAnchor.constraint(equalToConstant: 92).isActive = true
        timelineAxis[1].textAlignment = .center
        timelineAxis[2].textAlignment = .right
        let axis = UIStackView(.horizontal, spacing: 0, alignment: .fill, timelineAxis)
        axis.distribution = .fillEqually
        if calm {
            // PTLab 2.9: a column per clock hour, the hours under them.
            hourBars.heightAnchor.constraint(equalToConstant: 92 + HourBarsView.labelRoom).isActive = true
            timelineBox.addArrangedSubview(hourBars)
            downSpeed.textColor = .label
            upSpeed.textColor = .label
        } else {
            timelineBox.addArrangedSubview(timelineBars)
            timelineBox.addArrangedSubview(axis)
        }
        let rule = UIView()
        rule.backgroundColor = UIColor.separator.withAlphaComponent(0.35)
        rule.heightAnchor.constraint(equalToConstant: 1 / UIScreen.main.scale).isActive = true
        let nowTop = UIStackView(.horizontal, spacing: 8, alignment: .center, [caption(L("сейчас")), UIView(), graphPeak])
        if unified {
            // PTLab 2.8 (the owner: «too many charts»): the speed now as two figures,
            // no columns over time and no line.
            downSpeed.font = Theme.digits(28, .semibold)
            upSpeed.font = Theme.digits(28, .semibold)
            downSpeed.textColor = .label
            upSpeed.textColor = .label
            let figures = UIStackView(.horizontal, spacing: 24, alignment: .bottom, [
                speed(downSpeed, downUnit, "arrow.down", AnalyticsLook.download),
                speed(upSpeed, upUnit, "arrow.up", AnalyticsLook.upload), UIView(),
            ])
            let card = AnalyticsCard(insets: UIEdgeInsets(top: 14, left: 16, bottom: 16, right: 16))
            card.stack.alignment = .fill
            card.stack.spacing = 8
            for item in [nowTop, figures] as [UIView] { card.stack.addArrangedSubview(item) }
            graphHint.isHidden = true
            return card
        }
        graph.translatesAutoresizingMaskIntoConstraints = false
        if calm {
            // PTLab 2.15 (the owner): the line «сейчас» grey and see-through; 2.16 (the
            // owner: the two lines could not be told apart): the download solid grey, the
            // upload the same grey, see-through (and dashed).
            graph.downOverride = Self.nowDown
            graph.upOverride = Self.nowUp
        }
        graph.heightAnchor.constraint(equalToConstant: 38).isActive = true
        let now = UIStackView(.horizontal, spacing: 16, alignment: .bottom, [
            speed(downSpeed, downUnit, "arrow.down", calm ? Self.nowDown : SpeedGraphView.liveDownColor),
            speed(upSpeed, upUnit, "arrow.up", calm ? Self.nowUp : SpeedGraphView.liveUpColor), graph,
        ])
        let hero = AnalyticsCard(insets: UIEdgeInsets(top: 14, left: 16, bottom: 14, right: 16))
        hero.stack.alignment = .fill
        hero.stack.spacing = 10
        if AnalyticsLook.nowFirst {
            // PTLab 2.9: «сейчас» on top, the session's columns under the rule.
            for item in [nowTop, now, rule, top, timelineBox] as [UIView] { hero.stack.addArrangedSubview(item) }
            hero.stack.setCustomSpacing(6, after: nowTop)
            hero.stack.setCustomSpacing(12, after: now)
            hero.stack.setCustomSpacing(12, after: rule)
        } else {
            for item in [top, timelineBox, rule, nowTop, now] as [UIView] { hero.stack.addArrangedSubview(item) }
            hero.stack.setCustomSpacing(12, after: timelineBox)
            hero.stack.setCustomSpacing(12, after: rule)
            hero.stack.setCustomSpacing(6, after: nowTop)
        }
        graph.widthAnchor.constraint(greaterThanOrEqualTo: now.widthAnchor, multiplier: 0.36).isActive = true
        graphHint.textAlignment = .center
        graphHint.numberOfLines = 0
        graphHint.translatesAutoresizingMaskIntoConstraints = false
        hero.addSubview(graphHint)
        NSLayoutConstraint.activate([
            graphHint.centerYAnchor.constraint(equalTo: (calm ? hourBars : timelineBars).centerYAnchor),
            graphHint.leadingAnchor.constraint(equalTo: timelineBox.leadingAnchor), graphHint.trailingAnchor.constraint(equalTo: timelineBox.trailingAnchor),
        ])
        return hero
    }

    /// Wraps a tile so the whole of it is one button.
    private func pressable(_ content: UIView, label: String, action: @escaping () -> Void) -> TapControl {
        let control = TapControl()
        content.isUserInteractionEnabled = false
        control.addSubview(content)
        content.pin(to: control)
        control.onTap = action
        control.isAccessibilityElement = true
        control.accessibilityTraits = .button
        control.accessibilityLabel = label
        return control
    }

    private func link(_ symbol: String, _ title: String, action: @escaping () -> Void) -> UIView {
        let control = TapControl()
        // 1.5.0 destination row: a body-style label with its icon, 18 pt padding.
        let icon = UIImageView(image: UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(font: Theme.font(.body))))
        icon.tintColor = .label
        icon.setContentHuggingPriority(.required, for: .horizontal)
        let chevron = UIImageView(image: UIImage(systemName: "chevron.right", withConfiguration: UIImage.SymbolConfiguration(font: Theme.font(.caption1, .semibold))))
        chevron.tintColor = .secondaryLabel
        chevron.setContentHuggingPriority(.required, for: .horizontal)
        let row = UIStackView(.horizontal, spacing: 12, alignment: .center, [icon, UILabel(title, font: Theme.font(.body)), UIView(), chevron])
        row.isUserInteractionEnabled = false
        control.addSubview(row)
        row.pin(to: control, insets: UIEdgeInsets(top: 18, left: 0, bottom: 18, right: 0))
        control.pressScale = 1
        control.onTap = action
        return control
    }

    /// Only the visible page keeps its timer and redraws the graph and the lists.
    func setVisible(_ value: Bool) {
        visible = value
        // 3.5: the connections are streamed for the whole Home (MinimalHome), not
        // from the moment this page shows: the first visit after a launch showed an
        // empty page for a second while the stream started again.
        // Drawn now (Home calls this once the page stands still); the timer runs
        // all the time (see `everySecond`).
        if value { flush(force: true) }
        startClock()
    }

    private func tick() {
        let since = App.shared.tunnel.connectedSince.value
        let text = Format.duration(since.map { Int(Date().timeIntervalSince($0)) } ?? 0)
        if sessionRow.value.text != text { sessionRow.value.text = text }
        let on = since != nil
        // 3.6.8 (the owner): «VPN выключен» rather than a session of 00:00:00.
        sessionLine.showText(on ? L("Сеанс") + " " + text : L("VPN выключен"))
        let dotColor: UIColor = on ? .systemGreen : .tertiaryLabel
        if sessionDot.backgroundColor != dotColor { sessionDot.backgroundColor = dotColor }
    }

    /// «130 KB/с» → «130», «KB/с».
    private static func split(_ text: String) -> (String, String) {
        guard let space = text.firstIndex(of: " ") else { return (text, "") }
        return (String(text[..<space]), String(text[text.index(after: space)...]))
    }

    private func showGraph(_ history: TrafficHistory) {
        graph.history = history
        let peak = max(0, (history.down + history.up).max() ?? 0)
        let text = peak > 0 ? Lf("пик %@", Format.speed(peak)) : ""  // the last two minutes, not the session
        if graphPeak.text != text { graphPeak.text = text }
    }

    /// «Трафик по времени»: the extension's points (stored with its memory sample,
    /// at most ten minutes old) and the app's own totals now. Drawn every ten
    /// seconds at most: it changes by the two minutes.
    private func showTimeline() {
        guard !unified else { return }
        if let shown = timelineShownAt, Date().timeIntervalSince(shown) < 10 { return }
        guard let since = App.shared.tunnel.connectedSince.value, App.shared.core.status.value != nil else {
            timelineBars.buckets = []
            hourBars.hours = []
            for label in timelineAxis { label.showText("") }
            sessionPeak.showText("")
            return
        }
        // 3.6.24 (the owner: «Трафик по времени» came late): marked drawn only now —
        // drawn without data (the core's status not come yet), it waited ten seconds.
        timelineShownAt = Date()
        let timeline = AppGroup.defaults.data(forKey: SharedKey.trafficTimeline).flatMap(TrafficTimeline.init(encoded:)) ?? TrafficTimeline()
        let totals = App.shared.core.coreTotals
        let now = Int64(Date().timeIntervalSince1970)
        let start = Int64(since.timeIntervalSince1970)
        if calm {
            // 3.6.23: the last two minutes from the app's own speeds.
            let history = App.shared.core.history.value
            let recent = timeline.appendingRecent(down: history.down, up: history.up, now: .init(time: now, up: totals.up, down: totals.down))
            showHours(recent, since: start, now: .init(time: now, up: totals.up, down: totals.down))
            return
        }
        let fine = timeline.buckets(from: start, width: 120, now: .init(time: now, up: totals.up, down: totals.down))
        let (coarse, width) = TrafficTimeline.coarsened(fine, width: 120, limit: 40)
        // 3.6.21 (unified look): two hours and more of nothing become one break.
        let joined = unified ? TrafficTimeline.collapsingIdle(coarse, minimumRun: max(4, Int(7200 / width))) : (buckets: coarse, gaps: Set<Int>())
        let buckets = joined.buckets
        timelineBars.gaps = joined.gaps
        if unified {
            timelineBars.downTint = AnalyticsLook.download
            timelineBars.upTint = AnalyticsLook.upload
        }
        // 3.5.25: an hour of two-minute columns at least, filled from the left; a full
        // column is at least a megabyte a minute. With a break the columns fill the card.
        let slots = joined.gaps.isEmpty ? max(30, buckets.count) : buckets.count
        timelineBars.slots = slots
        timelineBars.minimumPeak = width * 1_000_000 / 60
        timelineBars.buckets = buckets
        let minutes = Lf("%@ мин", "\(width / 60)")

        let clock = Language.dates("HH:mm")
        // With a break the axis is not even: its right end is the last column's end.
        let end = joined.gaps.isEmpty ? start + Int64(slots) * width : (buckets.last.map { $0.start + width } ?? start)
        let times = [start, start + (end - start) / 2, end].map { clock.string(from: Date(timeIntervalSince1970: TimeInterval($0))) }
        timelineAxis[0].showText(times[0])
        timelineAxis[1].showText(Lf("столбик = %@", minutes))
        timelineAxis[2].showText(times[2])
        if let busiest = buckets.max(by: { $0.total < $1.total }), busiest.total > 0 {
            let at = clock.string(from: Date(timeIntervalSince1970: TimeInterval(busiest.start)))
            // 3.5.25: how much, not a speed rounded down to «≈0 KB/s».
            sessionPeak.showText(Lf("больше всего %@", at + " · " + Format.bytes(busiest.total)))
        } else {
            sessionPeak.showText(L("Трафика пока нет"))
        }
    }

    /// PTLab 2.9: the session by clock hours (the last 24 at most), as Screen Time.
    private func showHours(_ timeline: TrafficTimeline, since start: Int64, now: TrafficTimeline.Sample) {
        // The clock step the session started in (local time; half-hour zones too).
        let offset = Int64(TimeZone.current.secondsFromGMT())
        func floor(_ time: Int64, _ width: Int64) -> Int64 { time - ((time + offset) % width + width) % width }
        let scale = AnalyticsLook.timelineScale
        // PTLab 2.19 (the owner: right after connecting the card was mostly empty):
        // `growing` — the column's width grows with the session, so the columns fill
        // the card from the first minutes; `day` — the device's last 24 hours.
        var width: Int64 = 3600
        if scale == .growing {
            let length = max(0, now.time - start)
            width = [60, 120, 300, 900, 1800].first { length <= $0 * 12 } ?? 3600
        }
        var hours = timeline.buckets(from: floor(start, width), width: width, now: now).map { HourBarsView.Hour(start: $0.start, bytes: $0.total) }
        if scale == .day {
            // The hours of the day before the session, empty, so «now» stands at the right end.
            let first = hours.first?.start ?? floor(now.time, 3600)
            let dayStart = floor(now.time, 3600) - 23 * 3600
            var before: [HourBarsView.Hour] = []
            var hour = dayStart
            while hour < first { before.append(HourBarsView.Hour(start: hour, bytes: 0)); hour += 3600 }
            hours = before + hours
        }
        if hours.count > 24 { hours.removeFirst(hours.count - 24) }
        hourBars.width = width
        // PTLab 2.22 (the owner: the columns' marks were unclear; a minute's 3.7 MB stood
        // at a sliver): the title says what a column is, and a full column is a
        // megabyte a minute of it (it was an hour's 60 MB whatever the column).
        hourBars.minimumPeak = width * 1_000_000 / 60
        let span = width >= 3600 ? Lf("%@ ч", "\(width / 3600)") : Lf("%@ мин", "\(width / 60)")
        timelineTitle.showText(L("Трафик по времени") + " · " + span)
        // PTLab 2.15 (the owner): the accent, as see-through as the other charts.
        hourBars.color = calm ? fainter(Theme.accent) : downTint
        hourBars.slots = scale == .day ? 24 : max(12, hours.count)
        hourBars.hours = hours
        let clock = Language.dates("HH:mm")
        if let busiest = hours.max(by: { $0.bytes < $1.bytes }), busiest.bytes > 0 {
            let at = clock.string(from: Date(timeIntervalSince1970: TimeInterval(busiest.start)))
            sessionPeak.showText(Lf("больше всего %@", at + " · " + Format.bytes(busiest.bytes)))
        } else {
            sessionPeak.showText(L("Трафика пока нет"))
        }
    }

    private func show(_ status: CoreStatus?) {
        let down = Self.split(Format.speed(max(1, status?.downlink ?? 0)))
        let up = Self.split(Format.speed(max(1, status?.uplink ?? 0)))
        // 3.5.11: a label is touched only when its text changes (each change lays
        // the page out again).
        downSpeed.showText(status == nil ? "—" : ((status?.downlink ?? 0) > 0 ? down.0 : "0"))
        downUnit.showText(down.1)
        upSpeed.showText(status == nil ? "—" : ((status?.uplink ?? 0) > 0 ? up.0 : "0"))
        upUnit.showText(up.1)
        let downBytes: Int64 = status?.downlinkTotal ?? 0
        let upBytes: Int64 = status?.uplinkTotal ?? 0
        // 3.6.8 (the owner): VPN off — the last session, greyed; none yet — dashes.
        let last = status == nil ? storedLastSession() : nil
        let downShown = last?.down ?? downBytes, upShown = last?.up ?? upBytes
        let greyed = last != nil
        trafficTitle.showText(greyed ? L("Прошлый сеанс") : L("Трафик за сеанс"))
        trafficNote.showText(last.map { Self.describe($0) } ?? " ")
        let blank = status == nil && last == nil
        downTotal.showText(blank ? "—" : Format.bytes(downShown))
        upTotal.showText(blank ? "—" : Format.bytes(upShown))
        trafficTotal.showText(blank ? "—" : Format.bytes(downShown + upShown))
        trafficFigure.showText(blank ? "—" : Format.bytes(downShown + upShown))
        let figureColor: UIColor = greyed ? .secondaryLabel : .label
        if trafficFigure.textColor != figureColor { trafficFigure.textColor = figureColor }
        for item in legendIcons {
            let tint = greyed || blank ? UIColor.tertiaryLabel : item.color
            if item.icon.tintColor != tint { item.icon.tintColor = tint }
        }
        trafficRing.parts = greyed
            ? [(value: Double(downShown), color: .systemGray2), (value: Double(upShown), color: .systemGray4)]
            : [(value: Double(downBytes), color: downTint), (value: Double(upBytes), color: upTint)]
        if !unified, graphHint.isHidden != (status != nil) { graphHint.isHidden = status != nil }
    }

    /// Names in the routes legend, in order; its lines are rebuilt only when they change.
    private var routeNames: [String] = []
    private var routeValues: [UILabel] = []
    private var routeDots: [UIView] = []

    /// The last session, read from the shared settings once per stop (it changes only then).
    private func storedLastSession() -> SessionSummary? {
        let data = AppGroup.defaults.data(forKey: SharedKey.lastSession)
        if let lastSession, data == lastSession.encoded { return lastSession }
        lastSession = data.flatMap(SessionSummary.init(encoded:))
        return lastSession
    }

    /// «1 ч 12 мин · вчера, 23:40».
    private static func describe(_ session: SessionSummary) -> String {
        let minutes = Int(session.seconds / 60)
        let length: String
        if minutes < 1 {
            length = L("меньше минуты")
        } else if minutes < 60 {
            length = Lf("%@ мин", "\(minutes)")
        } else {
            length = Lf("%@ ч %@ мин", "\(minutes / 60)", "\(minutes % 60)")
        }
        let ended = Date(timeIntervalSince1970: TimeInterval(session.ended))
        let clock = Language.dates("HH:mm")
        let calendar = Calendar.current
        let when: String
        if calendar.isDateInToday(ended) {
            when = Lf("сегодня, %@", clock.string(from: ended))
        } else if calendar.isDateInYesterday(ended) {
            when = Lf("вчера, %@", clock.string(from: ended))
        } else {
            let day = Language.dates("d MMM", template: true)
            when = day.string(from: ended)
        }
        return length + " · " + when
    }

    private func show(_ connections: CoreConnections) {
        // 3.6.8 (the owner): dashes, not zeros, while the VPN is off.
        let off = App.shared.core.status.value == nil
        let tcpText = off ? "—" : "\(connections.tcp)", udpText = off ? "—" : "\(connections.udp)"
        tcpCount.showText("TCP " + tcpText)
        udpCount.showText("UDP " + udpText)
        // 3.5.14: the session's routes, «direct» by name; what the app could not
        // attribute (connections it never saw) makes up the session's total.
        func title(_ key: String) -> String {
            switch key {
            case CoreConnections.direct: return L("Напрямую")
            case CoreConnections.probes: return L("Проверки серверов")
            case CoreConnections.dns: return "DNS"
            // 4.0.5 (the owner: «Эстония · 1», «Эстония · 2»): a balancer's servers go
            // under its own name, added up.
            default: return App.shared.routeServer(key).name
            }
        }
        var named: [String: Int64] = [:]
        for (route, value) in connections.routes { named[title(route), default: 0] += value }
        var routes = named.map { (key: $0.key, value: $0.value) }
            .sorted { ($0.value, $1.key) > ($1.value, $0.key) }
        if routes.count > Self.routesShown {
            let rest = routes[(Self.routesShown - 1)...].reduce(0) { $0 + $1.value }
            routes = Array(routes.prefix(Self.routesShown - 1)) + [(key: L("Остальные"), value: rest)]
        }
        if let status = App.shared.core.status.value {
            let unseen = status.uplinkTotal + status.downlinkTotal - routes.reduce(0) { $0 + $1.value }
            // Only a share worth telling (2 %), not the bytes of a second's lag.
            if unseen > 0, unseen * 50 > status.uplinkTotal + status.downlinkTotal {
                if routes.count >= Self.routesShown {
                    let last = routes.removeLast()
                    routes.append((key: L("Остальные"), value: last.value + unseen))
                } else {
                    routes.append((key: L("Без разбивки"), value: unseen))
                }
            }
        }
        let top = routes
        var servers = 0
        let rawColors: [UIColor] = top.map { route in
            // 3.6.21 (unified look): the servers in the accent's shades, the rest grey.
            if unified {
                switch route.key {
                case L("Напрямую"): return .systemGray
                case "DNS": return .systemGray3
                case L("Проверки серверов"): return .systemGray4
                case L("Без разбивки"): return .systemGray2
                case L("Остальные"): return .systemGray2
                default:
                    defer { servers += 1 }
                    return AnalyticsLook.server(servers)
                }
            }
            switch route.key {
            case L("Напрямую"): return Self.directColor
            case "DNS": return .systemPink
            case L("Проверки серверов"): return .systemOrange
            case L("Без разбивки"): return .systemGray
            case L("Остальные"): return .systemGray2
            default:
                defer { servers += 1 }
                return Self.serverColors[servers % Self.serverColors.count]
            }
        }
        // PTLab 2.13: 18 % more see-through under the top card (monochrome + accent).
        let colors = rawColors.map { fainter($0) }
        routeRings.parts = zip(top, colors).map { route, color in (value: Double(route.value), color: color) }
        routeRing.parts = routeRings.parts
        let names = top.map(\.key)
        if names == routeNames, !routeValues.isEmpty || names.isEmpty {
            for (label, route) in zip(routeValues, top) {
                let text = Format.bytes(route.value)
                if label.text != text { label.text = text }
            }
            for (dot, color) in zip(routeDots, colors) where dot.backgroundColor != color { dot.backgroundColor = color }
            routesEmpty.isHidden = !names.isEmpty
            return
        }
        routeNames = names
        for view in routeLegend.arrangedSubviews where view !== routesEmpty { view.removeFromSuperview() }
        routeValues = []
        routeDots = []
        for (index, route) in top.enumerated() {
            let dot = UIView()
            routeDots.append(dot)
            dot.backgroundColor = colors[index]
            dot.layer.cornerRadius = 4
            dot.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([dot.widthAnchor.constraint(equalToConstant: 8), dot.heightAnchor.constraint(equalToConstant: 8)])
            let name = UILabel(route.key, font: Theme.font(.footnote))
            name.lineBreakMode = .byTruncatingTail
            name.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            let value = UILabel(Format.bytes(route.value), font: Theme.digits(Theme.font(.footnote).pointSize, .regular), color: .secondaryLabel)
            value.setContentHuggingPriority(.required, for: .horizontal)
            value.setContentCompressionResistancePriority(.required, for: .horizontal)
            routeLegend.addArrangedSubview(UIStackView(.horizontal, spacing: 7, alignment: .center, [dot, name, UIView(), value]))
            routeValues.append(value)
        }
        routesEmpty.isHidden = !names.isEmpty
    }

    /// The connection columns (a column per two seconds).
    private func show(_ samples: CoreSamples) {
        // A column per two seconds, the latest last.
        let count = min(samples.tcp.count, samples.udp.count)
        var indices: [Int] = []
        var index = count - 1
        while index >= 0, indices.count < columns.columns {
            indices.insert(index, at: 0)
            index -= 2
        }
        columns.lower = indices.map { samples.tcp[$0] }
        columns.upper = indices.map { samples.udp[$0] }
        let peak = zip(columns.lower, columns.upper).map { $0 + $1 }.max() ?? 0
        let text = peak > 0 ? Lf("пик %@", "\(peak)") : ""
        if columnsPeak.text != text { columnsPeak.text = text }
    }

    /// 3.5: the delay tile tests the connected server again.
    private func testConnected() {
        let library = App.shared.library
        guard let subscription = library.activeSubscription, let node = library.activeNode else { return }
        guard !App.shared.latency.isTesting(subscription.id, node.id) else { return }
        Haptics.tap()
        App.shared.ping(node: node, in: subscription)
        showDelay()
    }

    private var delayPulsing = false

    private func showDelay() {
        if unified { delayGauge.zones = AnalyticsLook.delayZones; delayGauge.setNeedsDisplay() }
        let library = App.shared.library
        let kind = Prefs.pingMode == "alternative" ? "HTTP" : "HTTPS"
        var testing = false
        if let subscription = library.activeSubscription, let node = library.activeNode {
            testing = App.shared.latency.isTesting(subscription.id, node.id)
            let name = App.shared.store.label(of: node, in: subscription).text
            let caption = Lf("%@ до «%@»", kind, name)
            // 3.13.1 (the owner: «the server does not answer, and analytics shows a delay,
            // not the error»): a failed test is shown as it is, in red
            // (3.6.21 kept the old delay on top and the failure in a second line the
            // tile cut off).
            var entry = App.shared.latency.entry(subscription.id, node.id)
            // 3.6.24 (the owner: the tile filled late after a launch): no test yet since
            // the launch — the connection's last delay, kept across launches.
            if entry == nil, let since = App.shared.tunnel.connectedSince.value,
               let last = App.shared.latency.lastDelay(subscription.id, node.id), last.date >= since {
                entry = last
            }
            if let entry {
                switch entry.result {
                case let .delay(value):
                    delayValue.text = "\(value) ms"
                    delayValue.textColor = unified ? .label : delayGauge.color(for: Double(value)).withAlphaComponent(1)
                    delayGauge.value = Double(value)
                case let .failed(reason):
                    delayValue.text = reason.title
                    delayValue.textColor = .systemRed
                    delayGauge.value = nil
                }
            } else {
                delayValue.text = "—"
                delayValue.textColor = .label
                delayGauge.value = nil
            }
            delayCaption.text = testing ? L("Проверка") + "…" : caption
        } else {
            delayValue.text = "—"
            delayValue.textColor = .label
            delayGauge.value = nil
            delayCaption.text = kind
        }
        setDelayPulse(testing)
    }

    /// The gauge breathes while its server is being tested.
    private func setDelayPulse(_ on: Bool) {
        guard on != delayPulsing else { return }
        delayPulsing = on
        let layer = delayGauge.layer
        if on, !UIAccessibility.isReduceMotionEnabled {
            let pulse = CABasicAnimation(keyPath: "opacity")
            pulse.fromValue = 1
            pulse.toValue = 0.35
            pulse.duration = 0.6
            pulse.autoreverses = true
            pulse.repeatCount = .infinity
            pulse.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            layer.add(pulse, forKey: "testing")
        } else {
            layer.removeAnimation(forKey: "testing")
        }
    }
}

/// The TCP or UDP connections, as 1.5.0 showed them: a sheet with «Готово» and a
/// card per connection — a dot (green while open), where it goes, through which
/// server, and the bytes each way. Live: the core sends the list only while
/// this sheet is open (`CoreClient.listsConnections`).
///
/// 3.6.4 (the owner): «Все», TCP and UDP are real pages side by side. The page
/// follows the finger, can be held half way and looked at, and on release goes
/// on or comes back (as Home ↔ analytics and Settings' way back); every page is
/// filled all the time, so the next one shows its connections while it slides in.
/// In 3.6 a swipe gesture switched the kind and only then slid the new list in.
final class ConnectionsViewController: UITableViewController {
    /// The sheet's own kind (opened from the TCP or UDP card): no filters. nil: every
    /// connection, with «Все · TCP · UDP».
    private let only: Bool?
    /// PTLab 3.7 (the owner: the pages slid at 60 Hz and looked cheap beside «Куда идёт
    /// трафик»): one list, as that sheet is — its table, its header and its filter chips;
    /// a chip shows its kind at once, no pages and no swipe between them.
    private var filter: Bool?
    private let header = ConnectionsHeader()
    private var items: [CoreConnection] = []
    private var latest = CoreConnections()
    private let empty = UILabel(L("Данные соединений пока недоступны"), font: Theme.font(.body), color: .secondaryLabel, lines: 0)

    static func wrapped(udp: Bool?) -> UIViewController {
        let navigation = UINavigationController(rootViewController: ConnectionsViewController(udp: udp))
        navigation.modalPresentationStyle = .pageSheet
        return navigation
    }

    init(udp: Bool?) {
        only = udp
        filter = udp
        super.init(style: .insetGrouped)
        title = udp.map { $0 ? "UDP" : "TCP" } ?? L("Соединения")
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    /// PTLab 3.33: the page's background under its title, not the system's blur (`TopVeil`).
    override func loadView() { tableView = FormTableView.page() }

    override func viewDidLoad() {
        super.viewDidLoad()
        veilTop(dressed: false, colour: tableView.backgroundColor ?? .systemGroupedBackground)
        navigationItem.largeTitleDisplayMode = .never
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: L("Готово"), primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
        tableView.allowsSelection = false
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 64
        tableView.register(ConnectionCell.self, forCellReuseIdentifier: "connection")
        empty.textAlignment = .center
        tableView.backgroundView = empty
        header.pills = only == nil
        header.onPick = { [weak self] index in
            guard let self else { return }
            let picked: Bool? = index == 2 ? true : index == 1 ? false : nil
            guard picked != self.filter else { return }
            Haptics.selection()
            self.filter = picked
            self.header.selected = index
            self.show(self.latest)
        }
        // PTLab 3.21 (the owner): a swipe sideways shows the next «Все · TCP · UDP» at once, no paging.
        if only == nil { Self.addSwipes(to: tableView, target: self, action: #selector(swiped(_:))) }
        show(App.shared.core.connections.value)
        App.shared.core.connections.observe(self, fireNow: false) { [weak self] connections in self?.show(connections) }
    }

    static func addSwipes(to view: UIView, target: Any, action: Selector) {
        for direction in [UISwipeGestureRecognizer.Direction.left, .right] {
            let swipe = UISwipeGestureRecognizer(target: target, action: action)
            swipe.direction = direction
            view.addGestureRecognizer(swipe)
        }
    }

    @objc private func swiped(_ swipe: UISwipeGestureRecognizer) {
        let index = filter == nil ? 0 : (filter == false ? 1 : 2)
        let next = index + (swipe.direction == .left ? 1 : -1)
        guard (0 ... 2).contains(next) else { return }
        header.onPick?(next)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        App.shared.core.listsConnections = true
        show(App.shared.core.connections.value)
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        App.shared.core.listsConnections = false
    }

    private func show(_ connections: CoreConnections) {
        latest = connections
        guard isViewLoaded else { return }
        let tcp = connections.open.filter { !$0.udp }.count
        let udp = connections.open.count - tcp
        header.show(tcp: tcp, udp: udp, only: filter)
        let next = connections.open.filter { filter == nil || $0.udp == filter }.sorted { $0.createdAt > $1.createdAt }
        empty.isHidden = !next.isEmpty || !connections.open.isEmpty
        if tableView.tableHeaderView == nil {
            header.frame.size = header.systemLayoutSizeFitting(CGSize(width: tableView.bounds.width, height: 0),
                                                              withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel)
            tableView.tableHeaderView = header
        }
        tableView.tableHeaderView?.isHidden = connections.open.isEmpty
        guard next != items else { return }
        let sameRows = next.map(\.id) == items.map(\.id)
        items = next
        if sameRows {
            // Only the numbers moved: update the rows in place, no reload flicker.
            for cell in tableView.visibleCells {
                guard let cell = cell as? ConnectionCell, let row = tableView.indexPath(for: cell)?.row, items.indices.contains(row) else { continue }
                cell.show(items[row])
            }
        } else {
            tableView.reloadData()
        }
    }

    override func tableView(_: UITableView, numberOfRowsInSection _: Int) -> Int { items.count }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "connection", for: indexPath)
        (cell as? ConnectionCell)?.show(items[indexPath.row])
        return cell
    }
}

/// One connection (PTLab 3.6, mock-up 2): its dot and destination; under it the protocol as a
/// small tag and the server; on the right what came down, and under it what went up.
private final class ConnectionCell: UITableViewCell {
    private let dot = UIView()
    private let destination = UILabel(font: Theme.font(.callout))
    private let kind = UILabel(font: Theme.font(10.5, .semibold))
    private let outbound = UILabel(font: Theme.font(.footnote), color: .secondaryLabel)
    private let down = UILabel(font: Theme.digits(15, .medium))
    private let up = UILabel(font: Theme.digits(12, .regular), color: .secondaryLabel)

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        dot.layer.cornerRadius = 4
        dot.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([dot.widthAnchor.constraint(equalToConstant: 8), dot.heightAnchor.constraint(equalToConstant: 8)])
        destination.lineBreakMode = .byTruncatingMiddle
        kind.textAlignment = .center
        kind.layer.cornerRadius = 4
        kind.layer.cornerCurve = .continuous
        kind.clipsToBounds = true
        kind.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([kind.widthAnchor.constraint(equalToConstant: 32), kind.heightAnchor.constraint(equalToConstant: 17)])
        kind.setContentHuggingPriority(.required, for: .horizontal)
        outbound.lineBreakMode = .byTruncatingTail
        for label in [down, up] {
            label.textAlignment = .right
            label.setContentCompressionResistancePriority(.required, for: .horizontal)
            label.setContentHuggingPriority(.required, for: .horizontal)
        }
        let route = UIStackView(.horizontal, spacing: 6, alignment: .center, [kind, outbound])
        let texts = UIStackView(.vertical, spacing: 4, alignment: .fill, [destination, route])
        let numbers = UIStackView(.vertical, spacing: 3, alignment: .trailing, [down, up])
        let line = UIStackView(.horizontal, spacing: 12, alignment: .center, [dot, texts, numbers])
        contentView.addSubview(line)
        line.pin(to: contentView, insets: UIEdgeInsets(top: 11, left: 16, bottom: 11, right: 16))
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    func show(_ item: CoreConnection) {
        destination.showText(item.destination)
        // 4.1: a server of a rule under its own name.
        func name(_ tag: String) -> String { RuleServers.key(ofTag: tag)?.server ?? tag }
        let route = item.chain.isEmpty ? (item.outbound.isEmpty ? "—" : name(item.outbound)) : item.chain.map(name).joined(separator: " → ")
        let direct = item.outbound.lowercased() == "direct" || route.lowercased() == "direct"
        dot.backgroundColor = direct ? .systemGray3 : .systemGreen
        outbound.showText(direct ? L("Напрямую") : route)
        // PTLab 3.20 (the owner: TCP was violet on the card, blue on its page): the card's colours.
        let tint: UIColor = item.udp ? MinimalAnalyticsViewController.udpColor : MinimalAnalyticsViewController.tcpColor
        kind.showText(item.udp ? "UDP" : "TCP")
        kind.textColor = tint
        kind.backgroundColor = tint.withAlphaComponent(0.13)
        down.showText(Format.bytes(item.downloadTotal))
        up.showText("↑ " + Format.bytes(item.uploadTotal))
    }
}

/// Over the connections: how many are open, a bar of TCP and UDP, and the pills «Все · TCP · UDP»
/// with their numbers (PTLab 3.6). PTLab 3.7: a pill shows its list at once, no pages.
private final class ConnectionsHeader: UIView {
    var onPick: ((Int) -> Void)?
    var pills = true { didSet { row.isHidden = !pills } }
    var selected = 0 { didSet { if selected != oldValue { paint() } } }
    private let count = UILabel(font: Theme.digits(30, .semibold))
    private let caption = UILabel(L("открыто сейчас"), font: Theme.font(.subheadline), color: .secondaryLabel)
    private let bar = SharesBar()
    private let row = UIStackView(.horizontal, spacing: 8, alignment: .center, [])
    private var buttons: [UIButton] = []
    private var numbers = [0, 0, 0]

    override init(frame: CGRect) {
        super.init(frame: frame)
        bar.heightAnchor.constraint(equalToConstant: 12).isActive = true
        for index in 0 ..< 3 {
            let button = UIButton(type: .system)
            button.addAction(UIAction { [weak self] _ in self?.onPick?(index) }, for: .touchUpInside)
            buttons.append(button)
            row.addArrangedSubview(button)
        }
        row.addArrangedSubview(UIView())
        let line = UIStackView(.horizontal, spacing: 8, alignment: .firstBaseline, [count, caption, UIView()])
        let stack = UIStackView(.vertical, spacing: 12, alignment: .fill, [line, bar, row])
        addSubview(stack)
        stack.pin(to: self, insets: UIEdgeInsets(top: 8, left: 20, bottom: 14, right: 20))
        paint()
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    /// `only`: one kind shown — the count and the bar are that kind's.
    func show(tcp: Int, udp: Int, only: Bool?) {
        count.showText(String(only.map { $0 ? udp : tcp } ?? tcp + udp))
        var parts: [(Double, UIColor)] = []
        if only != true, tcp > 0 { parts.append((Double(tcp), MinimalAnalyticsViewController.tcpColor)) }
        if only != false, udp > 0 { parts.append((Double(udp), MinimalAnalyticsViewController.udpColor)) }
        bar.parts = parts
        let next = [tcp + udp, tcp, udp]
        guard next != numbers else { return }
        numbers = next
        paint()
    }

    private func paint() {
        let titles = [L("Все"), "TCP", "UDP"]
        for (index, button) in buttons.enumerated() {
            let on = index == selected
            var configuration = UIButton.Configuration.filled()
            configuration.cornerStyle = .capsule
            configuration.contentInsets = NSDirectionalEdgeInsets(top: 7, leading: 14, bottom: 7, trailing: 14)
            configuration.baseBackgroundColor = on ? Theme.accent : UIColor.label.withAlphaComponent(0.06)
            configuration.baseForegroundColor = on ? Theme.onAccent : .label
            let title = NSMutableAttributedString(string: titles[index], attributes: [.font: Theme.font(14, .semibold)])
            title.append(NSAttributedString(string: "  " + String(numbers[index]), attributes: [
                .font: Theme.digits(12.5, .medium),
                .foregroundColor: (on ? Theme.onAccent : UIColor.label).withAlphaComponent(0.55),
            ]))
            configuration.attributedTitle = AttributedString(title)
            button.configuration = configuration
        }
    }
}

extension UILabel {
    /// 3.5.11: sets the text only when it differs (a new text lays the page out again).
    func showText(_ text: String?) {
        if self.text != text { self.text = text }
    }
}

/// PTLab 2.12: the display link's target, weak to the page.
private final class BackdropTicker: NSObject {
    weak var owner: MinimalAnalyticsViewController?
    init(_ owner: MinimalAnalyticsViewController) { self.owner = owner }
    @objc func tick() { owner?.alignBackdrops() }
}

/// The same, for the parts of a refresh under a finger.
private final class PartsTicker: NSObject {
    weak var owner: MinimalAnalyticsViewController?
    init(_ owner: MinimalAnalyticsViewController) { self.owner = owner }
    @objc func tick() { owner?.nextPart() }
}

/// PTLab 2.35 (the owner): «Куда уходит трафик» — every site of the session, the
/// largest first. PTLab 2.37 (the owner: 2.36's card «does not suit a full screen»;
/// charts, but a fitting look): a system list. On top the session's total and one bar
/// of shares, a colour per site; under it a row per site — its colour, name, route,
/// bytes and share, and its own bar.
final class SitesTrafficViewController: UITableViewController {
    private struct Site: Equatable {
        let name: String
        let traffic: SiteTraffic
        /// 3.8.2: not a site — DNS, the app's tests, what could not be split; grey, with its own caption.
        var note: String?
        /// 4.0.5: «Другие сайты» — the core no longer had their names, or the list is full; grey.
        var others = false
    }
    private static let unseen = "\u{1}unseen"
    /// Rows of their own; the sites after them are added up in «Другие сайты».
    private static let sitesShown = 60
    private var sites: [Site] = []
    private var total: Int64 = 0
    private let header = SitesHeader()
    /// 3.12 (the owner): «VPN» or «Напрямую» — only the sites that went that way, and
    /// the total above is theirs; nil — everything.
    private var filter: String?
    private static let viaVPN = "VPN"
    private static let viaDirect = L("Напрямую")
    private var lastConnections = CoreConnections()
    private let empty = UILabel(L("Пока нет данных о сайтах"), font: Theme.font(.body), color: .secondaryLabel, lines: 0)
    /// The site colours, the largest first; «Напрямую» is always grey. 4.0.5: each colour
    /// once — from the ninth row on they came round again, while the bar above shows those
    /// rows as one grey end; the rows are grey too now.
    private static let palette: [UIColor] = [.systemBlue, .systemTeal, .systemIndigo, .systemOrange, .systemPurple, .systemPink, .systemGreen, .systemYellow]
    fileprivate static let restColor = UIColor.systemGray2

    static func wrapped() -> UIViewController {
        let navigation = UINavigationController(rootViewController: SitesTrafficViewController())
        navigation.modalPresentationStyle = .pageSheet
        return navigation
    }

    init() {
        super.init(style: .insetGrouped)
        title = L("Куда уходит трафик")
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    /// PTLab 3.33: the page's background under its title, not the system's blur (`TopVeil`).
    override func loadView() { tableView = FormTableView.page() }

    override func viewDidLoad() {
        super.viewDidLoad()
        veilTop(dressed: false, colour: tableView.backgroundColor ?? .systemGroupedBackground)
        navigationItem.largeTitleDisplayMode = .never
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: L("Готово"), primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
        tableView.allowsSelection = false
        tableView.rowHeight = 64
        tableView.register(SiteTrafficCell.self, forCellReuseIdentifier: "site")
        empty.textAlignment = .center
        tableView.backgroundView = empty
        header.filters.onPick = { [weak self] tag in
            guard let self else { return }
            self.filter = tag == self.filter ? nil : tag
            self.show(self.lastConnections)
        }
        // PTLab 3.21 (the owner): a swipe sideways shows the next «Все · VPN · Напрямую» at once.
        ConnectionsViewController.addSwipes(to: tableView, target: self, action: #selector(swiped(_:)))
        show(App.shared.core.connections.value)
        App.shared.core.connections.observe(self, fireNow: false) { [weak self] connections in self?.show(connections) }
    }

    @objc private func swiped(_ swipe: UISwipeGestureRecognizer) {
        let order: [String?] = [nil, Self.viaVPN, Self.viaDirect]
        let next = (order.firstIndex(of: filter) ?? 0) + (swipe.direction == .left ? 1 : -1)
        guard order.indices.contains(next) else { return }
        Haptics.selection()
        filter = order[next]
        show(lastConnections)
    }

    private static func color(_ index: Int, _ site: Site) -> UIColor {
        switch site.traffic.ways.first {
        case CoreConnections.direct, unseen: return .systemGray
        case CoreConnections.dns: return .systemGray3
        case CoreConnections.probes: return .systemGray4
        default: return site.others || index >= palette.count ? restColor : palette[index]
        }
    }

    /// Per site, the busiest first.
    private func show(_ connections: CoreConnections) {
        lastConnections = connections
        header.filters.show(tags: [Self.viaVPN, Self.viaDirect], selected: filter.map { [$0] } ?? [])
        var bySite: [String: SiteTraffic] = [:]
        for (site, traffic) in connections.domains {
            // 4.0.5: a site's bytes go to the filter of the way they went, each its own.
            for (route, bytes) in traffic.routes {
                let direct = route == CoreConnections.direct
                if filter == Self.viaVPN, direct { continue }
                if filter == Self.viaDirect, !direct { continue }
                bySite[site, default: SiteTraffic()].add(bytes, by: direct ? route : App.shared.routeServer(route).tag)
            }
        }
        let sitesSum = bySite.values.reduce(0) { $0 + $1.bytes }
        // 4.0.5: what is known by its route only (the core keeps a limited number of
        // names), and the sites past the list's end — one line, not «Без разбивки».
        var others = bySite.removeValue(forKey: "") ?? SiteTraffic()
        let ranked = bySite.sorted { ($0.value.bytes, $1.key) > ($1.value.bytes, $0.key) }
        for item in ranked.dropFirst(Self.sitesShown) { others.add(item.value) }
        var next = ranked.prefix(Self.sitesShown).map { Site(name: $0.key, traffic: $0.value) }
        if others.bytes > 0 { next.append(Site(name: L("Другие сайты"), traffic: others, others: true)) }
        // 3.8.2 (the owner: «Без разбивки» 10.6 MB in the routes, nowhere here): the
        // session's whole total, as the routes card counts it — the tunnel's DNS, the
        // app's server tests, and what no site could take (the core's connections
        // from while the app was closed).
        let dns = connections.routes[CoreConnections.dns] ?? 0
        let probes = connections.routes[CoreConnections.probes] ?? 0
        let session = App.shared.core.status.value.map { $0.uplinkTotal + $0.downlinkTotal } ?? 0
        let rest = session - sitesSum - dns - probes
        var extra: [Site] = []
        // DNS, the app's tests and what could not be split belong to neither way.
        if filter == nil, dns > 0 { extra.append(Site(name: "DNS", traffic: SiteTraffic(dns, by: CoreConnections.dns), note: L("запросы адресов сайтов"))) }
        if filter == nil, probes > 0 { extra.append(Site(name: L("Проверки серверов"), traffic: SiteTraffic(probes, by: CoreConnections.probes), note: L("пинг и проверки приложения"))) }
        if filter == nil, rest > 0, rest * 50 > session { extra.append(Site(name: L("Без разбивки"), traffic: SiteTraffic(rest, by: Self.unseen), note: L("пока приложение было закрыто"))) }
        next = (next + extra).sorted { ($0.traffic.bytes, $1.name) > ($1.traffic.bytes, $0.name) }
        total = next.reduce(0) { $0 + $1.traffic.bytes }
        empty.isHidden = !next.isEmpty
        let coloured = Self.palette.count
        header.show(total: total, parts: next.prefix(coloured).enumerated().map { item in (Double(item.element.traffic.bytes), Self.color(item.offset, item.element)) },
                    rest: Double(next.dropFirst(coloured).reduce(0) { $0 + $1.traffic.bytes }))
        if tableView.tableHeaderView == nil, !next.isEmpty {
            header.frame.size = header.systemLayoutSizeFitting(CGSize(width: tableView.bounds.width, height: 0),
                                                              withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel)
            tableView.tableHeaderView = header
        }
        let same = next.map(\.name) == sites.map(\.name)
        sites = next
        if same {
            for cell in tableView.visibleCells {
                guard let cell = cell as? SiteTrafficCell, let row = tableView.indexPath(for: cell)?.row, sites.indices.contains(row) else { continue }
                configure(cell, row)
            }
        } else {
            tableView.reloadData()
        }
    }

    private func configure(_ cell: SiteTrafficCell, _ row: Int) {
        let site = sites[row]
        // 4.0.5: every way the site's traffic went, the busiest first: «Эстония, напрямую».
        let ways = site.note.map { [(title: $0, direct: true)] } ?? site.traffic.ways.map { route in
            route == CoreConnections.direct ? (title: L("Напрямую"), direct: true) : (title: App.shared.routeServer(route).title, direct: false)
        }
        cell.show(name: site.name, ways: ways,
                  bytes: site.traffic.bytes, share: total > 0 ? Double(site.traffic.bytes) / Double(total) : 0,
                  largest: Double(sites.first?.traffic.bytes ?? 1), color: Self.color(row, site))
    }

    override func tableView(_: UITableView, numberOfRowsInSection _: Int) -> Int { sites.count }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "site", for: indexPath)
        if let cell = cell as? SiteTrafficCell { configure(cell, indexPath.row) }
        return cell
    }
}

/// The session's total and one bar of the sites' shares.
private final class SitesHeader: UIView {
    private let total = UILabel(font: Theme.digits(30, .semibold))
    private let caption = UILabel(L("за сеанс"), font: Theme.font(.subheadline), color: .secondaryLabel)
    private let bar = SharesBar()
    /// 3.12: «Все · VPN · Напрямую», as the protocol filters of a subscription.
    let filters = FilterBar()

    override init(frame: CGRect) {
        super.init(frame: frame)
        bar.heightAnchor.constraint(equalToConstant: 12).isActive = true
        // 5.0 beta 2 (the owner's screenshot: an empty line where the buttons are): since PTLab 3.40 the buttons stand
        // in a filter bar only once they are asked to; in the servers' panel the list asks, here they always do.
        filters.holds = true
        filters.contentInset = .zero
        filters.heightAnchor.constraint(equalToConstant: 40).isActive = true
        let line = UIStackView(.horizontal, spacing: 8, alignment: .firstBaseline, [total, caption, UIView()])
        let stack = UIStackView(.vertical, spacing: 12, alignment: .fill, [line, bar, filters])
        addSubview(stack)
        stack.pin(to: self, insets: UIEdgeInsets(top: 8, left: 20, bottom: 14, right: 20))
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    func show(total bytes: Int64, parts: [(Double, UIColor)], rest: Double) {
        total.showText(Format.bytes(bytes))
        bar.parts = parts + (rest > 0 ? [(rest, SitesTrafficViewController.restColor)] : [])
    }
}

/// One rounded bar cut into shares, a colour each, 2 pt apart.
private final class SharesBar: UIView {
    var parts: [(Double, UIColor)] = [] {
        didSet {
            while subviews.count < parts.count { addSubview(UIView()) }
            while subviews.count > parts.count { subviews.last?.removeFromSuperview() }
            for (view, part) in zip(subviews, parts) { view.backgroundColor = part.1 }
            setNeedsLayout()
        }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        layer.cornerRadius = 6
        layer.cornerCurve = .continuous
        clipsToBounds = true
        backgroundColor = UIColor.label.withAlphaComponent(0.07)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        let sum = max(parts.reduce(0) { $0 + $1.0 }, 1)
        let gaps = CGFloat(max(0, parts.count - 1)) * 2
        var x: CGFloat = 0
        for (view, part) in zip(subviews, parts) {
            let width = max(1, (bounds.width - gaps) * CGFloat(part.0 / sum))
            view.frame = CGRect(x: x, y: 0, width: width, height: bounds.height)
            x += width + 2
        }
    }
}

/// One site: its colour, name and route; its bytes and share; its bar along the bottom.
private final class SiteTrafficCell: UITableViewCell {
    private let dot = UIView()
    private let name = UILabel(font: Theme.font(.body, .medium))
    private let route = UILabel(font: Theme.font(.footnote))
    private let bytes = UILabel(font: Theme.digits(15, .medium))
    private let share = UILabel(font: Theme.digits(12, .regular), color: .secondaryLabel)
    private let bar = UIProgressView(progressViewStyle: .bar)

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        dot.layer.cornerRadius = 5
        dot.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([dot.widthAnchor.constraint(equalToConstant: 10), dot.heightAnchor.constraint(equalToConstant: 10)])
        name.lineBreakMode = .byTruncatingMiddle
        for label in [bytes, share] {
            label.textAlignment = .right
            label.setContentCompressionResistancePriority(.required, for: .horizontal)
            label.setContentHuggingPriority(.required, for: .horizontal)
        }
        bar.trackTintColor = UIColor.label.withAlphaComponent(0.07)
        bar.layer.cornerRadius = 1.5
        bar.clipsToBounds = true
        bar.heightAnchor.constraint(equalToConstant: 3).isActive = true
        let texts = UIStackView(.vertical, spacing: 1, alignment: .leading, [name, route])
        let numbers = UIStackView(.vertical, spacing: 1, alignment: .trailing, [bytes, share])
        let line = UIStackView(.horizontal, spacing: 12, alignment: .center, [dot, texts, UIView(), numbers])
        let stack = UIStackView(.vertical, spacing: 7, alignment: .fill, [line, bar])
        contentView.addSubview(stack)
        stack.pin(to: contentView, insets: UIEdgeInsets(top: 9, left: 16, bottom: 9, right: 16))
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    func show(name site: String, ways: [(title: String, direct: Bool)], bytes value: Int64, share part: Double, largest: Double, color: UIColor) {
        dot.backgroundColor = color
        name.showText(site)
        // Servers in the accent, «напрямую» and the notes grey, each in its own.
        let line = NSMutableAttributedString()
        for (index, way) in ways.enumerated() {
            if index > 0 { line.append(NSAttributedString(string: ", ", attributes: [.foregroundColor: UIColor.secondaryLabel])) }
            line.append(NSAttributedString(string: index > 0 && way.direct ? way.title.lowercased() : way.title,
                                           attributes: [.foregroundColor: way.direct ? UIColor.secondaryLabel : Theme.accentInk]))
        }
        if route.text != line.string {
            line.addAttribute(.font, value: Theme.font(.footnote), range: NSRange(location: 0, length: line.length))
            route.attributedText = line
        }
        bytes.showText(Format.bytes(value))
        share.showText(part >= 0.01 ? "\(Int((part * 100).rounded())) %" : "< 1 %")
        bar.progressTintColor = color
        bar.setProgress(Float(Double(value) / max(largest, 1)), animated: false)
    }
}
