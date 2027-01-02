import Foundation

/// 5.0: what the extension leaves for the app to say once it is opened (`SharedKey.alert`). The owner, 02.01: words in the app,
/// no notifications of iOS.
public enum TunnelAlert: String, Sendable {
    /// The core did not start again, twice: the VPN is on and carries nothing. It is not turned off by itself: without the
    /// kill switch everything would go past it.
    case coreDown
    /// Nothing loaded on this network, neither its own server nor the usual one: the VPN has gone off.
    case networkFailed
}
