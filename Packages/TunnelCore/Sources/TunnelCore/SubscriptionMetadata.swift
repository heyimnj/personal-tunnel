import Foundation

/// What subscription response headers say (Remnawave, Marzban, 3x-ui...).
public enum SubscriptionHeaders {
    private static func decodeTitle(_ raw: String) -> String {
        let value = raw.trimmingCharacters(in: .whitespaces)
        if value.lowercased().hasPrefix("base64:") {
            return TextCoding.decodeBase64String(String(value.dropFirst(7))) ?? value
        }
        return TextCoding.percentDecode(value)
    }

    /// Returns the provider's title (if any) and fills `info`.
    public static func parse(_ headers: [String: String], into info: inout SubscriptionInfo) -> String? {
        var fields: [String: String] = [:]
        for (key, value) in headers { fields[key.lowercased()] = value }
        if let userInfo = fields["subscription-userinfo"] {
            for part in userInfo.split(separator: ";") {
                let pair = part.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
                guard pair.count == 2, let number = Int64(pair[1]) else { continue }
                switch pair[0].lowercased() {
                case "upload": info.uploadBytes = number
                case "download": info.downloadBytes = number
                case "total": info.totalBytes = number
                case "expire": info.expiresAt = number > 0 ? Date(timeIntervalSince1970: TimeInterval(number)) : nil
                default: break
                }
            }
        }
        if let hours = fields["profile-update-interval"].flatMap({ Int($0.trimmingCharacters(in: .whitespaces)) }), hours > 0 {
            info.updateIntervalHours = hours
        }
        info.supportURL = fields["support-url"] ?? info.supportURL
        info.webPageURL = fields["profile-web-page-url"] ?? info.webPageURL
        if let text = fields["announce"] { info.announcement = decodeTitle(text) }
        for key in ["x-hwid-device-limit", "x-device-limit", "device-limit"] {
            if let value = fields[key].flatMap({ Int($0) }) { info.deviceLimit = value }
        }
        for key in ["x-hwid-device-used", "x-device-used", "device-used"] {
            if let value = fields[key].flatMap({ Int($0) }) { info.devicesUsed = value }
        }
        guard let title = fields["profile-title"].map(decodeTitle)?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty else { return nil }
        return title
    }

    /// A readable name when the provider sends none: the host of the address.
    public static func fallbackName(url: String) -> String {
        LinkParts(url)?.host.replacingOccurrences(of: "www.", with: "") ?? "Подписка"
    }
}

public enum Format {
    /// `106.7 MB`, `415 KB`, `Zero KB` — as the analytics cards print.
    public static func bytes(_ value: Int64) -> String {
        if value <= 0 { return "Zero KB" }
        let units = ["KB", "MB", "GB", "TB"]
        var amount = Double(value) / 1024
        var index = 0
        while amount >= 1000, index < units.count - 1 { amount /= 1024; index += 1 }
        if index == 0 { return "\(Int(amount.rounded())) \(units[index])" }
        return String(format: "%.1f %@", amount, units[index])
    }

    /// A subscription's traffic (3.2.4): two decimals, the zeros at the end left
    /// out — `101.98 GB`, `1.5 TB`, `500 GB`, `415 KB`.
    ///
    /// 5.0 beta 13 (the audit of 02.01): a limit as the provider sells it. 1000 GB was shown as «0.98 TB» and 2000 GB as
    /// «1.95 TB»: units changed at 1000 and were counted by 1024, as the panels count them.
    public static func traffic(_ value: Int64) -> String { traffic(value, inGigabytes: soldInGigabytes(value)) }

    /// «1400.25 GB» of «2000 GB»: what is used of a limit, in the limit's unit.
    public static func traffic(_ used: Int64, of limit: Int64) -> (used: String, limit: String) {
        (traffic(used, inGigabytes: soldInGigabytes(limit)), traffic(limit))
    }

    /// Whole gigabytes, and no round number of terabytes (a quarter counts as one).
    private static func soldInGigabytes(_ value: Int64) -> Bool { value % (1 << 30) == 0 && value % (1 << 38) != 0 }

    private static func traffic(_ value: Int64, inGigabytes: Bool) -> String {
        if value <= 0 { return "0 GB" }
        let units = inGigabytes ? ["KB", "MB", "GB"] : ["KB", "MB", "GB", "TB"]
        var amount = Double(value) / 1024
        var index = 0
        while amount >= 1024, index < units.count - 1 { amount /= 1024; index += 1 }
        if index == 0 { return "\(Int(amount.rounded())) \(units[index])" }
        var text = String(format: "%.2f", amount)
        while text.hasSuffix("0") { text.removeLast() }
        if text.hasSuffix(".") { text.removeLast() }
        return "\(text) \(units[index])"
    }

    public static func speed(_ bytesPerSecond: Int64) -> String { bytes(bytesPerSecond) + CoreText.t("/с") }

    public static func duration(_ seconds: Int) -> String {
        let s = max(0, seconds)
        return String(format: "%02d:%02d:%02d", s / 3600, (s / 60) % 60, s % 60)
    }

    public static func ago(_ date: Date?, now: Date = Date()) -> String {
        guard let date else { return CoreText.t("никогда") }
        let seconds = max(0, Int(now.timeIntervalSince(date)))
        if seconds < 60 { return CoreText.f("%@ с назад", "\(seconds)") }
        if seconds < 3600 { return CoreText.f("%@ мин назад", "\(seconds / 60)") }
        if seconds < 86400 { return CoreText.f("%@ ч назад", "\(seconds / 3600)") }
        return CoreText.f("%@ дн. назад", "\(seconds / 86400)")
    }

    public static func plural(_ count: Int, _ one: String, _ few: String, _ many: String) -> String {
        // The words arrive translated; English needs only "one" and "many".
        guard CoreText.russianPlurals else { return "\(count) \(count == 1 ? one : many)" }
        let tens = count % 100, units = count % 10
        if tens >= 11, tens <= 14 { return "\(count) \(many)" }
        if units == 1 { return "\(count) \(one)" }
        if units >= 2, units <= 4 { return "\(count) \(few)" }
        return "\(count) \(many)"
    }
}

/// Last two minutes of speed and totals per outbound, for analytics.
public struct TrafficHistory: Sendable {
    public static let capacity = 120
    public private(set) var down: [Int64] = []
    public private(set) var up: [Int64] = []

    public init() {}

    public mutating func append(down d: Int64, up u: Int64) {
        down.append(d); up.append(u)
        if down.count > TrafficHistory.capacity { down.removeFirst(); up.removeFirst() }
    }

    public mutating func reset() { down = []; up = [] }
}
