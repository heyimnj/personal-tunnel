import TunnelCore
import UIKit

/// «Конфиденциальность» (3.2.1; hosts and storage brought up to date in 3.13.1): PRIVACY.md in short, the device data each
/// subscription panel gets, and «Удалить все данные». Both interface styles
/// open this page from their settings.
final class PrivacyViewController: FormViewController {
    static let policyURL = URL(string: "https://github.com/heyimnj/personal-tunnel/blob/main/PRIVACY.md")!

    init() { super.init(title: L("Конфиденциальность")) }

    override func viewDidLoad() {
        super.viewDidLoad()
        App.shared.store.library.observe(self, fireNow: false) { [weak self] _ in self?.rebuild() }
    }

    override func build() -> [FormSection] {
        var device: [FormRow] = [
            .toggle(title: L("Для новых подписок"), get: { Prefs.deviceDataForNewSubscriptions }, set: { Prefs.deviceDataForNewSubscriptions = $0 }),
        ]
        for subscription in App.shared.library.subscriptions where subscription.isRemote {
            let id = subscription.id
            let row = FormRow.toggle(title: subscription.name, get: { App.shared.library.subscription(id)?.sendsDeviceIdentity ?? true }, set: { value in
                App.setSendsDeviceData(value, for: id)
            })
            device.append(Trial.pages ? .symbol("iphone", row) : row)
        }
        // 3.5.23: the HWID is shown here (it was on «Сетевая активность», now gone).
        device.append(.value(title: "HWID", detail: { let id = DeviceIdentity.hwid; return id.count > 8 ? String(id.prefix(4)) + "…" + String(id.suffix(4)) : id }))
        let identity = FormSection(L("Передавать данные устройства провайдеру"),
                                   footer: L("Передаются HWID и модель iPhone, версия iOS и язык — только если без них панель не отдаёт серверы. Без этих данных некоторые панели не отдают серверы или считают iPhone новым устройством. «Для новых подписок» — значение по умолчанию на экране добавления. Изменение действует со следующего обновления подписки."),
                                   device)
        // PTLab 3.41 (the owner, 27.12): in the modern style this comes first, and is nowhere else.
        var sections: [FormSection] = Trial.pages ? [identity] : []
        sections += [
            FormSection(L("Что приложение не собирает"), [
                .note(L("Нет аналитики, телеметрии, рекламы и учётных записей. У приложения нет своего сервера: разработчик ничего не получает.")),
            ]),
            FormSection(L("Куда приложение подключается само"), [
                .note(L("К адресам подписок, которые вы добавили (только https): по вашей команде, по расписанию «Автообновления подписок» (при запуске, при возвращении в приложение, каждые 30 минут, пока оно открыто, и в фоне, когда iOS разбудит приложение), с ним же — за свежими цифрами трафика и срока раз в 30 минут, пока приложение открыто, после подключения VPN, если подписка не загрузилась без него, и один раз после обновления приложения. К серверам VPN. Для пинга, только по вашей команде, — к адресам серверов напрямую, по физической сети, и к www.gstatic.com/generate_204 через сервер; при «Автовыборе» — и без неё: к выбранному серверу после подключения и не чаще раза в 10 минут, пока VPN пользуются, а когда он перестал отвечать — до 10 других за раз; с «Ещё и когда есть быстрее» — к ним и раз в «Интервал проверки», пока VPN пользуются; и при закрытом приложении тоже. Если сервер — группа провайдера (несколько серверов под одним именем, быстрейший выбирается сам), VPN сам проверяет все её серверы тем же запросом (или по адресу, который указал провайдер): при подключении, при смене сети и не чаще раза в 10 минут, пока через неё идёт трафик, — и при закрытом приложении, и без «Автовыбора». Раз в 45 секунд, пока VPN включён и приложение на экране, — к www.gstatic.com/generate_204 через сервер: отвечает ли он. Адреса серверов находятся по DNS over HTTPS через резолверы из «DNS вне туннеля», имена сайтов — через сервер VPN резолвером из «DNS».")),
            ]),
            FormSection(L("Только по вашему нажатию в «Диагностике»"), [
                .note(L("«Проверить соединение» — www.gstatic.com; чтобы проверить UDP — stun.cloudflare.com, stun.l.google.com и, если последний звонок остался без ответа, сервер этого звонка; чтобы узнать, к какой стране сайты относят сервер, — speed.cloudflare.com и www.youtube.com. «Измерить скорость» — speed.cloudflare.com: до 90 МБ загрузки и 30 МБ отдачи, байты только считаются. «Проверить утечки» — bash.ws, а если он не ответил, mullvad.net (выдуманные имена и резолверы, которые их разрешали), Cloudflare и ipwho.is (ваш адрес IPv6, его страна и сеть). Каждый из них видит IP, с которого пришёл запрос: IP VPN-сервера, если VPN включён. Там же проверка kill switch — попытка соединиться мимо VPN с 1.1.1.1 (Cloudflare), 8.8.8.8 (Google) и вашим VPN-сервером: если kill switch не сработал, они увидят ваш настоящий IP."))
            ]),
            FormSection(L("Что получает провайдер подписки"), [
                .note(L("Ваш IP-адрес и запрос от имени клиента INCY или Happ: так панели отдают все серверы. С «Передавать данные устройства провайдеру» ещё HWID (у каждой новой подписки свой) и модель iPhone; версию iOS и язык — только если без них панель не отдала серверы. Перед добавлением приложение показывает хост подписки и спрашивает про эти данные.")),
            ]),
        ]
        if !Trial.pages { sections.append(identity) }
        sections += [
            FormSection(L("Что хранится на iPhone"), [
                .note(L("Подписки, серверы и их ключи — в общей папке приложения и VPN-расширения (App Group), под защитой файлов iOS; в резервные копии iCloud и компьютера они не попадают. HWID — только в Keychain этого устройства. Своих копий конфигурации ядро не делает. Настройки, «Мои сети», «Сервер для каждой сети» (с названиями сетей Wi-Fi, которые вы добавили, и той, в которой iPhone был последней), последние результаты пинга и серверы, на которые «Автовыбор» перешёл при закрытом приложении (названия и время), — в UserDefaults; суммы трафика по времени, итог последнего сеанса и время приложения на экране по часам (за двое суток) — без адресов. Короткий журнал расширения — до 200 строк, без адресов. Статистика по сайтам и соединения — только в памяти. Резервная копия создаётся, только когда вы её сохраните."))
            ]),
            FormSection(L("Журналы"), [
                .note(L("Журнал остаётся на iPhone и сам никуда не уходит. Ядро пишет только предупреждения и ошибки; каждое соединение — лишь в «Подробном отчёте», который сам выключается через 30 минут. При копировании вырезаются ссылки, адреса подписок, пароли, UUID, ключи, HWID, названия ваших подписок и серверов (вместо них номера), адреса серверов, сайты, к которым шли соединения, и IP-адреса.")),
            ]),
            FormSection(L("Блокировка рекламы"), [
                .note(L("Списки встроены в приложение и обновляются только вместе с ним: HaGeZi DNS Blocklists, фильтры AdGuard, SagerNet sing-geosite (GPL-3.0). Проверка идёт на iPhone, запросы никуда не отправляются.")),
            ]),
            FormSection(L("Что видит провайдер VPN-сервера"), [
                .note(L("Ваш IP-адрес, время и объём трафика, адреса и имена сайтов (имя из TLS, нешифрованный трафик целиком) и DNS-запросы. С «Цепочкой» IP-адрес видит первый сервер, а сайты — второй. Мимо VPN идут российские сайты и локальная сеть, если они включены, push-уведомления Apple и службы оператора, а в сетях, где вы выбрали «Без VPN», и в режиме «Всё напрямую» — весь трафик.")),
            ]),
            FormSection(footer: L("Удаляются подписки и серверы, статистика, результаты пинга, журналы, отчёты о падениях, HWID и настройка VPN в iOS. Настройки интерфейса и сети остаются."), [
                .link(symbol: "doc.text", title: L("Полный текст политики")) { UIApplication.shared.open(PrivacyViewController.policyURL) },
                .button(title: L("Удалить все данные"), destructive: true) { [weak self] in self?.confirmErase() },
            ]),
        ]
        return sections
    }

    private func confirmErase() {
        let alert = UIAlertController(title: L("Удалить все данные?"),
                                      message: L("VPN отключится. Будут удалены все подписки и серверы, статистика, журналы и HWID. Отменить это нельзя: если нужно, сначала сохраните резервную копию."),
                                      preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: L("Отмена"), style: .cancel))
        alert.addAction(UIAlertAction(title: L("Удалить всё"), style: .destructive) { [weak self] _ in
            let progress = UIAlertController(title: nil, message: L("Удаление…"), preferredStyle: .alert)
            self?.present(progress, animated: true)
            App.shared.eraseAllData {
                progress.dismiss(animated: true)
                Haptics.result(true)
                self?.rebuild()
            }
        })
        present(alert, animated: true)
    }
}

extension App {
    /// «Передавать данные устройства провайдеру» of one subscription.
    static func setSendsDeviceData(_ value: Bool, for id: Int64) {
        App.shared.store.update { library in
            guard var current = library.subscription(id) else { return }
            current.sendsDeviceIdentity = value
            library.replace(current)
        }
    }
}
