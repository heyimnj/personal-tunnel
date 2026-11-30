import CryptoKit
import Foundation
import TunnelCore

/// 3.8 beta 6 (the owner): «Запасной выход (WARP)» — registered once, kept as a
/// one-server entry named WARP among the owner's own servers, picked by hand.
/// The account (keys, address) stays on the device (`pt.warp.*`, not in the backup);
/// the entry itself is a server like any other.
enum WarpService {
    private static let accountKey = "pt.warp.account"
    private static let entryKey = "pt.warp.subscription"
    private static let maskedKey = "pt.warp.masked"

    static var account: WarpAccount? {
        get { Prefs.defaults.data(forKey: accountKey).flatMap { try? JSONDecoder().decode(WarpAccount.self, from: $0) } }
        set { Prefs.defaults.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: accountKey) }
    }

    /// With AmneziaWG's junk packets before the handshake (on by default: plain
    /// WireGuard is easy to spot).
    static var masked: Bool {
        get { Prefs.defaults.object(forKey: maskedKey) as? Bool ?? true }
        set { Prefs.defaults.set(newValue, forKey: maskedKey) }
    }

    /// The WARP entry in the library, if it is still there.
    static var entry: Subscription? {
        let id = Prefs.defaults.object(forKey: entryKey) as? Int64 ?? (Prefs.defaults.object(forKey: entryKey) as? NSNumber)?.int64Value
        return id.flatMap { App.shared.library.subscription($0) }
    }

    /// Registers a device with Cloudflare and adds the WARP entry.
    static func create() async throws {
        let key = Curve25519.KeyAgreement.PrivateKey()
        let body = Warp.registrationBody(publicKey: key.publicKey.rawRepresentation.base64EncodedString())
        // 3.8.1 (the owner: «bad URL» from 3.8): a second try the plainest way (the
        // shared session, only the content type) if the first fails before an answer;
        // what failed goes to the service log.
        var reply: (Data, URLResponse)?
        var failure: Error?
        for plain in [false, true] where reply == nil {
            var request = URLRequest(url: Warp.registrationURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
            request.httpMethod = "POST"
            if plain {
                request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            } else {
                for (name, value) in Warp.headers { request.setValue(value, forHTTPHeaderField: name) }
            }
            request.httpBody = body
            do {
                if plain {
                    reply = try await URLSession.shared.data(for: request)
                } else {
                    let configuration = URLSessionConfiguration.ephemeral
                    configuration.urlCache = nil
                    reply = try await URLSession(configuration: configuration).data(for: request)
                }
            } catch {
                failure = error
                let code = (error as NSError).code
                await MainActor.run { App.shared.core.note(Lf("WARP: запрос регистрации не прошёл (%@, код %@)", plain ? "2" : "1", "\(code)"), level: 3) }
            }
        }
        guard let (data, response) = reply else {
            let code = (failure as NSError?)?.code ?? 0
            throw ImportError(Lf("Не удалось связаться с Cloudflare (код %@). Подробности — в журнале службы.", "\(code)"))
        }
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200 ..< 300).contains(code), let account = Warp.account(from: data, privateKey: key.rawRepresentation.base64EncodedString()) else {
            throw ImportError(Lf("Cloudflare не выдал WARP (HTTP %@). Возможно, его API недоступен из этой сети.", "\(code)"))
        }
        self.account = account
        try await MainActor.run { try place() }
    }

    /// Writes the entry from the account (new, or in place with the masking changed).
    @MainActor static func place() throws {
        guard let account else { return }
        let node = try ShareLink.parse(Warp.link(account, masked: masked))
        let nodes = NodeAssembler.assemble([node])
        let existing = entry
        App.shared.store.update { library in
            if var subscription = existing {
                subscription.nodes = nodes
                subscription.updatedAt = Date()
                library.replace(subscription)
            } else {
                let id = library.allocateID()
                library.subscriptions.append(Subscription(id: id, name: Warp.name, nodes: nodes, updatedAt: Date()))
                Prefs.defaults.set(id, forKey: entryKey)
            }
        }
    }

    /// The entry and the account go.
    @MainActor static func remove() {
        if let id = entry?.id { App.shared.store.update { $0.remove(subscription: id) } }
        account = nil
        Prefs.defaults.removeObject(forKey: entryKey)
    }
}
