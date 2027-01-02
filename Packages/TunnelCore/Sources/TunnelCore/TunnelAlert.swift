import Foundation

/// 5.0: what the extension tells the owner by a notification, as the app may be closed. It has no translations of its own:
/// both languages are here, and the app leaves word which one is its own (`SharedKey.russian`).
public enum TunnelAlert: String, CaseIterable, Sendable {
    /// The core did not start again, twice: the VPN is on and carries nothing. It is not turned off by itself: without the
    /// kill switch everything would go past it.
    case coreDown
    /// Nothing loaded on this network, neither its own server nor the usual one: the VPN has gone off.
    case networkFailed

    public func title(russian: Bool) -> String {
        switch self {
        case .coreDown: return russian ? "VPN включён, но не работает" : "The VPN is on but not working"
        case .networkFailed: return russian ? "VPN выключился" : "The VPN has turned off"
        }
    }

    public func body(russian: Bool) -> String {
        switch self {
        case .coreDown:
            return russian ? "Ядро не запустилось заново, интернета через VPN нет. Выключите и снова включите VPN."
                : "The core did not start again, and nothing goes through the VPN. Turn the VPN off and on again."
        case .networkFailed:
            return russian ? "После смены сети не загрузился ни один сервер. Откройте приложение и подключитесь снова."
                : "No server could be loaded after the network changed. Open the app and connect again."
        }
    }
}
