import UIKit

/// The lab's one screen: the Minimal Home with a pretend tunnel, and on top the
/// switches for what is being compared. A swipe left or right moves to the next
/// variant; «¼×» runs everything four times slower.
final class LabHomeViewController: UIViewController {
    private let tunnel = MockTunnel()
    private var style: GlyphStyle = ConnectGlyphs.style(LabSettings.variant)
    private var memo = GlyphMemo()
    private var start = GlyphMemo()

    private let variantButton = UIButton(type: .system)
    private let themeButton = UIButton(type: .system)
    private let slowButton = UIButton(type: .system)
    private let pressButton = UIButton(type: .system)
    /// 3.6.21: the analytics look under trial, and the long pretend session.
    private let analyticsButton = UIButton(type: .system)
    /// 2.58: how a subscription closes (`CloseLook`).
    private let closeButton = UIButton(type: .system)
    private let note = UILabel()
    private let button = LabPowerButton()
    private let canvas = GlyphCanvas()
    /// «1 · Туннель (как в 3.6.12)»: the app's own glyph.
    private let shipped = TunnelGlyphView()
    private let status = UILabel()
    private let capsule = LabCapsule()
    private let hint = UILabel()

    private var link: CADisplayLink?
    private var clock: Double = 0
    private var lastTick: CFTimeInterval = 0
    private var speed: Double = 1

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        overrideUserInterfaceStyle = LabSettings.theme.style

        variantButton.showsMenuAsPrimaryAction = true
        variantButton.titleLabel?.font = .systemFont(ofSize: 15, weight: .semibold)
        variantButton.contentHorizontalAlignment = .leading
        themeButton.addAction(UIAction { [weak self] _ in self?.nextTheme() }, for: .touchUpInside)
        slowButton.addAction(UIAction { [weak self] _ in self?.toggleSlow() }, for: .touchUpInside)
        for item in [themeButton, slowButton] {
            item.titleLabel?.font = .systemFont(ofSize: 15, weight: .medium)
        }
        note.font = .systemFont(ofSize: 13)
        note.textColor = .secondaryLabel
        note.numberOfLines = 0

        status.font = .preferredFont(forTextStyle: .headline)
        status.textColor = .secondaryLabel
        status.textAlignment = .center

        hint.font = .systemFont(ofSize: 12)
        hint.textColor = .tertiaryLabel
        hint.textAlignment = .center
        hint.numberOfLines = 0
        hint.text = "PTLab — только для сравнения вариантов, без VPN.\nСвайп влево/вправо — следующий вариант."

        button.addSubview(canvas)
        button.addSubview(shipped)
        shipped.translatesAutoresizingMaskIntoConstraints = false
        button.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            self.tunnel.tap(at: self.clock)
        }, for: .touchUpInside)

        pressButton.showsMenuAsPrimaryAction = true
        pressButton.contentHorizontalAlignment = .leading
        analyticsButton.showsMenuAsPrimaryAction = true
        analyticsButton.contentHorizontalAlignment = .leading
        closeButton.showsMenuAsPrimaryAction = true
        closeButton.contentHorizontalAlignment = .leading

        for item in [variantButton, themeButton, slowButton, note, pressButton, analyticsButton, closeButton, button, status, capsule, hint] as [UIView] {
            item.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(item)
        }
        canvas.translatesAutoresizingMaskIntoConstraints = false
        let guide = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            variantButton.topAnchor.constraint(equalTo: guide.topAnchor, constant: 8),
            variantButton.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 20),
            variantButton.trailingAnchor.constraint(lessThanOrEqualTo: themeButton.leadingAnchor, constant: -12),
            slowButton.centerYAnchor.constraint(equalTo: variantButton.centerYAnchor),
            slowButton.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20),
            themeButton.centerYAnchor.constraint(equalTo: variantButton.centerYAnchor),
            themeButton.trailingAnchor.constraint(equalTo: slowButton.leadingAnchor, constant: -16),
            note.topAnchor.constraint(equalTo: variantButton.bottomAnchor, constant: 4),
            note.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 20),
            note.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20),
            pressButton.topAnchor.constraint(equalTo: note.bottomAnchor, constant: 12),
            pressButton.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 17),
            pressButton.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -20),
            analyticsButton.topAnchor.constraint(equalTo: pressButton.bottomAnchor, constant: 12),
            analyticsButton.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 17),
            analyticsButton.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -20),
            closeButton.topAnchor.constraint(equalTo: analyticsButton.bottomAnchor, constant: 12),
            closeButton.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 17),
            closeButton.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -20),

            button.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            button.centerYAnchor.constraint(equalTo: guide.centerYAnchor, constant: -60),
            button.widthAnchor.constraint(equalToConstant: 140),
            button.heightAnchor.constraint(equalToConstant: 140),
            canvas.centerXAnchor.constraint(equalTo: button.centerXAnchor),
            canvas.centerYAnchor.constraint(equalTo: button.centerYAnchor),
            // 100 box units: the ring's radius 22 is the app's 18.5 pt.
            canvas.widthAnchor.constraint(equalToConstant: 84),
            canvas.heightAnchor.constraint(equalToConstant: 84),
            shipped.centerXAnchor.constraint(equalTo: button.centerXAnchor),
            shipped.centerYAnchor.constraint(equalTo: button.centerYAnchor),
            shipped.widthAnchor.constraint(equalToConstant: 84),
            shipped.heightAnchor.constraint(equalToConstant: 84),
            status.topAnchor.constraint(equalTo: button.bottomAnchor, constant: 20),
            status.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            capsule.topAnchor.constraint(equalTo: status.bottomAnchor, constant: 64),
            capsule.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            capsule.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            capsule.heightAnchor.constraint(equalToConstant: 58),
            hint.bottomAnchor.constraint(equalTo: guide.bottomAnchor, constant: -16),
            hint.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 20),
            hint.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20),
        ])

        for direction in [UISwipeGestureRecognizer.Direction.left, .right] {
            let swipe = UISwipeGestureRecognizer(target: self, action: #selector(swiped(_:)))
            swipe.direction = direction
            view.addGestureRecognizer(swipe)
        }

        tunnel.onChange = { [weak self] phase in self?.phaseChanged(phase) }
        phaseChanged(.off)
        showVariant()
        showPress()
        showAnalytics()
        showClose()
        showTheme()
        showSlow()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard link == nil else { return }
        let link = CADisplayLink(target: LabTicker(self), selector: #selector(LabTicker.tick(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        self.link = link
        lastTick = CACurrentMediaTime()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        link?.invalidate()
        link = nil
    }

    fileprivate func tick() {
        let now = CACurrentMediaTime()
        clock += min(now - lastTick, 0.05) * speed
        lastTick = now
        tunnel.tick(at: clock)
        let elapsed = clock - tunnel.started
        let frame = style.frame(tunnel.phase, elapsed, start: start, memo: &memo, traits: traitCollection)
        canvas.render(frame)
    }

    private func phaseChanged(_ phase: MockTunnel.Phase) {
        start = memo
        let look: TunnelGlyphView.Look
        switch phase {
        case .off: look = .off
        case .connecting: look = .connecting
        case .on: look = .on
        case .disconnecting: look = .stopping
        }
        shipped.show(look, animated: view.window != nil)
        switch phase {
        case .off: status.text = "Не подключено"
        case .connecting: status.text = "Подключение…"
        case .on: status.text = "Подключено"
        case .disconnecting: status.text = "Отключение…"
        }
        capsule.delay = phase == .on ? "237 ms" : nil
    }

    // MARK: Switches

    private func showVariant() {
        var title = AttributedString(style.title + "  ▾")
        title.font = .systemFont(ofSize: 15, weight: .semibold)
        var config = UIButton.Configuration.plain()
        config.attributedTitle = title
        config.contentInsets = .zero
        variantButton.configuration = config
        note.text = style.note
        let own = style.id == ShippedTunnel.identifier
        shipped.isHidden = !own
        canvas.isHidden = own
        let actions = ConnectGlyphs.all.map { item in
            UIAction(title: item.title, subtitle: item.note, state: item.id == style.id ? .on : .off) { [weak self] _ in self?.choose(item) }
        }
        variantButton.menu = UIMenu(title: "Иконка кнопки подключения", children: actions)
    }

    private func choose(_ next: GlyphStyle) {
        style = next
        LabSettings.variant = next.id
        memo = GlyphMemo()
        start = GlyphMemo()
        tunnel.reset(at: clock)
        showVariant()
    }

    @objc private func swiped(_ gesture: UISwipeGestureRecognizer) {
        let all = ConnectGlyphs.all
        guard let index = all.firstIndex(where: { $0.id == style.id }) else { return }
        let step = gesture.direction == .left ? 1 : -1
        choose(all[(index + step + all.count) % all.count])
    }

    private func showPress() {
        let current = LabSettings.press
        var title = AttributedString("Отклик: " + current.title + "  ▾")
        title.font = .systemFont(ofSize: 15, weight: .semibold)
        var config = UIButton.Configuration.plain()
        config.attributedTitle = title
        config.subtitle = current.note
        config.titleLineBreakMode = .byWordWrapping
        // 2.8: a little room at the leading edge (the first letter was cut).
        config.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 3, bottom: 0, trailing: 0)
        config.titlePadding = 3
        pressButton.configuration = config
        pressButton.menu = UIMenu(title: "Отклик нажатия на кнопках Главной", children: PressStyle.allCases.map { item in
            UIAction(title: item.title, subtitle: item.note, state: item == current ? .on : .off) { [weak self] _ in
                LabSettings.press = item
                self?.showPress()
            }
        })
        button.style = current
        capsule.style = current
    }

    private func showClose() {
        let current = CloseLook.current
        func name(_ look: CloseLook) -> String {
            switch look {
            case .live: return "как в 3.10.9"
            case .slide: return "снимок"
            case .fold: return "гармошка"
            case .wave: return "волна снизу вверх"
            case .stack: return "стопка карточек"
            case .suck: return "затягивание в заголовок"
            case .blur: return "растворение с размытием"
            case .lead: return "снимок с опережением"
            }
        }
        func note(_ look: CloseLook) -> String {
            switch look {
            case .live: return "Сами строки уезжают под заголовок, как в приложении"
            case .slide: return "Строки сразу заменяются картинкой; она уезжает вверх под заголовок, нижние подписки подтягиваются"
            case .fold: return "Картинка строк сжимается к заголовку, как гармошка, и бледнеет"
            case .wave: return "Серверы уходят по одному снизу вверх: уменьшаются, гаснут и чуть поднимаются, как раз когда до них доходит край"
            case .stack: return "Серверы съезжают под заголовок в стопку (видны 2–3 краешка), в конце стопка тает"
            case .suck: return "Серверы уменьшаются и стягиваются к стрелке заголовка"
            case .blur: return "Серверы остаются на месте поверх списка: размываются в два шага, чуть увеличиваются, поднимаются и гаснут (0,9 с)"
            case .lead: return "Как «снимок», но картинка уезжает быстрее края, а край догоняет её"
            }
        }
        var title = AttributedString("Закрытие подписки: " + name(current) + "  ▾")
        title.font = .systemFont(ofSize: 15, weight: .semibold)
        var config = UIButton.Configuration.plain()
        config.attributedTitle = title
        config.subtitle = note(current) + ". Смахните это окно и закройте подписку на «Серверах». Частицы между Главной и Аналитикой: " + (PageParticles.enabled ? "включены" : "выключены") + " (в этом же меню)"
        config.titleLineBreakMode = .byWordWrapping
        config.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 3, bottom: 0, trailing: 0)
        config.titlePadding = 3
        closeButton.configuration = config
        let looks = [CloseLook.suck, .wave, .blur, .slide, .lead, .stack, .fold, .live].map { look in
            UIAction(title: name(look).prefix(1).uppercased() + name(look).dropFirst(), subtitle: note(look), state: look == current ? .on : .off) { [weak self] _ in
                UserDefaults.standard.set(look.rawValue, forKey: CloseLook.key)
                self?.showClose()
            }
        }
        // 2.60 (the owner): the pages fall apart into particles going Home ↔ analytics.
        let particles = UIAction(title: "Частицы: Главная ↔ Аналитика", subtitle: "Кнопки рассыпаются на частицы и улетают, другая страница собирается из частиц",
                                 state: PageParticles.enabled ? .on : .off) { [weak self] _ in
            UserDefaults.standard.set(!PageParticles.enabled, forKey: PageParticles.key)
            self?.showClose()
        }
        // 2.61 (the owner): the settings icon's animation on a tap in the tab bar.
        let gears: [(FlatTabBar.GearLook, String, String)] = [
            (.shipped, "Как в 3.11.1 (было)", "Шестерёнка — пол-оборота, ключи звенят, как будильник"),
            (.windUp, "Завод пружины (как в 3.11.2)", "Шестерёнка чуть отходит назад и раскручивается на полтора оборота с пружиной; ключи упираются"),
            (.jump, "Прыжок", "Значок приседает, подпрыгивает, шестерёнка делает оборот в воздухе, приземление с отскоком"),
            (.tighten, "Затягивание гайки", "Ключи дважды поворачиваются вокруг шестерёнки, как будто затягивают её; шестерёнка доворачивается"),
        ]
        let gearActions = gears.map { look, title, note in
            UIAction(title: title, subtitle: note, state: FlatTabBar.gearLook == look ? .on : .off) { [weak self] _ in
                UserDefaults.standard.set(look.rawValue, forKey: FlatTabBar.gearLookKey)
                self?.showClose()
            }
        }
        let gearMenu = UIMenu(title: "Значок настроек при нажатии", subtitle: gears.first { $0.0 == FlatTabBar.gearLook }?.1, children: gearActions)
        // 2.64 (the owner): the connection mark going down, instead of the yellow.
        let stops: [(TunnelGlyph.StopLook, String, String)] = [
            (.drain, "1 · Зелёный утекает", "Зелёный убегает вверх по знаку к вершине, за ним остаётся обычный цвет"),
            (.erase, "2 · Стирание и росчерк", "Зелёный стирается вдоль линии, следом по тому же пути прорисовывается обычный знак"),
            (.dashes, "4 · Пунктир", "Линия рассыпается на штрихи, промежутки растут, штрихи гаснут, на их месте прорисовывается обычный знак"),
            (.exhale, "3 · Выдох", "Знак чуть сжимается и с пружинкой раскрывается, цвет плавно уходит в серый"),
            (.shipped, "Как в 3.11 (жёлтый)", "Жёлтая полоса бежит по знаку, палочка жёлтая"),
        ]
        let stopActions = stops.map { look, title, note in
            UIAction(title: title, subtitle: note, state: TunnelGlyph.stopLook == look ? .on : .off) { [weak self] _ in
                UserDefaults.standard.set(look.rawValue, forKey: TunnelGlyph.stopLookKey)
                self?.showClose()
            }
        }
        let stopMenu = UIMenu(title: "Иконка подключения при отключении", subtitle: stops.first { $0.0 == TunnelGlyph.stopLook }?.1, children: stopActions)
        // 2.67 (the owner): our own back swipe, no dimming (after a restart of PTLab).
        let back = UIAction(title: "Свой жест «назад»", subtitle: "Только возврат на главную аналитики (например, из журнала): без затемнения, свайп вправо с любого места. Включение и выключение — после перезапуска PTLab",
                            state: BackSwipe.enabled ? .on : .off) { [weak self] _ in
            UserDefaults.standard.set(!BackSwipe.enabled, forKey: BackSwipe.key)
            self?.showClose()
        }
        // 2.69 (the owner: 5 and 8 of the mock-ups, and both).
        let plates: [(ConnectDecor.Look, String, String)] = [
            (.both, "5 + 8 · Вода и блик", "Пока подключается — блик бежит по контуру и плашка наполняется водой; подключено — полна, контур зелёный"),
            (.liquid, "5 · Жидкость", "Плашка наполняется бледно-зелёной водой; отключение — вода уходит вниз"),
            (.rim, "8 · Блик по контуру", "По контуру бежит блик; подключено — контур зелёный"),
            (.plain, "Как в 3.12", "Плашка не меняется"),
        ]
        let plateActions = plates.map { look, title, note in
            UIAction(title: title, subtitle: note, state: ConnectDecor.look == look ? .on : .off) { [weak self] _ in
                UserDefaults.standard.set(look.rawValue, forKey: ConnectDecor.key)
                self?.showClose()
            }
        }
        let plateMenu = UIMenu(title: "Плашка кнопки подключения", subtitle: plates.first { $0.0 == ConnectDecor.look }?.1, children: plateActions)
        // 2.75 (the owner: green water may not go with a red background).
        let waters: [(ConnectDecor.Water, String, String)] = [
            (.accentThenGreen, "1 · Акцент → зелёный", "Пока подключается — акцентного цвета, подключено — перетекает в зелёный"),
            (.accent, "2 · Всегда акцент", "Акцентного цвета и после подключения"),
            (.muted, "3 · Приглушённый зелёный", "Зелёный пополам с серым — тише на цветном фоне"),
            (.green, "4 · Зелёный, как в 3.13", "Как в приложении"),
            (.grey, "5 · Серый", "Нейтральный — сочетается с любым фоном"),
        ]
        let waterMenu = UIMenu(title: "Цвет воды в кнопке", subtitle: waters.first { $0.0 == ConnectDecor.water }?.1, children: waters.map { water, title, note in
            UIAction(title: title, subtitle: note, state: ConnectDecor.water == water ? .on : .off) { [weak self] _ in
                UserDefaults.standard.set(water.rawValue, forKey: ConnectDecor.waterKey)
                self?.showClose()
            }
        })
        // 2.70 (the owner chose «В. Плитки»).
        let tiles = UIAction(title: "Плитки в настройках", subtitle: "Подключение, Правила, DNS, Реклама и Подписки — плитками со значением; остальное списком",
                             state: MinimalSettingsViewController.tiles ? .on : .off) { [weak self] _ in
            UserDefaults.standard.set(!MinimalSettingsViewController.tiles, forKey: MinimalSettingsViewController.tilesKey)
            self?.showClose()
        }
        // 2.72 (the owner: 1 and 4 of the mock-ups, and the rest as chips or not).
        let tileLooks: [(SettingsLook, String, String)] = [
            (.glass, "1 · Стекло, как Главная", "Обои Главной; плитки и строки — прозрачные плашки с контуром"),
            (.outline, "4 · Контурный", "Почти белый фон; плитки только с контуром, значок в бледном кружке"),
            // 2.73 (the owner: «more variants»).
            (.solid, "5 · Сплошной", "Карточки цвета фона карточек, значок на квадрате акцента; остальное — мини-плитки по три"),
            (.dashboard, "6 · Панель", "Сначала значение крупно, имя мелко сверху, точка состояния; остальное — таблетками"),
            (.accent, "8 · Акцентный", "Плитки подкрашены акцентом, значки акцентом; остальное — тихий список с линиями"),
            // 2.74 (the owner chose А, В, Е of the new mock-ups).
            (.list, "А · Ровный список", "Без плиток: три раздела (сеть, данные, приложение), значение справа серым"),
            (.summary, "В · Сводка и список", "Сверху тихая карточка «имя ···· значение», ниже обычный список"),
            (.sections, "Е · Разделы вкладками", "Переключатель «Сеть · Данные · Приложение», под ним только пункты раздела"),
            // 2.75 (the owner chose 1–5 of the forms' mock-ups).
            (.glyphs, "Ф1 · Знаки без плашек", "Карточки форм; серые знаки без квадратов, значение справа"),
            (.twoLine, "Ф2 · Две строки", "Под названием серым — что выбрано внутри; без стрелок"),
            (.hero, "Ф3 · Шапка-сводка", "Сверху карточка: подписка, что включено, таблетки; ниже группы"),
            (.groupHead, "Ф4 · Заголовок внутри группы", "Имя группы — первая строка карточки с одним квадратом; у строк значков нет"),
            (.pills, "Ф5 · Состояние таблеткой", "У Kill switch и рекламы — квадрат и таблетка «вкл/выкл»; у остальных серый знак"),
        ]
        let tileActions = tileLooks.map { look, title, note in
            UIAction(title: title, subtitle: note, state: SettingsLook.current == look ? .on : .off) { [weak self] _ in
                UserDefaults.standard.set(look.rawValue, forKey: SettingsLook.key)
                Prefs.appearanceChanged.fire()
                self?.showClose()
            }
        }
        let chips = UIAction(title: "Нижние пункты — таблетками", subtitle: "Как в варианте 3: в несколько строк, а не списком",
                             state: SettingsLook.chips ? .on : .off) { [weak self] _ in
            UserDefaults.standard.set(!SettingsLook.chips, forKey: SettingsLook.chipsKey)
            Prefs.appearanceChanged.fire()
            self?.showClose()
        }
        let tilesMenu = UIMenu(title: "Стиль плиток в настройках", subtitle: tileLooks.first { $0.0 == SettingsLook.current }?.1, children: tileActions + [chips])
        // 2.78 (the owner, 12.12): trial layouts; 2.79 — what the owner kept of them.
        let bars: [(Trial.Bar, String, String)] = [
            (.off, "Выкл — нижние вкладки", "Как в приложении"),
            (.pill, "а · Капсула", "Круглая контурная капсула под часами, текущее слово акцентом на круглой подложке"),
            (.underline, "б · Подчёркивание", "Слова в мягкой круглой капсуле, круглая линия акцента под текущим едет за свайпом"),
        ]
        let barMenu = UIMenu(title: "Верхняя панель: Главная · Настройки", subtitle: bars.first { $0.0 == Trial.bar }?.1, children: bars.map { value, name, note in
            UIAction(title: name, subtitle: note, state: Trial.bar == value ? .on : .off) { [weak self] _ in
                Trial.set(value.rawValue, for: Trial.barKey)
                self?.showClose()
            }
        })
        let cardRows = UIAction(title: "Серверы цвета карточки подписки", subtitle: "В открытой подписке строки того же цвета, что и её карточка; выбранный сервер — на акценте",
                                state: Trial.cardRows ? .on : .off) { [weak self] _ in
            Trial.set(!Trial.cardRows, for: Trial.cardRowsKey)
            self?.showClose()
        }
        let settingsLooks: [(Trial.Settings, String, String)] = [
            (.off, "Выкл — как сейчас", "Что выбрано в «Стиле плиток»"),
            (.tiles, "а · Плитки со значениями", "Четыре круглые плитки (Тема, Язык, Подписки, Kill switch), ниже строки приложения; версия — своей строкой в середине"),
            (.sections, "б · Общие · Сеть · Данные", "Версия сверху, переключатель разделов, строки приложения со значениями; в «Сети» — Подключение, Маршрутизация, Пинг"),
        ]
        let settingsMenu = UIMenu(title: "Настройки", subtitle: settingsLooks.first { $0.0 == Trial.settings }?.1, children: settingsLooks.map { value, name, note in
            UIAction(title: name, subtitle: note, state: Trial.settings == value ? .on : .off) { [weak self] _ in
                Trial.set(value.rawValue, for: Trial.settingsKey)
                self?.showClose()
            }
        })
        let ring = UIAction(title: "Кольцо трафика у подписки", subtitle: "Слева в шапке каждой подписки: доля израсходованного лимита. Без лимита — пустое кольцо со знаком ∞; если панель не сообщает трафик — пустое кольцо",
                            state: Trial.ring ? .on : .off) { [weak self] _ in
            Trial.set(!Trial.ring, for: Trial.ringKey)
            self?.showClose()
        }
        let trial = UIMenu(title: "Пробные раскладки (12.12)", subtitle: "Что осталось после 2.78; Классика не меняется", children: [barMenu, settingsMenu, cardRows, ring])
        closeButton.menu = UIMenu(title: "Закрытие подписки", children: looks + [UIMenu(title: "", options: .displayInline, children: [trial, tiles, tilesMenu, plateMenu, waterMenu, stopMenu, back, particles, gearMenu])])
    }

    private func showAnalytics() {
        let current = AnalyticsLook.style
        func name(_ style: AnalyticsLook.Style) -> String {
            switch style {
            case .shipped: return "как в 3.6.21"
            case .unified: return "от акцента, мало графиков (2.8)"
            case .calm: return "монохром + акцент, по часам"
            }
        }
        func note(_ style: AnalyticsLook.Style) -> String {
            switch style {
            case .shipped: return "Как в приложении сейчас"
            case .unified: return "Графики только у маршрутов и задержки, в оттенках акцента; остальное цифрами"
            case .calm: return "Раскладка как сейчас. Столбики по часам — акцент, полупрозрачные; «сейчас»: загрузка — серая, отдача — полупрозрачная пунктиром. Ниже — цвета 3.6.21: кольцо трафика и задержка на 18 % прозрачнее, маршруты и соединения — на 40 %"
            }
        }
        var title = AttributedString("Аналитика: " + name(current) + "  ▾")
        title.font = .systemFont(ofSize: 15, weight: .semibold)
        var config = UIButton.Configuration.plain()
        config.attributedTitle = title
        config.subtitle = note(current) + (AnalyticsLook.nowFirst && current != .unified ? ". «Сейчас» сверху" : "") + ". Смахните это окно вниз, подключитесь и перелистните на аналитику"
        config.titleLineBreakMode = .byWordWrapping
        // 2.8: a little room at the leading edge (the first letter was cut).
        config.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 3, bottom: 0, trailing: 0)
        config.titlePadding = 3
        analyticsButton.configuration = config
        let looks = [AnalyticsLook.Style.calm, .unified, .shipped].map { style in
            UIAction(title: name(style).prefix(1).uppercased() + name(style).dropFirst(), subtitle: note(style), state: style == current ? .on : .off) { [weak self] _ in
                UserDefaults.standard.set(style.rawValue, forKey: AnalyticsLook.key)
                // The app's interface is built again with the chosen look.
                Prefs.appearanceChanged.fire()
                self?.showAnalytics()
            }
        }
        let long = UIAction(title: "Длинный сеанс (19 ч) при подключении", state: LabSettings.longSession ? .on : .off) { [weak self] _ in
            LabSettings.longSession.toggle()
            self?.showAnalytics()
        }
        // 2.9 (the owner): a variation of its own — the two graphs of the top card swapped.
        let nowFirst = UIAction(title: "«Сейчас» сверху, «Трафик по времени» под ним",
                                subtitle: "Для «как в 3.6.21» и «монохром + акцент»",
                                state: AnalyticsLook.nowFirst ? .on : .off) { [weak self] _ in
            UserDefaults.standard.set(!AnalyticsLook.nowFirst, forKey: AnalyticsLook.nowFirstKey)
            Prefs.appearanceChanged.fire()
            self?.showAnalytics()
        }
        // 2.19 (the owner): how «Трафик по времени» spans the session.
        let scales: [(AnalyticsLook.TimelineScale, String, String)] = [
            (.growing, "По времени: масштаб растёт", "Столбик 1 → 2 → 5 → 15 → 30 мин → 1 ч по длине сеанса, карточка заполнена сразу"),
            (.day, "По времени: последние сутки", "24 столбика по часу, «сейчас» справа, часы до подключения пустые"),
            (.hourly, "По времени: как в 3.6.22", "Столбик на час с начала сеанса"),
        ]
        let scaleActions = scales.map { scale, title, note in
            UIAction(title: title, subtitle: note, state: AnalyticsLook.timelineScale == scale ? .on : .off) { [weak self] _ in
                UserDefaults.standard.set(scale.rawValue, forKey: AnalyticsLook.timelineScaleKey)
                Prefs.appearanceChanged.fire()
                self?.showAnalytics()
            }
        }
        analyticsButton.menu = UIMenu(title: "Вид аналитики", children: [
            UIMenu(options: .displayInline, children: looks),
            UIMenu(options: .displayInline, children: [nowFirst]),
            UIMenu(options: .displayInline, children: scaleActions),
            UIMenu(title: "Длинный сеанс — со следующего подключения", options: .displayInline, children: [long]),
        ])
    }

    private func nextTheme() {
        let all = LabSettings.Theme.allCases
        let next = all[(LabSettings.theme.rawValue + 1) % all.count]
        LabSettings.theme = next
        // 2.0: the screen's own theme; the app's window keeps the app's.
        overrideUserInterfaceStyle = next.style
        showTheme()
    }

    private func showTheme() {
        themeButton.setTitle(LabSettings.theme.title, for: .normal)
    }

    private func toggleSlow() {
        speed = speed == 1 ? 0.25 : 1
        shipped.timeScale = CGFloat(speed)
        showSlow()
    }

    private func showSlow() {
        slowButton.setTitle(speed == 1 ? "1×" : "¼×", for: .normal)
    }
}

/// Holds the controller weakly for the display link (which retains its target).
private final class LabTicker: NSObject {
    weak var owner: LabHomeViewController?
    init(_ owner: LabHomeViewController) { self.owner = owner }

    @objc func tick(_ link: CADisplayLink) {
        guard let owner else { link.invalidate(); return }
        owner.tick()
    }
}

/// The big round button as in 3.6: raised, lighter at the top, a fine edge and a
/// soft shadow; it sinks a little under the finger.
final class LabPowerButton: LabTapControl {
    private let face = CAGradientLayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        layer.shadowOffset = CGSize(width: 0, height: 10)
        layer.shadowRadius = 18
        face.borderWidth = 1 / UIScreen.main.scale
        layer.addSublayer(face)
        restyle()
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        face.frame = bounds
        face.cornerRadius = bounds.width / 2
        layer.shadowPath = UIBezierPath(ovalIn: bounds).cgPath
    }

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        restyle()
    }

    private func restyle() {
        let dark = traitCollection.userInterfaceStyle == .dark
        face.colors = dark
            ? [UIColor(white: 0.17, alpha: 1).cgColor, UIColor(white: 0.115, alpha: 1).cgColor]
            : [UIColor.white.cgColor, UIColor(white: 0.945, alpha: 1).cgColor]
        face.borderColor = dark ? UIColor(white: 1, alpha: 0.09).cgColor : UIColor(white: 0, alpha: 0.12).cgColor
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = dark ? 0.6 : 0.12
    }

}

/// The server capsule: flag, name, delay when connected, a chevron up.
final class LabCapsule: LabTapControl {
    private let face = CAGradientLayer()
    private let flag = UILabel()
    private let name = UILabel()
    private let delayLabel = UILabel()
    private let chevron = UIImageView(image: UIImage(systemName: "chevron.up", withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold)))

    var delay: String? {
        didSet { delayLabel.text = delay }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        face.borderWidth = 1 / UIScreen.main.scale
        layer.addSublayer(face)
        flag.text = "🇺🇸"
        flag.font = .systemFont(ofSize: 21)
        name.text = "USA"
        name.font = .systemFont(ofSize: 17, weight: .medium)
        delayLabel.font = .monospacedDigitSystemFont(ofSize: 15, weight: .regular)
        delayLabel.textColor = .secondaryLabel
        chevron.tintColor = .tertiaryLabel
        let row = UIStackView(arrangedSubviews: [flag, name, UIView(), delayLabel, chevron])
        row.axis = .horizontal
        row.alignment = .center
        row.spacing = 10
        row.translatesAutoresizingMaskIntoConstraints = false
        row.isUserInteractionEnabled = false
        addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 20),
            row.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -20),
            row.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        restyle()
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        face.frame = bounds
        face.cornerRadius = bounds.height / 2
    }

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        restyle()
    }

    private func restyle() {
        let dark = traitCollection.userInterfaceStyle == .dark
        face.colors = dark
            ? [UIColor(white: 0.16, alpha: 1).cgColor, UIColor(white: 0.12, alpha: 1).cgColor]
            : [UIColor.white.cgColor, UIColor(white: 0.955, alpha: 1).cgColor]
        face.borderColor = dark ? UIColor(white: 1, alpha: 0.09).cgColor : UIColor(white: 0, alpha: 0.12).cgColor
    }
}
