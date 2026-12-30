#if !LAB
import Foundation
import Network
import TunnelCore
import UIKit

/// 5.0 beta 8: the network the iPhone is on, whether the VPN is on or off: a Wi-Fi by its name when that is needed and can
/// be read (`CurrentWiFi`), or cellular. PTLab has its own (`Lab/Mock`), where the flask changes it.
final class NetworkWatch {
    /// As seen last; nil: not known yet.
    private(set) var network: NetworkPlan.Network?
    /// Whether that is so now: off the screen the app stands still, and is told nothing.
    private(set) var isCurrent = false
    /// The Wi-Fi's name was asked for.
    private(set) var hasAsked = false
    /// It has looked: it is another network, or the same one for certain.
    let looked = Signal()
    /// Whether anyone goes by the names: they are not read otherwise.
    var needsName: () -> Bool = { false }

    private let wifi = NWPathMonitor(requiredInterfaceType: .wifi)
    private let cellular = NWPathMonitor(requiredInterfaceType: .cellular)
    private var has = (wifi: false, cellular: false)
    private var away = false
    private var looking: DispatchWorkItem?
    private var generation = 0

    init() {
        wifi.pathUpdateHandler = { [weak self] path in
            guard let self else { return }
            self.has.wifi = path.status == .satisfied
            self.look(after: Self.settling)
        }
        cellular.pathUpdateHandler = { [weak self] path in
            guard let self else { return }
            self.has.cellular = path.status == .satisfied
            self.look(after: Self.settling)
        }
        for monitor in [wifi, cellular] { monitor.start(queue: .main) }
        let center = NotificationCenter.default
        center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
            self?.away = true
            self?.isCurrent = false
        }
        center.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { [weak self] _ in
            self?.away = false
            self?.look(after: Self.settling)
        }
    }

    deinit {
        wifi.cancel()
        cellular.cancel()
    }

    /// Networks come and go in steps: Wi-Fi joins while cellular is still there.
    private static let settling: TimeInterval = 0.6

    /// Once more: a name is needed now, say.
    func look(after wait: TimeInterval = 0) {
        looking?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.lookNow() }
        looking = work
        DispatchQueue.main.asyncAfter(deadline: .now() + wait, execute: work)
    }

    private func lookNow() {
        generation += 1
        guard needsName() else { return found(kind) }
        let generation = generation
        CurrentWiFi.fetch { [weak self] name, onWiFi in
            // Between two networks the monitors tell once more in a moment.
            guard let self, generation == self.generation, name != nil || onWiFi == self.has.wifi else { return }
            // With the kill switch on the app may be told of no interface at all: a name is enough.
            self.found(name.map { .wifi($0) } ?? self.kind, asked: true)
        }
    }

    private var kind: NetworkPlan.Network { has.wifi ? .wifi(nil) : has.cellular ? .cellular : .other }

    private func found(_ network: NetworkPlan.Network, asked: Bool = false) {
        guard !away else { return }
        self.network = network
        hasAsked = asked
        isCurrent = true
        looked.fire()
    }
}
#endif
