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
        // outer settings' look (`InnerLook`). Nothing is on trial now.
        [
            FormSection("Автовыбор: проверка", footer: "При включённых VPN и автовыборе: сервер как будто перестал отвечать, и VPN переходит на другой.", [
                .button(title: "Сервер перестал отвечать", destructive: false) { [weak self] in
                    self?.dismiss(animated: true) { LabPing.fall() }
                },
            ]),
            FormSection("Сеть", footer: "В какой сети как будто находится iPhone: для «Сервера для каждой сети» в настройках. Смените её при включённом VPN и посмотрите на главную.", LabNetwork.allCases.map { network in
                .check(title: network.title, selected: { LabNetwork.now == network }) { LabNetwork.now = network }
            }),
            FormSection("Lab", [
                .toggle(title: "Длинный сеанс (19 ч) при подключении", get: { LabSettings.longSession }, set: { LabSettings.longSession = $0 }),
            ]),
        ]
    }
}
