import TunnelCore
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// Coloured protocol tags under a server name. A pill is the plain rounded ground of its
/// text's own layer: no masking, so moving rows cost no offscreen passes, and (PTLab 3.40) no view of its own.
final class BadgeRow: UIView {
    private static let colors: [UIColor] = [.systemBlue, .systemOrange, .systemGreen, .systemPurple, .systemTeal]
    private var labels: [UILabel] = []
    private var shown: [String] = []

    private static let font = Theme.font(11, .semibold)
    private var widths: [CGFloat] = []
    /// 5.0 beta 8: the first of them on a server that goes through another one.
    static var chain: String { L("Цепочка") }
    /// PTLab 2.44: a held server's card shows every badge — the row wraps to more lines.
    var wraps = false
    var badges: [String] { shown }

    /// The height every badge takes at this width (wrapping).
    func wrappedHeight(for width: CGFloat) -> CGFloat {
        var x: CGFloat = 0, lines: CGFloat = 1
        for item in widths {
            if x > 0, x + item > width { lines += 1; x = 0 }
            x += item + 4
        }
        return widths.isEmpty ? 0 : lines * 17 + (lines - 1) * 4
    }

    /// Reuses its pills: a row scrolled into view only changes texts, it creates
    /// no views (creating them was the hitch while scrolling an open subscription).
    func set(_ badges: [String]) {
        guard badges != shown else { return }
        shown = badges
        while labels.count < badges.count {
            let label = UILabel("", font: BadgeRow.font, color: BadgeRow.colors[labels.count % 4])
            label.textAlignment = .center
            label.layer.cornerRadius = 8.5
            addSubview(label)
            labels.append(label)
            paint(label)
        }
        widths = badges.map(Self.width)
        // The protocol's own keep their colours behind it.
        let first = badges.first == Self.chain ? 1 : 0
        for (index, label) in labels.enumerated() {
            label.text = index < badges.count ? badges[index] : nil
            guard index < badges.count else { continue }
            // The core tag (3.1.13) keeps its own colour wherever it falls in the row.
            let color = index < first ? .secondaryLabel : BadgeRow.color(badges[index], at: index - first)
            if label.textColor != color {
                label.textColor = color
                paint(label)
            }
        }
        setNeedsLayout()
    }

    /// The layer's own ground: a label's `backgroundColor` would have square corners.
    private func paint(_ label: UILabel) {
        label.layer.backgroundColor = label.textColor.withAlphaComponent(0.13).resolvedColor(with: traitCollection).cgColor
    }

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        if traitCollection.hasDifferentColorAppearance(comparedTo: previous) { labels.forEach(paint) }
    }

    /// There are some dozen of them in all, and each was measured for every row it stands in.
    private static var measured: [String: CGFloat] = [:]

    private static func width(_ badge: String) -> CGFloat {
        if let width = measured[badge] { return width }
        let width = ceil((badge as NSString).size(withAttributes: [.font: BadgeRow.font]).width) + 12
        measured[badge] = width
        return width
    }

    private static func color(_ badge: String, at index: Int) -> UIColor {
        switch badge {
        case ProtocolFacts.xrayBadge: return .systemTeal
        case ProtocolFacts.singBoxBadge: return .systemIndigo
        default: return colors[index % 4]
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        var x: CGFloat = 0
        var y: CGFloat = 0
        for (index, label) in labels.enumerated() {
            guard index < widths.count else {
                label.isHidden = true
                continue
            }
            let width = widths[index]
            if wraps, x > 0, x + width > bounds.width { x = 0; y += 21 }
            let frame = CGRect(x: x, y: y, width: width, height: 17)
            if label.frame != frame { label.frame = frame }
            label.isHidden = false
            // Without room it is clear, not hidden: it can be seen going (`OrderFan`).
            let alpha: CGFloat = x + width > bounds.width ? 0 : 1
            if !wraps, label.alpha != alpha {
                UIView.performWithoutAnimation { label.alpha = alpha }
            }
            x += width + 4
        }
    }

    /// PTLab 3.34: which of the badges have room.
    var room: [Bool] { shown.indices.map { labels[$0].alpha > 0 } }
    func layer(at index: Int) -> CALayer { labels[index].layer }

    override var intrinsicContentSize: CGSize { CGSize(width: UIView.noIntrinsicMetric, height: 17) }
}

/// The «Серверы» sheet: subscriptions as cards that open into their servers.
final class MinimalServersViewController: UIViewController, UIScrollViewDelegate, UIAdaptivePresentationControllerDelegate, UISearchTextFieldDelegate {
    private let list = ServerListView()
    /// «Поиск», above the subscriptions: hidden under the bar, a pull down in the
    /// list brings it out (as in Telegram's chat list).
    private let search = UISearchTextField()
    private var query = ""
    /// Subscriptions the search found by their servers (opened to show them).
    private var searchFound = Set<Int64>()
    private var placedSearch = false
    /// The search's slot above the list (3.1.0: the field is 48 pt, was 40).
    private static let searchHeight: CGFloat = 64
    private static let searchFieldHeight: CGFloat = 48
    /// A well set into the sheet, darker than the cards and with a fine edge, so
    /// the search does not read as one more subscription (3.1.0).
    private static let searchFill = UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(white: 0, alpha: 0.42) : UIColor(red: 0.878, green: 0.878, blue: 0.898, alpha: 1)
    }
    private static let searchEdge = UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(white: 1, alpha: 0.10) : UIColor(white: 0, alpha: 0.06)
    }
    /// 3.5: the bar of the owner's «вариант A» — a large title on the left, «+»
    /// beside it, and a row of capsules under them (it was 70: ✕, title, three buttons).
    /// 3.5 beta 3: the owner chooses the sheet's layout on «Внешний вид»: «A» (the
    /// title on the left), «B» (the actions in a bar at the bottom), «C» (the
    /// search in the head, the order in segments).
    private enum Layout: String { case header, bottom, search }
    private let layout = Layout(rawValue: Prefs.serversLayout) ?? .header
    private var barHeight: CGFloat {
        switch layout {
        // 3.5 beta 4 (the owner): the head's buttons are larger in «A» and «C».
        case .header: return 146
        case .bottom: return 136
        case .search: return 140
        }
    }
    /// The search's slot in the list: only «A» tucks the search under its bar;
    /// «B» and «C» keep it in the head.
    private var searchSlot: CGFloat { layout == .header ? Self.searchHeight : 0 }
    /// «B»: the bottom bar's items.
    private let pingItem = BarItem()
    private let sortItem = BarItem()
    private let refreshItem = BarItem()
    private let moreItem = BarItem()
    /// «C»: the ping inside the search field, the order in segments, and the
    /// capsules of a selection in their place.
    private let pingDial = PingDial()
    private let segments = UISegmentedControl()
    private let selectionPills = UIStackView(.horizontal, spacing: 8, alignment: .fill, [])
    /// Where the last touch began, and whether the search was already out then:
    /// a pull closes the sheet from the bar, or from anywhere once the search is out.
    private var touchStart: CGPoint = .zero
    private var searchOutAtTouch = false
    /// Where the list was last let go towards: the search's out position or not.
    /// A second pull comes while the first one's motion is still settling (3.0.3
    /// counted the search as out only once the list had come to rest there, so a
    /// quick second pull did not close the sheet).
    private var headingToSearch = false
    /// The swipe from the left or right edge of the screen that closes the sheet.
    /// 3.0.5: on again at the owner's word, with the sheet's own closing (it goes
    /// down as from a pull) instead of 3.0.2's sideways slide. Rows do not start
    /// their swipe within `edgeWidth` of either edge.
    static let edgeCloseEnabled = true
    static let edgeWidth: CGFloat = 24
    /// The sheet is already on its way down (from an edge or a pull).
    private var closing = false
    private var expanded = Prefs.expandedSubscriptions
    private var ordered: [Subscription] = []
    private let subtitle = UILabel(font: Theme.font(13), color: .secondaryLabel)
    /// «Пинг», filling as the test goes (in selection: «Удалить»).
    private let pingButton = PillButton()
    /// The order of the list, tapped through (in selection: «Скопировать»).
    private let sortButton = PillButton()
    private let plusButton = UIButton(type: .system)
    /// «Выбрать несколько», as in 1.5.0: taps select, the bar offers delete and copy.
    private var selecting = false
    /// PTLab 3.27 (the owner): More → «Порядок серверов» orders the servers on this panel
    /// itself: a pin and a grip at the right of every subscription and server, ✕ ends it.
    private var ordering = false
    private var selectedSubscriptions = Set<Int64>()
    /// `subscriptionID:tag`.
    private var selectedNodes = Set<String>()
    private var selectionEmpty: Bool { selectedSubscriptions.isEmpty && selectedNodes.isEmpty }

    /// The sheet's background. PTLab 2.81 (the owner): Home's, as the settings have.
    static var page: UIColor {
        Theme.background
    }

    /// The panel, to be shown: the one that waits, as a rule (`ServersPanel`).
    static func wrapped() -> UIViewController {
        let controller = ServersPanel.shared.take()
        controller.modalPresentationStyle = .pageSheet
        if let sheet = controller.sheetPresentationController {
            sheet.detents = [.large()]
            sheet.preferredCornerRadius = 36
        }
        // What the system's theme is now, until it is up: that is what it has been drawn in.
        let style = Theme.userInterfaceStyle
        controller.overrideUserInterfaceStyle = style == .unspecified ? ServersPanel.shared.style : style
        return controller
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = MinimalServersViewController.page
        view.tintColor = Theme.accentInk
        // PTLab 3.40: as `TrialRootViewController` has it for the pages under it.
        view.tintAdjustmentMode = .normal
        // Made ahead, it is put together and filled in pieces of their own (`getReady`).
        guard !away else { return }
        putTogether()
        catchUp()
    }

    /// 5.0 beta 10: what the panel is put together from. All of it at once took the main thread for 50 ms.
    private enum Part: CaseIterable { case list, header, search, auto, rest }
    /// What is not there yet.
    private var missing = Part.allCases

    private func putTogether() { while putNext() {} }

    /// One part more. False: it was there already, with all the others.
    private func putNext() -> Bool {
        guard !missing.isEmpty else { return false }
        switch missing.removeFirst() {
        case .list:
            // 3.1.6: the swipe's symbols are ready before the first swipe.
            PlateButton.warmUp()
            buildList()
        case .header:
            buildHeader()
        case .search:
            buildSearch()
        case .auto:
            buildAuto()
        case .rest:
            buildEdgeClose()
            follow()
        }
        return true
    }

    /// From now on it shows what changes, as it changes.
    private func follow() {
        App.shared.store.library.observe(self, fireNow: false) { [weak self] _ in self?.changed { self?.catchUp() } }
        App.shared.latency.changed.observe(self, fireNow: false) { [weak self] keys in self?.changed { self?.refresh(keys); self?.showAuto() } }
        App.shared.latency.progress.observe(self, fireNow: false) { [weak self] progress in self?.changed { self?.show(progress) } }
        App.shared.refreshing.observe(self, fireNow: false) { [weak self] _ in self?.changed { self?.list.reconfigureHeaders() } }
        // PTLab 3.36 (the owner's log: frames came late around connecting): a server's row tells nothing
        // of the VPN but its outline, and that is `showLive`'s; all of them were filled again here,
        // those waiting ready as well.
        App.shared.tunnel.state.observe(self, fireNow: false) { [weak self] _ in self?.changed { self?.showLive(); self?.showAuto() } }
        // 3.3 beta 3: the connected server and subscription move (the list animates a reorder).
        App.shared.orderChanged.observe(self) { [weak self] in
            self?.changed {
                guard let self else { return }
                // First: the subscription just connected goes up once the accent has run round it. And
                // a restart on another server that came to nothing tells of itself here only.
                self.showLive()
                if !self.list.putsOffOrder() { self.reload() }
            }
        }
    }

    // MARK: Between two openings (`ServersPanel`)

    /// What a panel is made from once and for all, as it was then.
    let look = ServersPanel.shared.look
    /// On no screen, and not on its way there: it waits for its next opening.
    private var away = false
    /// What is still to be done for that.
    private enum Ahead: CaseIterable { case symbols, rows, view, parts, names, order, content, layout, picture, rest }
    private var ahead = Ahead.allCases
    private var unordered: [Int64]?
    private var laying: LaidAhead?
    private var drawing: DrawnAhead?

    /// What it shows has changed: that shows now, or, while it waits, as it is got ready or opens.
    private func changed(_ show: () -> Void) {
        if away { ServersPanel.shared.outOfDate(self) } else { show() }
    }

    func startAgain() {
        ahead = Ahead.allCases
        unordered = nil
        laying = nil
        drawing = nil
    }

    /// The theme has changed.
    func drawAnew() {
        list.drawAnew()
        startAgain()
    }

    /// Everything as it is now.
    private func catchUp() {
        expanded = Prefs.expandedSubscriptions
        // First: another server chosen with the VPN on, or a connection seen before, is in the accent from the start.
        showLive()
        showAuto()
        reload()
        showBar()
    }

    /// One piece of what its opening takes. False: there is nothing left to do.
    func getReady(for home: UIView) -> Bool {
        guard let step = ahead.first else { return false }
        var more = false
        switch step {
        case .symbols:
            PlateButton.warmUp()
        case .rows:
            more = list.stock(shownSubscriptions.map(\.id))
        case .view:
            // Drawn in the colours it is to be shown in: iOS has its own shades of them for a sheet.
            overrideUserInterfaceStyle = home.traitCollection.userInterfaceStyle
            if #available(iOS 17.0, *) { traitOverrides.userInterfaceLevel = .elevated }
            if !isViewLoaded {
                away = true
                loadViewIfNeeded()
                // As large as iOS makes a sheet: there it takes its own size.
                let top = home.window?.safeAreaInsets.top ?? 0
                view.frame = CGRect(x: 0, y: 0, width: home.bounds.width, height: home.bounds.height - top)
            }
            if #available(iOS 17.0, *) { view.updateTraitsIfNeeded() }
        case .parts:
            more = putNext()
        case .names:
            more = App.shared.store.tellAhead(shownSubscriptions)
        case .order:
            more = orderNext()
        case .content:
            catchUp()
        case .layout:
            let laying = laying ?? LaidAhead(list.parts + view.subviews.filter { $0 !== list } + [view])
            self.laying = laying
            more = laying.next()
        case .picture:
            let drawing = drawing ?? DrawnAhead(view)
            self.drawing = drawing
            more = drawing.next()
        case .rest:
            more = list.prepareAway()
        }
        if !more { ahead.removeFirst() }
        return true
    }

    private var shownSubscriptions: [Subscription] { App.shared.library.subscriptions.filter { !$0.nodes.isEmpty } }

    /// The servers of one subscription more are put in order (`sortedNodes` keeps it). False: those of all of them are.
    private func orderNext() -> Bool {
        var left = unordered ?? shownSubscriptions.map(\.id)
        if let id = left.popLast(), let subscription = App.shared.library.subscription(id) { _ = sortedNodes(subscription) }
        unordered = left
        return !left.isEmpty
    }

    /// Closed: it is as it was made, for the next time. False: it is still on the screen, or on it again.
    func park() -> Bool {
        guard viewIfLoaded?.window == nil, presentingViewController == nil, presentedViewController == nil else { return false }
        away = true
        overrideUserInterfaceStyle = ServersPanel.shared.style
        closing = false
        touchStart = .zero
        searchOutAtTouch = false
        headingToSearch = false
        query = ""
        search.resignFirstResponder()
        search.text = nil
        searchFound = []
        selecting = false
        selectedSubscriptions = []
        selectedNodes = []
        ordering = false
        orderPins = []
        barFinish?.cancel()
        barFinish = nil
        barSliding = false
        barShare = nil
        barFill.layer.removeAllAnimations()
        barFill.alpha = 1
        layoutBarFill()
        for case let menu as HoldMenuView in view.subviews { menu.drop() }
        list.ordering = false
        list.settle()
        startAgain()
        return true
    }

    /// It does not come back.
    func leave() { list.leave() }

    /// It waits on: all but what was drawn of it.
    func giveUpPictures() {
        guard let view = viewIfLoaded else { return }
        DrawnAhead.undo(view)
        list.giveUpPictures()
        startAgain()
    }

    #if LAB
    /// For `LabFilm`, which has no fingers: «Порядок серверов», and out of it; and what of the panel's own is not as it was made.
    func labOrder() { if ordering { endOrdering() } else { beginOrdering() } }
    func labEndSelection() { endSelection() }
    func labEdit(_ tag: String, in id: Int64) { edit(node: tag, in: id) }
    func labInspect(_ tag: String, in id: Int64) { inspect(tag, in: id) }
    var labList: ServerListView { list }
    /// What is to be done next of what an opening takes.
    var labStep: String { ahead.first.map { "\($0)" } ?? "nothing" }
    var labState: String {
        let typing = search.isFirstResponder ? " (being typed in)" : ""
        let menus = view.subviews.filter { $0 is HoldMenuView }.count
        let open = list.sections.filter { list.isOpen($0.id) }.count
        let down = Int(list.contentOffset.y - searchHidden)
        return ["query «\(query)»", "field «\(search.text ?? "")»\(typing)", "selecting \(selecting)", "ordering \(ordering)", "menus \(menus)", "\(down) pt down",
                "bar «\(subtitle.text ?? "")»", "subscriptions \(list.sections.count)", "open \(open)", "the plus \(plusCloses ? "closes" : "adds")"].joined(separator: ", ")
    }
    #endif

    // MARK: Header

    private func buildHeader() {
        switch layout {
        case .header: buildHeaderA()
        case .bottom: buildHeaderB()
        case .search: buildHeaderC()
        }
    }

    /// The bar of the page's tone and the grabber; «B» and «C» put their own in it.
    private func addBar() -> UIView {
        let bar = UIView()
        bar.backgroundColor = MinimalServersViewController.page
        view.addSubview(bar)
        bar.translatesAutoresizingMaskIntoConstraints = false
        let grabber = UIView()
        grabber.backgroundColor = UIColor.label.withAlphaComponent(0.22)
        grabber.layer.cornerRadius = 2.5
        grabber.isAccessibilityElement = true
        grabber.accessibilityLabel = L("Закрыть")
        grabber.accessibilityTraits = .button
        grabber.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(closeTapped)))
        grabber.translatesAutoresizingMaskIntoConstraints = false
        bar.addSubview(grabber)
        NSLayoutConstraint.activate([
            bar.topAnchor.constraint(equalTo: view.topAnchor), bar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            bar.trailingAnchor.constraint(equalTo: view.trailingAnchor), bar.heightAnchor.constraint(equalToConstant: barHeight),
            grabber.topAnchor.constraint(equalTo: bar.topAnchor, constant: 7), grabber.centerXAnchor.constraint(equalTo: bar.centerXAnchor),
            grabber.widthAnchor.constraint(equalToConstant: 36), grabber.heightAnchor.constraint(equalToConstant: 5),
        ])
        list.contentInset.top = barHeight + 6
        list.verticalScrollIndicatorInsets.top = barHeight + 6
        return bar
    }

    /// The red «+», as «A» draws it.
    private func stylePlus(size: CGFloat) {
        var config = UIButton.Configuration.filled()
        config.image = UIImage(systemName: "plus", withConfiguration: UIImage.SymbolConfiguration(pointSize: size > 50 ? 22 : 18, weight: .bold))
        config.baseBackgroundColor = Theme.accent
        config.baseForegroundColor = Theme.onAccent
        config.cornerStyle = .capsule
        plusButton.configuration = config
        plusButton.accessibilityLabel = L("Добавить")
        plusButton.addTarget(self, action: #selector(addTapped), for: .touchUpInside)
        plusButton.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([plusButton.widthAnchor.constraint(equalToConstant: size), plusButton.heightAnchor.constraint(equalToConstant: size)])
    }

    /// 3.5.20 (the owner): «…» opens the hold menu's card — the cards' own even
    /// tone, not the system's glass menu — under the button, nothing dimmed.
    @objc private func moreTapped(_ sender: UIView) {
        Haptics.item()
        let point = sender.convert(CGPoint(x: sender.bounds.midX, y: sender.bounds.midY), to: view)
        HoldMenuView.show(in: view, at: point, title: L("Ещё"), items: moreHoldItems(), source: (sender, sender.bounds, .null))
    }

    /// «B» (the owner's mock-up): the title in the middle over the search; ping,
    /// order, «+», update and «…» in a bar at the bottom of the sheet.
    private func buildHeaderB() {
        let bar = addBar()
        let title = UILabel(L("Серверы"), font: Theme.font(22, .bold))
        title.textAlignment = .center
        title.accessibilityTraits = .header
        subtitle.textAlignment = .center
        subtitle.lineBreakMode = .byTruncatingTail
        for item in [title, subtitle, search] as [UIView] {
            item.translatesAutoresizingMaskIntoConstraints = false
            bar.addSubview(item)
        }
        NSLayoutConstraint.activate([
            title.topAnchor.constraint(equalTo: bar.topAnchor, constant: 22), title.centerXAnchor.constraint(equalTo: bar.centerXAnchor),
            title.leadingAnchor.constraint(greaterThanOrEqualTo: bar.leadingAnchor, constant: 20),
            subtitle.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 1), subtitle.centerXAnchor.constraint(equalTo: bar.centerXAnchor),
            subtitle.leadingAnchor.constraint(greaterThanOrEqualTo: bar.leadingAnchor, constant: 20),
            search.topAnchor.constraint(equalTo: subtitle.bottomAnchor, constant: 12), search.heightAnchor.constraint(equalToConstant: 44),
            search.leadingAnchor.constraint(equalTo: bar.leadingAnchor, constant: 16), search.trailingAnchor.constraint(equalTo: bar.trailingAnchor, constant: -16),
        ])

        pingItem.addTarget(self, action: #selector(pingTapped), for: .touchUpInside)
        // 3.6.12 (the owner): the order opens the same menu as «Ещё» (`HoldMenuView`),
        // not the system's glass menu.
        sortItem.addTarget(self, action: #selector(bottomSortTapped(_:)), for: .touchUpInside)
        refreshItem.show(symbol: "arrow.clockwise", title: L("Обновить"), tint: .label)
        refreshItem.addTarget(self, action: #selector(refreshTapped), for: .touchUpInside)
        moreItem.show(symbol: "ellipsis", title: L("Ещё"), tint: .label)
        moreItem.addTarget(self, action: #selector(moreTapped(_:)), for: .touchUpInside)
        let room = UIView()
        room.isUserInteractionEnabled = false
        let row = UIStackView(.horizontal, spacing: 0, alignment: .fill, [pingItem, sortItem, room, refreshItem, moreItem])
        row.distribution = .fillEqually
        let panel = SolidCapsule()
        panel.layer.shadowColor = UIColor.black.cgColor
        panel.layer.shadowOpacity = 0.12
        panel.layer.shadowRadius = 16
        panel.layer.shadowOffset = CGSize(width: 0, height: 6)
        barFill.isUserInteractionEnabled = false
        barFill.backgroundColor = Theme.accent.withAlphaComponent(0.14)
        panel.contentView.addSubview(barFill)
        panel.contentView.addSubview(row)
        row.pin(to: panel.contentView, insets: UIEdgeInsets(top: 0, left: 6, bottom: 0, right: 6))
        view.addSubview(panel)
        animatedBar = panel
        stylePlus(size: 58)
        view.addSubview(plusButton)
        panel.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            panel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16), panel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            panel.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -8), panel.heightAnchor.constraint(equalToConstant: 66),
            plusButton.centerXAnchor.constraint(equalTo: panel.centerXAnchor), plusButton.centerYAnchor.constraint(equalTo: panel.centerYAnchor),
        ])
        list.contentInset.bottom = 66 + 20
        list.verticalScrollIndicatorInsets.bottom = 66 + 20
        showBar()
    }

    /// «C» (the owner's mock-up): the search in the head, with the ping inside
    /// it and «+» beside; the order in segments under them.
    private func buildHeaderC() {
        let bar = addBar()
        animatedBar = bar
        pingDial.addTarget(self, action: #selector(pingTapped), for: .touchUpInside)
        let more = UIButton(type: .system)
        more.setImage(UIImage(systemName: "ellipsis", withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .bold)), for: .normal)
        more.tintColor = .secondaryLabel
        more.accessibilityLabel = L("Ещё")
        more.addTarget(self, action: #selector(moreTapped(_:)), for: .touchUpInside)
        let accessory = UIStackView(.horizontal, spacing: 0, alignment: .center, [pingDial, more])
        NSLayoutConstraint.activate([more.widthAnchor.constraint(equalToConstant: 44), more.heightAnchor.constraint(equalToConstant: 44)])
        // 3.5.4 (the owner: the ping did nothing here): the buttons lie over the
        // field, not inside it as its right view — the field gave that view less
        // room than its buttons and kept their touches. The right view only keeps
        // the text clear of them.
        let holder = UIView(frame: CGRect(x: 0, y: 0, width: 90, height: 44))
        holder.isUserInteractionEnabled = false
        search.rightView = holder
        search.rightViewMode = .always
        stylePlus(size: 54)

        for (index, option) in Self.sorts.enumerated() { segments.insertSegment(withTitle: Self.title(option), at: index, animated: false) }
        segments.apportionsSegmentWidthsByContent = true
        segments.setTitleTextAttributes([.font: Theme.font(15, .medium)], for: .normal)
        segments.setTitleTextAttributes([.font: Theme.font(15, .semibold)], for: .selected)
        segments.addTarget(self, action: #selector(segmentChanged), for: .valueChanged)
        let more2 = UIButton(type: .system)
        more2.setImage(UIImage(systemName: "ellipsis", withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .bold)), for: .normal)
        more2.tintColor = .label
        more2.accessibilityLabel = L("Ещё")
        more2.addTarget(self, action: #selector(moreTapped(_:)), for: .touchUpInside)
        let moreCapsule = SolidCapsule()
        moreCapsule.contentView.addSubview(more2)
        more2.pin(to: moreCapsule.contentView)
        moreCapsule.widthAnchor.constraint(equalToConstant: 44).isActive = true
        pingButton.setContentHuggingPriority(.defaultLow, for: .horizontal)
        for item in [pingButton, sortButton, moreCapsule] as [UIView] { selectionPills.addArrangedSubview(item) }
        selectionPills.isHidden = true

        for item in [search, plusButton, segments, selectionPills] as [UIView] {
            item.translatesAutoresizingMaskIntoConstraints = false
            bar.addSubview(item)
        }
        NSLayoutConstraint.activate([
            search.topAnchor.constraint(equalTo: bar.topAnchor, constant: 22), search.heightAnchor.constraint(equalToConstant: 54),
            search.leadingAnchor.constraint(equalTo: bar.leadingAnchor, constant: 16), search.trailingAnchor.constraint(equalTo: plusButton.leadingAnchor, constant: -10),
            plusButton.trailingAnchor.constraint(equalTo: bar.trailingAnchor, constant: -16), plusButton.centerYAnchor.constraint(equalTo: search.centerYAnchor),
            segments.topAnchor.constraint(equalTo: search.bottomAnchor, constant: 10), segments.heightAnchor.constraint(equalToConstant: 44),
            segments.leadingAnchor.constraint(equalTo: bar.leadingAnchor, constant: 16), segments.trailingAnchor.constraint(equalTo: bar.trailingAnchor, constant: -16),
            selectionPills.topAnchor.constraint(equalTo: segments.topAnchor), selectionPills.bottomAnchor.constraint(equalTo: segments.bottomAnchor),
            selectionPills.leadingAnchor.constraint(equalTo: segments.leadingAnchor), selectionPills.trailingAnchor.constraint(equalTo: segments.trailingAnchor),
        ])
        accessory.translatesAutoresizingMaskIntoConstraints = false
        bar.addSubview(accessory)
        NSLayoutConstraint.activate([
            accessory.trailingAnchor.constraint(equalTo: search.trailingAnchor, constant: -4),
            accessory.centerYAnchor.constraint(equalTo: search.centerYAnchor),
        ])
        showBar()
    }

    @objc private func segmentChanged() {
        let index = segments.selectedSegmentIndex
        guard Self.sorts.indices.contains(index) else { return }
        Haptics.selection()
        apply(Self.sorts[index])
    }

    /// «B»: the order's item opens its menu (as «Ещё»); in a selection it copies.
    @objc private func bottomSortTapped(_ sender: UIView) {
        guard !selecting else { copySelected(); return }
        Haptics.item()
        let point = sender.convert(CGPoint(x: sender.bounds.midX, y: sender.bounds.midY), to: view)
        let items = Self.sorts.map { option in
            HoldMenuItem(title: Self.title(option), symbol: sort == option ? "checkmark" : Self.symbol(option)) { [weak self] in
                Haptics.selection()
                self?.apply(option)
            }
        }
        HoldMenuView.show(in: view, at: point, title: L("Сортировка"), items: items, source: (sender, sender.bounds, .null))
    }

    private static func symbol(_ sort: Sort) -> String {
        switch sort {
        case .manual: return "line.3.horizontal"
        case .name: return "textformat"
        case .latency: return "speedometer"
        case .recent: return "clock"
        }
    }

    @objc private func refreshTapped() {
        App.shared.refreshAll()
    }

    /// «A»: the title on the left, «+» beside it, capsules under them.
    private func buildHeaderA() {
        let bar = UIView()
        // The page's own tone, so the first card does not run into the bar.
        bar.backgroundColor = MinimalServersViewController.page
        view.addSubview(bar)
        animatedBar = bar
        bar.translatesAutoresizingMaskIntoConstraints = false
        // The sheet closes with a pull down (and the edge swipe): a grabber says so,
        // where the ✕ was.
        let grabber = UIView()
        grabber.backgroundColor = UIColor.label.withAlphaComponent(0.22)
        grabber.layer.cornerRadius = 2.5
        grabber.isAccessibilityElement = true
        grabber.accessibilityLabel = L("Закрыть")
        grabber.accessibilityTraits = .button
        grabber.isUserInteractionEnabled = true
        grabber.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(closeTapped)))
        let title = UILabel(L("Серверы"), font: Theme.font(28, .bold))
        title.accessibilityTraits = .header
        subtitle.lineBreakMode = .byTruncatingTail

        var plusConfig = UIButton.Configuration.filled()
        plusConfig.image = UIImage(systemName: "plus", withConfiguration: UIImage.SymbolConfiguration(pointSize: 18, weight: .bold))
        plusConfig.baseBackgroundColor = Theme.accent
        plusConfig.baseForegroundColor = Theme.onAccent
        plusConfig.cornerStyle = .capsule
        plusButton.configuration = plusConfig
        plusButton.accessibilityLabel = L("Добавить")
        plusButton.addTarget(self, action: #selector(addTapped), for: .touchUpInside)

        pingButton.addTarget(self, action: #selector(pingTapped), for: .touchUpInside)
        sortButton.addTarget(self, action: #selector(sortTapped), for: .touchUpInside)
        let more = UIButton(type: .system)
        more.setImage(UIImage(systemName: "ellipsis", withConfiguration: UIImage.SymbolConfiguration(pointSize: 19, weight: .bold)), for: .normal)
        more.tintColor = .label
        more.accessibilityLabel = L("Ещё")
        more.addTarget(self, action: #selector(moreTapped(_:)), for: .touchUpInside)
        let moreGlass = SolidCapsule()
        moreGlass.contentView.addSubview(more)
        more.pin(to: moreGlass.contentView)
        sortButton.setContentHuggingPriority(.required, for: .horizontal)
        pingButton.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let pills = UIStackView(.horizontal, spacing: 8, alignment: .fill, [pingButton, sortButton, moreGlass])

        for item in [grabber, title, subtitle, plusButton, pills] as [UIView] {
            item.translatesAutoresizingMaskIntoConstraints = false
            bar.addSubview(item)
        }
        NSLayoutConstraint.activate([
            bar.topAnchor.constraint(equalTo: view.topAnchor), bar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            bar.trailingAnchor.constraint(equalTo: view.trailingAnchor), bar.heightAnchor.constraint(equalToConstant: barHeight),
            grabber.topAnchor.constraint(equalTo: bar.topAnchor, constant: 7), grabber.centerXAnchor.constraint(equalTo: bar.centerXAnchor),
            grabber.widthAnchor.constraint(equalToConstant: 36), grabber.heightAnchor.constraint(equalToConstant: 5),
            title.topAnchor.constraint(equalTo: bar.topAnchor, constant: 24), title.leadingAnchor.constraint(equalTo: bar.leadingAnchor, constant: 20),
            title.trailingAnchor.constraint(lessThanOrEqualTo: plusButton.leadingAnchor, constant: -12),
            subtitle.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 1), subtitle.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            subtitle.trailingAnchor.constraint(lessThanOrEqualTo: plusButton.leadingAnchor, constant: -12),
            plusButton.trailingAnchor.constraint(equalTo: bar.trailingAnchor, constant: -16), plusButton.centerYAnchor.constraint(equalTo: title.centerYAnchor),
            plusButton.widthAnchor.constraint(equalToConstant: 52), plusButton.heightAnchor.constraint(equalToConstant: 52),
            pills.leadingAnchor.constraint(equalTo: bar.leadingAnchor, constant: 16), pills.trailingAnchor.constraint(equalTo: bar.trailingAnchor, constant: -16),
            pills.bottomAnchor.constraint(equalTo: bar.bottomAnchor, constant: -10), pills.heightAnchor.constraint(equalToConstant: 50),
            moreGlass.widthAnchor.constraint(equalToConstant: 50),
        ])
        list.contentInset.top = barHeight + 6
        list.verticalScrollIndicatorInsets.top = barHeight + 6
        showBar()
    }

    override func accessibilityPerformEscape() -> Bool {
        closeTapped()
        return true
    }

    /// «По порядку» → «По имени» → «По задержке» → «Недавние» → «По порядку».
    private enum Sort { case manual, name, latency, recent }

    private var sort: Sort {
        if Prefs.sortByRecent { return .recent }
        return Prefs.sortByLatency ? .latency : (Prefs.arrangement.byName ? .name : .manual)
    }

    private static func title(_ sort: Sort) -> String {
        switch sort {
        case .manual: return L("По порядку")
        case .name: return L("По имени")
        case .latency: return L("По задержке")
        case .recent: return L("Недавние")
        }
    }

    private static let sorts: [Sort] = [.manual, .name, .latency, .recent]

    @objc private func sortTapped() {
        Haptics.selection()
        if selecting {
            copySelected()
            return
        }
        let index = Self.sorts.firstIndex(of: sort) ?? 0
        apply(Self.sorts[(index + 1) % Self.sorts.count])
    }

    private func apply(_ next: Sort) {
        var arrangement = Prefs.arrangement
        arrangement.byName = next == .name
        Prefs.sortByLatency = next == .latency
        Prefs.sortByRecent = next == .recent
        Prefs.arrangement = arrangement
        reload()
        showBar()
    }

    /// What the bar says: the list (subscriptions and servers), or the selection.
    private var listSummary: String {
        let library = App.shared.library
        let subscriptions = library.subscriptions.filter { !$0.isStandalone }.count
        let servers = library.subscriptions.reduce(0) { $0 + $1.nodes.count }
        let parts = [subscriptions > 0 ? Format.plural(subscriptions, L("подписка"), L("подписки"), L("подписок")) : nil,
                     Format.plural(servers, L("сервер"), L("сервера"), L("серверов"))].compactMap { $0 }
        return parts.joined(separator: " · ")
    }

    /// Whether the bar last showed a selection; the bar the change cross-fades.
    private var barSelecting = false
    private var barOrdering = false
    private weak var animatedBar: UIView?
    /// «B»'s bar fills with the accent as a test runs, as «A»'s «Пинг» capsule
    /// does (3.6.15, the owner: the whole bar, left to right).
    private let barFill = UIView()
    private var barShare: CGFloat?

    /// The capsules: ping and the order, or (selecting) delete and copy. 3.5.19 (the
    /// owner: the buttons swapped at once, with a jerk): going into or out of a
    /// selection the bar cross-fades and the ＋ turns a quarter into ✕.
    private func showBar() {
        let changed = barSelecting != selecting || barOrdering != ordering
        barSelecting = selecting
        barOrdering = ordering
        setAside(selecting || ordering, animated: changed && viewIfLoaded?.window != nil)
        guard changed, viewIfLoaded?.window != nil else {
            showBarNow()
            setPlus(closing: selecting || ordering)
            return
        }
        if let bar = animatedBar {
            UIView.transition(with: bar, duration: 0.3, options: [.transitionCrossDissolve, .allowUserInteraction, .beginFromCurrentState], animations: { self.showBarNow() })
        } else {
            showBarNow()
        }
        UIView.animate(withDuration: 0.45, delay: 0, usingSpringWithDamping: 0.78, initialSpringVelocity: 0, options: [.allowUserInteraction, .beginFromCurrentState]) {
            self.setPlus(closing: self.selecting || self.ordering)
        }
    }

    /// ＋ to add, or (selecting) the same ＋ turned into ✕ on a quiet plate.
    private var plusCloses = false

    private func setPlus(closing: Bool) {
        guard closing != plusCloses || closing else { return }
        plusCloses = closing
        plusButton.transform = closing ? CGAffineTransform(rotationAngle: .pi / 4) : .identity
        guard var config = plusButton.configuration else { return }
        config.baseBackgroundColor = closing ? UIColor.tertiarySystemFill : Theme.accent
        config.baseForegroundColor = closing ? .label : Theme.onAccent
        plusButton.configuration = config
        plusButton.accessibilityLabel = closing ? (ordering ? L("Готово") : L("Отменить выбор")) : L("Добавить")
    }

    private func showBarNow() {
        if selecting {
            pingButton.show(symbol: "trash", title: L("Удалить"), tint: .systemRed, detail: nil, progress: nil)
            pingButton.accessibilityLabel = L("Удалить выбранное")
            sortButton.show(symbol: "doc.on.doc", title: L("Скопировать"), tint: .label, detail: nil, progress: nil)
            sortButton.accessibilityLabel = L("Скопировать выбранные ссылки")
            for button in [pingButton, sortButton] where button.isEnabled == selectionEmpty { button.isEnabled = !selectionEmpty }
            show(subtitle: Lf("Выбрано: %@", "\(selectedSubscriptions.count + selectedNodes.count)"))
            if layout == .bottom { fillBar(nil) }
        } else {
            for button in [pingButton, sortButton] where !button.isEnabled { button.isEnabled = true }
            sortButton.show(symbol: "arrow.up.arrow.down", title: Self.title(sort), tint: .label, detail: nil, progress: nil)
            sortButton.accessibilityLabel = L("Сортировка") + ": " + Self.title(sort)
            show(App.shared.latency.progress.value)
        }
        switch layout {
        case .header:
            break
        case .bottom:
            if selecting {
                pingItem.show(symbol: "trash", title: L("Удалить"), tint: .systemRed)
                sortItem.show(symbol: "doc.on.doc", title: L("Скопировать"), tint: .label)
            } else {
                sortItem.show(symbol: "line.3.horizontal.decrease", title: Self.title(sort), tint: .label)
                sortItem.accessibilityLabel = L("Сортировка") + ": " + Self.title(sort)
            }
            let enabled = !selecting || !selectionEmpty
            for item in [pingItem, sortItem] where item.isEnabled != enabled { item.isEnabled = enabled }
        case .search:
            segments.hide(selecting)
            selectionPills.hide(!selecting)
            segments.selectedSegmentIndex = Self.sorts.firstIndex(of: sort) ?? 0
            pingDial.hide(selecting)
            if selecting { search.placeholder = subtitle.text }
        }
    }

    /// PTLab 2.22 (the owner: at 100 of 100 the fill vanished before it was full):
    /// at the end of a test the fill runs to the end, stays a moment and fades.
    /// 3.6.25: in the app too.
    static let barHoldsAtEnd = true
    /// PTLab 2.33: the end of the fill slides away to the right (in PTLab only, until the owner chooses).
    /// 3.8: in the app too.
    static let barSlidesAway = true
    private var barFinish: DispatchWorkItem?
    /// 3.8 beta 5 (the owner: ping, then fold a subscription — the fill vanished instead of
    /// sliding away): while it slides, a layout of the sheet leaves it be (it put the fill
    /// back in place mid-way).
    private var barSliding = false

    /// The test is over: complete — the fill runs to the end, stays 0.425 s, fades;
    /// stopped — it fades from where it is.
    private func finishBar(complete: Bool) {
        guard Self.barHoldsAtEnd, barShare != nil else { fillBar(nil); return }
        barFinish?.cancel()
        let run: TimeInterval = complete ? 0.3 : 0
        if complete {
            barShare = 1
            UIView.animate(withDuration: run, delay: 0, options: [.beginFromCurrentState, .curveEaseOut]) { self.layoutBarFill() }
        }
        let work = DispatchWorkItem { [weak self] in
            // PTLab 2.30 (the owner: the trims of 2.23–2.29 were meant for the hold, not
            // the fade): the fade back at 0.45 s; 3.6.25 (the owner: smoother, slower): 0.6 s.
            UIView.animate(withDuration: Self.barSlidesAway ? 0.45 : 0.6, delay: 0, options: [Self.barSlidesAway ? .curveEaseIn : .curveEaseInOut], animations: {
                guard let self else { return }
                if Self.barSlidesAway, let box = self.barFill.superview {
                    self.barSliding = true
                    // PTLab 2.33 (the owner's note): the fill leaves to the right edge
                    // instead of fading where it stands.
                    // 3.8.1 (the owner): a test stopped before its end — the same slide the
                    // other way, to the left edge.
                    self.barFill.frame = CGRect(x: complete ? box.bounds.width : 0, y: 0, width: 0, height: box.bounds.height)
                } else {
                    self.barFill.alpha = 0
                }
            }, completion: { _ in
                guard let self else { return }
                self.barSliding = false
                guard self.barFinish?.isCancelled == false else { return }
                self.barFinish = nil
                self.barShare = nil
                self.layoutBarFill()
                self.barFill.alpha = 1
            })
        }
        barFinish = work
        // 2.30 (the owner): the full fill stays 0.8 s (was 1.2); 3.6.25: 0.675 s; 3.6.26: 0.425 s;
        // 3.8 beta 2 / PTLab 2.34: 0.2 s.
        DispatchQueue.main.asyncAfter(deadline: .now() + run + (complete ? 0.2 : 0.1), execute: work)
    }

    /// The fill follows the test; it does not jump back when a new one starts.
    private func fillBar(_ share: CGFloat?) {
        if share != nil, let finish = barFinish {
            // A new test while the last one's fill still shows.
            finish.cancel()
            barFinish = nil
            barSliding = false
            barFill.layer.removeAllAnimations()
            barFill.alpha = 1
            barShare = nil
        }
        let was = barShare
        barShare = share
        if let share, let was, share >= was {
            UIView.animate(withDuration: 0.3, delay: 0, options: [.beginFromCurrentState, .curveEaseOut]) { self.layoutBarFill() }
        } else {
            layoutBarFill()
        }
    }

    private func layoutBarFill() {
        guard let box = barFill.superview, !barSliding else { return }
        barFill.frame = CGRect(x: 0, y: 0, width: box.bounds.width * max(0, min(1, barShare ?? 0)), height: box.bounds.height)
    }

    /// Set again, the same text would be laid out and drawn once more.
    private func show(subtitle text: String) {
        if subtitle.text != text { subtitle.text = text }
    }

    private func show(_ progress: LatencyProgress) {
        guard !selecting else { return }
        if progress.running {
            pingButton.show(symbol: "stop.fill", title: L("Стоп"), tint: Theme.accentInk, detail: "\(progress.done)/\(progress.total)",
                            progress: progress.total > 0 ? Double(progress.done) / Double(progress.total) : 0)
            pingButton.accessibilityLabel = L("Остановить проверку")
        } else {
            pingButton.show(symbol: "waveform.path.ecg", title: L("Пинг"), tint: Theme.accentInk, detail: nil, progress: nil)
            pingButton.accessibilityLabel = L("Проверить пинг")
        }
        show(subtitle: listSummary)
        let fraction = progress.total > 0 ? Double(progress.done) / Double(progress.total) : 0
        switch layout {
        case .header:
            break
        case .bottom:
            pingItem.show(symbol: progress.running ? "stop.fill" : "waveform.path.ecg",
                          title: progress.running ? "\(progress.done)/\(progress.total)" : L("Пинг"), tint: Theme.accentInk)
            pingItem.accessibilityLabel = progress.running ? L("Остановить проверку") : L("Проверить пинг")
            if progress.running {
                fillBar(CGFloat(fraction))
            } else {
                finishBar(complete: progress.total > 0 && progress.done >= progress.total)
            }
        case .search:
            pingDial.show(running: progress.running, progress: fraction)
            let servers = App.shared.library.subscriptions.reduce(0) { $0 + $1.nodes.count }
            search.placeholder = progress.running ? Lf("Проверено %@ из %@", "\(progress.done)", "\(progress.total)") : L("Серверы") + " · \(servers)"
        }
    }

    private func moreHoldItems() -> [HoldMenuItem] {
        var items = [HoldMenuItem(title: L("Порядок серверов"), symbol: "list.number") { [weak self] in
            // PTLab 3.27 (the owner): no page of its own any more — the order is set here.
            self?.beginOrdering()
        }]
        if selecting {
            if !selectionEmpty {
                items.append(HoldMenuItem(title: L("Закрепить выбранное"), symbol: "pin") { [weak self] in self?.pinSelected(true) })
                items.append(HoldMenuItem(title: L("Открепить выбранное"), symbol: "pin.slash") { [weak self] in self?.pinSelected(false) })
            }
            if !selectedNodes.isEmpty {
                items.append(HoldMenuItem(title: L("Проверить выбранные узлы"), symbol: "waveform.path.ecg") { [weak self] in self?.pingSelected() })
            }
            if selectedNodes.count == 1, let only = selectedNodes.first.flatMap(Self.split) {
                items.append(HoldMenuItem(title: L("Информация"), symbol: "info.circle") { [weak self] in self?.inspect(only.1, in: only.0) })
            }
        } else {
            items.append(HoldMenuItem(title: L("Закрепить текущий сервер"), symbol: "pin") { [weak self] in self?.pinCurrentServer() })
        }
        items.append(HoldMenuItem(title: L("Обновить подписки"), symbol: "arrow.clockwise") { App.shared.refreshAll() })
        // 3.5.20 (the owner): only while at least one subscription is open; 3.5.21:
        // last, at the edge, where an item that comes and goes is seen.
        let open = App.shared.library.subscriptions.filter { !$0.isStandalone && list.isOpen($0.id) }.map(\.id)
        if !open.isEmpty {
            items.append(HoldMenuItem(title: L("Свернуть все подписки"), symbol: "rectangle.compress.vertical") { [weak self] in self?.collapse(open) })
        }
        return items
    }

    private func pinCurrentServer() {
        let library = App.shared.library
        guard let subscription = library.activeSubscription, let node = library.activeNode else { return }
        var next = Prefs.arrangement
        let key = subscription.isStandalone ? Arrangement.subscription(subscription.id) : Arrangement.server(subscription.id, node.id)
        if !next.isPinned(key) { next.togglePin(key) }
        Prefs.arrangement = next
        reload()
    }

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        search.layer.borderColor = Self.searchEdge.resolvedColor(with: traitCollection).cgColor
    }

    /// 3.5 beta 4: the sheet is on screen (or on its way): Home's server capsule
    /// turns its chevron down while it is.
    static let shown = Observable(false)

    /// PTLab 3.38: the panel comes and goes at the screen's full rate.
    private let rate = FullRate()

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        presentationController?.delegate = self
        Self.shown.set(true)
        rate.on = animated
        Haptics.prepare()
        guard away else { return }
        away = false
        laying = nil
        drawing = nil
        // Asked for before it was ready: what is missing comes now.
        putTogether()
        // Always: some of what it shows changes without a word (the time, a setting).
        catchUp()
        // At its top, the search tucked away.
        placedSearch = false
        view.setNeedsLayout()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        rate.on = false
        // From now on it follows the system's theme by itself.
        if overrideUserInterfaceStyle != Theme.userInterfaceStyle { overrideUserInterfaceStyle = Theme.userInterfaceStyle }
        list.prewarm()
        up = true
        showLive()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        rate.on = false
        up = false
        guard isBeingDismissed || presentingViewController == nil else { return }
        // Once iOS is done with it.
        DispatchQueue.main.async { ServersPanel.shared.put(back: self) }
    }

    // MARK: What the VPN goes through

    /// PTLab 3.32 (the owner: the chosen server and its subscription flow from their own colour
    /// into the accent as the VPN connects): the beginning (`App.carrier`) the accent was last seen
    /// coming in for.
    private static var seen: Date?
    /// PTLab 3.35 (the owner: opening the panel much later, the animation looked like a new
    /// connection): one made while the panel was away is seen as the panel opens next, but no
    /// later than this; after that the accent is in from the start. So it is after the app was
    /// unloaded (`App.carrier`).
    private static let fresh: TimeInterval = 10
    /// The panel is up: what changes is seen changing.
    private var up = false

    private var chosen: ServerListView.Live? {
        let library = App.shared.library
        guard let subscription = library.activeSubscription, let node = library.selectedNodeID(in: subscription) else { return nil }
        return ServerListView.Live(subscription: subscription.id, node: node)
    }

    /// What the VPN goes through is in the accent: the chosen server and its subscription. (Where a
    /// rule sends some of the traffic makes no difference.)
    ///
    /// PTLab 3.34 (the owner: a server chosen with the VPN on took the subscription's colour first,
    /// then the accent): it stays in while the VPN goes over to another server, by itself or
    /// stopping and starting again. PTLab 3.35 (the owner): another subscription's server — the
    /// accent runs round that one; another of the same one — it does not.
    private func showLive() {
        let carrier = App.shared.carrier
        let next = carrier == nil ? nil : chosen
        let new = carrier.map { $0.since != Self.seen && Date().timeIntervalSince($0.since) < Self.fresh } ?? false
        // The panel is on its way in: what is new waits until it is up, all in their own colours.
        guard up || !new else {
            list.setLive(nil, .atOnce)
            return
        }
        list.setLive(next, !up ? .atOnce : new ? .flow : .fade)
        Self.seen = carrier?.since
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        rate.on = animated
        list.rest()
        if isBeingDismissed || presentingViewController == nil { Self.shown.set(false) }
    }

    /// A pull that went back: the sheet stays.
    func presentationControllerDidAttemptToDismiss(_: UIPresentationController) {
        Self.shown.set(true)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        layoutBarFill()
        if layout == .header {
            search.frame = CGRect(x: ServerListView.margin, y: 4, width: max(0, list.bounds.width - 2 * ServerListView.margin), height: Self.searchFieldHeight)
        }
        placeAuto()
        // Each frame of a subscription on its way open comes here: changed, it is seen to in `traitCollectionDidChange`.
        if !placedSearch { search.layer.borderColor = Self.searchEdge.resolvedColor(with: traitCollection).cgColor }
        if !placedSearch, list.bounds.height > 0 {
            placedSearch = true
            list.layoutIfNeeded()
            list.contentOffset.y = searchHidden
        }
    }

    // MARK: Search

    /// The list's offsets with the search field out and tucked under the bar.
    private var searchShown: CGFloat { -list.adjustedContentInset.top }
    private var searchHidden: CGFloat { searchShown + searchSlot }

    private func buildSearch() {
        search.placeholder = L("Поиск")
        search.font = Theme.font(.body)
        search.returnKeyType = .search
        // 3.10.3 (the owner: only a swipe hid the keyboard, and a swipe easily closed the
        // sheet): a bar over the keyboard with a button that hides it.
        let accessory = UIToolbar(frame: CGRect(x: 0, y: 0, width: 320, height: 44))
        let hide = UIBarButtonItem(image: UIImage(systemName: "keyboard.chevron.compact.down"), primaryAction: UIAction { [weak self] _ in
            self?.search.resignFirstResponder()
        })
        hide.accessibilityLabel = L("Скрыть клавиатуру")
        hide.tintColor = Theme.accentInk
        accessory.items = [UIBarButtonItem(systemItem: .flexibleSpace), hide]
        accessory.sizeToFit()
        search.inputAccessoryView = accessory
        search.autocorrectionType = .no
        search.autocapitalizationType = .none
        search.clearButtonMode = .whileEditing
        search.backgroundColor = Self.searchFill
        search.borderStyle = .none
        search.layer.borderWidth = 1 / UIScreen.main.scale
        search.layer.cornerRadius = Self.searchFieldHeight / 2
        search.leftView?.tintColor = .secondaryLabel
        search.layer.cornerCurve = .continuous
        search.clipsToBounds = true
        search.delegate = self
        search.addTarget(self, action: #selector(searchChanged), for: .editingChanged)
        if layout == .header {
            list.addSubview(search)
        } else {
            // In the head: the cards' colour, as the mock-ups have it.
            search.backgroundColor = SurfaceView.card
            search.layer.borderWidth = 0
            search.layer.cornerRadius = layout == .bottom ? 22 : 27
        }
        list.leading = searchSlot
        list.delegate = self
        list.keyboardDismissMode = .onDrag
        // Touches are noted (never taken) to tell a pull on the bar from one in the list.
        let recorder = TouchRecorder { [weak self] point in
            guard let self else { return }
            self.touchStart = point
            self.searchOutAtTouch = self.searchIsOut(atTouch: true)
        }
        view.addGestureRecognizer(recorder)
    }

    /// The search is out, or on its way out from the last pull. `atTouch`: a new
    /// touch has landed; a list still settling towards the search is put there at
    /// once (a few points at most), so the sheet's own pull can take over from the
    /// first point of the gesture.
    private func searchIsOut(atTouch: Bool) -> Bool {
        guard placedSearch else { return false }
        let offset = list.contentOffset.y
        if offset <= searchShown + 1 { return true }
        guard headingToSearch, !list.isDragging, offset < searchHidden - 0.5 else { return false }
        if atTouch {
            list.setContentOffset(CGPoint(x: list.contentOffset.x, y: searchShown), animated: false)
        }
        return true
    }

    @objc private func searchChanged() {
        let next = (search.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard next != query else { return }
        query = next
        placeAuto()
        reload()
    }

    // MARK: «Автовыбор» (PTLab 3.43)

    /// Over the subscriptions, in every layout.
    private let autoCard = AutoSelectCard()

    private func buildAuto() {
        autoCard.onTurn = { [weak self] on in
            guard let self else { return }
            let auto = App.shared.auto
            // None takes part: they are to be chosen first.
            guard !on || auto.count.taking > 0 else {
                self.showAuto()
                self.openAuto()
                return
            }
            Haptics.item()
            auto.turn(on)
        }
        autoCard.onOpen = { [weak self] in
            Haptics.item()
            self?.openAuto()
        }
        list.addSubview(autoCard)
        placeAuto()
        App.shared.auto.changed.observe(self) { [weak self] in self?.changed { self?.showAuto() } }
        App.shared.networks.changed.observe(self) { [weak self] in self?.changed { self?.showLive(); self?.showAuto() } }
        App.shared.chainsChanged.observe(self) { [weak self] in self?.changed { self?.list.reconfigureRows(); self?.showAuto() } }
    }

    /// Between the search and the first subscription; what is searched for has nothing to do with it.
    private func placeAuto() {
        autoCard.hide(!query.isEmpty)
        list.above = query.isEmpty ? AutoSelectCard.height + ServerListView.gap : 0
        let frame = CGRect(x: ServerListView.margin, y: searchSlot, width: max(0, list.bounds.width - 2 * ServerListView.margin), height: AutoSelectCard.height)
        if autoCard.frame != frame { autoCard.frame = frame }
    }

    /// Servers are being picked or put in order: it is out of play.
    private func setAside(_ aside: Bool, animated: Bool) {
        guard autoCard.isUserInteractionEnabled == aside else { return }
        autoCard.isUserInteractionEnabled = !aside
        UIView.animate(withDuration: animated ? 0.3 : 0, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) { self.autoCard.alpha = aside ? 0.35 : 1 }
    }

    /// Its page, where the servers that take part are chosen.
    private func openAuto() {
        let page = AutoSelectViewController(inPanel: true)
        page.navigationItem.rightBarButtonItem = UIBarButtonItem(systemItem: .done, primaryAction: UIAction { [weak page] _ in page?.dismiss(animated: true) })
        let navigation = UINavigationController(rootViewController: page)
        navigation.overrideUserInterfaceStyle = Theme.userInterfaceStyle
        present(navigation, animated: true)
    }

    /// The app chooses the server: marked as its choice while the VPN goes through it; with the VPN off none is chosen.
    /// 5.0 beta 8: or the network does, and its sign is the mark.
    private enum AutoMark: Equatable { case off, none, inUse, network(String) }
    private var autoMark = AutoMark.off

    private func markNow() -> AutoMark {
        let networks = App.shared.networks
        if case .server? = networks.way, let place = networks.place { return .network(NetworkServers.sign(place)) }
        // It rests while the server in use goes through another one: that one is chosen, the VPN being off too.
        guard App.shared.auto.isOn, !App.shared.store.isChained else { return .off }
        return networks.isDirect || App.shared.tunnel.state.value == .disconnected && !App.shared.reconnecting ? .none : .inUse
    }

    private func showAuto() {
        autoCard.show(animated: up)
        let mark = markNow()
        guard mark != autoMark else { return }
        autoMark = mark
        list.reconfigureRows()
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        textField.resignFirstResponder()
        return true
    }

    /// A pull that stops half way settles with the field either out or tucked away.
    func scrollViewWillEndDragging(_ scrollView: UIScrollView, withVelocity velocity: CGPoint, targetContentOffset: UnsafeMutablePointer<CGPoint>) {
        guard scrollView === list else { return }
        // 3.0.5: the second pull, when it lands while the first one's motion is
        // still settling, stays with the list (iOS gives the sheet only a pull that
        // starts on a list at rest), and the list just stretched past its top. Such
        // a pull, begun with the search out, closes the sheet when let go far
        // enough or fast enough downwards, with the sheet's own closing.
        let stretched = searchShown - list.contentOffset.y
        if searchOutAtTouch || touchStart.y <= barHeight, stretched > 0,
           stretched >= Self.pullToClose || velocity.y <= -Self.pullToCloseSpeed {
            targetContentOffset.pointee.y = searchShown
            headingToSearch = true
            close()
            return
        }
        let target = targetContentOffset.pointee.y
        defer { headingToSearch = targetContentOffset.pointee.y <= searchShown + 0.5 }
        guard target > searchShown + 0.5, target < searchHidden - 0.5 else { return }
        let keep = !query.isEmpty || search.isFirstResponder
        let out = keep || (velocity.y < 0 || (velocity.y == 0 && target < (searchShown + searchHidden) / 2))
        targetContentOffset.pointee.y = out ? searchShown : searchHidden
    }

    /// Where the list actually came to rest decides from now on.
    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        guard scrollView === list else { return }
        headingToSearch = list.contentOffset.y <= searchShown + 0.5
    }

    /// The sheet closes from a pull that starts on the bar (the close button, the
    /// title, the buttons), or anywhere once the search is out: the first pull in
    /// the list brings out the search, the next one closes the sheet.
    func presentationControllerShouldDismiss(_: UIPresentationController) -> Bool {
        touchStart.y <= barHeight || searchOutAtTouch
    }

    /// How far past its top (points) a pull that began with the search out must
    /// stretch the list to close the sheet, or how fast (points per millisecond) it
    /// must be let go downwards.
    private static let pullToClose: CGFloat = 44
    private static let pullToCloseSpeed: CGFloat = 0.5

    /// Closes the sheet the way a pull down does (iOS's own sheet closing).
    private func close() {
        guard !closing, presentedViewController == nil else { return }
        closing = true
        search.resignFirstResponder()
        list.closeSwipe()
        dismiss(animated: true)
    }

    // MARK: Closing from the edge

    /// A swipe from the very left or right edge of the screen closes the sheet,
    /// let go far or fast enough: it goes down exactly as from a pull (the sheet
    /// itself is not moved before: iOS's closing animates it from where it
    /// stands). From anywhere else a horizontal swipe is the rows' own.
    private func buildEdgeClose() {
        guard Self.edgeCloseEnabled else { return }
        for edge in [UIRectEdge.left, .right] {
            let pan = UIScreenEdgePanGestureRecognizer(target: self, action: #selector(edgePanned(_:)))
            pan.edges = edge
            view.addGestureRecognizer(pan)
        }
    }

    @objc private func edgePanned(_ pan: UIScreenEdgePanGestureRecognizer) {
        guard !closing else { return }
        let sign: CGFloat = pan.edges == .left ? 1 : -1
        let moved = max(0, pan.translation(in: view).x * sign)
        switch pan.state {
        case .began:
            search.resignFirstResponder()
            list.closeSwipe()
        case .ended:
            let speed = pan.velocity(in: view).x * sign
            if moved > 48 || (moved > 12 && speed > 350) { close() }
        default:
            break
        }
    }

    @objc private func closeTapped() {
        if selecting { endSelection() } else if ordering { endOrdering() } else { dismiss(animated: true) }
    }

    @objc private func pingTapped() {
        Haptics.tap()
        if selecting {
            confirmDeleteSelected()
            return
        }
        if App.shared.latency.progress.value.running {
            App.shared.latency.cancel()
        } else {
            App.shared.ping(nodes: shownServers())
        }
    }

    /// The servers the list shows, in its order (3.0.5): open subscriptions and
    /// single servers, each narrowed by its filters. With nothing open, every
    /// server left by the filters.
    ///
    /// 3.1.1: while searching, exactly the servers the search found, whether
    /// their subscription has finished opening or not; and the field's own text
    /// is read first, so a change that has not reached the list yet (a word
    /// picked from the keyboard's suggestions) still counts. The test ran over
    /// whole open subscriptions when the list lagged behind the field.
    private func shownServers() -> [(Subscription, ServerNode)] {
        let typed = (search.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if typed != query {
            query = typed
            reload()
        }
        let library = App.shared.library
        func servers(_ sections: [ServerListView.Section]) -> [(Subscription, ServerNode)] {
            sections.flatMap { section -> [(Subscription, ServerNode)] in
                guard let subscription = library.subscription(section.id) else { return [] }
                return section.nodes.compactMap { tag in subscription.node(tag).map { (subscription, $0) } }
            }
        }
        if !query.isEmpty {
            // Found by their servers (open, or opening), and those open by hand; a
            // subscription matched only by its name shows just its head until opened.
            return servers(list.sections.filter { $0.standalone || searchFound.contains($0.id) || list.isOpen($0.id) })
        }
        let open = servers(list.sections.filter { $0.standalone || list.isOpen($0.id) })
        return open.isEmpty ? servers(list.sections) : open
    }

    @objc private func addTapped() {
        // 3.5.19 (the owner): in a selection the ＋ is turned into ✕ and ends it.
        if selecting {
            endSelection()
            return
        }
        if ordering {
            endOrdering()
            return
        }
        AddServerFlow.present(from: self, source: plusButton)
    }

    // MARK: Selection

    static func split(_ key: String) -> (Int64, String)? {
        guard let colon = key.firstIndex(of: ":"), let id = Int64(key[..<colon]) else { return nil }
        return (id, String(key[key.index(after: colon)...]))
    }

    private func beginSelection(subscription: Int64? = nil, node: String? = nil) {
        if !selecting {
            selecting = true
            selectedSubscriptions = []
            selectedNodes = []
        }
        if let subscription {
            if let node { selectedNodes.insert(LatencyService.key(subscription, node)) } else { selectedSubscriptions.insert(subscription) }
        }
        selectionChanged(actions: true)
    }

    private func endSelection() {
        selecting = false
        selectedSubscriptions = []
        selectedNodes = []
        selectionChanged(actions: true)
    }

    private func showSubscriptionInfo(_ id: Int64) {
        let navigation = UINavigationController(rootViewController: SubscriptionInfoViewController(id))
        navigation.overrideUserInterfaceStyle = Theme.userInterfaceStyle
        present(navigation, animated: true)
    }

    /// PTLab 3.28 (the owner: moving servers looked like 60 Hz and tore): the pins read
    /// once, not the stored order decoded for every row laid out.
    private var orderPins: Set<String> = []

    private func beginOrdering() {
        if selecting {
            selecting = false
            selectedSubscriptions = []
            selectedNodes = []
        }
        guard !ordering else { return }
        ordering = true
        orderPins = Set(Prefs.arrangement.pinned)
        orderingChanged()
    }

    private func endOrdering() {
        guard ordering else { return }
        ordering = false
        orderingChanged()
    }

    private func orderingChanged() {
        list.ordering = ordering
        selectionChanged(actions: true)
        // The connected server goes to its own place, and back up after (`sortedNodes`).
        if App.shared.liftedServer != nil { reload() }
    }

    /// The pin of the order's tools: a lone server is pinned as its subscription.
    private func pinFromOrder(_ id: Int64, _ tag: String?) {
        guard let subscription = App.shared.library.subscription(id) else { return }
        let key = tag == nil || subscription.isStandalone ? Arrangement.subscription(id) : Arrangement.server(id, tag ?? "")
        var next = Prefs.arrangement
        next.togglePin(key)
        Prefs.arrangement = next
        orderPins = Set(next.pinned)
        reload()
    }

    private func isPinnedInOrder(_ id: Int64, _ tag: String?) -> Bool {
        let standalone = App.shared.library.subscription(id)?.isStandalone ?? false
        let key = tag == nil || standalone ? Arrangement.subscription(id) : Arrangement.server(id, tag ?? "")
        return ordering ? orderPins.contains(key) : Prefs.arrangement.isPinned(key)
    }

    /// What the grip carried is let go: the order by hand from now on (as the order page wrote it).
    private func moveFromOrder(subscriptions ids: [Int64]) {
        var arrangement = Prefs.arrangement
        let old = ordered.map { Arrangement.subscription($0.id) }
        // Subscriptions the search hides keep their order after the ones shown.
        let shown = ids.map(Arrangement.subscription)
        arrangement.setManualOrder(shown + old.filter { !shown.contains($0) }, replacing: old)
        Prefs.arrangement = arrangement
        reloadMoved()
    }

    /// The list shows the new order already; it is filled again when what was moved has landed
    /// (PTLab 3.30: done at once, it took the first frames of the landing).
    private func reloadMoved() {
        Prefs.sortByLatency = false
        Prefs.sortByRecent = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.changed { self?.reload() } }
    }

    private func moveFromOrder(servers tags: [String], in id: Int64) {
        guard let subscription = App.shared.library.subscription(id) else { return }
        var arrangement = Prefs.arrangement
        let old = subscription.nodes.map { Arrangement.server(id, $0.id) }
        let moved = tags.map { Arrangement.server(id, $0) }
        // Servers a filter hides keep their places after the ones shown.
        let shown = Set(tags)
        let rest = sortedNodes(subscription).map(\.id).filter { !shown.contains($0) }.map { Arrangement.server(id, $0) }
        arrangement.setManualOrder(moved + rest, replacing: old)
        Prefs.arrangement = arrangement
        reloadMoved()
    }

    private func selectionChanged(actions: Bool = false) {
        showBar()
        if actions, viewIfLoaded?.window != nil {
            // 3.5.19: the selection circles come in (and go) with the bar, not at once.
            UIView.animate(withDuration: 0.32, delay: 0, usingSpringWithDamping: 0.9, initialSpringVelocity: 0, options: [.allowUserInteraction, .beginFromCurrentState]) {
                self.list.reconfigureRows()
                self.list.reconfigureHeaders()
                self.list.layoutIfNeeded()
            }
        } else {
            list.reconfigureRows()
        }
        if actions { list.reloadActions() } else { list.reconfigureHeaders() }
    }

    private func toggleSelected(subscription id: Int64) {
        if selectedSubscriptions.contains(id) { selectedSubscriptions.remove(id) } else { selectedSubscriptions.insert(id) }
        selectionChanged()
    }

    private func toggleSelected(node tag: String, in id: Int64) {
        let key = LatencyService.key(id, tag)
        if selectedNodes.contains(key) { selectedNodes.remove(key) } else { selectedNodes.insert(key) }
        selectionChanged()
    }

    private var selectedPairs: [(Subscription, ServerNode)] {
        selectedNodes.compactMap(Self.split).compactMap { id, tag in
            guard let subscription = App.shared.library.subscription(id), let node = subscription.node(tag) else { return nil }
            return (subscription, node)
        }
    }

    private func pinSelected(_ pin: Bool) {
        var next = Prefs.arrangement
        var keys = selectedSubscriptions.map(Arrangement.subscription)
        for (subscription, node) in selectedPairs {
            keys.append(subscription.isStandalone ? Arrangement.subscription(subscription.id) : Arrangement.server(subscription.id, node.id))
        }
        for key in keys where next.isPinned(key) != pin { next.togglePin(key) }
        Prefs.arrangement = next
        reload()
    }

    private func pingSelected() {
        App.shared.ping(nodes: selectedPairs)
    }

    private func copySelected() {
        let library = App.shared.library
        // 3.5.17: servers without a link (Xray JSON, a file) are copied as JSON.
        let subscriptionLinks = selectedSubscriptions.compactMap { library.subscription($0)?.url }
        guard let result = ServerExport.text(selectedPairs.map(\.1), extraLinks: subscriptionLinks) else { return }
        Clipboard.copySecret(result.text)
        switch (result.links, result.configs) {
        case (_, 0): App.shared.notice.value = Lf("Скопировано ссылок: %@.", "\(result.links)")
        case (0, _): App.shared.notice.value = Lf("Скопировано в JSON: %@.", Format.plural(result.configs, L("сервер"), L("сервера"), L("серверов")))
        default: App.shared.notice.value = Lf("Скопировано ссылок: %@, в JSON: %@.", "\(result.links)", Format.plural(result.configs, L("сервер"), L("сервера"), L("серверов")))
        }
    }

    private func confirmDeleteSelected() {
        guard !selectionEmpty else { return }
        let alert = UIAlertController(title: L("Удалить выбранное?"),
                                      message: L("Обновление удалённой подписки может вернуть её серверы. Сервер, оставшийся в подписке один, удаляется вместе с ней."),
                                      preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: L("Отмена"), style: .cancel))
        alert.addAction(UIAlertAction(title: L("Удалить"), style: .destructive) { [weak self] _ in
            guard let self else { return }
            let pairs = self.selectedPairs.filter { !self.selectedSubscriptions.contains($0.0.id) }
            for (subscription, node) in pairs { App.shared.delete(node: node.id, in: subscription.id) }
            for id in self.selectedSubscriptions { App.shared.delete(subscription: id) }
            self.endSelection()
        })
        present(alert, animated: true)
    }

    private func inspect(_ tag: String, in id: Int64) {
        guard let subscription = App.shared.library.subscription(id), let node = subscription.node(tag) else { return }
        let page = ServerInspectorViewController(node: node, subscription: subscription)
        let navigation = UINavigationController(rootViewController: page)
        navigation.overrideUserInterfaceStyle = Theme.userInterfaceStyle
        present(navigation, animated: true)
    }

    // MARK: List

    private func buildList() {
        list.frame = view.bounds
        list.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(list)
        list.configureHeader = { [weak self] header, id in
            guard let subscription = App.shared.library.subscription(id) else { return }
            // PTLab 3.34: its size first, and once: the mock-ups' one came after everything else, and the
            // way into «Порядок серверов» was worked out with the names larger than they are.
            // 2.92 (the owner: the mock-up looked finer): 16.
            let font = Theme.font(Trial.servers == .off ? 17 : 16, .semibold)
            if header.title.font != font { header.title.font = font }
            if header.title.text != subscription.name { header.title.text = subscription.name }
            // With a filter on: shown of all.
            let section = self?.list.sections.first { $0.id == id }
            if let section, !section.selected.isEmpty {
                header.count.text = "\(section.nodes.count)/\(subscription.nodes.count)"
            } else {
                header.count.text = "\(subscription.nodes.count)"
            }
            header.pinShown = Prefs.arrangement.isPinned(Arrangement.subscription(id))
            header.setMark(self?.selecting == true ? self?.selectedSubscriptions.contains(id) : nil)
            header.isRefreshing = App.shared.refreshing.value.contains(id)
            switch Trial.servers {
            case .strip:
                var text = Format.plural(subscription.nodes.count, L("сервер"), L("сервера"), L("серверов"))
                // 4.0.5 (the owner: servers «vanished» from Quattro, the count still 668): a
                // filter chip left on hid them, and this line gave no sign of it (the plain
                // head shows «120/668»). Now: «120 из 668 серверов».
                if let section, !section.selected.isEmpty {
                    text = Lf("%@ из %@", "\(section.nodes.count)", text)
                }
                if let best = Self.bestPing(subscription) { text += " · " + L("лучший") + " \(best) ms" }
                // PTLab 3.32: the VPN goes through it — its bar is in the accent, as its edge. 5.0 beta 12 (the owner): as chosen.
                let tint = self?.list.isBarLit(id) == true ? Theme.accent : Trial.tint(id)
                header.showSummary(text, tint: tint, share: Self.trafficShare(subscription.info), line: Self.headLine(subscription))
            case .tinted:
                header.showSummary(Self.headLine(subscription) ?? L("Без лимита"), tint: Trial.tint(id), share: nil, line: nil)
            case .off:
                break
            }
            // Last: the way there starts from everything as it is.
            header.setOrdering(self?.ordering == true ? header.pinShown : nil)
        }
        list.configureRow = { [weak self] row, id, tag in
            guard let subscription = App.shared.library.subscription(id), let node = subscription.node(tag) else { return }
            self?.configure(row, node: node, subscription: subscription)
        }
        list.actionsForHeader = { [weak self] id in
            if self?.selecting == true || self?.ordering == true { return [] }
            // PTLab 3.28 (the owner): «Информация» in place of «Изменить» (its order is More →
            // «Порядок серверов»).
            return [SwipeAction(symbol: "info.circle", color: .systemOrange, title: L("Информация")) { self?.showSubscriptionInfo(id) },
             SwipeAction(symbol: "arrow.clockwise", color: .systemBlue, title: L("Обновить")) { App.shared.refresh(id) },
             SwipeAction(symbol: "trash", color: .systemRed, title: L("Удалить")) { self?.confirmDelete(subscription: id) }]
        }
        list.actionsForRow = { [weak self] id, tag in
            if self?.selecting == true || self?.ordering == true { return [] }
            return [SwipeAction(symbol: "pencil", color: .systemOrange, title: L("Изменить")) { self?.edit(node: tag, in: id) },
             // 3.5.19 (the owner): «Выбрать» in place of the pin — the selection
             // opens with this server chosen (pinning stays in the hold menu).
             SwipeAction(symbol: "checkmark.circle", color: .systemBlue, title: L("Выбрать")) { self?.beginSelection(subscription: id, node: tag) },
             SwipeAction(symbol: "trash", color: .systemRed, title: L("Удалить")) { self?.confirmDelete(node: tag, in: id) }]
        }
        list.onFilter = { [weak self] id, tag in self?.pickFilter(id, tag) }
        list.onToggle = { [weak self] id in
            guard let self else { return }
            if self.selecting { self.toggleSelected(subscription: id) } else { self.toggle(id) }
        }
        list.onSelect = { [weak self] id, tag in
            guard let self else { return }
            if self.selecting { self.toggleSelected(node: tag, in: id); return }
            if self.ordering { return }
            Haptics.item()
            App.shared.select(node: tag, in: id)
            // «Недавние»: the chosen server goes up at once, with the VPN off as well.
            if Prefs.sortByRecent { self.reload() }
        }
        list.onPing = { [weak self] id, tag in
            if self?.selecting == true { self?.toggleSelected(node: tag, in: id); return }
            guard let subscription = App.shared.library.subscription(id), let node = subscription.node(tag) else { return }
            Haptics.tap()
            App.shared.ping(node: node, in: subscription)
        }
        list.onOrderDue = { [weak self] in self?.changed { self?.reload() } }
        list.onPin = { [weak self] id, tag in self?.pinFromOrder(id, tag) }
        list.isPinned = { [weak self] id, tag in self?.isPinnedInOrder(id, tag) ?? false }
        list.onMoveSubscriptions = { [weak self] ids in self?.moveFromOrder(subscriptions: ids) }
        list.onMoveServers = { [weak self] id, tags in self?.moveFromOrder(servers: tags, in: id) }
        list.onHold = { [weak self] id, tag, point, source, release in
            guard let self, !self.selecting, !self.ordering else { release(); return }
            self.hold(id, tag, at: point, source: source, release: release)
        }
    }

    private static let nameFont = Theme.font(16, .medium)

    private func configure(_ row: ServerRowView, node: ServerNode, subscription: Subscription) {
        let store = App.shared.store
        let label = store.label(of: node, in: subscription)
        if row.name.text != label.text { row.name.text = label.text }
        if row.name.font != Self.nameFont { row.name.font = Self.nameFont }
        row.show(flag: Theme.flag(label.countryCode))
        // 5.0 beta 8 (the owner): it goes through another server first.
        let chained = Prefs.chains[.init(subscription: subscription.id, server: node.id)] != nil
        row.badges.set((chained ? [BadgeRow.chain] : []) + (store.badges(for: subscription)[node.id] ?? []))
        row.setMark(selecting ? selectedNodes.contains(LatencyService.key(subscription.id, node.id)) : nil)
        let library = App.shared.library
        if case let .network(sign) = autoMark { row.chosenBy = sign } else { row.chosenBy = autoMark == .inUse ? "shuffle" : nil }
        row.check.hide(autoMark == .none || !(library.activeSubscription?.id == subscription.id && library.selectedNodeID(in: subscription) == node.id))
        // PTLab 2.79 (the owner): the chosen server on the accent.
        // 2.82 (the owner): swiped, it and its plate deepen on the accent together.
        let chosen = Trial.cardRows && !row.check.isHidden && !row.plain
        if Trial.servers != .off, !row.plain {
            // 2.92 (mock-ups 1 and 4): white servers in the subscription's card; the chosen one
            // outlined in the subscription's colour («strip») or filled with it («tinted»).
            // PTLab 3.32: the one the VPN goes through — in the accent.
            let tint = Trial.tint(subscription.id)
            let picked = !row.check.isHidden
            let filled = picked && Trial.servers == .tinted
            row.restColor = filled ? tint : ServerRowView.white
            row.tileColor = filled ? SurfaceView.blend(tint, .black, 0.18, traits: row.traitCollection) : SurfaceView.container
            row.card.layer.borderWidth = picked && Trial.servers == .strip ? 2 : 0
            let lit = list.isLit(subscription.id, node.id)
            // 5.0 beta 12 (the owner): in the accent as it is chosen, as the subscription's edge.
            row.card.layer.borderColor = (lit ? Theme.accent : tint).resolvedColor(with: list.traitCollection).cgColor
            let ink: UIColor = filled ? .white : .label
            if row.name.textColor != ink { row.name.textColor = ink }
            if picked { row.check.tintColor = filled ? .white : lit ? SurfaceView.liveColour : Theme.accentInk }
        } else {
            if Trial.cardRows, !row.plain { row.tileColor = chosen ? ServerRowView.accentDeep : SurfaceView.container }
            row.restColor = chosen ? ServerRowView.accentRest : nil
            if !Trial.cardRows { row.card.backgroundColor = row.plain ? .clear : SurfaceView.card }
        }
        let ping: (text: String?, color: UIColor)
        row.isTesting = App.shared.latency.isTesting(subscription.id, node.id)
        if row.isTesting {
            ping = (nil, row.ping.textColor)
        } else {
            switch App.shared.latency.entry(subscription.id, node.id)?.result {
            case let .delay(value)?: ping = ("\(value) ms", .label)
            case let .failed(reason)?: ping = (reason.title, .secondaryLabel)
            case nil: ping = ("—", .tertiaryLabel)
            }
        }
        // Set only when it is another one: the label is laid out and drawn again each time.
        if row.ping.text != ping.text { row.ping.text = ping.text }
        let ink = Trial.servers == .tinted && !row.check.isHidden && !row.plain ? .white : ping.color
        if row.ping.textColor != ink { row.ping.textColor = ink }
        // Last: the way there starts from everything as it is.
        row.setOrdering(ordering ? isPinnedInOrder(subscription.id, node.id) : nil)
    }

    /// The order a subscription's servers were put in last, and what that was told by.
    private struct Placed {
        let nodes: [ServerNode], arrangement: Arrangement, lifted: String?, byRecent: Bool
        /// By the delay: of which results (`LatencyService.edition`).
        let pings: Int?
        let result: [ServerNode]
    }

    private var placed: [Int64: Placed] = [:]

    private func sortedNodes(_ subscription: Subscription) -> [ServerNode] {
        // 3.3 beta 3: the server the VPN is connected to rises under the pinned ones.
        // PTLab 3.30: not in «Порядок серверов» — carried anywhere, it went back up when let go.
        let own = Arrangement.server(subscription.id, "")
        let lifted = ordering ? nil : App.shared.liftedServer.flatMap { $0.hasPrefix(own) ? $0 : nil }
        // PTLab 3.38: nothing of it changed, as a rule: all the servers were sorted again at each change of anything.
        let arrangement = Prefs.arrangement, byRecent = Prefs.sortByRecent
        let pings = !byRecent && Prefs.sortByLatency ? App.shared.latency.edition : nil
        if let placed = placed[subscription.id], placed.lifted == lifted, placed.byRecent == byRecent, placed.pings == pings, placed.nodes == subscription.nodes,
           placed.arrangement.pinned == arrangement.pinned, placed.arrangement.manual == arrangement.manual, placed.arrangement.byName == arrangement.byName,
           !byRecent || placed.arrangement.recent == arrangement.recent {
            return placed.result
        }
        let result = sortNodes(subscription, lifted: lifted)
        placed[subscription.id] = Placed(nodes: subscription.nodes, arrangement: arrangement, lifted: lifted, byRecent: byRecent, pings: pings, result: result)
        return result
    }

    private func sortNodes(_ subscription: Subscription, lifted: String?) -> [ServerNode] {
        let labels = App.shared.store.labels(for: subscription), arrangement = Prefs.arrangement
        let nodes = arrangement.sorted(subscription.nodes, key: { Arrangement.server(subscription.id, $0.id) }, name: { labels[$0.id]?.text ?? $0.name }, lifted: lifted)
        func ordered(by figure: (_ key: String, _ node: ServerNode) -> Int?) -> [ServerNode] {
            arrangement.ordered(nodes, key: { Arrangement.server(subscription.id, $0.id) }, lifted: lifted, by: figure)
        }
        if Prefs.sortByRecent {
            // The latest chosen first.
            let used = Dictionary(arrangement.recent.enumerated().map { ($1, $0) }, uniquingKeysWith: min)
            return ordered { key, _ in used[key] }
        }
        guard Prefs.sortByLatency else { return nodes }
        let latency = App.shared.latency
        return ordered { _, node in latency.entry(subscription.id, node.id)?.result.milliseconds }
    }

    /// «46 GB of 50 GB · 18 days»: the provider's figures in one line, if any.
    ///
    /// 5.0 (PTLab 3.40's log: these lines were at work in the panel's opening and in the choice of a server): kept until
    /// the figures or the day are others. Each is asked for three times at any change of anything.
    static func headLine(_ subscription: Subscription) -> String? {
        let info = subscription.info, now = Date(), zone = TimeZone.current
        if let kept = lines[subscription.id], kept.info == info, kept.code == Language.code, kept.zone == zone, kept.from <= now, now < kept.until {
            return kept.text
        }
        let text = [trafficText(info), expiryText(info, now: now)].compactMap { $0 }.joined(separator: " · ")
        let calendar = Calendar.current
        let midnight = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now
        let ends = info.expiresAt.flatMap { $0 > now ? $0 : nil }
        let line = Line(info: info, code: Language.code, zone: zone, from: now, until: min(midnight, ends ?? midnight), text: text.isEmpty ? nil : text)
        lines[subscription.id] = line
        return line.text
    }

    private struct Line {
        let info: SubscriptionInfo, code: String, zone: TimeZone, from: Date, until: Date, text: String?
    }

    private static var lines: [Int64: Line] = [:]

    /// The quickest answered server of a subscription; looked for again once a ping or the servers are others.
    static func bestPing(_ subscription: Subscription) -> Int? {
        let latency = App.shared.latency
        if let kept = quickest[subscription.id], kept.results == latency.edition, kept.nodes == subscription.nodes { return kept.best }
        var best: Int?
        for node in subscription.nodes {
            if case let .delay(value)? = latency.entry(subscription.id, node.id)?.result, value > 0 {
                best = min(best ?? value, value)
            }
        }
        quickest[subscription.id] = (latency.edition, subscription.nodes, best)
        return best
    }

    private static var quickest: [Int64: (results: Int, nodes: [ServerNode], best: Int?)] = [:]

    private func reload() {
        let library = App.shared.library
        ordered = Prefs.arrangement.sorted(library.subscriptions.filter { !$0.nodes.isEmpty }, key: { Arrangement.subscription($0.id) }, name: { $0.name })
        let filters = Prefs.serverFilters
        let needle = query.lowercased()
        var found = Set<Int64>()
        let sections = ordered.compactMap { subscription -> ServerListView.Section? in
            let nodes = sortedNodes(subscription)
            let tags = App.shared.store.tags(for: subscription)
            let selected = Set(filters[String(subscription.id)] ?? []).intersection(tags)
            let badges = App.shared.store.badges(for: subscription)
            var shown = selected.isEmpty ? nodes : nodes.filter { selected.isSubset(of: Set(badges[$0.id] ?? [])) }
            // Searching: a subscription whose name matches shows as it is; otherwise
            // only its servers whose names match, and none at all hides it.
            if !needle.isEmpty, !subscription.name.lowercased().contains(needle) {
                let store = App.shared.store
                shown = shown.filter { store.label(of: $0, in: subscription).text.lowercased().contains(needle) || $0.name.lowercased().contains(needle) }
                guard !shown.isEmpty else { return nil }
                found.insert(subscription.id)
            }
            // 2.90 («strip»): the traffic is in the head already.
            let inHead = Trial.servers == .strip
            var section = ServerListView.Section(id: subscription.id, standalone: subscription.isStandalone, nodes: shown.map(\.id),
                                                 tags: tags, selected: selected,
                                                 traffic: inHead ? nil : Self.trafficText(subscription.info), expiry: inHead ? nil : Self.expiryText(subscription.info),
                                                 note: subscription.info.announcement?.trimmingCharacters(in: .whitespacesAndNewlines))
            // PTLab 2.81 (the owner): the ring opens with the rest of the info, only with a limit.
            if Trial.ring { section.share = Self.trafficShare(subscription.info) }
            // 2.92: the head as tall as it needs.
            if inHead { section.head = SubscriptionHeaderView.stripHead(share: Self.trafficShare(subscription.info), line: Self.headLine(subscription)) }
            if Trial.servers != .off { section.accent = Trial.tint(subscription.id) }
            return section
        }
        searchFound = found
        // Subscriptions found by their servers open to show them; the user's own
        // open/closed choice is kept for when the search is cleared.
        list.set(sections, open: needle.isEmpty ? expanded : expanded.union(found))
    }

    /// «65 GB из 500 GB»; without a limit «65 GB из ∞». Nothing when the provider
    /// reports no traffic.
    static func trafficText(_ info: SubscriptionInfo) -> String? {
        guard let used = info.usedBytes else { return nil }
        let limit = info.isLimited ? amount(info.totalBytes ?? 0) : "∞"
        return Lf("%@ из %@", amount(used), limit)
    }

    /// The share of the limit used, only for a limited subscription that reports its traffic.
    static func trafficShare(_ info: SubscriptionInfo) -> CGFloat? {
        guard info.isLimited, let used = info.usedBytes, let total = info.totalBytes, total > 0 else { return nil }
        return min(1, max(0, CGFloat(used) / CGFloat(total)))
    }

    /// «Активна до 12.12.2026 (30 дней)», «… (сегодня)», or «Истекла 12.12.2026».
    static func expiryText(_ info: SubscriptionInfo, now: Date = Date()) -> String? {
        guard let expires = info.expiresAt else { return nil }
        let formatter = Language.dates("ddMMyyyy", template: true)
        let date = formatter.string(from: expires)
        guard expires > now else { return Lf("Истекла %@", date) }
        let calendar = Calendar.current
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: expires)).day ?? 0
        let left = days <= 0 ? L("сегодня") : Format.plural(days, L("день"), L("дня"), L("дней"))
        return Lf("Активна до %@ (%@)", date, left)
    }

    /// Bytes to two decimals without needless zeros: «101.98 GB», «65 GB», «1.5 TB».
    private static func amount(_ bytes: Int64) -> String {
        Format.traffic(bytes)
    }

    private func pickFilter(_ id: Int64, _ tag: String?) {
        var filters = Prefs.serverFilters
        var selected = Set(filters[String(id)] ?? [])
        if let tag {
            if selected.contains(tag) { selected.remove(tag) } else { selected.insert(tag) }
        } else {
            selected = []
        }
        filters[String(id)] = selected.isEmpty ? nil : Array(selected)
        Prefs.serverFilters = filters
        reload()
    }

    /// A latency batch touches only the rows it changed.
    private func refresh(_ keys: Set<String>) {
        if Prefs.sortByLatency, !App.shared.latency.progress.value.running {
            reload()
            return
        }
        list.reconfigureRows { id, tag in keys.contains(LatencyService.key(id, tag)) }
        list.reconfigureHeaders()
    }

    private func collapse(_ ids: [Int64]) {
        for id in ids { expanded.remove(id) }
        Prefs.expandedSubscriptions = expanded
        Haptics.item()
        for id in ids where list.isOpen(id) { list.setOpen(id, false) }
    }

    private func toggle(_ id: Int64) {
        let open = !list.isOpen(id)
        if open { expanded.insert(id) } else { expanded.remove(id) }
        Prefs.expandedSubscriptions = expanded
        Haptics.item()
        list.setOpen(id, open)
    }

    // MARK: Row actions

    /// The items and their order are 1.5.0's.
    private func hold(_ id: Int64, _ tag: String?, at point: CGPoint, source: ServerListView.HoldSource?, release: @escaping () -> Void) {
        guard let subscription = App.shared.library.subscription(id) else { return }
        let pinKey: String
        var items: [HoldMenuItem]
        let title: String
        if let tag, let node = subscription.node(tag) {
            title = App.shared.store.label(of: node, in: subscription).text
            pinKey = subscription.isStandalone ? Arrangement.subscription(id) : Arrangement.server(id, tag)
            // 3.5.21 (the owner): ping, edit, copy, then the page; the rest as it was.
            items = [
                HoldMenuItem(title: L("Проверить пинг"), symbol: "waveform.path.ecg") { App.shared.ping(node: node, in: subscription) },
                HoldMenuItem(title: L("Редактировать"), symbol: "pencil") { [weak self] in self?.edit(node: tag, in: id) },
                // 3.5.20 (the owner): copy without opening the page; JSON when there is no link.
                HoldMenuItem(title: node.link != nil ? L("Скопировать ссылку") : L("Скопировать JSON"), symbol: "doc.on.doc") { [weak self] in
                    self?.copyServer(node)
                },
                HoldMenuItem(title: L("Информация"), symbol: "info.circle") { [weak self] in self?.inspect(tag, in: id) },
            ]
            if subscription.isStandalone, subscription.isRemote {
                items.append(HoldMenuItem(title: L("Обновить"), symbol: "arrow.clockwise") { App.shared.refresh(id) })
            }
        } else {
            title = subscription.name
            pinKey = Arrangement.subscription(id)
            items = [
                HoldMenuItem(title: L("Проверить пинг"), symbol: "waveform.path.ecg") { App.shared.ping([subscription]) },
                // 3.10.3 (the owner): the provider's description in full, and what else it reports.
                HoldMenuItem(title: L("Информация"), symbol: "info.circle") { [weak self] in
                    self?.showSubscriptionInfo(id)
                },
            ]
            if subscription.isRemote {
                // 3.5.21 (the owner): copy first, then update.
                items.append(HoldMenuItem(title: L("Скопировать ссылку"), symbol: "doc.on.doc") { [weak self] in self?.copy(subscription.url) })
                items.append(HoldMenuItem(title: L("Обновить"), symbol: "arrow.clockwise") { App.shared.refresh(id) })
            }
        }
        let pinned = Prefs.arrangement.isPinned(pinKey)
        items.append(HoldMenuItem(title: pinned ? L("Открепить") : L("Закрепить"), symbol: pinned ? "pin.slash" : "pin") { [weak self] in self?.togglePin(pinKey) })
        items.append(HoldMenuItem(title: L("Выбрать несколько"), symbol: "checkmark.circle") { [weak self] in
            if let tag { self?.beginSelection(subscription: id, node: tag) } else { self?.beginSelection(subscription: id) }
        })
        items.append(HoldMenuItem(title: L("Удалить"), symbol: "trash", destructive: true) { [weak self] in
            if let tag { self?.confirmDelete(node: tag, in: id) } else { self?.confirmDelete(subscription: id) }
        })
        // 3.6.15 (the owner): the bottom bar stays above the dim for a held server and
        // a held subscription alike.
        let keep: [UIView] = layout == .bottom ? [animatedBar, plusButton as UIView].compactMap { $0 } : []
        // PTLab 2.80 (the owner): a held subscription shows its description under its lifted card.
        let detail = tag == nil ? subscription.info.announcement?.trimmingCharacters(in: .whitespacesAndNewlines) : nil
        HoldMenuView.show(in: view, at: list.convert(point, to: view), title: title, items: items, source: source, keep: keep, detail: detail, onDismiss: release)
    }

    private func togglePin(_ key: String) {
        var next = Prefs.arrangement
        next.togglePin(key)
        Prefs.arrangement = next
        reload()
        list.reloadActions()
    }

    private func copyServer(_ node: ServerNode) {
        guard let result = ServerExport.text([node]) else { return }
        Clipboard.copySecret(result.text)
        Haptics.result(true)
        App.shared.notice.value = result.links > 0 ? L("Ссылка скопирована.") : L("JSON сервера скопирован.")
    }

    private func copy(_ text: String?) {
        guard let text, !text.isEmpty else {
            App.shared.notice.value = L("У этого сервера нет исходной ссылки: он добавлен из файла или из подписки в формате JSON.")
            return
        }
        Clipboard.copySecret(text)
    }

    /// «Редактировать» on a subscription: its name and the order of its servers.
    private func editSubscription(_ id: Int64) {
        guard let subscription = App.shared.library.subscription(id) else { return }
        present(SubscriptionEditorViewController.wrapped(subscription) { [weak self] in self?.reload() }, animated: true)
    }

    /// «Редактировать»: the full form. 3.1.6: a server Xray-core runs gets it too
    /// (written back into its Xray outbounds), a group its own editor; of what no form
    /// describes the name alone. 5.0 beta 8: in each, the server that goes before this one.
    private func edit(node tag: String, in id: Int64) {
        guard let node = App.shared.library.subscription(id)?.node(tag) else { return }
        let key = ServerChains.Key(subscription: id, server: tag)
        if node.isGroup {
            present(GroupEditorViewController.wrapped(node: node, key: key) { outbound, members, name in
                App.shared.update(node: tag, in: id, outbound: outbound, members: members, name: name)
            }, animated: true)
            return
        }
        if node.type == XrayBacked.type, let draft = XrayBacked.draft(node.outbound, name: node.name) {
            let original = node.outbound
            present(ServerEditorViewController.wrapped(draft, original: original, title: L("Редактировать"), key: key,
                                                      write: { try XrayBacked.apply($0, to: original) }) { outbound, name in
                App.shared.update(node: tag, in: id, outbound: outbound, members: [], name: name)
            }, animated: true)
            return
        }
        guard let draft = ServerDraft(outbound: node.outbound, name: node.name) else {
            present(ServerNameViewController.wrapped(node: node, key: key), animated: true)
            return
        }
        present(ServerEditorViewController.wrapped(draft, original: node.outbound, title: L("Редактировать"), key: key) { outbound, name in
            App.shared.replace(node: tag, in: id, outbound: outbound, name: name)
        }, animated: true)
    }

    private func confirm(_ message: String, action: @escaping () -> Void) {
        let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: L("Отмена"), style: .cancel))
        alert.addAction(UIAlertAction(title: L("Удалить"), style: .destructive) { _ in action() })
        present(alert, animated: true)
    }

    private func confirmDelete(subscription id: Int64) {
        guard let subscription = App.shared.library.subscription(id) else { return }
        confirm(Lf("Удалить «%@»?", "\(subscription.name)")) { App.shared.delete(subscription: id) }
    }

    private func confirmDelete(node tag: String, in id: Int64) {
        guard let node = App.shared.library.subscription(id)?.node(tag) else { return }
        confirm(Lf("Удалить сервер «%@»?", "\(node.name)")) { App.shared.delete(node: tag, in: id) }
    }
}

/// Notes where each touch begins and never recognizes, so it takes nothing from
/// the views and gestures under it.
final class TouchRecorder: UIGestureRecognizer {
    private let began: (CGPoint) -> Void

    init(_ began: @escaping (CGPoint) -> Void) {
        self.began = began
        super.init(target: nil, action: nil)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        if let touch = touches.first, let view { began(touch.location(in: view)) }
        state = .failed
    }

    override func canPrevent(_: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by _: UIGestureRecognizer) -> Bool { false }
}

/// A capsule of the servers' bar (3.5, the owner's «вариант A»): a symbol and a
/// word, a count at the end, and a fill that grows with a running test.
final class PillButton: UIControl {
    /// 3.5 beta 2: a solid capsule of the cards' own colour (the owner: the bar's
    /// capsules were glass, the subscriptions and servers below them are not).
    private let glass = SolidCapsule()
    private let fill = UIView()
    private let icon = UIImageView()
    private let label = UILabel(font: Theme.font(17, .medium))
    private let detail = UILabel(font: Theme.digits(15, .semibold), color: .secondaryLabel)
    private var progress: Double?

    override init(frame: CGRect) {
        super.init(frame: frame)
        glass.isUserInteractionEnabled = false
        addSubview(glass)
        glass.pin(to: self)
        fill.isUserInteractionEnabled = false
        glass.contentView.addSubview(fill)
        icon.contentMode = .center
        icon.setContentHuggingPriority(.required, for: .horizontal)
        detail.setContentHuggingPriority(.required, for: .horizontal)
        label.setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)
        let row = UIStackView(.horizontal, spacing: 6, alignment: .center, [icon, label, UIView(), detail])
        row.isUserInteractionEnabled = false
        glass.contentView.addSubview(row)
        row.pin(to: glass.contentView, insets: UIEdgeInsets(top: 0, left: 16, bottom: 0, right: 16))
        isAccessibilityElement = true
        accessibilityTraits = .button
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    private var symbol = ""
    private var filled: UIColor?

    func show(symbol: String, title: String, tint: UIColor, detail text: String?, progress value: Double?) {
        if symbol != self.symbol {
            self.symbol = symbol
            icon.image = UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(font: Theme.font(17, .semibold)))
        }
        if icon.tintColor != tint { icon.tintColor = tint }
        if label.text != title { label.text = title }
        if detail.text != text { detail.text = text }
        detail.hide(text == nil)
        if filled != tint {
            filled = tint
            fill.backgroundColor = tint.withAlphaComponent(0.14)
        }
        let was = progress
        progress = value
        // The fill follows the test; it does not jump back when a new one starts.
        if let value, let was, value >= was {
            UIView.animate(withDuration: 0.3, delay: 0, options: [.beginFromCurrentState, .curveEaseOut]) { self.layoutFill() }
        } else {
            layoutFill()
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        layoutFill()
    }

    private func layoutFill() {
        let share = CGFloat(max(0, min(1, progress ?? 0)))
        fill.frame = CGRect(x: 0, y: 0, width: glass.contentView.bounds.width * share, height: glass.contentView.bounds.height)
    }

    override var isHighlighted: Bool {
        didSet { UIView.animate(withDuration: 0.15) { self.alpha = self.isHighlighted ? 0.6 : 1 } }
    }

    override var isEnabled: Bool {
        didSet { alpha = isEnabled ? 1 : 0.4 }
    }

    override var accessibilityValue: String? {
        get { detail.isHidden ? nil : detail.text }
        set {}
    }
}

/// A capsule (or circle) of the servers' card colour, as the subscriptions and
/// servers under it are drawn: no glass, no blur (3.5 beta 2).
final class SolidCapsule: UIView {
    /// Put content here; it is clipped to the capsule.
    let contentView = UIView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = SurfaceView.card
        layer.cornerCurve = .continuous
        contentView.clipsToBounds = true
        contentView.layer.cornerCurve = .continuous
        addSubview(contentView)
        contentView.pin(to: self)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = bounds.height / 2
        contentView.layer.cornerRadius = bounds.height / 2
    }
}

/// An item of «B»'s bottom bar: a symbol over a small caption.
final class BarItem: UIButton {
    private let icon = UIImageView()
    private let caption = UILabel(font: Theme.font(10, .medium), color: .secondaryLabel)

    init() {
        super.init(frame: .zero)
        icon.contentMode = .center
        caption.textAlignment = .center
        caption.adjustsFontSizeToFitWidth = true
        caption.minimumScaleFactor = 0.75
        let stack = UIStackView(.vertical, spacing: 3, alignment: .center, [icon, caption])
        stack.isUserInteractionEnabled = false
        addSubview(stack)
        stack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: centerXAnchor), stack.centerYAnchor.constraint(equalTo: centerYAnchor),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 2),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -2),
            icon.heightAnchor.constraint(equalToConstant: 22),
        ])
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    private var symbol = ""

    func show(symbol: String, title: String, tint: UIColor) {
        if symbol != self.symbol {
            self.symbol = symbol
            icon.image = UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 18, weight: .semibold))
        }
        if icon.tintColor != tint { icon.tintColor = tint }
        if caption.text != title { caption.text = title }
        let ink: UIColor = tint == .systemRed ? .systemRed : .secondaryLabel
        if caption.textColor != ink { caption.textColor = ink }
        accessibilityLabel = title
    }

    override var isHighlighted: Bool {
        didSet { alpha = isHighlighted ? 0.5 : (isEnabled ? 1 : 0.4) }
    }

    override var isEnabled: Bool {
        didSet { alpha = isEnabled ? 1 : 0.4 }
    }
}

/// «C»'s ping inside the search field: a round button that fills its rim as
/// the test goes and stops it when tapped again.
final class PingDial: UIControl {
    private let icon = UIImageView()
    private let ring = CAShapeLayer()
    private static let side: CGFloat = 38

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = Theme.accent.withAlphaComponent(0.12)
        layer.cornerRadius = Self.side / 2
        icon.contentMode = .center
        icon.tintColor = Theme.accentInk
        icon.isUserInteractionEnabled = false
        addSubview(icon)
        ring.fillColor = nil
        ring.strokeColor = Theme.accentInk.cgColor
        ring.lineWidth = 2
        ring.lineCap = .round
        ring.strokeEnd = 0
        layer.addSublayer(ring)
        isAccessibilityElement = true
        accessibilityTraits = .button
        show(running: false, progress: 0)
        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([widthAnchor.constraint(equalToConstant: Self.side), heightAnchor.constraint(equalToConstant: Self.side)])
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        icon.frame = bounds
        ring.frame = bounds
        ring.path = UIBezierPath(arcCenter: CGPoint(x: bounds.midX, y: bounds.midY), radius: bounds.width / 2 - 1,
                                 startAngle: -.pi / 2, endAngle: .pi * 1.5, clockwise: true).cgPath
    }

    private var symbol = ""

    func show(running: Bool, progress: Double) {
        let symbol = running ? "stop.fill" : "waveform.path.ecg"
        if symbol != self.symbol {
            self.symbol = symbol
            icon.image = UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: running ? 13 : 17, weight: .semibold))
        }
        ring.strokeEnd = running ? CGFloat(max(0, min(1, progress))) : 0
        accessibilityLabel = running ? L("Остановить проверку") : L("Проверить пинг")
    }

    override var isHighlighted: Bool {
        didSet { alpha = isHighlighted ? 0.5 : 1 }
    }
}
