import Foundation
import Network
import TunnelCore

/// 5.0 beta 4 (Claude's voice mode: its server, in Google's cloud, never answered through the VPN's): the country Cloudflare
/// and Google take the VPN server to be in (`ServerPlace`). Asked by the route the app's traffic takes: the tunnel.
enum ServerPlaceCheck {
    struct Result {
        /// By Cloudflare's map, else by Google's.
        var country: String?
        /// By Google's.
        var google: String?
        /// The address sites see.
        var address: String?
    }

    static func run() async -> Result {
        async let page = load("https://speed.cloudflare.com/cdn-cgi/trace")
        async let script = load("https://www.youtube.com/sw.js_data")
        let trace = await page.flatMap { ServerPlace.trace(String(decoding: $0, as: UTF8.self)) }
        let google = await script.flatMap(ServerPlace.google)
        return Result(country: trace?.country ?? google, google: google, address: trace?.address)
    }

    private static func load(_ link: String) async -> Data? {
        guard let url = URL(string: link) else { return nil }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.timeoutIntervalForRequest = 8
        configuration.httpShouldSetCookies = false
        let session = URLSession(configuration: configuration)
        defer { session.finishTasksAndInvalidate() }
        guard let (data, response) = try? await session.data(from: url), (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return data
    }
}

/// 5.0 beta 4: whether the server of a call that got no answer is there at all: TLS is begun on its port 443. It does not
/// have to come to anything: a refusal is an answer, only silence is not.
enum CallServerCheck {
    /// Milliseconds to any answer; nil: none in six seconds, or called off.
    static func answer(_ host: String) async -> Int? {
        let attempt = Attempt(host)
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                attempt.queue.async { attempt.start(continuation) }
            }
        } onCancel: {
            attempt.queue.async { attempt.finish(answered: false) }
        }
    }

    /// Everything happens on `queue`.
    private final class Attempt: @unchecked Sendable {
        let queue = DispatchQueue(label: "personaltunnel.call-server", qos: .userInitiated)
        private let link: NWConnection
        private var asked: UInt64 = 0
        private var continuation: CheckedContinuation<Int?, Never>?
        private var over = false

        init(_ host: String) { link = NWConnection(host: NWEndpoint.Host(host), port: 443, using: .tls) }

        func start(_ continuation: CheckedContinuation<Int?, Never>) {
            guard !over else { continuation.resume(returning: nil); return }
            self.continuation = continuation
            asked = DispatchTime.now().uptimeNanoseconds
            link.stateUpdateHandler = { [weak self] state in
                switch state {
                case .ready, .failed, .waiting: self?.finish(answered: true)
                default: break
                }
            }
            link.start(queue: queue)
            queue.asyncAfter(deadline: .now() + 6) { self.finish(answered: false) }
        }

        func finish(answered: Bool) {
            guard !over else { return }
            over = true
            link.cancel()
            continuation?.resume(returning: answered ? Int((DispatchTime.now().uptimeNanoseconds - asked) / 1_000_000) : nil)
            continuation = nil
        }
    }
}
