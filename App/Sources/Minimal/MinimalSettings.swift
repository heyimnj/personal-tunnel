import CoreText
import UniformTypeIdentifiers
import TunnelCore
import UIKit

/// Settings root (3.5: five groups by what they do; 1.5.0 had four).
final class MinimalSettingsViewController: FormViewController {
    init() {
        super.init(title: L("Настройки"))
        largeTitle = true
    }

    private func push(_ controller: UIViewController) {
        navigationController?.pushViewController(controller, animated: true)
    }

    /// PTLab 2.70 (the owner chose «В. Плитки» of the mock-ups): the busy pages as tiles
    /// with their value, the rest as a short list.
    static let tilesKey = "pt.lab.settingsTiles"

    static var tiles: Bool {
        // PTLab 2.81 (the owner): the lab runs as the release does.
        false
    }

    override func viewWillAppear(_ animated: Bool) {
        // The tiles' values (a rule added, the DNS changed) as they are now.
        if Self.tiles || Self.trial { rebuild() }
        // PTLab 2.80: the variants have no large title on their root page (the version is at the top).
        // PTLab 3.2: coming back, our way back (`BackSwipe`) takes the bar away as the move
        // begins and its picture leaves with the page; an animated hide here as well made iOS
        // animate the bar over it. Otherwise (or if nothing took it) — hidden as it ends.
        if Self.trial, let navigation = navigationController {
            if animated, let coordinator = navigation.transitionCoordinator {
                coordinator.animate(alongsideTransition: nil) { [weak self, weak navigation] context in
                    guard !context.isCancelled, let self, navigation?.topViewController === self else { return }
                    navigation?.setNavigationBarHidden(true, animated: false)
                }
            } else {
                navigation.setNavigationBarHidden(true, animated: false)
            }
        }
        super.viewWillAppear(animated)
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        // PTLab 3.9: going in, our move (`BackSwipe`) shows the bar with its picture riding on
        // the page coming in; iOS's own showing slid the title and back button in after it.
        let ours = animated && BackSwipe.enabled && !UIAccessibility.isReduceMotionEnabled
        if Self.trial, navigationController?.topViewController !== self, !ours, !BackSwipe.pageBars {
            navigationController?.setNavigationBarHidden(false, animated: animated)
        }
    }

    private static var trial: Bool {
        Trial.settings != .off
    }


    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        // The chips' lines depend on the page's width, known only now.
        if Self.tiles, SettingsLook.chips, abs(tableView.bounds.width - laidWidth) > 0.5 {
            laidWidth = tableView.bounds.width
            rebuild()
        }
    }

    private var laidWidth: CGFloat = 0

    /// The page's own background in the tiles' looks (Home's in the glass one).
    private var wallpaper: UIImageView?

    private func applyLook() {
        guard Self.tiles else { return }
        switch SettingsLook.current {
        case .glass:
            let back = tableView.backgroundView ?? UIView()
            tableView.backgroundView = back
            Wallpaper.apply(to: back, holder: &wallpaper)
            if wallpaper == nil { back.backgroundColor = Theme.background }
        case .outline:
            wallpaper?.removeFromSuperview()
            wallpaper = nil
            tableView.backgroundView = nil
            tableView.backgroundColor = SettingsLook.outlinePage
        case .solid, .dashboard, .accent, .list, .summary, .sections, .glyphs, .twoLine, .hero, .groupHead, .pills:
            wallpaper?.removeFromSuperview()
            wallpaper = nil
            tableView.backgroundView = nil
            tableView.backgroundColor = Theme.background
        }
    }

    private func buildTiles() -> [FormSection] {
        applyLook()
        let look = SettingsLook.current
        var security: [FormRow] = []
        if Prefs.appLock {
            security.append(.symbol("lock", .toggle(title: L("Блокировка приложения"), get: { Prefs.appLock }, set: { [weak self] in Prefs.appLock = $0; self?.rebuild() })))
        }
        let library = App.shared.library
        let subscriptions = library.subscriptions.filter { !$0.isStandalone }.count
        let servers = library.subscriptions.reduce(0) { $0 + $1.nodes.count }
        let subscriptionsValue = [subscriptions > 0 ? Format.plural(subscriptions, L("подписка"), L("подписки"), L("подписок")) : nil,
                                  Format.plural(servers, L("сервер"), L("сервера"), L("серверов"))].compactMap { $0 }.joined(separator: " · ")
        let tiles: [SettingsTile] = [
            SettingsTile(symbol: "wifi", title: L("Подключение"), value: "Kill switch " + (Prefs.killSwitch ? L("включён") : L("выключен"))) { [weak self] in
                self?.push(NetworkSettingsViewController(.connection))
            },
            SettingsTile(symbol: "arrow.triangle.branch", title: L("Правила"),
                         value: Format.plural(Prefs.ruleGroups.count, L("группа"), L("группы"), L("групп"))) { [weak self] in self?.push(RulesViewController()) },
            SettingsTile(symbol: "network", title: "DNS", value: DNSViewController.currentTitle) { [weak self] in self?.push(DNSViewController()) },
            SettingsTile(symbol: "shield.lefthalf.filled", title: L("Реклама"), value: Prefs.adBlocking ? L("блокируется") : L("выключена")) { [weak self] in
                self?.push(AdBlockViewController())
            },
            SettingsTile(symbol: "folder", title: L("Подписки"), value: subscriptionsValue, wide: true) { [weak self] in self?.push(SubscriptionsViewController()) },
        ]
        let rest: [SettingsTile] = [
            SettingsTile(symbol: "paintpalette", title: L("Внешний вид")) { [weak self] in self?.push(AppearanceViewController.page()) },
            SettingsTile(symbol: "externaldrive.badge.icloud", title: L("Резервные копии")) { [weak self] in self?.push(BackupViewController()) },
            SettingsTile(symbol: "doc.text.magnifyingglass", title: L("Журнал службы")) { [weak self] in self?.push(ServiceLogViewController()) },
            SettingsTile(symbol: "lock", title: L("Конфиденциальность")) { [weak self] in self?.push(PrivacyViewController()) },
            SettingsTile(symbol: "info.circle", title: L("О приложении")) { [weak self] in self?.push(AboutViewController()) },
        ]
        if look.quiet { return buildQuiet(look, security: security, subscriptions: subscriptionsValue) }
        let chips = SettingsLook.chips
        let width = max(200, tableView.bounds.width - 40)
        let restHeight = SettingsRestView.height(rest, width: width, look: look, chips: chips)
        var sections = [FormSection([.plain(height: SettingsTilesView.height) { SettingsTilesView(tiles, look: look) }])]
        if !security.isEmpty { sections.append(FormSection(security)) }
        sections.append(FormSection([.plain(height: restHeight) { SettingsRestView(rest, look: look, chips: chips, version: AboutViewController.version) }]))
        return sections
    }

    /// PTLab 2.74: А (a flat list in groups), В (a summary card and a list) or Е (the
    /// groups behind a switch) — every page in its group, nothing as tiles.
    private func buildQuiet(_ look: SettingsLook, security: [FormRow], subscriptions: String) -> [FormSection] {
        let network: [SettingsTile] = [
            SettingsTile(symbol: "wifi", title: L("Подключение"), value: "Kill switch", state: Prefs.killSwitch) { [weak self] in
                self?.push(NetworkSettingsViewController(.connection))
            },
            SettingsTile(symbol: "shield.lefthalf.filled", title: L("Блокировка рекламы"), value: Prefs.adBlocking ? L("включена") : L("выключена"),
                         state: Prefs.adBlocking) { [weak self] in self?.push(AdBlockViewController()) },
            SettingsTile(symbol: "network", title: "DNS", value: DNSViewController.currentTitle) { [weak self] in self?.push(DNSViewController()) },
            SettingsTile(symbol: "arrow.triangle.branch", title: L("Правила"),
                         value: Format.plural(Prefs.ruleGroups.count, L("группа"), L("группы"), L("групп"))) { [weak self] in self?.push(RulesViewController()) },
        ]
        let data: [SettingsTile] = [
            SettingsTile(symbol: "folder", title: L("Подписки"), value: subscriptions) { [weak self] in self?.push(SubscriptionsViewController()) },
            SettingsTile(symbol: "externaldrive.badge.icloud", title: L("Резервные копии")) { [weak self] in self?.push(BackupViewController()) },
        ]
        let app: [SettingsTile] = [
            SettingsTile(symbol: "paintpalette", title: L("Внешний вид")) { [weak self] in self?.push(AppearanceViewController.page()) },
            SettingsTile(symbol: "hand.raised", title: L("Конфиденциальность")) { [weak self] in self?.push(PrivacyViewController()) },
            SettingsTile(symbol: "doc.text.magnifyingglass", title: L("Журнал службы")) { [weak self] in self?.push(ServiceLogViewController()) },
            SettingsTile(symbol: "info.circle", title: L("О приложении")) { [weak self] in self?.push(AboutViewController()) },
        ]
        let groups = [(L("Сеть"), network), (L("Данные"), data), (L("Приложение"), app)]
        var sections: [FormSection] = []
        func card(_ items: [SettingsTile], header: (String, String)? = nil) {
            let style = look
            let height = SettingsFormCard.height(items, style: style, header: header != nil)
            sections.append(FormSection([.plain(height: height) { SettingsFormCard(items, style: style, header: header) }]))
        }
        func add(_ items: [SettingsTile], header: String?, card: Bool, leader: Bool = false, icons: Bool = true) {
            let height = SettingsQuietList.height(items, header: header, card: card)
            sections.append(FormSection([.plain(height: height) { SettingsQuietList(items, header: header, card: card, leader: leader, icons: icons) }]))
        }
        switch look {
        case .summary:
            add(network + [data[0]], header: nil, card: true, leader: true, icons: false)
            add([data[1]] + app, header: L("Ещё"), card: false)
        case .sections:
            let index = min(max(SettingsLook.section, 0), groups.count - 1)
            sections.append(FormSection([.plain(height: SettingsSegments.height) {
                SettingsSegments(groups.map(\.0), selected: index) { [weak self] chosen in
                    SettingsLook.section = chosen
                    Haptics.tap()
                    self?.rebuild()
                }
            }]))
            add(groups[index].1, header: nil, card: true)
        case .glyphs, .twoLine, .pills:
            for (_, items) in groups { card(items) }
        case .hero:
            let both = Prefs.killSwitch && Prefs.adBlocking
            let summary: String
            if both {
                summary = L("Kill switch и блокировка рекламы включены")
            } else if Prefs.killSwitch {
                summary = L("Kill switch включён")
            } else if Prefs.adBlocking {
                summary = L("Блокировка рекламы включена")
            } else {
                summary = L("Kill switch и блокировка рекламы выключены")
            }
            let chips = ["DNS " + DNSViewController.currentTitle, network[3].value]
            sections.append(FormSection([.plain(height: SettingsFormHero.height) {
                SettingsFormHero(top: subscriptions, title: summary, chips: chips) { [weak self] in self?.push(SubscriptionsViewController()) }
            }]))
            card(network + data)
            card(app)
        case .groupHead:
            let signs = ["globe", "tray.full", "square.grid.2x2"]
            for (index, group) in groups.enumerated() { card(group.1, header: (signs[index], group.0)) }
        default:
            for (title, items) in groups { add(items, header: title, card: false) }
        }
        if !security.isEmpty { sections.append(FormSection(security)) }
        let version = AboutViewController.version
        sections.append(FormSection([.plain(height: 30) {
            let label = UILabel(version, font: Theme.font(12.5), color: .tertiaryLabel)
            let box = UIView()
            box.addSubview(label)
            label.pin(to: box, insets: UIEdgeInsets(top: 4, left: 4, bottom: 4, right: 4))
            return box
        }]))
        return sections
    }

    override func build() -> [FormSection] {
        // PTLab 2.80: the settings variants on the app's rounded rows (`TrialSettings`).
        if Trial.settings != .off {
            wallpaper?.removeFromSuperview()
            wallpaper = nil
            tableView.backgroundView = nil
            // 4.0.1 (the owner): on Home's background, which lies under both pages.
            tableView.backgroundColor = .clear
            navigationController?.view.backgroundColor = .clear
            // 2.91 (the owner: too far below the bar): the first capsule closer to it.
            if tableView.contentInset.top != -22 { tableView.contentInset.top = -22 }
            // PTLab 3.25 (the owner: from the top screen the picker opened only on the second
            // tap): shown from this page again, as before 3.24.
            return TrialSettings.build(push: { [weak self] in self?.push($0) }, host: { [weak self] in self }, rebuild: { [weak self] in self?.rebuild() })
        }
        if Self.tiles { return buildTiles() }
        // 3.5 (the owner's choice): grouped by what they do; the network page
        // («Сеть и безопасность») is split into its parts.
        // 3.5.23 (the owner): «Язык» is in «Внешний вид»; «Обновление подписок» in
        // «Управление подписками»; «Сетевая активность» is gone (HWID went to
        // «Конфиденциальность», the rest is said there); «Подключение» and
        // «Резервные копии» together; «Конфиденциальность» between the log and
        // «О приложении»; the app lock is gone (shown only while it is on, to turn it off).
        var security: [FormRow] = []
        if Prefs.appLock {
            security.append(.symbol("lock", .toggle(title: L("Блокировка приложения"), get: { Prefs.appLock }, set: { [weak self] in Prefs.appLock = $0; self?.rebuild() })))
        }
        return [
            FormSection([
                .link(symbol: "paintpalette", title: L("Внешний вид")) { [weak self] in self?.push(AppearanceViewController.page()) },
            ]),
            FormSection([
                .link(symbol: "folder", title: L("Управление подписками")) { [weak self] in self?.push(SubscriptionsViewController()) },
                // 3.8 (the owner): under «Управление подписками», in one group.
                .link(symbol: "externaldrive.badge.icloud", title: L("Резервные копии")) { [weak self] in self?.push(BackupViewController()) },
            ]),
            // 3.7 beta 4 (the owner): «Подключение» and «Правила» together; «Резервные
            // копии», «Журнал службы», «Конфиденциальность» and «О приложении» together.
            FormSection(security + [
                .link(symbol: "wifi", title: L("Подключение")) { [weak self] in self?.push(NetworkSettingsViewController(.connection)) },
                // 3.8 beta 4 (the owner): out of «Подключение», between it and «Правила».
                .link(symbol: "shield.lefthalf.filled", title: L("Блокировка рекламы")) { [weak self] in self?.push(AdBlockViewController()) },
                // 3.8.4 (the owner): between «Блокировка рекламы» and «Правила».
                .link(symbol: "network", title: "DNS") { [weak self] in self?.push(DNSViewController()) },
                .link(symbol: "arrow.triangle.branch", title: L("Правила")) { [weak self] in self?.push(RulesViewController()) },
            ]),
            FormSection(footer: AboutViewController.version, [
                .link(symbol: "doc.text.magnifyingglass", title: L("Журнал службы")) { [weak self] in self?.push(ServiceLogViewController()) },
                .link(symbol: "hand.raised", title: L("Конфиденциальность")) { [weak self] in self?.push(PrivacyViewController()) },
                .link(symbol: "info.circle", title: L("О приложении")) { [weak self] in self?.push(AboutViewController()) },
            ]),
        ]
    }
}

/// PTLab 2.70: one tile of the settings — its sign, name and value.
struct SettingsTile {
    let symbol: String
    let title: String
    let value: String
    var wide = false
    /// PTLab 2.74: on or off (a green or grey dot before the value), nil where it has no state.
    var state: Bool?
    let action: () -> Void

    init(symbol: String, title: String, value: String = "", wide: Bool = false, state: Bool? = nil, action: @escaping () -> Void) {
        self.symbol = symbol
        self.title = title
        self.value = value
        self.wide = wide
        self.state = state
        self.action = action
    }
}

/// PTLab 2.72 (the owner chose 1 «Стекло» and 4 «Контурный» of the mock-ups, to switch
/// between): how the tiles and the rest look.
enum SettingsLook: String {
    /// On Home's background; tiles and rows the see-through plates of Home's buttons.
    case glass
    /// A near-white page; tiles only outlined, the sign in a pale circle of the accent.
    case outline
    /// PTLab 2.73 (the owner: «more variants»): solid cards, each sign on a square of
    /// the accent; the rest as small tiles three to a row, not a list.
    case solid
    /// The value first, large (the state at a glance), the name small over it, a dot
    /// of the state; the rest as chips.
    case dashboard
    /// PTLab 2.74 (the owner chose А, В and Е of the mock-ups): a flat list in three
    /// groups by what they do (network, data, the app), the value on the right in grey.
    case list
    /// A quiet summary card on top (name ···· value), a plain list under it.
    case summary
    /// A switch «Сеть · Данные · Приложение» on top; under it only that group.
    case sections
    /// Each tile tinted with the accent, its sign in the accent; the rest a quiet list
    /// with lines between, no plates.
    case accent
    /// PTLab 2.75 (the owner chose 1–5 of the forms' mock-ups): the form's cards made the
    /// app's own. 1: grey signs with no squares, the value on the right.
    case glyphs
    /// 2: the state in grey under the name; no chevrons.
    case twoLine
    /// 3: a summary card on top (subscription, what is on, chips), plain groups under it.
    case hero
    /// 4: the group's name as the card's first row with one square sign; rows without signs.
    case groupHead
    /// 5: rows with a state get the square sign and a green or grey pill; the rest a grey sign.
    case pills

    static let key = "pt.lab.tileStyle"
    /// The rest as chips in a few lines (mock-up 3), not a list.
    static let chipsKey = "pt.lab.settingsChips"

    static var current: SettingsLook {
        // PTLab 2.81 (the owner): the lab runs as the release does.
        .glass
    }

    static var chips: Bool {
        // PTLab 2.81 (the owner): the lab runs as the release does.
        false
    }

    /// The rest drawn this look's own way (not the list or the chips switch).
    var restOwn: Bool { self == .solid || self == .dashboard || self == .accent }

    /// А, В, Е: the whole page is quiet lists, no tiles.
    var quiet: Bool { self == .list || self == .summary || self == .sections || form }

    /// 1–5 of the forms' mock-ups: cards of the form's colour.
    var form: Bool { [.glyphs, .twoLine, .hero, .groupHead, .pills].contains(self) }

    /// The quiet looks' card: barely off the background.
    static let quietCard = UIColor { $0.userInterfaceStyle == .dark ? UIColor.white.withAlphaComponent(0.055) : UIColor.black.withAlphaComponent(0.035) }

    /// Е: the group shown (0 network, 1 data, 2 the app).
    static var section = 0

    /// The tiles' corner.
    var radius: CGFloat {
        switch self {
        case .glass: return 24
        case .outline, .solid, .accent: return 18
        case .dashboard: return 20
        case .list, .summary, .sections: return 18
        case .glyphs, .twoLine, .hero, .groupHead, .pills: return 20
        }
    }

    static let outlineEdge = UIColor { $0.userInterfaceStyle == .dark ? UIColor.white.withAlphaComponent(0.14) : UIColor(red: 0.89, green: 0.9, blue: 0.92, alpha: 1) }
    static let outlinePage = UIColor { $0.userInterfaceStyle == .dark ? .black : UIColor(red: 0.985, green: 0.985, blue: 0.99, alpha: 1) }

    /// The plate of a tile or a row in this look.
    @MainActor
    func plate(on control: UIView, radius: CGFloat) {
        switch self {
        case .glass:
            let glass = ControlGlassView(circle: false, opacityKey: Prefs.serverOpacityKey)
            glass.cornerRadius = radius
            control.insertSubview(glass, at: 0)
            glass.pin(to: control)
        case .outline:
            control.layer.cornerRadius = radius
            control.layer.cornerCurve = .continuous
            control.layer.borderWidth = 1.5
            control.layer.borderColor = Self.outlineEdge.resolvedColor(with: control.traitCollection).cgColor
            if #available(iOS 17.0, *) {
                control.registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: UIView, _: UITraitCollection) in
                    view.layer.borderColor = Self.outlineEdge.resolvedColor(with: view.traitCollection).cgColor
                }
            }
        case .solid, .dashboard:
            control.backgroundColor = Theme.card
            control.layer.cornerRadius = radius
            control.layer.cornerCurve = .continuous
        case .accent:
            control.backgroundColor = Theme.accent.withAlphaComponent(0.13)
            control.layer.cornerRadius = radius
            control.layer.cornerCurve = .continuous
        case .glyphs, .twoLine, .hero, .groupHead, .pills:
            control.backgroundColor = FormViewController.cellColor
            control.layer.cornerRadius = radius
            control.layer.cornerCurve = .continuous
        case .list, .summary, .sections:
            control.backgroundColor = Self.quietCard
            control.layer.cornerRadius = radius
            control.layer.cornerCurve = .continuous
        }
    }

    /// The sign: plain in the glass look, in a pale circle of the accent when outlined.
    @MainActor
    func sign(_ symbol: String, size: CGFloat) -> UIView {
        let icon = UIImageView(image: UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: size, weight: .medium)))
        icon.contentMode = .center
        switch self {
        case .glass:
            icon.tintColor = .label
            icon.setContentHuggingPriority(.required, for: .horizontal)
            return icon
        case .outline:
            icon.tintColor = Theme.accentInk
            let circle = UIView()
            circle.backgroundColor = Theme.accent.withAlphaComponent(0.1)
            circle.layer.cornerRadius = 17
            circle.addSubview(icon)
            icon.pin(to: circle)
            NSLayoutConstraint.activate([circle.widthAnchor.constraint(equalToConstant: 34), circle.heightAnchor.constraint(equalToConstant: 34)])
            return circle
        case .solid:
            // The form's square of the accent (its sign white or dark by the accent).
            let square = UIImageView(image: FormViewController.icon(symbol))
            square.setContentHuggingPriority(.required, for: .horizontal)
            return square
        case .dashboard:
            icon.tintColor = .secondaryLabel
            icon.setContentHuggingPriority(.required, for: .horizontal)
            return icon
        case .list, .summary, .sections, .glyphs, .twoLine, .hero, .groupHead, .pills:
            icon.tintColor = .secondaryLabel
            icon.setContentHuggingPriority(.required, for: .horizontal)
            return icon
        case .accent:
            icon.tintColor = Theme.accentInk
            icon.setContentHuggingPriority(.required, for: .horizontal)
            return icon
        }
    }

}

/// A tappable plate: haptic tap, the action.
@MainActor
private func settingsControl(_ title: String, value: String?, action: @escaping () -> Void) -> TapControl {
    let control = TapControl()
    control.accessibilityLabel = title
    control.accessibilityValue = value
    control.accessibilityTraits = .button
    control.isAccessibilityElement = true
    control.onTap = {
        Haptics.tap()
        action()
    }
    return control
}

/// PTLab 2.70: the tiles in twos; a wide one takes a row of its own.
final class SettingsTilesView: UIView {
    static let tileHeight: CGFloat = 96
    static let wideHeight: CGFloat = 66
    static let gap: CGFloat = 10
    static var height: CGFloat { tileHeight * 2 + wideHeight + gap * 2 }

    init(_ tiles: [SettingsTile], look: SettingsLook) {
        super.init(frame: .zero)
        var rows: [UIView] = []
        var pending: [UIView] = []
        for tile in tiles {
            let view = Self.tile(tile, look: look)
            if tile.wide {
                view.heightAnchor.constraint(equalToConstant: Self.wideHeight).isActive = true
                rows.append(view)
            } else {
                view.heightAnchor.constraint(equalToConstant: Self.tileHeight).isActive = true
                pending.append(view)
                if pending.count == 2 {
                    let pair = UIStackView(.horizontal, spacing: Self.gap, alignment: .fill, pending)
                    pair.distribution = .fillEqually
                    rows.append(pair)
                    pending = []
                }
            }
        }
        if !pending.isEmpty { rows.append(UIStackView(.horizontal, spacing: Self.gap, alignment: .fill, pending + [UIView()])) }
        let stack = UIStackView(.vertical, spacing: Self.gap, alignment: .fill, rows)
        addSubview(stack)
        stack.pin(to: self, insets: .zero)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    private static func tile(_ tile: SettingsTile, look: SettingsLook) -> UIView {
        let control = settingsControl(tile.title, value: tile.value, action: tile.action)
        look.plate(on: control, radius: look.radius)
        let icon = look.sign(tile.symbol, size: look == .glass ? 20 : 16)
        let title = UILabel(tile.title, font: Theme.font(15.5, .semibold))
        title.adjustsFontSizeToFitWidth = true
        title.minimumScaleFactor = 0.8
        let value = UILabel(tile.value, font: Theme.font(12.5), color: .secondaryLabel)
        value.lineBreakMode = .byTruncatingTail
        var texts = UIStackView(.vertical, spacing: 2, alignment: .leading, [title, value])
        switch look {
        case .dashboard:
            // The value first, large; the name small over it.
            title.font = Theme.font(12.5, .medium)
            title.textColor = .secondaryLabel
            value.font = Theme.font(tile.wide ? 16 : 17, .semibold)
            value.textColor = Theme.text
            value.adjustsFontSizeToFitWidth = true
            value.minimumScaleFactor = 0.7
            texts = UIStackView(.vertical, spacing: 3, alignment: .leading, [title, value])
        default:
            break
        }
        let content: UIStackView
        if tile.wide {
            let chevron = UIImageView(image: UIImage(systemName: "chevron.right", withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold)))
            chevron.tintColor = .tertiaryLabel
            content = UIStackView(.horizontal, spacing: 12, alignment: .center, [icon, texts, UIView(), chevron])
        } else if look == .dashboard, let on = Self.state(of: tile) {
            // A dot of the state beside the sign: green on, grey off.
            let dot = UIView()
            dot.backgroundColor = on ? .systemGreen : .tertiaryLabel
            dot.layer.cornerRadius = 4
            NSLayoutConstraint.activate([dot.widthAnchor.constraint(equalToConstant: 8), dot.heightAnchor.constraint(equalToConstant: 8)])
            let top = UIStackView(.horizontal, spacing: 0, alignment: .center, [icon, UIView(), dot])
            content = UIStackView(.vertical, spacing: 0, alignment: .fill, [top, UIView(), texts])
        } else {
            content = UIStackView(.vertical, spacing: 0, alignment: .leading, [icon, UIView(), texts])
        }
        content.isUserInteractionEnabled = false
        control.addSubview(content)
        content.pin(to: control, insets: UIEdgeInsets(top: 13, left: 13, bottom: 12, right: 14))
        return control
    }
}

extension SettingsTilesView {
    /// `dashboard`: whether a tile's thing is on (Kill switch, ads blocked), nil where it has no state.
    fileprivate static func state(of tile: SettingsTile) -> Bool? {
        switch tile.symbol {
        case "wifi": return Prefs.killSwitch
        case "shield.lefthalf.filled": return Prefs.adBlocking
        default: return nil
        }
    }
}

/// PTLab 2.72: the rest of the settings — a list (capsules in the glass look, quiet rows
/// with grey signs when outlined) or chips in a few lines (mock-up 3); the version under it.
final class SettingsRestView: UIView {
    static let rowHeight: CGFloat = 48
    static let chipHeight: CGFloat = 38
    static let gridHeight: CGFloat = 76
    private var chips: [TapControl] = []
    private let chipsMode: Bool
    private let footer: UILabel

    static func height(_ items: [SettingsTile], width: CGFloat, look: SettingsLook, chips: Bool) -> CGFloat {
        let tail: CGFloat = 34
        switch look {
        case .solid:
            let lines = CGFloat((items.count + 2) / 3)
            return lines * gridHeight + (lines - 1) * 10 + tail
        case .accent:
            return CGFloat(items.count) * rowHeight + tail
        case .list, .summary, .sections, .glyphs, .twoLine, .hero, .groupHead, .pills:
            return 0
        case .dashboard:
            return height(items, width: width, look: .glass, chips: true)
        case .glass, .outline:
            break
        }
        if !chips {
            let header: CGFloat = look == .outline ? 28 : 0
            let gap: CGFloat = look == .glass ? 8 : 0
            return header + CGFloat(items.count) * rowHeight + CGFloat(max(0, items.count - 1)) * gap + tail
        }
        var x: CGFloat = 0, lines: CGFloat = 1
        for item in items {
            let w = chipWidth(item)
            if x > 0, x + w > width { lines += 1; x = 0 }
            x += w + 8
        }
        return lines * chipHeight + (lines - 1) * 8 + tail
    }

    private static func chipWidth(_ item: SettingsTile) -> CGFloat {
        ceil((item.title as NSString).size(withAttributes: [.font: Theme.font(14)]).width) + 13 + 16 + 7 + 13
    }

    init(_ items: [SettingsTile], look: SettingsLook, chips: Bool, version: String) {
        let chips = look == .dashboard ? true : (look.restOwn ? false : chips)
        chipsMode = chips
        footer = UILabel(version, font: Theme.font(12.5), color: .tertiaryLabel)
        var made: [TapControl] = []
        super.init(frame: .zero)
        if look == .solid {
            buildGrid(items)
            return
        }
        if look == .accent {
            buildLines(items, look: look)
            return
        }
        if chips {
            for item in items {
                let control = settingsControl(item.title, value: nil, action: item.action)
                look.plate(on: control, radius: Self.chipHeight / 2)
                let icon = UIImageView(image: UIImage(systemName: item.symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 14, weight: .medium)))
                icon.tintColor = look == .glass ? .label : Theme.accentInk
                let label = UILabel(item.title, font: Theme.font(14))
                let line = UIStackView(.horizontal, spacing: 7, alignment: .center, [icon, label])
                line.isUserInteractionEnabled = false
                control.addSubview(line)
                line.pin(to: control, insets: UIEdgeInsets(top: 0, left: 13, bottom: 0, right: 13))
                addSubview(control)
                control.bounds.size = CGSize(width: Self.chipWidth(item), height: Self.chipHeight)
                made.append(control)
            }
            self.chips = made
            addSubview(footer)
            return
        }
        var rows: [UIView] = []
        if look == .outline {
            let header = UILabel(L("Прочее").uppercased(), font: Theme.font(11.5, .medium), color: .secondaryLabel)
            header.heightAnchor.constraint(equalToConstant: 28).isActive = true
            rows.append(header)
        }
        for item in items {
            let control = settingsControl(item.title, value: nil, action: item.action)
            if look == .glass { look.plate(on: control, radius: Self.rowHeight / 2) }
            let icon = UIImageView(image: UIImage(systemName: item.symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 16, weight: .regular)))
            icon.tintColor = look == .glass ? .label : .secondaryLabel
            icon.contentMode = .center
            icon.widthAnchor.constraint(equalToConstant: 24).isActive = true
            let label = UILabel(item.title, font: Theme.font(16))
            let chevron = UIImageView(image: UIImage(systemName: "chevron.right", withConfiguration: UIImage.SymbolConfiguration(pointSize: 12, weight: .semibold)))
            chevron.tintColor = .tertiaryLabel
            let line = UIStackView(.horizontal, spacing: 12, alignment: .center, [icon, label, UIView(), chevron])
            line.isUserInteractionEnabled = false
            control.addSubview(line)
            line.pin(to: control, insets: UIEdgeInsets(top: 0, left: look == .glass ? 16 : 4, bottom: 0, right: 16))
            control.heightAnchor.constraint(equalToConstant: Self.rowHeight).isActive = true
            rows.append(control)
        }
        footer.heightAnchor.constraint(equalToConstant: 26).isActive = true
        rows.append(footer)
        let stack = UIStackView(.vertical, spacing: look == .glass ? 8 : 0, alignment: .fill, rows)
        stack.setCustomSpacing(8, after: rows[rows.count - 2])
        addSubview(stack)
        stack.pin(to: self, insets: .zero)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    /// `solid`: small tiles three to a row — the sign on its square over the name.
    private func buildGrid(_ items: [SettingsTile]) {
        var lines: [UIView] = []
        var index = 0
        while index < items.count {
            let cells: [UIView] = (0 ..< 3).map { offset in
                guard index + offset < items.count else { return UIView() }
                let item = items[index + offset]
                let control = settingsControl(item.title, value: nil, action: item.action)
                SettingsLook.solid.plate(on: control, radius: 16)
                let sign = UIImageView(image: FormViewController.icon(item.symbol))
                let label = UILabel(item.title, font: Theme.font(12.5, .medium), lines: 2)
                label.textAlignment = .center
                label.adjustsFontSizeToFitWidth = true
                label.minimumScaleFactor = 0.8
                let column = UIStackView(.vertical, spacing: 6, alignment: .center, [sign, label])
                column.isUserInteractionEnabled = false
                control.addSubview(column)
                column.translatesAutoresizingMaskIntoConstraints = false
                NSLayoutConstraint.activate([
                    column.centerYAnchor.constraint(equalTo: control.centerYAnchor),
                    column.leadingAnchor.constraint(equalTo: control.leadingAnchor, constant: 6),
                    column.trailingAnchor.constraint(equalTo: control.trailingAnchor, constant: -6),
                ])
                return control
            }
            let line = UIStackView(.horizontal, spacing: 10, alignment: .fill, cells)
            line.distribution = .fillEqually
            line.heightAnchor.constraint(equalToConstant: Self.gridHeight).isActive = true
            lines.append(line)
            index += 3
        }
        footer.heightAnchor.constraint(equalToConstant: 26).isActive = true
        lines.append(footer)
        let stack = UIStackView(.vertical, spacing: 10, alignment: .fill, lines)
        addSubview(stack)
        stack.pin(to: self, insets: .zero)
    }

    /// `accent`: the sign in the accent, a hairline between, no plates.
    private func buildLines(_ items: [SettingsTile], look: SettingsLook) {
        var rows: [UIView] = []
        for (index, item) in items.enumerated() {
            let control = settingsControl(item.title, value: nil, action: item.action)
            let line: UIStackView
            do {
                let icon = UIImageView(image: UIImage(systemName: item.symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 16, weight: .medium)))
                icon.tintColor = Theme.accentInk
                icon.contentMode = .center
                icon.widthAnchor.constraint(equalToConstant: 24).isActive = true
                let label = UILabel(item.title, font: Theme.font(16))
                let chevron = UIImageView(image: UIImage(systemName: "chevron.right", withConfiguration: UIImage.SymbolConfiguration(pointSize: 12, weight: .semibold)))
                chevron.tintColor = .tertiaryLabel
                line = UIStackView(.horizontal, spacing: 12, alignment: .center, [icon, label, UIView(), chevron])
            }
            line.isUserInteractionEnabled = false
            control.addSubview(line)
            line.pin(to: control, insets: UIEdgeInsets(top: 0, left: 4, bottom: 0, right: 8))
            control.heightAnchor.constraint(equalToConstant: Self.rowHeight).isActive = true
            if index < items.count - 1 {
                let rule = DottedRule(dotted: false)
                rule.isUserInteractionEnabled = false
                control.addSubview(rule)
                rule.translatesAutoresizingMaskIntoConstraints = false
                NSLayoutConstraint.activate([
                    rule.leadingAnchor.constraint(equalTo: control.leadingAnchor, constant: 40),
                    rule.trailingAnchor.constraint(equalTo: control.trailingAnchor),
                    rule.bottomAnchor.constraint(equalTo: control.bottomAnchor),
                    rule.heightAnchor.constraint(equalToConstant: 1),
                ])
            }
            rows.append(control)
        }
        footer.heightAnchor.constraint(equalToConstant: 26).isActive = true
        rows.append(footer)
        let stack = UIStackView(.vertical, spacing: 0, alignment: .fill, rows)
        stack.setCustomSpacing(8, after: rows[rows.count - 2])
        addSubview(stack)
        stack.pin(to: self, insets: .zero)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard chipsMode else { return }
        var x: CGFloat = 0, y: CGFloat = 0
        for chip in chips {
            let w = chip.bounds.width
            if x > 0, x + w > bounds.width { x = 0; y += Self.chipHeight + 8 }
            chip.frame = CGRect(x: x, y: y, width: w, height: Self.chipHeight)
            x += w + 8
        }
        footer.frame = CGRect(x: 4, y: y + Self.chipHeight + 8, width: bounds.width - 8, height: 26)
    }
}

/// «Внешний вид». 3.5.23 (the owner): every colour in «Цвета» — each opens the
/// colour panel with its own «Сбросить»; nothing applies until the ✓ at the top
/// right (it shows while something is changed); «Сбросить всё» at the bottom. The
/// card background's density is under «Фон»; the background is a colour, not a switch.
final class AppearanceViewController: ColorsViewController {
    override init() { super.init(title: L("Внешний вид"), background: true) }

    /// PTLab 3.41: the new page where it is on.
    static func page() -> UIViewController { Trial.appearance ? LookViewController() : AppearanceViewController() }

    override func build() -> [FormSection] {
        [
            FormSection([
                .picker(title: L("Интерфейс"), options: [("modern", L("Современный")), ("classic", L("Классика"))], get: { Prefs.style.rawValue },
                        set: { Prefs.style = InterfaceStyle(rawValue: $0) ?? .minimal }),
                .picker(title: L("Оформление"), options: [("system", L("Системная")), ("light", L("Светлая")), ("dark", L("Тёмная"))], get: { Prefs.theme }, set: { Prefs.theme = $0 }),
                // 3.5.23 (the owner): the language is here, not a page of its own.
                .picker(title: L("Язык"), options: [("system", L("Системный")), ("ru", "Русский"), ("en", "English")], get: { Prefs.language }, set: { Prefs.language = $0 }),
                .note(L("Системный — язык устройства: русский на русском iPhone, иначе английский.")),
            ]),
            FormSection(L("Цвета"), footer: L("Цвет выбирается для темы, которая сейчас включена: светлой или тёмной. Пока для другой темы свой цвет не выбран, она берёт этот же."), colorRows()),
            FormSection(L("Фон"), [
                // 3.5.24 (the owner): the background — one colour or a gradient — on its own page with a preview.
                .swatch(title: L("Цвет фона"), image: { [weak self] in self?.backgroundSwatch() ?? UIImage() }) { [weak self] in
                    guard let self else { return }
                    self.navigationController?.pushViewController(BackgroundViewController(owner: self), animated: true)
                },
                .toggle(title: L("AMOLED — чёрный фон в тёмной теме"), get: { Prefs.amoled }, set: { Prefs.amoled = $0 }),
                .note(L("Фон главной и аналитики в тёмной теме: чёрный, а без AMOLED — тёмно-серый. Свой цвет фона задаётся в «Цветах».")),
                // 3.5 beta 2 (the owner): how solid the analytics cards are.
                .slider(title: L("Плотность карточек аналитики"), get: { Prefs.cardFill }, set: { Prefs.cardFill = $0 }),
            ]),
            fontSection(),
            FormSection([
                .picker(title: L("Панель серверов"), options: [("header", L("Заголовок слева")), ("bottom", L("Действия снизу")), ("search", L("Поиск в шапке"))],
                        get: { Prefs.serversLayout }, set: { Prefs.serversLayout = $0 }),
                .note(L("«Заголовок слева» — заголовок и кнопки сверху; «Действия снизу» — кнопки в панели внизу; «Поиск в шапке» — поиск сверху, сортировка сегментами.")),
            ]),
            FormSection([
                .link(symbol: "drop", title: L("Стекло и прозрачность")) { [weak self] in self?.navigationController?.pushViewController(GlassSettingsViewController(), animated: true) },
            ]),
            // 3.5.24 (the owner): apart from the glass.
            FormSection(L("Другое"), [
                .toggle(title: L("Только иконки вкладок"), get: { Prefs.hideTabLabels }, set: { Prefs.hideTabLabels = $0 }),
            ]),
            FormSection([
                .button(title: L("Сбросить всё"), destructive: true) { [weak self] in self?.confirmResetAll() },
            ]),
        ]
    }

    private func confirmResetAll() {
        let alert = UIAlertController(title: L("Сбросить всё?"), message: L("Цвета, фон, шрифт, стекло и прозрачность вернутся к исходным."), preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: L("Отмена"), style: .cancel))
        alert.addAction(UIAlertAction(title: L("Сбросить"), style: .destructive) { [weak self] _ in self?.resetAll() })
        present(alert, animated: true)
    }

    private func resetAll() {
        discardChanges()
        // 3.10: both themes' colours go (each theme has its own now).
        Prefs.resetThemedColors()
        Prefs.resetBackgrounds()
        Prefs.cardFill = Prefs.defaultCardFill
        Prefs.amoled = true
        Prefs.fontName = ""
        Prefs.fontFile = nil
        Prefs.glassStyle = Prefs.defaultGlassStyle
        for key in [Prefs.glassOpacityKey, Prefs.buttonOpacityKey, Prefs.serverOpacityKey] { Prefs.setOpacity(Prefs.defaultOpacity, key) }
        rebuild()
    }
}

/// The glass and its transparency (3.5: its own page, it was on «Внешний вид»).
final class GlassSettingsViewController: FormViewController {
    init() { super.init(title: L("Стекло и прозрачность")) }

    override func build() -> [FormSection] {
        func slider(_ title: String, _ key: String) -> FormRow {
            .slider(title: title, get: { Prefs.opacity(key) }, set: { Prefs.setOpacity($0, key) })
        }
        return [
            FormSection([
                .picker(title: L("Стекло"), options: [("clear", L("Чистое")), ("regular", L("Блюр")), ("tinted", "Tinted")], get: { Prefs.glassStyle }, set: { Prefs.glassStyle = $0 }),
            ]),
            FormSection(L("Прозрачность стекла"), [
                slider(L("Весь интерфейс"), Prefs.glassOpacityKey),
                slider(L("Кнопка подключения"), Prefs.buttonOpacityKey),
                slider(L("Выбранный сервер"), Prefs.serverOpacityKey),
            ]),
        ]
    }
}

final class LanguageViewController: FormViewController {
    init() { super.init(title: L("Язык")) }

    override func build() -> [FormSection] {
        [FormSection(footer: L("Системный — язык устройства: русский на русском iPhone, иначе английский."), [
            .check(title: L("Системный"), selected: { Prefs.language == "system" }, action: { Prefs.language = "system" }),
            .check(title: "Русский", selected: { Prefs.language == "ru" }, action: { Prefs.language = "ru" }),
            .check(title: "English", selected: { Prefs.language == "en" }, action: { Prefs.language = "en" }),
        ])]
    }
}

/// The network settings, one part per page (3.5: they were one long page,
/// «Сеть и безопасность»; the app lock went to the settings root).
final class NetworkSettingsViewController: FormViewController {
    enum Part {
        case updates, connection, routing, ping

        var title: String {
            switch self {
            case .updates: return L("Обновление подписок")
            case .connection: return L("Подключение")
            case .routing: return L("Маршрутизация и DNS")
            case .ping: return L("Пинг")
            }
        }
    }

    private let part: Part

    init(_ part: Part) {
        self.part = part
        super.init(title: part.title)
        accented = part == .connection && Trial.pages
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        // Back from «Мои сети»: how many there are.
        if accented { rebuild() }
    }

    private var modeNote: String {
        switch Prefs.pingMode {
        case "classic":
            return L("Классика: активный узел проверяется по HTTPS раз в минуту. Список: generate_204 по HTTPS через каждый узел, до 8 одновременно, ожидание до 5 с; без VPN — то же ядром приложения, 4 с, до 10 одновременно. Не уложившийся по времени узел сразу проверяется ещё раз.")
        case "alternative":
            return L("Альтернативный: короткая HTTP-проверка через узел, до 12 одновременно, ожидание до 2,5 с; без VPN — ядром приложения. HTTP-проверка не подтверждает доступность HTTPS-сайтов.")
        default:
            return L("Основной: generate_204 через каждый узел подключённой подписки (4 с), до 20 одновременно. Серверы остальных подписок и все серверы без VPN проверяет ядро приложения: generate_204 через каждый сервер (4 с), до 10 одновременно; с VPN их задержка включает туннель. Не уложившийся по времени узел сразу проверяется ещё раз. Результаты хранятся 2,5 минуты, при открытии списка проверяются только устаревшие.")
        }
    }

    private func pingSections() -> [FormSection] {
        [
            FormSection(L("Пинг"), [
                .picker(title: L("Режим пинга"), options: [("primary", L("Основной")), ("classic", L("Классика")), ("alternative", L("Альтернативный"))], get: { Prefs.pingMode }, set: { Prefs.pingMode = $0 }),
                .note(modeNote),
            ] + (Prefs.autoPingAvailable ? [
                .toggle(title: L("Автопинг"), get: { Prefs.autoPing }, set: { Prefs.autoPing = $0 }),
                .note(L("Задержка серверов проверяется сама при открытии приложения и после обновления подписки.")),
            ] : [])),
        ]
    }

    /// What goes past the VPN: here and, since PTLab 3.41, on «Правила».
    static var bypassNote: String { L("Российские сайты открываются мимо VPN, с вашим настоящим IP. Сайт, который подгружает что-то с российского адреса, может увидеть настоящий IP рядом с IP VPN.") }
    static var localNote: String { L("Принтеры, AirPlay, роутер и другие устройства домашней сети доступны мимо VPN. После изменения переподключите VPN.") }

    private func routingSections() -> [FormSection] {
        let changed = { App.shared.networkSettingsChanged() }
        return [
            FormSection(L("Маршрутизация и DNS"), [
                .toggle(title: L("Обход российских сайтов"), get: { Prefs.bypassRussia }, set: { Prefs.bypassRussia = $0; changed() }),
                .note(Self.bypassNote),
                .toggle(title: L("Без QUIC через VPN"), get: { Prefs.blockQUIC }, set: { Prefs.blockQUIC = $0; changed() }),
                .note(L("Видео и сайты, которые идут через VPN, грузятся по обычному HTTPS вместо QUIC: так туннель тратит заметно меньше батареи. Звонки, игры, Siri и сайты мимо VPN не затрагиваются.")),
                .toggle(title: L("Не пускать мимо VPN"), get: { Prefs.secureDNS }, set: { Prefs.secureDNS = $0; App.shared.tunnel.applySettings() }),
                // 3.5.23 (the owner did not remember what it is for).
                .note(L("iOS не даёт приложениям обойти VPN для адресов, которые идут через туннель: например, отправить DNS-запрос напрямую в сеть Wi-Fi или оператора. Защищает от утечек DNS. С Kill switch и так всё идёт через VPN. Действует со следующего подключения.")),
                .toggle(title: L("Локальная сеть"), get: { Prefs.localNetwork }, set: { Prefs.localNetwork = $0; changed() }),
                .note(Self.localNote),
            ]),
            // 3.9 (the owner): «DNS вне туннеля» moved to «DNS».
        ]
    }

    /// PTLab 3.41, by the mock-up the owner approved (27.12): each group under its own name, the two protections side by
    /// side. «Обход российских сайтов» and «Локальная сеть» are in «Правила»: they say what goes past the VPN.
    private func connectionPage() -> [FormSection] {
        let changed = { App.shared.networkSettingsChanged() }
        let kill = Prefs.killSwitch
        let networks = FormRow.symbol("house", .item(title: L("Мои сети"), detail: "\(Prefs.trustedNetworks.count)") { [weak self] in
            self?.navigationController?.pushViewController(TrustedNetworksViewController(), animated: true)
        })
        // With the kill switch on everything goes through the VPN anyway; its own value waits underneath.
        let only = FormRow.symbol("lock.shield", .toggle(title: L("Не пускать мимо VPN"), get: { Prefs.killSwitch || Prefs.secureDNS },
                                                         set: { Prefs.secureDNS = $0; App.shared.tunnel.applySettings() }))
        return [
            FormSection(L("Автоподключение"), [
                .symbol("wifi", .toggle(title: L("В неизвестных Wi-Fi"), get: { Prefs.autoConnect }, set: { [weak self] in
                    Prefs.autoConnect = $0
                    App.shared.tunnel.applySettings()
                    self?.rebuild()
                })),
                .note(L("VPN включается сам при подключении к Wi-Fi не из «Моих сетей». В своих сетях и по сотовой связи сам не включается. Выключили VPN кнопкой в неизвестной сети — в ней он не включится сам, пока вы снова не включите его.")),
                Prefs.autoConnect ? networks : .dimmed(locked: false, networks),
            ]),
            FormSection(L("Защита"), footer: kill ? L("Kill switch уже включает «Не пускать мимо VPN».") : nil, [
                .symbol("power", .toggle(title: L("Kill switch"), get: { Prefs.killSwitch }, set: { [weak self] in
                    Prefs.killSwitch = $0
                    App.shared.tunnel.applySettings()
                    self?.rebuild()
                })),
                .note(L("Пока VPN включён, но не подключён (переподключение, сбой), приложения не выходят в интернет напрямую. Исключения iOS: push-уведомления Apple и службы оператора (звонки, SMS) iOS может пускать мимо VPN. При большом трафике (видео) тратит больше батареи: каждый пакет обрабатывает ядро туннеля. Действует со следующего подключения.")),
                kill ? .dimmed(locked: true, only) : only,
                .note(L("iOS не даёт приложениям обойти VPN для адресов, которые идут через туннель: например, отправить DNS-запрос напрямую в сеть Wi-Fi или оператора. Защищает от утечек DNS. С Kill switch и так всё идёт через VPN. Действует со следующего подключения.")),
            ]),
            FormSection(L("Трафик через VPN"), [
                .symbol("scissors", .picker(title: L("Фрагментация TLS"), options: Prefs.tlsFragmentOptions, get: { Prefs.tlsFragment.rawValue },
                                            set: { Prefs.tlsFragment = TLSFragment(rawValue: $0) ?? .off; changed() })),
                .note(Prefs.tlsFragmentNote),
                .symbol("bolt.slash", .toggle(title: L("Без QUIC"), get: { Prefs.blockQUIC }, set: { Prefs.blockQUIC = $0; changed() })),
                .note(L("Видео и сайты, которые идут через VPN, грузятся по обычному HTTPS вместо QUIC: так туннель тратит заметно меньше батареи. Звонки, игры, Siri и сайты мимо VPN не затрагиваются.")),
            ]),
        ] + pingSections()
    }

    override func build() -> [FormSection] {
        if accented { return connectionPage() }
        switch part {
        case .ping: return pingSections()
        case .routing: return routingSections()
        case .updates: return [
            FormSection([
                .toggle(title: L("Автообновление подписок"), get: { Prefs.autoUpdateSubscriptions }, set: { Prefs.autoUpdateSubscriptions = $0 }),
                .picker(title: L("Время обновления"), options: Prefs.subscriptionUpdateOptions,
                        get: { String(Prefs.subscriptionUpdateHour) }, set: { Prefs.subscriptionUpdateHour = Int($0) ?? SubscriptionSchedule.everyDay }),
                .note(L("Подписки обновляются сами раз в 24 часа или каждый день в выбранное время — при первом открытии приложения после него (и пока оно открыто). Выключено — только вручную.")),
            ]),
        ]
        // 3.5 beta 4 (the owner): «Маршрутизация и DNS» and «Пинг» are sections of
        // this page, not pages of their own.
        case .connection: return [
            FormSection(([
                .toggle(title: L("Автоподключение в неизвестных Wi-Fi"), get: { Prefs.autoConnect }, set: { Prefs.autoConnect = $0; App.shared.tunnel.applySettings() }),
                .note(L("VPN включается сам при подключении к Wi-Fi не из «Моих сетей». В своих сетях и по сотовой связи сам не включается. Выключили VPN кнопкой в неизвестной сети — в ней он не включится сам, пока вы снова не включите его.")),
                .link(symbol: nil, title: L("Мои сети")) { [weak self] in self?.navigationController?.pushViewController(TrustedNetworksViewController(), animated: true) },
            ] as [FormRow]) + ([
                .toggle(title: L("Kill switch"), get: { Prefs.killSwitch }, set: { Prefs.killSwitch = $0; App.shared.tunnel.applySettings() }),
                .note(L("Пока VPN включён, но не подключён (переподключение, сбой), приложения не выходят в интернет напрямую. Исключения iOS: push-уведомления Apple и службы оператора (звонки, SMS) iOS может пускать мимо VPN. При большом трафике (видео) тратит больше батареи: каждый пакет обрабатывает ядро туннеля. Действует со следующего подключения.")),
            ] as [FormRow])),
            // 3.7 beta 4: TLS fragmentation for any server.
            FormSection(L("Фрагментация TLS"), [
                .picker(title: L("Фрагментация"), options: Prefs.tlsFragmentOptions, get: { Prefs.tlsFragment.rawValue },
                        set: { Prefs.tlsFragment = TLSFragment(rawValue: $0) ?? .off; App.shared.networkSettingsChanged() }),
                .note(Prefs.tlsFragmentNote),
            ]),
        ] + routingSections() + pingSections()
        }
    }
}

/// «Цвета и шрифт» (Classic's page) and the base of «Внешний вид». 3.5.23 (the
/// owner): a colour changes nothing until the ✓ at the top right — it shows while
/// something waits — and the colour panel has «Сбросить» for its own part.
class ColorsViewController: FormViewController {
    /// `background`: the light theme's; `backgroundDark`: the dark theme's (3.6.21).
    enum Part: Hashable { case accent, background, backgroundDark, text, panel, cards, topBar }
    enum Change { case color(UIColor), reset, colors([String]) }

    private let withBackground: Bool
    private(set) var pending: [Part: Change] = [:] { didSet { showSave() } }
    private lazy var saveItem: UIBarButtonItem = {
        var config = UIButton.Configuration.filled()
        config.image = UIImage(systemName: "checkmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: 15, weight: .bold))
        config.baseBackgroundColor = Theme.accent
        config.baseForegroundColor = Theme.onAccent
        config.cornerStyle = .capsule
        let button = UIButton(configuration: config, primaryAction: UIAction { [weak self] _ in self?.save() })
        button.accessibilityLabel = L("Сохранить")
        // 3.10.2 (the owner: the ✓ was never filled to its edge): iOS 26 set it on a glass
        // circle of its own, a ring around it; that is off, and the ✓ is the circle.
        button.frame = CGRect(x: 0, y: 0, width: 44, height: 44)
        let item = UIBarButtonItem(customView: button)
        if #available(iOS 26.0, *) { item.hidesSharedBackground = true }
        return item
    }()

    init() {
        withBackground = false
        super.init(title: L("Цвета и шрифт"))
    }

    init(title: String, background: Bool) {
        withBackground = background
        super.init(title: title)
    }

    /// Back from «Цвет фона»: its picture and the ✓ as they are now.
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        rebuild()
        showSave()
    }

    override func build() -> [FormSection] {
        [FormSection(L("Цвета"), footer: L("Цвет выбирается для темы, которая сейчас включена: светлой или тёмной. Пока для другой темы свой цвет не выбран, она берёт этот же."), colorRows() + [
            .toggle(title: L("AMOLED — чёрный фон в тёмной теме"), get: { Prefs.amoled }, set: { Prefs.amoled = $0 }),
        ]), fontSection()]
    }

    /// One row a part; a tap opens the colour panel with «Сбросить».
    func colorRows() -> [FormRow] {
        // 3.5.24: the background has its own page (under «Фон»).
        var parts: [(Part, String)] = [(.accent, L("Акцентный цвет"))]
        parts += [(.text, L("Цвет текста")), (.panel, L("Цвет панелей"))]
        if withBackground { parts.append((.cards, L("Цвет карточек аналитики"))) }
        if Prefs.style == .minimal { parts.append((.topBar, L("Цвет верхней панели"))) }
        return parts.map { part, title in
            .paint(title: title, get: { [weak self] in self?.shown(part) ?? .clear }, set: { [weak self] in self?.pending[part] = .color($0) },
                   reset: { [weak self] in self?.pending[part] = .reset })
        }
    }

    /// The part's colour as it would be saved: the change waiting, or what is stored.
    private func shown(_ part: Part) -> UIColor {
        switch pending[part] {
        case let .color(color)?: return color
        case .reset?: return Self.standard(part, traits: traitCollection)
        case let .colors(hexes)?: return UIColor(hex: hexes.first) ?? Self.standard(part, traits: traitCollection)
        case nil: return Self.stored(part, traits: traitCollection)
        }
    }

    private static func stored(_ part: Part, traits: UITraitCollection) -> UIColor {
        switch part {
        case .accent: return Theme.accent
        case .background, .backgroundDark:
            let dark = part == .backgroundDark
            return Prefs.customBackground(dark: dark) ? (UIColor(hex: Prefs.backgroundColors(dark: dark).first) ?? standard(part, traits: traits)) : standard(part, traits: traits)
        case .text: return Theme.text
        case .panel: return Theme.panel
        case .cards: return UIColor(hex: Prefs.cardHex(dark: traits.userInterfaceStyle == .dark)) ?? standard(part, traits: traits)
        case .topBar: return UIColor(hex: Prefs.topBarHex(dark: traits.userInterfaceStyle == .dark)) ?? standard(part, traits: traits)
        }
    }

    /// The theme's background colours as they would be saved; empty: the plain background.
    func backgroundDraft(dark: Bool) -> [String] {
        switch pending[dark ? .backgroundDark : .background] {
        case let .colors(hexes)?: return hexes
        case .reset?: return []
        default: return Prefs.customBackground(dark: dark) ? Prefs.backgroundColors(dark: dark) : []
        }
    }

    func setBackgroundDraft(_ hexes: [String], dark: Bool) {
        pending[dark ? .backgroundDark : .background] = .colors(hexes)
    }

    /// The background as a small picture: the gradient, or the plain colour.
    /// 3.5.28 (the owner): a circle like the other colours' (the wide tile stood out).
    func backgroundSwatch(size: CGSize = CGSize(width: 28, height: 28)) -> UIImage {
        // The theme shown now (3.6.21: each has its own background).
        let hexes = backgroundDraft(dark: traitCollection.userInterfaceStyle == .dark)
        let source = hexes.isEmpty ? nil : Wallpaper.image(hexes)
        let plain = Theme.background.resolvedColor(with: traitCollection)
        let ring = UIColor.systemGray4.resolvedColor(with: traitCollection)
        return UIGraphicsImageRenderer(size: size).image { _ in
            let frame = CGRect(origin: .zero, size: size)
            let circle = UIBezierPath(ovalIn: frame)
            circle.addClip()
            if let source { source.draw(in: frame) } else { plain.setFill(); UIRectFill(frame) }
            // The same 3 pt edge as the colour wells beside it.
            ring.setStroke()
            let edge = UIBezierPath(ovalIn: frame.insetBy(dx: 1.5, dy: 1.5))
            edge.lineWidth = 3
            edge.stroke()
        }
    }

    static func standard(_ part: Part, traits: UITraitCollection) -> UIColor {
        switch part {
        case .accent: return UIColor(hex: Prefs.style == .classic ? "3478F6" : "FA243C") ?? .systemRed
        case .background: return Theme.background.resolvedColor(with: UITraitCollection(traitsFrom: [traits, UITraitCollection(userInterfaceStyle: .light)]))
        case .backgroundDark: return Theme.background.resolvedColor(with: UITraitCollection(traitsFrom: [traits, UITraitCollection(userInterfaceStyle: .dark)]))
        case .text: return UIColor.label.resolvedColor(with: traits)
        case .panel: return UIColor(red: 0.15, green: 0.17, blue: 0.21, alpha: 1)
        case .cards: return UIColor.secondarySystemBackground.resolvedColor(with: traits)
        // None chosen: black or white by the background (shown as the text's).
        case .topBar: return UIColor.label.resolvedColor(with: traits)
        }
    }

    private func showSave() {
        // 3.10.1 (the owner: the ✓ kept the first accent for good): its colour is the
        // accent as it would be saved — the one waiting, or the one stored now.
        if let button = saveItem.customView as? UIButton, var config = button.configuration {
            if case let .color(color)? = pending[.accent] { config.baseBackgroundColor = color } else { config.baseBackgroundColor = Theme.accent }
            button.configuration = config
        }
        var items = (navigationItem.rightBarButtonItems ?? []).filter { $0 !== saveItem }
        if !pending.isEmpty { items.insert(saveItem, at: 0) }
        navigationItem.setRightBarButtonItems(items, animated: true)
        PageBar.refresh(self)
    }

    func save() {
        Haptics.result(true)
        let changes = pending
        pending = [:]
        // 3.10.1: for the theme this page is drawn in — the one the owner sees.
        let dark = traitCollection.userInterfaceStyle == .dark
        for (part, change) in changes {
            let hex: String? = { if case let .color(color) = change { return color.hexString }; return nil }()
            switch part {
            case .accent: Prefs.setAccentHex(hex, dark: dark)
            case .background, .backgroundDark:
                let dark = part == .backgroundDark
                let hexes: [String] = { if case let .colors(list) = change { return list }; return hex.map { [$0] } ?? [] }()
                if !hexes.isEmpty { Prefs.setBackgroundColors(hexes, dark: dark) }
                Prefs.setCustomBackground(!hexes.isEmpty, dark: dark)
            case .text: Prefs.setThemedHex(hex, "personal.textHex", dark: dark)
            case .panel: Prefs.setThemedHex(hex, "personal.panelHex", dark: dark)
            case .cards: Prefs.setThemedHex(hex, "personal.modern.cardHex", dark: dark)
            case .topBar: Prefs.setThemedHex(hex, "personal.topBarHex", dark: dark)
            }
        }
        rebuild()
    }

    func discardChanges() { pending = [:] }

    /// The font: import, its name, and «Сбросить шрифт» while one is imported.
    func fontSection() -> FormSection {
        var rows: [FormRow] = [
            .button(title: L("Импорт шрифта TTF / OTF"), destructive: false) { [weak self] in self?.importFont() },
            .value(title: L("Шрифт"), detail: { Prefs.fontName.isEmpty ? L("системный") : Prefs.fontName }),
        ]
        if !(Prefs.fontFile ?? "").isEmpty {
            rows.append(.button(title: L("Сбросить шрифт"), destructive: false) { [weak self] in
                Prefs.fontName = ""
                Prefs.fontFile = ""
                self?.rebuild()
            })
        }
        return FormSection(L("Шрифт"), rows)
    }

    private func importFont() {
        FontImporter.shared.present(from: self) { [weak self] in self?.rebuild() }
    }
}

/// 3.5.24 (the owner): «Цвет фона» — the Home and analytics background: a big
/// preview, then its one to four colours by where they stand, «Добавить цвет»,
/// «Убрать последний цвет» and «Сбросить фон». Saved by the ✓ with the rest of
/// «Внешний вид».
final class BackgroundViewController: FormViewController {
    private weak var owner: ColorsViewController?
    private let preview = UIImageView()
    private lazy var saveItem: UIBarButtonItem = {
        var config = UIButton.Configuration.filled()
        config.image = UIImage(systemName: "checkmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: 15, weight: .bold))
        config.baseBackgroundColor = Theme.accent
        config.baseForegroundColor = Theme.onAccent
        config.cornerStyle = .capsule
        let button = UIButton(configuration: config, primaryAction: UIAction { [weak self] _ in
            self?.owner?.save()
            self?.rebuild()
        })
        button.accessibilityLabel = L("Сохранить")
        // 3.10.2 (the owner: the ✓ was never filled to its edge): iOS 26 set it on a glass
        // circle of its own, a ring around it; that is off, and the ✓ is the circle.
        button.frame = CGRect(x: 0, y: 0, width: 44, height: 44)
        let item = UIBarButtonItem(customView: button)
        if #available(iOS 26.0, *) { item.hidesSharedBackground = true }
        return item
    }()

    /// 3.6.21 (the owner): which theme's background is being chosen; it opens on
    /// the theme shown now.
    private var dark: Bool

    init(owner: ColorsViewController) {
        self.owner = owner
        dark = owner.traitCollection.userInterfaceStyle == .dark
        super.init(title: L("Цвет фона"))
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        let header = UIView(frame: CGRect(x: 0, y: 0, width: 320, height: 300))
        preview.layer.cornerRadius = 28
        preview.layer.cornerCurve = .continuous
        preview.layer.borderWidth = 1
        preview.layer.borderColor = UIColor.label.withAlphaComponent(0.12).cgColor
        preview.clipsToBounds = true
        preview.contentMode = .scaleToFill
        preview.isAccessibilityElement = true
        preview.accessibilityLabel = L("Как будет выглядеть фон")
        header.addSubview(preview)
        preview.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            preview.topAnchor.constraint(equalTo: header.topAnchor, constant: 12),
            preview.bottomAnchor.constraint(equalTo: header.bottomAnchor, constant: -12),
            preview.centerXAnchor.constraint(equalTo: header.centerXAnchor),
            preview.widthAnchor.constraint(equalTo: preview.heightAnchor, multiplier: 0.48),
        ])
        tableView.tableHeaderView = header
    }

    private var draft: [String] {
        get { owner?.backgroundDraft(dark: dark) ?? [] }
        set { owner?.setBackgroundDraft(newValue, dark: dark) }
    }

    /// The plain background of the theme being chosen.
    private var plainColor: UIColor {
        Theme.background.resolvedColor(with: UITraitCollection(traitsFrom: [traitCollection, UITraitCollection(userInterfaceStyle: dark ? .dark : .light)]))
    }

    /// Where each colour stands, as the background lays them out.
    private static func place(_ index: Int, of count: Int) -> String {
        switch count {
        case 1: return L("Цвет")
        case 2: return [L("Сверху"), L("Снизу")][index]
        case 3: return [L("Сверху слева"), L("Сверху справа"), L("Снизу")][index]
        default: return [L("Сверху слева"), L("Сверху справа"), L("Снизу слева"), L("Снизу справа")][min(index, 3)]
        }
    }

    override func build() -> [FormSection] {
        let plain = plainColor.hexString
        let colors = draft.isEmpty ? [plain] : draft
        var rows: [FormRow] = colors.indices.map { index in
            .paint(title: Self.place(index, of: colors.count), get: { UIColor(hex: colors[index]) ?? .black },
                   set: { [weak self] color in
                       var next = colors
                       next[index] = color.hexString
                       self?.draft = next
                   },
                   reset: { [weak self] in
                       var next = colors
                       next[index] = plain
                       self?.draft = next.count == 1 ? [] : next
                   })
        }
        if colors.count < Prefs.maxBackgroundColors {
            rows.append(.button(title: L("Добавить цвет"), destructive: false) { [weak self] in
                var next = colors
                next.append(next.count.isMultiple(of: 2) ? "BFBFBF" : "404040")
                self?.draft = next
                self?.rebuild()
            })
        }
        if colors.count > 1 {
            rows.append(.button(title: L("Убрать последний цвет"), destructive: false) { [weak self] in
                self?.draft = Array(colors.dropLast())
                self?.rebuild()
            })
        }
        let theme = FormSection([
            .picker(title: L("Тема"), options: [("light", L("Светлая")), ("dark", L("Тёмная"))],
                    get: { [weak self] in self?.dark == true ? "dark" : "light" }, set: { [weak self] in self?.dark = $0 == "dark" }),
            .note(L("У светлой и тёмной темы свой фон. Пока фон тёмной темы не задан, он такой же, как у светлой.")),
        ])
        var sections = [theme, FormSection(L("Цвета"), footer: L("Два цвета: сверху и снизу. Три: два сверху и один снизу. Четыре: по углам."), rows)]
        if !draft.isEmpty {
            sections.append(FormSection([.button(title: L("Сбросить фон"), destructive: true) { [weak self] in
                self?.draft = []
                self?.rebuild()
            }]))
        }
        return sections
    }

    override func rebuild() {
        super.rebuild()
        guard isViewLoaded else { return }
        let hexes = draft
        if hexes.isEmpty {
            preview.image = nil
            preview.backgroundColor = plainColor
        } else {
            preview.image = Wallpaper.image(hexes)
        }
        let waiting = !(owner?.pending.isEmpty ?? true)
        // 3.10.1: the ✓ in the accent as it is now.
        if let button = saveItem.customView as? UIButton, var config = button.configuration {
            config.baseBackgroundColor = Theme.accent
            button.configuration = config
        }
        navigationItem.setRightBarButton(waiting ? saveItem : nil, animated: true)
    }
}

final class FontImporter: NSObject, UIDocumentPickerDelegate {
    static let shared = FontImporter()
    private var done: (() -> Void)?

    func present(from host: UIViewController, done: @escaping () -> Void) {
        self.done = done
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.font, .data], asCopy: true)
        picker.delegate = self
        host.present(picker, animated: true)
    }

    func documentPicker(_: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let url = urls.first else { return }
        guard let descriptors = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor], let first = descriptors.first else {
            App.shared.notice.value = L("Этот файл не удалось прочитать как шрифт.")
            return
        }
        let directory = Theme.fontsDirectory
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let name = "imported-\(Int(Date().timeIntervalSince1970)).\(url.pathExtension.isEmpty ? "ttf" : url.pathExtension)"
        do {
            try FileManager.default.copyItem(at: url, to: directory.appendingPathComponent(name))
        } catch {
            App.shared.notice.value = Lf("Шрифт не сохранён: %@", "\(error.localizedDescription)")
            return
        }
        Prefs.fontName = (CTFontDescriptorCopyAttribute(first, kCTFontDisplayNameAttribute) as? String) ?? url.deletingPathExtension().lastPathComponent
        Prefs.fontFile = name
        done?()
    }
}

/// A line under a row of the settings: dotted or a hairline.
private final class DottedRule: UIView {
    private let line = CAShapeLayer()
    private let dotted: Bool

    init(dotted: Bool) {
        self.dotted = dotted
        super.init(frame: .zero)
        line.fillColor = nil
        line.lineWidth = dotted ? 1 : 1 / UIScreen.main.scale
        if dotted { line.lineDashPattern = [2, 3] }
        layer.addSublayer(line)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        let path = UIBezierPath()
        path.move(to: CGPoint(x: 0, y: bounds.maxY - line.lineWidth / 2))
        path.addLine(to: CGPoint(x: bounds.maxX, y: bounds.maxY - line.lineWidth / 2))
        line.path = path.cgPath
        line.strokeColor = UIColor.separator.withAlphaComponent(dotted ? 0.9 : 1).resolvedColor(with: traitCollection).cgColor
    }
}

/// PTLab 2.74: a quiet list of settings pages — a small grey header, rows with the value
/// on the right (a dot of the state before it), hairlines between; on a card barely off
/// the background (`card`), or straight on the page. `leader`: dots run from the name to
/// the value, as in a summary.
final class SettingsQuietList: UIView {
    static let rowHeight: CGFloat = 46
    static let headerHeight: CGFloat = 30

    static func height(_ items: [SettingsTile], header: String?, card: Bool) -> CGFloat {
        (header == nil ? 0 : headerHeight) + CGFloat(items.count) * rowHeight + (card ? 8 : 0)
    }

    init(_ items: [SettingsTile], header: String?, card: Bool, leader: Bool, icons: Bool) {
        super.init(frame: .zero)
        var views: [UIView] = []
        if let header {
            let label = UILabel(header, font: Theme.font(12.5, .medium), color: .secondaryLabel)
            let box = UIView()
            box.addSubview(label)
            label.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                label.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 4),
                label.bottomAnchor.constraint(equalTo: box.bottomAnchor, constant: -6),
                box.heightAnchor.constraint(equalToConstant: Self.headerHeight),
            ])
            views.append(box)
        }
        let rows = UIStackView(.vertical, spacing: 0, alignment: .fill, items.enumerated().map { index, item in
            Self.row(item, leader: leader, icons: icons, rule: index < items.count - 1)
        })
        if card {
            let plate = UIView()
            plate.backgroundColor = SettingsLook.quietCard
            plate.layer.cornerRadius = 18
            plate.layer.cornerCurve = .continuous
            plate.addSubview(rows)
            rows.pin(to: plate, insets: UIEdgeInsets(top: 4, left: 12, bottom: 4, right: 12))
            views.append(plate)
        } else {
            views.append(rows)
        }
        let stack = UIStackView(.vertical, spacing: 0, alignment: .fill, views)
        addSubview(stack)
        stack.pin(to: self, insets: .zero)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    private static func row(_ item: SettingsTile, leader: Bool, icons: Bool, rule: Bool) -> UIView {
        let control = settingsControl(item.title, value: item.value.isEmpty ? nil : item.value, action: item.action)
        var parts: [UIView] = []
        if icons {
            let icon = UIImageView(image: UIImage(systemName: item.symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 15, weight: .regular)))
            icon.tintColor = .secondaryLabel
            icon.contentMode = .center
            icon.widthAnchor.constraint(equalToConstant: 24).isActive = true
            parts.append(icon)
        }
        let name = UILabel(item.title, font: Theme.font(16))
        name.lineBreakMode = .byTruncatingTail
        name.setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)
        name.setContentHuggingPriority(.required, for: .horizontal)
        parts.append(name)
        if leader {
            // Dots from the name to the value, cut where they meet it.
            let dots = UILabel(String(repeating: " ·", count: 80), font: Theme.font(13), color: .quaternaryLabel)
            dots.lineBreakMode = .byClipping
            dots.setContentCompressionResistancePriority(.fittingSizeLevel, for: .horizontal)
            dots.setContentHuggingPriority(.fittingSizeLevel, for: .horizontal)
            parts.append(dots)
        } else {
            parts.append(UIView())
        }
        if !item.value.isEmpty || item.state != nil {
            let value = UILabel(item.value, font: Theme.font(13.5), color: .secondaryLabel)
            value.lineBreakMode = .byTruncatingTail
            value.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            if let on = item.state {
                let dot = UIView()
                dot.backgroundColor = on ? .systemGreen : .tertiaryLabel
                dot.layer.cornerRadius = 3.5
                NSLayoutConstraint.activate([dot.widthAnchor.constraint(equalToConstant: 7), dot.heightAnchor.constraint(equalToConstant: 7)])
                parts.append(UIStackView(.horizontal, spacing: 6, alignment: .center, [dot, value]))
            } else {
                parts.append(value)
            }
        }
        if !leader {
            let chevron = UIImageView(image: UIImage(systemName: "chevron.right", withConfiguration: UIImage.SymbolConfiguration(pointSize: 12, weight: .semibold)))
            chevron.tintColor = .tertiaryLabel
            chevron.setContentHuggingPriority(.required, for: .horizontal)
            parts.append(chevron)
        }
        let line = UIStackView(.horizontal, spacing: 10, alignment: .center, parts)
        line.isUserInteractionEnabled = false
        control.addSubview(line)
        line.pin(to: control, insets: UIEdgeInsets(top: 0, left: 4, bottom: 0, right: 4))
        control.heightAnchor.constraint(equalToConstant: rowHeight).isActive = true
        if rule {
            let hairline = DottedRule(dotted: false)
            hairline.isUserInteractionEnabled = false
            control.addSubview(hairline)
            hairline.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                hairline.leadingAnchor.constraint(equalTo: control.leadingAnchor, constant: icons ? 38 : 4),
                hairline.trailingAnchor.constraint(equalTo: control.trailingAnchor),
                hairline.bottomAnchor.constraint(equalTo: control.bottomAnchor),
                hairline.heightAnchor.constraint(equalToConstant: 1),
            ])
        }
        return control
    }
}

/// PTLab 2.74 (Е): the groups' switch over their list, quiet as the card under it.
final class SettingsSegments: UIView {
    static let height: CGFloat = 50

    private let onChoose: (Int) -> Void

    init(_ titles: [String], selected: Int, onChoose: @escaping (Int) -> Void) {
        self.onChoose = onChoose
        super.init(frame: .zero)
        let control = UISegmentedControl(items: titles)
        control.selectedSegmentIndex = selected
        control.backgroundColor = SettingsLook.quietCard
        control.selectedSegmentTintColor = UIColor { $0.userInterfaceStyle == .dark ? UIColor.white.withAlphaComponent(0.16) : .white }
        control.setTitleTextAttributes([.font: Theme.font(13.5), .foregroundColor: UIColor.secondaryLabel], for: .normal)
        control.setTitleTextAttributes([.font: Theme.font(13.5, .medium), .foregroundColor: UIColor.label], for: .selected)
        control.addAction(UIAction { [weak self, weak control] _ in
            guard let control else { return }
            self?.onChoose(control.selectedSegmentIndex)
        }, for: .valueChanged)
        addSubview(control)
        control.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            control.leadingAnchor.constraint(equalTo: leadingAnchor),
            control.trailingAnchor.constraint(equalTo: trailingAnchor),
            control.topAnchor.constraint(equalTo: topAnchor, constant: 4),
            control.heightAnchor.constraint(equalToConstant: 36),
        ])
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }
}

/// PTLab 2.75 (forms 1, 2, 4, 5): one group as a card of the form's colour.
final class SettingsFormCard: UIView {
    static func rowHeight(_ style: SettingsLook) -> CGFloat { style == .twoLine ? 60 : 50 }
    static let headerHeight: CGFloat = 40

    static func height(_ items: [SettingsTile], style: SettingsLook, header: Bool) -> CGFloat {
        (header ? headerHeight : 0) + CGFloat(items.count) * rowHeight(style) + 12
    }

    init(_ items: [SettingsTile], style: SettingsLook, header: (String, String)?) {
        super.init(frame: .zero)
        let plate = UIView()
        plate.backgroundColor = FormViewController.cellColor
        plate.layer.cornerRadius = 20
        plate.layer.cornerCurve = .continuous
        plate.clipsToBounds = true
        addSubview(plate)
        plate.pin(to: self, insets: UIEdgeInsets(top: 0, left: 0, bottom: 12, right: 0))
        var views: [UIView] = []
        if let header {
            let (symbol, title) = header
            let sign = UIImageView(image: FormViewController.icon(symbol))
            sign.contentMode = .scaleAspectFit
            NSLayoutConstraint.activate([sign.widthAnchor.constraint(equalToConstant: 22), sign.heightAnchor.constraint(equalToConstant: 22)])
            let label = UILabel(title, font: Theme.font(13, .medium), color: .secondaryLabel)
            let line = UIStackView(.horizontal, spacing: 10, alignment: .center, [sign, label, UIView()])
            let box = UIView()
            box.addSubview(line)
            line.pin(to: box, insets: UIEdgeInsets(top: 10, left: 0, bottom: 0, right: 0))
            box.heightAnchor.constraint(equalToConstant: Self.headerHeight).isActive = true
            views.append(box)
        }
        for (index, item) in items.enumerated() {
            views.append(Self.row(item, style: style, rule: index < items.count - 1, header: header != nil))
        }
        let stack = UIStackView(.vertical, spacing: 0, alignment: .fill, views)
        plate.addSubview(stack)
        stack.pin(to: plate, insets: UIEdgeInsets(top: 0, left: 14, bottom: 0, right: 14))
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    private static func glyph(_ symbol: String, width: CGFloat) -> UIView {
        let icon = UIImageView(image: UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 16, weight: .regular)))
        icon.tintColor = .secondaryLabel
        icon.contentMode = .center
        icon.widthAnchor.constraint(equalToConstant: width).isActive = true
        return icon
    }

    private static func chevron() -> UIView {
        let chevron = UIImageView(image: UIImage(systemName: "chevron.right", withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold)))
        chevron.tintColor = .tertiaryLabel
        chevron.setContentHuggingPriority(.required, for: .horizontal)
        return chevron
    }

    /// The value in grey, a dot of the state before it where it has one.
    private static func value(_ item: SettingsTile) -> UIView? {
        let text = item.state.map { $0 ? L("вкл") : L("выкл") } ?? item.value
        guard !text.isEmpty else { return nil }
        let label = UILabel(text, font: Theme.font(14), color: .secondaryLabel)
        label.lineBreakMode = .byTruncatingTail
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        guard let on = item.state else { return label }
        let dot = UIView()
        dot.backgroundColor = on ? .systemGreen : .tertiaryLabel
        dot.layer.cornerRadius = 3.5
        NSLayoutConstraint.activate([dot.widthAnchor.constraint(equalToConstant: 7), dot.heightAnchor.constraint(equalToConstant: 7)])
        return UIStackView(.horizontal, spacing: 6, alignment: .center, [dot, label])
    }

    /// 5: «вкл» in green on a pale green, «выкл» in grey.
    private static func pill(_ on: Bool) -> UIView {
        let label = UILabel(on ? L("вкл") : L("выкл"), font: Theme.font(12.5, .medium), color: on ? .systemGreen : .secondaryLabel)
        let box = UIView()
        box.backgroundColor = on ? UIColor.systemGreen.withAlphaComponent(0.16) : UIColor.secondaryLabel.withAlphaComponent(0.14)
        box.layer.cornerRadius = 11
        box.addSubview(label)
        label.pin(to: box, insets: UIEdgeInsets(top: 3, left: 10, bottom: 3, right: 10))
        box.setContentHuggingPriority(.required, for: .horizontal)
        box.setContentCompressionResistancePriority(.required, for: .horizontal)
        return box
    }

    private static func row(_ item: SettingsTile, style: SettingsLook, rule: Bool, header: Bool) -> UIView {
        let control = settingsControl(item.title, value: item.value.isEmpty ? nil : item.value, action: item.action)
        let name = UILabel(item.title, font: Theme.font(17))
        name.lineBreakMode = .byTruncatingTail
        name.setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)
        name.setContentHuggingPriority(.required, for: .horizontal)
        var parts: [UIView] = []
        var inset: CGFloat = 0
        switch style {
        case .twoLine:
            parts.append(glyph(item.symbol, width: 24))
            inset = 36
            var lines: [UIView] = [name]
            let note = item.state.map { on -> String in
                item.symbol == "wifi" ? "Kill switch " + (on ? L("включён") : L("выключен")) : (on ? L("включена") : L("выключена"))
            } ?? item.value
            if !note.isEmpty {
                let sub = UILabel(note, font: Theme.font(13), color: .secondaryLabel)
                sub.lineBreakMode = .byTruncatingTail
                lines.append(sub)
            }
            parts.append(UIStackView(.vertical, spacing: 2, alignment: .leading, lines))
            parts.append(UIView())
        case .pills where item.state != nil:
            let square = UIImageView(image: FormViewController.icon(item.symbol))
            square.setContentHuggingPriority(.required, for: .horizontal)
            parts += [square, name, UIView(), pill(item.state ?? false)]
            inset = 41
        case .pills:
            parts += [glyph(item.symbol, width: 29), name, UIView()]
            if let value = value(item) { parts.append(value) }
            parts.append(chevron())
            inset = 41
        case .groupHead:
            parts += [name, UIView()]
            if let value = value(item) { parts.append(value) }
            parts.append(chevron())
        case .hero:
            parts += [glyph(item.symbol, width: 24), name, UIView(), chevron()]
            inset = 36
        default:
            parts += [glyph(item.symbol, width: 24), name, UIView()]
            if let value = value(item) { parts.append(value) }
            parts.append(chevron())
            inset = 36
        }
        let line = UIStackView(.horizontal, spacing: 12, alignment: .center, parts)
        line.isUserInteractionEnabled = false
        control.addSubview(line)
        line.pin(to: control, insets: .zero)
        control.heightAnchor.constraint(equalToConstant: rowHeight(style)).isActive = true
        if rule {
            let hairline = DottedRule(dotted: false)
            hairline.isUserInteractionEnabled = false
            control.addSubview(hairline)
            hairline.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                hairline.leadingAnchor.constraint(equalTo: control.leadingAnchor, constant: inset),
                hairline.trailingAnchor.constraint(equalTo: control.trailingAnchor, constant: 14),
                hairline.bottomAnchor.constraint(equalTo: control.bottomAnchor),
                hairline.heightAnchor.constraint(equalToConstant: 1),
            ])
        }
        return control
    }
}

/// PTLab 2.75 (form 3): the summary card — the subscription, what is on, chips.
final class SettingsFormHero: UIView {
    static let height: CGFloat = 132

    init(top: String, title: String, chips: [String], action: @escaping () -> Void) {
        super.init(frame: .zero)
        let control = settingsControl(title, value: top, action: action)
        control.backgroundColor = FormViewController.cellColor
        control.layer.cornerRadius = 24
        control.layer.cornerCurve = .continuous
        addSubview(control)
        control.pin(to: self, insets: UIEdgeInsets(top: 0, left: 0, bottom: 12, right: 0))
        let small = UILabel(top, font: Theme.font(13), color: .secondaryLabel)
        let big = UILabel(title, font: Theme.font(18, .semibold))
        big.adjustsFontSizeToFitWidth = true
        big.minimumScaleFactor = 0.75
        let pills = UIStackView(.horizontal, spacing: 6, alignment: .center, chips.filter { !$0.isEmpty }.map { text in
            let label = UILabel(text, font: Theme.font(12.5), color: .label)
            label.lineBreakMode = .byTruncatingTail
            let box = UIView()
            box.backgroundColor = UIColor.label.withAlphaComponent(0.07)
            box.layer.cornerRadius = 12
            box.addSubview(label)
            label.pin(to: box, insets: UIEdgeInsets(top: 4, left: 10, bottom: 4, right: 10))
            return box
        } + [UIView()])
        let stack = UIStackView(.vertical, spacing: 6, alignment: .fill, [small, big, pills])
        stack.setCustomSpacing(12, after: big)
        stack.isUserInteractionEnabled = false
        control.addSubview(stack)
        stack.pin(to: control, insets: UIEdgeInsets(top: 16, left: 16, bottom: 16, right: 16))
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }
}
