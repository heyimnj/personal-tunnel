import TunnelCore
import UIKit

/// PTLab 3.37 (the owner: «check it, by a simulation or whatever way»): the subscription's outline filmed by itself.
/// `lab.yml` with «film» starts PTLab with `-film` in the iOS Simulator of the build machine and records its
/// screen: it connects, and opens and closes subscriptions at set moments of the accent's way round. No phone is
/// needed to see whether that runs on. Started in any other way PTLab does none of this.
enum LabFilm {
    static var isWanted: Bool { ProcessInfo.processInfo.arguments.contains("-film") }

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
        guard isWanted else { return }
        Task { @MainActor in await run(window) }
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
        let panel = MinimalServersViewController.wrapped()
        window.rootViewController?.present(panel, animated: false)
        await pause(2)
        guard let list = view(ServerListView.self, in: panel.view) else {
            print("FILM: no list")
            exit(1)
        }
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
        for line in App.shared.core.logs where line.text.contains("[lab]") { print("FILM:", line.text) }
        print("FILM: done")
        exit(0)
    }

    private static func pause(_ time: Double) async {
        try? await Task.sleep(nanoseconds: UInt64(time * 1_000_000_000))
    }

    private static func view<Kind: UIView>(_ kind: Kind.Type, in root: UIView) -> Kind? {
        if let found = root as? Kind { return found }
        for next in root.subviews {
            if let found = view(kind, in: next) { return found }
        }
        return nil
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
