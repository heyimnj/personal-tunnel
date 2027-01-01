import TunnelCore
import UIKit

private extension FormViewController {
    /// ✕ (nil: the arrow back instead) and ✓, as every editor of a server has them.
    func putSaving(closes: Bool, saves: Bool = true, _ save: @escaping () -> Void) {
        veilTop()
        let close = UIBarButtonItem(image: UIImage(systemName: "xmark"), primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
        close.accessibilityLabel = L("Отмена")
        close.tintColor = .label
        let done = UIBarButtonItem(image: UIImage(systemName: "checkmark"), primaryAction: UIAction { _ in save() })
        done.accessibilityLabel = L("Сохранить")
        if #available(iOS 26.0, *) {
            done.style = .prominent
            done.tintColor = Theme.accentInk
        }
        if closes { navigationItem.leftBarButtonItem = close }
        if saves { navigationItem.rightBarButtonItem = done }
    }
}

private extension UINavigationController {
    /// An editor on its own, over whatever is there.
    static func editing(_ editor: FormViewController) -> UINavigationController {
        let navigation = UINavigationController(rootViewController: editor)
        navigation.overrideUserInterfaceStyle = Theme.userInterfaceStyle
        return navigation
    }
}

/// «Создать вручную» and «Редактировать»: a server's fields by protocol (both styles).
/// Every row carries its symbol; long values (UUID, keys, address) sit under their
/// title and wrap, so they are seen whole. Editing writes the fields over the server
/// as it was (`ServerDraft.outbound(updating:)`): settings the form does not show
/// stay as they were.
final class ServerEditorViewController: FormViewController {
    private var draft: ServerDraft
    private let before: ServerDraft
    private let original: JSONValue?
    private let onSave: (JSONValue, String) -> Void
    /// How the form becomes the server (3.1.6: a server Xray-core runs is written
    /// back into its own Xray outbounds); by default over the original sing-box one.
    var write: ((ServerDraft) throws -> JSONValue)?
    /// Presented on its own (closes itself) or pushed inside another editor (goes back).
    var dismissesItself = true
    /// 5.0 beta 8: what is set for it beside its subscription, once it stands in the lists: the server that goes before it,
    /// and (beta 9) its fingerprint.
    private var own: ServerOwnForm?

    /// `key`: the server's place in the lists.
    static func wrapped(_ draft: ServerDraft = ServerDraft(), original: JSONValue? = nil, title: String, key: ServerChains.Key? = nil,
                        write: ((ServerDraft) throws -> JSONValue)? = nil,
                        onSave: @escaping (JSONValue, String) -> Void) -> UINavigationController {
        let editor = ServerEditorViewController(draft, original: original, title: title, onSave: onSave)
        editor.write = write
        editor.own = key.map { key in
            ServerOwnForm(key, in: editor) { [weak editor] in
                guard var node = App.shared.library.subscription(key.subscription)?.node(key.server), var outbound = try? editor?.made() else { return nil }
                outbound["tag"] = .string(node.id)
                node.outbound = outbound
                node.members = []
                return node
            }
        }
        return .editing(editor)
    }

    init(_ draft: ServerDraft, original: JSONValue? = nil, title: String, onSave: @escaping (JSONValue, String) -> Void) {
        self.draft = draft
        before = draft
        self.original = original
        self.onSave = onSave
        super.init(title: title)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        // PTLab 3.22, inner pages 4: saving is in the bar at the bottom.
        putSaving(closes: dismissesItself, saves: inner != .dock) { [weak self] in self?.save() }
        tableView.keyboardDismissMode = .interactive
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        own?.measure()
    }

    override func dockActions() -> [InfoLook.Action] {
        [InfoLook.Action(symbol: "checkmark", title: L("Сохранить")) { [weak self] in self?.save() }]
    }

    /// The server as the form has it.
    private func made() throws -> JSONValue { try write?(draft) ?? original.map { try draft.outbound(updating: $0) } ?? draft.outbound() }

    private func save() {
        view.endEditing(true)
        do {
            let outbound = try made()
            let name = draft.name.trimmingCharacters(in: .whitespaces)
            // 5.0 beta 8: one nothing was changed in stays as its provider gave it, its link with it.
            let changed = original == nil || draft != before
            own?.save(edited: changed)
            if changed { onSave(outbound, name.isEmpty ? draft.host : name) }
            Haptics.result(true)
            if dismissesItself { dismiss(animated: true) } else { navigationController?.popViewController(animated: true) }
        } catch {
            Haptics.result(false)
            App.shared.notice.value = (error as? ImportError)?.message ?? error.localizedDescription
        }
    }

    private func field(_ symbol: String, _ title: String, _ placeholder: String = "", _ keyPath: WritableKeyPath<ServerDraft, String>,
                       keyboard: UIKeyboardType = .asciiCapable, long: Bool = false) -> FormRow {
        let get: () -> String = { [weak self] in self?.draft[keyPath: keyPath] ?? "" }
        let set: (String) -> Void = { [weak self] in self?.draft[keyPath: keyPath] = $0 }
        return .symbol(symbol, long ? .text(title: title, placeholder: placeholder, get: get, set: set, keyboard: keyboard)
            : .field(title: title, placeholder: placeholder, get: get, set: set, keyboard: keyboard))
    }

    private func picker(_ symbol: String, _ title: String, _ options: [(value: String, title: String)],
                        get: @escaping (ServerDraft) -> String, set: @escaping (inout ServerDraft, String) -> Void) -> FormRow {
        .symbol(symbol, .picker(title: title, options: options, get: { [weak self] in self.map { get($0.draft) } ?? "" },
                                set: { [weak self] value in
                                    guard let self else { return }
                                    set(&self.draft, value)
                                }))
    }

    private func toggle(_ symbol: String, _ title: String, _ keyPath: WritableKeyPath<ServerDraft, Bool>) -> FormRow {
        .symbol(symbol, .toggle(title: title, get: { [weak self] in self?.draft[keyPath: keyPath] ?? false },
                                set: { [weak self] in self?.draft[keyPath: keyPath] = $0 }))
    }

    override func build() -> [FormSection] {
        let proto = draft.proto
        // PTLab 3.22, inner pages 3: a card of the server on top — its name and protocol.
        var hero: [FormSection] = []
        if inner == .big {
            let name = draft.name.isEmpty ? (draft.host.isEmpty ? L("Новый сервер") : draft.host) : draft.name
            hero = [FormSection([.custom(height: InfoLook.heroHeight(share: false, chips: true, note: false) - 20) {
                InfoLook.hero(big: name, unit: nil, caption: "", share: nil, chips: [proto.title], note: nil, bigSize: 26)
            }])]
        }
        var sections = hero + [
            FormSection([
                .symbol("tag", .field(title: L("Название"), placeholder: L("Необязательно"), get: { [weak self] in self?.draft.name ?? "" },
                                      set: { [weak self] in self?.draft.name = $0 }, keyboard: .default)),
            ]),
        ] + [own?.section()].compactMap { $0 } + [
            FormSection([
                picker("arrow.triangle.swap", L("Протокол"), ServerDraft.Proto.allCases.map { ($0.rawValue, $0.title) },
                       get: { $0.proto.rawValue }, set: { $0.proto = ServerDraft.Proto(rawValue: $1) ?? .vless }),
            ]),
        ]
        var server: [FormRow] = [field("globe", L("Адрес"), "example.com", \.host, keyboard: .URL, long: true),
                                 field("number", L("Порт"), "443", \.port, keyboard: .numberPad)]
        switch proto {
        case .vless, .vmess:
            server.append(field("key", "UUID", "xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx", \.secret, long: true))
        case .trojan, .hysteria2:
            server.append(field("lock", L("Пароль"), "", \.secret, long: true))
        case .shadowsocks:
            server.append(picker("lock.shield", L("Шифрование"), ServerDraft.shadowsocksMethods.map { ($0, $0) },
                                 get: { $0.method }, set: { $0.method = $1 }))
            server.append(field("lock", L("Пароль"), "", \.secret, long: true))
        case .tuic:
            server.append(field("key", "UUID", "xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx", \.secret, long: true))
            server.append(field("lock", L("Пароль"), "", \.password, long: true))
            server.append(picker("speedometer", L("Управление перегрузкой"), [("bbr", "BBR"), ("cubic", "CUBIC"), ("new_reno", "NewReno")],
                                 get: { $0.congestion }, set: { $0.congestion = $1 }))
        case .wireguard:
            server.append(field("key.fill", L("Закрытый ключ"), "", \.privateKey, long: true))
            server.append(field("key", L("Ключ сервера"), "", \.peerPublicKey, long: true))
            server.append(field("key.horizontal", L("Общий ключ"), L("Необязательно"), \.preSharedKey, long: true))
            server.append(field("network", L("Адрес интерфейса"), "10.7.0.2", \.localAddress, long: true))
            server.append(field("ruler", "MTU", "1280", \.mtu, keyboard: .numberPad))
        }
        if proto == .hysteria2 {
            server.append(field("eye.slash", L("Обфускация"), L("Пароль salamander"), \.obfsPassword, long: true))
            server.append(field("arrow.left.and.right", L("Порты"), "20000-30000", \.hopPorts))
        }
        sections.append(FormSection(L("Сервер"), server))
        guard proto != .wireguard else { return sections }

        // Vision exists only over TCP with TLS or Reality: offered only there.
        if proto == .vless, draft.transport == .tcp, draft.security != .none {
            sections.append(FormSection([
                picker("arrow.left.arrow.right", "Flow", [("", L("Нет")), ("vision", "Vision")],
                       get: { $0.vision ? "vision" : "" }, set: { $0.vision = $1 == "vision" }),
            ]))
        }

        if proto.hasTransport {
            var transport: [FormRow] = [
                picker("arrow.up.arrow.down", L("Транспорт"), [("tcp", "TCP"), ("ws", "WebSocket"), ("grpc", "gRPC"), ("httpupgrade", "HTTPUpgrade"), ("xhttp", "XHTTP")],
                       get: { $0.transport.rawValue }, set: { $0.transport = ServerDraft.Transport(rawValue: $1) ?? .tcp }),
            ]
            switch draft.transport {
            case .tcp: break
            case .grpc:
                transport.append(field("square.stack.3d.up", L("Имя сервиса"), "", \.serviceName))
            case .ws, .httpupgrade, .xhttp:
                transport.append(field("signpost.right", L("Путь"), "/", \.path, long: true))
                transport.append(field("server.rack", "Host", L("Необязательно"), \.hostHeader, keyboard: .URL, long: true))
            }
            sections.append(FormSection(L("Транспорт"), transport))
        }

        var tls: [FormRow] = []
        var note: String?
        if proto.hasTransport {
            tls.append(picker("shield.lefthalf.filled", L("Защита"), [("none", L("Нет")), ("tls", "TLS"), ("reality", "Reality")],
                              get: { $0.security.rawValue }, set: { $0.security = ServerDraft.Security(rawValue: $1) ?? .tls }))
        }
        if proto.isQUIC || draft.security != .none {
            tls.append(field("network", "SNI", L("По адресу сервера"), \.sni, keyboard: .URL, long: true))
            if draft.security == .reality, proto.hasTransport {
                tls.append(field("key.horizontal", L("Публичный ключ"), "", \.publicKey, long: true))
                tls.append(field("person.text.rectangle", "Short ID", L("Необязательно"), \.shortID))
            }
            if let own {
                if let fingerprint = own.fingerprintRow() {
                    tls.append(fingerprint.row)
                    note = fingerprint.note
                }
            } else if proto.hasTransport, dismissesItself {
                // A new server: the fingerprint is its own. (One of a group goes by the group's.)
                // Reality needs a uTLS fingerprint; TLS can go without one.
                let none: [(value: String, title: String)] = draft.security == .reality ? [] : [("", L("Нет"))]
                let inXray = (try? draft.outbound()).map { ServerNode(id: "", name: "", outbound: $0).runsInXray } ?? false
                tls.append(picker("hand.raised", L("Отпечаток"), none + ServerDraft.fingerprints.map { ($0, Self.fingerprintTitle($0, inXray: inXray)) },
                                  get: { $0.fingerprint.isEmpty && $0.security == .reality ? "chrome" : $0.fingerprint }, set: { $0.fingerprint = $1 }))
            }
            if draft.security != .reality {
                tls.append(field("list.bullet", "ALPN", "h2,http/1.1", \.alpn))
                if draft.allowsInsecure { tls.append(toggle("exclamationmark.shield", L("Не проверять сертификат"), \.insecure)) }
            }
        }
        if !tls.isEmpty { sections.append(FormSection("TLS", footer: note, tls)) }
        return sections
    }

    /// 5.0 beta 10 (the owner): with its version, «Chrome 133». `inXray`: of a server Xray-core carries.
    static func fingerprintTitle(_ value: String, inXray: Bool = false) -> String {
        let name: String
        switch value {
        case "": name = L("Нет")
        case CommonFingerprint.none: name = L("Без отпечатка")
        case "ios": name = "iOS"
        case "qq": name = "QQ"
        case "random": name = L("Случайный")
        case "randomized": name = L("Случайный (каждый раз)")
        default: name = value.prefix(1).uppercased() + value.dropFirst()
        }
        return CommonFingerprint.version(value, inXray: inXray).map { "\(name) \($0)" } ?? name
    }
}

/// «Редактировать» on a group of servers (3.1.6): which of its servers it holds,
/// how often an automatic group tests them, and each server's own form.
final class GroupEditorViewController: FormViewController {
    private var outbound: JSONValue
    private var members: [JSONValue]
    private var name: String
    private let node: ServerNode
    private let onSave: (JSONValue, [JSONValue], String) -> Void
    /// 5.0 beta 8: the server that goes before each one of the group, and (beta 9) the fingerprint of them all.
    private lazy var own = ServerOwnForm(key, in: self) { [weak self] in self?.edited }
    private let key: ServerChains.Key

    static func wrapped(node: ServerNode, key: ServerChains.Key, onSave: @escaping (JSONValue, [JSONValue], String) -> Void) -> UINavigationController {
        .editing(GroupEditorViewController(node: node, key: key, onSave: onSave))
    }

    init(node: ServerNode, key: ServerChains.Key, onSave: @escaping (JSONValue, [JSONValue], String) -> Void) {
        self.node = node
        self.key = key
        outbound = node.outbound
        members = node.members
        name = node.name
        self.onSave = onSave
        super.init(title: L("Группа серверов"))
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        putSaving(closes: true) { [weak self] in self?.save() }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        own.measure()
    }

    /// The group as the form has it.
    private var edited: ServerNode {
        var edited = node
        edited.outbound = outbound
        edited.members = members
        return edited
    }

    private var included: [String] { outbound["outbounds"]?.stringList ?? [] }
    private var isAutomatic: Bool { outbound["type"]?.stringValue == "urltest" }

    /// A member as a person reads it: protocol and address, or its tag.
    private func label(_ member: JSONValue) -> String {
        let kind = (member["type"]?.stringValue ?? "").uppercased()
        if let server = member["server"]?.stringValue {
            let port = member["server_port"]?.intValue.map { ":\($0)" } ?? ""
            return "\(kind) · \(server)\(port)"
        }
        return member["tag"]?.stringValue ?? kind
    }

    override func build() -> [FormSection] {
        var sections = [FormSection([
            .symbol("tag", .field(title: L("Название"), placeholder: "", get: { [weak self] in self?.name ?? "" },
                                  set: { [weak self] in self?.name = $0 }, keyboard: .default)),
        ]), own.section()] + [own.fingerprintSection()].compactMap { $0 }
        let tags = members.compactMap { $0["tag"]?.stringValue }
        let rows: [FormRow] = members.compactMap { member in
            guard let tag = member["tag"]?.stringValue else { return nil }
            return .toggle(title: label(member), get: { [weak self] in self?.included.contains(tag) ?? false }, set: { [weak self] on in
                guard let self else { return }
                var list = self.included.filter { $0 != tag }
                if on { list = tags.filter { list.contains($0) || $0 == tag } }
                self.outbound["outbounds"] = JSONValue(list)
            })
        }
        sections.append(FormSection(L("Серверы группы"), rows + [.note(isAutomatic
                ? L("Группа сама выбирает из включённых серверов тот, что отвечает быстрее.")
                : L("Группа использует первый включённый сервер."))]))
        if isAutomatic {
            let intervals = ["1m", "3m", "5m", "10m", "30m"]
            sections.append(FormSection(L("Проверка"), [
                .symbol("timer", .picker(title: L("Интервал проверки"), options: intervals.map { ($0, $0.replacingOccurrences(of: "m", with: " " + L("мин"))) },
                                         get: { [weak self] in self?.outbound["interval"]?.stringValue ?? "3m" },
                                         set: { [weak self] in self?.outbound["interval"] = .string($0) })),
            ]))
        }
        let editable: [FormRow] = members.indices.compactMap { index in
            let member = members[index]
            guard ServerDraft(outbound: member, name: "") != nil else { return nil }
            return .symbol("pencil", .link(symbol: nil, title: label(member)) { [weak self] in self?.editMember(index) })
        }
        if !editable.isEmpty { sections.append(FormSection(L("Настройки серверов"), editable)) }
        return sections
    }

    private func editMember(_ index: Int) {
        let member = members[index]
        guard let draft = ServerDraft(outbound: member, name: label(member)) else { return }
        let editor = ServerEditorViewController(draft, original: member, title: L("Редактировать")) { [weak self] edited, _ in
            guard let self else { return }
            var object = edited
            object["tag"] = member["tag"]
            if let detour = member["detour"] { object["detour"] = detour }
            self.members[index] = object
            self.rebuild()
        }
        editor.dismissesItself = false
        navigationController?.pushViewController(editor, animated: true)
    }

    private func save() {
        view.endEditing(true)
        guard !included.isEmpty else {
            Haptics.result(false)
            App.shared.notice.value = L("В группе должен остаться хотя бы один сервер.")
            return
        }
        let name = name.trimmingCharacters(in: .whitespaces)
        let changed = outbound != node.outbound || members != node.members || name != node.name
        own.save(edited: changed)
        if changed { onSave(outbound, members, name) }
        Haptics.result(true)
        dismiss(animated: true)
    }
}

/// «Редактировать» on a server no form describes (5.0 beta 8; its name alone was asked for before): the name, the server
/// that goes before it, and its fingerprint.
final class ServerNameViewController: FormViewController {
    private let node: ServerNode
    private let key: ServerChains.Key
    private var name: String
    private lazy var own = ServerOwnForm(key, in: self) { nil }

    static func wrapped(node: ServerNode, key: ServerChains.Key) -> UINavigationController { .editing(ServerNameViewController(node, key)) }

    private init(_ node: ServerNode, _ key: ServerChains.Key) {
        self.node = node
        self.key = key
        name = node.name
        super.init(title: L("Редактировать"))
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        putSaving(closes: true) { [weak self] in self?.save() }
        tableView.keyboardDismissMode = .interactive
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        own.measure()
    }

    override func build() -> [FormSection] {
        [FormSection([
            .symbol("tag", .field(title: L("Название"), placeholder: "", get: { [weak self] in self?.name ?? "" },
                                  set: { [weak self] in self?.name = $0 }, keyboard: .default)),
        ]), own.section()] + [own.fingerprintSection()].compactMap { $0 }
    }

    private func save() {
        view.endEditing(true)
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty, name != node.name { App.shared.rename(node: node.id, in: key.subscription, to: name) }
        own.save(edited: false)
        Haptics.result(true)
        dismiss(animated: true)
    }
}
