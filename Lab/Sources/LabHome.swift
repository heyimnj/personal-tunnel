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
        // PTLab 3.22 (the owner: «remove the settings already decided»): the top bar (underline),
        // the settings (5), the server panel (strip), servers in the card's colour, the closing
        // spring (а) and the rows and info (А) are fixed; only the inner pages are on trial.
        let inner: [(Trial.Inner, String)] = [
            (.cards, "1 · Подписанные карточки"),
            (.compact, "2 · Компактный"),
            (.big, "3 · Крупные карточки"),
            (.dock, "4 · Действия снизу"),
        ]
        return [
            FormSection("Пробные раскладки", footer: "Страницы настроек изнутри и правка: «Управление подписками», «Порядок серверов», «Изменить» у подписки, правка сервера, «Подключение», «Внешний вид», «Правила». 1 — подпись группы над карточкой, у подписки свои кнопки в карточке; 2 — подписка одной строкой со сводкой, её действия на своей странице, выбор из трёх — сегментами, у полей подпись над значением; 3 — крупные карточки, значок и название группы внутри карточки, действия капсулами; 4 — главные действия в стеклянной панели внизу, редкие группы свёрнуты в «Ещё».", [
                .menu(title: "Страницы изнутри", value: { inner.first { $0.0 == Trial.inner }?.1 ?? "" }, menu: { _ in
                    UIMenu(children: inner.map { value, name in
                        UIAction(title: name, state: Trial.inner == value ? .on : .off) { [weak self] _ in
                            Trial.set(value.rawValue, for: Trial.innerKey)
                            self?.rebuild()
                        }
                    })
                }),
            ]),
            FormSection("Lab", [
                .toggle(title: "Длинный сеанс (19 ч) при подключении", get: { LabSettings.longSession }, set: { LabSettings.longSession = $0 }),
            ]),
        ]
    }
}
