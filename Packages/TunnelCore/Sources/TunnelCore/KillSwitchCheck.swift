import Foundation

/// 5.0 beta 5 (the owner): the kill switch put to the test — what the app's attempts to leave past the tunnel come to. iOS says
/// nothing of a connection it holds back, and one that does not come about proves little by itself: it counts only while
/// the internet does answer through the VPN.
public enum KillSwitchCheck {
    public enum Outcome: Equatable, Sendable {
        /// Connected by the phone's own address: past the VPN.
        case passed
        /// Not connected, or connected by the tunnel after all.
        case held
    }

    public enum Verdict: Equatable, Sendable {
        case holds
        case leaks
        /// No attempt was made, or nothing answers through the VPN either.
        case unclear
    }

    /// Asked for by address, over TCP: a handshake and nothing in it.
    public static let targets: [(host: String, port: Int)] = [("1.1.1.1", 443), ("8.8.8.8", 443)]

    /// The tunnel takes any connection at once, whether or not its server gets through; its own address gives it away.
    public static func outcome(connectedFrom address: String?) -> Outcome {
        guard let address, !address.isEmpty else { return .held }
        let host = address.split(separator: "%").first.map(String.init)?.lowercased() ?? address
        return ["172.19.0.1", "172.19.0.2", "fdfe:dcba:9876::1", "127.0.0.1", "::1"].contains(host) ? .held : .passed
    }

    public static func verdict(_ outcomes: [Outcome], vpnAnswers: Bool) -> Verdict {
        if outcomes.contains(.passed) { return .leaks }
        return outcomes.isEmpty || !vpnAnswers ? .unclear : .holds
    }
}
