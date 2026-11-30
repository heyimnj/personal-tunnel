import TunnelCore
import UIKit

/// 3.8 beta 6 (the owner: its own item, under «Блокировка рекламы»): «Запасной выход
/// (WARP)». Gets a WARP server once and keeps it among the owner's own servers; it is
/// picked by hand, here or in the list, when the subscriptions' servers are down.
final class WarpViewController: FormViewController {
    private var working = false

    init() { super.init(title: L("Запасной выход (WARP)")) }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        rebuild()
    }

    override func build() -> [FormSection] {
        let about = L("WARP — бесплатный VPN от Cloudflare. Он не заменяет ваши серверы: медленнее, и Cloudflare видит, куда вы ходите. Это выход на крайний случай, когда все серверы подписок недоступны. Работает, только когда вы сами его выбрали: в фоне ничего не проверяет и батарею не тратит.")
        guard WarpService.account != nil, let entry = WarpService.entry, let node = entry.nodes.first else {
            return [FormSection(footer: about + "\n\n" + L("Приложение один раз зарегистрирует анонимное устройство у Cloudflare и добавит сервер WARP к вашим серверам."), [
                .button(title: working ? L("Получаю WARP…") : L("Получить WARP"), destructive: false) { [weak self] in self?.create() },
            ])]
        }
        let library = App.shared.library
        let active = library.activeSubscriptionID == entry.id
        return [
            FormSection(footer: about, [
                .value(title: L("Сервер"), detail: { active ? L("подключён") : L("добавлен в «Серверы»") }),
                .button(title: active ? L("Используется сейчас") : L("Подключиться через WARP"), destructive: false) { [weak self] in
                    guard !active else { return }
                    App.shared.select(node: node.id, in: entry.id)
                    Haptics.result(true)
                    self?.rebuild()
                },
            ]),
            FormSection(footer: L("Маскировка добавляет перед соединением несколько пакетов-пустышек (AmneziaWG): так WARP труднее распознать и заблокировать. Не подключается с ней — попробуйте без неё."), [
                .toggle(title: L("Маскировка"), get: { WarpService.masked }, set: { [weak self] value in
                    WarpService.masked = value
                    try? WarpService.place()
                    if active { App.shared.networkSettingsChanged() }
                    self?.rebuild()
                }),
            ]),
            FormSection([.button(title: L("Удалить WARP"), destructive: true) { [weak self] in self?.confirmRemove() }]),
        ]
    }

    private func create() {
        guard !working else { return }
        working = true
        rebuild()
        Task { @MainActor in
            do {
                try await WarpService.create()
                Haptics.result(true)
                App.shared.notice.value = L("WARP добавлен в ваши серверы.")
            } catch {
                Haptics.result(false)
                App.shared.notice.value = error.localizedDescription
            }
            self.working = false
            self.rebuild()
        }
    }

    private func confirmRemove() {
        let alert = UIAlertController(title: nil, message: L("Удалить сервер WARP? Его можно получить снова."), preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: L("Отмена"), style: .cancel))
        alert.addAction(UIAlertAction(title: L("Удалить"), style: .destructive) { [weak self] _ in
            WarpService.remove()
            self?.rebuild()
        })
        present(alert, animated: true)
    }
}
