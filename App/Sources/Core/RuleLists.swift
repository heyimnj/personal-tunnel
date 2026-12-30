#if !LAB
import AppCore
import Foundation
import TunnelCore

/// The built-in lists (ads, Russian sites, encrypted DNS) are files of the core, in the tunnel's extension: only the core can
/// read them.
enum RuleLists {
    private static let directory = Bundle.main.bundleURL.appendingPathComponent("PlugIns/PacketTunnel.appex/Rules", isDirectory: true)

    static func has(_ file: String, _ domain: String?, _ addresses: [String]) -> Bool {
        PtbridgeRuleListHas(directory.appendingPathComponent(file).path, domain ?? "", addresses.joined(separator: " "))
    }

    /// As every app asks for them, through the tunnel; nil: no answer in 3 s. Off the main thread, told on it.
    static func addresses(of site: String, _ done: @escaping ([String]?) -> Void) {
        var told = false
        func tell(_ addresses: [String]?) {
            guard !told else { return }
            told = true
            done(addresses)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { tell(nil) }
        DispatchQueue.global(qos: .userInitiated).async {
            var hints = addrinfo()
            hints.ai_family = AF_UNSPEC
            hints.ai_socktype = SOCK_STREAM
            var list: UnsafeMutablePointer<addrinfo>?
            _ = getaddrinfo(RuleInput.ascii(site), "443", &hints, &list)
            var found: [String] = [], item = list
            while let info = item?.pointee {
                var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                if getnameinfo(info.ai_addr, info.ai_addrlen, &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 { found.append(String(cString: host)) }
                item = info.ai_next
            }
            if list != nil { freeaddrinfo(list) }
            DispatchQueue.main.async { tell(found) }
        }
    }
}
#endif
