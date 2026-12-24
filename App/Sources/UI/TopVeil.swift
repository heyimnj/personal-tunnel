import UIKit

/// PTLab 3.32 (the owner, on a server's «Информация»: the system's blur and dimming over the top
/// of the page must go): iOS lays both over whatever a page scrolls under its title. Here the
/// page's own background stands under the title instead, with a soft lower edge: what is
/// scrolled away dissolves there — nothing is blurred, nothing darkens, there is no band.
final class TopVeil: UIView {
    /// The content is whole again this far under the bar, and goes over this much.
    private static let past: CGFloat = 4
    private static let fade: CGFloat = 20

    /// The page's background in full, so that a picture lies here just as it does under the page.
    private let page = UIView()
    private var wallpaper: UIImageView?
    private let shape = CAGradientLayer()
    private let dressed: Bool

    /// `dressed`: the page is on Home's background (`InnerLook`), not on the plain one.
    init(dressed: Bool) {
        self.dressed = dressed
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        // Over the rows, whichever of them the list adds later.
        layer.zPosition = 5
        addSubview(page)
        shape.colors = [1, 1, 0.72, 0.24, 0].map { UIColor(white: 0, alpha: $0).cgColor }
        layer.mask = shape
        dress()
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    func dress() {
        page.backgroundColor = Theme.background
        if dressed { InnerLook.background(page, holder: &wallpaper) }
    }

    /// `seen`: what shows of the page, in the coordinates of the view this one is in; `bar`: how
    /// much of it, from the top, is under the bar.
    func place(over seen: CGRect, bar: CGFloat) {
        let next = CGRect(x: seen.minX, y: seen.minY, width: seen.width, height: bar > 0 ? bar + Self.past : 0)
        if frame != next { frame = next }
        let whole = CGRect(origin: .zero, size: seen.size)
        if page.frame != whole { page.frame = whole }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let start = max(0, 1 - Self.fade / max(1, bounds.height))
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        shape.frame = bounds
        shape.locations = [0, start, start + (1 - start) * 0.35, start + (1 - start) * 0.7, 1].map { NSNumber(value: Double($0)) }
        CATransaction.commit()
    }
}

extension UIViewController {
    /// The system's own blur and dimming over the top of `scroll` go; the bar's title and buttons stay.
    func clearTopEdge(of scroll: UIScrollView) {
        if #available(iOS 26.0, *) { scroll.topEdgeEffect.isHidden = true }
        let clear = UINavigationBarAppearance()
        clear.configureWithTransparentBackground()
        // The app's own title font (`RootViewController`): an appearance does not take it by itself.
        if let title = UINavigationBar.appearance().titleTextAttributes { clear.titleTextAttributes = title }
        navigationItem.standardAppearance = clear
        navigationItem.compactAppearance = clear
        navigationItem.scrollEdgeAppearance = clear
    }
}

/// A page of one scrolling view under the system's bar, with the veil at its top.
final class VeiledPage: UIViewController {
    private let scroll: UIScrollView
    private let veil = TopVeil(dressed: false)

    init(title: String, _ scroll: UIScrollView) {
        self.scroll = scroll
        super.init(nibName: nil, bundle: nil)
        self.title = title
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.background
        view.addSubview(scroll)
        scroll.pin(to: view)
        view.addSubview(veil)
        clearTopEdge(of: scroll)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        veil.place(over: view.bounds, bar: view.safeAreaInsets.top)
    }
}
