import Foundation

/// 3.7 beta 6 (the owner): the backup keeps the settings too — every setting of the
/// app, the rules among them — but nothing personal or tied to this device: the
/// device's HWID, the app lock, the imported font (a file the copy does not carry),
/// the tunnel's own way out for tests (its password), caches and diagnostics.
///
/// The file stays a 2.0 backup (the library's fields at the top level, which
/// earlier versions read) with the settings beside them under `settings`: a
/// property list, so numbers, flags and data keep their types.
public enum SettingsBackup {
    public static let key = "settings"
    static let prefixes = ["personal.", "pt.", "vpndirect."]
    static let excluded: Set<String> = [
        "vpndirect.subscription.hwid", "vpndirect.subscription.hwid.v2",
        "pt.appLock", "personal.fontFile", "personal.fontName",
        "pt.net.probeExit", "pt.net.pausedNetwork", "pt.net.planTurn",
        "pt.migrated.v1", "pt.refresh.build", "pt.latency.lastDelays", "pt.latency.lastFailures", "pt.verboseLog",
    ]

    /// The settings worth keeping, out of everything the app stores.
    public static func settings(from all: [String: Any]) -> [String: Any] {
        all.filter { key, _ in
            prefixes.contains { key.hasPrefix($0) } && !excluded.contains(key) && !key.hasPrefix("pt.lab.") && !key.hasPrefix("pt.diagnostic") && !key.hasPrefix("pt.directFragment.") && !key.hasPrefix("pt.warp.")
        }
    }

    /// 5.0: what is set now and was not when the copy was made: it goes back to its default. The kill switch never does: a
    /// copy that says nothing of it does not take the protection off.
    public static func absent(from copy: [String: Any], of all: [String: Any]) -> [String] {
        settings(from: all).keys.filter { copy[$0] == nil && $0 != "pt.net.killSwitch" }.sorted()
    }

    /// The library's JSON with the settings added.
    public static func pack(library: Data, settings: [String: Any]) throws -> Data {
        guard var object = try JSONSerialization.jsonObject(with: library) as? [String: Any] else {
            throw ImportError(CoreText.t("Не удалось записать резервную копию."))
        }
        let plist = try PropertyListSerialization.data(fromPropertyList: settings, format: .binary, options: 0)
        object[key] = plist.base64EncodedString()
        return try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
    }

    /// The settings of a backup, kept to the same keys `settings(from:)` keeps;
    /// nil for a backup without them (before 3.7 beta 6).
    public static func unpack(_ backup: Data) -> [String: Any]? {
        guard let object = try? JSONSerialization.jsonObject(with: backup) as? [String: Any],
              let text = object[key] as? String, let data = Data(base64Encoded: text),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else { return nil }
        return settings(from: plist)
    }
}
