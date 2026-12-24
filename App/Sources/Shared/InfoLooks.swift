import UIKit

/// PTLab 3.20 (the owner chose mock-ups А, Б, В of 14.12): the parts of the info sheets
/// in the trial looks — Б's hero card and pills of actions, В's tiles and buttons.
enum InfoLook {
    static var look: Trial.Forms { Trial.forms }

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

    static func bar(_ share: CGFloat, tint: UIColor) -> UIView {
        let track = ShareBar()
        track.share = share
        track.tint = tint
        track.heightAnchor.constraint(equalToConstant: 6).isActive = true
        return track
    }

    /// Б: the hero card's height for what it shows.
    static func heroHeight(share: Bool, chips: Bool, note: Bool) -> CGFloat {
        52 + 20 + (share ? 16 : 0) + (chips ? 32 : 0) + (note ? 22 : 0)
    }

    /// Б: a large figure, a line under it, a bar of the share, chips and a quiet note.
    static func hero(big: String, unit: String?, caption: String, share: CGFloat?, chips texts: [String], note: String?, bigSize: CGFloat = 44) -> UIView {
        let figure = NSMutableAttributedString(string: big, attributes: [.font: Theme.fixed(bigSize, .bold), .foregroundColor: Theme.text])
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
        var parts: [UIView] = caption.isEmpty ? [top] : [top, line]
        if let share {
            let bar = bar(share, tint: share > 0.85 ? .systemRed : Theme.accent)
            let holder = UIView()
            holder.addSubview(bar)
            bar.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                bar.leadingAnchor.constraint(equalTo: holder.leadingAnchor), bar.trailingAnchor.constraint(equalTo: holder.trailingAnchor),
                bar.bottomAnchor.constraint(equalTo: holder.bottomAnchor),
            ])
            holder.heightAnchor.constraint(equalToConstant: 16).isActive = true
            parts.append(holder)
        }
        if !texts.isEmpty {
            let row = chips(texts)
            row.heightAnchor.constraint(equalToConstant: 32).isActive = true
            parts.append(row)
        }
        if let note {
            let label = UILabel(note, font: Theme.font(13), color: .secondaryLabel)
            label.heightAnchor.constraint(equalToConstant: 22).isActive = true
            parts.append(label)
        }
        let stack = UIStackView(.vertical, spacing: 0, alignment: .fill, parts)
        return stack
    }

    struct Tile {
        let symbol: String
        let title: String
        let value: String
        var share: CGFloat?
        var tint: UIColor = Theme.accent
    }

    static let tileHeight: CGFloat = 92

    static func tilesHeight(_ count: Int) -> CGFloat {
        let rows = CGFloat((count + 1) / 2)
        return rows * tileHeight + max(0, rows - 1) * 10 + 4
    }

    /// В: two tiles a row, each a sign, its name, a figure and maybe a bar.
    static func tiles(_ tiles: [Tile]) -> UIView {
        var rows: [UIView] = []
        var index = 0
        while index < tiles.count {
            let pair = Array(tiles[index ..< min(index + 2, tiles.count)])
            var cells = pair.map(tile)
            if cells.count == 1 { cells.append(UIView()) }
            let row = UIStackView(.horizontal, spacing: 10, alignment: .fill, cells)
            row.distribution = .fillEqually
            row.heightAnchor.constraint(equalToConstant: tileHeight).isActive = true
            rows.append(row)
            index += 2
        }
        let stack = UIStackView(.vertical, spacing: 10, alignment: .fill, rows)
        let holder = UIView()
        holder.addSubview(stack)
        stack.pin(to: holder, insets: UIEdgeInsets(top: 0, left: 0, bottom: 4, right: 0))
        return holder
    }

    private static func tile(_ tile: Tile) -> UIView {
        let card = UIView()
        card.backgroundColor = FormViewController.cellColor
        card.layer.cornerRadius = 20
        card.layer.cornerCurve = .continuous
        let sign = UIImageView(image: UIImage(systemName: tile.symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold)))
        sign.tintColor = tile.tint
        let name = UILabel(tile.title, font: Theme.font(13, .medium), color: .secondaryLabel)
        let head = UIStackView(.horizontal, spacing: 6, alignment: .center, [sign, name])
        let value = UILabel(tile.value, font: Theme.fixed(22, .bold), color: Theme.text)
        value.adjustsFontSizeToFitWidth = true
        value.minimumScaleFactor = 0.5
        var parts: [UIView] = [head, value]
        if let share = tile.share { parts.append(bar(share, tint: tile.tint)) }
        let stack = UIStackView(.vertical, spacing: 8, alignment: .fill, parts)
        card.addSubview(stack)
        stack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 14),
            stack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -14),
            stack.topAnchor.constraint(equalTo: card.topAnchor, constant: 14),
        ])
        return card
    }

    struct Action {
        let symbol: String
        let title: String
        var destructive = false
        let run: () -> Void
    }

    /// Б: pills in a row; В (`tall`): buttons with the sign above the name. `veiled`: on Home's
    /// background, in the settings' see-through veil with its hairline.
    static func actions(_ actions: [Action], tall: Bool, veiled: Bool = false) -> UIView {
        let buttons = actions.map { action -> UIButton in
            var configuration = UIButton.Configuration.filled()
            configuration.title = action.title
            configuration.image = UIImage(systemName: action.symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: tall ? 17 : 13, weight: .semibold))
            configuration.imagePlacement = tall ? .top : .leading
            configuration.imagePadding = tall ? 6 : 5
            configuration.cornerStyle = tall ? .large : .capsule
            configuration.baseBackgroundColor = veiled ? TrialGroup.fill : FormViewController.cellColor
            if veiled {
                configuration.background.strokeColor = TrialGroup.edge
                configuration.background.strokeWidth = 1 / UIScreen.main.scale
            }
            configuration.baseForegroundColor = action.destructive ? .systemRed : Theme.accentInk
            configuration.titleLineBreakMode = .byTruncatingTail
            configuration.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 8, bottom: 0, trailing: 8)
            configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
                var attributes = attributes
                attributes.font = Theme.font(tall ? 13 : 15, .semibold)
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

    static func actionsHeight(tall: Bool) -> CGFloat { tall ? 66 : 40 }
}

/// A thin rounded bar of a share.
final class ShareBar: UIView {
    var share: CGFloat = 0 { didSet { setNeedsLayout() } }
    var tint: UIColor = Theme.accent { didSet { fill.backgroundColor = tint } }
    private let fill = UIView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = UIColor.label.withAlphaComponent(0.1)
        fill.backgroundColor = tint
        addSubview(fill)
        clipsToBounds = true
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = bounds.height / 2
        fill.layer.cornerRadius = bounds.height / 2
        fill.frame = CGRect(x: 0, y: 0, width: bounds.width * min(1, max(0, share)), height: bounds.height)
    }
}
