import TunnelCore
import UIKit

/// PTLab 3.43 (the owner, 29.12): «Автовыбор» in the servers' panel, over the subscriptions, chosen as a server is. Under
/// its name are the servers that take part, and with the VPN on the one in use.
final class AutoSelectCard: UIView {
    static let height: CGFloat = 66
    var onTurn: ((Bool) -> Void)?
    /// Its page in the settings.
    var onOpen: (() -> Void)?

    private let card = TapControl()
    private let title = UILabel(L("Автовыбор"), font: Theme.font(16, .semibold))
    private let check = UIImageView(image: UIImage(systemName: "checkmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: 12, weight: .bold)))
    private let line = UILabel(font: Theme.font(13), color: .secondaryLabel)
    static let tint = UIColor.systemTeal

    /// On, as shown. nil: nothing yet.
    private var shownOn: Bool?
    private var live = false

    init() {
        super.init(frame: .zero)
        // A plain dim when pressed, as the servers' cards have.
        card.pressScale = 1
        card.backgroundColor = SurfaceView.card
        card.layer.cornerRadius = 24
        card.layer.cornerCurve = .continuous
        addSubview(card)
        card.pin(to: self)
        title.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        line.lineBreakMode = .byTruncatingTail
        line.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        check.setContentHuggingPriority(.required, for: .horizontal)
        check.setContentCompressionResistancePriority(.required, for: .horizontal)
        check.isHidden = true
        let sign = UIImageView(image: InnerLook.sign("shuffle", tint: Self.tint))
        sign.setContentHuggingPriority(.required, for: .horizontal)
        let names = UIStackView(.horizontal, spacing: 6, alignment: .center, [title, check, UIView()])
        let texts = UIStackView(.vertical, spacing: 2, alignment: .fill, [names, line])
        texts.isUserInteractionEnabled = false
        let row = PassThroughStackView(.horizontal, spacing: 12, alignment: .center, [sign, texts, gear()])
        card.addSubview(row)
        row.pin(to: card, insets: UIEdgeInsets(top: 0, left: 14, bottom: 0, right: 6))
        card.isAccessibilityElement = true
        card.accessibilityLabel = title.text
        card.onTap = { [weak self] in self?.onTurn?(true) }
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    /// At its end: the way to its page.
    private func gear() -> UIView {
        let gear = UIButton(type: .system)
        gear.setImage(UIImage(systemName: "gearshape", withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .medium)), for: .normal)
        gear.tintColor = .secondaryLabel
        gear.accessibilityLabel = L("Настроить автовыбор")
        gear.addAction(UIAction { [weak self] _ in self?.onOpen?() }, for: .touchUpInside)
        gear.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([gear.widthAnchor.constraint(equalToConstant: 48), gear.heightAnchor.constraint(equalToConstant: 48)])
        return gear
    }

    /// Everything as it is now; seen changing when `animated`.
    func show(animated: Bool) {
        let auto = App.shared.auto, state = App.shared.tunnel.state.value
        let on = auto.isOn, live = on && state.isOn && !auto.rests
        let (text, warns) = Self.line(auto, state)
        let animated = animated && window != nil && shownOn != nil
        if line.text != text {
            let change = { [line] in
                line.text = text
                line.textColor = warns ? .systemOrange : .secondaryLabel
            }
            if animated {
                UIView.transition(with: line, duration: 0.22, options: [.transitionCrossDissolve, .allowUserInteraction], animations: change)
            } else {
                change()
            }
        }
        card.accessibilityValue = text
        guard on != shownOn || live != self.live else { return }
        let old = card.layer.presentation()?.borderColor ?? card.layer.borderColor, had = card.layer.borderWidth > 0
        shownOn = on
        self.live = live
        card.accessibilityTraits = on ? [.button, .selected] : .button
        check.hide(!on)
        paint()
        if animated, had, on { card.layer.easeColour("borderColor", from: old, to: card.layer.borderColor, over: 0.45) }
    }

    /// Chosen: outlined and ticked as a chosen server is, in its own colour, or the accent once the VPN goes by it.
    private func paint() {
        let ink = live ? SurfaceView.liveColour : Self.tint
        card.layer.borderWidth = shownOn == true ? 2 : 0
        card.layer.borderColor = (live ? Theme.accent : Self.tint).resolvedColor(with: traitCollection).cgColor
        check.tintColor = ink
    }

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        if traitCollection.hasDifferentColorAppearance(comparedTo: previous) { paint() }
    }

    private static func line(_ auto: AutoSelect, _ state: TunnelState) -> (text: String, warns: Bool) {
        let count = auto.count
        if count.taking == 0 { return (L("Ни один сервер не участвует"), true) }
        // 5.0 beta 8: its turn comes on the next network.
        if auto.rests {
            let networks = App.shared.networks
            switch networks.way {
            case .direct?: return (networks.place == nil ? L("Трафик идёт напрямую") : L("В этой сети без VPN"), false)
            case .server?: return (L("В этой сети свой сервер"), false)
            case nil: return (L("У сервера своя цепочка"), false)
            }
        }
        if auto.isOn, state == .reasserting { return (L("Смена сервера…"), false) }
        if auto.isOn, state == .connected, let subscription = App.shared.library.activeSubscription, let node = App.shared.library.activeNode {
            let label = App.shared.store.label(of: node, in: subscription)
            var parts = [[Theme.flag(label.countryCode), label.text].compactMap { $0 }.joined(separator: " ")]
            if case let .delay(value)? = App.shared.latency.entry(subscription.id, node.id)?.result { parts.append("\(value) ms") }
            return (parts.joined(separator: " · "), false)
        }
        return (servers(count), false)
    }

    /// «Все серверы: 769» or «Серверов: 12 из 769».
    static func servers(_ count: (taking: Int, all: Int)) -> String {
        count.taking == count.all ? Lf("Все серверы: %@", "\(count.all)") : Lf("Серверов: %@ из %@", "\(count.taking)", "\(count.all)")
    }
}
