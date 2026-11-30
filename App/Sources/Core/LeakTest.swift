import Foundation
import TunnelCore

/// 3.8 beta 6 (the owner): «Проверка утечек» in «Диагностика», on demand only.
/// DNS: names made up for the test are looked up through the system (the tunnel's
/// DNS while it runs); bash.ws tells which resolvers asked and from where.
/// IPv6: the device's IPv6 address as a site sees it, its country and network beside
/// the VPN's (the address the DNS test came from).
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
        configuration.timeoutIntervalForRequest = 10
        return URLSession(configuration: configuration)
    }()

    static func dns() async throws -> DNSLeakReport {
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
        guard let (data, _) = try? await session.data(from: URL(string: "https://api6.ipify.org?format=json")!),
              let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let address = object["ip"] as? String, address.contains(":") else {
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
