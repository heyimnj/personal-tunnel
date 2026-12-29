import TunnelCore
import UIKit

/// PTLab 3.43 (the owner, 29.12): «Автовыбор» in the servers' panel, over the subscriptions. Chosen as a server is, or
/// turned on with a switch (`Trial.AutoPanel`). Under its name are the servers that take part, and with the VPN on the one in use.
final class AutoSelectCard: UIView {
    static let height: CGFloat = 66
    var onTurn: ((Bool) -> Void)?
    /// Its page in the settings.
    var onOpen: (() -> Void)?

    private let way: Trial.AutoPanel
    private let card = TapControl()
    private let title = UILabel(L("Автовыбор"), font: Theme.font(16, .semibold))
    private let check = UIImageView(image: UIImage(systemName: "checkmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: 12, weight: .bold)))
    private let line = UILabel(font: Theme.font(13), color: .secondaryLabel)
    private let toggle = AccentSwitch()
    static let tint = UIColor.systemTeal

    /// On, as shown. nil: nothing yet.
    private var shownOn: Bool?
    private var live = false

    init(_ way: Trial.AutoPanel) {
        self.way = way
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
        let row = PassThroughStackView(.horizontal, spacing: 12, alignment: .center, [sign, texts, accessory()])
        card.addSubview(row)
        row.pin(to: card, insets: UIEdgeInsets(top: 0, left: 14, bottom: 0, right: way == .card ? 6 : 16))
        card.isAccessibilityElement = true
        card.accessibilityLabel = title.text
        card.onTap = { [weak self] in
            guard let self else { return }
            if self.way == .card { self.onTurn?(true) } else { self.onOpen?() }
        }
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    /// At its end: the way to its page, or the switch (the card itself is the way there then).
    private func accessory() -> UIView {
        guard way == .card else {
            toggle.addTactileToggle()
            toggle.addAction(UIAction { [weak self] _ in
                guard let self else { return }
                self.onTurn?(self.toggle.isOn)
            }, for: .valueChanged)
            toggle.setContentHuggingPriority(.required, for: .horizontal)
            toggle.setContentCompressionResistancePriority(.required, for: .horizontal)
            return toggle
        }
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
        let on = auto.isOn, live = on && state.isOn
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
        if way == .toggle {
            if toggle.isOn != on { toggle.setOn(on, animated: animated) }
            return
        }
        check.hide(!on)
        paint()
        if animated, had, on { card.layer.easeColour("borderColor", from: old, to: card.layer.borderColor, over: 0.45) }
    }

    /// Chosen: outlined and ticked as a chosen server is, in its own colour, or the accent once the VPN goes by it.
    private func paint() {
        let ink = live ? SurfaceView.liveColour : Self.tint
        card.layer.borderWidth = shownOn == true && way == .card ? 2 : 0
        card.layer.borderColor = ink.resolvedColor(with: traitCollection).cgColor
        check.tintColor = ink
    }

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        if traitCollection.hasDifferentColorAppearance(comparedTo: previous) { paint() }
    }

    private static func line(_ auto: AutoSelect, _ state: TunnelState) -> (text: String, warns: Bool) {
        let count = auto.count
        if count.taking == 0 { return (L("Ни один сервер не участвует"), true) }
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

/// «Автовыбор» as a button in the panel's head: filled with the accent while it is on; held, it opens its page.
final class AutoSelectButton: UIControl {
    var onTurn: ((Bool) -> Void)?
    var onOpen: (() -> Void)?
    private let capsule = SolidCapsule()
    private let icon = UIImageView()
    private let label = UILabel(L("Авто"), font: Theme.font(15, .semibold))
    private var shownOn: Bool?

    /// `named`: with its name beside the sign; without it a round one.
    init(named: Bool) {
        super.init(frame: .zero)
        capsule.isUserInteractionEnabled = false
        addSubview(capsule)
        capsule.pin(to: self)
        icon.image = UIImage(systemName: "shuffle", withConfiguration: UIImage.SymbolConfiguration(pointSize: named ? 14 : 17, weight: .semibold))
        icon.contentMode = .center
        let row = UIStackView(.horizontal, spacing: 6, alignment: .center, named ? [icon, label] : [icon])
        row.translatesAutoresizingMaskIntoConstraints = false
        capsule.contentView.addSubview(row)
        NSLayoutConstraint.activate([
            row.centerXAnchor.constraint(equalTo: capsule.contentView.centerXAnchor), row.centerYAnchor.constraint(equalTo: capsule.contentView.centerYAnchor),
        ])
        if named { row.leadingAnchor.constraint(equalTo: capsule.contentView.leadingAnchor, constant: 12).isActive = true }
        isAccessibilityElement = true
        accessibilityLabel = L("Автовыбор")
        accessibilityCustomActions = [UIAccessibilityCustomAction(name: L("Настроить автовыбор")) { [weak self] _ in self?.onOpen?(); return true }]
        addTarget(self, action: #selector(tapped), for: .touchUpInside)
        let hold = UILongPressGestureRecognizer(target: self, action: #selector(held(_:)))
        hold.minimumPressDuration = 0.35
        addGestureRecognizer(hold)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    @objc private func tapped() { onTurn?(shownOn != true) }

    @objc private func held(_ press: UILongPressGestureRecognizer) {
        guard press.state == .began else { return }
        Haptics.holdServer()
        onOpen?()
    }

    func show(animated: Bool) {
        let on = App.shared.auto.isOn
        guard on != shownOn else { return }
        let animated = animated && window != nil && shownOn != nil
        shownOn = on
        accessibilityTraits = on ? [.button, .selected] : .button
        let change = {
            self.capsule.contentView.backgroundColor = on ? Theme.accent : .clear
            self.icon.tintColor = on ? Theme.onAccent : .label
            self.label.textColor = on ? Theme.onAccent : .label
        }
        if animated {
            UIView.transition(with: capsule.contentView, duration: 0.22, options: [.transitionCrossDissolve, .allowUserInteraction], animations: change)
        } else {
            change()
        }
    }

    override var isHighlighted: Bool {
        didSet { UIView.animate(withDuration: 0.15) { self.alpha = self.isHighlighted ? 0.6 : 1 } }
    }
}
