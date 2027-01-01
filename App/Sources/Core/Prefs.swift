import Foundation
import Security
import TunnelCore
import UIKit

enum InterfaceStyle: String {
    case classic
    case minimal = "modern"

    var title: String { self == .classic ? L("Классика") : L("Современный") }
}

/// Settings kept under the 1.x keys, so an update keeps the user's choices.
enum Prefs {
    static let defaults = UserDefaults.standard
    /// Fired after any appearance value changes; the interface restyles itself.
    static let appearanceChanged = Signal(first: { forget() })

    /// What was read once is read anew: the settings themselves may have been changed past this enum (a copy restored).
    private static func forget() {
        settle()
        arrangementKept = nil
        autoChoiceKept = nil
        networkPlanKept = nil
        networkTurnKept = nil
        chainsKept = nil
        fingerprintsKept = nil
        Theme.forget()
    }

    private static func bool(_ key: String, _ fallback: Bool) -> Bool {
        defaults.object(forKey: key) == nil ? fallback : defaults.bool(forKey: key)
    }

    private static func double(_ key: String, _ fallback: Double) -> Double {
        defaults.object(forKey: key) == nil ? fallback : defaults.double(forKey: key)
    }

    // MARK: Appearance

    static var style: InterfaceStyle {
        get { InterfaceStyle(rawValue: defaults.string(forKey: "personal.appearance") ?? "classic") ?? .classic }
        set { defaults.set(newValue.rawValue, forKey: "personal.appearance"); appearanceChanged.fire() }
    }

    /// Interface language: `system`, `ru` or `en` (1.x stored the same key).
    static var language: String {
        get { defaults.string(forKey: "personal.language") ?? "system" }
        set {
            defaults.set(newValue, forKey: "personal.language")
            Language.apply()
            appearanceChanged.fire()
        }
    }

    /// `system`, `light` or `dark`.
    static var theme: String {
        get { defaults.string(forKey: "personal.theme") ?? "system" }
        set { defaults.set(newValue, forKey: "personal.theme"); appearanceChanged.fire() }
    }

    /// PTLab 3.39: `appearanceChanged` tells of the system's own theme, which the app follows, and of nothing else.
    private(set) static var onlyTheme = false

    static func systemThemeChanged() {
        onlyTheme = true
        appearanceChanged.fire()
        onlyTheme = false
    }

    /// From before PTLab 3.41; only the tab bar, which the modern style no longer has, ever asked for it.
    static var hideTabLabels: Bool { bool("personal.hideTabLabels", false) }

    /// PTLab 3.0 (the owner: the top bar's colour belongs in «Цвета», with the same panel):
    /// the chosen word and its line; none — black or white by the background under the bar.
    /// Each theme its own only (as the text: black chosen for light would vanish on dark).
    static func topBarHex(dark: Bool) -> String? {
        defaults.string(forKey: "personal.topBarHex" + (dark ? ".dark" : ".light"))
    }

    /// 3.5 beta 2: how solid the Modern cards are (the analytics' lists and
    /// graph): 0.05…1, 0.23 as 1.5.0 drew them.
    static let defaultCardFill = 0.23
    static var cardFill: Double {
        get { min(1, max(0.05, double("personal.modern.cardFill", defaultCardFill))) }
        set { defaults.set(newValue, forKey: "personal.modern.cardFill"); appearanceChanged.fire() }
    }

    /// 3.10 (the owner): every colour of «Внешний вид» per theme. A colour chosen in a
    /// theme is that theme's (`<key>.light` / `<key>.dark`); a theme with none of its own
    /// takes the other's; with neither — the colour from before (`<key>`, both themes).
    static func themedHex(_ key: String, dark: Bool) -> String? {
        defaults.string(forKey: key + (dark ? ".dark" : ".light")) ?? defaults.string(forKey: key + (dark ? ".light" : ".dark")) ?? defaults.string(forKey: key)
    }

    /// The theme's own colour and never the other's; what 1.x kept for both is the light one's.
    static func ownHex(_ key: String, dark: Bool) -> String? {
        defaults.string(forKey: key + (dark ? ".dark" : ".light")) ?? (dark ? nil : defaults.string(forKey: key))
    }

    static func setThemedHex(_ hex: String?, _ key: String, dark: Bool = Prefs.editingDark) {
        if let hex {
            defaults.set(hex, forKey: key + (dark ? ".dark" : ".light"))
        } else {
            // Back to the default: this theme's own value and the shared one go.
            defaults.removeObject(forKey: key + (dark ? ".dark" : ".light"))
            defaults.removeObject(forKey: key)
        }
        appearanceChanged.fire()
    }

    /// «Сбросить всё»: every themed colour, both themes and the shared value.
    static func resetThemedColors() {
        for key in [accentKey(.minimal), accentKey(.classic), "personal.modern.cardHex", "personal.textHex", "personal.panelHex", "personal.topBarHex"] {
            for suffix in ["", ".light", ".dark"] { defaults.removeObject(forKey: key + suffix) }
        }
        appearanceChanged.fire()
    }

    /// The theme a colour chosen now is for: the app's own, or the system's.
    static var editingDark: Bool {
        switch theme {
        case "dark": return true
        case "light": return false
        // 3.10.1: the app's window, not `UIScreen.main` (it could answer the wrong theme).
        default:
            let window = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first
            return (window?.traitCollection ?? UITraitCollection.current).userInterfaceStyle == .dark
        }
    }

    /// The cards' own colour, «RRGGBB»; nil: the system's grouped surface.
    /// 5.0 beta 6 (the owner, 27.12: «запиши на следующую версию»): each theme has only its own, as its background. White
    /// cards chosen for light greyed the dark theme's, and at half their density nothing on them could be read.
    static func cardHex(dark: Bool = Prefs.editingDark) -> String? { ownHex("personal.modern.cardHex", dark: dark) }
    static var cardHex: String? {
        get { cardHex() }
        set { setThemedHex(newValue, "personal.modern.cardHex") }
    }

    static func accentKey(_ style: InterfaceStyle) -> String {
        style == .classic ? "personal.classicAccentHex" : "personal.modernAccentHex"
    }

    static func accentHex(_ style: InterfaceStyle = Prefs.style, dark: Bool = Prefs.editingDark) -> String {
        themedHex(accentKey(style), dark: dark) ?? (style == .classic ? "3478F6" : "FA243C")
    }

    static func setAccentHex(_ hex: String?, _ style: InterfaceStyle = Prefs.style, dark: Bool = Prefs.editingDark) {
        setThemedHex(hex, accentKey(style), dark: dark)
    }

    static var amoled: Bool {
        get { bool("personal.amoled", true) }
        set { defaults.set(newValue, forKey: "personal.amoled"); appearanceChanged.fire() }
    }

    /// 3.5: the Minimal Home and analytics on a background of the owner's own
    /// colours, as in 1.x (its keys: `personal.modern.customBackground`, up to four
    /// «RRGGBB» joined by «|» in `personal.modern.gradientColors`).
    /// 3.6.21 (the owner): the light and the dark theme each have their own
    /// background. The light one keeps 1.x's keys; the dark one has keys of its
    /// own (`….dark`).
    /// PTLab 3.42 (the owner, 27.12: with a background chosen for light alone the dark theme took it too, and nothing
    /// on it could be read): a theme without one of its own is on its plain background.
    static func customBackground(dark: Bool) -> Bool {
        bool(dark ? "personal.modern.customBackground.dark" : "personal.modern.customBackground", false)
    }

    static func setCustomBackground(_ value: Bool, dark: Bool) {
        defaults.set(value, forKey: dark ? "personal.modern.customBackground.dark" : "personal.modern.customBackground")
        appearanceChanged.fire()
    }

    /// Both themes back to the plain background («Сбросить всё»).
    static func resetBackgrounds() {
        defaults.set(false, forKey: "personal.modern.customBackground")
        defaults.set(false, forKey: "personal.modern.customBackground.dark")
        appearanceChanged.fire()
    }

    static let maxBackgroundColors = 4

    static func backgroundColors(dark: Bool) -> [String] {
            let own: String? = dark ? defaults.string(forKey: "personal.modern.gradientColors.dark") : nil
            let stored: String? = own ?? defaults.string(forKey: "personal.modern.gradientColors") ?? defaults.string(forKey: "personal.modern.backgroundHex")
            let raw: String = stored ?? "212121"
            var values: [String] = []
            for part in raw.split(separator: "|") {
                var hex = String(part)
                if hex.hasPrefix("#") { hex.removeFirst() }
                if hex.count == 6, UInt32(hex, radix: 16) != nil { values.append(hex) }
            }
            if values.isEmpty { values = ["212121"] }
            return Array(values.prefix(maxBackgroundColors))
    }

    static func setBackgroundColors(_ colors: [String], dark: Bool) {
        let values = Array(colors.prefix(maxBackgroundColors))
        if dark {
            defaults.set(values.joined(separator: "|"), forKey: "personal.modern.gradientColors.dark")
        } else {
            defaults.set(values.joined(separator: "|"), forKey: "personal.modern.gradientColors")
            if let first = values.first { defaults.set(first, forKey: "personal.modern.backgroundHex") }
        }
        appearanceChanged.fire()
    }

    /// PTLab 2.99 (the owner: after switching to the dark theme the text stayed black until a
    /// colour was changed): unlike the other colours, the text's is never taken from the
    /// other theme — black text chosen for light is unreadable on dark. A theme without its
    /// own has the system's (the 1.x shared value counts for the light theme only).
    static func textHex(dark: Bool) -> String? { ownHex("personal.textHex", dark: dark) }
    static var textHex: String? {
        get { textHex(dark: editingDark) }
        set { setThemedHex(newValue, "personal.textHex") }
    }

    static func panelHex(dark: Bool) -> String? { themedHex("personal.panelHex", dark: dark) }
    static var panelHex: String? {
        get { panelHex(dark: editingDark) }
        set { setThemedHex(newValue, "personal.panelHex") }
    }

    /// PTLab 3.41 (the owner, 27.12): the font that comes with the app (SIL OFL 1.1, the licence lies beside it), its
    /// own unless another is chosen.
    static let bundledFont = "MedeoPixel-Square.ttf"
    static let bundledFontName = "Medeo Pixel Square"
    static let bundledFontURL: URL? = Bundle.main.url(forResource: bundledFont, withExtension: nil)

    /// File name of the imported font inside Application Support/Fonts, or `bundledFont`; empty: the system's.
    /// None chosen: the app's own in the modern style; «Классика» stays as 1.5.0.
    static var fontFile: String? {
        get {
            let chosen = defaults.string(forKey: "personal.fontFile")
            guard bundledFontURL != nil else { return chosen }
            guard let chosen else { return style == .minimal ? bundledFont : nil }
            // Imported by hand before it came with the app: the same font, not a second one.
            return !chosen.isEmpty && defaults.string(forKey: "personal.fontName") == bundledFontName ? bundledFont : chosen
        }
        set { defaults.set(newValue, forKey: "personal.fontFile"); appearanceChanged.fire() }
    }

    static var fontName: String {
        get { fontFile == bundledFont ? bundledFontName : defaults.string(forKey: "personal.fontName") ?? "" }
        set { defaults.set(newValue, forKey: "personal.fontName") }
    }

    static var hapticsEnabled: Bool { bool("hapticsEnabled", true) }

    // MARK: Lists

    static var pingMode: String {
        get { defaults.string(forKey: "personal.pingMode") ?? "primary" }
        set { defaults.set(newValue, forKey: "personal.pingMode") }
    }

    /// PTLab 3.46 (the owner, 01.01.2027): for how many minutes after a ping the lists show it.
    static var pingTerm: Int {
        get { (defaults.object(forKey: "pt.pingTerm") as? Int).flatMap { KeptPings.terms.contains($0) ? $0 : nil } ?? KeptPings.usualTerm }
        set { defaults.set(newValue, forKey: "pt.pingTerm") }
    }

    /// Tags each subscription's list is narrowed by (subscription id → tags).
    static var serverFilters: [String: [String]] {
        get { defaults.dictionary(forKey: "pt.serverFilters") as? [String: [String]] ?? [:] }
        set { defaults.set(newValue, forKey: "pt.serverFilters") }
    }

    static var sortByLatency: Bool {
        get { bool("personal.modernSortByLatency", false) }
        set { defaults.set(newValue, forKey: "personal.modernSortByLatency") }
    }

    /// 3.5 beta 3 (Modern): the servers sheet's layout — `header` (the owner's
    /// «вариант A»: a large title, «+», capsules), `bottom` («B»: the actions in a
    /// bar at the bottom) or `search` («C»: the search in the head, the order in
    /// segments).
    static var serversLayout: String {
        get { defaults.string(forKey: "personal.modern.serversLayout") ?? "header" }
        set { defaults.set(newValue, forKey: "personal.modern.serversLayout"); appearanceChanged.fire() }
    }

    /// 3.5 beta 2 (Modern): servers the owner chose most recently first
    /// (`Arrangement.recent`), under the pinned and the connected one.
    static var sortByRecent: Bool {
        get { bool("personal.modernSortByRecent", false) }
        set { defaults.set(newValue, forKey: "personal.modernSortByRecent") }
    }

    /// PTLab 3.38: kept decoded. It is asked for by every head, row and sort, and its text was decoded anew each time.
    static var arrangement: Arrangement {
        get {
            if let arrangementKept { return arrangementKept }
            let arrangement = Arrangement.decode(defaults.string(forKey: Arrangement.defaultsKey))
            arrangementKept = arrangement
            return arrangement
        }
        set {
            arrangementKept = newValue
            // 5.0 (PTLab 3.40's log: a frame came late as another server was chosen): put into words and written off
            // the main thread, which waited for the system's answer. What is kept above is what everyone reads.
            writing.async { defaults.set(newValue.encoded, forKey: Arrangement.defaultsKey) }
        }
    }

    private static var arrangementKept: Arrangement?
    /// One after another, the last one last.
    private static let writing = DispatchQueue(label: "personaltunnel.settings", qos: .userInitiated)

    /// 5.0 beta 9: what takes long to put into words, written the same way.
    static func write(_ work: @escaping (UserDefaults) -> Void) { writing.async { work(defaults) } }

    /// What is still being written is there: before the settings are read, or changed, past this enum.
    static func settle() { writing.sync {} }

    static var favorites: Set<String> {
        get { Set(defaults.stringArray(forKey: "vpndirect.favorite.servers") ?? []) }
        set { defaults.set(Array(newValue), forKey: "vpndirect.favorite.servers") }
    }

    static var expandedSubscriptions: Set<Int64> {
        get { Set((defaults.array(forKey: "pt.expandedSubscriptions") as? [NSNumber] ?? []).map(\.int64Value)) }
        set { defaults.set(newValue.map { NSNumber(value: $0) }, forKey: "pt.expandedSubscriptions") }
    }

    // MARK: Network (2.0 keys, seeded from the 1.x database on migration)

    static var adBlocking: Bool {
        get { bool("pt.net.adBlocking", true) }
        set { defaults.set(newValue, forKey: "pt.net.adBlocking") }
    }

    static var adBlockLevel: AdBlockLevel {
        get { AdBlockLevel(rawValue: defaults.string(forKey: "pt.net.adBlockLevel") ?? "") ?? .standard }
        set { defaults.set(newValue.rawValue, forKey: "pt.net.adBlockLevel") }
    }

    /// With ad blocking: apps' own encrypted DNS and iCloud Private Relay are refused (3.0.5).
    static var blockEncryptedDNS: Bool {
        get { bool("pt.net.blockEncryptedDNS", true) }
        set { defaults.set(newValue, forKey: "pt.net.blockEncryptedDNS") }
    }

    static var bypassRussia: Bool {
        get { bool("pt.net.bypassRussia", true) }
        set { defaults.set(newValue, forKey: "pt.net.bypassRussia") }
    }

    /// «Локальная сеть»: LAN stays outside the tunnel.
    static var localNetwork: Bool {
        get { bool("pt.net.localNetwork", true) }
        set { defaults.set(newValue, forKey: "pt.net.localNetwork") }
    }

    /// «Без QUIC через VPN» (3.5.17, battery): on by default.
    static var blockQUIC: Bool {
        get { bool("pt.net.blockQUIC", true) }
        set { defaults.set(newValue, forKey: "pt.net.blockQUIC") }
    }

    /// «Kill switch» (3.1.6): while the VPN is on but not connected (reconnecting,
    /// or ended by the system) nothing goes to the internet around it.
    static var killSwitch: Bool {
        get { bool("pt.net.killSwitch", false) }
        set { defaults.set(newValue, forKey: "pt.net.killSwitch") }
    }

    /// 3.2.7: the tunnel's loopback way out for the app's tests with the kill
    /// switch (`ProbeExit`): a port and a random login made once and kept, so the
    /// configuration the tunnel runs and the app's tests agree across launches
    /// and reloads. Loopback only; the login keeps other apps out.
    static var probeExit: ProbeExit {
        if let data = defaults.data(forKey: "pt.net.probeExit"), let exit = try? JSONDecoder().decode(ProbeExit.self, from: data),
           ProbeExit.ports.contains(exit.port), !exit.username.isEmpty, !exit.password.isEmpty {
            return exit
        }
        func random() -> String {
            var bytes = [UInt8](repeating: 0, count: 16)
            if SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) != errSecSuccess {
                return UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
            }
            return bytes.map { String(format: "%02x", $0) }.joined()
        }
        let exit = ProbeExit(port: Int.random(in: ProbeExit.ports), username: random(), password: random())
        if let data = try? JSONEncoder().encode(exit) { defaults.set(data, forKey: "pt.net.probeExit") }
        return exit
    }

    /// 3.3 (PT-08, the owner's decision): the kill switch is on for a new install;
    /// an install that ran before keeps what it had (off unless turned on). Runs
    /// once at launch, before anything marks the install as run.
    static func seedKillSwitch(hasLegacyData: Bool) {
        guard defaults.object(forKey: "pt.net.killSwitch") == nil else { return }
        let ranBefore = defaults.object(forKey: "pt.migrated.v1") != nil || hasLegacyData
        killSwitch = !ranBefore
    }

    /// «Защищённый DNS»: the system enforces the tunnel's routes.
    static var secureDNS: Bool {
        get { bool("pt.net.secureDNS", false) }
        set { defaults.set(newValue, forKey: "pt.net.secureDNS") }
    }

    static var autoConnect: Bool {
        get { bool("pt.net.autoConnect", false) }
        set { defaults.set(newValue, forKey: "pt.net.autoConnect") }
    }

    /// 3.2.11: «Мои сети» — Wi-Fi networks (by name) where the VPN does not start
    /// by itself. Every other Wi-Fi network is unknown.
    static var trustedNetworks: [String] {
        get { defaults.stringArray(forKey: "pt.net.trustedNetworks") ?? [] }
        set {
            var seen = Set<String>()
            defaults.set(newValue.filter { !$0.isEmpty && seen.insert($0).inserted }, forKey: "pt.net.trustedNetworks")
        }
    }

    /// 3.2.11: the unknown network the VPN was last turned off on by hand: it does
    /// not start by itself there until the next start by hand.
    static var pausedNetwork: String? {
        get { defaults.string(forKey: "pt.net.pausedNetwork") }
        set { defaults.set(newValue, forKey: "pt.net.pausedNetwork") }
    }

    static var appLock: Bool {
        get { bool("pt.appLock", false) }
        set { defaults.set(newValue, forKey: "pt.appLock") }
    }

    /// 3.3 (PT-09): «DNS вне туннеля» — which resolvers find server addresses
    /// (a `DirectResolvers.presets` id).
    static var directResolvers: String {
        get { defaults.string(forKey: "pt.net.directResolvers") ?? DirectResolvers.defaultPreset }
        set { defaults.set(newValue, forKey: "pt.net.directResolvers") }
    }

    /// 3.8.4 (the owner): «DNS» — the tunnel's resolver (`TunnelDNS`).
    static var tunnelDNS: String {
        get { defaults.string(forKey: "pt.dns.tunnel") ?? TunnelDNS.defaultID }
        set { defaults.set(newValue, forKey: "pt.dns.tunnel") }
    }

    /// The owner's own resolver, by address (used when `tunnelDNS` is «custom»).
    static var tunnelDNSCustom: String {
        get { defaults.string(forKey: "pt.dns.custom") ?? "" }
        set { defaults.set(newValue, forKey: "pt.dns.custom") }
    }

    static func resolverTitle(_ preset: String) -> String {
        switch preset {
        case "cloudflare": return "Cloudflare"
        case "google": return "Google"
        case "quad9": return "Quad9"
        case "yandex": return L("Яндекс")
        default: return L("Cloudflare и Google")
        }
    }

    /// «Автовыбор» (`AutoSelect`) chooses the server, not the owner.
    static var autoSelect: Bool {
        get { bool("pt.autoSelect", false) }
        set { if newValue != autoSelect { defaults.set(newValue, forKey: "pt.autoSelect") } }
    }

    /// PTLab 3.43: which servers take part in «Автовыбор», and when it changes them. Kept decoded, as `arrangement` is.
    static var autoChoice: AutoChoice {
        get {
            if let autoChoiceKept { return autoChoiceKept }
            let choice = defaults.data(forKey: "pt.autoChoice").flatMap { try? JSONDecoder().decode(AutoChoice.self, from: $0) } ?? AutoChoice()
            autoChoiceKept = choice
            return choice
        }
        set {
            autoChoiceKept = newValue
            defaults.set(try? JSONEncoder().encode(newValue), forKey: "pt.autoChoice")
        }
    }

    private static var autoChoiceKept: AutoChoice?

    /// 5.0 beta 8: «Сервер для каждой сети», and which line of it is in force (`NetworkServers`). Kept decoded: the lists ask
    /// for every row.
    static var networkPlan: NetworkPlan {
        get {
            if let networkPlanKept { return networkPlanKept }
            let plan = defaults.data(forKey: "pt.net.plan").flatMap { try? JSONDecoder().decode(NetworkPlan.self, from: $0) } ?? NetworkPlan()
            networkPlanKept = plan
            return plan
        }
        set {
            networkPlanKept = newValue
            defaults.set(try? JSONEncoder().encode(newValue), forKey: "pt.net.plan")
        }
    }

    static var networkTurn: NetworkTurn {
        get {
            if let networkTurnKept { return networkTurnKept }
            let turn = defaults.data(forKey: "pt.net.planTurn").flatMap { try? JSONDecoder().decode(NetworkTurn.self, from: $0) } ?? NetworkTurn()
            networkTurnKept = turn
            return turn
        }
        set {
            networkTurnKept = newValue
            defaults.set(try? JSONEncoder().encode(newValue), forKey: "pt.net.planTurn")
        }
    }

    private static var networkPlanKept: NetworkPlan?
    private static var networkTurnKept: NetworkTurn?

    /// 5.0 beta 8 (the owner): «Режим трафика» — by the rules, unless it is set otherwise (`NetworkServers.mode`).
    static var trafficMode: TrafficMode {
        get { defaults.string(forKey: "pt.trafficMode").flatMap(TrafficMode.init(rawValue:)) ?? .rules }
        set { defaults.set(newValue.rawValue, forKey: "pt.trafficMode") }
    }

    /// 5.0 beta 8 (the owner): «Цепочка серверов» — the server before each one that has it. Kept decoded: the lists ask for
    /// every row.
    static var chains: ServerChains {
        get {
            if let chainsKept { return chainsKept }
            let chains = defaults.data(forKey: "pt.chains").flatMap { try? JSONDecoder().decode(ServerChains.self, from: $0) } ?? ServerChains()
            chainsKept = chains
            return chains
        }
        set {
            chainsKept = newValue
            defaults.set(try? JSONEncoder().encode(newValue), forKey: "pt.chains")
        }
    }

    private static var chainsKept: ServerChains?

    /// 5.0 beta 9 (the owner, 31.12): the TLS fingerprints chosen for single servers. Kept decoded, as the chains are.
    static var ownFingerprints: OwnFingerprints {
        get {
            if let fingerprintsKept { return fingerprintsKept }
            let fingerprints = defaults.data(forKey: "pt.ownFingerprints").flatMap { try? JSONDecoder().decode(OwnFingerprints.self, from: $0) } ?? OwnFingerprints()
            fingerprintsKept = fingerprints
            return fingerprints
        }
        set {
            fingerprintsKept = newValue
            defaults.set(try? JSONEncoder().encode(newValue), forKey: "pt.ownFingerprints")
        }
    }

    private static var fingerprintsKept: OwnFingerprints?

    /// The server it chose last (`LatencyService.key`): the next connection keeps to it while it answers.
    static var autoServer: String? {
        get { defaults.string(forKey: "pt.autoServer") }
        set { defaults.set(newValue, forKey: "pt.autoServer") }
    }

    /// «Подробный журнал»: the core logs every level (one line per packet at TRACE).
    static var verboseLog: Bool {
        get { bool("pt.verboseLog", false) }
        set { defaults.set(newValue, forKey: "pt.verboseLog") }
    }

    static var tunnelOptions: TunnelOptions {
        var options = TunnelOptions()
        // 3.3 (PT-16): «warn» unless a diagnostic half hour is running.
        options.logLevel = verboseLog ? "trace" : (diagnosticLogActive ? "info" : "warn")
        options.adBlocking = adBlocking
        options.adBlockLevel = adBlockLevel
        options.blockEncryptedDNS = blockEncryptedDNS
        options.bypassRussia = bypassRussia
        options.bypassPrivate = localNetwork
        options.blockQUIC = blockQUIC
        // 5.0 beta 7: «Автовыбор» chooses in the app (`AutoSelect`), and the tunnel runs the one server chosen: the
        // core's own group (`autoSelect`), as in 1.x, held and tested every server of the subscription.
        options.directResolvers = DirectResolvers.addresses(directResolvers)
        options.dnsServer = TunnelDNS.address(tunnelDNS, custom: tunnelDNSCustom)
        // 3.7 beta 6: the rules depend on the connection (`LibraryStore.writeActiveConfig`).
        options.tlsFragment = tlsFragment
        options.tlsFingerprint = tlsFingerprint
        options.ownFingerprints = ownFingerprints
        return options
    }

    /// 5.0 beta 8 (the owner): «Общий отпечаток TLS» for every server; nil: each its own.
    static var tlsFingerprint: String? {
        get { defaults.string(forKey: "pt.tlsFingerprint").flatMap { ServerDraft.fingerprints.contains($0) ? $0 : nil } }
        set { defaults.set(newValue, forKey: "pt.tlsFingerprint") }
    }

    static var tlsFingerprintOptions: [(value: String, title: String)] {
        [("", L("Нет"))] + ServerDraft.fingerprints.map { ($0, ServerEditorViewController.fingerprintTitle($0)) }
    }

    static var tlsFingerprintNote: String { L("Начало соединения с любым сервером выглядит так, как у выбранного браузера. «Нет» — у каждого сервера свой отпечаток, как задано в подписке. Отпечаток, выбранный в «Редактировать» самого сервера, сильнее. Серверы REALITY понимают только Chrome, Firefox и Safari: при другом выборе они остаются на Chrome. На Hysteria 2, TUIC и WireGuard не действует. Если сервер перестал подключаться, выберите «Нет».") }

    /// 3.7 beta 4: «Фрагментация TLS» for every server whose subscription says nothing of it.
    static var tlsFragment: TLSFragment {
        get { defaults.string(forKey: "pt.tlsFragment").flatMap(TLSFragment.init(rawValue:)) ?? .off }
        set { defaults.set(newValue.rawValue, forKey: "pt.tlsFragment") }
    }

    static var tlsFragmentOptions: [(value: String, title: String)] {
        [(TLSFragment.off.rawValue, L("Выключена")), (TLSFragment.records.rawValue, L("Записи TLS")), (TLSFragment.full.rawValue, L("Записи и пакеты"))]
    }

    static var tlsFragmentNote: String { L("Делит начало TLS-соединения с сервером на части, чтобы блокировка по имени сайта его не узнала. «Записи TLS» почти ничего не стоит; «Записи и пакеты» сильнее, но соединение устанавливается медленнее. Для серверов, где подписка уже задала фрагментацию, и для Hysteria, TUIC и QUIC не действует. Включайте, если серверы перестали подключаться.") }

    /// 3.7 beta 6: «Правила» — named rules, each with its domains, where they go and
    /// for which connections. 3.7 beta 3's flat list (`pt.routing.rules`) becomes rules
    /// of one domain each, for all connections, the first time.
    static var ruleGroups: [RuleGroup] {
        get {
            if let data = defaults.data(forKey: "pt.routing.groups") {
                return (try? JSONDecoder().decode([RuleGroup].self, from: data)) ?? []
            }
            guard let data = defaults.data(forKey: "pt.routing.rules"),
                  let legacy = try? JSONDecoder().decode([RoutingRule].self, from: data) else { return [] }
            return RuleGroup.migrated(legacy)
        }
        set {
            defaults.set(try? JSONEncoder().encode(newValue), forKey: "pt.routing.groups")
            defaults.removeObject(forKey: "pt.routing.rules")
        }
    }

    /// 3.3 beta 4: «Автообновление подписок» — every subscription is fetched at each
    /// launch and return to the app, and one a day old also while the app is open.
    static var autoUpdateSubscriptions: Bool {
        get { bool("pt.subscriptions.autoUpdate", true) }
        set { defaults.set(newValue, forKey: "pt.subscriptions.autoUpdate") }
    }

    /// 3.2.10: when subscriptions update themselves: `SubscriptionSchedule.everyDay`
    /// (once in 24 hours) or an hour of the day, 0–23 (once a day after it).
    static var subscriptionUpdateHour: Int {
        get { defaults.object(forKey: "pt.subscriptions.updateHour") == nil ? SubscriptionSchedule.everyDay : defaults.integer(forKey: "pt.subscriptions.updateHour") }
        set { defaults.set(newValue, forKey: "pt.subscriptions.updateHour") }
    }

    /// The choices of «Время обновления»: every 24 hours, or 00:00 … 23:00.
    static var subscriptionUpdateOptions: [(value: String, title: String)] {
        let hours: [(value: String, title: String)] = (0 ... 23).map { (value: String($0), title: String(format: "%02d:00", $0)) }
        return [(value: String(SubscriptionSchedule.everyDay), title: L("Каждые 24 часа"))] + hours
    }

    /// The build that last fetched every subscription again (3.1.2).
    static var refreshedForBuild: String? {
        get { defaults.string(forKey: "pt.refresh.build") }
        set { defaults.set(newValue, forKey: "pt.refresh.build") }
    }

    static var migratedFrom1x: Bool {
        get { defaults.bool(forKey: "pt.migrated.v1") }
        set { defaults.set(newValue, forKey: "pt.migrated.v1") }
    }

    /// 3.3 (PT-16): end of «Подробный журнал для диагностики» (in the group: the
    /// extension ends it too).
    static var diagnosticLogUntil: Date? {
        get {
            let value = AppGroup.defaults.double(forKey: SharedKey.diagnosticLogUntil)
            return value > 0 ? Date(timeIntervalSince1970: value) : nil
        }
        set {
            if let newValue { AppGroup.defaults.set(newValue.timeIntervalSince1970, forKey: SharedKey.diagnosticLogUntil) } else { AppGroup.defaults.removeObject(forKey: SharedKey.diagnosticLogUntil) }
        }
    }

    static var diagnosticLogActive: Bool { (diagnosticLogUntil ?? .distantPast) > Date() }

    // MARK: Privacy (3.2.1)

    /// «Передавать данные устройства провайдеру» for a subscription being added:
    /// the first download already sends them, so the choice is made beforehand.
    static var deviceDataForNewSubscriptions: Bool {
        get { bool("pt.privacy.deviceDataForNew", true) }
        set { defaults.set(newValue, forKey: "pt.privacy.deviceDataForNew") }
    }

    /// «Удалить все данные»: what belongs to the servers and subscriptions. The
    /// interface and network switches stay.
    static func eraseServerData() {
        settle()
        for key in ["pt.serverFilters", "vpndirect.favorite.servers", "pt.expandedSubscriptions", "pt.autoSelect", "pt.autoChoice", "pt.autoServer",
                    "pt.net.plan", "pt.net.planTurn", "pt.chains", "pt.ownFingerprints", Arrangement.defaultsKey] {
            defaults.removeObject(forKey: key)
        }
        arrangementKept = nil
        autoChoiceKept = nil
        networkPlanKept = nil
        networkTurnKept = nil
        chainsKept = nil
        fingerprintsKept = nil
    }
}
