import UIKit

/// PTLab 2.81 (the owner: «remove every old experiment and option from the Lab menu,
/// keep only the trial options not yet decided»): the lab runs as the release does; this
/// page holds only the trial layouts of the modern style. The classic style sees none of it.
final class LabHomeViewController: FormViewController {
    init() {
        super.init(title: "PTLab")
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
            (.groups, "Цельные группы"),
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
                .toggle(title: "Серверы цвета карточки", get: { Trial.cardRows }, set: { Trial.set($0, for: Trial.cardRowsKey) }),
                .toggle(title: "Кольцо трафика", get: { Trial.ring }, set: { Trial.set($0, for: Trial.ringKey) }),
                .toggle(title: "Закрытие частицами", get: { Trial.dust }, set: { Trial.set($0, for: Trial.dustKey) }),
            ]),
            FormSection(footer: "Верхняя панель: «Главная · Настройки» вместо нижних вкладок. Настройки «Цельные группы»: группы и пункты релиза одной круглой карточкой на фоне «Главной», без плиток. Серверы цвета карточки: строки открытой подписки цвета её карточки, выбранный — на акценте. Кольцо трафика: в строке сведений открытой подписки, только при лимите трафика, о котором сообщает панель (в Lab — у «Европы» и «Мира»; у «100 серверов» лимита нет, кольца нет). Закрытие частицами: серверы закрывающейся подписки рассыпаются на квадратики, ряд за рядом, по мере подхода края; выкл — затягивание в заголовок, как в приложении.", []),
            FormSection("Lab", [
                .toggle(title: "Длинный сеанс (19 ч) при подключении", get: { LabSettings.longSession }, set: { LabSettings.longSession = $0 }),
            ]),
        ]
    }
}
