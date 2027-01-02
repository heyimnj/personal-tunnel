import TunnelCore
import UIKit

/// Home or analytics, small, on top of «Внешний вид» and «Фон»: from the draft, not from what is saved.
///
/// 5.0 beta 10 (the owner, 01.01.2027: they looked like the sketches shown before a build is made, not like the real app):
/// the real screens, scaled down. Everything stands where it stands on a screen of 402 × 874 points, in its own size, font
/// and colour, and the charts are the page's own. Only the figures are made up.
final class LookMiniature: UIView {
    enum Page { case home, analytics }
    static let screen = CGSize(width: 402, height: 874)

    private let ground = UIImageView()
    /// The cards have a layer of their own: while «Плотность» is moved, nothing is drawn again.
    private let cards = CAShapeLayer()
    private let picture: LookPicture
    private var cardColor = UIColor.clear
    var density = Prefs.cardFill { didSet { if density != oldValue { fillCards() } } }

    init(_ page: Page) {
        picture = LookPicture(page)
        super.init(frame: .zero)
        clipsToBounds = true
        layer.cornerCurve = .continuous
        layer.borderWidth = 1
        layer.borderColor = UIColor(white: 0.5, alpha: 0.45).cgColor
        addSubview(ground)
        if page == .analytics { layer.addSublayer(cards) }
        addSubview(picture)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    func show(_ draft: LookDraft, dark: Bool) {
        // The system's own colours, too, are those of the theme it shows.
        overrideUserInterfaceStyle = dark ? .dark : .light
        let hexes = draft.background(dark: dark)
        ground.image = hexes.isEmpty ? nil : Wallpaper.image(hexes)
        ground.backgroundColor = LookDraft.plain(dark: dark)
        cardColor = draft.color(.cards, dark: dark)
        fillCards()
        picture.show(draft, dark: dark)
    }

    private func fillCards() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        cards.fillColor = cardColor.withAlphaComponent(UIAccessibility.isReduceTransparencyEnabled ? 1 : CGFloat(density)).cgColor
        CATransaction.commit()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let scale = bounds.width / Self.screen.width
        layer.cornerRadius = 55 * scale
        ground.frame = bounds
        picture.frame = bounds
        let path = UIBezierPath()
        for card in LookPicture.Card.all { path.append(UIBezierPath(roundedRect: card, cornerRadius: 20)) }
        path.apply(CGAffineTransform(scaleX: scale, y: scale))
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        cards.path = path.cgPath
        CATransaction.commit()
    }
}

/// What stands on the background and the cards, in the points of the whole screen.
private final class LookPicture: UIView {
    enum Card {
        static let time = CGRect(x: 16, y: 167, width: 370, height: 250)
        static let traffic = CGRect(x: 16, y: 429, width: 179, height: 183)
        static let delay = CGRect(x: 207, y: 429, width: 179, height: 183)
        static let routes = CGRect(x: 16, y: 624, width: 370, height: 183)
        /// The next one only begins on the screen.
        static let connections = CGRect(x: 16, y: 819, width: 370, height: 130)
        static let all = [time, traffic, delay, routes, connections]
    }

    private let page: LookMiniature.Page
    private var draft: LookDraft?
    private var dark = false
    private let hours = HourBarsView(frame: CGRect(x: 32, y: 208, width: 338, height: 110))
    private let ring = RingChart(frame: CGRect(x: 67.5, y: 469, width: 76, height: 76))
    private let gauge = GaugeView(frame: CGRect(x: 241.5, y: 466.5, width: 110, height: 58))
    private let routes = RouteRingsView(frame: CGRect(x: 30, y: 665, width: 129, height: 129))
    private static let delay = 96

    init(_ page: LookMiniature.Page) {
        self.page = page
        super.init(frame: .zero)
        isOpaque = false
        contentMode = .redraw
        isUserInteractionEnabled = false
        guard page == .analytics else { return }
        // A quarter of an hour each, from 17:15 on.
        let first = Int64(Calendar.current.startOfDay(for: Date()).timeIntervalSince1970) + 69 * 900
        hours.width = 900
        hours.minimumPeak = 1
        hours.hours = [38, 84, 22, 61, 118, 90, 225, 156, 47, 109, 182, 71].enumerated().map { .init(start: first + Int64($0) * 900, bytes: $1 << 20) }
        ring.lineWidth = 9
        ring.parts = [(1100, SpeedGraphView.downColor.withAlphaComponent(0.82)), (96, SpeedGraphView.upColor.withAlphaComponent(0.82))]
        gauge.lineWidth = 8
        gauge.zones = [(250, UIColor.systemGreen.withAlphaComponent(0.82)), (500, UIColor.systemOrange.withAlphaComponent(0.82)),
                       (.infinity, UIColor.systemRed.withAlphaComponent(0.82))]
        gauge.value = Double(Self.delay)
        routes.parts = Self.ways.map { ($0.share, $0.color) }
        // They draw themselves into this picture (`chart`): here only for the theme they are to show.
        for chart in [hours, ring, gauge, routes] as [UIView] {
            chart.isHidden = true
            addSubview(chart)
        }
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    func show(_ draft: LookDraft, dark: Bool) {
        self.draft = draft
        self.dark = dark
        hours.color = draft.color(.accent, dark: dark).withAlphaComponent(0.6)
        setNeedsDisplay()
    }

    private static let ways: [(share: Double, amount: String, color: UIColor)] = [
        (1106, "1.1 GB", MinimalAnalyticsViewController.serverColors[0].withAlphaComponent(0.6)),
        (88, "87.9 MB", MinimalAnalyticsViewController.directColor.withAlphaComponent(0.6)),
        (14, "2.6 MB", UIColor.systemPink.withAlphaComponent(0.6)),
    ]

    /// The server in use, as Home names it.
    private var server: (flag: String?, name: String)? {
        guard let subscription = App.shared.library.activeSubscription, let node = App.shared.library.activeNode else { return nil }
        let label = App.shared.store.label(of: node, in: subscription)
        return (Theme.flag(label.countryCode), label.text)
    }

    // MARK: Drawing

    override func draw(_: CGRect) {
        guard let draft, let context = UIGraphicsGetCurrentContext() else { return }
        let screen = LookMiniature.screen
        context.scaleBy(x: bounds.width / screen.width, y: bounds.width / screen.width)
        // As `Theme.text`: a colour that all but matches the background gives way.
        let ground = draft.top(dark: dark)
        var ink = draft.color(.text, dark: dark)
        if Theme.contrast(ink, ground) < 3 { ink = LookDraft.ink(on: ground) }

        // The phone's own line.
        line("9:41", .systemFont(ofSize: 17, weight: .semibold), .label, x: 74, y: 32.5, .center)
        for (name, x) in [("cellularbars", 297), ("wifi", 323), ("battery.100", 352)] as [(String, CGFloat)] {
            sign(name, .systemFont(ofSize: 15, weight: .semibold), .label, x: x, y: 32.5)
        }
        // The pages' names, the one on the screen underlined.
        let names = [L("Главная"), L("Настройки")], font = Theme.fixed(16, .semibold), top = draft.color(.topBar, dark: dark)
        let widths = names.map { ceil(NSAttributedString(string: $0, attributes: [.font: font]).size().width) }
        let left = (screen.width - widths[0] - 52 - widths[1]) / 2
        line(names[0], font, top, x: left, y: 85)
        line(names[1], font, LookDraft.ink(on: ground).withAlphaComponent(0.5), x: left + widths[0] + 52, y: 85)
        top.setFill()
        UIBezierPath(roundedRect: CGRect(x: left + widths[0] / 2 - 14, y: 100.5, width: 28, height: 4), cornerRadius: 2).fill()

        switch page {
        case .home: home(context, ink)
        case .analytics: analytics(context, ink, draft)
        }
    }

    private func home(_ context: CGContext, _ ink: UIColor) {
        // 5.0 beta 12 (the owner: it looked smaller than the real one): 140 points on every screen, so on one narrower than
        // the picture's (393) it takes up more of the width.
        let button = CGRect(x: 131, y: 305, width: 140, height: 140), size = LookMiniature.screen.width / UIScreen.main.bounds.width
        context.saveGState()
        context.translateBy(x: button.midX, y: button.midY)
        context.scaleBy(x: size, y: size)
        context.translateBy(x: -button.midX, y: -button.midY)
        plate(UIBezierPath(ovalIn: button.insetBy(dx: 0.5, dy: 0.5)))
        // The water, and the mark, as they stand with the VPN on.
        UIColor.systemGreen.withAlphaComponent(dark ? 0.26 : 0.22).setFill()
        UIBezierPath(ovalIn: button).fill()
        let side: CGFloat = 84
        context.saveGState()
        context.translateBy(x: button.midX - side / 2, y: button.midY - side / 2)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        for part in TunnelGlyph.connected(side) {
            context.setStrokeColor(UIColor.label.withAlphaComponent(part.shown).cgColor)
            context.setLineWidth(part.width)
            context.addPath(part.path)
            context.strokePath()
        }
        context.restoreGState()
        context.restoreGState()
        line(L("Подключено"), Theme.fixed(17, .semibold), .secondaryLabel, x: button.midX, y: 476.5, .center)

        let row = CGRect(x: 16, y: 575, width: 370, height: 58), server = self.server
        plate(UIBezierPath(roundedRect: row.insetBy(dx: 0.5, dy: 0.5), cornerRadius: 28.5))
        if let flag = server?.flag {
            line(flag, .systemFont(ofSize: 21), ink, x: 45, y: row.midY, .center)
        } else {
            image(MinimalIcons.unplaced(26), ink, x: 45, y: row.midY)
        }
        sign("chevron.up", .systemFont(ofSize: 13, weight: .semibold), .tertiaryLabel, x: 361.5, y: row.midY)
        let ping = server == nil ? 0 : line("\(Self.delay) ms", Theme.digits(15), .secondaryLabel, x: 343, y: row.midY, .right) + 8
        line(server?.name ?? L("Выбрать сервер"), Theme.fixed(17, .medium), ink, x: 66, y: row.midY, width: 277 - ping)
    }

    private func analytics(_ context: CGContext, _ ink: UIColor, _ draft: LookDraft) {
        let small = Theme.fixed(13, .medium), caption = Theme.fixed(12, .medium), tiny = Theme.fixed(11, .medium)
        line(L("Аналитика"), Theme.fixed(17, .semibold), ink, x: 201, y: 132.5, .center)
        let session = line(L("Сеанс") + " 02:47:31", Theme.digits(13), .secondaryLabel, x: 207.5, y: 155, .center)
        dot(x: 207.5 - session / 2 - 9.5, y: 155, 7, .systemGreen)
        more(context, accentInk(draft, ink))

        // As on the page, the note beside the title is set smaller where the two don't fit into the line.
        let room = 338 - 16 - line(L("Трафик по времени") + " · " + Lf("%@ мин", "15"), small, .secondaryLabel, x: 32, y: 190)
        let most = Lf("больше всего %@", "18:45 · 225.0 MB"), wide = NSAttributedString(string: most, attributes: [.font: tiny]).size().width
        line(most, tiny.withSize(11 * min(1, max(0.7, room / wide))), .secondaryLabel, x: 370, y: 190, .right, width: room)
        chart(hours, context)
        UIColor.separator.setFill()
        UIRectFill(CGRect(x: 32, y: 329.5, width: 338, height: 1))
        line(L("сейчас"), caption, .secondaryLabel, x: 32, y: 350.5)
        line(Lf("пик %@", Format.speed(982 << 10)), tiny, .secondaryLabel, x: 370, y: 350.5, .right)
        speed(context)

        line(L("Трафик за сеанс"), small, .secondaryLabel, x: 30, y: 450.5)
        chart(ring, context)
        line("1.2 GB", Theme.digits(13, .semibold), .label, x: ring.center.x, y: ring.center.y, .center)
        figures()

        line(L("Задержка"), small, .secondaryLabel, x: 221, y: 449, width: 130)
        sign("arrow.clockwise", .systemFont(ofSize: 12, weight: .semibold), .tertiaryLabel, x: 364.5, y: 449)
        chart(gauge, context)
        // On the page its line is two thirds of the font's own, and the label sets it smaller.
        line("\(Self.delay) ms", Theme.digits(15, .semibold), .systemGreen, x: gauge.center.x, y: 539, .center)
        let name = server?.name ?? L("Сервер"), style = NSMutableParagraphStyle()
        style.alignment = .center
        NSAttributedString(string: Lf("%@ до «%@»", "HTTPS", name), attributes: [.font: Theme.fixed(12), .foregroundColor: UIColor.secondaryLabel, .paragraphStyle: style])
            .draw(with: CGRect(x: 221, y: 554, width: 151, height: 34), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], context: nil)

        line(L("Маршруты за сеанс"), small, .secondaryLabel, x: 30, y: 646.5)
        sign("chevron.right", .systemFont(ofSize: 12, weight: .semibold), .tertiaryLabel, x: 367, y: 646.5)
        chart(routes, context)
        for (index, way) in Self.ways.enumerated() {
            let y = 706.5 + 23 * CGFloat(index)
            dot(x: 178.5, y: y, 8, way.color)
            let amount = line(way.amount, Theme.digits(13), .secondaryLabel, x: 372, y: y, .right)
            line([name, L("Напрямую"), "DNS"][index], Theme.fixed(13), ink, x: 189, y: y, width: 175 - amount)
        }
        line(L("Соединения"), small, .secondaryLabel, x: 30, y: 842)
        line(Lf("пик %@", "9"), tiny, .secondaryLabel, x: 372, y: 842, .right)
    }

    /// The speed now and its last two minutes, as `SpeedGraphView` draws them.
    private func speed(_ context: CGContext) {
        let font = Theme.fixed(13, .semibold), faint = UIColor.systemGray.withAlphaComponent(0.4)
        let arrows = [UIImage(systemName: "arrow.down", withConfiguration: UIImage.SymbolConfiguration(font: font)), MinimalAnalyticsViewController.dashedArrow(font)]
        var x: CGFloat = 32
        for (index, bytes) in [Int64(416), 40].enumerated() {
            image(arrows[index], index == 0 ? .systemGray : faint, x: x + 7, y: 389.5)
            let parts = Format.speed(bytes << 10).split(separator: " ").map(String.init)
            x += 16.5
            x += line(parts[0], Theme.digits(20, .semibold), .label, x: x, y: 389.5) + 4
            x += line(parts.last ?? "", Theme.fixed(12), .secondaryLabel, x: x, y: 392) + 8
        }
        let graph = CGRect(x: 218, y: 364.5, width: 152, height: 38)
        let down: [CGFloat] = [10, 12, 18, 40, 72, 55, 30, 22, 35, 80, 100, 74, 42, 30, 26, 38, 52, 34, 20, 16, 28, 46, 62, 50, 36, 30, 34, 42]
        let up: [CGFloat] = [4, 5, 6, 9, 12, 10, 7, 6, 8, 14, 18, 13, 9, 7, 6, 8, 10, 8, 6, 5, 6, 9, 11, 9, 7, 6, 6, 7]
        for (samples, color, dash) in [(up, faint, [4, 3]), (down, UIColor.systemGray, [])] as [([CGFloat], UIColor, [CGFloat])] {
            let points = samples.enumerated().map { index, share in
                CGPoint(x: graph.minX + graph.width * CGFloat(index) / CGFloat(samples.count - 1), y: graph.maxY - 4 - share / 100 * (graph.height - 9))
            }
            context.saveGState()
            context.setStrokeColor(color.cgColor)
            context.setLineWidth(1.8)
            context.setLineCap(.round)
            context.setLineJoin(.round)
            context.setLineDash(phase: 0, lengths: dash)
            context.addPath(SpeedGraphView.smooth(points))
            context.strokePath()
            context.restoreGState()
            dot(x: graph.maxX - 5, y: points[points.count - 1].y, 7, color, edge: (dark ? UIColor.black : .white).withAlphaComponent(0.9))
        }
    }

    /// Down and up over the session, under the ring.
    private func figures() {
        let font = Theme.digits(13, .semibold), sign = UIFont.systemFont(ofSize: 12, weight: .bold)
        let parts = [("arrow.down", "1.1 GB", SpeedGraphView.downColor), ("arrow.up", "96.2 MB", SpeedGraphView.upColor)]
        let widths = parts.map { ceil(NSAttributedString(string: $0.1, attributes: [.font: font]).size().width) }
        let width: CGFloat = widths[0] + widths[1] + 40
        var x = ring.center.x - width / 2
        for (part, width) in zip(parts, widths) {
            self.sign(part.0, sign, part.2.withAlphaComponent(0.82), x: x + 6, y: 563.5)
            line(part.1, font, .label, x: x + 15, y: 563.5)
            x += 15 + width + 10
        }
    }

    /// «…»: glass, its shadow on a light page.
    private func more(_ context: CGContext, _ ink: UIColor) {
        let button = UIBezierPath(ovalIn: CGRect(x: 342, y: 111, width: 43, height: 43))
        context.saveGState()
        if !dark { context.setShadow(offset: CGSize(width: 0, height: 2), blur: 8, color: UIColor.black.withAlphaComponent(0.14).cgColor) }
        UIColor.white.withAlphaComponent(dark ? 0.07 : 0.65).setFill()
        button.fill()
        context.restoreGState()
        UIColor.white.withAlphaComponent(dark ? 0.16 : 0.5).setStroke()
        button.stroke()
        // A button sets its symbol in the large scale.
        sign("ellipsis", .systemFont(ofSize: 17, weight: .bold), ink, x: 363.5, y: 132.5, .large)
    }

    /// As `Theme.accentInk`: the accent, or the text's colour where the accent would not be seen on the background.
    private func accentInk(_ draft: LookDraft, _ ink: UIColor) -> UIColor {
        let accent = draft.color(.accent, dark: dark)
        let grounds = [LookDraft.plain(dark: dark)] + draft.background(dark: dark).compactMap { UIColor(hex: $0) }
        return grounds.contains { Theme.contrast(accent, $0) < 1.8 } ? ink : accent
    }

    // MARK: Parts

    private func chart(_ chart: UIView, _ context: CGContext) {
        context.saveGState()
        context.translateBy(x: chart.frame.minX, y: chart.frame.minY)
        chart.draw(chart.bounds)
        context.restoreGState()
    }

    /// A plate as `ControlGlassView` is: a veil of white and an even edge.
    private func plate(_ path: UIBezierPath) {
        UIColor.white.withAlphaComponent(dark ? 0.07 : 0.22).setFill()
        path.fill()
        UIColor(white: dark ? 1 : 0, alpha: 0.16).setStroke()
        path.stroke()
    }

    private func dot(x: CGFloat, y: CGFloat, _ size: CGFloat, _ color: UIColor, edge: UIColor? = nil) {
        let path = UIBezierPath(ovalIn: CGRect(x: x - size / 2, y: y - size / 2, width: size, height: size))
        color.setFill()
        path.fill()
        guard let edge else { return }
        edge.setStroke()
        path.lineWidth = 1.5
        path.stroke()
    }

    /// One line of text by its middle: from `x` on, up to it, or round it. How wide it came out.
    @discardableResult
    private func line(_ text: String, _ font: UIFont, _ color: UIColor, x: CGFloat, y: CGFloat, _ side: NSTextAlignment = .left, width: CGFloat = 370) -> CGFloat {
        let text = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color]), size = text.size(), wide = max(0, min(ceil(size.width), width))
        let left = side == .left ? x : side == .right ? x - wide : x - wide / 2
        text.draw(with: CGRect(x: left, y: y - size.height / 2, width: wide, height: ceil(size.height)), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], context: nil)
        return wide
    }

    private func sign(_ name: String, _ font: UIFont, _ color: UIColor, x: CGFloat, y: CGFloat, _ scale: UIImage.SymbolScale = .default) {
        image(UIImage(systemName: name, withConfiguration: UIImage.SymbolConfiguration(font: font, scale: scale)), color, x: x, y: y)
    }

    private func image(_ image: UIImage?, _ color: UIColor, x: CGFloat, y: CGFloat) {
        guard let image else { return }
        image.withTintColor(color.resolvedColor(with: traitCollection), renderingMode: .alwaysOriginal)
            .draw(at: CGPoint(x: x - image.size.width / 2, y: y - image.size.height / 2))
    }
}
