import Foundation
import TunnelCore

/// 3.8 beta 6 (the owner): «Проверка утечек» in «Диагностика», on demand only.
/// DNS: names made up for the test are looked up through the system (the tunnel's
/// DNS while it runs); bash.ws tells which resolvers asked and from where. 5.0 beta 2
/// (the owner: «A TLS error caused the secure connection to fail»): bash.ws was in order,
/// the VPN's server did not reach it — then mullvad.net is asked the same.
/// IPv6: the device's IPv6 address as a site sees it, its country and network beside
/// the VPN's (the address the DNS test came from). Asked of an address, not of a name: inside
/// the VPN names have no IPv6 address (5.0 beta 2, `ConfigBuilder.refusingIPv6`), and a name
/// would hide what goes past it.
enum LeakTest {
    struct IPv6Result {
        /// Nil: no IPv6 reached the site — nothing to leak.
        let address: String?
        let country: String
        let network: String
    }

    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.timeoutIntervalForRequest = 8
        return URLSession(configuration: configuration)
    }()

    static func dns() async throws -> DNSLeakReport {
        if let report = try? await bash(), !report.resolvers.isEmpty { return report }
        try Task.checkCancellation()
        if let report = try? await mullvad(), !report.resolvers.isEmpty { return report }
        // Neither the system's words nor its red: a silent service says nothing about a leak.
        throw ImportError(L("Сервис проверки не ответил."))
    }

    /// A name made up for the test is asked for over HTTPS: who looked it up comes in the answer.
    static func mullvad() async throws -> DNSLeakReport? {
        var request = URLRequest(url: URL(string: "https://\(UUID().uuidString.lowercased()).dnsleak.am.i.mullvad.net/")!)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (resolvers, _) = try await session.data(for: request)
        let address = try? await session.data(from: URL(string: "https://am.i.mullvad.net/json")!).0
        return DNSLeakReport.parse(mullvad: resolvers, address: address)
    }

    private static func bash() async throws -> DNSLeakReport {
        let (idData, _) = try await session.data(from: URL(string: "https://bash.ws/id")!)
        let id = String(decoding: idData, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty, id.allSatisfy({ $0.isLetter || $0.isNumber }) else { throw ImportError(L("Сервис проверки не ответил.")) }
        // The made-up names; that they do not resolve does not matter, only who asked.
        await withTaskGroup(of: Void.self) { group in
            for index in 1 ... 8 { group.addTask { await lookUp("\(index).\(id).bash.ws") } }
        }
        let (data, _) = try await session.data(from: URL(string: "https://bash.ws/dnsleak/test/\(id)?json")!)
        guard let report = DNSLeakReport.parse(data) else { throw ImportError(L("Сервис проверки не ответил.")) }
        return report
    }

    static func ipv6() async -> IPv6Result {
        guard let (data, _) = try? await session.data(from: URL(string: "https://[2606:4700:4700::1111]/cdn-cgi/trace")!),
              let address = DNSLeakReport.address6(trace: data) else {
            return IPv6Result(address: nil, country: "", network: "")
        }
        var country = "", network = ""
        if let (data, _) = try? await session.data(from: URL(string: "https://ipwho.is/\(address)")!),
           let info = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
            country = info["country"] as? String ?? ""
            let connection = info["connection"] as? [String: Any]
            network = connection?["org"] as? String ?? connection?["isp"] as? String ?? ""
        }
        return IPv6Result(address: address, country: country, network: network)
    }

    /// `getaddrinfo` off the main thread, at most 4 s.
    private static func lookUp(_ host: String) async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let lock = NSLock()
            var done = false
            func finish() {
                lock.lock()
                defer { lock.unlock() }
                guard !done else { return }
                done = true
                continuation.resume()
            }
            DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 4) { finish() }
            DispatchQueue.global(qos: .userInitiated).async {
                var hints = addrinfo()
                hints.ai_family = AF_UNSPEC
                hints.ai_socktype = SOCK_STREAM
                var list: UnsafeMutablePointer<addrinfo>?
                _ = getaddrinfo(host, "443", &hints, &list)
                if list != nil { freeaddrinfo(list) }
                finish()
            }
        }
    }
}
