import Darwin
import TunnelCore
import UIKit

/// PTLab 3.37 (the owner: «check it, by a simulation or whatever way»): the subscription's outline filmed by itself.
/// `lab.yml` with «film» starts PTLab with `-film` in the iOS Simulator of the build machine and records its
/// screen: it connects, and opens and closes subscriptions at set moments of the accent's way round. No phone is
/// needed to see whether that runs on. Started in any other way PTLab does none of this.
///
/// PTLab 3.38: with `-film profile` nothing is filmed: what the main thread does in each part of a set course of taps
/// is counted instead (`LabProfile`). PTLab 3.39: with `-film ways` only the servers' panel opens and closes, in several ways.
enum LabFilm {
    private static var wanted: String? {
        UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)["film"] as? String
    }

    /// How the subscription stands as the VPN connects, and when its head is tapped, seconds from then on.
    private struct Take {
        let name: String, count: Int
        var opened = false
        var taps: [Double] = []

        init(_ name: String, _ count: Int, opened: Bool = false, taps: [Double] = []) {
            self.name = name
            self.count = count
            self.opened = opened
            self.taps = taps
        }
    }

    /// The lab's subscriptions by how many servers they have: 4 are all in sight, 100 are not.
    private static let takes = [
        Take("closed", 4),
        Take("opened", 4, opened: true),
        Take("opens .10", 4, taps: [0.10]),
        Take("opens .40", 4, taps: [0.40]),
        Take("opens .80", 4, taps: [0.80]),
        Take("closes .30", 4, opened: true, taps: [0.30]),
        Take("closes .60", 4, opened: true, taps: [0.60]),
        Take("closes 1.1", 4, opened: true, taps: [1.10]),
        Take("to and fro", 4, taps: [0.25, 0.55, 0.85, 1.15]),
        Take("while it opens", 4, taps: [-0.15]),
        Take("while it closes", 4, opened: true, taps: [-0.15]),
        Take("long", 100, opened: true),
        Take("long, opens .30", 100, taps: [0.30]),
        Take("long, closes .50", 100, opened: true, taps: [0.50]),
        Take("long, closes 1.0", 100, opened: true, taps: [1.0]),
    ]

    private static func subscription(_ count: Int) -> Subscription? {
        App.shared.library.subscriptions.first { $0.nodes.count == count }
    }

    static func start(in window: UIWindow) {
        guard let wanted else { return }
        Task { @MainActor in
            switch wanted {
            case "profile": await measure(window)
            case "ways": await ways(window)
            case "log": await log(window)
            case "parts": await parts(window)
            case "checks": await checks(window)
            case "look": await look(window)
            case "pages": await settings(window)
            case "diag": await diagnostics(window, filmed: false)
            case "diagnostics": await diagnostics(window, filmed: true)
            case "auto": await auto(window)
            case "autolog": await autolog(window)
            case "automenu": await automenu(window)
            case "opened": await opened(window)
                print("FILM: done")
                exit(0)
            case "networks":
                await opened(window)
                await networks(window)
            case "chains": await chains(window)
            case "cards": await cards(window)
            case "pieces": await pieces(window)
            default: await run(window)
            }
        }
    }

    /// From the start to the pretend connection.
    private static let lead: TimeInterval = 0.6

    @MainActor
    private static func run(_ window: UIWindow) async {
        await pause(2.5)
        // With a limit it has a traffic bar, with a word of its provider's a taller head.
        App.shared.store.update { library in
            guard var short = library.subscriptions.first(where: { $0.nodes.count == 4 }) else { return }
            let gb: Int64 = 1_073_741_824
            short.info.downloadBytes = 41 * gb
            short.info.uploadBytes = 5 * gb
            short.info.totalBytes = 90 * gb
            short.info.announcement = "Серверы обновляются каждый день. Если что-то не работает, сначала обновите подписку, потом напишите в поддержку."
            library.replace(short)
        }
        guard let panel = MinimalServersViewController.wrapped() as? MinimalServersViewController else { exit(1) }
        window.rootViewController?.present(panel, animated: false)
        await pause(2)
        let list = panel.labList
        TunnelController.connectTime = lead
        TunnelController.stopTime = 0.2
        let caption = LabFilmCaption(in: window)
        for (index, take) in takes.enumerated() {
            guard let subscription = subscription(take.count) else { continue }
            let id = subscription.id
            if App.shared.tunnel.state.value != .disconnected {
                App.shared.tunnel.stop()
                await pause(0.5)
            }
            App.shared.select(node: subscription.nodes[min(2, subscription.nodes.count - 1)].id, in: id)
            for section in list.sections where !section.standalone && list.isOpen(section.id) != (section.id == id && take.opened) {
                list.onToggle?(section.id)
            }
            await pause(1.8)
            App.shared.connect()
            caption.show("\(index + 1) \(take.name)", from: CACurrentMediaTime() + lead)
            for tap in take.taps {
                DispatchQueue.main.asyncAfter(deadline: .now() + lead + tap) { list.onToggle?(id) }
            }
            await pause(lead + 2.8)
        }
        if let subscription = subscription(4), let node = subscription.nodes.first {
            for page in [ServerInspectorViewController(node: node, subscription: subscription), SubscriptionInfoViewController(subscription.id)] as [UIViewController] {
                caption.show(page is SubscriptionInfoViewController ? "info: subscription" : "info: server", from: CACurrentMediaTime())
                let navigation = UINavigationController(rootViewController: page)
                panel.present(navigation, animated: false)
                await pause(1.5)
                navigation.dismiss(animated: false)
                await pause(0.5)
            }
        }
        panel.dismiss(animated: true)
        await pause(1.5)
        if let root = window.rootViewController { await asTheOwnerDoes(root, caption) }
        for line in App.shared.core.logs where line.text.contains("[lab]") { print("FILM:", line.text) }
        print("FILM: done")
        exit(0)
    }

    /// The panel waits with all it needs (`ServersPanel`).
    @MainActor
    @discardableResult
    private static func ready() async -> Bool {
        let start = CACurrentMediaTime()
        while !ServersPanel.shared.isReady, CACurrentMediaTime() - start < 12 { await pause(0.05) }
        print("FILM: the panel is \(ServersPanel.shared.isReady ? "ready" : "NOT ready") after \(String(format: "%.1f", CACurrentMediaTime() - start)) s")
        return ServersPanel.shared.isReady
    }

    /// PTLab 3.39: in the owner's own colours and layout. The panel is opened while the VPN comes up, and a subscription
    /// as soon as the accent has run round it (their video: its tags lay over each other). Then it is closed in
    /// the middle of this and that, and opened again: there is one panel now, and it has to open as ever.
    @MainActor
    private static func asTheOwnerDoes(_ root: UIViewController, _ caption: LabFilmCaption) async {
        let app = App.shared
        guard let small = subscription(4), let big = subscription(100) else { return }
        Prefs.theme = "dark"
        Prefs.serversLayout = "bottom"
        await pause(1)
        func open() -> (MinimalServersViewController, ServerListView)? {
            guard let panel = MinimalServersViewController.wrapped() as? MinimalServersViewController else { return nil }
            LabProbe.opening(panel) { root.present(panel, animated: true) }
            return (panel, panel.labList)
        }
        for wait in [0.05, 0.3, 0.8] {
            app.tunnel.stop()
            await pause(0.5)
            Prefs.expandedSubscriptions = []
            app.select(node: small.nodes[1].id, in: small.id)
            await pause(0.3)
            await ready()
            caption.show("owner, opens \(wait) after", from: CACurrentMediaTime() + lead)
            app.connect()
            guard let (panel, list) = open() else { return }
            await pause(1.2)
            while list.flows { await pause(0.01) }
            await pause(wait)
            list.onToggle?(small.id)
            await pause(1.5)
            panel.dismiss(animated: true)
            await pause(1)
        }
        // Closed while the accent is on its way: it is in as the panel opens next.
        app.tunnel.stop()
        await pause(0.5)
        app.connect()
        await pause(1)
        await ready()
        app.tunnel.stop()
        await pause(0.5)
        app.connect()
        await pause(lead + 0.2)
        caption.show("closes in the outline", from: CACurrentMediaTime())
        if let (panel, list) = open() {
            for _ in 0 ..< 200 where !list.flows { await pause(0.01) }
            await pause(0.4)
            print("FILM: the outline is on its way: \(list.flows)")
            panel.dismiss(animated: true)
            await pause(1)
        }
        if let (panel, list) = open() {
            caption.show("again after the outline", from: CACurrentMediaTime())
            await pause(1.5)
            print("FILM: the outline, seen already, runs once more: \(list.flows)")
            panel.dismiss(animated: true)
            await pause(1)
        }
        let ways: [(String, (MinimalServersViewController, ServerListView) -> Void)] = [
            ("nothing", { _, _ in }),
            ("search", { panel, _ in
                guard let field = view(UISearchTextField.self, in: panel.view) else { return }
                field.becomeFirstResponder()
                field.text = String(app.store.label(of: big.nodes[0], in: big).text.prefix(3))
                field.sendActions(for: .editingChanged)
            }),
            ("selection", { _, list in
                let actions = list.actionsForRow?(small.id, small.nodes[0].id) ?? []
                if actions.count > 1 { actions[1].handler() }
            }),
            ("order", { panel, _ in panel.labOrder() }),
            ("menu", { _, list in
                guard let card = list.row(for: small.id, node: small.nodes[0].id)?.card else { return }
                list.onHold?(small.id, small.nodes[0].id, card.convert(CGPoint(x: 60, y: 30), to: list), (view: card as UIView, rect: card.bounds, lift: card.bounds)) {}
            }),
            ("scrolled", { _, list in
                list.onToggle?(big.id)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { list.setContentOffset(CGPoint(x: 0, y: 2500), animated: false) }
            }),
        ]
        for (name, act) in ways {
            await ready()
            if name == "nothing" {
                print("FILM: with a panel that waits:", memory())
                ServersPanel.shared.labSleep()
                print("FILM: in the background:", memory())
                await ready()
                print("FILM: back again:", memory())
            }
            guard let (panel, list) = open() else { return }
            caption.show("closes in \(name)", from: CACurrentMediaTime())
            await pause(1)
            act(panel, list)
            await pause(1)
            print("FILM: \(name), before:", panel.labState)
            panel.dismiss(animated: true)
            await pause(1.2)
            guard let (again, _) = open() else { return }
            caption.show("again after \(name)", from: CACurrentMediaTime())
            await pause(1.2)
            print("FILM: \(name), after\(again === panel ? "" : " (another panel)"):", again.labState)
            again.dismiss(animated: true)
            await pause(0.9)
        }
        // The theme changes while the panel waits; then once more, and there is no time to get anything ready.
        for (name, theme) in [("another theme", "light"), ("another theme, at once", "dark")] {
            await ready()
            Prefs.theme = theme
            if theme == "light" {
                await pause(0.5)
                await ready()
            }
            guard let (panel, list) = open() else { return }
            caption.show(name, from: CACurrentMediaTime())
            await pause(0.8)
            list.onToggle?(small.id)
            await pause(1)
            panel.dismiss(animated: true)
            await pause(1)
        }
        // Closed, and opened again as soon as iOS lets it.
        await ready()
        if let (panel, _) = open() {
            await pause(1)
            panel.dismiss(animated: true)
            for _ in 0 ..< 100 where root.presentedViewController != nil { await pause(0.01) }
        }
        if let (panel, list) = open() {
            caption.show("again at once", from: CACurrentMediaTime())
            await pause(0.8)
            list.onToggle?(big.id)
            await pause(1)
            panel.dismiss(animated: true)
            await pause(0.5)
        }
    }

    /// PTLab 3.40: what of the panel is made only once it is asked for, asked for one after the other, a second each: a card
    /// swiped aside, a ping, a server of no country, a subscription fetched again, the order's tools, a held card.
    @MainActor
    private static func parts(_ window: UIWindow) async {
        await pause(2.5)
        let app = App.shared, caption = LabFilmCaption(in: window)
        // A new install of the lab goes without them: it has the bulk ones.
        if subscription(9) == nil { LabData.seedExamples(app.store) }
        app.store.update { library in
            guard var europe = library.subscriptions.first(where: { $0.nodes.count == 9 }) else { return }
            let gb: Int64 = 1_073_741_824
            europe.info.downloadBytes = 41 * gb
            europe.info.totalBytes = 50 * gb
            europe.info.expiresAt = Date().addingTimeInterval(18 * 86400)
            europe.info.announcement = "Серверы обновляются каждый день. Если что-то не работает, сначала обновите подписку."
            library.replace(europe)
            library.subscriptions.removeAll { $0.id == europe.id }
            library.subscriptions.insert(europe, at: 0)
        }
        guard let root = window.rootViewController, let europe = subscription(9), let small = subscription(4) else {
            print("FILM: no subscriptions")
            exit(1)
        }
        if app.tunnel.state.value != .disconnected {
            app.tunnel.stop()
            await pause(1)
        }
        Prefs.serversLayout = "bottom"
        func open() -> (MinimalServersViewController, ServerListView)? {
            guard let panel = MinimalServersViewController.wrapped() as? MinimalServersViewController else { return nil }
            root.present(panel, animated: true)
            return (panel, panel.labList)
        }
        func scene(_ name: String, _ time: Double = 1.2, _ act: () -> Void) async {
            caption.show(name, from: CACurrentMediaTime())
            act()
            await pause(time)
        }
        for theme in ["dark", "light"] {
            Prefs.theme = theme
            Prefs.expandedSubscriptions = []
            await pause(1)
            await ready()
            guard let (panel, list) = open() else { exit(1) }
            await pause(0.6)
            await scene("\(theme): head swiped at once") { list.labHead(europe.id)?.labSwipe(true) }
            await scene("\(theme): and back", 0.8) { list.labHead(europe.id)?.labSwipe(false) }
            await scene("\(theme): opened") { list.onToggle?(europe.id) }
            await scene("\(theme): server swiped") { list.row(for: europe.id, node: europe.nodes[1].id)?.labSwipe(true) }
            await scene("\(theme): open head swiped") { list.labHead(europe.id)?.labSwipe(true) }
            await scene("\(theme): and back, too", 0.8) { list.labHead(europe.id)?.labSwipe(false) }
            await scene("\(theme): ping", 2.5) { app.ping(nodes: europe.nodes.map { (europe, $0) }) }
            await scene("\(theme): fetched again") { app.refreshing.value.insert(europe.id) }
            await scene("\(theme): fetched", 0.6) { app.refreshing.value.remove(europe.id) }
            await scene("\(theme): order", 1.6) { panel.labOrder() }
            await scene("\(theme): no order", 1.4) { panel.labOrder() }
            func select() {
                let actions = list.actionsForRow?(europe.id, europe.nodes[0].id) ?? []
                if actions.count > 1 { actions[1].handler() }
            }
            await scene("\(theme): selection") { select() }
            await scene("\(theme): two selected", 0.8) { list.onSelect?(europe.id, europe.nodes[1].id) }
            await scene("\(theme): no selection", 1) { panel.labEndSelection() }
            await scene("\(theme): another chosen", 1) { list.onSelect?(europe.id, europe.nodes[theme == "dark" ? 1 : 2].id) }
            await scene("\(theme): selection again") { select() }
            panel.dismiss(animated: true)
            await pause(1)
            await ready()
            guard let (_, once) = open() else { exit(1) }
            await pause(0.6)
            await scene("\(theme): server swiped at once") { once.row(for: europe.id, node: europe.nodes[2].id)?.labSwipe(true) }
            await scene("\(theme): closed", 0.8) { once.onToggle?(europe.id) }
            await scene("\(theme): long names") { once.onToggle?(small.id) }
            await scene("\(theme): held", 1.6) {
                guard let card = once.row(for: small.id, node: small.nodes[0].id)?.card else { return }
                once.onHold?(small.id, small.nodes[0].id, card.convert(CGPoint(x: 60, y: 30), to: once), (view: card as UIView, rect: card.bounds, lift: card.bounds)) {}
            }
            root.dismiss(animated: true)
            await pause(1)
        }
        print("FILM: done")
        exit(0)
    }

    /// As the owner goes: connects at home, opens the panel, watches the outline, opens and closes subscriptions, goes
    /// home again and presses the button.
    @MainActor
    private static func measure(_ window: UIWindow) async {
        await pause(3)
        guard let home = window.rootViewController, let small = subscription(4), let big = subscription(100), let huge = subscription(500) else { exit(1) }
        let app = App.shared
        TunnelController.connectTime = 1
        TunnelController.stopTime = 0.3
        // The film before it leaves the VPN on, and that outlives PTLab: «connecting» was its going off then.
        if app.tunnel.state.value != .disconnected {
            app.tunnel.stop()
            await pause(1)
        }
        app.select(node: small.nodes[1].id, in: small.id)
        // The film before it leaves subscriptions open.
        Prefs.expandedSubscriptions = []
        ServersPanel.shared.labSleep()
        await pause(1)
        await ready()
        let profile = LabProfile()
        @MainActor func part(_ name: String, _ time: Double, _ act: () -> Void = {}) async {
            profile.part(name)
            act()
            await pause(time)
            print("PROFILE: \(name): the VPN is \(app.tunnel.state.value) then")
        }
        func open() {
            let panel = MinimalServersViewController.wrapped()
            if let panel = panel as? MinimalServersViewController { LabProbe.opening(panel) { home.present(panel, animated: true) } }
        }
        await part("home, nothing happens", 1.5)
        await part("home: connecting", 1) { app.toggleConnection() }
        await part("home: connected", 1.5)
        await part("panel opens", 0.9) { open() }
        await part("the outline goes round", 2)
        await part("after the outline", 2.5)
        weak var closed: UIViewController?
        weak var closedList: UIView?
        // On its own: what it holds of the panel goes with it.
        @MainActor func inPanel() async {
            guard let panel = home.presentedViewController as? MinimalServersViewController else { exit(1) }
            let list = panel.labList
            (closed, closedList) = (panel, list)
            for (name, id) in [("4", small.id), ("100", big.id), ("500", huge.id)] {
                for time in ["", ", again"] {
                    await part("opens \(name)\(time)", 1) { list.onToggle?(id) }
                    await part("closes \(name)\(time)", 1) { list.onToggle?(id) }
                }
                await part("after \(name)", 1.5)
            }
            await part("another subscription's server chosen", 2) { app.select(node: big.nodes[2].id, in: big.id) }
            await part("opens 500 to scroll", 1.5) { list.onToggle?(huge.id) }
            await part("scrolls 500", 2) { LabScroll.go(list, speed: 2500, for: 1.8) }
            await part("scrolls 500, fast", 2) { LabScroll.go(list, speed: 9000, for: 1.8) }
            await part("comes back up", 1) { list.setContentOffset(CGPoint(x: 0, y: -list.adjustedContentInset.top), animated: false) }
            await part("closes 500 after it", 1.5) { list.onToggle?(huge.id) }
            await part("panel closes", 0.8) { LabProbe.closing(panel) { panel.dismiss(animated: true) } }
        }
        await inPanel()
        await part("home: after the panel", 1.5)
        print("PROFILE: the closed panel is \(closed == nil ? "gone" : closed === ServersPanel.shared.waiting ? "waiting" : "still there"), its list \(closedList == nil ? "gone" : "there")")
        await part("home: disconnects", 1.5) { app.toggleConnection() }
        await part("home: connects", 2.5) { app.toggleConnection() }
        await part("panel opens again", 0.9) { open() }
        await part("the outline again", 2)
        await part("panel closes again", 1.5) {
            if let panel = home.presentedViewController as? MinimalServersViewController { LabProbe.closing(panel) { panel.dismiss(animated: true) } }
        }
        await part("and opens at once", 1.5) { open() }
        for line in profile.report() { print("PROFILE:", line) }
        home.dismiss(animated: false)
        await ready()
        print("PROFILE: with a panel that waits:", memory())
        ServersPanel.shared.labDrop()
        await pause(6)
        print("PROFILE: with none:", memory())
        print("FILM: done")
        exit(0)
    }

    /// PTLab 3.40: what the owner does for a log: the button, the panel at once, the outline, the panel closed, the button;
    /// and then subscriptions, opened and closed. Every go of the main thread that would cost a phone a frame is said, with
    /// its moment.
    @MainActor
    private static func log(_ window: UIWindow) async {
        await pause(3)
        guard let home = window.rootViewController, let small = subscription(4), let big = subscription(100), let huge = subscription(500) else { exit(1) }
        let app = App.shared, least = 0.012
        TunnelController.connectTime = 1.6
        TunnelController.stopTime = 0.8
        if app.tunnel.state.value != .disconnected {
            app.tunnel.stop()
            await pause(1.5)
        }
        app.select(node: small.nodes[1].id, in: small.id)
        Prefs.expandedSubscriptions = []
        ServersPanel.shared.labSleep()
        await pause(1)
        await ready()
        let profile = LabProfile()
        @MainActor func part(_ name: String, _ time: Double, _ act: () -> Void) async {
            profile.part(name, listing: least)
            act()
            await pause(time)
        }
        for round in 1 ... 4 {
            await part("log \(round): connects, the panel opens 0.4 s later", 4.4) {
                app.toggleConnection()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { home.present(MinimalServersViewController.wrapped(), animated: true) }
            }
            if round == 4, let list = (home.presentedViewController as? MinimalServersViewController)?.labList {
                for (name, id) in [("4", small.id), ("100", big.id), ("500", huge.id), ("4", small.id), ("100", big.id)] {
                    await part("log: opens \(name)", 0.9) { list.onToggle?(id) }
                    await part("log: closes \(name)", 0.9) { list.onToggle?(id) }
                }
                // Another server with the VPN on: one of another subscription, of the same one, and two taps in a row.
                await part("log: opens 500 to choose", 1.2) { list.onToggle?(huge.id) }
                await part("log: chooses a server of 500", 2.4) { list.onSelect?(huge.id, huge.nodes[4].id) }
                await part("log: chooses another one", 2.4) { list.onSelect?(huge.id, huge.nodes[7].id) }
                await part("log: chooses two in a row", 2.4) {
                    list.onSelect?(huge.id, huge.nodes[2].id)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { list.onSelect?(huge.id, huge.nodes[5].id) }
                }
                await part("log: closes 500 after them", 0.9) { list.onToggle?(huge.id) }
            }
            await part("log \(round): the panel closes, disconnects 0.8 s later", 2.6) {
                home.dismiss(animated: true)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { app.toggleConnection() }
            }
        }
        for line in profile.report() { print("PROFILE:", line) }
        for line in app.core.logs where line.text.contains("[lab]") { print("FILM:", line.text) }
        print("FILM: done")
        exit(0)
    }

    /// PTBeta 5.0 beta 9 (the owner, 01.01): the cards, the symbols and the charts of «Analytics» have one size before
    /// connecting and another after it, and two lags came once each: at a tap on the way from there to Home, and at a ping
    /// from its card. What the main thread does at such a tap and such a ping, the first ones after the start by
    /// themselves, and how large everything stands with the VPN off and on. Beta 10: what the servers' panel takes as it is
    /// got ready in each of its layouts, and that it waits for a finger to go.
    @MainActor
    private static func cards(_ window: UIWindow) async {
        await pause(1.5)
        // As wide as the owner's phone.
        window.frame = CGRect(x: 0, y: 0, width: 393, height: 852)
        guard let root = window.rootViewController, let home = page("MinimalHomeViewController", in: root) as? MinimalHomeViewController,
              let shown = page("MinimalAnalyticsViewController", in: root)?.view, let big = subscription(100),
              let pager = views(UIScrollView.self, in: home.view).first(where: { $0.delegate === home }),
              let delay = views(TapControl.self, in: shown).first(where: { $0.accessibilityHint == L("Проверить пинг") }) else {
            print("FILM: no analytics")
            exit(1)
        }
        let app = App.shared
        TunnelController.connectTime = 0.6
        TunnelController.stopTime = 0.3
        app.select(node: big.nodes[1].id, in: big.id)
        let profile = LabProfile()
        @MainActor func part(_ name: String, _ time: Double, _ act: () -> Void = {}) async {
            profile.part(name, listing: 0.006)
            act()
            await pause(time)
        }
        /// As a swipe lets the page go.
        @MainActor func leave(_ speed: CGFloat = -1.6) {
            var target = pager.contentOffset
            withUnsafeMutablePointer(to: &target) { home.scrollViewWillEndDragging(pager, withVelocity: CGPoint(x: 0, y: speed), targetContentOffset: $0) }
        }
        @MainActor func tap(after time: Double) {
            let press = LabPress()
            for (moment, state) in [(time, UIGestureRecognizer.State.began), (time + 0.08, .ended)] {
                DispatchQueue.main.asyncAfter(deadline: .now() + moment) {
                    press.now = state
                    home.perform(NSSelectorFromString("touchDown:"), with: press)
                }
            }
        }
        for round in 0 ... 6 {
            let moment = round == 0 ? 0.18 : 0.08 * Double(round)
            if round == 0 { await part("0: connects", 1.6) { app.connect() } }
            await part("\(round): analytics comes", 1.4) { home.labShow(1) }
            await part("\(round): a ping from the card", 2.2) { delay.onTap?() }
            await part(String(format: "%d: the way home, a tap after %.2f s", round, moment), 0.8) {
                leave()
                tap(after: moment)
            }
            await part("\(round): Home stands", 1.8)
        }
        await time(on: shown) { way in
            // There and back, by a swipe and by a tap.
            switch way % 4 {
            case 0: leave(1.6)
            case 1: leave()
            case 2: home.labShow(1)
            default: home.labShow(0)
            }
        }
        let panel = ServersPanel.shared, touch = NSSelectorFromString("touchDown:"), finger = LabPress()
        for layout in ["bottom", "search", "header"] {
            Prefs.expandedSubscriptions = layout == "bottom" ? [big.id] : []
            await part("the panel in «\(layout)» is asked for", 0.2) { Prefs.serversLayout = layout }
            finger.now = .began
            home.perform(touch, with: finger)
            let before = panel.labPieces
            await part("a finger is on Home", 2)
            print("FILM: with a finger on Home for 2 s: \(panel.labPieces - before) pieces of the panel in «\(layout)»")
            finger.now = .ended
            home.perform(touch, with: finger)
            let left = CACurrentMediaTime()
            profile.part("the panel in «\(layout)» is got ready", listing: 0.006)
            while !panel.isReady, CACurrentMediaTime() - left < 12 { await pause(0.02) }
            print("FILM: the panel in «\(layout)» is \(panel.isReady ? "ready" : "NOT ready") "
                + String(format: "%.1f s after the finger went, ", CACurrentMediaTime() - left) + "\(panel.labPieces - before) pieces")
        }
        Prefs.expandedSubscriptions = []
        for line in profile.report() { print("PROFILE:", line) }

        home.labShow(1)
        await pause(1.5)
        let cards = views(AnalyticsCard.self, in: shown)
        let tiles = cards.filter { !views(RingChart.self, in: $0).isEmpty || !views(GaugeView.self, in: $0).isEmpty }
        let rings = views(RouteRingsView.self, in: shown).first
        func heights() -> String {
            let heights = tiles.map { String(format: "%.1f", $0.bounds.height) }.joined(separator: " and ")
            return heights + ", the routes' ring " + String(format: "%.1f", rings?.bounds.height ?? 0)
        }
        func size(_ view: UIView) -> String { String(format: "%.1f×%.1f", view.bounds.width, view.bounds.height) }
        func say(_ when: String) {
            for (index, card) in cards.enumerated() {
                var charts: [String] = [], words: [String] = []
                for part in views(UIView.self, in: card) where part is RingChart || part is GaugeView || part is RouteRingsView { charts.append(size(part)) }
                for label in views(UILabel.self, in: card) where label.bounds.height > 0 {
                    guard let text = label.text, !text.isEmpty else { continue }
                    words.append("«\(text)» " + String(format: "%.1f of %.1f", label.bounds.height, label.intrinsicContentSize.height))
                }
                print("CARDS: \(when): \(index): \(size(card)), charts \(charts.joined(separator: " ")), \(words.joined(separator: ", "))")
            }
        }
        /// Each change of the heights, and when.
        @MainActor func watch(_ name: String, _ time: Double, _ act: () -> Void = {}) async {
            act()
            let start = CACurrentMediaTime()
            var last = heights(), changes = [last]
            while CACurrentMediaTime() - start < time {
                await pause(0.02)
                let now = heights()
                if now != last { changes.append(String(format: "%.2f s: ", CACurrentMediaTime() - start) + now) }
                last = now
            }
            print("CARDS: \(name): \(changes.joined(separator: "; "))")
        }
        if let font = tiles.first.flatMap({ views(UILabel.self, in: $0).first?.font }) {
            print("CARDS: \(tiles.count) tiles, \(cards.count) cards, font \(font.fontName) \(font.pointSize), a line \(font.lineHeight)")
        }
        for round in 1 ... 3 {
            await watch("\(round): goes off", 2) { app.tunnel.stop() }
            say("\(round): off")
            await watch("\(round): comes up", 4) { app.connect() }
            say("\(round): on")
            for ping in 1 ... 4 { await watch("\(round): ping \(ping)", 1.5) { delay.onTap?() } }
            home.labShow(0)
            await pause(1)
            await watch("\(round): come back to", 1.5) { home.labShow(1) }
        }
        home.labShow(0)
        await looks(root)
        print("FILM: done")
        exit(0)
    }

    /// 5.0 beta 10: what the main thread does on «Внешний вид» with the pictures it has now: three times over, as the first time
    /// everything there is made and read from the disk.
    @MainActor
    private static func looks(_ root: UIViewController) async {
        let theme = Prefs.theme, profile = LabProfile()
        @MainActor func part(_ name: String, _ act: () -> Void) async {
            profile.part("look: " + name, listing: 0.012)
            act()
            await pause(1.2)
        }
        for (round, name) in ["light", "dark", "light", "dark"].enumerated() {
            let dark = name == "dark", colors = dark ? ["39829A", "000000"] : ["9C98D8", "E9E7F8"], title = "\(round + 1), \(name)"
            await part("\(title): the theme") { Prefs.theme = name }
            let page = LookViewController(), pages = UINavigationController(rootViewController: page)
            await part("\(title): opens") { root.present(pages, animated: true) }
            await part("\(title): colours") {
                page.draft.set(.accent, round < 2 ? "5B5BD6" : "1E90A0", dark: dark)
                page.draft.setBackground(colors, dark: dark)
                page.rebuild()
            }
            profile.part("look: \(title): the density is dragged", listing: 0.012)
            for step in 0 ..< 60 {
                page.show(density: Double(step) / 60)
                await pause(0.016)
            }
            await part("\(title): down") {
                let table = page.tableView!
                table.setContentOffset(CGPoint(x: 0, y: table.contentSize.height - table.bounds.height + table.safeAreaInsets.bottom), animated: true)
            }
            let background = LookBackgroundViewController(page)
            await part("\(title): the background's page") { pages.pushViewController(background, animated: true) }
            await part("\(title): one colour") {
                background.draft.setBackground([], dark: dark)
                background.rebuild()
            }
            await part("\(title): saved") {
                background.draft.setBackground(colors, dark: dark)
                background.draft.save()
            }
            await part("\(title): back") { pages.popViewController(animated: true) }
            await part("\(title): closes") { root.dismiss(animated: true) }
        }
        profile.part("look: the end")
        Prefs.resetThemedColors()
        Prefs.resetBackgrounds()
        Prefs.theme = theme
        await pause(0.5)
        for line in profile.report() { print("PROFILE:", line) }
    }

    /// 5.0 beta 10 (the owner: the connection's time stood still during a swipe): the line on analytics beside the real time, all
    /// the while the page is on its way.
    @MainActor
    private static func time(on page: UIView, _ go: (Int) -> Void) async {
        guard let line = views(UILabel.self, in: page).first(where: { $0.text?.hasPrefix(L("Сеанс") + " ") == true }) else {
            print("TIME: no line")
            return
        }
        var looks = 0, late = 0, turns = 0, ways = 0
        for way in 0 ..< 24 {
            go(way)
            let start = CACurrentMediaTime()
            var last = line.text, turned = false
            while CACurrentMediaTime() - start < 0.55 {
                await pause(0.005)
                guard let since = App.shared.tunnel.connectedSince.value else { continue }
                let now = Date().timeIntervalSince(since)
                // The clock goes 0.02 s after each second of the session, and this simulator is slow.
                let right = [now, now - 0.15].map { L("Сеанс") + " " + Format.duration(Int($0)) }
                looks += 1
                if !right.contains(line.text ?? "") { late += 1 }
                if line.text != last { turns += 1; turned = true }
                last = line.text
            }
            if turned { ways += 1 }
            await pause(0.52)
        }
        print("TIME: 24 ways, looked \(looks) times, the time went on \(turns) times in \(ways) ways, was behind \(late) times")
    }

    /// 5.0 beta 10: the servers' panel is got ready in small pieces, and may be asked for between any two of them. After so many
    /// it opens, and has to look to a point as the one that was ready: in each of its layouts, with the VPN off and on.
    @MainActor
    private static func pieces(_ window: UIWindow) async {
        await pause(2.5)
        guard let root = window.rootViewController, let big = subscription(100) else { exit(1) }
        let app = App.shared, keeper = ServersPanel.shared
        TunnelController.connectTime = 0.6
        TunnelController.stopTime = 0.3
        app.select(node: big.nodes[1].id, in: big.id)
        /// Drawn a point to a pixel.
        func picture(_ view: UIView) -> (bytes: [UInt8], width: Int) {
            let width = Int(view.bounds.width), height = Int(view.bounds.height)
            var bytes = [UInt8](repeating: 0, count: width * height * 4)
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            let image = UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).image { _ in
                view.drawHierarchy(in: CGRect(x: 0, y: 0, width: width, height: height), afterScreenUpdates: false)
            }
            bytes.withUnsafeMutableBytes { room in
                let context = CGContext(data: room.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
                if let drawn = image.cgImage { context?.draw(drawn, in: CGRect(x: 0, y: 0, width: width, height: height)) }
            }
            return (bytes, width)
        }
        func difference(_ one: (bytes: [UInt8], width: Int), _ other: (bytes: [UInt8], width: Int)) -> String? {
            guard one.bytes.count == other.bytes.count, one.width == other.width else { return "another size" }
            var count = 0, left = Int.max, right = 0, top = Int.max, bottom = 0
            for point in 0 ..< one.bytes.count / 4 {
                let differs = (0 ..< 3).contains { abs(Int(one.bytes[point * 4 + $0]) - Int(other.bytes[point * 4 + $0])) > 10 }
                guard differs else { continue }
                let x = point % one.width, y = point / one.width
                count += 1
                left = min(left, x)
                right = max(right, x)
                top = min(top, y)
                bottom = max(bottom, y)
            }
            return count == 0 ? nil : "\(count) points, x \(left)…\(right), y \(top)…\(bottom)"
        }
        /// The panel opens, stands, and goes.
        @MainActor func opened() async -> (picture: (bytes: [UInt8], width: Int), state: String) {
            guard let panel = MinimalServersViewController.wrapped() as? MinimalServersViewController else { exit(1) }
            root.present(panel, animated: true)
            await pause(1.1)
            let shown = (picture(panel.view), panel.labState)
            panel.dismiss(animated: false)
            await pause(0.25)
            return shown
        }
        var wrong = 0, tried = 0
        /// The last one's picture: another panel must be seen to be another, or nothing below says anything.
        var last: (bytes: [UInt8], width: Int)?
        for layout in ["bottom", "header", "search"] {
            Prefs.serversLayout = layout
            for on in [false, true] {
                Prefs.expandedSubscriptions = on ? [big.id] : []
                if on {
                    app.connect()
                    // The accent runs round it once, and never again for this connection.
                    await pause(2)
                    _ = await opened()
                    await pause(1)
                } else {
                    app.tunnel.stop()
                    await pause(1)
                }
                let before = keeper.labPieces
                keeper.labAnew()
                await pause(0.5)
                await ready()
                let all = keeper.labPieces - before
                let wanted = await opened()
                await ready()
                if let noise = difference(wanted.picture, await opened().picture) { print("PIECES: \(layout), on \(on): opened twice it differs by itself: \(noise)") }
                print("PIECES: \(layout), on \(on): \(all) pieces; \(wanted.state)")
                if let last { print("PIECES: \(layout), on \(on): against the one before: \(difference(last, wanted.picture) ?? "NO DIFFERENCE SEEN")") }
                last = wanted.picture
                let few = layout == "bottom" && on ? Array(0 ... 60) : Array(stride(from: 0, through: 60, by: 6))
                for count in few + Array(stride(from: 75, to: all, by: 30)) where count < all {
                    keeper.labAnew(pieces: count)
                    await pause(0.45)
                    if count > 0 { while !keeper.isReady { await pause(0.02) } }
                    let step = keeper.waiting?.labStep ?? "none made yet"
                    let now = await opened(), other = difference(wanted.picture, now.picture)
                    tried += 1
                    guard other != nil || now.state != wanted.state else { continue }
                    wrong += 1
                    print("PIECES: \(layout), on \(on), after \(count) (\(step)): \(other ?? "looks the same"); \(now.state)")
                }
            }
        }
        print("PIECES: \(tried) openings before it was ready, \(wrong) of them unlike the one that was")
        print("FILM: done")
        exit(0)
    }

    /// PTLab 3.39: iOS's own part in the panel's coming and going, and over which views it goes: the same a few times over,
    /// in several ways.
    @MainActor
    private static func ways(_ window: UIWindow) async {
        await pause(3)
        guard let root = window.rootViewController, let home = page("MinimalHomeViewController", in: root),
              let analytics = home.children.first?.view, let settings = page("MinimalSettingsViewController", in: root)?.navigationController?.view else { exit(1) }
        Prefs.expandedSubscriptions = []
        await ready()
        print("WAYS: under the panel: \(LabProbe.count(root.view)) views, of them Home \(LabProbe.count(home.view)), analytics \(LabProbe.count(analytics)), settings \(LabProbe.count(settings))")
        let places = [(analytics, analytics.superview), (settings, settings.superview)]
        /// `quiet`: whose colours iOS is not to dim, `gone`: the pages beside Home are in no window.
        func set(_ panel: UIView?, quiet: (panel: Bool, home: Bool, pages: Bool), gone: Bool) {
            panel?.tintAdjustmentMode = quiet.panel ? .normal : .automatic
            home.view.tintAdjustmentMode = quiet.home ? .normal : .automatic
            for (page, place) in places {
                page.tintAdjustmentMode = quiet.pages ? .normal : .automatic
                if gone { page.removeFromSuperview() } else if page.superview == nil { place?.addSubview(page) }
            }
        }
        let ways: [(name: String, panel: Bool, home: Bool, pages: Bool, gone: Bool)] = [
            ("as it is", false, false, false, false),
            ("a quiet panel", true, false, false, false),
            ("quiet pages", false, false, true, false),
            ("all quiet", true, true, true, false),
            ("all quiet, no pages", true, true, true, true),
        ]
        let profile = LabProfile()
        @MainActor func once(_ name: String, _ round: Int) async {
            guard let panel = MinimalServersViewController.wrapped() as? MinimalServersViewController else { exit(1) }
            let say = round == 0
            profile.part("opens, \(name)")
            if say { LabProbe.opening(panel) { home.present(panel, animated: true) } } else { home.present(panel, animated: true) }
            await pause(1.1)
            profile.part("open, \(name)")
            await pause(0.4)
            profile.part("closes, \(name)")
            if say { LabProbe.closing(panel) { panel.dismiss(animated: true) } } else { panel.dismiss(animated: true) }
            await pause(1.1)
            profile.part("closed, \(name)")
            await pause(0.4)
        }
        for round in 0 ..< 6 {
            for way in ways {
                await ready()
                set(ServersPanel.shared.waiting?.view, quiet: (way.panel, way.home, way.pages), gone: way.gone)
                await pause(0.1)
                await once(way.name, round)
            }
        }
        for name in ways.map(\.name) {
            for what in ["opens", "closes"] {
                let goes = profile.longest("\(what), \(name)").map { String(format: "%.0f of %.0f", $0.longest, $0.all) }
                print("WAYS: \(what), \(name): \(goes.joined(separator: ", ")) ms")
            }
        }
        for line in profile.report() { print("PROFILE:", line) }
        print("FILM: done")
        exit(0)
    }

    /// PTBeta 5.0 beta 2: the two pages the owner sent pictures of — «Куда уходит трафик» with its buttons and
    /// «Диагностика». Its checks are real here too: the simulator's own network answers. Beta 3: the speed test as
    /// well, and analytics under a finger.
    @MainActor
    private static func checks(_ window: UIWindow) async {
        await pause(2.5)
        guard let root = window.rootViewController else { exit(1) }
        let caption = LabFilmCaption(in: window)
        if App.shared.tunnel.state.value != .connected {
            App.shared.connect()
            await pause(6)
        }
        await refusedServer(root, caption)
        await analytics(root, caption)
        for theme in ["dark", "light"] {
            Prefs.theme = theme
            await pause(1)
            caption.show("\(theme): sites", from: CACurrentMediaTime())
            root.present(SitesTrafficViewController.wrapped(), animated: true)
            await pause(2.5)
            root.dismiss(animated: true)
            await pause(1)
        }
        caption.show("diagnostics", from: CACurrentMediaTime())
        let page = ModernDiagnosticsViewController()
        root.present(UINavigationController(rootViewController: page), animated: true)
        await pause(1)
        page.perform(NSSelectorFromString("check"))
        // The speed test does not start while a check goes on: each of its steps waits 8 s at most.
        await pause(18)
        page.perform(NSSelectorFromString("measureSpeed"))
        await pause(22)
        page.perform(NSSelectorFromString("checkLeaks"))
        await pause(12)
        page.perform(NSSelectorFromString("copyReport"))
        for line in (UIPasteboard.general.string ?? "").split(separator: "\n") { print("FILM:", line) }
        root.dismiss(animated: true)
        await pause(1)
        let second = try? await LeakTest.mullvad()
        print("FILM: the second service: \(second.map { "\($0.addresses.count) address, resolvers \($0.resolvers.count), named: \(!$0.resolverSummary.isEmpty)" } ?? "no answer")")
        print("FILM: done")
        exit(0)
    }

    /// 5.0 beta 6 (the owner, 29.12: the page stutters under the finger while the speed is measured): what one figure of the
    /// speed test costs the main thread, four of them a second as in the app, while the page moves. `filmed`: then the page
    /// itself in both themes, every check and a second one right after it.
    @MainActor
    private static func diagnostics(_ window: UIWindow, filmed: Bool) async {
        await pause(2.5)
        guard let root = window.rootViewController else { exit(1) }
        let app = App.shared, caption = LabFilmCaption(in: window), theme = Prefs.theme
        if app.tunnel.state.value != .connected {
            app.connect()
            await pause(5)
        }
        for name in filmed ? ["light", "dark"] : ["light"] {
            Prefs.theme = name
            await pause(1)
            let page = ModernDiagnosticsViewController()
            root.present(UINavigationController(rootViewController: page), animated: false)
            await pause(1)
            guard let list = page.view.subviews.compactMap({ $0 as? UIScrollView }).first else { return print("FILM: no page") }
            caption.show("\(name): under a finger", from: CACurrentMediaTime())
            let motion = LabMotionLog("Diagnostics"), sway = LabSway(list)
            motion.watch(until: CACurrentMediaTime() + 8)
            var costs: [Double] = []
            for step in 0 ..< 32 {
                let start = CACurrentMediaTime()
                page.labMeasure(90 + Double(step % 7) * 1.3)
                CATransaction.flush()
                costs.append((CACurrentMediaTime() - start) * 1000)
                await pause(0.25)
            }
            sway.stop()
            costs.sort()
            print("FILM: a figure costs", costs.map { String(format: "%.1f", $0) }.joined(separator: " "), "ms, half of them under", String(format: "%.1f", costs[costs.count / 2]))
            // The button calls off what runs.
            page.perform(NSSelectorFromString("checkAll"))
            await pause(1)
            if filmed {
                for turn in ["every check", "once more"] {
                    page.perform(NSSelectorFromString("checkAll"))
                    caption.show("\(name): \(turn)", from: CACurrentMediaTime())
                    let start = CACurrentMediaTime()
                    await pause(turn == "every check" ? 1 : 4)
                    while turn == "every check", page.labBusy, CACurrentMediaTime() - start < 70 { await pause(0.2) }
                    await pause(2)
                }
                page.perform(NSSelectorFromString("checkAll"))
                caption.show("\(name): called off", from: CACurrentMediaTime())
                await pause(2)
            }
            root.dismiss(animated: false)
            await pause(1)
        }
        Prefs.theme = theme
        await pause(1)
        for line in app.core.logs where line.text.contains("[lab]") { print("FILM:", line.text) }
        print("FILM: done")
        exit(0)
    }

    /// PTLab 3.41, alone and short: the app's own font, the new «Внешний вид», the edge of the connected subscription in
    /// a pale accent, a server lifted in «Изменить» and not moved on.
    @MainActor
    private static func look(_ window: UIWindow) async {
        await pause(2.5)
        guard let root = window.rootViewController else { exit(1) }
        let app = App.shared, caption = LabFilmCaption(in: window)
        print("FILM: the font: \(Prefs.fontName), \(Prefs.fontFile ?? "none"), drawn as \(Theme.font(17).fontName)")
        if subscription(9) == nil { LabData.seedExamples(app.store) }
        caption.show("home", from: CACurrentMediaTime())
        await pause(2)
        await lightGround(root, caption)
        await appearance(root, caption)
        await paleEdge(root, caption)
        await liftedRow(root, caption)
        print("FILM: done")
        exit(0)
    }

    /// An accent that all but matches the light page: the connected subscription's edge keeps to it.
    @MainActor
    private static func paleEdge(_ root: UIViewController, _ caption: LabFilmCaption) async {
        let app = App.shared, theme = Prefs.theme
        Prefs.theme = "light"
        Prefs.setThemedHex("FAFFD1", Prefs.accentKey(.minimal), dark: false)
        if app.tunnel.state.value != .disconnected { app.tunnel.stop() }
        await pause(1.5)
        await ready()
        guard let panel = MinimalServersViewController.wrapped() as? MinimalServersViewController else { return }
        root.present(panel, animated: true)
        await pause(1.5)
        app.connect()
        caption.show("a pale accent", from: CACurrentMediaTime() + lead)
        await pause(lead + 4)
        panel.dismiss(animated: true)
        await pause(1)
        Prefs.resetThemedColors()
        Prefs.theme = theme
    }

    /// A server lifted in «Изменить» and not moved on: what the table puts on the row, and what `LiftWatch` leaves of it.
    @MainActor
    private static func liftedRow(_ root: UIViewController, _ caption: LabFilmCaption) async {
        guard let subscription = subscription(9) ?? App.shared.library.subscriptions.first(where: { $0.nodes.count > 3 }) else { return }
        Prefs.theme = "light"
        let pages = SubscriptionEditorViewController.wrapped(subscription)
        root.present(pages, animated: false)
        guard let table = (pages.viewControllers.first as? UITableViewController)?.tableView as? FormTableView else {
            return print("FILM: no list to lift a row of")
        }
        caption.show("servers, just shown", from: CACurrentMediaTime())
        await pause(0.4)
        table.scrollToRow(at: IndexPath(row: 0, section: 2), at: .middle, animated: false)
        await pause(2.6)
        guard let cell = table.cellForRow(at: IndexPath(row: 0, section: 2)) else { return print("FILM: no first server") }
        func tree() {
            func line(_ view: UIView, _ depth: Int) {
                let f = view.frame, shadow = view.layer.shadowOpacity
                print("FILM:  ", String(repeating: "  ", count: depth) + NSStringFromClass(type(of: view)),
                      "\(Int(f.minX)),\(Int(f.minY)) \(Int(f.width))×\(String(format: "%.1f", f.height))",
                      view.isHidden ? "hidden" : "", view.alpha < 1 ? "alpha \(view.alpha)" : "", shadow > 0 ? "shadow \(shadow)" : "",
                      view.layer.borderWidth > 0 ? "border \(view.layer.borderWidth)" : "", view === cell ? "← the first server" : "")
            }
            // Drawn without a view of its own.
            for (host, name) in [(table as UIView, "table"), (cell, "row"), (cell.contentView, "content")] {
                for layer in host.layer.sublayers ?? [] where !(layer.delegate is UIView) {
                    print("FILM:   a layer of the \(name): \(type(of: layer)) \(layer.frame) \(layer.isHidden ? "hidden" : "")")
                }
            }
            for view in table.subviews where !(view is UITableViewCell) || view === cell {
                line(view, 0)
                guard view === cell else { continue }
                for inner in view.subviews {
                    line(inner, 1)
                    if inner !== cell.contentView { inner.subviews.forEach { line($0, 2) } }
                }
            }
        }
        func methods(_ kind: AnyClass) -> [String] {
            var count: UInt32 = 0
            guard let list = class_copyMethodList(kind, &count) else { return [] }
            defer { free(list) }
            return (0..<Int(count)).map { NSStringFromSelector(method_getName(list[$0])) + " " + (method_getTypeEncoding(list[$0]).map { String(cString: $0) } ?? "") }
                .filter { $0.lowercased().contains("reorder") }
        }
        print("FILM: at rest"); tree()
        for kind in [UITableView.self, UITableViewCell.self] as [AnyClass] { print("FILM: \(kind) can:", methods(kind).joined(separator: " | ")) }
        let watch = table.gestureRecognizers?.compactMap { $0 as? LiftWatch }.first
        print("FILM: the watch is \(watch == nil ? "NOT there" : "there")")
        guard let handle = cell.subviews.first(where: { NSStringFromClass(type(of: $0)).contains("ReorderControl") }) as? UIControl else {
            return print("FILM: the row has no handle")
        }
        // As a finger on the handle does, and it stays there.
        caption.show("lifted, as the table dresses it", from: CACurrentMediaTime())
        print("FILM: the handle takes the touch: \(handle.beginTracking(UITouch(), with: nil))")
        await pause(1.5)
        print("FILM: lifted"); tree()
        caption.show("lifted, watched", from: CACurrentMediaTime())
        watch?.watch(for: 1.5)
        await pause(1.2)
        print("FILM: lifted and watched"); tree()
        await pause(0.8)
        caption.show("let go where it was", from: CACurrentMediaTime())
        handle.endTracking(UITouch(), with: nil)
        await pause(1.5)
        print("FILM: let go"); tree()
    }

    /// The owner (27.12): a background chosen for the light theme alone showed in the dark one too, where nothing on it
    /// could be read. Everything that lies on the page itself, with no card under it: the state under the button, the
    /// ping, the pages' names, the groups' names and their notes.
    @MainActor
    private static func lightGround(_ root: UIViewController, _ caption: LabFilmCaption) async {
        let app = App.shared, theme = Prefs.theme, amoled = Prefs.amoled
        guard let tabs = page("TrialRootViewController", in: root) as? TrialRootViewController,
              let home = page("MinimalHomeViewController", in: root) as? MinimalHomeViewController else { return print("FILM: no pages of the app") }
        // As on a phone where the dark theme's background was never saved.
        for key in ["customBackground.dark", "gradientColors.dark"] { Prefs.defaults.removeObject(forKey: "personal.modern." + key) }
        Prefs.setBackgroundColors(["9C98D8", "E9E7F8"], dark: false)
        Prefs.setCustomBackground(true, dark: false)
        if app.tunnel.state.value != .connected {
            app.connect()
            await pause(5)
        }
        for (name, black) in [("light", true), ("dark", true), ("dark", false)] {
            Prefs.theme = name
            Prefs.amoled = black
            let title = black ? name : "\(name), no AMOLED"
            func shown(_ place: String, _ time: Double = 1.8) async {
                caption.show("\(title): \(place)", from: CACurrentMediaTime())
                await pause(time)
            }
            await shown("home", 2.4)
            home.labShow(1)
            await shown("analytics", 2.2)
            home.labShow(0)
            await pause(0.8)
            tabs.labShow(1)
            await shown("settings", 2.4)
            tabs.labShow(0)
            await pause(0.8)
            guard name == "dark" else { continue }
            if black {
                root.present(MinimalServersViewController.wrapped(), animated: false)
                await shown("servers")
                root.dismiss(animated: false)
                await pause(0.5)
            }
            let look = LookViewController(), pages = UINavigationController(rootViewController: look)
            root.present(pages, animated: false)
            await shown("appearance")
            pages.pushViewController(LookBackgroundViewController(look), animated: false)
            await shown("background")
            root.dismiss(animated: false)
            await pause(0.5)
        }
        // 5.0 beta 6: the cards' colour is each theme's own too, so these are the dark theme's plain ones.
        Prefs.amoled = true
        Prefs.setThemedHex("FFFFFF", "personal.modern.cardHex", dark: false)
        home.labShow(1)
        caption.show("dark: cards chosen for light", from: CACurrentMediaTime())
        await pause(2.4)
        home.labShow(0)
        await pause(0.8)
        Prefs.resetThemedColors()
        Prefs.resetBackgrounds()
        Prefs.amoled = amoled
        Prefs.theme = theme
        await pause(0.8)
    }

    /// PTLab 3.41: the new «Внешний вид» and «Фон», both themes, a change before and after the ✓.
    @MainActor
    private static func appearance(_ root: UIViewController, _ caption: LabFilmCaption) async {
        let theme = Prefs.theme
        for name in ["light", "dark"] {
            Prefs.theme = name
            await pause(0.8)
            caption.show("\(name): appearance", from: CACurrentMediaTime())
            let page = LookViewController()
            let pages = UINavigationController(rootViewController: page)
            root.present(pages, animated: false)
            await pause(2)
            // 5.0 beta 10: what drawing them takes, and that «Плотность» draws nothing anew.
            for (index, miniature) in views(LookMiniature.self, in: page.view).enumerated() {
                guard let picture = miniature.subviews.last else { continue }
                var times: [Double] = []
                for _ in 0 ..< 10 {
                    picture.setNeedsDisplay()
                    let start = CACurrentMediaTime()
                    picture.layer.displayIfNeeded()
                    times.append((CACurrentMediaTime() - start) * 1000)
                }
                page.show(density: 0.9)
                print("FILM: \(name): miniature \(index), \(Int(miniature.bounds.width))×\(Int(miniature.bounds.height)): "
                    + String(format: "%.1f ms, the longest %.1f ms, ", times.sorted()[5], times.max() ?? 0)
                    + (picture.layer.needsDisplay() ? "DRAWN AGAIN for the density" : "not drawn again for the density"))
                page.show(density: Prefs.cardFill)
            }
            page.draft.set(.accent, "5B5BD6", dark: name == "dark")
            page.draft.setBackground(name == "dark" ? ["39829A", "000000"] : ["9C98D8", "E9E7F8"], dark: name == "dark")
            page.rebuild()
            await pause(2)
            page.tableView.setContentOffset(CGPoint(x: 0, y: page.tableView.contentSize.height - page.tableView.bounds.height + page.tableView.safeAreaInsets.bottom), animated: false)
            await pause(2)
            let background = LookBackgroundViewController(page)
            pages.pushViewController(background, animated: false)
            await pause(2)
            background.draft.setBackground([], dark: name == "dark")
            background.rebuild()
            await pause(2)
            background.draft.setBackground(name == "dark" ? ["39829A", "000000"] : ["9C98D8", "E9E7F8"], dark: name == "dark")
            background.draft.save()
            pages.popViewController(animated: false)
            page.tableView.setContentOffset(CGPoint(x: 0, y: -page.tableView.adjustedContentInset.top), animated: false)
            await pause(2)
            root.dismiss(animated: false)
            await pause(1.5)
        }
        Prefs.resetThemedColors()
        Prefs.resetBackgrounds()
        Prefs.theme = theme
        await pause(0.8)
    }

    /// PTLab 3.41, alone: the settings pages of the mock-up approved on 27.12, in Russian on light and in English on dark.
    @MainActor
    private static func settings(_ window: UIWindow) async {
        await pause(2.5)
        let app = App.shared, caption = LabFilmCaption(in: window)
        if subscription(9) == nil { LabData.seedExamples(app.store) }
        guard var remote = subscription(9), let first = remote.nodes.first else { exit(1) }
        let gb: Int64 = 1_073_741_824
        remote.url = "https://example.com/lab"
        remote.info.downloadBytes = 41 * gb
        remote.info.uploadBytes = 5 * gb
        remote.info.totalBytes = 90 * gb
        remote.info.expiresAt = Date().addingTimeInterval(40 * 86_400)
        var own: Int64 = 0
        app.store.update { library in
            library.replace(remote)
            own = library.allocateID()
            library.subscriptions.append(Subscription(id: own, name: first.name, nodes: [first], updatedAt: Date()))
        }
        func key(_ server: String) -> RuleGroup.ServerKey { RuleGroup.ServerKey(subscription: remote.id, server: server) }
        // The longest name there is, for the rows it has to fit.
        let long = app.library.subscriptions.flatMap { held in held.nodes.map { (held.id, $0) } }.max { $0.1.name.count < $1.1.name.count }
        let rules = [
            RuleGroup(name: "Яндекс", entries: ["yandex.ru", "ya.ru", "kinopoisk.ru"], target: .direct),
            RuleGroup(name: "Claude", entries: ["claude.ai", "anthropic.com"], target: .proxy, via: key(remote.nodes[1].id)),
            RuleGroup(name: "Длинный", entries: ["example.org"], target: .proxy, via: long.map { RuleGroup.ServerKey(subscription: $0.0, server: $0.1.id) }),
            RuleGroup(name: "Банки", entries: ["swedbank.ee"], target: .proxy, scope: .chosen(subscriptions: [remote.id], servers: [])),
            RuleGroup(name: "Новое", entries: ["example.com"]),
            RuleGroup(name: "Озон", entries: ["ozon.ru"], target: .proxy, via: key("gone")),
            RuleGroup(name: "", entries: ["maps.yandex.ru", "tile.openstreetmap.org"], target: .proxy, via: key(remote.nodes[2].id)),
        ]
        AppGroup.defaults.set(RuleServers.tag(key(remote.nodes[2].id)), forKey: SharedKey.refusedServers)
        for (theme, language) in [("light", "ru"), ("dark", "en")] {
            speak(language)
            Prefs.theme = theme
            await pause(1.2)
            guard let root = window.rootViewController else { exit(1) }
            func say(_ text: String) { caption.show("\(theme) \(language): \(text)", from: CACurrentMediaTime()) }

            Prefs.killSwitch = false
            Prefs.autoConnect = false
            let connection = NetworkSettingsViewController()
            let pages = UINavigationController(rootViewController: connection)
            root.present(pages, animated: false)
            say("connection")
            await pause(2)
            gaps(connection)
            Prefs.killSwitch = true
            Prefs.autoConnect = true
            connection.rebuild()
            say("kill switch on")
            await pause(1.6)
            gaps(connection)
            end(connection)
            await pause(1.4)

            Prefs.trustedNetworks = ["Home Wi-Fi", "Office 5G"]
            let networks = TrustedNetworksViewController()
            pages.pushViewController(networks, animated: false)
            say("my networks")
            await pause(1.6)
            gaps(networks)
            // Five times slower once, for the frames between.
            let slow = theme == "dark"
            await enter("Cafe", in: networks, slow: slow)
            say("one taken away")
            if slow { window.layer.speed = 0.2 }
            view(FormCross.self, in: networks.tableView)?.sendActions(for: .touchUpInside)
            plate(networks)
            await pause(slow ? 3 : 1.4)
            window.layer.speed = 1
            await pause(0.4)
            gaps(networks)
            pages.popViewController(animated: false)

            Prefs.ruleGroups = rules
            let list = RulesViewController()
            pages.pushViewController(list, animated: false)
            say("rules")
            await pause(2.2)
            end(list)
            say("rules, the end")
            await pause(1.6)
            gaps(list)
            list.navigationItem.rightBarButtonItem?.primaryAction?.performWithSender(nil, target: nil)
            await pause(1.6)
            if let editor = pages.topViewController as? RuleEditorViewController {
                say("a new rule")
                await pause(1)
                if let name = nameField(in: editor.tableView) {
                    name.text = language == "ru" ? "Банки" : "Banks"
                    name.sendActions(for: .editingChanged)
                } else { print("FILM: no field for the name") }
                gaps(editor)
                await enter("seb.ee, lhv.ee swedbank.ee", in: editor, slow: slow)
                view(FormCross.self, in: editor.tableView)?.sendActions(for: .touchUpInside)
                say("a domain taken away")
                await pause(1.4)
                editor.view.endEditing(true)
                await pause(1)
                end(editor)
                await pause(1.2)
                pages.popViewController(animated: true)
                say("back to the rules")
                await pause(1.8)
            } else { print("FILM: «+» opened nothing") }
            pages.pushViewController(RuleEditorViewController(rules[1].id), animated: false)
            say("a rule with a server")
            await pause(2)
            pages.popViewController(animated: false)
            pages.pushViewController(RuleEditorViewController(rules[2].id), animated: false)
            say("a long name")
            await pause(2)
            pages.popToViewController(connection, animated: false)

            Prefs.autoUpdateSubscriptions = true
            let subscriptions = SubscriptionsViewController()
            pages.pushViewController(subscriptions, animated: false)
            say("subscriptions")
            await pause(2)
            gaps(subscriptions)
            end(subscriptions)
            await pause(1.4)
            Prefs.autoUpdateSubscriptions = false
            subscriptions.rebuild()
            say("no automatic updates")
            await pause(1.4)
            pages.pushViewController(SubscriptionDetailsViewController(remote.id), animated: false)
            say("a subscription")
            await pause(2)
            pages.popViewController(animated: false)
            pages.pushViewController(SubscriptionDetailsViewController(own), animated: false)
            say("an own server")
            await pause(1.6)
            pages.popToViewController(connection, animated: false)

            let privacy = PrivacyViewController()
            pages.pushViewController(privacy, animated: false)
            say("privacy")
            await pause(2.2)
            gaps(privacy)
            root.dismiss(animated: false)
            await pause(0.8)
        }
        print("FILM: done")
        exit(0)
    }

    /// PTLab 3.43, alone: «Автовыбор» in the panel, on Home and in the settings, and a server that stops answering. In
    /// Russian on light, the main of it in English on dark.
    @MainActor
    private static func auto(_ window: UIWindow) async {
        await pause(2.5)
        guard let root = window.rootViewController else { exit(1) }
        let app = App.shared, caption = LabFilmCaption(in: window)
        if subscription(9) == nil { LabData.seedExamples(app.store) }
        if let first = subscription(9)?.nodes.first, !app.library.subscriptions.contains(where: \.isOwnServer) {
            app.store.update { library in
                library.subscriptions.append(Subscription(id: library.allocateID(), name: first.name, nodes: [first], updatedAt: Date()))
            }
        }
        Prefs.expandedSubscriptions = []
        TunnelController.connectTime = 1.2
        TunnelController.stopTime = 0.3
        /// What is in use, and whether that is the fastest of those taking part that have not fallen.
        func inUse(_ when: String) {
            guard let subscription = app.library.activeSubscription, let node = app.library.activeNode else { return print("FILM: \(when): no server") }
            let delays = app.auto.subscriptions.flatMap { held in
                held.nodes.filter { app.auto.choice.has($0.id, in: held.id) }.compactMap { LabPing.steady($0.id).milliseconds }
            }.sorted()
            print("FILM: \(when): «\(app.store.label(of: node, in: subscription).text)» of «\(subscription.name)», \(LabPing.steady(node.id).milliseconds ?? -1) ms; the fastest:",
                  delays.prefix(4).map(String.init).joined(separator: ", "), "of \(delays.count) that answer; auto \(app.auto.isOn), VPN \(app.tunnel.state.value)")
        }
        for (theme, language) in [("light", "ru"), ("dark", "en")] {
            let whole = theme == "light"
            func say(_ text: String) { caption.show("\(theme): \(text)", from: CACurrentMediaTime()) }
            func open(_ text: String, _ time: Double = 1.6) async -> MinimalServersViewController? {
                await ready()
                guard let panel = MinimalServersViewController.wrapped() as? MinimalServersViewController else { return nil }
                say(text)
                root.present(panel, animated: true)
                await pause(1 + time)
                return panel
            }
            func close() async {
                root.dismiss(animated: true)
                await pause(1)
            }
            speak(language)
            Prefs.theme = theme
            app.tunnel.stop()
            app.auto.turn(false)
            app.auto.choice = AutoChoice()
            Prefs.serversLayout = "bottom"
            await pause(2)
            if let slow = subscription(9) { app.select(node: slow.nodes[0].id, in: slow.id) }
            say("home, by hand")
            await pause(1.6)

            // Chosen as a server is; the VPN comes up; the server falls, seen from the panel.
            if let panel = await open("the card, off"), let card = view(AutoSelectCard.self, in: panel.view) {
                say("the card, on")
                card.onTurn?(true)
                await pause(1.8)
                say("it connects")
                app.connect()
                await pause(4)
                inUse("connected")
                if let active = app.library.activeSubscription {
                    await pause(3)
                    panel.labList.onToggle?(active.id)
                    say("its server in the list")
                    await pause(1.8)
                    panel.labList.onToggle?(active.id)
                    await pause(1)
                }
                say("the server falls")
                LabPing.fall()
                await pause(6)
                inUse("after it fell")
                if whole {
                    say("the order of servers")
                    panel.labOrder()
                    await pause(2)
                    panel.labOrder()
                    await pause(1.4)
                }
            } else { print("FILM: no card") }
            await close()
            say("home")
            await pause(1.6)
            say("home, the server falls")
            LabPing.fall()
            await pause(whole ? 12 : 6)
            inUse("after another one fell")
            app.tunnel.stop()
            say("home, off")
            await pause(2)
            app.connect()
            await pause(3)
            inUse("connected again")
            app.tunnel.stop()
            await pause(1)

            if whole {
                for (layout, name) in [("header", "layout 1"), ("search", "layout 3")] {
                    Prefs.serversLayout = layout
                    await pause(1.4)
                    app.auto.turn(false)
                    guard let shown = await open(name + ", off", 0.9) else { continue }
                    say(name + ", on")
                    view(AutoSelectCard.self, in: shown.view)?.onTurn?(true)
                    await pause(1.5)
                    await close()
                }
                Prefs.serversLayout = "bottom"
                await pause(1.4)
            }

            let flask = UINavigationController(rootViewController: LabHomeViewController())
            root.present(flask, animated: false)
            say("the flask")
            await pause(1.8)
            root.dismiss(animated: false)
            await pause(0.6)

            // In the settings.
            if let tabs = page("TrialRootViewController", in: root) as? TrialRootViewController {
                tabs.labShow(1)
                say("settings")
                await pause(2.4)
                tabs.labShow(0)
                await pause(0.6)
            }
            let settings = AutoSelectViewController()
            let pages = UINavigationController(rootViewController: settings)
            root.present(pages, animated: false)
            say("its page")
            await pause(2.4)
            gaps(settings)
            if let small = subscription(9) { app.auto.choice.set(false, for: small.id) }
            say("a subscription is out")
            await pause(1.8)
            end(settings)
            await pause(0.4)
            // Longer than it was thought to be: its last rows have only now been laid out.
            end(settings)
            say("its page, the end")
            await pause(2)
            app.auto.choice.switching = .faster
            await pause(1.6)
            if let big = subscription(100) {
                let servers = AutoServersViewController(big)
                pages.pushViewController(servers, animated: true)
                say("the servers")
                await pause(2.2)
                for row in [1, 2, 4] { servers.tableView(servers.tableView, didSelectRowAt: IndexPath(row: row, section: 1)) }
                say("three are out")
                await pause(1.8)
                func pill(_ title: String) { press(title, in: servers.view) }
                pill(L("Снять все"))
                say("none")
                await pause(1.6)
                if let field = view(UISearchTextField.self, in: servers.tableView) {
                    field.text = "2"
                    field.sendActions(for: .editingChanged)
                    say("searched")
                    await pause(1.8)
                    pill(L("Отметить эти"))
                    say("the found are in")
                    await pause(1.8)
                    field.text = ""
                    field.sendActions(for: .editingChanged)
                    await pause(1)
                } else { print("FILM: no search") }
                end(servers)
                say("the servers, the end")
                await pause(1.6)
                pages.popViewController(animated: true)
                await pause(0.8)
                top(settings)
                say("back")
                await pause(2)
                print("FILM: taking part: \(app.auto.count)")
            }
            let connection = NetworkSettingsViewController()
            pages.pushViewController(connection, animated: false)
            end(connection)
            say("connection, no ping there")
            await pause(1.6)
            root.dismiss(animated: false)
            await pause(0.8)
            app.auto.choice = AutoChoice()
        }
        for line in app.core.logs where line.text.contains("Автовыбор") || line.text.contains("Auto select") { print("FILM:", line.text) }
        print("FILM: done")
        exit(0)
    }

    /// PTLab 3.43: what «Автовыбор» costs the main thread: connecting with a server it has to find, and going over to
    /// another one, beside the same with a server chosen by hand. The same course for both, in turns.
    @MainActor
    private static func autolog(_ window: UIWindow) async {
        await pause(3)
        guard let home = window.rootViewController, let small = subscription(4), let huge = subscription(500) else { exit(1) }
        let app = App.shared, ways = ["by hand", "auto"]
        TunnelController.connectTime = 1.6
        TunnelController.stopTime = 0.8
        if app.tunnel.state.value != .disconnected {
            app.tunnel.stop()
            await pause(1.5)
        }
        Prefs.expandedSubscriptions = []
        let profile = LabProfile()
        @MainActor func part(_ name: String, _ time: Double, _ act: () -> Void) async {
            profile.part(name, listing: 0.012)
            act()
            await pause(time)
        }
        for round in 0 ..< 4 {
            for way in ways {
                app.select(node: small.nodes[1].id, in: small.id)
                app.auto.turn(way == "auto")
                // By hand the server is another one before the VPN comes up; the choice itself is counted below.
                if way == "by hand" { app.select(node: huge.nodes[round].id, in: huge.id) }
                await pause(1.5)
                await ready()
                await part("\(way): connects on Home", 4.4) { app.toggleConnection() }
                await part("\(way): another server, on Home", 3) {
                    if way == "auto" { LabPing.fall() } else { app.select(node: small.nodes[round % 3].id, in: small.id) }
                }
                await part("\(way): disconnects", 2) { app.toggleConnection() }
                if way == "auto" { app.auto.turn(false) }
                app.select(node: small.nodes[1].id, in: small.id)
                app.auto.turn(way == "auto")
                if way == "by hand" { app.select(node: huge.nodes[round + 4].id, in: huge.id) }
                await pause(1.5)
                await ready()
                await part("\(way): the panel opens", 1.4) { home.present(MinimalServersViewController.wrapped(), animated: true) }
                await part("\(way): connects in the panel", 5) { app.toggleConnection() }
                await part("\(way): another server, in the panel", 3) {
                    if way == "auto" { LabPing.fall() } else { app.select(node: small.nodes[round % 3].id, in: small.id) }
                }
                await part("\(way): the panel closes, disconnects", 2.6) {
                    home.dismiss(animated: true)
                    app.toggleConnection()
                }
                app.auto.turn(false)
            }
        }
        for what in ["connects on Home", "another server, on Home", "the panel opens", "connects in the panel", "another server, in the panel"] {
            for way in ways {
                let goes = profile.longest("\(way): \(what)").map { String(format: "%.0f of %.0f", $0.longest, $0.all) }
                print("AUTO: \(what), \(way): \(goes.joined(separator: ", ")) ms")
            }
        }
        for line in profile.report() { print("PROFILE:", line) }
        for line in app.core.logs where line.text.contains("[lab]") { print("FILM:", line.text) }
        print("FILM: done")
        exit(0)
    }

    /// PTLab 3.44 (the owner): the auto-select's page as the servers' panel opens it, on the panel's plain background with
    /// its solid cards, and beside it the settings' own, which stays as it was; and «Пинг», which is on «Подключение»
    /// again (5.0 beta 10). With a background of the owner's kind in both themes: the panel takes none, so its page must
    /// not either.
    @MainActor
    private static func automenu(_ window: UIWindow) async {
        await pause(2.5)
        guard let root = window.rootViewController else { exit(1) }
        let app = App.shared, caption = LabFilmCaption(in: window)
        if subscription(9) == nil { LabData.seedExamples(app.store) }
        if let first = subscription(9)?.nodes.first, !app.library.subscriptions.contains(where: \.isOwnServer) {
            app.store.update { library in
                library.subscriptions.append(Subscription(id: library.allocateID(), name: first.name, nodes: [first], updatedAt: Date()))
            }
        }
        Prefs.expandedSubscriptions = []
        Prefs.serversLayout = "bottom"
        for (name, language) in [("light", "ru"), ("dark", "en")] {
            let dark = name == "dark"
            func say(_ text: String) { caption.show("\(name): \(text)", from: CACurrentMediaTime()) }
            /// PTLab 3.46: «Ещё и когда есть быстрее» is marked and its row slides in; what it says, its menu, another
            /// interval; the other way is marked, and the row goes; and back.
            func interval(_ page: AutoSelectViewController, _ place: String) async {
                let table = page.tableView!
                guard let section = page.sections.firstIndex(where: { $0.rows.contains(where: \.isMark) }) else { return print("FILM: no marks") }
                func mark(_ row: Int, _ text: String) async {
                    say("\(place), \(text)")
                    page.tableView(table, didSelectRowAt: IndexPath(row: row, section: section))
                    plate(page)
                    await pause(0.9)
                    let marks = (0 ..< table.numberOfRows(inSection: section)).map { table.cellForRow(at: IndexPath(row: $0, section: section))?.accessoryType == .checkmark ? "✓" : "·" }
                    let shown = (table.footerView(forSection: section)?.contentConfiguration as? UIListContentConfiguration)?.text
                    print("FILM: \(text): \(app.auto.choice.switching), \(app.auto.choice.interval) min; rows \(marks.joined()); the note is \(shown == page.sections[section].footer ? "its own" : "ANOTHER ONE")")
                    // The note's place, changed where it is, and then drawn anew: the same.
                    gaps(page)
                    page.tableView.reloadData()
                    await pause(0.3)
                    gaps(page)
                    await pause(0.7)
                }
                await mark(0, "only when silent")
                end(page)
                await pause(0.6)
                await mark(1, "also when faster")
                end(page)
                await pause(0.6)
                guard let path = row(L("Интервал проверки"), of: page) else { return print("FILM: no interval") }
                say("\(place), what it does")
                page.tableView(table, didSelectRowAt: path)
                await pause(2.4)
                // It was lost as the row slid in.
                print("FILM: what it does \(view(InfoBubble.self, in: window) == nil ? "IS NOT SAID" : "is said")")
                view(InfoBubble.self, in: window)?.close()
                await pause(0.6)
                say("\(place), intervals")
                await through(page)
                await pause(0.6)
                await menu(path, of: page)
                await pick("30", at: path, of: page, staying: true)
                await pause(1.2)
                gaps(page)
                await mark(0, "only when silent again")
                await mark(1, "also when faster again")
                await pick("10", at: path, of: page, staying: true)
                await pause(0.6)
            }
            /// For how long the pings are shown.
            func term(_ page: NetworkSettingsViewController) async {
                guard let path = row(L("Хранить результаты"), of: page), row(L("Режим пинга"), of: page) != nil else { return print("FILM: no term") }
                end(page)
                await pause(0.3)
                end(page)
                say("how long pings are kept")
                await pause(1.4)
                page.tableView(page.tableView, didSelectRowAt: path)
                await pause(2.4)
                view(InfoBubble.self, in: window)?.close()
                await pause(0.6)
                await menu(path, of: page)
                await through(page)
                await pick("15", at: path, of: page, staying: true)
                print("FILM: pings are kept \(Prefs.pingTerm) min")
                await pause(1.2)
                await pick("60", at: path, of: page, staying: true)
                await pause(0.6)
            }
            /// The whole of the page: its top, its end, and the servers of its third subscription.
            func walk(_ menu: AutoSelectViewController, _ place: String) async {
                say(place)
                await pause(2.2)
                gaps(menu)
                print("FILM: \(place): groups", menu.sections.map { $0.header ?? "-" }.joined(separator: " | "), "; its own background \(menu.tableView.backgroundView != nil)")
                end(menu)
                await pause(0.4)
                // Longer than it was thought to be: its last rows have only now been laid out.
                end(menu)
                say("\(place), the end")
                await pause(1.8)
                await interval(menu, place)
                if row(L("Режим пинга"), of: menu) ?? row(L("Хранить результаты"), of: menu) != nil { print("FILM: \(place): the ping is STILL HERE") }
                menu.tableView(menu.tableView, didSelectRowAt: IndexPath(row: 1, section: 3))
                say("\(place), servers")
                await pause(2)
                if let servers = menu.navigationController?.topViewController as? AutoServersViewController {
                    servers.tableView.setContentOffset(CGPoint(x: 0, y: 330), animated: true)
                    await pause(1.6)
                } else { print("FILM: no servers page") }
            }
            speak(language)
            Prefs.theme = name
            Prefs.setThemedHex(dark ? "5B5BD6" : "FAFFD1", Prefs.accentKey(.minimal), dark: dark)
            Prefs.setBackgroundColors(dark ? ["39829A", "000000"] : ["9C98D8", "E9E7F8"], dark: dark)
            Prefs.setCustomBackground(true, dark: dark)
            await pause(2)
            await ready()
            guard let panel = MinimalServersViewController.wrapped() as? MinimalServersViewController else { exit(1) }
            root.present(panel, animated: true)
            say("the panel")
            await pause(2.4)
            if let card = view(AutoSelectCard.self, in: panel.view), let gear = view(UIButton.self, in: card) {
                gear.sendActions(for: .touchUpInside)
                await pause(0.1)
                if let menu = (panel.presentedViewController as? UINavigationController)?.topViewController as? AutoSelectViewController {
                    await walk(menu, "from the panel")
                } else { print("FILM: the gear opens nothing") }
            } else { print("FILM: no gear") }
            root.dismiss(animated: true)
            await pause(1.2)
            if let tabs = page("TrialRootViewController", in: root) as? TrialRootViewController {
                tabs.labShow(1)
                await pause(1.2)
                let menu = AutoSelectViewController()
                page("MinimalSettingsViewController", in: root)?.navigationController?.pushViewController(menu, animated: true)
                await walk(menu, "in the settings")
                menu.navigationController?.popToRootViewController(animated: true)
                await pause(1)
                let connection = NetworkSettingsViewController()
                page("MinimalSettingsViewController", in: root)?.navigationController?.pushViewController(connection, animated: true)
                await pause(1)
                await term(connection)
                gaps(connection)
                connection.navigationController?.popToRootViewController(animated: true)
                await pause(1)
                tabs.labShow(0)
                await pause(1)
            }
        }
        print("FILM: done")
        exit(0)
    }

    /// The button of that name.
    /// A row's floating menu, as a tap on its value opens it, and closed again.
    @MainActor
    private static func menu(_ path: IndexPath, of page: UITableViewController, _ time: Double = 2) async {
        page.tableView.layoutIfNeeded()
        guard let cell = page.tableView.cellForRow(at: path), let button = view(UIButton.self, in: cell), button.showsMenuAsPrimaryAction else {
            return print("FILM: no menu at \(path)")
        }
        guard #available(iOS 17.4, *) else { return }
        button.performPrimaryAction()
        await pause(time)
        button.contextMenuInteraction?.dismissMenu()
        await pause(0.8)
    }

    /// 5.0 beta 8 (the owner, 30.12: the app opened with the VPN on already, and the button had not turned green): the app is
    /// opened anew, and the system says that the VPN is on once the button is there: laid out by then, or not yet.
    @MainActor
    private static func opened(_ window: UIWindow) async {
        await pause(2.5)
        let app = App.shared
        if subscription(9) == nil { LabData.seedExamples(app.store) }
        TunnelController.stopTime = 0.3
        let caption = LabFilmCaption(in: window)
        for (theme, late) in [("light", true), ("light", false), ("dark", false)] {
            Prefs.theme = theme
            app.tunnel.stop()
            await pause(1.5)
            window.rootViewController = RootViewController()
            guard let button = view(ConnectDecor.self, in: window), let water = button.layer.sublayers?.first?.sublayers?.first else { exit(1) }
            if late { await pause(0.4) }
            let laid = button.bounds.height > 0
            app.tunnel.state.set(.connected)
            caption.show("\(theme): opened, \(laid ? "told late" : "told at once")", from: CACurrentMediaTime())
            await pause(2)
            print("FILM: opened with the VPN on, \(theme), the button laid out by then: \(laid); green: \(!water.isHidden)")
        }
        app.tunnel.stop()
        Prefs.theme = "light"
        await pause(1)
    }

    /// 5.0 beta 8 (PTLab 3.44): «Сервер для каждой сети», a rule that blocks its sites, and the check of a site. In Russian
    /// on light, in English on dark.
    @MainActor
    private static func networks(_ window: UIWindow) async {
        await pause(2.5)
        let app = App.shared, caption = LabFilmCaption(in: window)
        if subscription(9) == nil { LabData.seedExamples(app.store) }
        guard let root = window.rootViewController, let remote = subscription(9), remote.nodes.count > 2 else { exit(1) }
        Prefs.expandedSubscriptions = []
        Prefs.serversLayout = "bottom"
        TunnelController.connectTime = 1.2
        TunnelController.stopTime = 0.3
        func key(_ node: Int) -> RuleGroup.ServerKey { RuleGroup.ServerKey(subscription: remote.id, server: remote.nodes[node].id) }
        func now(_ when: String) {
            print("FILM: \(when): «\(app.library.activeNode?.name ?? "no server")», way \(app.networks.way.map { "\($0)" } ?? "as usual"),",
                  "past the VPN \(app.networks.isDirect), auto \(app.auto.isOn), VPN \(app.tunnel.state.value)")
        }
        for (theme, language) in [("light", "ru"), ("dark", "en")] {
            func say(_ text: String) { caption.show("\(theme) \(language): \(text)", from: CACurrentMediaTime()) }
            func go(_ network: LabNetwork, _ time: Double = 5) async {
                LabNetwork.now = network
                await pause(time)
                now("\(network)")
            }
            speak(language)
            Prefs.theme = theme
            app.tunnel.stop()
            app.auto.turn(false)
            app.networks.plan = NetworkPlan()
            LabNetwork.now = .home
            app.select(node: remote.nodes[0].id, in: remote.id)
            await pause(2)
            guard let tabs = page("TrialRootViewController", in: root) as? TrialRootViewController else { exit(1) }
            tabs.labShow(1)
            say("settings")
            await pause(2.2)
            tabs.labShow(0)

            // Its page: a network is added, a server is set for it.
            let networks = NetworkServersViewController()
            var pages = UINavigationController(rootViewController: networks)
            root.present(pages, animated: false)
            say("nothing set yet")
            await pause(2.4)
            gaps(networks)
            networks.tableView(networks.tableView, didSelectRowAt: IndexPath(row: 0, section: 1))
            say("this network is added")
            await pause(1.8)
            await menu(IndexPath(row: 0, section: 1), of: networks)
            app.networks.set(.direct, for: .own("Home Wi-Fi"))
            say("no VPN here")
            await pause(1.4)
            await enter("Cafe Wi-Fi", in: networks)
            networks.view.endEditing(true)
            app.networks.set(.server(key(1)), for: .own("Cafe Wi-Fi"))
            app.networks.set(.server(key(2)), for: .cellular)
            say("a server for each")
            await pause(2.4)
            gaps(networks)
            end(networks)
            await pause(1.2)
            root.dismiss(animated: false)

            // On Home, from one network to another.
            say("home: the VPN off")
            await pause(1.6)
            app.connect()
            say("home: no VPN on this network")
            await pause(4)
            now("connected")
            say("home: the VPN is asked for here, by hand")
            app.toggleConnection()
            await pause(4)
            now("by hand")
            say("home: to the cafe")
            await go(.cafe)
            say("home: to cellular")
            await go(.cellular)
            // The app is closed, so to say: only the VPN sees the networks.
            LabNetwork.isUnseen.set(true)
            say("home: the VPN by itself, to the cafe")
            await go(.cafe)
            say("home: the VPN by itself, no VPN here")
            await go(.home)
            say("home: the VPN by itself, to cellular")
            await go(.cellular)
            LabNetwork.isUnseen.set(false)
            await pause(1)
            now("the app is back")
            await ready()
            if let panel = MinimalServersViewController.wrapped() as? MinimalServersViewController {
                say("the panel: the network's server")
                root.present(panel, animated: true)
                await pause(2)
                panel.labList.onToggle?(remote.id)
                await pause(2)
                say("the panel: auto select rests")
                app.auto.turn(true)
                await pause(1.4)
                await go(.cafe, 4)
                say("the panel: no VPN on this network")
                await go(.home, 4)
                panel.labList.onToggle?(remote.id)
                await pause(1)
                root.dismiss(animated: true)
                await pause(1.4)
            }
            app.auto.turn(false)
            await go(.cafe, 3)
            app.select(node: remote.nodes[0].id, in: remote.id)
            await pause(2.5)
            now("chosen by hand")
            pages = UINavigationController(rootViewController: NetworkServersViewController())
            root.present(pages, animated: false)
            say("its page: a server chosen by hand")
            await pause(2.4)
            // What the page says when the VPN cannot read the networks' names by itself.
            AppGroup.defaults.set(false, forKey: SharedKey.networkNames)
            (pages.viewControllers.first as? NetworkServersViewController)?.rebuild()
            say("its page: no names for the VPN")
            await pause(1)
            (pages.viewControllers.first as? NetworkServersViewController).map(end)
            await pause(2.4)
            AppGroup.defaults.removeObject(forKey: SharedKey.networkNames)

            // The rules.
            Prefs.ruleGroups = [
                RuleGroup(name: "Яндекс", entries: ["yandex.ru", "ya.ru"], target: .direct),
                RuleGroup(name: "Claude", entries: ["claude.ai", "anthropic.com"], target: .proxy, via: key(1)),
                RuleGroup(name: "TikTok", entries: ["tiktok.com", "tiktokv.com"], target: .block),
                RuleGroup(name: "Банки", entries: ["swedbank.ee"]),
                RuleGroup(name: "Озон", entries: ["ozon.ru"], target: .proxy, via: RuleGroup.ServerKey(subscription: remote.id, server: "gone")),
            ]
            let list = RulesViewController()
            pages.setViewControllers([list], animated: false)
            say("rules")
            await pause(2)
            end(list)
            await pause(0.4)
            end(list)
            say("the check")
            await pause(1.6)
            gaps(list)
            let sites = ["https://music.yandex.ru/home", "www.tiktok.com", "claude.ai", "ozon.ru", "swedbank.ee", "ads.doubleclick.net",
                         "vk.com", "192.168.1.1", "youtube.com", "not a site"]
            for (index, site) in sites.enumerated() {
                guard let field = FormAdder.first(in: list.tableView) else { print("FILM: no field"); break }
                if index == 0 {
                    field.becomeFirstResponder()
                    await pause(1.4)
                }
                field.text = site
                _ = field.delegate?.textFieldShouldReturn?(field)
                say(site)
                await pause(index == 0 ? 2.6 : 1.5)
                let section = list.sections.count - 1
                if list.sections[section].rows.count > 1, case let .entry(title, note, value, warns, action) = list.sections[section].rows[1] {
                    print("FILM: \(site): «\(title)» «\(note)» → «\(value)»\(warns ? ", orange" : "")\(action == nil ? "" : ", leads on")")
                } else { print("FILM: \(site): no answer") }
            }
            if let field = FormAdder.first(in: list.tableView) {
                _ = field.delegate?.textFieldShouldClear?(field)
                field.text = ""
                say("cleared")
                await pause(1.4)
            }
            let editor = RuleEditorViewController(Prefs.ruleGroups[2].id)
            pages.pushViewController(editor, animated: true)
            say("a rule that blocks")
            await pause(2)
            gaps(editor)
            let rows = editor.sections.enumerated().flatMap { section in section.element.rows.indices.map { IndexPath(row: $0, section: section.offset) } }
            let way = rows.first { path in
                if case let .picker(title, _, _, _) = editor.sections[path.section].rows[path.row].bare { return title == L("Куда") }
                return false
            }
            if let way { await menu(way, of: editor) } else { print("FILM: no «Куда»") }
            let flask = LabHomeViewController()
            pages.setViewControllers([flask], animated: false)
            say("the flask")
            await pause(2)
            root.dismiss(animated: false)
            app.tunnel.stop()
            await pause(1)
        }
        for line in app.core.logs where line.text.contains("Сеть сменилась") || line.text.contains("network changed") { print("FILM:", line.text) }
        print("FILM: done")
        exit(0)
    }

    /// 5.0 beta 8 (PTLab 3.45): «Режим трафика», «Цепочка» and «Общий отпечаток TLS». In Russian on light, in English on
    /// dark; the pages both styles share are shown once in Classic, too.
    @MainActor
    private static func chains(_ window: UIWindow) async {
        await pause(2.5)
        let app = App.shared, caption = LabFilmCaption(in: window)
        if subscription(9) == nil { LabData.seedExamples(app.store) }
        // One that no form describes, and a provider's group: REALITY, TLS and Hysteria 2.
        let links = ["anytls://lab-password@any.example.com:443?sni=any.example.com#Estonia%20AnyTLS",
                     "vless://00000000-0000-4000-8000-000000000001@ee1.example.com:443?encryption=none&security=reality&sni=www.example.com&fp=firefox&pbk=SbVKOEMjK0sIlbwg4akyBg5mL5KZwwB-ed4eEE7YnRc&sid=ab12&type=tcp&flow=xtls-rprx-vision#1",
                     "vless://00000000-0000-4000-8000-000000000002@ee2.example.com:443?encryption=none&security=tls&fp=edge&type=ws&path=%2Fws&sni=ee2.example.com#2",
                     "hysteria2://lab-password@ee3.example.com:443?sni=ee3.example.com#3"]
        if subscription(2) == nil, let found = try? ContentImporter.parse(links.joined(separator: "\n")) {
            let nodes = NodeAssembler.assemble(found.nodes), name = "🇪🇪 Эстония"
            let parts = nodes.dropFirst().map { part -> JSONValue in
                var object = part.outbound
                object["tag"] = .string("\(name) · \(part.id)")
                return object
            }
            let group = ServerNode(id: name, name: name, outbound: ["type": "urltest", "tag": .string(name), "outbounds": JSONValue(parts.compactMap { $0["tag"]?.stringValue }), "interval": "10m"],
                                   members: parts)
            app.store.update { library in
                let id = library.allocateID()
                library.subscriptions.append(Subscription(id: id, name: "Лаборатория · Группа", url: "https://provider.example.com/list", nodes: [nodes[0], group], updatedAt: Date()))
            }
        }
        guard let root = window.rootViewController, let remote = subscription(9), let odd = subscription(2), let world = subscription(5) else { exit(1) }
        Prefs.expandedSubscriptions = []
        Prefs.serversLayout = "bottom"
        TunnelController.connectTime = 1.2
        TunnelController.stopTime = 0.3
        let behind = remote.nodes[2], lost = remote.nodes[4]
        func key(_ node: ServerNode) -> ServerChains.Key { ServerChains.Key(subscription: remote.id, server: node.id) }
        /// Those that answer the pretended pings, and one that does not.
        let every = (remote.nodes.map { (remote, $0) } + world.nodes.map { (world, $0) }).filter { $0.1.id != behind.id }
        let answers = every.first { LabPing.steady(LatencyService.key($0.0.id, $0.1.id)).milliseconds != nil }
        let silent = every.first { LabPing.steady(LatencyService.key($0.0.id, $0.1.id)).milliseconds == nil }
        print("FILM: answers «\(answers?.1.name ?? "-")», silent «\(silent?.1.name ?? "-")», the one behind \(LabPing.steady(LatencyService.key(remote.id, behind.id)))")
        for (theme, language) in [("light", "ru"), ("dark", "en")] {
            func say(_ text: String) { caption.show("\(theme) \(language): \(text)", from: CACurrentMediaTime()) }
            speak(language)
            Prefs.theme = theme
            app.tunnel.stop()
            app.auto.turn(false)
            app.networks.plan = NetworkPlan()
            app.networks.mode = .rules
            Prefs.chains = ServerChains()
            Prefs.tlsFingerprint = nil
            Prefs.ownFingerprints = OwnFingerprints()
            app.chainsChanged.fire()
            app.select(node: behind.id, in: remote.id)
            await pause(2)
            guard let tabs = page("TrialRootViewController", in: root) as? TrialRootViewController else { exit(1) }

            // The mode, on the rules' page.
            Prefs.ruleGroups = [
                RuleGroup(name: "Яндекс", entries: ["yandex.ru", "ya.ru"], target: .direct),
                RuleGroup(name: "TikTok", entries: ["tiktok.com", "tiktokv.com"], target: .block),
            ]
            let list = RulesViewController()
            var pages = UINavigationController(rootViewController: list)
            root.present(pages, animated: false)
            say("rules: as usual")
            await pause(2.2)
            gaps(list)
            await menu(IndexPath(row: 0, section: 0), of: list)
            func ask(_ sites: [String]) async {
                end(list)
                await pause(0.3)
                end(list)
                for site in sites {
                    guard let field = FormAdder.first(in: list.tableView) else { return print("FILM: no field") }
                    field.text = site
                    _ = field.delegate?.textFieldShouldReturn?(field)
                    await pause(1.5)
                    let section = list.sections.count - 1
                    if list.sections[section].rows.count > 1, case let .entry(title, note, value, _, _) = list.sections[section].rows[1] {
                        print("FILM: \(Prefs.trafficMode): \(site): «\(title)» «\(note)» → «\(value)»")
                    } else { print("FILM: \(Prefs.trafficMode): \(site): no answer") }
                }
            }
            for mode in [TrafficMode.vpn, .direct] {
                pick(mode.rawValue, at: IndexPath(row: 0, section: 0), of: list)
                top(list)
                say("rules: \(mode)")
                await pause(2.2)
                await ask(["yandex.ru", "www.tiktok.com", "claude.ai"])
                await pause(0.8)
            }
            root.dismiss(animated: false)
            tabs.labShow(1)
            say("settings: all past the VPN")
            await pause(2)
            tabs.labShow(0)
            app.connect()
            say("home: all past the VPN")
            await pause(4)
            app.networks.mode = .rules
            app.networkSettingsChanged()
            say("home: by rules again")
            await pause(3)

            // «Общий отпечаток TLS».
            let connection = NetworkSettingsViewController()
            pages = UINavigationController(rootViewController: connection)
            root.present(pages, animated: false)
            await pause(0.6)
            end(connection)
            say("connection: the fingerprint")
            await pause(1.4)
            gaps(connection)
            if let path = row(L("Общий отпечаток TLS"), of: connection) {
                await menu(path, of: connection)
                pick("safari", at: path, of: connection)
                end(connection)
                say("connection: Safari's")
                if case let .picker(_, options, _, _) = connection.sections[path.section].rows[path.row].bare { print("FILM: common: \(options.map(\.title))") }
                await pause(1.6)
                pick("", at: path, of: connection)
            } else { print("FILM: no fingerprint") }
            root.dismiss(animated: false)

            // «Цепочка».
            await ready()
            guard let panel = MinimalServersViewController.wrapped() as? MinimalServersViewController else { exit(1) }
            root.present(panel, animated: true)
            await pause(1.6)
            panel.labList.onToggle?(remote.id)
            await pause(1.2)
            panel.labEdit(behind.id, in: remote.id)
            say("edit: no chain")
            await pause(2)
            if let pages = panel.presentedViewController as? UINavigationController, let editor = pages.topViewController as? FormViewController {
                gaps(editor)
                if let path = row(L("Первый сервер"), of: editor) {
                    await menu(path, of: editor)
                    func first(_ server: (Subscription, ServerNode)?) {
                        guard let server, case let .menu(_, _, make) = editor.sections[path.section].rows[path.row].bare else { return print("FILM: no menu of servers") }
                        let name = app.store.label(of: server.1, in: server.0).text
                        guard choose([server.0.name, name], in: make { editor.rebuild() }) else { return print("FILM: no «\(name)» in the menu") }
                    }
                    first(answers)
                    say("edit: a first server")
                    await pause(3.4)
                    said(editor)
                    first(silent)
                    say("edit: a silent one")
                    // Two tries, 2.5 s and 4.
                    await pause(8)
                    said(editor)
                    first(answers)
                    await pause(3)
                } else { print("FILM: no «Первый сервер»") }
                end(editor)
                await pause(0.6)
                end(editor)
                say("edit: its fingerprint")
                await pause(1.4)
                await fingerprint("safari", in: editor)
                await press(done: editor)
                await pause(1)
            } else { print("FILM: no form") }
            say("the panel: its mark")
            await pause(2.4)
            app.auto.turn(true)
            say("the panel: auto select rests")
            await pause(2)
            app.auto.turn(false)
            panel.labInspect(behind.id, in: remote.id)
            say("information")
            await pause(2.2)
            panel.dismiss(animated: false)
            await pause(0.4)
            panel.labEdit(odd.nodes[0].id, in: odd.id)
            say("edit: no form of its own")
            await pause(2)
            panel.dismiss(animated: false)
            await pause(0.4)
            // 5.0 beta 9: a fingerprint for all of a group; the second time the common one is on as well.
            Prefs.tlsFingerprint = theme == "dark" ? "edge" : nil
            panel.labEdit(odd.nodes[1].id, in: odd.id)
            say("edit: a group")
            await pause(2.4)
            if let pages = panel.presentedViewController as? UINavigationController, let editor = pages.topViewController as? FormViewController {
                gaps(editor)
                await fingerprint("safari", in: editor)
                await press(done: editor)
                print("FILM: kept «\(Prefs.ownFingerprints[.init(subscription: odd.id, server: odd.nodes[1].id)] ?? "-")»")
            }
            await pause(0.6)
            panel.labInspect(odd.nodes[1].id, in: odd.id)
            say("information: a group's fingerprint")
            await pause(2.2)
            panel.dismiss(animated: false)
            await pause(0.4)
            Prefs.tlsFingerprint = nil
            // The first server is gone.
            Prefs.chains[key(lost)] = ServerChains.Key(subscription: world.id, server: "gone")
            app.chainsChanged.fire()
            panel.labEdit(lost.id, in: remote.id)
            say("edit: the first one is gone")
            await pause(2.2)
            if let pages = panel.presentedViewController as? UINavigationController, let editor = pages.topViewController as? FormViewController { said(editor) }
            root.dismiss(animated: false)
            say("home: the chain")
            await pause(2.6)
            app.select(node: lost.id, in: remote.id)
            say("home: its first server is gone")
            await pause(2.6)
            print("FILM: in use «\(app.library.activeNode?.name ?? "-")», said «\(app.notice.value ?? "-")»")
            root.dismiss(animated: false)
            await pause(0.6)
        }
        // The same pages in Classic.
        speak("ru")
        Prefs.theme = "light"
        set("classic", for: "personal.appearance")
        let list = RulesViewController()
        let pages = UINavigationController(rootViewController: list)
        root.present(pages, animated: false)
        caption.show("classic: rules", from: CACurrentMediaTime())
        await pause(2)
        if let draft = ServerDraft(outbound: behind.outbound, name: behind.name) {
            pages.present(ServerEditorViewController.wrapped(draft, original: behind.outbound, title: L("Редактировать"), key: key(behind)) { _, _ in }, animated: false)
            caption.show("classic: edit", from: CACurrentMediaTime())
            await pause(3)
        }
        print("FILM: done")
        exit(0)
    }

    /// «Отпечаток»: what it says without a choice, its menu, and another one chosen.
    @MainActor
    private static func fingerprint(_ value: String, in page: FormViewController) async {
        guard let path = row(L("Отпечаток"), of: page), case let .picker(_, options, get, _) = page.sections[path.section].rows[path.row].bare else {
            return print("FILM: no fingerprint on «\(page.title ?? "")»")
        }
        func shown() -> String { options.first { $0.value == get() }?.title ?? "-" }
        print("FILM: fingerprint: «\(shown())» of \(options.map(\.title)); \(page.sections[path.section].footer ?? "-")")
        await menu(path, of: page)
        pick(value, at: path, of: page)
        print("FILM: fingerprint: «\(shown())»")
        await pause(1.6)
    }

    /// Chosen in a row's menu.
    private static func pick(_ value: String, at path: IndexPath, of page: FormViewController) {
        guard case let .picker(_, _, _, set) = page.sections[path.section].rows[path.row].bare else { return print("FILM: no choice at \(path)") }
        set(value)
        page.rebuild()
    }

    /// The same, and the page must stay where it is: where the row stands before and after.
    @MainActor
    private static func pick(_ value: String, at path: IndexPath, of page: FormViewController, staying: Bool) async {
        let table = page.tableView!
        func top() -> CGFloat { table.cellForRow(at: path).map { $0.convert($0.bounds, to: nil).minY } ?? .nan }
        // Drawn anew, the table would take these parts of the page for another height than they have. Only asked: a list drawn anew
        // here would learn them, and the choice below would be tried on a page that knows them already.
        var wrong: [String] = []
        func compare(_ name: String, _ taken: CGFloat, _ real: CGFloat) {
            if abs(taken - real) > 0.5 { wrong.append("\(name) \(Int(taken)) for \(Int(real))") }
        }
        for section in 0 ..< table.numberOfSections {
            compare("name \(section)", page.tableView(table, estimatedHeightForHeaderInSection: section), table.rectForHeader(inSection: section).height)
            compare("note \(section)", page.tableView(table, estimatedHeightForFooterInSection: section), table.rectForFooter(inSection: section).height)
            for row in 0 ..< table.numberOfRows(inSection: section) {
                let path = IndexPath(row: row, section: section)
                compare("row \(section).\(row)", page.tableView(table, estimatedHeightForRowAt: path), table.rectForRow(at: path).height)
            }
        }
        print("FILM: taken for another height: \(wrong.joined(separator: ", ")); at \(Int(table.contentOffset.y))")
        let before = top(), end = table.contentSize.height
        pick(value, at: path, of: page)
        await pause(0.2)
        print("FILM: \(value) chosen: the row stood at \(Int(before.isNaN ? -1 : before)), now at \(Int(top().isNaN ? -1 : top())); the page was \(Int(end)) pt, now \(Int(table.contentSize.height))")
    }

    /// Down the page as a finger goes: every row comes on the screen.
    @MainActor
    private static func through(_ page: UITableViewController) async {
        let table = page.tableView!
        var y = -table.adjustedContentInset.top
        while y < table.contentSize.height - table.bounds.height + table.adjustedContentInset.bottom {
            table.setContentOffset(CGPoint(x: 0, y: y), animated: false)
            table.layoutIfNeeded()
            await pause(0.05)
            y += 250
        }
        end(page)
        table.layoutIfNeeded()
        end(page)
    }

    private static func row(_ title: String, of page: FormViewController) -> IndexPath? {
        for (section, group) in page.sections.enumerated() {
            for (index, row) in group.rows.enumerated() {
                switch row.bare {
                case let .picker(name, _, _, _) where name == title: return IndexPath(row: index, section: section)
                case let .menu(name, _, _) where name == title: return IndexPath(row: index, section: section)
                default: continue
                }
            }
        }
        return nil
    }

    /// The names one inside the other, down to the one that is tapped.
    private static func choose(_ names: [String], in menu: UIMenu) -> Bool {
        for item in menu.children {
            if let inner = item as? UIMenu, let name = names.first, inner.title == name, choose(Array(names.dropFirst()), in: inner) { return true }
            if let action = item as? UIAction, names.count == 1, action.title == names[0] {
                action.performWithSender(nil, target: nil)
                return true
            }
        }
        return false
    }

    /// What a server's form says of its chain.
    private static func said(_ editor: FormViewController) {
        guard let section = editor.sections.first(where: { $0.header == ServerOwnForm.title }) else { return print("FILM: no chain on the page") }
        for row in section.rows {
            switch row.bare {
            case let .menu(title, value, _): print("FILM: chain: «\(title)» «\(value())»")
            case let .entry(title, note, value, warns, _): print("FILM: chain: «\(title)» «\(note)» «\(value)»\(warns ? ", orange" : "")")
            default: print("FILM: chain: another row")
            }
        }
        if let footer = section.footer { print("FILM: chain: \(footer.prefix(60))…") }
    }

    @MainActor
    private static func press(done page: UIViewController) async {
        guard let action = page.navigationItem.rightBarButtonItem?.primaryAction else { return print("FILM: no tick on \(type(of: page))") }
        action.performWithSender(nil, target: nil)
        await pause(1)
    }

    private static func press(_ title: String, in root: UIView) {
        var queue = [root]
        while !queue.isEmpty {
            let next = queue.removeFirst()
            if let button = next as? UIButton, button.configuration?.title == title { return button.sendActions(for: .touchUpInside) }
            queue += next.subviews
        }
        print("FILM: no «\(title)»")
    }

    /// The language the film was started with stands before the stored one.
    private static func speak(_ language: String) {
        set(language, for: "personal.language")
        Prefs.language = language
    }

    private static func set(_ value: String, for key: String) {
        let defaults = UserDefaults.standard
        var given = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
        given[key] = value
        defaults.removeVolatileDomain(forName: UserDefaults.argumentDomain)
        defaults.setVolatileDomain(given, forName: UserDefaults.argumentDomain)
    }

    private static func top(_ page: UITableViewController) {
        page.tableView.setContentOffset(CGPoint(x: 0, y: -page.tableView.adjustedContentInset.top), animated: false)
    }

    private static func end(_ page: UITableViewController) {
        let table = page.tableView!
        let bottom = table.contentSize.height - table.bounds.height + table.adjustedContentInset.bottom
        table.setContentOffset(CGPoint(x: 0, y: max(-table.adjustedContentInset.top, bottom)), animated: false)
    }

    /// How far a group's name stands over its card, and its note under it: the same on every page.
    private static func gaps(_ page: UITableViewController) {
        let table = page.tableView!
        func text(_ view: UIView?) -> CGRect? {
            guard let view, let label = Self.view(UILabel.self, in: view) else { return nil }
            return label.convert(label.textRect(forBounds: label.bounds, limitedToNumberOfLines: 0), to: table)
        }
        func round(_ value: CGFloat) -> String { String(format: "%.1f", Double(value)) }
        for section in 0..<table.numberOfSections where table.numberOfRows(inSection: section) > 0 {
            let rows = table.numberOfRows(inSection: section)
            let top = table.rectForRow(at: IndexPath(row: 0, section: section)).minY, end = table.rectForRow(at: IndexPath(row: rows - 1, section: section)).maxY
            let whole = table.rect(forSection: section)
            var line = "FILM: gaps \(page.title ?? "") \(section): over \(round(top - whole.minY)), under \(round(whole.maxY - end))"
            if let name = text(table.headerView(forSection: section)) { line += ", name \(round(name.height)) high \(round(top - name.maxY)) above" }
            if let note = text(table.footerView(forSection: section)) { line += ", note \(round(note.height)) high \(round(note.minY - end)) below" }
            print(line)
        }
    }

    /// The one plate behind a card whose rows are on the move, against those rows (`InnerLook.together`).
    private static func plate(_ page: UITableViewController) {
        guard let table = page.tableView as? FormTableView else { return print("FILM: no table of ours") }
        guard let card = table.card else { return print("FILM: no plate, cells \(table.cells.count)") }
        let rows = (0..<table.numberOfRows(inSection: card.section)).map { table.rectForRow(at: IndexPath(row: $0, section: card.section)) }
        let whole = rows.dropFirst().reduce(rows.first ?? .zero) { $0.union($1) }
        print("FILM: plate \(card.frame), rows \(whole), cells \(table.cells.count), moves by \(card.layer.animationKeys()?.count ?? 0)")
    }

    private static func nameField(in root: UIView) -> UITextField? {
        if let field = root as? UITextField { return field is FormAdder ? nil : field }
        return root.subviews.lazy.compactMap { nameField(in: $0) }.first
    }

    /// As a hand types in a list's own field, «Return» at the end.
    @MainActor
    private static func enter(_ text: String, in page: UITableViewController, slow: Bool = false) async {
        guard let field = FormAdder.first(in: page.tableView) else { return print("FILM: no field on \(type(of: page))") }
        field.becomeFirstResponder()
        await pause(1.2)
        field.text = text
        await pause(0.8)
        let window = field.window
        if slow { window?.layer.speed = 0.2 }
        _ = field.delegate?.textFieldShouldReturn?(field)
        plate(page)
        await pause(slow ? 3 : 1.6)
        window?.layer.speed = 1
        print("FILM: typed «\(text)»: left «\(field.text ?? "")», the keyboard \(field.isFirstResponder ? "stays" : "went")")
    }

    /// 5.0 beta 5: a rule's server the core refused, on the rules' pages.
    @MainActor
    private static func refusedServer(_ root: UIViewController, _ caption: LabFilmCaption) async {
        let before = (rules: Prefs.ruleGroups, theme: Prefs.theme)
        Prefs.killSwitch = true
        guard let subscription = App.shared.library.subscriptions.first(where: { $0.nodes.count > 1 }), let node = subscription.nodes.last else { return }
        let key = RuleGroup.ServerKey(subscription: subscription.id, server: node.id)
        let rule = RuleGroup(name: "Яндекс Карты", entries: ["yandex.ru"], target: .proxy, via: key)
        Prefs.ruleGroups = [rule]
        AppGroup.defaults.set(RuleServers.tag(key), forKey: SharedKey.refusedServers)
        for theme in ["dark", "light"] {
            Prefs.theme = theme
            caption.show("\(theme): refused server", from: CACurrentMediaTime())
            let pages = UINavigationController(rootViewController: RulesViewController())
            root.present(pages, animated: false)
            await pause(2)
            pages.pushViewController(RuleEditorViewController(rule.id), animated: false)
            await pause(2)
            root.dismiss(animated: false)
            await pause(0.8)
        }
        AppGroup.defaults.removeObject(forKey: SharedKey.refusedServers)
        Prefs.ruleGroups = before.rules
        Prefs.theme = before.theme
    }

    /// The owner (27.12): «until I lift the finger, the data does not refresh». Analytics stands, then its list goes up
    /// and down as under a finger: the main run loop is in the mode a finger puts it in. How often what is written
    /// there changed is printed, and how long the main thread was at it.
    @MainActor
    private static func analytics(_ root: UIViewController, _ caption: LabFilmCaption) async {
        guard let home = page("MinimalHomeViewController", in: root) as? MinimalHomeViewController,
              let shown = page("MinimalAnalyticsViewController", in: root)?.view, let list = view(HandoffScrollView.self, in: shown) else {
            return print("FILM: no analytics")
        }
        home.labShow(1)
        await pause(2)
        for held in [false, true] {
            let name = held ? "analytics: held" : "analytics: stands", time: TimeInterval = 6
            caption.show(name, from: CACurrentMediaTime())
            let end = CACurrentMediaTime() + time
            let reader = LabReader(shown, until: end), log = LabMotionLog(name)
            log.watch(until: end)
            if held {
                for turn in 0 ..< 4 {
                    DispatchQueue.main.asyncAfter(deadline: .now() + Double(turn) * time / 4) {
                        LabScroll.go(list, speed: turn % 2 == 0 ? 260 : -260, for: time / 4)
                    }
                }
                // Not from here: this is the main queue's own turn, and it has to go on meanwhile.
                RunLoop.main.perform(inModes: [.common]) {
                    while CACurrentMediaTime() < end { RunLoop.main.run(mode: .tracking, before: Date(timeIntervalSinceNow: 0.1)) }
                }
            }
            await pause(time + 1.5)
            print("FILM: \(name): written anew \(reader.changes.count) times in \(Int(time)) s: \(reader.changes.joined(separator: ", "))")
            withExtendedLifetime(log) {}
        }
        for line in App.shared.core.logs where line.text.contains("[lab] analytics") { print("FILM:", line.text) }
        home.labShow(0)
        await pause(1.5)
    }

    private static func page(_ name: String, in root: UIViewController) -> UIViewController? {
        if String(describing: type(of: root)) == name { return root }
        return root.children.lazy.compactMap { page(name, in: $0) }.first
    }

    /// What the app holds: all of it, as iOS counts it, and what of that is views and the like (not their pictures).
    private static func memory() -> String {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let size = Int(count)
        _ = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: size) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        var heap = malloc_statistics_t()
        malloc_zone_statistics(nil, &heap)
        return String(format: "%.1f MB, %.1f of them views and the like", Double(info.phys_footprint) / 1_048_576, Double(heap.size_in_use) / 1_048_576)
    }

    private static func pause(_ time: Double) async {
        try? await Task.sleep(nanoseconds: UInt64(time * 1_000_000_000))
    }

    private static func views<Kind: UIView>(_ kind: Kind.Type, in root: UIView) -> [Kind] {
        root.subviews.flatMap { part in (part as? Kind).map { [$0] + views(kind, in: part) } ?? views(kind, in: part) }
    }

    fileprivate static func view<Kind: UIView>(_ kind: Kind.Type, in root: UIView) -> Kind? {
        if let found = root as? Kind { return found }
        for next in root.subviews {
            if let found = view(kind, in: next) { return found }
        }
        return nil
    }
}

/// A finger that comes down somewhere on Home and goes up again.
private final class LabPress: UILongPressGestureRecognizer {
    var now = UIGestureRecognizer.State.possible
    override var state: UIGestureRecognizer.State {
        get { now }
        set { now = newValue }
    }

    override func location(in _: UIView?) -> CGPoint { CGPoint(x: 60, y: 200) }
}

/// PTLab 3.39: what iOS does to the panel's views, and to Home's under it, as the panel comes and goes: whether what
/// was drawn ahead is drawn once more, and who is told of another tint.
private final class LabProbe: UIView {
    private var colours = 0, tints = 0
    /// Each change of its traits, by what it was.
    private var changes: [String] = []

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        if traitCollection.hasDifferentColorAppearance(comparedTo: previous) { colours += 1 }
        func parts(_ traits: UITraitCollection?) -> Set<String> {
            Set((traits?.description.split(separator: ";").last ?? "").split(separator: ",").map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " >")) })
        }
        let old = parts(previous), new = parts(traitCollection)
        changes.append(old.subtracting(new).sorted().joined(separator: ", ") + " → " + new.subtracting(old).sorted().joined(separator: ", "))
    }

    private func clear() -> LabProbe {
        (colours, tints, changes) = (0, 0, [])
        return self
    }

    private var said: String { "tints \(tints), colours \(colours), traits \(changes.count)" + (changes.isEmpty ? "" : " (\(changes.joined(separator: " | ")))") }

    static func count(_ view: UIView) -> Int { view.subviews.reduce(1) { $0 + count($1) } }

    override func tintColorDidChange() {
        super.tintColorDidChange()
        tints += 1
    }

    private static func place(in view: UIView?) -> LabProbe? {
        guard let view else { return nil }
        if let probe = view.subviews.lazy.compactMap({ $0 as? LabProbe }).first { return probe.clear() }
        let probe = LabProbe()
        probe.isUserInteractionEnabled = false
        view.insertSubview(probe, at: 0)
        return probe.clear()
    }

    /// Of what the panel shows, of Home and of the page under that.
    private static func all(_ panel: MinimalServersViewController) -> [(String, LabProbe)] {
        let home = ServersPanel.shared.home
        return [("the panel's", panel.viewIfLoaded), ("Home's", home?.viewIfLoaded), ("the page's under it", home?.children.first?.viewIfLoaded)]
            .compactMap { name, view in place(in: view).map { (name, $0) } }
    }

    static func opening(_ panel: MinimalServersViewController, _ act: () -> Void) {
        let waited = panel.isViewLoaded, before = waited ? "\(words(panel.view)), \(panel.view.bounds.size)" : "not made"
        let probes = all(panel)
        let start = CACurrentMediaTime()
        act()
        let time = CACurrentMediaTime() - start
        print("PROBE: opens\(waited ? "" : " unprepared") in \(String(format: "%.0f", time * 1000)) ms; it was: \(before)")
        if waited { print("PROBE: it is made of: \(kinds(panel.view))") }
        say("opened", probes)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) {
            print("PROBE: open: \(words(panel.view)), \(panel.view.bounds.size)")
        }
    }

    static func closing(_ panel: MinimalServersViewController, _ act: () -> Void) {
        let probes = all(panel)
        let start = CACurrentMediaTime()
        act()
        print("PROBE: closes in \(String(format: "%.0f", (CACurrentMediaTime() - start) * 1000)) ms, \(words(panel.view))")
        say("closed", probes)
    }

    private static func say(_ what: String, _ probes: [(String, LabProbe)]) {
        for time in [0.1, 0.35, 0.75] {
            DispatchQueue.main.asyncAfter(deadline: .now() + time) {
                print("PROBE: \(what) \(time) s ago;", probes.map { "\($0.0) \($0.1.said)" }.joined(separator: "; "))
            }
        }
    }

    /// What it is made of, most of all.
    private static func kinds(_ root: UIView) -> String {
        var count: [String: Int] = [:]
        func look(_ view: UIView) {
            count[String(describing: type(of: view)), default: 0] += 1
            view.subviews.forEach(look)
        }
        look(root)
        return count.sorted { $0.value > $1.value }.prefix(16).map { "\($0.key) \($0.value)" }.joined(separator: ", ")
    }

    private static func words(_ root: UIView?) -> String {
        guard let root else { return "nothing" }
        var views = 0, images = 0, labels = 0, undrawn = 0, scales = Set<CGFloat>()
        func look(_ view: UIView, _ shown: Bool) {
            views += 1
            let shown = shown && !view.isHidden
            if view is UIImageView { images += 1 }
            if shown, let label = view as? UILabel, label.text?.isEmpty == false, label.bounds.width > 0 {
                labels += 1
                if label.layer.needsDisplay() { undrawn += 1 }
                scales.insert(label.layer.contentsScale)
            }
            for next in view.subviews { look(next, shown) }
        }
        look(root, true)
        let traits = root.traitCollection
        return "\(views) views, \(images) images, \(labels) labels, \(undrawn) of them undrawn, scales \(scales.sorted()), style \(traits.userInterfaceStyle.rawValue), level \(traits.userInterfaceLevel.rawValue)"
    }
}

/// Reads what is written on a page twenty times a second, whatever the main run loop is busy with: when it changed, and
/// how many of its labels did.
private final class LabReader {
    private weak var page: UIView?
    private let start = CACurrentMediaTime()
    private var last: [String]
    private(set) var changes: [String] = []

    init(_ page: UIView, until end: CFTimeInterval) {
        self.page = page
        last = Self.labels(page)
        let timer = Timer(timeInterval: 0.05, repeats: true) { [weak self] timer in
            guard let self, CACurrentMediaTime() < end else { return timer.invalidate() }
            self.read()
        }
        RunLoop.main.add(timer, forMode: .common)
    }

    private static func labels(_ root: UIView) -> [String] {
        if let text = (root as? UILabel)?.text { return [text] }
        return root.subviews.flatMap { labels($0) }
    }

    private func read() {
        guard let page else { return }
        let now = Self.labels(page)
        defer { last = now }
        guard now != last else { return }
        let count = now.count == last.count ? zip(now, last).filter { $0 != $1 }.count : now.count
        changes.append(String(format: "%.2f s: %d", CACurrentMediaTime() - start, count))
    }
}

/// Takes a list along as a flick does, so many points a second.
private final class LabScroll: NSObject {
    private weak var list: UIScrollView?
    private let speed: CGFloat, end: CFTimeInterval

    static func go(_ list: UIScrollView, speed: CGFloat, for time: CFTimeInterval) {
        let scroll = LabScroll(list, speed: speed, end: CACurrentMediaTime() + time)
        let link = CADisplayLink(target: scroll, selector: #selector(tick(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        (list as? ServerListView)?.labScrolls = true
        (list as? HandoffScrollView)?.labScrolls = true
    }

    private init(_ list: UIScrollView, speed: CGFloat, end: CFTimeInterval) {
        self.list = list
        self.speed = speed
        self.end = end
    }

    @objc private func tick(_ link: CADisplayLink) {
        guard let list, link.targetTimestamp < end else {
            (list as? ServerListView)?.labScrolls = false
            (list as? HandoffScrollView)?.labScrolls = false
            link.invalidate()
            return
        }
        let step = min(1 / 30, link.targetTimestamp - link.timestamp)
        let bottom = list.contentSize.height + list.adjustedContentInset.bottom - list.bounds.height
        list.contentOffset.y = max(-list.adjustedContentInset.top, min(bottom, list.contentOffset.y + speed * step))
    }
}

/// A page moved to and fro, as by a finger that rests on it.
private final class LabSway: NSObject {
    private weak var list: UIScrollView?
    private var link: CADisplayLink?
    private let start = CACurrentMediaTime(), rest: CGFloat

    init(_ list: UIScrollView) {
        self.list = list
        rest = list.contentOffset.y
        super.init()
        let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    @objc private func tick(_ link: CADisplayLink) {
        list?.contentOffset.y = rest + 90 * CGFloat(1 - cos((link.targetTimestamp - start) * 3)) / 2
    }

    func stop() {
        link?.invalidate()
        link = nil
        list?.contentOffset.y = rest
    }
}

/// What is filmed and how long after the connection, in the picture itself: a recording has no clock of its own.
private final class LabFilmCaption: NSObject {
    private let label = UILabel()
    private weak var window: UIWindow?
    private var name = ""
    private var start: CFTimeInterval = 0

    init(in window: UIWindow) {
        self.window = window
        super.init()
        label.font = .monospacedDigitSystemFont(ofSize: 15, weight: .bold)
        label.textColor = .white
        label.backgroundColor = .black
        label.layer.zPosition = 1000
        label.frame = CGRect(x: 8, y: window.safeAreaInsets.top, width: 230, height: 22)
        window.addSubview(label)
        let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
    }

    func show(_ name: String, from start: CFTimeInterval) {
        self.name = name
        self.start = start
    }

    @objc private func tick(_ link: CADisplayLink) {
        window?.bringSubviewToFront(label)
        label.text = " \(name)  \(String(format: "%+.3f", link.targetTimestamp - start))"
    }
}
