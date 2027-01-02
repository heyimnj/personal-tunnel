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

    /// The colour as it would be saved, by the rules of `Prefs.themedHex`, `ownHex` and `topBarHex`: only the accent of a
    /// theme with none of its own is the other theme's.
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
        case .text, .cards: return own(dark) ?? (dark ? nil : shared)
        case .accent: return own(dark) ?? own(!dark) ?? shared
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

    /// The background's own colours; empty: the plain one. Each theme has only its own.
    func background(dark: Bool) -> [String] { backgrounds[dark] ?? Self.saved(dark: dark) }

    func setBackground(_ hexes: [String], dark: Bool) { backgrounds[dark] = hexes == Self.saved(dark: dark) ? nil : hexes }

    private static func saved(dark: Bool) -> [String] { Prefs.customBackground(dark: dark) ? Prefs.backgroundColors(dark: dark) : [] }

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
        let height = (width * LookMiniature.screen.height / LookMiniature.screen.width).rounded()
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
        for miniature in miniatures { miniature.density = density }
    }

    func refresh() {
        for miniature in miniatures { miniature.show(draft, dark: dark) }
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
    /// 5.0: the classic style has no pages for «Автовыбор» and «Сервер для каждой сети»: said as it comes on.
    private static func change(to style: InterfaceStyle) {
        let hadPlan = style == .classic && Prefs.style != .classic && !App.shared.store.plan.set.isEmpty
        let hadAuto = style == .classic && Prefs.style != .classic && Prefs.autoSelect
        Prefs.style = style
        let text = App.joined(hadAuto ? L("Автовыбор продолжит работать, но настроить его в «Классике» нельзя. Чтобы выключить его, выберите сервер вручную.") : nil,
                              hadPlan ? L("«Сервер для каждой сети» в «Классике» не действует.") : nil)
        if let text { DispatchQueue.main.async { App.shared.notice.value = text } }
    }

    init() { super.init(title: L("Внешний вид"), draft: LookDraft(), dark: Prefs.editingDark, width: 132) }

    override func build() -> [FormSection] {
        tints = ["rectangle.on.rectangle": .systemPurple, "list.bullet": .systemOrange, "photo": .systemBlue, "drop": .systemPink, "character.cursor.ibeam": .systemIndigo,
                 "menubar.rectangle": .systemTeal, "chart.bar": .systemOrange, "circle.lefthalf.filled": .systemPurple, "textformat": .systemGreen, "globe": .systemBlue]
        return [
            FormSection(L("Раскладка"), [
                .symbol("rectangle.on.rectangle", .picker(title: L("Интерфейс"), options: [("modern", L("Современный")), ("classic", L("Классика"))], get: { Prefs.style.rawValue },
                                                          set: { Self.change(to: InterfaceStyle(rawValue: $0) ?? .minimal) })),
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
