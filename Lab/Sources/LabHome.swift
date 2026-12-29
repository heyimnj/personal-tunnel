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
        veilTop()
        navigationItem.rightBarButtonItem = UIBarButtonItem(systemItem: .close, primaryAction: UIAction { [weak self] _ in
            self?.dismiss(animated: true)
        })
    }

    override func build() -> [FormSection] {
        // PTLab 3.23 (the owner chose 1 for the inner pages, 14.12): the inner pages wear the
        // outer settings' look (`InnerLook`). PTLab 3.43: «Автовыбор» is on trial.
        func pick<Value: RawRepresentable & CaseIterable>(_ title: String, _ names: [String], _ key: String, _ get: @escaping () -> Value) -> FormRow where Value.RawValue == String {
            .picker(title: title, options: zip(Value.allCases, names).map { (value: $0.rawValue, title: $1) }, get: { get().rawValue }, set: { Trial.set($0, for: key) })
        }
        let auto = Trial.auto ? [
            FormSection("Автовыбор: внешний вид", [
                pick("В панели серверов", ["Карточка", "Карточка с переключателем", "Кнопка «Авто»"], Trial.autoPanelKey) { Trial.autoPanel },
                pick("На главной", ["Значок", "Строка под сервером"], Trial.autoHomeKey) { Trial.autoHome },
                .toggle(title: "Переключатель и в настройках", get: { Trial.autoSwitch }, set: { Trial.set($0, for: Trial.autoSwitchKey) }),
            ]),
            FormSection("Автовыбор: проверка", footer: "При включённых VPN и автовыборе: сервер как будто перестал отвечать, и VPN переходит на другой.", [
                .button(title: "Сервер перестал отвечать", destructive: false) { [weak self] in
                    self?.dismiss(animated: true) { App.shared.auto.serverFell() }
                },
            ]),
        ] : []
        return auto + [
            FormSection("Lab", [
                .toggle(title: "Длинный сеанс (19 ч) при подключении", get: { LabSettings.longSession }, set: { LabSettings.longSession = $0 }),
            ]),
        ]
    }
}
