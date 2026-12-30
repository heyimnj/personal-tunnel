import Foundation
import TunnelCore

/// PTLab: the network the iPhone is on is the one picked in the flask.
enum LabNetwork: String, CaseIterable {
    case home, cafe, cellular

    static let network = Observable<NetworkPlan.Network?>(now.network)

    static var now: LabNetwork {
        get { UserDefaults.standard.string(forKey: "lab.network").flatMap(LabNetwork.init(rawValue:)) ?? .home }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: "lab.network")
            network.set(newValue.network)
        }
    }

    /// The app is told nothing of it, as when it is closed: the VPN goes from one network to another by itself.
    static let isUnseen = Observable(false)

    var network: NetworkPlan.Network {
        switch self {
        case .home: return .wifi("Home Wi-Fi")
        case .cafe: return .wifi("Cafe Wi-Fi")
        case .cellular: return .cellular
        }
    }

    var title: String {
        switch self {
        case .home: return "Home Wi-Fi"
        case .cafe: return "Cafe Wi-Fi"
        case .cellular: return "Сотовая связь"
        }
    }
}

/// Same surface as the app's (App/Sources/Core/NetworkWatch.swift).
final class NetworkWatch {
    private(set) var network: NetworkPlan.Network?
    private(set) var isCurrent = false
    private(set) var hasAsked = false
    let looked = Signal()
    var needsName: () -> Bool = { false }
    private var looking: DispatchWorkItem?

    init() {
        LabNetwork.network.observe(self) { [weak self] _ in if !LabNetwork.isUnseen.value { self?.look(after: 0.6) } }
        LabNetwork.isUnseen.observe(self, fireNow: false) { [weak self] unseen in
            if unseen { self?.isCurrent = false } else { self?.look() }
        }
    }

    func look(after wait: TimeInterval = 0) {
        looking?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.network = LabNetwork.now.network
            self.hasAsked = false
            if case .wifi? = self.network {
                self.hasAsked = self.needsName()
                if !self.hasAsked { self.network = .wifi(nil) }
            }
            self.isCurrent = true
            self.looked.fire()
        }
        looking = work
        DispatchQueue.main.asyncAfter(deadline: .now() + wait, execute: work)
    }
}

/// Same surface as the app's (App/Sources/Core/CurrentWiFi.swift).
enum CurrentWiFi {
    static func fetch(_ done: @escaping (_ ssid: String?, _ onWiFi: Bool) -> Void) {
        DispatchQueue.main.async {
            if case let .wifi(name) = LabNetwork.now.network { done(name, true) } else { done(nil, false) }
        }
    }
}
