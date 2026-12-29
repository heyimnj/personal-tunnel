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
    let network = Observable<NetworkPlan.Network?>(nil)

    init() { LabNetwork.network.observe(self) { [weak self] in self?.network.set($0) } }
}

/// Same surface as the app's (App/Sources/Core/CurrentWiFi.swift).
enum CurrentWiFi {
    static func fetch(_ done: @escaping (_ ssid: String?, _ onWiFi: Bool) -> Void) {
        DispatchQueue.main.async {
            if case let .wifi(name) = LabNetwork.now.network { done(name, true) } else { done(nil, false) }
        }
    }
}
