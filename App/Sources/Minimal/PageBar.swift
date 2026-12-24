import UIKit

/// PTLab 3.19 (the owner: «the back button needs a big rework, not spot fixes» — it came in
/// dark, or not at all, for its first second on every page): a page past the first has a
/// bar of its own — the back button, the title and the page's buttons — inside the page,
/// not iOS's navigation bar over the whole stack. It is built with the page and moves with
/// it, so nothing is pictured, hidden or shown again on the way in or out, and its glass is
/// live from the first frame. iOS's bar stays hidden in these stacks (`BackSwipe`).
/// PTLab 3.33 (the owner: the system's blur and dimming at the top go here too): what scrolls
/// under it dissolves into the page's own background (`TopVeil`).
final class PageBar: UIView {
    static var height: CGFloat {
        if #available(iOS 26.0, *) { return 54 }
        return 44
    }

    private weak var controller: UIViewController?
    private weak var navigation: UINavigationController?
    private let back = UIButton(type: .system)
    private let label = UILabel()
    private let right = UIStackView()
    private weak var scroll: UIScrollView?
    private var watching: [NSKeyValueObservation] = []
    private var watchingItems: [NSKeyValueObservation] = []
    private var shownItems: [UIBarButtonItem] = []

    /// Puts the bar on a page past the first of `navigation` (once; again only refreshes it).
    static func install(on controller: UIViewController, in navigation: UINavigationController) {
        guard navigation.viewControllers.first !== controller, let view = controller.view else { return }
        if let bar = bar(of: controller) {
            bar.refresh()
            return
        }
        let bar = PageBar(controller, navigation)
        view.addSubview(bar)
        controller.additionalSafeAreaInsets.top += height
        controller.navigationItem.hidesBackButton = true
        if let scroll = view as? UIScrollView {
            bar.scroll = scroll
            bar.watching.append(scroll.observe(\.contentOffset, options: []) { [weak bar] _, _ in bar?.pin() })
            (scroll as? FormTableView)?.onLayout = { [weak bar] in bar?.pin() }
            bar.pin()
        } else {
            bar.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                bar.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: -height),
                bar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
                bar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
                bar.heightAnchor.constraint(equalToConstant: height),
            ])
        }
        bar.veil(view, of: controller)
    }

    /// The page's buttons as they are now (a page that changes them calls this).
    static func refresh(_ controller: UIViewController) {
        bar(of: controller)?.refresh()
    }

    private static func bar(of controller: UIViewController) -> PageBar? {
        guard controller.isViewLoaded else { return nil }
        return controller.view.subviews.lazy.compactMap { $0 as? PageBar }.first
    }

    private static func firstScroll(in view: UIView) -> UIScrollView? {
        for sub in view.subviews {
            if sub is PageBar { continue }
            if let scroll = sub as? UIScrollView { return scroll }
            if let found = firstScroll(in: sub) { return found }
        }
        return nil
    }

    private init(_ controller: UIViewController, _ navigation: UINavigationController) {
        self.controller = controller
        self.navigation = navigation
        super.init(frame: .zero)
        backgroundColor = .clear
        layer.zPosition = TopVeil.level + 1

        var config: UIButton.Configuration
        if #available(iOS 26.0, *) {
            config = .glass()
            config.cornerStyle = .capsule
        } else {
            config = .plain()
            if let index = navigation.viewControllers.firstIndex(of: controller), index > 0 {
                config.title = navigation.viewControllers[index - 1].title
            }
            config.imagePadding = 4
        }
        config.image = UIImage(systemName: "chevron.backward",
                               withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .semibold))
        config.baseForegroundColor = .label
        config.contentInsets = .zero
        back.configuration = config
        back.accessibilityLabel = L("Назад")
        back.addAction(UIAction { [weak self] _ in
            guard let self, let navigation = self.navigation, let controller = self.controller else { return }
            if navigation.topViewController === controller { navigation.popViewController(animated: true) }
        }, for: .touchUpInside)
        addSubview(back)

        label.font = Theme.fixed(17, .semibold)
        label.textColor = .label
        label.textAlignment = .center
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.8
        addSubview(label)

        right.axis = .horizontal
        right.spacing = 8
        right.alignment = .center
        addSubview(right)

        watching.append(controller.observe(\.title, options: []) { [weak self] _, _ in self?.refresh() })
        watching.append(controller.navigationItem.observe(\.title, options: []) { [weak self] _, _ in self?.refresh() })
        watching.append(controller.navigationItem.observe(\.rightBarButtonItems, options: []) { [weak self] _, _ in self?.refresh() })
        refresh()
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    /// The page's background between its rows and this bar, up to the top of the screen.
    private func veil(_ view: UIView, of controller: UIViewController) {
        ((view as? UIScrollView) ?? Self.firstScroll(in: view))?.hideTopEdge()
        if let table = view as? FormTableView {
            if table.veil == nil { table.veil = TopVeil(dressed: (controller as? FormViewController)?.dressed ?? false) }
        } else if !(view is UIScrollView) {
            TopVeil(dressed: false, colour: view.backgroundColor).stand(in: view, under: self)
        }
    }

    /// On a page that scrolls (the page is the list), the bar keeps its place under the top.
    private func pin() {
        guard let scroll else { return }
        let next = CGRect(x: scroll.contentOffset.x, y: scroll.contentOffset.y + scroll.safeAreaInsets.top - Self.height,
                          width: scroll.bounds.width, height: Self.height)
        if frame != next { frame = next }
        if scroll.subviews.last !== self { scroll.bringSubviewToFront(self) }
    }

    func refresh() {
        guard let controller else { return }
        let text = controller.navigationItem.title ?? controller.title
        if label.text != text { label.text = text }
        let items = Array((controller.navigationItem.rightBarButtonItems ?? []).reversed())
        if items.count != shownItems.count || zip(items, shownItems).contains(where: { $0 !== $1 }) {
            shownItems = items
            right.arrangedSubviews.forEach { $0.removeFromSuperview() }
            watchingItems = []
            for item in items {
                let view = button(for: item)
                right.addArrangedSubview(view)
                watchingItems.append(item.observe(\.isEnabled, options: []) { [weak view] item, _ in
                    (view as? UIControl)?.isEnabled = item.isEnabled
                })
            }
        }
        setNeedsLayout()
    }

    private func button(for item: UIBarButtonItem) -> UIView {
        if let custom = item.customView {
            custom.removeFromSuperview()
            return custom
        }
        var config: UIButton.Configuration
        if #available(iOS 26.0, *) {
            config = .glass()
            config.cornerStyle = .capsule
        } else {
            config = .plain()
        }
        config.baseForegroundColor = .label
        if let image = item.image {
            config.image = image.withConfiguration(UIImage.SymbolConfiguration(pointSize: 17, weight: .semibold))
            config.contentInsets = .zero
        } else {
            config.title = item.title
            config.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 14, bottom: 0, trailing: 14)
        }
        let button = UIButton(configuration: config)
        button.isEnabled = item.isEnabled
        button.accessibilityLabel = item.accessibilityLabel ?? item.title
        if let menu = item.menu {
            button.menu = menu
            button.showsMenuAsPrimaryAction = item.primaryAction == nil && item.action == nil
        }
        if let action = item.primaryAction {
            button.addAction(action, for: .touchUpInside)
        } else if let selector = item.action {
            button.addTarget(item.target, action: selector, for: .touchUpInside)
        }
        button.translatesAutoresizingMaskIntoConstraints = false
        let size: CGFloat = 44
        button.heightAnchor.constraint(equalToConstant: size).isActive = true
        if item.image != nil { button.widthAnchor.constraint(equalToConstant: size).isActive = true }
        return button
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let side: CGFloat = 16
        let size: CGFloat = 44
        let mid = bounds.height / 2
        let backWidth: CGFloat
        if #available(iOS 26.0, *) {
            backWidth = size
        } else {
            backWidth = min(bounds.width / 3, back.sizeThatFits(CGSize(width: bounds.width, height: size)).width)
        }
        back.frame = CGRect(x: side, y: mid - size / 2, width: backWidth, height: size)
        let fitted = right.systemLayoutSizeFitting(CGSize(width: bounds.width / 2, height: size))
        let rightWidth = right.arrangedSubviews.isEmpty ? 0 : fitted.width
        right.frame = CGRect(x: bounds.width - side - rightWidth, y: mid - size / 2, width: rightWidth, height: size)
        let room = max(back.frame.maxX, bounds.width - right.frame.minX) + 8
        label.frame = CGRect(x: room, y: 0, width: max(0, bounds.width - 2 * room), height: bounds.height)
    }
}
