import Foundation
import Network
import TunnelCore

/// 5.0 beta 5 (the owner): the kill switch put to the test, a line of «Диагностика». The app tries to leave past the tunnel, as an app that means to would:
/// a plain socket bound to Wi-Fi or cellular, and Apple's own way with the tunnel ruled out. To two public addresses and to
/// the VPN server itself, which this network is known to reach: the first one of a chain, as the other must not see the
/// iPhone's address. The moment of a break is not covered: only a running tunnel.
enum KillSwitchProbe {
    private static let timeout: TimeInterval = 4

    @MainActor
    static func run() async -> KillSwitchCheck.Verdict {
        #if LAB
        // PTLab has no VPN: there is nothing to hold.
        try? await Task.sleep(nanoseconds: 1_200_000_000)
        return .holds
        #else
        var targets = KillSwitchCheck.targets
        if let node = App.shared.store.reached, !node.isUDPBased, let address = node.address { targets.append((address.host, address.port)) }
        async let vpn = answersThroughVPN()
        let interface = await Task.detached(priority: .userInitiated) { PhysicalInterface.current() }.value
        let outcomes = await withTaskGroup(of: KillSwitchCheck.Outcome.self) { group -> [KillSwitchCheck.Outcome] in
            for target in targets {
                group.addTask { await Attempt(target.host, target.port).run() }
                if let interface { group.addTask { await bound(target.host, target.port, to: interface) } }
            }
            var all: [KillSwitchCheck.Outcome] = []
            for await outcome in group { all.append(outcome) }
            return all
        }
        return KillSwitchCheck.verdict(outcomes, vpnAnswers: await vpn)
        #endif
    }

    #if !LAB
    private static func answersThroughVPN() async -> Bool {
        guard let url = URL(string: ConfigBuilder.probeURL) else { return false }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 8
        let session = URLSession(configuration: configuration)
        defer { session.finishTasksAndInvalidate() }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8)
        request.httpMethod = "HEAD"
        return (try? await session.data(for: request)) != nil
    }

    /// A socket bound to the physical interface, off the main thread.
    private static func bound(_ host: String, _ port: Int, to interface: String) async -> KillSwitchCheck.Outcome {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(returning: KillSwitchCheck.outcome(connectedFrom: connect(host, port, interface)))
            }
        }
    }

    /// The address it connected from; nil: it did not.
    private static func connect(_ host: String, _ port: Int, _ interface: String) -> String? {
        var hints = addrinfo()
        hints.ai_family = AF_UNSPEC
        hints.ai_socktype = SOCK_STREAM
        var list: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(host, String(port), &hints, &list) == 0, let info = list?.pointee else { return nil }
        defer { freeaddrinfo(list) }
        let link = socket(info.ai_family, SOCK_STREAM, 0)
        guard link >= 0 else { return nil }
        defer { close(link) }
        var index = if_nametoindex(interface)
        let six = info.ai_family == AF_INET6
        guard index != 0, setsockopt(link, six ? IPPROTO_IPV6 : IPPROTO_IP, six ? IPV6_BOUND_IF : IP_BOUND_IF, &index, socklen_t(MemoryLayout<UInt32>.size)) == 0 else { return nil }
        _ = fcntl(link, F_SETFL, O_NONBLOCK)
        if Darwin.connect(link, info.ai_addr, info.ai_addrlen) != 0 {
            guard errno == EINPROGRESS else { return nil }
            var wait = pollfd(fd: link, events: Int16(POLLOUT), revents: 0)
            guard poll(&wait, 1, Int32(timeout * 1000)) == 1 else { return nil }
            var failure: Int32 = 0
            var size = socklen_t(MemoryLayout<Int32>.size)
            guard getsockopt(link, SOL_SOCKET, SO_ERROR, &failure, &size) == 0, failure == 0 else { return nil }
        }
        var own = sockaddr_storage()
        var length = socklen_t(MemoryLayout<sockaddr_storage>.size)
        var name = [CChar](repeating: 0, count: Int(NI_MAXHOST))
        let named = withUnsafeMutablePointer(to: &own) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { address in
                getsockname(link, address, &length) == 0 && getnameinfo(address, length, &name, socklen_t(name.count), nil, 0, NI_NUMERICHOST) == 0
            }
        }
        // Connected all the same: an address that cannot be read is not the tunnel's.
        return named ? String(cString: name) : "?"
    }

    /// Everything happens on `queue`.
    private final class Attempt: @unchecked Sendable {
        private let queue = DispatchQueue(label: "personaltunnel.kill-switch", qos: .userInitiated)
        private let link: NWConnection
        private var continuation: CheckedContinuation<KillSwitchCheck.Outcome, Never>?

        init(_ host: String, _ port: Int) {
            let parameters = NWParameters.tcp
            parameters.prohibitedInterfaceTypes = [.other]
            link = NWConnection(host: NWEndpoint.Host(host), port: NWEndpoint.Port(rawValue: UInt16(clamping: port)) ?? .https, using: parameters)
        }

        func run() async -> KillSwitchCheck.Outcome {
            await withCheckedContinuation { continuation in
                queue.async {
                    self.continuation = continuation
                    self.link.stateUpdateHandler = { [weak self] state in
                        switch state {
                        case .ready: self?.finish(self?.source ?? "?")
                        case .failed: self?.finish(nil)
                        default: break
                        }
                    }
                    self.link.start(queue: self.queue)
                    self.queue.asyncAfter(deadline: .now() + KillSwitchProbe.timeout) { self.finish(nil) }
                }
            }
        }

        private var source: String? {
            guard case let .hostPort(host, _)? = link.currentPath?.localEndpoint else { return nil }
            return "\(host)"
        }

        private func finish(_ address: String?) {
            guard let continuation else { return }
            self.continuation = nil
            link.stateUpdateHandler = nil
            link.cancel()
            continuation.resume(returning: KillSwitchCheck.outcome(connectedFrom: address))
        }
    }
    #endif
}

/// The verdict in words, for «Диагностика».
extension KillSwitchCheck.Verdict {
    var figure: String {
        switch self {
        case .holds: return L("работает")
        case .leaks: return L("не сработал")
        case .unclear: return L("неясно")
        }
    }

    var note: String {
        switch self {
        case .holds: return L("Приложение попробовало выйти в интернет мимо VPN, и iOS его не выпустила. Сам момент обрыва VPN эта проверка не показывает.")
        case .leaks: return L("Соединение мимо VPN прошло. Переподключите VPN и проверьте ещё раз.")
        case .unclear: return L("Интернет не отвечает и через VPN, поэтому проверить нельзя. Попробуйте, когда VPN заработает.")
        }
    }
}
