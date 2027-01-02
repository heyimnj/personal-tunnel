# Политика конфиденциальности Personal Tunnel

[English version below](#personal-tunnel-privacy-policy)

Personal Tunnel — VPN-клиент для iPhone. Серверы и подписки в него добавляете вы сами. Ниже написано, что приложение
делает с данными на самом деле. Всё взято из исходного кода этого репозитория, а не из шаблона.

## Коротко

- Нет аналитики, телеметрии, рекламы, учётных записей и своих серверов. Разработчик не получает ничего.
- Само приложение подключается только к адресам подписок, которые вы добавили, к вашим VPN-серверам, к
  `www.gstatic.com` для проверки задержки и к выбранным резолверам DNS.
- Только по вашему нажатию в «Диагностике»: проверка UDP — к `stun.cloudflare.com` и `stun.l.google.com`, страна
  сервера — к `speed.cloudflare.com` и `www.youtube.com`, тест скорости — к `speed.cloudflare.com`, проверка утечек —
  к `bash.ws` (если он не ответил — к `mullvad.net`), `2606:4700:4700::1111` (Cloudflare) и `ipwho.is`, проверка kill
  switch — к `1.1.1.1`, `8.8.8.8` и вашему VPN-серверу мимо VPN.
- Перед каждым добавлением приложение показывает, что именно добавляется, и спрашивает про данные устройства.
- Провайдер подписки может получить HWID (свой для каждой новой подписки), модель iPhone, а при необходимости версию
  iOS и язык. Это отключается.
- Всё хранится только на iPhone. «Удалить все данные» стирает это одним нажатием.

## 1. Что приложение не собирает

- Нет сторонних SDK, аналитики, рекламы и счётчиков. В сборку входят только ядро sing-box (форк sing-box-lx), Xray-core
  и код самого приложения.
- У приложения нет своего сервера. Отчёты о падениях, журналы и статистика никуда не отправляются: они лежат на
  iPhone, пока вы сами их не скопируете или не удалите.
- Нет учётных записей, оплаты и регистрации.
- Камера включается только для сканирования QR-кода, изображение не сохраняется. Face ID нужен только для
  блокировки приложения, если вы её включили, и проверяется самой iOS.

## 2. Куда приложение подключается

### Само, без отдельного нажатия

| Куда | Когда | Что видит адресат |
|------|-------|-------------------|
| Адрес подписки, который вы добавили (только `https://`) | после «Добавить» на экране подтверждения; по кнопке «Обновить»; по расписанию «Автообновления подписок» (по умолчанию включено: раз в сутки или раз в день после выбранного часа) — при запуске приложения, при возвращении в него, каждые 30 минут, пока оно открыто, и в фоне, когда iOS разбудит приложение (время выбирает iOS); при включённом «Автообновлении подписок» ещё при возвращении в приложение и каждые 30 минут, пока оно открыто, — за свежими цифрами трафика и срока, если они старше 30 минут (серверы при этом не меняются); один раз после обновления приложения (все подписки); после подключения VPN — если перед этим подписка не загрузилась без VPN | ваш IP-адрес (или IP VPN-сервера, если VPN включён) и HTTP-запрос, заголовки — в разделе 3 |
| Ваши VPN-серверы | когда VPN включён; при «Автовыборе», и при закрытом приложении тоже, — ещё до 10 других участвующих серверов, когда выбранный перестал отвечать (а с «Ещё и когда есть быстрее» — и раз в «Интервал проверки», пока VPN пользуются, и когда выбранный стал медленнее или сменилась сеть); если сервер — группа провайдера, — ко всем её серверам (см. «Группы провайдера» ниже) | ваш IP-адрес и трафик устройства по протоколу сервера (подробно — в разделе 7) |
| Адреса ваших серверов напрямую | при проверке задержки (пинг) — по вашей команде; при «Автовыборе» — и без неё, пока приложение открыто: до 10 серверов за раз, когда выбранный перестал отвечать. TCP-подключение, иногда TLS-рукопожатие с именем сервера | ваш IP-адрес и само подключение |
| `www.gstatic.com/generate_204` через сервер | при проверке задержки; раз в 45 секунд, пока VPN включён и приложение на экране, — отвечает ли сервер (кольцо кнопки подключения); при «Автовыборе» — ещё после подключения, не чаще раза в 10 минут (или раза в «Интервал проверки», если он меньше), пока VPN пользуются (и при закрытом приложении), и при поиске другого сервера: когда выбранный перестал отвечать, а с «Ещё и когда есть быстрее» — раз в «Интервал проверки»; у группы провайдера — через каждый её сервер, не чаще раза в 10 минут (см. «Группы провайдера» ниже) | IP VPN-сервера и пустой запрос; режим «Альтернативный» использует `http://`, остальные `https://` |
| DNS-резолверы | пока VPN включён и при пинге | см. ниже |

### Только по вашему нажатию в «Диагностике»

| Куда | Когда | Что видит адресат |
|------|-------|-------------------|
| `www.gstatic.com/generate_204` | «Проверить соединение»: запрос через выбранный сервер и через системный маршрут | IP, с которого пришёл запрос (ваш и IP VPN-сервера), и пустой запрос `HEAD` |
| `stun.cloudflare.com`, `stun.l.google.com` | «Проверить соединение», UDP: запрос, с которого начинаются звонки (STUN), до четырёх раз; идёт тем же путём, что и остальной трафик приложения | IP, с которого пришёл запрос (IP VPN-сервера, если VPN включён), и пустой запрос со случайным номером |
| `speed.cloudflare.com/cdn-cgi/trace`, `www.youtube.com/sw.js_data` | «Проверить соединение», страна сервера: в какой стране, по мнению Cloudflare и Google, находится адрес, с которого пришёл запрос; без cookie | IP, с которого пришёл запрос (IP VPN-сервера, если VPN включён) |
| сервер последнего звонка (порт 443) | «Проверить соединение», только если этот звонок остался без ответа: одно подключение, чтобы узнать, отвечает ли он вообще. Его адрес хранится только в памяти | IP VPN-сервера и начало TLS-рукопожатия |
| `speed.cloudflare.com` | «Измерить скорость»: загрузка (до 90 МБ) и отдача (до 30 МБ), до 8 секунд в каждую сторону; идёт тем же путём, что и остальной трафик приложения (через туннель, если VPN включён) | IP, с которого пришёл запрос (IP VPN-сервера, если VPN включён), и объём данных. Принятые байты только считаются и не сохраняются |
| `bash.ws` | «Проверить утечки», DNS: приложение получает у `bash.ws` случайный номер проверки, разрешает 8 выдуманных имён вида `1.<номер>.bash.ws` через системный DNS (DNS туннеля, если VPN включён) и забирает результат | IP, с которого пришли запросы, и адреса резолверов, которые разрешали эти имена, с их страной и сетью |
| `mullvad.net` (`<случайное имя>.dnsleak.am.i.mullvad.net`, `am.i.mullvad.net`) | там же, только если `bash.ws` не ответил: одно выдуманное имя вместо восьми | то же: IP, с которого пришли запросы, и адреса резолверов с их страной и сетью |
| `2606:4700:4700::1111` (Cloudflare) | «Проверить утечки», IPv6 | ваш адрес IPv6, если он доходит до сайтов |
| `ipwho.is` | там же, только если адрес IPv6 есть: страна и сеть этого адреса | IP, с которого пришёл запрос, и сам адрес IPv6 (он передаётся в запросе) |
| `1.1.1.1` (Cloudflare), `8.8.8.8` (Google), ваш VPN-сервер | «Проверить утечки», kill switch, только при включённых VPN и kill switch: попытка соединиться по TCP мимо VPN | ничего, если kill switch работает; если нет — ваш настоящий IP и пустое соединение |

Ссылка «Полный текст политики» открывает эту страницу на `github.com` в браузере — только по нажатию.

**Пинг при включённом VPN.** Ядро приложения, которое проверяет задержку серверов, подключается к ним по физической сети
(Wi-Fi, сотовая): так оно измеряет сам сервер, а в туннеле для этого нет никаких обходов. С kill switch iOS ничего не
выпускает мимо туннеля, и тогда пинг идёт через него. Сам по себе пинг не запускается: только по вашей команде.
Исключение — «Автовыбор», если вы его включили: выбранный сервер проверяется после подключения и не чаще раза в
10 минут, пока VPN пользуются, а когда он перестал отвечать — до 10 других за раз, пока один из них не ответит. С «Ещё и
когда есть быстрее» выбранный и до 10 других проверяются ещё и раз в «Интервал проверки» (5 минут – 2 часа), пока VPN
пользуются. Внутри туннеля так и при закрытом приложении.

**Группы провайдера.** Некоторые серверы в списке — это группа: несколько серверов провайдера под одним именем, из
которых VPN сам выбирает самый быстрый. Пока вы подключены к такой группе, VPN сам проверяет все её серверы: при
подключении, при смене сети и не чаще раза в 10 минут, пока через группу идёт трафик. Так и при закрытом приложении, и
с выключенным «Автовыбором». Проверка — пустой запрос через каждый сервер группы к `www.gstatic.com/generate_204`, а
если группа пришла в подписке формата sing-box — к адресу, который указал в ней провайдер.

**DNS.** Имена сайтов, когда VPN включён, разрешаются **через VPN-сервер** резолвером из настройки «DNS» (по
умолчанию Cloudflare 1.1.1.1; можно выбрать Google, Quad9, AdGuard или свой адрес): сначала обычным DNS по TCP, а если
ответа нет — по HTTPS. Через VPN-сервер разрешаются и хосты подписок. Мимо туннеля разрешаются только адреса ваших
серверов — по DNS over HTTPS через резолверы из настройки «DNS вне туннеля» (по умолчанию Cloudflare и Google; можно
выбрать Cloudflare, Google, Quad9 или Яндекс). При включённом «Обходе российских сайтов» российские домены разрешаются
через Яндекс, тоже по HTTPS. Провайдер интернета видит, что вы обращаетесь к этим резолверам, но не видит имён. Если
сеть не пропускает DNS over HTTPS, те же резолверы спрашиваются обычным DNS — тогда провайдер видит имена серверов;
DNS over HTTPS пробуется снова через 2 минуты.

Кроме запросов к адресам подписок, приложение без вашего действия или подключения VPN в сеть не выходит. Обновление
по расписанию и запрос свежих цифр трафика и срока выключаются в *Настройках → «Автообновление подписок»*.

## 3. Что получает провайдер подписки

**Перед добавлением.** Ссылка из буфера, QR-код, файл или введённый текст сначала показываются на экране
подтверждения: для подписки — только её хост (без пути и токена) и переключатель «Передавать данные устройства
провайдеру», для серверов — их число и протоколы. Пока вы не нажали «Добавить», по сети ничего не уходит. Адреса
`http://` не принимаются: адрес с токеном и данные устройства ушли бы без шифрования.

**Как представляется приложение.** Панели отдают полный список серверов только известным приложениям, поэтому приложение
представляется другим клиентом. Оно пробует по очереди, пока панель не отдаст серверы:

1. `User-Agent: INCY/2.7.2`
2. `User-Agent: Happ/3.13.0`
3. `User-Agent: PersonalTunnel/2.0` (без данных устройства)

Всегда передаются `Accept: text/plain, application/json, */*` и ваш IP-адрес: провайдер видит его, как любой сайт.
Если панель вернула Xray JSON, приложение делает второй запрос как `PersonalTunnel/2.0`, без данных устройства, и
добавляет серверы, которых не было в первом ответе.

**Данные устройства** уходят только с INCY и Happ и только если у подписки включён переключатель «Передавать данные
устройства провайдеру». Сначала — без версии iOS и языка. Они добавляются, только если без них панель серверы не отдала:

| Заголовок | Значение | Когда |
|-----------|----------|-------|
| `X-HWID` | идентификатор, 32 символа | всегда (при включённом переключателе) |
| `X-Device-OS` | `iOS` | всегда |
| `X-Device-Model` | модель, например `iPhone17,1` | всегда |
| `X-Ver-OS` | версия iOS, например `26.1` | только при второй попытке |
| `X-Device-Locale` | язык и регион системы, например `ru_RU` | только при второй попытке |

Если панель перенаправляет запрос на другой хост, данные устройства туда не передаются. Перенаправление на `http://`
не выполняется: загрузка останавливается.

**Как получается HWID.** У iPhone есть свой идентификатор: случайный (UUID без дефисов), созданный при первом
обращении. Если он был ещё в прежних версиях, он сохраняется: тогда он получен из `identifierForVendor` или перенесён
из 1.x. Хранится только в Keychain, «только на этом устройстве»: в резервные копии он не попадает и на другой iPhone не
переезжает. Подписка, добавленная начиная с 3.2.1, отправляет не его, а свой HWID: HMAC-SHA256 от него и хоста панели,
первые 32 символа. Разные панели не могут сопоставить ваше устройство по HWID. Подписки, добавленные раньше,
отправляют прежний общий HWID, чтобы панели не посчитали iPhone новым устройством.

**Как отключить.**
- На экране подтверждения при добавлении — переключатель «Передавать данные устройства провайдеру».
- *Настройки → Конфиденциальность → «Для новых подписок»* — значение этого переключателя по умолчанию.
- *Настройки → Конфиденциальность* — отдельный переключатель у каждой подписки. В стиле «Классика» он есть и в меню «…» у
  подписки.
- Без данных устройства некоторые панели не отдают серверы или считают iPhone новым устройством.

## 4. Что хранится на iPhone

| Что | Где | Защита | В бэкапе |
|-----|-----|--------|----------|
| Подписки (их адреса, цифры трафика и срока от панели, описание и сообщения провайдера), серверы и их ключи, выбранный сервер | общая папка приложения и VPN-расширения (App Group): `PersonalTunnel/library.json`; если файл повреждён, он откладывается рядом как `library-unreadable.json` | «до первой разблокировки» (с 3.13.1: иначе приложение, которое iOS запускает заранее на заблокированном iPhone, не могло его прочитать) | нет |
| Конфигурация, которую запускает VPN | там же: `PersonalTunnel/tunnel.json`, `tunnel-xray.json`; с «Сервером для каждой сети» — ещё `PersonalTunnel/networks/`: по одной на каждый выбор и список, в какой сети какая нужна | «до первой разблокировки» (VPN по требованию запускается и на заблокированном iPhone) | нет |
| Журнал расширения: до 200 строк — запуски, остановки, перезагрузки ядра, память (`[mem]`), раз в час и при остановке время процессора и трафик (`[cpu]`), память среды Go (`[go]`), сколько минут и трафика пришлось на Wi-Fi и на сотовую сеть (`[net]`), сколько телефон спал, пробуждения и энергия процессора (`[power]`); без адресов и имён сайтов | `PersonalTunnel/tunnel-events.log` | то же | нет |
| Журнал Xray-core, отчёты о падениях ядра (хранятся 7 дней) | `Library/Caches/…` в App Group | то же | нет |
| Данные версии 1.x, если вы обновлялись с неё | App Group: `settings.db`, `configs/` — не удаляются при обновлении | то же | нет |
| HWID | Keychain, «только на этом устройстве» | Keychain iOS | нет |
| Настройки, избранное, порядок и фильтры серверов (без ключей) | настройки приложения (UserDefaults) | — | да |
| «Мои сети» — названия ваших сетей Wi-Fi для автоподключения (3.2.11); приложение читает название текущей сети, только когда открыт этот экран или вы выключаете VPN, и никуда его не отправляет | настройки приложения (UserDefaults) | — | да |
| «Сервер для каждой сети» (5.0): названия сетей Wi-Fi, которые вы добавили, какой сервер нужен в каждой, и в какой из них iPhone был последней. Название текущей сети приложение и VPN-расширение читают, только если вы добавили сети по названию (приложение — ещё пока открыт этот экран), и никуда его не отправляют; в журнал оно не попадает | настройки приложения (UserDefaults); последняя сеть — ещё в общих настройках приложения и расширения (App Group) | — | да |
| Шрифт, который вы выбрали сами | папка приложения `Application Support/Fonts` | — | да |
| Последние результаты пинга: задержка или причина отказа и время проверки, по названию сервера. В списках они остаются столько, сколько выбрано в «Хранить результаты» (по умолчанию час после проверки), сами хранятся сутки. И все проверки за сутки, для «Надёжности за сутки» на странице сервера | настройки приложения (UserDefaults), в резервную копию приложения не входят | — | да |
| Сколько приложение было на экране, по часам за двое суток: минуты, число открытий, время процессора и энергия. Нужно, чтобы понять, на что уходит батарея; попадает только в журнал, который вы скопируете | настройки приложения (UserDefaults), в резервную копию приложения не входит | — | да |
| Трафик по времени (общие суммы раз в 2 минуты, до полутора суток), итог последнего сеанса (начало, конец, объём), суммы трафика при перезагрузке ядра; без адресов и сайтов | общие настройки приложения и расширения (App Group) | — | да |
| Серверы, на которые VPN с «Автовыбором» перешёл сам, пока приложение было закрыто: их названия и время, до 12 последних, — чтобы приложение показало сервер, который в работе | общие настройки приложения и расширения (App Group) | — | да |
| Статистика по сайтам и маршрутам (сколько трафика ушло на каждый сайт и через какой сервер), список соединений, журнал ядра на экране | только в памяти приложения и VPN-расширения, на диск не пишутся; пропадают при выключении VPN | — | — |

Ключи хранятся в JSON без дополнительного шифрования, под защитой файлов iOS. Ядро больше не делает своих копий
конфигурации (`configuration.json`), а сделанные прежними версиями удаляются при запуске. Ядра sing-box и Xray-core
работают в одном процессе и передают соединения друг другу в памяти: локального порта, к которому могло бы
подключиться другое приложение, нет. Единственное исключение (3.2.7) — при включённом kill switch VPN-расширение
слушает один порт на 127.0.0.1 для проверки задержки серверов приложением: только с логином и паролем, которые
случайно созданы на этом устройстве и известны лишь приложению, и только напрямую к серверам проверки. Без
kill switch этого порта нет.

«Резервные копии» в настройках создают файл, только когда вы нажмёте «Сохранить копию в Файлы», и сохраняют его туда,
куда вы укажете. В нём подписки, серверы со всеми ключами, правила и все настройки (в том числе «Мои сети» и «Сервер для
каждой сети» с названиями Wi-Fi) — без
HWID, блокировки приложения, своего шрифта, пароля выхода для проверок и результатов пинга. Храните его как пароль.
Временная копия удаляется сразу после сохранения. Восстановление из копии сначала спрашивает подтверждение и заменяет
все подписки и настройки. Ссылки, скопированные приложением, видны
только на этом iPhone (без Universal Clipboard) и пропадают из буфера через 2 минуты.

**Как удалить всё.** *Настройки → Конфиденциальность → «Удалить все данные»*. VPN отключается, его настройка удаляется
из iOS, стираются подписки и серверы, статистика, результаты пинга, журналы, отчёты о падениях, копии конфигурации,
данные 1.x, временные файлы, HWID в Keychain и скопированная приложением ссылка, если она ещё в буфере. Настройки
интерфейса и сети остаются, в том числе «Мои сети» и правила; «Сервер для каждой сети», цепочки и
отпечатки TLS, выбранные для отдельных серверов, стираются вместе с серверами. Суммы трафика по времени, итог последнего сеанса и время
приложения на экране тоже стираются. Нажмите кнопку **до** удаления приложения: записи Keychain iOS при удалении приложения не
стирает.

## 5. Журналы

- Ядро пишет только предупреждения и ошибки. «Подробный журнал для диагностики» в меню «Журнала службы» включает
  запись каждого соединения на 30 минут и выключается сам, даже если приложение закрыто. «Подробный журнал» — каждый
  пакет, для разработки.
- Журнал виден в «Журнале службы» (до 1000 строк). Короткий журнал расширения (до 200 строк: запуски, остановки, память,
  раз в час — время процессора, трафик, сеть Wi-Fi или сотовая, сон телефона, пробуждения и энергия процессора, память
  среды Go) хранится в файле. Сами они никуда не отправляются.
- В скопированный журнал входят последние 40 соединений UDP (через него идут звонки): время, протокол, порт, путь (через
  VPN или напрямую), сколько отправлено и получено. Без имён сайтов и адресов; приложение держит их только в памяти.
  В нём же — сколько само приложение было на экране, по часам за двое суток.
- При копировании журнала, отчёта о падении или результата диагностики текст проходит через фильтр. Вырезаются:
  - ссылки серверов — все схемы, которые приложение понимает;
  - адреса подписок с путём или параметрами, токены после `Bearer`;
  - значения полей `uuid`, `password`, `username`, `token`, `auth`, ключи, `short_id`, `pbk`, `sid`, `psk`, `hwid`,
    `id` и подобные, в том числе внутри экранированного JSON; все UUID;
  - названия ваших подписок и серверов (вместо них номера: `<подписка 2>`, `<сервер 2.137>`) и адреса серверов
    (`<сервер>`);
  - адреса сайтов, к которым шли соединения (`<назначение>`; остаётся номер порта), и имена сайтов в строках DNS. Имена
    остаются только у служб самого iPhone (Siri и её серверы, push-уведомления, проверка связи iCloud);
  - все IP-адреса, кроме адресов самого туннеля (`<адрес>`).

## 6. Блокировка рекламы

Списки встроены в приложение и меняются только с его обновлением. Проверка идёт на iPhone, ни один запрос никуда не
отправляется. Заблокированное имя получает ответ `0.0.0.0` / `::`.

| Список | Источник | Лицензия |
|--------|----------|----------|
| `category-ads-all` | SagerNet sing-geosite (данные v2fly domain-list-community) | GPL-3.0 |
| Light, Pro, Pro++ (уровни «Базовый», «Стандартный», «Расширенный») | HaGeZi DNS Blocklists | GPL-3.0 |
| Encrypted DNS Bypass (DoH/DoT и iCloud Private Relay) | HaGeZi DNS Blocklists | GPL-3.0 |
| Российские и мобильные рекламные серверы | AdGuard Filters | GPL-3.0 |

Тексты лицензий, версии списков и коммиты источников — в `PacketTunnel/Rules/*.NOTICE.txt`. При включённой блокировке
зашифрованный DNS приложений и iCloud Private Relay блокируются: их запросы идут через DNS туннеля и его блокировку.

## 7. Что видит провайдер VPN-сервера и чего приложение не скрывает

VPN прячет ваш трафик от провайдера интернета, но **не от владельца VPN-сервера**. Он видит:
- ваш настоящий IP-адрес, время подключения и объём трафика;
- куда вы подключаетесь: IP-адреса, имена сайтов (имя из TLS, заголовок `Host`) и DNS-запросы, которые идут через сервер;
- содержимое всего нешифрованного трафика (`http://`).

Если сервер подключён через другой («Цепочка»), это делится на двоих: первый сервер видит ваш IP-адрес и то, что вы
подключаетесь ко второму, а второй — сайты и адрес первого.

Мимо VPN — и потому видно провайдеру интернета — идут:
- весь трафик в сети, где в «Сервере для каждой сети» вы выбрали «Без VPN», и в «Режиме трафика» «Всё напрямую». VPN при
  этом включён, но ничего не прячет: главная показывает «Трафик идёт напрямую». Оба по умолчанию выключены;
- российские сайты и адреса при «Обходе российских сайтов» (по умолчанию включён) и локальная сеть при «Локальной
  сети». Сайт может подгрузить что-то с российского адреса и так увидеть ваш настоящий IP рядом с IP VPN;
- push-уведомления Apple и службы оператора (звонки, SMS) — так устроена iOS, даже при включённом kill switch;
- без kill switch — весь трафик, пока VPN переподключается или перезапускается системой. Kill switch включён по
  умолчанию у новых установок; у обновившихся сохранено прежнее значение. Смена сервера при включённом VPN больше не
  выключает туннель.

Сервер без проверки сертификата отмечен в списке как «сертификат не проверяется»: соединение с ним можно перехватить.

Что сознательно оставлено как есть (подробно — в `audit/security-2026-11.md`):
- приложение представляется клиентами INCY и Happ — иначе часть панелей не отдаёт серверы;
- ключи хранятся в файлах под защитой iOS, а не в Keychain: расширению они нужны и на заблокированном iPhone, так что
  Keychain дал бы ту же защиту;
- данные 1.x при обновлении не удаляются (остаются для отката), но в резервные копии не попадают.

---

Действует для **Personal Tunnel 5.0**. Дата: **2 января 2027 г.** При изменении
поведения приложения политика обновляется вместе с ним.

---

# Personal Tunnel privacy policy

Personal Tunnel is a VPN client for iPhone. You add its servers and subscriptions yourself. This page says what the
app actually does with data. It is taken from the source code of this repository, not from a template.

## In short

- No analytics, telemetry, ads, accounts or servers of its own. The developer receives nothing.
- By itself the app connects only to the subscription addresses you added, your VPN servers, `www.gstatic.com` for
  latency checks and the DNS resolvers you chose.
- Only when you tap it in “Diagnostics”: the UDP check reaches `stun.cloudflare.com` and `stun.l.google.com`, the server's
  country `speed.cloudflare.com` and `www.youtube.com`, the speed test `speed.cloudflare.com`, the leak test `bash.ws`
  (`mullvad.net`, if it does not answer), `2606:4700:4700::1111` (Cloudflare) and `ipwho.is`, the kill switch
  check `1.1.1.1`, `8.8.8.8` and your VPN server, past the VPN.
- Before anything is added, the app shows what it is and asks about device data.
- A subscription provider may get an HWID (its own for each new subscription), the iPhone model and, if needed, the
  iOS version and language. This can be turned off.
- Everything stays on the iPhone. “Delete all data” erases it in one tap.

## 1. What the app does not collect

- No third-party SDKs, analytics, ads or counters. The build contains only the sing-box core (the sing-box-lx fork),
  Xray-core and the app's own code.
- The app has no server. Crash reports, logs and statistics are never sent anywhere: they stay on the iPhone until you
  copy or delete them.
- No accounts, payments or sign-up.
- The camera is used only to scan a QR code; nothing is saved. Face ID is used only for the app lock, if you turn it
  on, and is checked by iOS itself.

## 2. Where the app connects

### By itself, without a separate tap

| Where | When | What it sees |
|-------|------|--------------|
| A subscription address you added (`https://` only) | after “Add” on the confirmation screen; on “Update”; on the “Update subscriptions automatically” schedule (on by default: once in 24 hours, or once a day after the chosen hour) — at launch, on return to the app, every 30 minutes while it is open, and in the background when iOS wakes the app (iOS picks the time); with “Update subscriptions automatically” on, also on return to the app and every 30 minutes while it is open, for fresh traffic and expiry figures when they are older than 30 minutes (the servers stay as they are); once after an app update (every subscription); after the VPN connects, if the subscription failed to load without it | your IP address (or the VPN server's, with the VPN on) and an HTTP request; headers in section 3 |
| Your VPN servers | while the VPN is on; with “Auto select”, with the app closed too, also up to 10 other included servers when the chosen one has stopped answering (and with “Also when there is a faster one”, also once per “Test interval” while the VPN is in use, and when the chosen one has become slower or the network has changed); if the server is a provider's group, all of the group's servers (see “Provider's groups” below) | your IP address and the device's traffic, over the server's protocol (details in section 7) |
| Your servers' addresses directly | during a latency check (ping), on your command; with “Auto select” also without it, while the app is open: up to 10 servers at a time, when the chosen one has stopped answering. A TCP connection, sometimes a TLS handshake with the server's name | your IP address and the connection itself |
| `www.gstatic.com/generate_204` through a server | during a latency check; every 45 seconds while the VPN is on and the app is on screen, to see whether the server answers (the connect button's ring); with “Auto select”, also after the VPN connects, at most once in 10 minutes (or once per “Test interval” if that is shorter) while the VPN is in use (with the app closed too), and while it looks for another server: because the chosen one has stopped answering, and with “Also when there is a faster one” once per “Test interval”; for a provider's group, through each of its servers, at most once in 10 minutes (see “Provider's groups” below) | the VPN server's IP and an empty request; the “Alternative” mode uses `http://`, the others `https://` |
| DNS resolvers | while the VPN is on, and during ping | see below |

### Only when you tap it in “Diagnostics”

| Where | When | What it sees |
|-------|------|--------------|
| `www.gstatic.com/generate_204` | “Check the connection”: a request through the chosen server and one over the system route | the IP the request came from (yours and the VPN server's) and an empty `HEAD` request |
| `stun.cloudflare.com`, `stun.l.google.com` | “Check the connection”, UDP: the question calls start with (STUN), up to four times; it takes the route the rest of the app's traffic takes | the IP the request came from (the VPN server's, with the VPN on) and an empty request with a random number |
| `speed.cloudflare.com/cdn-cgi/trace`, `www.youtube.com/sw.js_data` | “Check the connection”, the server's country: where Cloudflare and Google take the address the request came from to be; no cookies | the IP the request came from (the VPN server's, with the VPN on) |
| the last call's server (port 443) | “Check the connection”, only if that call got no answer: one connection, to learn whether it answers at all. Its address is kept in memory only | the VPN server's IP and the start of a TLS handshake |
| `speed.cloudflare.com` | “Measure the speed”: a download (up to 90 MB) and an upload (up to 30 MB), up to 8 seconds each way; it takes the route the rest of the app's traffic takes (the tunnel, with the VPN on) | the IP the request came from (the VPN server's, with the VPN on) and the amount of data. The received bytes are only counted, never kept |
| `bash.ws` | “Check for leaks”, DNS: the app gets a random test number from `bash.ws`, looks up 8 made-up names like `1.<number>.bash.ws` through the system DNS (the tunnel's DNS, with the VPN on) and fetches the result | the IP the requests came from, and the addresses of the resolvers that looked up those names, with their country and network |
| `mullvad.net` (`<random name>.dnsleak.am.i.mullvad.net`, `am.i.mullvad.net`) | the same, only if `bash.ws` did not answer: one made-up name instead of eight | the same: the IP the requests came from, and the resolvers' addresses with their country and network |
| `2606:4700:4700::1111` (Cloudflare) | “Check for leaks”, IPv6 | your IPv6 address, if it reaches websites |
| `ipwho.is` | the same, only when there is an IPv6 address: that address's country and network | the IP the request came from, and the IPv6 address itself (it is sent in the request) |
| `1.1.1.1` (Cloudflare), `8.8.8.8` (Google), your VPN server | “Check for leaks”, kill switch, only with the VPN and the kill switch on: an attempt to connect over TCP past the VPN | nothing, if the kill switch works; if not, your real IP and an empty connection |

The “Full privacy policy” link opens this page on `github.com` in the browser, only when tapped.

**Ping with the VPN on.** The app's own core that measures servers reaches them over the physical network (Wi-Fi,
cellular): it measures the server itself, and the tunnel keeps no way around itself for that. With the kill switch iOS
lets nothing around the tunnel, and then ping goes through it. Ping never starts by itself, only on your command. The
exception is “Auto select”, if you turned it on: the chosen server is tested after the VPN connects and at most once in
10 minutes while the VPN is in use, and when it has stopped answering, up to 10 others at a time until one of them
answers. With “Also when there is a faster one” the chosen one and up to 10 others are also tested once per “Test
interval” (5 minutes to 2 hours) while the VPN is in use. Inside the tunnel that goes on with the app closed too.

**Provider's groups.** Some servers of the list are a group: several of the provider's servers under one name, of which
the VPN picks the fastest by itself. While you are connected to such a group, the VPN tests all of its servers by itself:
when it connects, when the network changes, and at most once in 10 minutes while traffic goes through the group. That
goes on with the app closed too, and with “Auto select” off. A test is an empty request through each server of the group
to `www.gstatic.com/generate_204` or, if the group came in a subscription of the sing-box format, to the address the
provider set in it.

**DNS.** With the VPN on, site names are resolved **through the VPN server** by the resolver of the “DNS” setting
(Cloudflare 1.1.1.1 by default; Google, Quad9, AdGuard or an address of your own can be chosen): over plain DNS on TCP
first, over HTTPS when that gives no answer. Subscription hosts are resolved through the VPN server too. Outside the
tunnel only your servers' addresses are resolved, over DNS over HTTPS by the resolvers of the “DNS outside the tunnel”
setting (Cloudflare and Google by default; Cloudflare, Google, Quad9 or Yandex can be chosen). With “Bypass Russian
sites” on, Russian domains are resolved by Yandex, over HTTPS too. Your internet provider sees that you talk to these
resolvers, not the names. If the network blocks DNS over HTTPS, the same resolvers are asked over plain DNS, and the
provider then sees your servers' names; DNS over HTTPS is tried again after 2 minutes.

Apart from requests to subscription addresses, the app does not go online without an action of yours or the VPN
connecting. The scheduled update and the request for fresh traffic and expiry figures are turned off in *Settings →
“Update subscriptions automatically”*.

## 3. What the subscription provider gets

**Before anything is added.** A link from the clipboard, a QR code, a file or typed text is first shown on a
confirmation screen: for a subscription only its host (no path, no token) and the “Share device data with the
provider” switch; for servers their number and protocols. Nothing goes over the network until you tap “Add”. `http://`
addresses are refused: the address with its token and the device data would travel unencrypted.

**How the app introduces itself.** Panels give the full server list only to clients they know, so the app introduces
itself as another client. It tries in turn until the panel returns servers:

1. `User-Agent: INCY/2.7.2`
2. `User-Agent: Happ/3.13.0`
3. `User-Agent: PersonalTunnel/2.0` (no device data)

Always sent: `Accept: text/plain, application/json, */*`, and your IP address, which the provider sees like any
website does. When the panel returns Xray JSON, the app makes a second request as `PersonalTunnel/2.0`, without device
data, and adds the servers the first answer lacked.

**Device data** is sent only with INCY and Happ, and only when the subscription's “Share device data with the provider”
switch is on. First without the iOS version and language; they are added only if the panel gave no servers without
them:

| Header | Value | When |
|--------|-------|------|
| `X-HWID` | identifier, 32 characters | always (with the switch on) |
| `X-Device-OS` | `iOS` | always |
| `X-Device-Model` | model, e.g. `iPhone17,1` | always |
| `X-Ver-OS` | iOS version, e.g. `26.1` | on the second try only |
| `X-Device-Locale` | system language and region, e.g. `en_US` | on the second try only |

When a panel redirects the request to another host, the device data does not go there. A redirect to `http://` is not
followed: the download stops.

**How the HWID is made.** The iPhone has an identifier of its own: random (a UUID without dashes), made when first
needed. If it existed in an earlier version it is kept; it then came from `identifierForVendor` or was carried over
from 1.x. It is stored only in the Keychain, “this device only”: it does not go into backups or move to another iPhone.
A subscription added from 3.2.1 on does not send it but an HWID of its own: HMAC-SHA256 of it and the panel's host, the
first 32 characters. Different panels cannot match your device by its HWID. Subscriptions added earlier send the
former shared HWID, so panels do not count the iPhone as a new device.

**How to turn it off.**
- On the confirmation screen when adding: the “Share device data with the provider” switch.
- *Settings → Privacy → “For new subscriptions”*: that switch's default.
- *Settings → Privacy*: a switch for each subscription. In the “Classic” style it is also in a subscription's “…” menu.
- Without device data some panels give no servers or count the iPhone as a new device.

## 4. What is stored on the iPhone

| What | Where | Protection | In backups |
|------|-------|------------|------------|
| Subscriptions (their addresses, the panel's traffic and expiry figures, the provider's description and messages), servers and their keys, the chosen server | the folder the app shares with its VPN extension (App Group): `PersonalTunnel/library.json`; a damaged file is set aside next to it as `library-unreadable.json` | “until first unlock” (from 3.13.1: otherwise the app, which iOS launches ahead of time on a locked iPhone, could not read it) | no |
| The configuration the VPN runs | same place: `PersonalTunnel/tunnel.json`, `tunnel-xray.json`; with “Server for each network” also `PersonalTunnel/networks/`: one for each choice, and the list of which network needs which | “until first unlock” (On Demand starts the VPN on a locked iPhone too) | no |
| The extension's log: up to 200 lines — starts, stops, core reloads, memory (`[mem]`), and hourly and at a stop: processor time and traffic (`[cpu]`), Go runtime memory (`[go]`), the minutes and traffic on Wi-Fi and on the cellular network (`[net]`), how long the phone slept, processor wake-ups and energy (`[power]`); no addresses or site names | `PersonalTunnel/tunnel-events.log` | same | no |
| Xray-core's log, core crash reports (kept 7 days) | `Library/Caches/…` in the App Group | same | no |
| Data of version 1.x, if you updated from it | App Group: `settings.db`, `configs/`, not deleted by updates | same | no |
| HWID | Keychain, “this device only” | iOS Keychain | no |
| Settings, favourites, server order and filters (no keys) | app settings (UserDefaults) | — | yes |
| «My networks»: the names of your Wi-Fi networks for automatic connection (3.2.11); the app reads the current network's name only while that screen is open or when you turn the VPN off, and sends it nowhere | app settings (UserDefaults) | — | yes |
| “Server for each network” (5.0): the names of the Wi-Fi networks you added, which server each of them needs, and which of them the iPhone was on last. The app and the VPN extension read the current network's name only if you added networks by name (the app also while that screen is open), and send it nowhere; it is not written to the log | app settings (UserDefaults); the last network also in the settings shared by the app and the extension (App Group) | — | yes |
| A font you picked yourself | the app's `Application Support/Fonts` folder | — | yes |
| The latest ping results: the delay or why there was none, and the time of the check, by server name. The lists show them for as long as chosen in “Keep results” (an hour after the check by default); they are kept for a day. And every check of the last day, for “Reliability over 24 hours” on the server's page | app settings (UserDefaults); not in the app's own backup file | — | yes |
| How long the app was on screen, by the hour for two days: minutes, visits, processor time and energy. It shows where the battery goes and appears only in a log you copy | app settings (UserDefaults); not in the app's own backup file | — | yes |
| Traffic over time (running totals every 2 minutes, up to a day and a half), the last session's summary (start, end, amount), traffic totals across core reloads; no addresses or sites | settings shared by the app and the extension (App Group) | — | yes |
| Servers the VPN with “Auto select” switched to by itself while the app was closed: their names and the time, up to the last 12, so that the app shows the server in use | settings shared by the app and the extension (App Group) | — | yes |
| Per-site and per-route statistics (how much traffic went to each site and through which server), the connection list, the on-screen core log | only in the memory of the app and the VPN extension, never written to disk; gone when the VPN is turned off | — | — |

Keys are stored as JSON with no encryption beyond iOS file protection. The core no longer makes copies of the
configuration (`configuration.json`), and those earlier versions made are deleted at launch. sing-box and Xray-core run
in one process and hand connections to each other in memory: there is no local port another app could connect to.

“Backups” in Settings makes a file only when you tap “Save a backup to Files”, and saves it where you choose. It holds
subscriptions, servers with every key, rules and every setting (“My networks” and “Server for each network” with the
names of Wi-Fi networks included), without the HWID, the app
lock, your own font, the password of the way out for tests, or ping results. Keep it like a password. The temporary
copy is deleted right after it is saved. Restoring a backup asks first and replaces every subscription and setting. Links the app copies stay on this iPhone (no Universal Clipboard)
and leave the clipboard after 2 minutes.

**How to delete everything.** *Settings → Privacy → “Delete all data”*. The VPN disconnects and its configuration is
removed from iOS. Erased: subscriptions and servers, statistics, ping results, logs, crash reports, configuration
copies, 1.x data, temporary files, the HWID in the Keychain, and a link the app copied if it is still on the clipboard.
Interface and network settings stay, “My networks” and rules among them; “Server for each network”, chains and the
TLS fingerprints chosen for single servers go together with the servers. The traffic totals over time, the last
session's summary and the app's time on screen are erased too. Tap it **before** deleting the app: iOS does not erase Keychain items when an app
is deleted.

## 5. Logs

- The core logs only warnings and errors. “Diagnostic log” in the “Service log” menu logs every connection for 30
  minutes and turns itself off, even when the app is closed. “Verbose log” logs every packet, for development.
- The log is shown in “Service log” (up to 1000 lines). The extension's short log (up to 200 lines: starts, stops, memory
  and, hourly, processor time, traffic, Wi-Fi or cellular, the phone's sleep, processor wake-ups and energy, Go runtime
  memory) is kept in a file. Neither is sent anywhere by itself.
- A copied log also lists the last 40 UDP connections (calls use them): the time, protocol, port, way (through the VPN or
  directly), how much was sent and received. No site names, no addresses; the app keeps them in memory only. It also says
  how long the app itself was on screen, by the hour for two days.
- When you copy the log, a crash report or a diagnostics result, the text goes through a filter. Removed:
  - server links, every scheme the app understands;
  - subscription addresses with a path or parameters, tokens after `Bearer`;
  - the values of `uuid`, `password`, `username`, `token`, `auth`, keys, `short_id`, `pbk`, `sid`, `psk`, `hwid`, `id`
    and the like, escaped JSON included; every UUID;
  - the names of your subscriptions and servers (numbers stand in for them: `<subscription 2>`, `<server 2.137>`) and
    the servers' addresses (`<server>`);
  - the addresses of the sites connections went to (`<destination>`; the port number stays) and the sites' names in DNS
    lines. Only the iPhone's own services keep their names (Siri and its servers, push, iCloud's connection test);
  - every IP address but the tunnel's own (`<address>`).

## 6. Ad blocking

The lists are built into the app and change only with an app update. Matching happens on the iPhone; no request is
sent anywhere. A blocked name gets the answer `0.0.0.0` / `::`.

| List | Source | Licence |
|------|--------|---------|
| `category-ads-all` | SagerNet sing-geosite (data from v2fly domain-list-community) | GPL-3.0 |
| Light, Pro, Pro++ (levels “Basic”, “Standard”, “Extended”) | HaGeZi DNS Blocklists | GPL-3.0 |
| Encrypted DNS Bypass (DoH/DoT and iCloud Private Relay) | HaGeZi DNS Blocklists | GPL-3.0 |
| Russian and mobile ad servers | AdGuard Filters | GPL-3.0 |

Licence texts, list versions and source commits are in `PacketTunnel/Rules/*.NOTICE.txt`. With blocking on, apps' own
encrypted DNS and iCloud Private Relay are blocked, so their queries go through the tunnel's DNS and its blocking.

## 7. What the VPN server's provider sees, and what the app does not hide

A VPN hides your traffic from your internet provider, **not from whoever runs the VPN server**. That party sees:
- your real IP address, connection times and traffic volume;
- where you connect: IP addresses, site names (the TLS name, the `Host` header) and the DNS queries that go through
  the server;
- the full content of any unencrypted traffic (`http://`).

If a server is reached through another one (“Chain”), that is split between two: the first server sees your IP address
and that you connect to the second, and the second sees the sites and the first one's address.

Outside the VPN, and so visible to your internet provider:
- all traffic on a network for which you chose “Without VPN” in “Server for each network”, and with the traffic mode
  “All direct”. The VPN is on then but hides nothing: Home says so. Both are off by default;
- Russian sites and addresses with “Bypass Russian sites” (on by default), and the local network with “Local
  network”. A site can load something from a Russian address and so see your real IP next to the VPN's;
- Apple push notifications and carrier services (calls, SMS): that is how iOS works, even with the kill switch on;
- without the kill switch, all traffic while the VPN reconnects or is restarted by the system. The kill switch is on
  by default for new installs; updated installs keep their value. Changing the server with the VPN on no longer takes
  the tunnel down.

A server whose certificate is not checked is marked “certificate not checked” in the list: connections to it can be
intercepted.

Left as it is on purpose (details in `audit/security-2026-11.md`):
- the app introduces itself as the INCY and Happ clients: otherwise some panels give no servers;
- keys are stored in files under iOS protection, not in the Keychain: the extension needs them on a locked iPhone too,
  so the Keychain would give the same protection;
- 1.x data is not deleted by updates (kept for a way back), but it does not go into backups.

---

Applies to **Personal Tunnel 5.0**. Date: **2 January 2027**. The policy is updated
whenever the app's behaviour changes.
