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
        let name: String, subscription: String
        var opened = false
        var taps: [Double] = []
    }

    private static let takes: [Take] = {
        let short = "Лаборатория · Мир", long = "Лаборатория · 100 серверов"
        return [
            Take(name: "closed", subscription: short),
            Take(name: "opened", subscription: short, opened: true),
            Take(name: "opens .10", subscription: short, taps: [0.10]),
            Take(name: "opens .40", subscription: short, taps: [0.40]),
            Take(name: "opens .80", subscription: short, taps: [0.80]),
            Take(name: "closes .30", subscription: short, opened: true, taps: [0.30]),
            Take(name: "closes .60", subscription: short, opened: true, taps: [0.60]),
            Take(name: "closes 1.1", subscription: short, opened: true, taps: [1.10]),
            Take(name: "to and fro", subscription: short, taps: [0.25, 0.55, 0.85, 1.15]),
            Take(name: "while it opens", subscription: short, taps: [-0.15]),
            Take(name: "while it closes", subscription: short, opened: true, taps: [-0.15]),
            Take(name: "long", subscription: long, opened: true),
            Take(name: "long, closes .50", subscription: long, opened: true, taps: [0.50]),
            Take(name: "long, opens .30", subscription: long, taps: [0.30]),
        ]
    }()

    static func start(in window: UIWindow) {
        guard isWanted else { return }
        Task { @MainActor in await run(window) }
    }

    /// From the start to the pretend connection.
    private static let lead: TimeInterval = 0.6

    @MainActor
    private static func run(_ window: UIWindow) async {
        await pause(2.5)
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
            guard let subscription = App.shared.library.subscriptions.first(where: { $0.name == take.subscription }) else { continue }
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
        if let subscription = App.shared.library.subscriptions.first(where: { $0.name == takes[0].subscription }), let node = subscription.nodes.first {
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
