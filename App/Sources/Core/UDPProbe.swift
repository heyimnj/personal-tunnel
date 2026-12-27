import Foundation
import Network
import TunnelCore

/// 5.0 beta 2 (Claude's voice mode did not answer): whether UDP goes out and comes back by the
/// route the device's traffic takes (the tunnel, while it runs). A server may pass TCP alone,
/// and then calls and voice modes stay silent while every site opens. Two public servers that
/// calls start with are asked at once, one of them over IPv4 alone (the tunnel has an IPv6
/// address, its server may have none); the first answer counts.
enum UDPProbe {
    private static let servers: [(host: String, port: UInt16, version: NWProtocolIP.Options.Version)] = [
        ("stun.cloudflare.com", 3478, .v4), ("stun.l.google.com", 19302, .any),
    ]

    struct Answer {
        let milliseconds: Int
        /// The address UDP leaves by, as the server saw it.
        let address: String?
    }

    /// The first answer; nil: none came in five seconds, or called off.
    static func run() async -> Answer? {
        let race = Race()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                race.queue.async { race.start(servers, continuation) }
            }
        } onCancel: {
            race.queue.async { race.finish(nil) }
        }
    }

    /// Everything happens on `queue`.
    private final class Race: @unchecked Sendable {
        let queue = DispatchQueue(label: "personaltunnel.udp-probe", qos: .userInitiated)
        private var links: [NWConnection] = []
        private var continuation: CheckedContinuation<Answer?, Never>?
        private var over = false

        func start(_ servers: [(host: String, port: UInt16, version: NWProtocolIP.Options.Version)], _ continuation: CheckedContinuation<Answer?, Never>) {
            guard !over else { continuation.resume(returning: nil); return }
            self.continuation = continuation
            for server in servers {
                guard let port = NWEndpoint.Port(rawValue: server.port) else { continue }
                let parameters = NWParameters.udp
                (parameters.defaultProtocolStack.internetProtocol as? NWProtocolIP.Options)?.version = server.version
                let link = NWConnection(host: NWEndpoint.Host(server.host), port: port, using: parameters)
                links.append(link)
                link.stateUpdateHandler = { [weak self, weak link] state in
                    guard case .ready = state, let self, let link else { return }
                    self.ask(link)
                }
                link.start(queue: queue)
            }
            queue.asyncAfter(deadline: .now() + 5) { self.finish(nil) }
        }

        private func ask(_ link: NWConnection) {
            let transaction = (0 ..< 12).map { _ in UInt8.random(in: .min ... .max) }
            let asked = DispatchTime.now().uptimeNanoseconds
            listen(link, transaction, asked)
            // A datagram may be lost on the way: asked again, as calls do.
            for delay in [0, 0.5, 1.5, 3] {
                queue.asyncAfter(deadline: .now() + delay) { [weak self] in
                    guard self?.over == false else { return }
                    link.send(content: STUN.request(transaction: transaction), completion: .idempotent)
                }
            }
        }

        private func listen(_ link: NWConnection, _ transaction: [UInt8], _ asked: UInt64) {
            link.receiveMessage { [weak self] data, _, _, error in
                guard let self, !self.over else { return }
                if let data, STUN.answers(data, transaction: transaction) {
                    self.finish(Answer(milliseconds: Int((DispatchTime.now().uptimeNanoseconds - asked) / 1_000_000), address: STUN.mapped(data)))
                } else if error == nil {
                    self.listen(link, transaction, asked)
                }
            }
        }

        func finish(_ answer: Answer?) {
            guard !over else { return }
            over = true
            for link in links { link.cancel() }
            links = []
            continuation?.resume(returning: answer)
            continuation = nil
        }
    }
}
