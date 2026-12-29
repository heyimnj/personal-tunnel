import Foundation

/// PTLab: the built-in lists by a few names, and no lookups (App/Sources/Core/RuleLists.swift).
enum RuleLists {
    private static let russian = ["ru", "su", "xn--p1ai", "vk.com", "yandex.net", "userapi.com"]
    private static let ads = ["doubleclick.net", "googlesyndication.com", "googleadservices.com", "adfox.ru", "an.yandex.ru", "app-measurement.com", "criteo.com"]
    private static let resolvers = ["dns.google", "cloudflare-dns.com", "dns.quad9.net", "dns.adguard.com"]

    static func has(_ file: String, _ domain: String?, _: [String]) -> Bool {
        guard let domain else { return false }
        let names = file.hasPrefix("ad-") ? ads : file == "doh.srs" ? resolvers : file == "ru-domains.srs" ? russian : []
        return names.contains { domain == $0 || domain.hasSuffix("." + $0) }
    }

    static func addresses(of _: String, _ done: @escaping ([String]?) -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { done(nil) }
    }
}
