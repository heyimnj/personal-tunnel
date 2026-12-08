import TunnelCore
import UIKit

/// Building blocks of the Classic look: thin frames, monospaced captions, dark slabs.
/// Sizes are 1.5.0's and stay fixed: its Classic screens did not follow the text size.
/// Only the form pages (03, 04) did, through `body`.
enum Classic {
    static func mono(_ text: String, _ size: CGFloat = 10, _ color: UIColor = .secondaryLabel, weight: UIFont.Weight = .medium, tracking: CGFloat = 0) -> UILabel {
        let label = UILabel(text, font: Theme.fixedMono(size, weight), color: color)
        if tracking != 0 { label.attributedText = NSAttributedString(string: text, attributes: [.kern: tracking]) }
        return label
    }

    /// 1.5.0 `microLabel`: 9 pt semibold monospaced.
    static func micro(_ text: String, _ color: UIColor = .secondaryLabel) -> UILabel {
        mono(text, 9, color, weight: .semibold)
    }

    static func text(_ text: String, _ size: CGFloat, _ weight: UIFont.Weight = .regular, _ color: UIColor = Theme.text, lines: Int = 1, tracking: CGFloat = 0) -> UILabel {
        let label = UILabel(text, font: Theme.fixed(size, weight), color: color, lines: lines)
        if tracking != 0 { label.attributedText = NSAttributedString(string: text, attributes: [.kern: tracking]) }
        return label
    }

    /// SF Rounded, which 1.5.0 used for server names and list titles.
    static func rounded(_ size: CGFloat, _ weight: UIFont.Weight = .regular) -> UIFont {
        let base = Theme.fixed(size, weight)
        guard (Prefs.fontFile ?? "").isEmpty, let descriptor = base.fontDescriptor.withDesign(.rounded) else { return base }
        return UIFont(descriptor: descriptor, size: size)
    }

    /// Text of the form pages, which follows the user's text size like 1.5.0's forms.
    static func body(_ text: String, _ size: CGFloat = 17, _ weight: UIFont.Weight = .regular, _ color: UIColor = Theme.text, lines: Int = 1) -> UILabel {
        UILabel(text, font: Theme.font(size, weight), color: color, lines: lines)
    }

    /// Rectangular flag from the asset catalogue, or the dark «XX» tile.
    static func flag(_ code: String?, width: CGFloat = 34, height: CGFloat = 24) -> UIView {
        let view: UIView
        if let code, let image = UIImage(named: "flag-\(code.lowercased())") {
            let imageView = UIImageView(image: image)
            imageView.contentMode = .scaleAspectFill
            imageView.clipsToBounds = true
            imageView.layer.borderWidth = 0.5
            imageView.layer.borderColor = UIColor.separator.cgColor
            view = imageView
        } else {
            let tile = UILabel("XX", font: Theme.fixedMono(9, .semibold), color: Theme.accentInk)
            tile.textAlignment = .center
            tile.backgroundColor = Theme.panel
            view = tile
        }
        view.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([view.widthAnchor.constraint(equalToConstant: width), view.heightAnchor.constraint(equalToConstant: height)])
        view.setContentHuggingPriority(.required, for: .horizontal)
        view.setContentCompressionResistancePriority(.required, for: .horizontal)
        return view
    }

    static func rule(_ color: UIColor = Theme.line) -> UIView {
        let line = UIView()
        line.backgroundColor = color
        line.heightAnchor.constraint(equalToConstant: 1).isActive = true
        return line
    }

    static func padded(_ view: UIView, _ insets: UIEdgeInsets) -> UIView {
        let box = UIView()
        box.addSubview(view)
        view.pin(to: box, insets: insets)
        return box
    }

    /// Session traffic as the 1.5.0 card wrote it: «—» before anything moved.
    static func traffic(_ bytes: Int64) -> String {
        bytes > 0 ? Format.bytes(bytes) : "—"
    }

    static func ping(_ entry: LatencyEntry?, testing: Bool, upper: Bool = true) -> String {
        if testing { return upper ? "··· MS" : "··· ms" }
        switch entry?.result {
        case let .delay(value)?: return upper ? "\(value) MS" : "\(value) ms"
        case let .failed(reason)?: return reason.title.uppercased()
        case nil: return upper ? "— MS" : "— ms"
        }
    }
}

/// A box with a thin border and an optional caption line on top.
final class ClassicFrame: UIView {
    let stack = UIStackView(.vertical, spacing: 0, alignment: .fill, [])

    init(caption: String? = nil, border: UIColor = UIColor.label.withAlphaComponent(0.7), width: CGFloat = 1) {
        super.init(frame: .zero)
        layer.borderWidth = width
        layer.borderColor = border.cgColor
        addSubview(stack)
        stack.pin(to: self)
        if let caption {
            stack.addArrangedSubview(Classic.padded(Classic.mono(caption, 10, Theme.text, weight: .bold, tracking: 0.6), UIEdgeInsets(top: 18, left: 18, bottom: 14, right: 18)))
            stack.addArrangedSubview(Classic.padded(Classic.rule(), UIEdgeInsets(top: 0, left: 18, bottom: 0, right: 18)))
        }
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    func add(_ view: UIView, insets: UIEdgeInsets = UIEdgeInsets(top: 0, left: 18, bottom: 0, right: 18)) {
        stack.addArrangedSubview(Classic.padded(view, insets))
    }
}

/// A row that calls back on tap, without the scale effect of the Minimal look.
final class ClassicRow: TapControl {
    init(_ content: UIView, insets: UIEdgeInsets = .zero, action: @escaping () -> Void) {
        super.init(frame: .zero)
        pressScale = 1
        content.isUserInteractionEnabled = false
        addSubview(content)
        content.pin(to: self, insets: insets)
        onTap = action
    }
}

/// Scrolling page with 20 pt margins used by every Classic tab.
class ClassicPage: UIViewController {
    let scroll = UIScrollView()
    let content = UIStackView(.vertical, spacing: 18, alignment: .fill, [])

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.background
        scroll.alwaysBounceVertical = true
        scroll.keyboardDismissMode = .onDrag
        view.addSubview(scroll)
        scroll.pin(to: view)
        scroll.addSubview(content)
        content.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            content.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 22),
            content.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -24),
            content.leadingAnchor.constraint(equalTo: scroll.frameLayoutGuide.leadingAnchor, constant: 20),
            content.trailingAnchor.constraint(equalTo: scroll.frameLayoutGuide.trailingAnchor, constant: -20),
        ])
        rebuild()
        Prefs.appearanceChanged.observe(self) { [weak self] in
            self?.view.backgroundColor = Theme.background
            self?.rebuild()
        }
    }

    /// 3.3 beta 3: views marked with `orderKey` glide from where they were when a
    /// rebuild moves them (a connected subscription rising, a connected server
    /// rising and going back).
    var animatesOrder = false
    static let orderPrefix = "order:"

    /// Clears and builds the page again; pages are small, so this is cheap.
    func rebuild() {
        let before = animatesOrder && view.window != nil && !UIAccessibility.isReduceMotionEnabled ? orderFrames() : [:]
        content.arrangedSubviews.forEach { $0.removeFromSuperview() }
        build()
        guard !before.isEmpty else { return }
        content.layoutIfNeeded()
        var moving: [UIView] = []
        for (key, view) in orderViews() {
            guard let old = before[key] else { continue }
            let now = view.convert(view.bounds, to: content)
            let dy = old.minY - now.minY
            guard abs(dy) > 0.5 else { continue }
            view.transform = CGAffineTransform(translationX: 0, y: dy)
            moving.append(view)
        }
        guard !moving.isEmpty else { return }
        UIView.animate(withDuration: 0.32, delay: 0, usingSpringWithDamping: 0.9, initialSpringVelocity: 0, options: [.allowUserInteraction]) {
            for view in moving { view.transform = .identity }
        }
    }

    private func orderViews() -> [String: UIView] {
        var result: [String: UIView] = [:]
        func walk(_ view: UIView) {
            if let key = view.accessibilityIdentifier, key.hasPrefix(Self.orderPrefix) {
                result[key] = view
                return
            }
            view.subviews.forEach(walk)
        }
        walk(content)
        return result
    }

    private func orderFrames() -> [String: CGRect] {
        // 3.3 beta 4: where a view is on screen now, so a rebuild during a glide
        // (the order is reported twice for one choice) carries on from there.
        orderViews().mapValues { view in
            let lift = view.layer.presentation()?.affineTransform().ty ?? 0
            return view.convert(view.bounds, to: content).offsetBy(dx: 0, dy: lift)
        }
    }

    func build() {}
}
