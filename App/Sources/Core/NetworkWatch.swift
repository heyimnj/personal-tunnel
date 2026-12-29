#if !LAB
import Foundation
import Network
import TunnelCore

/// 5.0 beta 8: the network the iPhone is on, whether the VPN is on or off: a Wi-Fi by its name when that can be read
/// (`CurrentWiFi`), or cellular. PTLab has its own (`Lab/Mock`), where the flask changes it.
final class NetworkWatch {
    /// nil: not known yet.
    let network = Observable<NetworkPlan.Network?>(nil)

    private let wifi = NWPathMonitor(requiredInterfaceType: .wifi)
    private let cellular = NWPathMonitor(requiredInterfaceType: .cellular)
    private var has = (wifi: false, cellular: false)
    private var look: DispatchWorkItem?

    init() {
        wifi.pathUpdateHandler = { [weak self] path in
            guard let self else { return }
            self.has.wifi = path.status == .satisfied
            self.lookSoon()
        }
        cellular.pathUpdateHandler = { [weak self] path in
            guard let self else { return }
            self.has.cellular = path.status == .satisfied
            self.lookSoon()
        }
        for monitor in [wifi, cellular] { monitor.start(queue: .main) }
    }

    deinit {
        wifi.cancel()
        cellular.cancel()
    }

    /// Networks come and go in steps: Wi-Fi joins while cellular is still there.
    private func lookSoon() {
        look?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.lookNow() }
        look = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: work)
    }

    private func lookNow() {
        guard has.wifi else {
            network.set(has.cellular ? .cellular : .other)
            return
        }
        CurrentWiFi.fetch { [weak self] name, onWiFi in
            guard let self, onWiFi, self.has.wifi else { return }
            self.network.set(.wifi(name))
        }
    }
}
#endif
