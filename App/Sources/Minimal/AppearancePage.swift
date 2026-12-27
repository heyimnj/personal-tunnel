import UIKit

/// PTLab 3.41 (the owner, 27.12: the mock-up «Новая структура настроек»): «Внешний вид» with Home and analytics
/// drawn small on top, one switch of the theme for every colour below, «Раскладка» first. A colour or a background
/// changes the picture at once and the app only by the ✓; the rest applies as it is chosen.

/// What is changed on the page and not saved yet, for both themes.
final class LookDraft {
    enum Part: Hashable, CaseIterable { case accent, text, topBar, cards }
    private enum Change { case hex(String), reset }
    private struct Key: Hashable { let part: Part, dark: Bool }

    private var changes: [Key: Change] = [:]
    private var backgrounds: [Bool: [String]] = [:]

    var isEmpty: Bool { changes.isEmpty && backgrounds.isEmpty }

    func clear() {
        changes = [:]
        backgrounds = [:]
    }

    /// A colour put back to what is saved is no change.
    func set(_ part: Part, _ hex: String?, dark: Bool) {
        let name = Self.stored(part), own = Prefs.defaults.string(forKey: name + (dark ? ".dark" : ".light"))
        let saved: Bool
        if let hex { saved = own?.caseInsensitiveCompare(hex) == .orderedSame } else { saved = own == nil && Prefs.defaults.string(forKey: name) == nil }
        changes[Key(part: part, dark: dark)] = saved ? nil : hex.map { .hex($0) } ?? .reset
    }

    private static func stored(_ part: Part) -> String {
        switch part {
        case .accent: return Prefs.accentKey(.minimal)
        case .text: return "personal.textHex"
        case .topBar: return "personal.topBarHex"
        case .cards: return "personal.modern.cardHex"
        }
    }

    /// The colour as it would be saved, by the rules of `Prefs.themedHex`, `textHex` and `topBarHex`: the accent and the
    /// cards of a theme with none of its own are the other theme's.
    private func hex(_ part: Part, dark: Bool) -> String? {
        func own(_ dark: Bool) -> String? {
            switch changes[Key(part: part, dark: dark)] {
            case let .hex(hex)?: return hex
            case .reset?: return nil
            case nil: return Prefs.defaults.string(forKey: Self.stored(part) + (dark ? ".dark" : ".light"))
            }
        }
        /// From before each theme had its own; a reset takes it away.
        var shared: String? {
            for dark in [false, true] { if case .reset? = changes[Key(part: part, dark: dark)] { return nil } }
            return Prefs.defaults.string(forKey: Self.stored(part))
        }
        switch part {
        case .topBar: return own(dark)
        case .text: return own(dark) ?? (dark ? nil : shared)
        case .accent, .cards: return own(dark) ?? own(!dark) ?? shared
        }
    }

    func color(_ part: Part, dark: Bool) -> UIColor {
        if let color = UIColor(hex: hex(part, dark: dark)) { return color }
        let traits = UITraitCollection(userInterfaceStyle: dark ? .dark : .light)
        switch part {
        case .accent: return UIColor(hex: "FA243C") ?? .systemRed
        case .text: return UIColor.label.resolvedColor(with: traits)
        // None chosen: black or white, whichever reads on the background.
        case .topBar: return Self.ink(on: top(dark: dark))
        case .cards: return UIColor.secondarySystemBackground.resolvedColor(with: traits)
        }
    }

    /// The background's own colours; empty: the plain one. The dark theme has the light one's until it gets its own.
    func background(dark: Bool) -> [String] {
        if let changed = backgrounds[dark] { return changed }
        if dark, Prefs.defaults.object(forKey: "personal.modern.customBackground.dark") == nil { return background(dark: false) }
        return Prefs.customBackground(dark: dark) ? Prefs.backgroundColors(dark: dark) : []
    }

    func setBackground(_ hexes: [String], dark: Bool) {
        // The dark theme with none of its own takes one with any change, the same as the light one's too.
        let follows = dark && Prefs.defaults.object(forKey: "personal.modern.customBackground.dark") == nil
        let saved = Prefs.customBackground(dark: dark) ? Prefs.backgroundColors(dark: dark) : []
        backgrounds[dark] = !follows && hexes == saved ? nil : hexes
    }

    static func plain(dark: Bool) -> UIColor { Theme.background.resolvedColor(with: UITraitCollection(userInterfaceStyle: dark ? .dark : .light)) }

    /// The background's colour along the top of the screen.
    func top(dark: Bool) -> UIColor { UIColor(hex: background(dark: dark).first) ?? Self.plain(dark: dark) }

    static func ink(on ground: UIColor) -> UIColor { Theme.isLight(ground) ? UIColor(white: 0.08, alpha: 1) : .white }

    func save() {
        let changes = self.changes, backgrounds = self.backgrounds
        clear()
        for (key, change) in changes {
            let hex: String? = { if case let .hex(hex) = change { return hex }; return nil }()
            Prefs.setThemedHex(hex, Self.stored(key.part), dark: key.dark)
        }
        for (dark, hexes) in backgrounds {
            if !hexes.isEmpty { Prefs.setBackgroundColors(hexes, dark: dark) }
            Prefs.setCustomBackground(!hexes.isEmpty, dark: dark)
        }
    }
}

/// Home or analytics, small: drawn from the draft, not from what is saved.
final class LookMiniature: UIView {
    enum Page { case home, analytics }
    static let size = CGSize(width: 132, height: 264)

    private let page: Page
    var draft: LookDraft?
    var dark = false
    var density = Prefs.cardFill

    init(_ page: Page) {
        self.page = page
        super.init(frame: .zero)
        isOpaque = false
        contentMode = .redraw
        clipsToBounds = true
        layer.cornerCurve = .continuous
        layer.borderWidth = 1
        layer.borderColor = UIColor(white: 0.5, alpha: 0.45).cgColor
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = 24 * bounds.width / Self.size.width
    }

    override func draw(_: CGRect) {
        guard let draft, let context = UIGraphicsGetCurrentContext() else { return }
        context.scaleBy(x: bounds.width / Self.size.width, y: bounds.width / Self.size.width)
        let frame = CGRect(origin: .zero, size: Self.size)
        let hexes = draft.background(dark: dark)
        if hexes.isEmpty {
            LookDraft.plain(dark: dark).setFill()
            UIRectFill(frame)
        } else {
            Wallpaper.image(hexes).draw(in: frame)
        }
        // As `Theme.text`: a colour that all but matches the background gives way.
        let ground = draft.top(dark: dark)
        var ink = draft.color(.text, dark: dark)
        if Theme.contrast(ink, ground) < 3 { ink = LookDraft.ink(on: ground) }

        let words = [L("Главная"), L("Настройки")].enumerated().map { index, word in
            Self.text(word, 8.5, .semibold, index == 0 ? draft.color(.topBar, dark: dark) : LookDraft.ink(on: ground).withAlphaComponent(0.5))
        }
        let widths = words.map { ceil($0.size().width) }
        let start = (frame.width - widths[0] - 14 - widths[1]) / 2
        words[0].draw(at: CGPoint(x: start, y: 10))
        words[1].draw(at: CGPoint(x: start + widths[0] + 14, y: 10))
        draft.color(.topBar, dark: dark).setFill()
        UIBezierPath(roundedRect: CGRect(x: start + widths[0] / 2 - 5.5, y: 24, width: 11, height: 2), cornerRadius: 1).fill()

        switch page {
        case .home: home(frame, ink)
        case .analytics: analytics(frame, ink, draft)
        }
    }

    private func home(_ frame: CGRect, _ ink: UIColor) {
        let glass = UIColor.white.withAlphaComponent(dark ? 0.07 : 0.22)
        let edge = UIColor(white: dark ? 1 : 0, alpha: 0.16)
        func surface(_ rect: CGRect) {
            let path = UIBezierPath(roundedRect: rect.insetBy(dx: 0.5, dy: 0.5), cornerRadius: rect.height / 2 - 0.5)
            glass.setFill()
            path.fill()
            edge.setStroke()
            path.stroke()
        }
        let button = CGRect(x: frame.midX - 31, y: 79, width: 62, height: 62)
        surface(button)
        UIColor.systemGreen.resolvedColor(with: UITraitCollection(userInterfaceStyle: dark ? .dark : .light)).withAlphaComponent(0.26).setFill()
        UIBezierPath(ovalIn: button).fill()
        // The tunnel's three arches, in a field of 100.
        let side: CGFloat = 34, unit = side / 100
        let origin = CGPoint(x: button.midX - side / 2, y: button.midY - side / 2)
        for (radius, foot, alpha) in [(22, 74, 1), (14, 70, 0.75), (7, 67, 0.5)] as [(CGFloat, CGFloat, CGFloat)] {
            let centre = CGPoint(x: origin.x + 50 * unit, y: origin.y + (50 + (22 - radius) * 0.45) * unit)
            let arch = UIBezierPath()
            arch.move(to: CGPoint(x: centre.x - radius * unit, y: origin.y + foot * unit))
            arch.addArc(withCenter: centre, radius: radius * unit, startAngle: .pi, endAngle: 2 * .pi, clockwise: true)
            arch.addLine(to: CGPoint(x: centre.x + radius * unit, y: origin.y + foot * unit))
            arch.lineWidth = 1.4
            arch.lineCapStyle = .round
            ink.withAlphaComponent(alpha).setStroke()
            arch.stroke()
        }
        centred(Self.text(L("Подключено"), 8, .semibold, ink.withAlphaComponent(0.6)), y: button.maxY + 8, in: frame)

        let capsule = CGRect(x: 9, y: 216, width: frame.width - 18, height: 26)
        surface(capsule)
        var name = L("Выбрать сервер")
        if let subscription = App.shared.library.activeSubscription, let node = App.shared.library.activeNode {
            let label = App.shared.store.label(of: node, in: subscription)
            name = [Theme.flag(label.countryCode), label.text].compactMap { $0 }.joined(separator: " ")
        }
        let line = Self.text(name, 8.5, .medium, ink)
        let height = ceil(line.size().height)
        line.draw(with: CGRect(x: capsule.minX + 10, y: capsule.midY - height / 2, width: capsule.width - 34, height: height),
                  options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], context: nil)
        let opener = UIBezierPath()
        opener.move(to: CGPoint(x: capsule.maxX - 16, y: capsule.midY + 1.5))
        opener.addLine(to: CGPoint(x: capsule.maxX - 13, y: capsule.midY - 1.5))
        opener.addLine(to: CGPoint(x: capsule.maxX - 10, y: capsule.midY + 1.5))
        ink.withAlphaComponent(0.4).setStroke()
        opener.stroke()
    }

    private func analytics(_ frame: CGRect, _ ink: UIColor, _ draft: LookDraft) {
        let accent = draft.color(.accent, dark: dark)
        let fill = draft.color(.cards, dark: dark).withAlphaComponent(UIAccessibility.isReduceTransparencyEnabled ? 1 : CGFloat(density))
        func card(_ rect: CGRect, _ title: String) {
            fill.setFill()
            UIBezierPath(roundedRect: rect, cornerRadius: 10).fill()
            Self.text(title, 7, .regular, ink.withAlphaComponent(0.65)).draw(with: CGRect(x: rect.minX + 8, y: rect.minY + 8, width: rect.width - 12, height: 9),
                                                                            options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], context: nil)
        }
        centred(Self.text(L("Аналитика"), 9, .semibold, ink), y: 34, in: frame)
        let width = frame.width - 18
        let traffic = CGRect(x: 9, y: 52, width: width, height: 77)
        card(traffic, L("Трафик по времени"))
        let hours: [CGFloat] = [46, 42, 25, 24, 15, 8, 8, 8, 20, 14, 16, 35, 89, 54, 27, 48, 30]
        let step = (width - 16 + 1.5) / CGFloat(hours.count)
        accent.withAlphaComponent(0.7).setFill()
        for (index, hour) in hours.enumerated() {
            let height = 46 * hour / 100
            UIBezierPath(roundedRect: CGRect(x: traffic.minX + 8 + CGFloat(index) * step, y: traffic.maxY - 8 - height, width: step - 1.5, height: height), cornerRadius: 1.5).fill()
        }
        let half = (width - 6) / 2
        for (index, (title, value)) in [(L("Сеанс"), "1.4 GB"), (L("Задержка"), "42 ms")].enumerated() {
            let rect = CGRect(x: 9 + CGFloat(index) * (half + 6), y: 135, width: half, height: 58)
            card(rect, title)
            centred(Self.text(value, 11, .bold, ink), y: rect.minY + 29, in: rect)
        }
        let routes = CGRect(x: 9, y: 199, width: width, height: 37)
        card(routes, L("Маршруты"))
        let bar = CGRect(x: routes.minX + 8, y: routes.minY + 23, width: width - 16, height: 6)
        // The other way's in a paler accent, as the analytics' own shades.
        accent.withAlphaComponent(0.35).setFill()
        UIBezierPath(roundedRect: bar, cornerRadius: 3).fill()
        accent.setFill()
        UIBezierPath(roundedRect: CGRect(x: bar.minX, y: bar.minY, width: bar.width * 0.68, height: bar.height), cornerRadius: 3).fill()
    }

    private func centred(_ text: NSAttributedString, y: CGFloat, in rect: CGRect) {
        text.draw(at: CGPoint(x: rect.midX - text.size().width / 2, y: y))
    }

    private static func text(_ string: String, _ size: CGFloat, _ weight: UIFont.Weight, _ color: UIColor) -> NSAttributedString {
        NSAttributedString(string: string, attributes: [.font: Theme.fixed(size, weight), .foregroundColor: color])
    }
}

/// «Светлая · Тёмная»: whose colours the page shows and changes.
final class LookThemeSwitch: UIView {
    static let height: CGFloat = 44
    var onChange: ((Bool) -> Void)?
    var dark = false { didSet { paint() } }
    private let buttons = [UIButton(type: .custom), UIButton(type: .custom)]

    init() {
        super.init(frame: .zero)
        layer.cornerRadius = Self.height / 2
        layer.cornerCurve = .continuous
        layer.borderWidth = 0.5
        for (index, button) in buttons.enumerated() {
            button.setTitle(index == 0 ? L("Светлая") : L("Тёмная"), for: .normal)
            button.layer.cornerRadius = Self.height / 2 - 3
            button.layer.cornerCurve = .continuous
            button.addAction(UIAction { [weak self] _ in
                guard let self, self.dark != (index == 1) else { return }
                Haptics.selection()
                self.dark = index == 1
                self.onChange?(self.dark)
            }, for: .touchUpInside)
            addSubview(button)
        }
        accessibilityLabel = L("Для какой темы цвета")
        paint()
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    func paint() {
        backgroundColor = TrialGroup.fill
        layer.borderColor = TrialGroup.edge.resolvedColor(with: traitCollection).cgColor
        for (index, button) in buttons.enumerated() {
            let on = dark == (index == 1)
            button.backgroundColor = on ? Theme.accent : .clear
            button.setTitleColor(on ? Theme.onAccent : Theme.text, for: .normal)
            button.titleLabel?.font = Theme.fixed(15, .semibold)
            if on { button.accessibilityTraits.insert(.selected) } else { button.accessibilityTraits.remove(.selected) }
        }
    }

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        paint()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let width = (bounds.width - 6) / 2
        for (index, button) in buttons.enumerated() { button.frame = CGRect(x: 3 + CGFloat(index) * width, y: 3, width: width, height: bounds.height - 6) }
    }
}

/// «Плотность» with its per cent; the picture follows the finger, the app the end of the move.
final class LookDensityRow: UIView {
    static let height: CGFloat = 58

    init(_ start: Double, moved: @escaping (Double) -> Void, ended: @escaping (Double) -> Void) {
        super.init(frame: .zero)
        let title = UILabel(L("Плотность"), font: Theme.font(17), color: Theme.text)
        let value = UILabel(font: Theme.digits(17), color: .secondaryLabel)
        value.setContentHuggingPriority(.required, for: .horizontal)
        let slider = UISlider()
        slider.minimumValue = 0.05
        slider.maximumValue = 1
        slider.value = Float(start)
        slider.minimumTrackTintColor = Theme.accentInk
        slider.accessibilityLabel = title.text
        func show(_ density: Double) { value.text = "\(Int((density * 100).rounded())) %" }
        show(start)
        slider.addAction(UIAction { [weak slider] _ in
            guard let slider else { return }
            show(Double(slider.value))
            moved(Double(slider.value))
        }, for: .valueChanged)
        for event in [.touchUpInside, .touchUpOutside, .touchCancel] as [UIControl.Event] {
            slider.addAction(UIAction { [weak slider] _ in if let slider { ended(Double(slider.value)) } }, for: event)
        }
        let head = UIStackView(.horizontal, spacing: 12, alignment: .center, [title, value])
        let stack = UIStackView(.vertical, spacing: 4, alignment: .fill, [head, slider])
        addSubview(stack)
        stack.pin(to: self)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }
}

/// What «Внешний вид» and «Фон» have in common: the picture, whose theme it is, and the ✓.
class LookPage: FormViewController {
    let draft: LookDraft
    /// The theme whose colours are shown and changed.
    var dark: Bool
    private let miniatures = [LookMiniature(.home), LookMiniature(.analytics)]
    private let themes = LookThemeSwitch()
    private let width: CGFloat
    private lazy var saveItem: UIBarButtonItem = {
        var config = UIButton.Configuration.filled()
        config.image = UIImage(systemName: "checkmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: 15, weight: .bold))
        config.cornerStyle = .capsule
        let button = UIButton(configuration: config, primaryAction: UIAction { [weak self] _ in
            Haptics.result(true)
            self?.draft.save()
            self?.rebuild()
        })
        button.accessibilityLabel = L("Сохранить")
        button.frame = CGRect(x: 0, y: 0, width: 44, height: 44)
        let item = UIBarButtonItem(customView: button)
        if #available(iOS 26.0, *) { item.hidesSharedBackground = true }
        return item
    }()

    init(title: String, draft: LookDraft, dark: Bool, width: CGFloat) {
        self.draft = draft
        self.dark = dark
        self.width = width
        super.init(title: title)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        let height = (width * LookMiniature.size.height / LookMiniature.size.width).rounded()
        let header = UIView(frame: CGRect(x: 0, y: 0, width: 320, height: 4 + height + 18 + LookThemeSwitch.height + 4))
        let pair = UIStackView(.horizontal, spacing: 14, alignment: .fill, miniatures)
        pair.isAccessibilityElement = true
        pair.accessibilityLabel = L("Как будут выглядеть главная и аналитика")
        for view in [pair, themes] as [UIView] {
            header.addSubview(view)
            view.translatesAutoresizingMaskIntoConstraints = false
        }
        NSLayoutConstraint.activate(miniatures.flatMap { [$0.widthAnchor.constraint(equalToConstant: width), $0.heightAnchor.constraint(equalToConstant: height)] } + [
            pair.topAnchor.constraint(equalTo: header.topAnchor, constant: 4),
            pair.centerXAnchor.constraint(equalTo: header.centerXAnchor),
            themes.topAnchor.constraint(equalTo: pair.bottomAnchor, constant: 18),
            themes.centerXAnchor.constraint(equalTo: header.centerXAnchor),
            themes.widthAnchor.constraint(equalToConstant: 260),
            themes.heightAnchor.constraint(equalToConstant: LookThemeSwitch.height),
        ])
        themes.onChange = { [weak self] dark in
            self?.dark = dark
            self?.rebuild()
        }
        tableView.tableHeaderView = header
        refresh()
    }

    /// Back from «Фон»: what was changed there.
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        rebuild()
    }

    override func rebuild() {
        super.rebuild()
        guard isViewLoaded else { return }
        refresh()
    }

    /// While the slider moves: the picture alone.
    func show(density: Double) {
        for miniature in miniatures {
            miniature.density = density
            miniature.setNeedsDisplay()
        }
    }

    func refresh() {
        for miniature in miniatures {
            miniature.draft = draft
            miniature.dark = dark
        }
        show(density: Prefs.cardFill)
        if themes.dark != dark { themes.dark = dark } else { themes.paint() }
        if let button = saveItem.customView as? UIButton, var config = button.configuration {
            // In the accent as it would be saved, for the theme on the screen.
            let accent = draft.color(.accent, dark: traitCollection.userInterfaceStyle == .dark)
            config.baseBackgroundColor = accent
            config.baseForegroundColor = LookDraft.ink(on: accent)
            button.configuration = config
        }
        let items = draft.isEmpty ? [] : [saveItem]
        if (navigationItem.rightBarButtonItems ?? []).count != items.count { navigationItem.setRightBarButtonItems(items, animated: true) }
        PageBar.refresh(self)
    }

    func paint(_ title: String, _ part: LookDraft.Part) -> FormRow {
        let dark = self.dark
        return .paint(title: title, get: { [draft] in draft.color(part, dark: dark) }, set: { [draft] in draft.set(part, $0.hexString, dark: dark) },
                      reset: { [draft] in draft.set(part, nil, dark: dark) })
    }

    var colorsTitle: String { dark ? L("Цвета тёмной темы") : L("Цвета светлой темы") }
}

final class LookViewController: LookPage {
    init() { super.init(title: L("Внешний вид"), draft: LookDraft(), dark: Prefs.editingDark, width: 132) }

    override func build() -> [FormSection] {
        tints = ["rectangle.on.rectangle": .systemPurple, "list.bullet": .systemOrange, "photo": .systemBlue, "drop": .systemPink, "character.cursor.ibeam": .systemIndigo,
                 "menubar.rectangle": .systemTeal, "chart.bar": .systemOrange, "circle.lefthalf.filled": .systemPurple, "textformat": .systemGreen, "globe": .systemBlue]
        return [
            FormSection(L("Раскладка"), [
                .symbol("rectangle.on.rectangle", .picker(title: L("Интерфейс"), options: [("modern", L("Современный")), ("classic", L("Классика"))], get: { Prefs.style.rawValue },
                                                          set: { Prefs.style = InterfaceStyle(rawValue: $0) ?? .minimal })),
                .symbol("list.bullet", .picker(title: L("Панель серверов"), options: [("header", L("Заголовок слева")), ("bottom", L("Действия снизу")), ("search", L("Поиск в шапке"))],
                                               get: { Prefs.serversLayout }, set: { Prefs.serversLayout = $0 })),
                .note(L("«Заголовок слева» — заголовок и кнопки сверху; «Действия снизу» — кнопки в панели внизу; «Поиск в шапке» — поиск сверху, сортировка сегментами.")),
            ]),
            FormSection(colorsTitle, [
                .symbol("photo", .swatch(title: L("Фон"), image: { [draft, dark] in Self.swatch(draft, dark: dark) }) { [weak self] in
                    guard let self else { return }
                    self.navigationController?.pushViewController(LookBackgroundViewController(self), animated: true)
                }),
                .symbol("drop", paint(L("Акцент"), .accent)),
                .symbol("character.cursor.ibeam", paint(L("Текст"), .text)),
                .symbol("menubar.rectangle", paint(L("Верхняя панель"), .topBar)),
            ]),
            FormSection(L("Карточки аналитики"), [
                .symbol("chart.bar", paint(L("Цвет"), .cards)),
                .custom(height: LookDensityRow.height) { [weak self] in
                    LookDensityRow(Prefs.cardFill, moved: { self?.show(density: $0) }, ended: { Prefs.cardFill = $0 })
                },
            ]),
            FormSection(L("Тема, шрифт и язык"), [
                .symbol("circle.lefthalf.filled", .picker(title: L("Тема"), options: [("system", L("Системная")), ("light", L("Светлая")), ("dark", L("Тёмная"))], get: { Prefs.theme },
                                                          set: { [weak self] in
                                                              Prefs.theme = $0
                                                              // The colours of the theme just chosen, once the window has it.
                                                              DispatchQueue.main.async {
                                                                  self?.dark = Prefs.editingDark
                                                                  self?.rebuild()
                                                              }
                                                          })),
                .symbol("textformat", .picker(title: L("Шрифт"), options: fonts, get: { Self.ownFont ? "own" : Prefs.fontFile == Prefs.bundledFont ? "bundled" : "system" }, set: { [weak self] in self?.chooseFont($0) })),
                .symbol("globe", .picker(title: L("Язык"), options: [("system", L("Системный")), ("ru", "Русский"), ("en", "English")], get: { Prefs.language }, set: { Prefs.language = $0 })),
                .note(L("Системный — язык устройства: русский на русском iPhone, иначе английский.")),
            ]),
            FormSection([.button(title: L("Сбросить всё"), destructive: true) { [weak self] in self?.confirmReset() }]),
        ]
    }

    private static var ownFont: Bool { !(Prefs.fontFile ?? "").isEmpty && Prefs.fontFile != Prefs.bundledFont }

    private var fonts: [(value: String, title: String)] {
        var fonts: [(value: String, title: String)] = [("system", L("Системный"))]
        if Prefs.bundledFontURL != nil { fonts.append(("bundled", Prefs.bundledFontName)) }
        if Self.ownFont { fonts.append(("own", Prefs.fontName.isEmpty ? L("Свой") : Prefs.fontName)) }
        return fonts + [("import", L("Импорт TTF / OTF"))]
    }

    private func chooseFont(_ choice: String) {
        switch choice {
        case "import": FontImporter.shared.present(from: self) { [weak self] in self?.rebuild() }
        case "system", "bundled":
            Prefs.fontName = ""
            Prefs.fontFile = choice == "system" ? "" : Prefs.bundledFont
        default: break
        }
    }

    /// The background as a small circle, like the other colours'.
    private static func swatch(_ draft: LookDraft, dark: Bool) -> UIImage {
        let hexes = draft.background(dark: dark), size = CGSize(width: 28, height: 28)
        return UIGraphicsImageRenderer(size: size).image { _ in
            let frame = CGRect(origin: .zero, size: size)
            UIBezierPath(ovalIn: frame).addClip()
            if hexes.isEmpty {
                LookDraft.plain(dark: dark).setFill()
                UIRectFill(frame)
            } else {
                Wallpaper.image(hexes).draw(in: frame)
            }
            UIColor.systemGray4.setStroke()
            let edge = UIBezierPath(ovalIn: frame.insetBy(dx: 1.5, dy: 1.5))
            edge.lineWidth = 3
            edge.stroke()
        }
    }

    private func confirmReset() {
        let alert = UIAlertController(title: L("Сбросить всё?"), message: L("Цвета обеих тем, фон, плотность карточек и шрифт вернутся к исходным."), preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: L("Отмена"), style: .cancel))
        alert.addAction(UIAlertAction(title: L("Сбросить"), style: .destructive) { [weak self] _ in
            self?.draft.clear()
            Prefs.resetThemedColors()
            Prefs.resetBackgrounds()
            Prefs.cardFill = Prefs.defaultCardFill
            Prefs.amoled = true
            Prefs.fontName = ""
            Prefs.fontFile = nil
            self?.rebuild()
        })
        present(alert, animated: true)
    }
}

/// «Фон»: one to four colours by where they stand; black for the plain dark one is here too.
final class LookBackgroundViewController: LookPage {
    private weak var owner: LookPage?

    init(_ owner: LookPage) {
        self.owner = owner
        super.init(title: L("Фон"), draft: owner.draft, dark: owner.dark, width: 142)
    }

    private static func place(_ index: Int, of count: Int) -> String {
        switch count {
        case 1: return L("Цвет")
        case 2: return [L("Сверху"), L("Снизу")][index]
        case 3: return [L("Сверху слева"), L("Сверху справа"), L("Снизу")][index]
        default: return [L("Сверху слева"), L("Сверху справа"), L("Снизу слева"), L("Снизу справа")][min(index, 3)]
        }
    }

    override func rebuild() {
        super.rebuild()
        // The theme chosen here is the one shown on the way back.
        owner?.dark = dark
    }

    override func build() -> [FormSection] {
        let dark = self.dark, own = draft.background(dark: dark)
        let plain = LookDraft.plain(dark: dark).hexString
        let colors = own.isEmpty ? [plain] : own
        // The plain colour alone is no background of one's own.
        func change(_ next: [String]) { draft.setBackground(next == [plain] ? [] : next, dark: dark) }
        var rows: [FormRow] = colors.indices.map { index in
            .paint(title: Self.place(index, of: colors.count), get: { UIColor(hex: colors[index]) ?? .black },
                   set: { color in
                       var next = colors
                       next[index] = color.hexString
                       change(next)
                   },
                   reset: {
                       var next = colors
                       next[index] = plain
                       change(next)
                   })
        }
        if colors.count < Prefs.maxBackgroundColors {
            rows.append(.button(title: L("Добавить цвет"), destructive: false) { [weak self] in
                change(colors + [colors.count.isMultiple(of: 2) ? "BFBFBF" : "404040"])
                self?.rebuild()
            })
        }
        if colors.count > 1 {
            rows.append(.button(title: L("Убрать последний цвет"), destructive: false) { [weak self] in
                change(Array(colors.dropLast()))
                self?.rebuild()
            })
        }
        var sections = [FormSection(colorsTitle, rows)]
        // Only where it changes anything: the dark theme on its plain background.
        if dark, own.isEmpty {
            sections.append(FormSection(footer: L("Без AMOLED фон тёмно-серый."), [
                .symbol("moon", .toggle(title: L("Чёрный фон (AMOLED)"), get: { Prefs.amoled }, set: { Prefs.amoled = $0 })),
            ]))
        }
        if !own.isEmpty {
            sections.append(FormSection([.button(title: L("Сбросить фон"), destructive: true) { [weak self] in
                change([])
                self?.rebuild()
            }]))
        }
        return sections
    }
}
