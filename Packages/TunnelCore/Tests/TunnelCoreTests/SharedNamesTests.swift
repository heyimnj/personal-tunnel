@testable import TunnelCore
import XCTest

/// 5.0 beta 13 (the audit of 02.01): a copied log without the names the provider gave.
final class SharedNamesTests: XCTestCase {
    private func node(_ name: String, id: String? = nil) -> ServerNode {
        ServerNode(id: id ?? name, name: name, outbound: ["type": "vless", "tag": .string(id ?? name), "server": "a.example.com", "server_port": 443])
    }

    private var library: Library {
        Library(subscriptions: [
            Subscription(id: 4, name: "🔥 Ромашка VPN", url: "https://a.example.com/s", nodes: [node("🇪🇪 🎮 ⚡️ Эстония"), node("🇩🇪 Германия"), node("🇩🇪 Германия", id: "🇩🇪 Германия 2"), node("DE")]),
            Subscription(id: 9, name: "VPN", url: "https://b.example.com/s", nodes: [node("🇩🇪 Германия"), node("NL-1")]),
        ], activeSubscriptionID: 9)
    }

    private func shared(_ text: String) -> String {
        Redactor.forSharing(text, hosts: library.serverHosts, names: SharedNames(library))
    }

    func testNamesBecomeNumbers() {
        let lines = [
            // The app's own lines.
            ("Подписка «🔥 Ромашка VPN»: Xray JSON (User-Agent INCY/2.7.2), серверов 691, пропущено 0.",
             "Подписка «<подписка 1>»: Xray JSON (User-Agent INCY/2.7.2), серверов 691, пропущено 0."),
            ("«🔥 Ромашка VPN»: сервер подписки не ответил (The request timed out.): ещё одна попытка.",
             "«<подписка 1>»: сервер подписки не ответил (The request timed out.): ещё одна попытка."),
            ("URL-тест «🇪🇪 🎮 ⚡️ Эстония» через туннель: timeout", "URL-тест «<сервер 1.1>» через туннель: timeout"),
            // The core's: a server, a member of the provider's group, a server of a rule.
            ("[1 0ms] outbound/vless[🇪🇪 🎮 ⚡️ Эстония · 1]: outbound connection to <назначение>:443", "[1 0ms] outbound/vless[<сервер 1.1> · 1]: outbound connection to <назначение>:443"),
            ("outbound/urltest[🇪🇪 🎮 ⚡️ Эстония]: lx penalty: fallback via 🇪🇪 🎮 ⚡️ Эстония · 2: dial: EOF",
             "outbound/urltest[<сервер 1.1>]: lx penalty: fallback via <сервер 1.1> · 2: dial: EOF"),
            ("outbound/vless[rule:4:🇪🇪 🎮 ⚡️ Эстония]: EOF", "outbound/vless[rule:4:<сервер 1.1>]: EOF"),
            // The longer name first, and the connected subscription's when two share one.
            ("outbound/vless[🇩🇪 Германия 2]: EOF", "outbound/vless[<сервер 1.3>]: EOF"),
            ("outbound/vless[🇩🇪 Германия]: EOF", "outbound/vless[<сервер 2.1>]: EOF"),
            // A name is not a part of a longer word.
            ("outbound/vless[NL-1]: EOF, NL-12 stays", "outbound/vless[<сервер 2.2>]: EOF, NL-12 stays"),
        ]
        for (text, expected) in lines { XCTAssertEqual(shared(text), expected) }
    }

    func testWordsOfALogAreNotNames() {
        // «VPN» and «DE» are names here, and words everywhere else.
        XCTAssertEqual(shared("Проверка задержки: режим «Основной», VPN включён, DE"), "Проверка задержки: режим «Основной», VPN включён, DE")
        XCTAssertEqual(shared("outbound/direct[direct]: outbound connection to 1.2.3.4:443"), "outbound/direct[direct]: outbound connection to <назначение>:443")
        XCTAssertEqual(shared("outbound/vless[DE]: EOF"), "outbound/vless[<сервер 1.4>]: EOF")
        XCTAssertEqual(shared("outbound/vless[DE · 1]: EOF"), "outbound/vless[<сервер 1.4> · 1]: EOF")
        XCTAssertEqual(shared("Подписка «VPN»: Xray JSON"), "Подписка «<подписка 2>»: Xray JSON")
    }

    func testACountryIsAResultToo() {
        let library = Library(subscriptions: [Subscription(id: 1, name: "a", nodes: [node("🇪🇪 Эстония"), node("Sweden")])])
        func shared(_ text: String) -> String { Redactor.forSharing(text, hosts: [], names: SharedNames(library)) }
        for line in ["Страна сервера: Эстония · Cloudflare, Google", "Страна сервера: 🇪🇪 Эстония", "DNS: 1 DNS server (CloudFlare Inc (Sweden)) through the VPN"] {
            XCTAssertEqual(shared(line), line)
        }
        XCTAssertEqual(shared("Прокси: 135 ms · через «Эстония»"), "Прокси: 135 ms · через «<сервер 1.1>»")
        XCTAssertEqual(shared("outbound/urltest[🇪🇪 Эстония]: lx penalty: fallback via 🇪🇪 Эстония · 1: dial: EOF"), "outbound/urltest[<сервер 1.1>]: lx penalty: fallback via <сервер>: dial: EOF")
    }

    func testNamesTheLibraryDoesNotHave() {
        // Skipped by an update, deleted since, or the tag of an earlier session.
        XCTAssertEqual(shared("Пропущен «🇫🇷 Париж»: неизвестный протокол"), "Пропущен «<сервер>»: неизвестный протокол")
        XCTAssertEqual(shared("Skipped “🇫🇷 Paris”: unknown protocol"), "Skipped “<сервер>”: unknown protocol")
        XCTAssertEqual(shared("Subscription “Old one”: Xray JSON"), "Subscription “<подписка>”: Xray JSON")
        XCTAssertEqual(shared("a\n“Old one”: HTTP 500"), "a\n“<подписка>”: HTTP 500")
        XCTAssertEqual(shared("[app] «Старая»: HTTP 500"), "[app] «<подписка>»: HTTP 500")
        XCTAssertEqual(shared("[app] «🔥 Ромашка VPN»: HTTP 500"), "[app] «<подписка 1>»: HTTP 500")
        XCTAssertEqual(shared("outbound/hysteria2[🇫🇷 Париж · 2]: EOF"), "outbound/hysteria2[<сервер>]: EOF")
        XCTAssertEqual(shared("outbound/urltest[🇫🇷 Париж]: lx penalty: fallback via 🇫🇷 Париж · 1: dial: EOF"),
                       "outbound/urltest[<сервер>]: lx penalty: fallback via <сервер>: dial: EOF")
        // The app's own outbounds are nobody's names.
        for line in ["outbound/selector[proxy]: EOF", "outbound/block[pt-block]: EOF", "outbound/direct[probe-direct]: EOF", "Режим «Основной»: 5"] {
            XCTAssertEqual(Redactor.forSharing(line, hosts: [], names: SharedNames(Library())), line)
        }
    }

    func testSecretsGoBeforeNames() {
        // A name inside an address must not save the token behind it from being cut.
        let library = Library(subscriptions: [Subscription(id: 1, name: "example", nodes: [node("panel")])])
        let text = Redactor.forSharing("fetch https://panel.example.net/sub/SECRET failed", hosts: [], names: SharedNames(library))
        XCTAssertEqual(text, "fetch https://*** failed")
    }

    /// The owner's list is some 900 servers, and a log up to 1000 lines: it is copied on a tap.
    func testALongLogWithManyServers() {
        let nodes = (1 ... 900).map { node("🇩🇪 ⚡️ Германия \($0)") }
        let names = SharedNames(Library(subscriptions: [Subscription(id: 1, name: "Ромашка", nodes: nodes)]))
        let log = (1 ... 1000).map { "[\($0) 12ms] outbound/vless[🇩🇪 ⚡️ Германия \($0 % 900 + 1)]: outbound connection to <назначение>:443" }.joined(separator: "\n")
        let start = Date()
        let text = names.hide(log)
        print("names hidden in \(Int(Date().timeIntervalSince(start) * 1000)) ms")
        XCTAssertFalse(text.contains("Германия"))
        XCTAssertTrue(text.hasPrefix("[1 12ms] outbound/vless[<сервер 1.2>]:"))
    }
}
