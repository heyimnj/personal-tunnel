import UIKit

/// PTLab 3.20: the parts of a server's info sheet — a hero card and pills of actions.
enum InfoLook {
    static func chip(_ text: String) -> UIView {
        let label = UILabel(text, font: Theme.font(13, .semibold), color: Theme.text)
        let holder = UIView()
        holder.backgroundColor = UIColor.label.withAlphaComponent(0.08)
        holder.layer.cornerRadius = 11
        holder.layer.cornerCurve = .continuous
        holder.addSubview(label)
        label.pin(to: holder, insets: UIEdgeInsets(top: 3, left: 9, bottom: 3, right: 9))
        return holder
    }

    static func chips(_ texts: [String]) -> UIView {
        let stack = UIStackView(.horizontal, spacing: 6, alignment: .center, texts.prefix(4).map { chip($0) })
        let holder = UIView()
        holder.addSubview(stack)
        stack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: holder.leadingAnchor), stack.topAnchor.constraint(equalTo: holder.topAnchor),
            stack.bottomAnchor.constraint(equalTo: holder.bottomAnchor),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: holder.trailingAnchor),
        ])
        return holder
    }

    static let heroHeight: CGFloat = 104

    /// A large figure, a line under it and chips.
    static func hero(big: String, unit: String?, caption: String, chips texts: [String]) -> UIView {
        let figure = NSMutableAttributedString(string: big, attributes: [.font: Theme.fixed(44, .bold), .foregroundColor: Theme.text])
        if let unit {
            figure.append(NSAttributedString(string: " " + unit, attributes: [.font: Theme.fixed(20, .semibold), .foregroundColor: UIColor.secondaryLabel]))
        }
        let top = UILabel()
        top.attributedText = figure
        top.adjustsFontSizeToFitWidth = true
        top.minimumScaleFactor = 0.5
        top.heightAnchor.constraint(equalToConstant: 52).isActive = true
        let line = UILabel(caption, font: Theme.font(15), color: .secondaryLabel)
        line.heightAnchor.constraint(equalToConstant: 20).isActive = true
        var parts: [UIView] = [top, line]
        if !texts.isEmpty {
            let row = chips(texts)
            row.heightAnchor.constraint(equalToConstant: 32).isActive = true
            parts.append(row)
        }
        let stack = UIStackView(.vertical, spacing: 0, alignment: .fill, parts)
        return stack
    }

    struct Action {
        let symbol: String
        let title: String
        var destructive = false
        let run: () -> Void
    }

    /// Pills in a row.
    static func actions(_ actions: [Action]) -> UIView {
        let buttons = actions.map { action -> UIButton in
            var configuration = UIButton.Configuration.filled()
            configuration.title = action.title
            configuration.image = UIImage(systemName: action.symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold))
            configuration.imagePlacement = .leading
            configuration.imagePadding = 5
            configuration.cornerStyle = .capsule
            configuration.baseBackgroundColor = FormViewController.cellColor
            configuration.baseForegroundColor = action.destructive ? .systemRed : Theme.accentInk
            configuration.titleLineBreakMode = .byTruncatingTail
            configuration.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 8, bottom: 0, trailing: 8)
            configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
                var attributes = attributes
                attributes.font = Theme.font(15, .semibold)
                return attributes
            }
            let button = UIButton(configuration: configuration, primaryAction: UIAction { _ in
                Haptics.tap()
                action.run()
            })
            return button
        }
        let row = UIStackView(.horizontal, spacing: 8, alignment: .fill, buttons)
        row.distribution = .fillEqually
        return row
    }

    static let actionsHeight: CGFloat = 40
}
