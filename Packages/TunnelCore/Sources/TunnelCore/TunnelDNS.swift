import Foundation

/// 3.8.4 (the owner): «DNS» — the server that looks up the sites' names through the
/// VPN (`TunnelOptions.dnsServer`; plain DNS over TCP through the server first, DNS over
/// HTTPS by address when TCP gives nothing). Cloudflare, as it has always been, by
/// default; a few public ones, or the owner's own by address.
public enum TunnelDNS {
    public static let defaultID = "cloudflare"
    public static let customID = "custom"

    public static let presets: [(id: String, address: String)] = [
        ("cloudflare", "1.1.1.1"),
        ("google", "8.8.8.8"),
        ("quad9", "9.9.9.9"),
        ("adguard", "94.140.14.14"),
    ]

    /// The address for a choice; the own one when it is a valid address, else Cloudflare's.
    public static func address(_ id: String, custom: String) -> String {
        if id == customID, let address = validated(custom) { return address }
        return presets.first { $0.id == id }?.address ?? presets[0].address
    }

    /// An IPv4 or IPv6 address as typed (spaces, brackets dropped); nil if it is not one.
    public static func validated(_ text: String) -> String? {
        var value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.hasPrefix("["), value.hasSuffix("]") { value = String(value.dropFirst().dropLast()) }
        if isIPv4(value) { return value }
        if isIPv6(value) { return value.lowercased() }
        return nil
    }

    static func isIPv4(_ value: String) -> Bool {
        let parts = value.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4 else { return false }
        return parts.allSatisfy { part in
            !part.isEmpty && part.count <= 3 && part.allSatisfy(\.isASCII) && part.allSatisfy(\.isNumber) && Int(part).map { $0 <= 255 } == true
        }
    }

    static func isIPv6(_ value: String) -> Bool {
        guard value.contains(":"), value.allSatisfy({ $0.isHexDigit || $0 == ":" }) else { return false }
        let doubles = value.components(separatedBy: "::").count - 1
        guard doubles <= 1 else { return false }
        let groups = value.split(separator: ":", omittingEmptySubsequences: true)
        guard groups.allSatisfy({ $0.count <= 4 }) else { return false }
        return doubles == 1 ? groups.count <= 7 : groups.count == 8
    }
}
