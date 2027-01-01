import Foundation
import TunnelCore

// Writes one sing-box configuration per sample into the given folder, so CI can
// check them with the pinned core: `sing-box check -c <file>`.
//
//   tunnelcore-fixtures <output folder> <rule set folder>

let arguments = CommandLine.arguments
guard arguments.count == 3 else {
    FileHandle.standardError.write(Data("usage: tunnelcore-fixtures <output> <rules>\n".utf8))
    exit(2)
}
let output = URL(fileURLWithPath: arguments[1], isDirectory: true)
let rules = arguments[2]
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)

let key = "SbVKOEMjK0sIlbwg4akyBg5mL5KZwwB-ed4eEE7YnRc"
let wgPrivate = "YAnz5TF+lXXJte14tji3zlMNq+hd2rYUIgJBgB3fBmk="
let wgPublic = "xTIBA5rboUvnH4htodjb6e697QjLERt1NAB4mZqp8Dg="
let extra = TextCoding.percentEncode(#"{"xPaddingBytes":"100-1000","noGRPCHeader":true,"scMaxEachPostBytes":"1000000","scMinPostsIntervalMs":"30","xmux":{"maxConcurrency":"16-32","cMaxReuseTimes":"64-128","hMaxRequestTimes":"600-900","hMaxReusableSecs":"1800-3000","hKeepAlivePeriod":30}}"#)

let samples: [(String, [String])] = [
    ("vless-reality-vision", ["vless://11111111-2222-3333-4444-555555555555@example.com:443?encryption=none&flow=xtls-rprx-vision&security=reality&sni=www.microsoft.com&fp=chrome&pbk=\(key)&sid=6ba85179e30d4fc2&type=tcp#Reality"]),
    ("vless-ws-tls", ["vless://11111111-2222-3333-4444-555555555555@1.2.3.4:8443?security=tls&sni=cdn.example.org&type=ws&host=cdn.example.org&path=%2Fws%3Fed%3D2048&alpn=h2%2Chttp%2F1.1&fp=firefox#WS"]),
    ("vless-grpc-reality", ["vless://11111111-2222-3333-4444-555555555555@h.example:443?security=reality&pbk=\(key)&sid=ab&sni=h.example&type=grpc&serviceName=grpc-svc#gRPC"]),
    ("vless-xhttp", ["vless://11111111-2222-3333-4444-555555555555@h.example:443?security=tls&sni=h.example&type=xhttp&host=h.example&path=%2Fxh&mode=packet-up&extra=\(extra)#XHTTP",
                     "vless://11111111-2222-3333-4444-555555555555@h2.example:443?security=reality&pbk=\(key)&sid=&sni=h2.example&type=xhttp&path=%2Fxh&mode=stream-one#XHTTP Reality"]),
    ("vless-httpupgrade-quic", ["vless://11111111-2222-3333-4444-555555555555@h.example:443?security=tls&type=httpupgrade&host=h.example&path=%2Fup#HTTPUpgrade",
                                "vless://11111111-2222-3333-4444-555555555555@q.example:443?security=tls&sni=q.example&type=quic#QUIC",
                                "vless://11111111-2222-3333-4444-555555555555@t.example:80?type=tcp&headerType=http&host=t.example&path=%2F#HTTP header"]),
    ("vmess", ["vmess://" + Data(#"{"v":"2","ps":"VMess","add":"vm.example.com","port":"443","id":"aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee","aid":"0","scy":"auto","net":"ws","type":"none","host":"vm.example.com","path":"/vm","tls":"tls","sni":"vm.example.com"}"#.utf8).base64EncodedString()]),
    ("trojan", ["trojan://password@tr.example.com:443?type=grpc&serviceName=svc#Trojan gRPC", "trojan://password@tr2.example.com:443#Trojan"]),
    ("shadowsocks", ["ss://" + Data("aes-256-gcm:secret".utf8).base64EncodedString() + "@ss.example.com:8388#SS",
                     "ss://2022-blake3-aes-128-gcm:MTIzNDU2Nzg5MDEyMzQ1Ng%3D%3D@ss2.example.com:8443#SS2022"]),
    ("hysteria2", ["hysteria2://pass@hy.example.com:443,20000-30000?sni=hy.example.com&insecure=1&obfs=salamander&obfs-password=obfs#Hy2",
                   "hy2://pass@hy2.example.com:8443#Hy2 plain"]),
    // 3.0.5: self-signed servers pinned by their certificate's SHA-256 (the core's certificate_sha256).
    ("certificate-pins", ["hysteria2://pass@1.2.3.4:443?sni=a.internal&pinSHA256=\(String(repeating: "AB:", count: 31))AB#Hy2 pinned",
                          "vless://11111111-2222-3333-4444-555555555555@1.2.3.4:443?security=tls&sni=a.internal&type=tcp&flow=xtls-rprx-vision&fp=chrome&pcs=\(String(repeating: "cd", count: 32))#VLESS pinned",
                          "trojan://password@1.2.3.4:443?sni=a.internal&pcs=\(String(repeating: "ef", count: 32))#Trojan pinned"]),
    ("tuic", ["tuic://11111111-2222-3333-4444-555555555555:secret@tuic.example.com:443?congestion_control=bbr&udp_relay_mode=native&alpn=h3&sni=tuic.example.com#TUIC"]),
    ("wireguard", ["wireguard://\(TextCoding.percentEncode(wgPrivate))@wg.example.com:51820?publickey=\(TextCoding.percentEncode(wgPublic))&address=10.7.0.2,fd00::2&mtu=1280&reserved=1,2,3&keepalive=25#WG"]),
    ("amneziawg", ["awg://\(TextCoding.percentEncode(wgPrivate))@awg.example.com:51820?publickey=\(TextCoding.percentEncode(wgPublic))&address=10.8.0.2&jc=4&jmin=40&jmax=70&s1=15&s2=25&h1=1234567&h2=2345678&h3=3456789&h4=4567890#AWG"]),
    ("simple", ["socks5://user:pass@socks.example.com:1080#SOCKS", "anytls://password@any.example.com:443#AnyTLS", "hysteria://hy1.example.com:443?auth=secret&upmbps=20&downmbps=100#Hy1"]),
]

let xray = """
[
  {"remarks": "Reality", "outbounds": [
    {"tag": "proxy", "protocol": "vless", "settings": {"vnext": [{"address": "us.example.net", "port": 443, "users": [{"id": "11111111-2222-3333-4444-555555555555", "flow": "xtls-rprx-vision", "encryption": "none"}]}]},
     "streamSettings": {"network": "raw", "security": "reality", "realitySettings": {"serverName": "www.apple.com", "publicKey": "\(key)", "shortId": "abcd", "fingerprint": "chrome"}}},
    {"tag": "direct", "protocol": "freedom"}]},
  {"remarks": "Авто", "outbounds": [
    {"tag": "a", "protocol": "vless", "settings": {"address": "a.example.net", "port": 443, "id": "aaaaaaaa-2222-3333-4444-555555555555", "encryption": "none"},
     "streamSettings": {"network": "ws", "security": "tls", "tlsSettings": {"serverName": "a.example.net"}, "wsSettings": {"path": "/ws", "headers": {"Host": "a.example.net"}}}},
    {"tag": "b", "protocol": "trojan", "settings": {"servers": [{"address": "b.example.net", "port": 443, "password": "pw"}]},
     "streamSettings": {"network": "grpc", "security": "tls", "tlsSettings": {"serverName": "b.example.net"}, "grpcSettings": {"serviceName": "svc"}}}]},
  {"remarks": "XHTTP", "outbounds": [
    {"tag": "proxy", "protocol": "vless", "settings": {"vnext": [{"address": "x.example.net", "port": 443, "users": [{"id": "cccccccc-2222-3333-4444-555555555555", "encryption": "none"}]}]},
     "streamSettings": {"network": "xhttp", "security": "tls", "tlsSettings": {"serverName": "x.example.net", "alpn": ["h2"]},
       "xhttpSettings": {"host": "x.example.net", "path": "/xh", "mode": "auto", "extra": {"xPaddingBytes": "100-1000", "scMaxEachPostBytes": {"from": 500000, "to": 1000000}}}}}]},
  {"remarks": "Fragment", "outbounds": [
    {"tag": "proxy", "protocol": "vless", "settings": {"vnext": [{"address": "f.example.net", "port": 443, "users": [{"id": "dddddddd-2222-3333-4444-555555555555", "flow": "xtls-rprx-vision", "encryption": "none"}]}]},
     "streamSettings": {"network": "raw", "security": "reality", "realitySettings": {"serverName": "www.apple.com", "publicKey": "\(key)", "shortId": "abcd", "fingerprint": "chrome"},
       "finalmask": {"tcp": [{"type": "fragment", "settings": {"packets": "tlshello", "length": "10-20", "delay": "10-20"}}, {"type": "noise"}]}}}]},
  {"remarks": "Hy2", "outbounds": [
    {"tag": "proxy", "protocol": "hysteria", "settings": {"address": "hy.example.net", "port": 443, "version": 2},
     "streamSettings": {"network": "hysteria", "security": "tls", "tlsSettings": {"serverName": "hy.example.net", "alpn": ["h3"]}, "hysteriaSettings": {"version": 2, "auth": "secret"},
       "finalmask": {"udp": [{"type": "salamander", "settings": {"password": "mask"}}], "quicParams": {"udpHop": {"ports": "20000-30000", "interval": 30}, "brutalUp": "50 mbps", "brutalDown": "200 mbps"}}}}]}
]
"""

// What 1.x stored: locations are selectors over leaves, every leaf resolves through
// `dns-local`, some use the removed `domain_strategy` or detour through outbounds that
// are gone. Migrated servers keep those fields; the built configuration must not.
let legacy = """
{"dns": {"servers": [{"type": "udp", "tag": "dns-remote", "server": "1.1.1.1"}, {"type": "local", "tag": "dns-local"}], "final": "dns-remote"},
 "outbounds": [
  {"type": "selector", "tag": "proxy", "outbounds": ["auto", "США", "Эстония", "Финляндия", "WG", "Лучший"], "default": "auto"},
  {"type": "urltest", "tag": "auto", "outbounds": ["США", "Эстония", "Финляндия", "WG", "Лучший"], "interval": "3m", "tolerance": 150},
  {"type": "vless", "tag": "США-1", "server": "us.example.net", "server_port": 443, "uuid": "11111111-2222-3333-4444-555555555555", "flow": "xtls-rprx-vision",
   "tls": {"enabled": true, "server_name": "www.microsoft.com", "utls": {"enabled": true, "fingerprint": "chrome"},
           "reality": {"enabled": true, "public_key": "\(key)", "short_id": "6ba85179e30d4fc2"}},
   "domain_resolver": {"server": "dns-local", "strategy": "prefer_ipv4"}, "detour": "fragment"},
  {"type": "trojan", "tag": "Эстония-1", "server": "ee.example.net", "server_port": 443, "password": "p", "domain_strategy": "ipv4_only",
   "tls": {"enabled": true, "server_name": "ee.example.net"}, "transport": {"type": "grpc", "service_name": "svc"}},
  {"type": "hysteria2", "tag": "Финляндия-1", "server": "fi.example.net", "server_port": 443, "password": "p",
   "tls": {"enabled": true, "server_name": "fi.example.net", "alpn": ["h3"]}, "domain_resolver": "dns-local"},
  {"type": "selector", "tag": "США", "outbounds": ["США-1"], "default": "США-1"},
  {"type": "selector", "tag": "Эстония", "outbounds": ["Эстония-1", "Эстония-gone"], "default": "Эстония-gone"},
  {"type": "selector", "tag": "Финляндия", "outbounds": ["Финляндия-1"], "default": "Финляндия-1"},
  {"type": "selector", "tag": "WG", "outbounds": ["WG-1"], "default": "WG-1"},
  {"type": "urltest", "tag": "Лучший", "outbounds": ["США", "Эстония", "Финляндия"]},
  {"type": "direct", "tag": "direct"}
 ],
 "endpoints": [{"type": "wireguard", "tag": "WG-1", "address": ["10.7.0.2/32"], "private_key": "\(wgPrivate)", "mtu": 1280,
                "peers": [{"address": "wg.example.net", "port": 51820, "public_key": "\(wgPublic)", "allowed_ips": ["0.0.0.0/0", "::/0"]}],
                "domain_resolver": {"server": "dns-local"}}],
 "route": {"default_domain_resolver": {"server": "dns-local", "strategy": "prefer_ipv4"}, "final": "proxy"}}
"""

var written = 0
func write(_ name: String, _ parsed: [ParsedNode], _ configure: (inout TunnelOptions) -> Void = { _ in }) throws {
    try write(name, Subscription(id: 1, name: name, nodes: NodeAssembler.assemble(parsed)), configure)
}

func write(_ name: String, _ subscription: Subscription, _ configure: (inout TunnelOptions) -> Void = { _ in }) throws {
    var options = TunnelOptions()
    configure(&options)
    let config = try ConfigBuilder.build(subscription: subscription, selected: nil, options: options)
    let text = ConfigBuilder.relocateRuleSets(in: config, directory: rules).serialized(pretty: true)
    try text.write(to: output.appendingPathComponent(name + ".json"), atomically: true, encoding: .utf8)
    written += 1
}

for (name, links) in samples {
    try write(name, try links.map(ShareLink.parse))
}
try write("xray-subscription", try ContentImporter.parse(xray).nodes)
// 3.1.2: a panel's own certificate authority written into the Xray config
// (a throwaway one, made for this sample) becomes the server's tls.certificate.
let xrayTrustedCA = #"""
[{"remarks": "Own CA", "outbounds": [{"protocol": "vless", "tag": "proxy",
  "settings": {"vnext": [{"address": "a.example.com", "port": 443, "users": [{"id": "11111111-2222-3333-4444-555555555555", "flow": "xtls-rprx-vision"}]}]},
  "streamSettings": {"network": "tcp", "security": "tls",
                     "tlsSettings": {"serverName": "a.example.com", "fingerprint": "chrome", "certificates": [{"usage": "verify", "certificate": ["-----BEGIN CERTIFICATE-----", "MIIBjDCCATGgAwIBAgIUfQdPLS3bgEmJAM4vqh7LZGiegEEwCgYIKoZIzj0EAwIw", "GzEZMBcGA1UEAwwQdGVzdC1jYS5pbnRlcm5hbDAeFw0yNjExMTQwNzMyMTRaFw0z", "NjExMTEwNzMyMTRaMBsxGTAXBgNVBAMMEHRlc3QtY2EuaW50ZXJuYWwwWTATBgcq", "hkjOPQIBBggqhkjOPQMBBwNCAATDuD8/NfPCJ6FA1L2JLNLILG5H4w+LMOqyntdR", "FO094RV8migkpqY2vU4d9MPskd4jr1o17RfZi3UjYWTcddKmo1MwUTAdBgNVHQ4E", "FgQUrYvAHd3R3unJouY3Qb8DJPip2NowHwYDVR0jBBgwFoAUrYvAHd3R3unJouY3", "Qb8DJPip2NowDwYDVR0TAQH/BAUwAwEB/zAKBggqhkjOPQQDAgNJADBGAiEAvx4a", "b3em2AXxqXhsgCNdthZDYF/muipG1AfLy3PPLaECIQDMJmqv/wICAt38bmcq8QTT", "AeEDfgCZyanTN5lhFUVqBg==", "-----END CERTIFICATE-----"]}]}}}]}]
"""#
try write("xray-trusted-ca", try ContentImporter.parse(xrayTrustedCA).nodes)
// 3.1.2: TLS through Happ's `freedom` fragment helper → the core's fragmentation.
let xrayFragment = #"""
[{"remarks": "Fragment", "outbounds": [
  {"protocol": "vless", "tag": "proxy",
   "settings": {"vnext": [{"address": "a.example.com", "port": 443, "users": [{"id": "11111111-2222-3333-4444-555555555555", "flow": "xtls-rprx-vision"}]}]},
   "streamSettings": {"network": "tcp", "security": "tls", "tlsSettings": {"serverName": "a.example.com", "fingerprint": "chrome"},
                      "sockopt": {"dialerProxy": "fragment"}}},
  {"protocol": "freedom", "tag": "fragment", "settings": {"fragment": {"packets": "tlshello", "length": "100-200", "interval": "10-20"}}}]}]
"""#
try write("xray-fragment", try ContentImporter.parse(xrayFragment).nodes)
// 3.1.2: tests of every server go outside the tunnel.
let allParsed = try samples.flatMap { try $0.1.map(ShareLink.parse) }
try write("server-hosts-direct", allParsed) { options in
    options.serverHosts = ConfigBuilder.serverHosts(of: [Subscription(id: 1, name: "all", nodes: NodeAssembler.assemble(allParsed))])
}
try write("all-together", try samples.flatMap { try $0.1.map(ShareLink.parse) } + ContentImporter.parse(xray).nodes)
try write("no-routing-options", try samples[0].1.map(ShareLink.parse)) { options in
    options.adBlocking = false
    options.bypassRussia = false
    options.bypassPrivate = false
}
let migrated = LegacyMigration.library(from: [LegacyProfile(id: 1, name: "1.x", order: 0, remoteURL: nil, lastUpdated: nil, config: legacy)],
                                        selectedProfileID: 1, preferredTag: "Эстония")
guard let carried = migrated.subscriptions.first, carried.nodes.count == 5 else {
    FileHandle.standardError.write(Data("legacy sample: migration lost servers\n".utf8))
    exit(1)
}
try write("legacy-1x-subscription", carried)
try write("legacy-1x-auto-select", carried) { $0.autoSelect = true }
try write("ad-block-extended", try samples[0].1.map(ShareLink.parse)) { $0.adBlockLevel = .extended }
try write("ad-block-basic", try samples[0].1.map(ShareLink.parse)) { $0.adBlockLevel = .basic }
// 3.7 beta 3–4: the owner's rules and TLS fragmentation for every server.
try write("rules-and-tls-fragment", try samples.filter { !$0.0.hasPrefix("vless-xhttp") && !$0.0.hasPrefix("vless-grpc") }.flatMap { try $0.1.map(ShareLink.parse) }) { options in
    options.rules = [RoutingRule("ozon.ru", .proxy), RoutingRule("music.yandex.ru", .proxy), RoutingRule("yandex.ru", .direct),
                     RoutingRule("пример.рф", .direct), RoutingRule("203.0.113.0/24", .direct), RoutingRule("2001:db8::/32", .proxy)]
    options.tlsFragment = .full
}
// 4.1: rules through servers of other subscriptions beside the connection's own: a
// namesake of it, a provider's balancer, a WireGuard endpoint, and one that is gone.
let ruleLibrary = Library(subscriptions: [
    Subscription(id: 1, name: "own", nodes: NodeAssembler.assemble(try samples[0].1.map(ShareLink.parse))),
    Subscription(id: 2, name: "links", nodes: NodeAssembler.assemble(try samples.flatMap { try $0.1.map(ShareLink.parse) })),
    Subscription(id: 3, name: "xray", nodes: NodeAssembler.assemble(try ContentImporter.parse(xray).nodes)),
])
let ruleServers = ruleLibrary.subscriptions.dropFirst().flatMap { subscription in
    subscription.nodes.filter { $0.type != XrayBacked.type }.map { RuleGroup.ServerKey(subscription: subscription.id, server: $0.id) }
}
guard ruleLibrary.subscriptions[0].nodes.contains(where: { own in ruleServers.contains { $0.server == own.id } }),
      ruleServers.contains(where: { key in ruleLibrary.subscription(key.subscription)?.node(key.server)?.isGroup == true }),
      ruleServers.contains(where: { key in ruleLibrary.subscription(key.subscription)?.node(key.server)?.isEndpoint == true }) else {
    FileHandle.standardError.write(Data("rule servers sample: no namesake, balancer or endpoint among them\n".utf8))
    exit(1)
}
try write("rules-through-servers", ruleLibrary.subscriptions[0]) { options in
    options.rules = ruleServers.enumerated().flatMap { index, key in
        [RoutingRule("site\(index).example", .proxy, via: key), RoutingRule("198.51.100.\(index)", .proxy, via: key)]
    } + [RoutingRule("gone.example", .proxy, via: RuleGroup.ServerKey(subscription: 3, server: "gone")), RoutingRule("own.example", .proxy)]
    options.ruleServers = ruleLibrary.servers(for: options.rules)
}
// 3.8.4: «DNS» — the tunnel's resolver by choice (here AdGuard's, and an own IPv6 one).
try write("tunnel-dns-adguard", try samples[0].1.map(ShareLink.parse)) { $0.dnsServer = TunnelDNS.address("adguard", custom: "") }
try write("tunnel-dns-own-ipv6", try samples[0].1.map(ShareLink.parse)) { $0.dnsServer = TunnelDNS.address("custom", custom: "2606:4700:4700::1111") }
try write("tls-fragment-records", try samples.filter { !$0.0.hasPrefix("vless-xhttp") && !$0.0.hasPrefix("vless-grpc") }.flatMap { try $0.1.map(ShareLink.parse) }) { $0.tlsFragment = .records }
// 3.5.17: a WebSocket path with its own query (a relay's token), to a local
// server, for real traffic by hand.
try write("e2e-local-ws-query", [try ShareLink.parse("vless://11111111-2222-3333-4444-555555555555@127.0.0.1:30443?security=none&type=ws&host=relay.example&path=%2Frelay%3Ftoken%3Dabc%26pool%3Dde#Local WS")])
// 4.1: a rule through a second local server, named as the first, and one whose server is gone —
// `scripts/e2e-rules.py` runs real traffic through it.
let ruleLocal = Library(subscriptions: try [30001, 30002].enumerated().map { index, port in
    Subscription(id: Int64(index + 1), name: "local", nodes: NodeAssembler.assemble([try ShareLink.parse("vless://11111111-2222-3333-4444-555555555555@127.0.0.1:\(port)?security=none#Local")]))
})
try write("e2e-local-rules", ruleLocal.subscriptions[0]) { options in
    options.rules = [RoutingRule("rule.example", .proxy, via: RuleGroup.ServerKey(subscription: 2, server: "Local")),
                     RoutingRule("gone.example", .proxy, via: RuleGroup.ServerKey(subscription: 2, server: "gone")),
                     RoutingRule("own.rule.example", .proxy), RoutingRule("203.0.113.0/24", .proxy, via: RuleGroup.ServerKey(subscription: 2, server: "Local")),
                     // 5.0 beta 8: blocked, but for one name and all but one address of a network that is let through.
                     RoutingRule("shut.example", .block), RoutingRule("open.shut.example", .proxy), RoutingRule("203.0.113.66", .block)]
    options.ruleServers = ruleLocal.servers(for: options.rules)
}
// 5.0 beta 8: «Автовыбор» in the tunnel (`pt-auto`, core/bridge/autogroup) — the server in use and those that stand by: with
// every kind of server among them, on a provider's group, on WireGuard, and with rules through servers of the same group.
func standing(_ name: String, _ library: Library, search: Int? = nil, rules groups: [RuleGroup] = [], known: (AutoChoice.Key) -> ProbeResult? = { _ in nil }) throws {
    guard let subscription = library.activeSubscription, let selected = library.selectedNodeID(in: subscription) else { exit(1) }
    var options = TunnelOptions()
    options.rules = RuleGroup.flatten(groups, subscription: subscription.id, selected: selected, servers: subscription.nodes.map(\.id), keepsOwn: true)
    options.ruleServers = library.servers(for: options.rules)
    options.standbys = library.standbys(of: AutoChoice(), for: options, rules: groups, known: known)
    options.standbysSearch = search
    let config = try ConfigBuilder.build(subscription: ConfigBuilder.tunnelSubscription(subscription, selected: selected, options: options), selected: selected, options: options)
    guard AutoStandbys.servers(in: config).count > 1 else {
        FileHandle.standardError.write(Data("\(name): nobody stands by\n".utf8))
        exit(1)
    }
    try ConfigBuilder.relocateRuleSets(in: config, directory: rules).serialized(pretty: true).write(to: output.appendingPathComponent(name + ".json"), atomically: true, encoding: .utf8)
    written += 1
}
let kinds = Subscription(id: 2, name: "links", nodes: NodeAssembler.assemble(try samples.flatMap { try $0.1.map(ShareLink.parse) }))
let plain = kinds.nodes.filter { !$0.isEndpoint && XrayBacked.promoted($0).type != XrayBacked.type }
for (part, start) in stride(from: 0, to: plain.count, by: AutoStandbys.limit).enumerated() {
    let some = Array(plain[start ..< min(start + AutoStandbys.limit, plain.count)])
    try standing("auto-standbys-\(part + 1)", Library(subscriptions: [ruleLibrary.subscriptions[0], Subscription(id: 2, name: "links", nodes: some)]), search: part == 0 ? AutoChoice.usualInterval : nil)
}
guard let balancer = ruleLibrary.subscriptions[2].nodes.first(where: \.isGroup), let endpoint = kinds.nodes.first(where: \.isEndpoint) else { exit(1) }
for (name, held, id) in [("auto-standbys-group", balancer, ruleLibrary.subscriptions[2].id), ("auto-standbys-endpoint", endpoint, kinds.id)] {
    var library = ruleLibrary
    library.select(node: held.id, in: id)
    try standing(name, library)
}
// Real traffic: `scripts/e2e-auto.py` stops these servers one after another.
let autoLocal = Library(subscriptions: [
    Subscription(id: 1, name: "one", nodes: NodeAssembler.assemble(try [1, 2].map { try ShareLink.parse("vless://11111111-2222-3333-4444-555555555555@127.0.0.1:3000\($0)?security=none#Local \($0)") })),
    Subscription(id: 2, name: "two", nodes: NodeAssembler.assemble([try ShareLink.parse("hysteria2://secret@127.0.0.1:30003?insecure=1&sni=local.example#Local 3"),
                                                                    try ShareLink.parse("vless://11111111-2222-3333-4444-555555555555@127.0.0.1:30004?security=none#Local 4")])),
])
try standing("e2e-local-auto", autoLocal, rules: [RuleGroup(id: "own", name: "own", entries: ["rule.example"], target: .proxy, via: .init(subscription: 1, server: "Local 1"))])
// 5.0 beta 10: with «when there is a faster one».
try standing("e2e-local-auto-faster", autoLocal, search: AutoChoice.usualInterval)
// The server in use is a provider's group of the first and the third.
let autoGroup = ServerNode(id: "Local", name: "Local", outbound: ["type": "urltest", "tag": "Local", "outbounds": ["Local 1", "Local 3"], "interval": "10m"],
                           members: [autoLocal.subscriptions[0].nodes[0].outbound, autoLocal.subscriptions[1].nodes[0].outbound])
try standing("e2e-local-auto-group", Library(subscriptions: [Subscription(id: 1, name: "one", nodes: [autoGroup, autoLocal.subscriptions[0].nodes[1]]),
                                                             Subscription(id: 2, name: "two", nodes: [autoLocal.subscriptions[1].nodes[1]])]))
// 5.0 beta 8: «Цепочка серверов» — every kind of server behind another one, and in front of one; what the app measures them with.
func chain(_ name: String, _ library: Library, _ links: [(RuleGroup.ServerKey, RuleGroup.ServerKey)], rules routes: [RoutingRule] = [], _ configure: (inout TunnelOptions) -> Void = { _ in }) throws {
    var chains = ServerChains()
    for (server, first) in links { chains[server] = first }
    let own = library.subscriptions[0]
    var options = TunnelOptions()
    options.rules = routes
    options.ruleServers = library.servers(for: routes)
    configure(&options)
    options = library.chained(options, on: own, by: chains)
    let config = try ConfigBuilder.build(subscription: ConfigBuilder.tunnelSubscription(own, selected: library.selectedNodeID(in: own), options: options), selected: library.selectedNodeID(in: own), options: options)
    for (name, config) in [(name, config)] + (name.hasPrefix("e2e") ? [] : [(name + "-app", try ConfigBuilder.probe(subscription: own, options: options))]) {
        try ConfigBuilder.relocateRuleSets(in: config, directory: rules).serialized(pretty: true).write(to: output.appendingPathComponent(name + ".json"), atomically: true, encoding: .utf8)
        written += 1
    }
}
let near = Subscription(id: 1, name: "near", nodes: NodeAssembler.assemble([try ShareLink.parse("vless://11111111-2222-3333-4444-555555555555@near.example.org:443?security=tls&sni=near.example.org#Near")]))
let chainKinds = Library(subscriptions: [near] + ruleLibrary.subscriptions.dropFirst())
let nearKey = RuleGroup.ServerKey(subscription: 1, server: "Near")
let behind = ruleServers.filter { key in chainKinds.subscription(key.subscription).flatMap { subscription in subscription.node(key.server).map(subscription.takesFirst) } == true }
// Behind another one: as the servers of rules, all of them at once.
try chain("chain-behind", chainKinds, behind.map { ($0, nearKey) }, rules: behind.enumerated().map { RoutingRule("site\($0.offset).example", .proxy, via: $0.element) })
// In front of one: the same servers' own, each before a rule's.
let farther = Library(subscriptions: chainKinds.subscriptions + [Subscription(id: 4, name: "far", nodes: NodeAssembler.assemble(try behind.indices.map {
    try ShareLink.parse("vless://11111111-2222-3333-4444-555555555555@far\($0).example.org:443?security=tls&sni=far.example.org#Far \($0)")
}))])
let far = farther.subscriptions[3].nodes.map { RuleGroup.ServerKey(subscription: 4, server: $0.id) }
try chain("chain-first", farther, Array(zip(far, behind)), rules: far.enumerated().map { RoutingRule("site\($0.offset).example", .proxy, via: $0.element) }) { $0.tlsFingerprint = "safari" }
// Real traffic: `scripts/e2e-ways.py`. The second servers are known by names only the first one can tell.
let chainLocal = { (held: String) throws -> Library in
    var nodes = NodeAssembler.assemble([try ShareLink.parse("vless://11111111-2222-3333-4444-555555555555@exit.example:30002?security=tls&sni=local.example&allowInsecure=1#Exit"),
                                        try ShareLink.parse("hysteria2://secret@udp.example:30003?insecure=1&sni=local.example#Udp"),
                                        try ShareLink.parse("wireguard://\(TextCoding.percentEncode(wgPrivate))@guard.example:30004?publickey=\(TextCoding.percentEncode(wgPublic))&address=10.7.0.2&mtu=1280#Guard")])
    nodes[2].outbound["listen_port"] = 30009
    nodes.append(ServerNode(id: "Group", name: "Group", outbound: ["type": "urltest", "tag": "Group", "outbounds": ["Group · 1", "Group · 2"], "interval": "10m"],
                            members: nodes.prefix(2).enumerated().map { index, node in
                                var member = node.outbound
                                member["tag"] = .string("Group · \(index + 1)")
                                return member
                            }))
    var library = Library(subscriptions: [Subscription(id: 1, name: "own", nodes: nodes),
                                          Subscription(id: 2, name: "first", nodes: NodeAssembler.assemble([try ShareLink.parse("vless://11111111-2222-3333-4444-555555555555@127.0.0.1:30001?security=none#Near")]))])
    library.select(node: held, in: 1)
    return library
}
for (name, held) in [("", "Exit"), ("-udp", "Udp"), ("-guard", "Guard"), ("-group", "Group")] {
    let first = RuleGroup.ServerKey(subscription: 2, server: "Near")
    var links = [(RuleGroup.ServerKey(subscription: 1, server: held), first), (.init(subscription: 1, server: "Udp"), first)]
    var routes = [RoutingRule("near.example", .proxy, via: first), RoutingRule("udp.rule.example", .proxy, via: .init(subscription: 1, server: "Udp"))]
    // A rule's server whose first one is gone: its sites must open by no other way.
    if held != "Exit" {
        links.append((.init(subscription: 1, server: "Exit"), .init(subscription: 2, server: "gone")))
        routes.append(RoutingRule("shut.example", .proxy, via: .init(subscription: 1, server: "Exit")))
    }
    try chain("e2e-local-chain" + name, try chainLocal(held), links, rules: routes)
}
// 5.0 beta 8: «Режим трафика», the owner's rules put aside; and «Общий отпечаток TLS» for every kind of server.
for (name, mode) in [("vpn", TrafficMode.vpn), ("direct", .direct)] {
    try write("tunnel-mode-" + name, ruleLibrary.subscriptions[0]) { options in
        options.rules = [RoutingRule("bank.example", .direct), RoutingRule("far.example", .proxy, via: ruleServers[0]), RoutingRule("shut.example", .block), RoutingRule("open.shut.example", .proxy)]
        options.ruleServers = ruleLibrary.servers(for: options.rules)
        options.subscriptionHosts = ["panel.example.org"]
        options = options.following(mode)
    }
}
for (name, mode) in [("vpn", TrafficMode.vpn), ("direct", .direct)] {
    try write("e2e-local-mode-" + name, ruleLocal.subscriptions[0]) { options in
        options.rules = [RoutingRule("bank.example", .direct), RoutingRule("rule.example", .proxy, via: .init(subscription: 2, server: "Local")), RoutingRule("shut.example", .block), RoutingRule("open.shut.example", .proxy)]
        options.ruleServers = ruleLocal.servers(for: options.rules)
        options = options.following(mode)
    }
}
// Without the servers of Xray-core: the check in CI runs plain sing-box on it.
let allPlain = Subscription(id: 1, name: "all", nodes: NodeAssembler.assemble(try samples.flatMap { try $0.1.map(ShareLink.parse) } + ContentImporter.parse(xray).nodes)
    .filter { XrayBacked.promoted($0).type != XrayBacked.type && !$0.members.contains { $0["type"]?.stringValue == XrayBacked.type } })
for name in ServerDraft.fingerprints { try write("tls-fingerprint-" + name, allPlain) { $0.tlsFingerprint = name } }
// 5.0 beta 9: one of its own for every server, each of them in turn, and none at all.
let ownChoices = ServerDraft.fingerprints + [CommonFingerprint.none]
for name in ["own", CommonFingerprint.none] {
    try write("tls-fingerprint-" + name, allPlain) { options in
        options.tlsFingerprint = "safari"
        for (index, node) in allPlain.nodes.enumerated() {
            options.ownFingerprints[.init(subscription: 1, server: node.id)] = name == "own" ? ownChoices[index % ownChoices.count] : name
        }
    }
}
// 5.0 beta 8: a network without the VPN; the rules, the blocking and the panels stay.
try write("tunnel-network-direct", try samples[0].1.map(ShareLink.parse)) { options in
    options.direct = true
    options.rules = [RoutingRule("bank.example", .proxy), RoutingRule("shut.example", .block)]
    options.subscriptionHosts = ["panel.example.org"]
}
// 5.0 beta 5: the core refuses the second rule's server (a REALITY key that is none, past the parser's own check), and the
// VPN would not start. What the extension then runs: that server closed, the first rule's as it was. The refused
// configuration is no sample (`refused`, not `json`).
var broken = NodeAssembler.assemble([try ShareLink.parse("vless://11111111-2222-3333-4444-555555555555@127.0.0.1:30003?security=none#Broken")])
broken[0].outbound["tls"] = ["enabled": true, "server_name": "example.com", "utls": ["enabled": true, "fingerprint": "chrome"],
                             "reality": ["enabled": true, "public_key": "bm90LWEta2V5", "short_id": "01"]]
let ruleRefused = Library(subscriptions: ruleLocal.subscriptions + [Subscription(id: 3, name: "broken", nodes: broken)])
var refusedOptions = TunnelOptions()
refusedOptions.rules = [RoutingRule("rule.example", .proxy, via: RuleGroup.ServerKey(subscription: 2, server: "Local")),
                        RoutingRule("gone.example", .proxy, via: RuleGroup.ServerKey(subscription: 3, server: "Broken")),
                        RoutingRule("own.rule.example", .proxy), RoutingRule("203.0.113.0/24", .proxy, via: RuleGroup.ServerKey(subscription: 2, server: "Local"))]
refusedOptions.ruleServers = ruleRefused.servers(for: refusedOptions.rules)
let refused = try ConfigBuilder.build(subscription: ruleRefused.subscriptions[0], selected: nil, options: refusedOptions)
for (name, config) in [("e2e-local-rules.refused", refused),
                       ("e2e-local-rules-closed.json", RuleServers.closing(["rule:3:Broken"], config: refused, xray: nil).config)] {
    try ConfigBuilder.relocateRuleSets(in: config, directory: rules).serialized(pretty: true).write(to: output.appendingPathComponent(name), atomically: true, encoding: .utf8)
}
written += 1
// The same for the servers of other kinds: without the balancer, without the endpoints, without any.
var manyOptions = TunnelOptions()
manyOptions.rules = ruleServers.enumerated().map { RoutingRule("site\($0.offset).example", .proxy, via: $0.element) }
manyOptions.ruleServers = ruleLibrary.servers(for: manyOptions.rules)
let many = try ConfigBuilder.build(subscription: ruleLibrary.subscriptions[0], selected: nil, options: manyOptions)
let ways = RuleServers.ways(in: many)
for (name, closed) in [("groups", ways.filter { way in RuleServers.key(ofTag: way).flatMap { ruleLibrary.subscription($0.subscription)?.node($0.server) }?.isGroup == true }),
                       ("endpoints", ways.filter { way in RuleServers.key(ofTag: way).flatMap { ruleLibrary.subscription($0.subscription)?.node($0.server) }?.isEndpoint == true }), ("all", ways)] {
    guard !closed.isEmpty else { exit(1) }
    try ConfigBuilder.relocateRuleSets(in: RuleServers.closing(closed, config: many, xray: nil).config, directory: rules).serialized(pretty: true)
        .write(to: output.appendingPathComponent("rules-closed-\(name).json"), atomically: true, encoding: .utf8)
    written += 1
}
try write("auto-select", try samples.prefix(3).flatMap { try $0.1.map(ShareLink.parse) }) { $0.autoSelect = true }
// What the app's own core measures servers with, without the VPN.
for (name, subscription) in [("probe-all-together", Subscription(id: 1, name: "all", nodes: NodeAssembler.assemble(try samples.flatMap { try $0.1.map(ShareLink.parse) } + ContentImporter.parse(xray).nodes))),
                             ("probe-legacy-1x", carried)] {
    let text = try ConfigBuilder.probe(subscription: subscription, options: TunnelOptions()).serialized(pretty: true)
    try text.write(to: output.appendingPathComponent(name + ".json"), atomically: true, encoding: .utf8)
    written += 1
}
// 3.2.7: the kill switch's way out for the app's tests — the tunnel's loopback
// inbound and the probe configuration dialling every server through it.
let probeExit = ProbeExit(port: 34567, username: "probe", password: "secret")
// Without Xray-backed servers: the check in CI runs plain sing-box on it.
let exitSubscription = Subscription(id: 1, name: "all", nodes: NodeAssembler.assemble(try samples.flatMap { try $0.1.map(ShareLink.parse) })
    .map(XrayBacked.promoted).filter { $0.type != XrayBacked.type })
try ConfigBuilder.relocateRuleSets(in: try ConfigBuilder.build(subscription: exitSubscription, selected: nil, options: TunnelOptions(), probeExit: probeExit), directory: rules)
    .serialized(pretty: true).write(to: output.appendingPathComponent("tunnel-probe-exit.json"), atomically: true, encoding: .utf8)
try ConfigBuilder.probe(subscription: exitSubscription, options: TunnelOptions(), exit: probeExit)
    .serialized(pretty: true).write(to: output.appendingPathComponent("probe-exit-app.json"), atomically: true, encoding: .utf8)
written += 2
// Servers only Xray-core runs: the sing-box side (SOCKS hops) and the Xray side.
let xrayOnly = #"""
[{"remarks": "Sudoku", "outbounds": [
   {"tag": "proxy", "protocol": "vless", "settings": {"vnext": [{"address": "s.example.net", "port": 443, "users": [{"id": "11111111-2222-3333-4444-555555555555", "encryption": "none", "flow": "xtls-rprx-vision"}]}]},
    "streamSettings": {"network": "raw", "security": "reality", "realitySettings": {"serverName": "www.apple.com", "publicKey": "\#(key)", "shortId": "ab12", "fingerprint": "chrome"},
      "finalmask": {"tcp": [{"type": "sudoku", "settings": {"password": "mask"}}]}}},
   {"tag": "direct", "protocol": "freedom"}]},
 {"remarks": "Header", "outbounds": [
   {"tag": "proxy", "protocol": "vless", "settings": {"vnext": [{"address": "h.example.net", "port": 443, "users": [{"id": "11111111-2222-3333-4444-555555555555", "encryption": "none"}]}]},
    "streamSettings": {"network": "xhttp", "security": "tls", "tlsSettings": {"serverName": "h.example.net"}, "xhttpSettings": {"path": "/x"},
      "finalmask": {"tcp": [{"type": "header-custom", "settings": {"clients": [[{"packet": [1, 2, 3]}]], "servers": [[{"packet": [4, 5, 6]}]]}}]}}}]},
 {"remarks": "Plain", "outbounds": [
   {"tag": "proxy", "protocol": "trojan", "settings": {"servers": [{"address": "t.example.net", "port": 443, "password": "pw"}]}, "streamSettings": {"security": "tls"}}]}]
"""#
let xraySubscription = Subscription(id: 9, name: "xray-only", nodes: NodeAssembler.assemble(try ContentImporter.parse(xrayOnly).nodes))
guard xraySubscription.nodes.filter({ $0.type == XrayBacked.type }).count == 2 else {
    FileHandle.standardError.write(Data("xray-only sample: the two masked servers did not become Xray-backed\n".utf8))
    exit(1)
}
try write("xray-only-servers", xraySubscription)
// 3.3 beta 2 (PT-01): sing-box's side goes into the Xray instance in the same
// process (`xray-local`, checked by the bridge's tests, which register the type);
// the Xray side has no inbounds (loaded by Xray-core in the bridge's tests).
for (name, instance) in [("tunnel", XrayBacked.tunnelInstance), ("app", XrayBacked.appInstance(xraySubscription.id))] {
    let config = name == "tunnel" ? try ConfigBuilder.build(subscription: xraySubscription, selected: nil, options: TunnelOptions())
        : try ConfigBuilder.probe(subscription: xraySubscription, options: TunnelOptions())
    let runtime = ConfigBuilder.xrayRuntime(subscription: xraySubscription, instance: instance)!
    let hops = (config["outbounds"]?.arrayValue ?? []).filter { $0["type"]?.stringValue == XrayBacked.localType }
    guard runtime["inbounds"] == nil, hops.count == 2, hops.allSatisfy({ $0["instance"]?.stringValue == instance }) else {
        FileHandle.standardError.write(Data("xray runtime: sing-box's hops do not go into the instance in the same process\n".utf8))
        exit(1)
    }
    try runtime.serialized(pretty: true).write(to: output.appendingPathComponent("xray-runtime-\(name).json"), atomically: true, encoding: .utf8)
    try ConfigBuilder.relocateRuleSets(in: config, directory: rules).serialized(pretty: true).write(to: output.appendingPathComponent("xray-hops-\(name).json"), atomically: true, encoding: .utf8)
    written += 2
}
print("written \(written) configurations to \(output.path)")
