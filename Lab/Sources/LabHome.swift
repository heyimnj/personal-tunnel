import UIKit

/// PTLab 2.81 (the owner: «remove every old experiment and option from the Lab menu,
/// keep only the trial options not yet decided»): the lab runs as the release does; this
/// page holds only the trial layouts of the modern style. The classic style sees none of it.
final class LabHomeViewController: FormViewController {
    init() {
        super.init(title: "PTLab")
        arranges = false
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.rightBarButtonItem = UIBarButtonItem(systemItem: .close, primaryAction: UIAction { [weak self] _ in
            self?.dismiss(animated: true)
        })
    }

    override func build() -> [FormSection] {
        let bars: [(Trial.Bar, String)] = [
            (.off, "Выкл — нижние вкладки"),
            (.pill, "Капсула"),
            (.underline, "Подчёркивание"),
        ]
        let settings: [(Trial.Settings, String)] = [
            (.off, "Выкл — как в приложении"),
            (.icons, "2 · Цветные значки"),
            (.mosaic, "3 · Мозаика"),
            (.switches, "4 · С переключателями"),
            (.labelled, "5 · Подписанные"),
        ]
        let servers: [(Trial.Servers, String)] = [
            (.off, "Выкл — как в приложении"),
            (.strip, "1 · Полоска трафика"),
            (.tinted, "4 · Цвет подписки"),
        ]
        let forms: [(Trial.Forms, String)] = [
            (.off, "Выкл — как в приложении"),
            (.cards, "А · Подписанные карточки"),
            (.single, "Б · Пункт — карточка"),
            (.summary, "В · Сводка сверху"),
        ]
        return [
            FormSection("Пробные раскладки", footer: "Только для стиля «Минималистичный». Изменение сразу перестраивает интерфейс.", [
                .menu(title: "Верхняя панель", value: { bars.first { $0.0 == Trial.bar }?.1 ?? "" }, menu: { _ in
                    UIMenu(children: bars.map { value, name in
                        UIAction(title: name, state: Trial.bar == value ? .on : .off) { [weak self] _ in
                            Trial.set(value.rawValue, for: Trial.barKey)
                            self?.rebuild()
                        }
                    })
                }),
                .menu(title: "Настройки", value: { settings.first { $0.0 == Trial.settings }?.1 ?? "" }, menu: { _ in
                    UIMenu(children: settings.map { value, name in
                        UIAction(title: name, state: Trial.settings == value ? .on : .off) { [weak self] _ in
                            Trial.set(value.rawValue, for: Trial.settingsKey)
                            self?.rebuild()
                        }
                    })
                }),
                .menu(title: "Панель серверов", value: { servers.first { $0.0 == Trial.servers }?.1 ?? "" }, menu: { _ in
                    UIMenu(children: servers.map { value, name in
                        UIAction(title: name, state: Trial.servers == value ? .on : .off) { [weak self] _ in
                            Trial.set(value.rawValue, for: Trial.serversKey)
                            self?.rebuild()
                        }
                    })
                }),
                .menu(title: "Пункты и сведения", value: { forms.first { $0.0 == Trial.forms }?.1 ?? "" }, menu: { _ in
                    UIMenu(children: forms.map { value, name in
                        UIAction(title: name, state: Trial.forms == value ? .on : .off) { [weak self] _ in
                            Trial.set(value.rawValue, for: Trial.formsKey)
                            self?.rebuild()
                        }
                    })
                }),
                .toggle(title: "Серверы цвета карточки", get: { Trial.cardRows }, set: { Trial.set($0, for: Trial.cardRowsKey) }),
                .menu(title: "Пружина закрытия", value: { Trial.closeSpring.title }, menu: { _ in
                    UIMenu(children: Trial.CloseSpring.allCases.map { value in
                        UIAction(title: value.title, state: Trial.closeSpring == value ? .on : .off) { [weak self] _ in
                            UserDefaults.standard.set(value.rawValue, forKey: Trial.closeSpringKey)
                            self?.rebuild()
                        }
                    })
                }),
            ]),
            FormSection(footer: "Верхняя панель: «Главная · Настройки» вместо нижних вкладок. Настройки — макеты 2–5: группа одной капсулой; 2 — цветные круглые значки, значение под названием; 3 — пункты ячейками одной формы; 4 — тема и блокировка рекламы прямо в капсулах; 5 — название группы внутри капсулы. Панель серверов: 1 — у закрытой подписки число серверов, лучший пинг, цветная кромка и полоска трафика; 4 — у каждой подписки свой мягкий цвет карточки, число серверов цифрой, выбранный сервер залит этим цветом. Серверы цвета карточки: строки открытой подписки цвета её карточки, выбранный — на акценте. Пункты и сведения (страницы настроек, сведения о подписке и о сервере): А (выбран владельцем) — у каждого пункта свой цветной значок, пояснение по «?», сведения сервера — как в Б; Б — каждый пункт своей карточкой с пояснением под ним, сведения — большой карточкой и кнопками-капсулами; В — переключатели страницы капсулами сверху, пояснения под пунктами, сведения — плитками. Пружина закрытия: а — медленнее (0,47 с), приземляется с небольшим отскоком списка ниже; б — так же, без отскока; в — медленно и долго (0,7 с), едва заметное приземление; г — быстрее (0,44 с), заметный упругий отскок.", []),
            FormSection("Lab", [
                .toggle(title: "Длинный сеанс (19 ч) при подключении", get: { LabSettings.longSession }, set: { LabSettings.longSession = $0 }),
            ]),
        ]
    }
}
