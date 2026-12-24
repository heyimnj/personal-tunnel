import XCTest
@testable import TunnelCore

final class SiteCarryTests: XCTestCase {
    /// The same names as in the core's own test (`TestFoldSiteLX`, core/patches/0009).
    func testSitesOfHosts() {
        let sites = [
            "rr5---sn-abc.googlevideo.com": "googlevideo.com",
            "example.com": "example.com",
            "WWW.Example.COM.": "example.com",
            "news.bbc.co.uk": "bbc.co.uk",
            "bbc.co.uk": "bbc.co.uk",
            "co.uk": "co.uk",
            "a.b.shop.spb.ru": "shop.spb.ru",
            "api.vk.com": "vk.com",
            "1.2.3.4.sslip.io": "sslip.io",
            "localhost": "localhost",
            "17.253.39.134": "apple.com",
            "17track.net": "17track.net",
            "142.250.1.1": "142.250.1.1",
            "2a00:1450:4010::71": "2a00:1450:4010::71",
            "": "",
        ]
        for (host, site) in sites {
            XCTAssertEqual(SiteName.fold(host), site, host)
            XCTAssertEqual(SiteName.fold(SiteName.fold(host)), site, host)
        }
    }

    func testRoutes() {
        XCTAssertEqual(RouteKey.of(inbound: "tun-in", outboundType: "vless", outbound: "Эстония · 1"), "Эстония · 1")
        XCTAssertEqual(RouteKey.of(inbound: "tun-in", outboundType: "direct", outbound: "direct"), RouteKey.direct)
        XCTAssertEqual(RouteKey.of(inbound: "tun-in", outboundType: "dns", outbound: ""), RouteKey.dns)
        XCTAssertEqual(RouteKey.of(inbound: ProbeExit.inboundTag, outboundType: "direct", outbound: "direct"), RouteKey.probes)
        XCTAssertEqual(RouteKey.of(inbound: "tun-in", outboundType: "", outbound: ""), "")
    }

    private let first = """
    [{"inbound":"tun-in","type":"vless","outbound":"Эстония · 1","up":5,"down":45},
     {"inbound":"tun-in","type":"vless","outbound":"Эстония · 1","site":"example.com","up":10,"down":990},
     {"inbound":"tun-in","type":"direct","outbound":"direct","site":"example.com","down":300},
     {"inbound":"tun-in","type":"dns","down":7},
     {"inbound":"probe-in","type":"vless","outbound":"Эстония · 2","up":4},
     {"inbound":"tun-in","site":"no-way-out.test","up":9}]
    """

    func testAddsEveryInstance() {
        let start = TrafficCarry(started: 100)
        let one = start.adding(up: 28, down: 1_342)
        let carried = SiteCarry(started: 100).adding(core: first, carry: one)
        XCTAssertEqual(carried.started, 100)
        XCTAssertEqual(carried.generation, 1)
        XCTAssertEqual(carried.routes, ["Эстония · 1": 1_050, RouteKey.direct: 300, RouteKey.dns: 7, RouteKey.probes: 4])
        XCTAssertEqual(carried.sites, [
            SiteRoute(site: "", route: "Эстония · 1"): 50,
            SiteRoute(site: "example.com", route: "Эстония · 1"): 1_000,
            SiteRoute(site: "example.com", route: RouteKey.direct): 300,
        ])
        let two = one.adding(up: 1, down: 1)
        let both = carried.adding(core: #"[{"inbound":"tun-in","type":"vless","outbound":"Литва","site":"example.com","up":1,"down":1}]"#, carry: two)
        XCTAssertEqual(both.generation, 2)
        XCTAssertEqual(both.routes["Литва"], 2)
        XCTAssertEqual(both.sites[SiteRoute(site: "example.com", route: "Эстония · 1")], 1_000)
        // Nothing from the core: the totals still move on, the breakdown stays.
        let three = both.adding(core: "", carry: two.adding(up: 1, down: 0))
        XCTAssertEqual(three.generation, 3)
        XCTAssertEqual(three.routes, both.routes)
        // Another session starts from nothing.
        let other = both.adding(core: first, carry: TrafficCarry(started: 200).adding(up: 1, down: 0))
        XCTAssertEqual(other, SiteCarry(started: 200).adding(core: first, carry: TrafficCarry(started: 200, generation: 1)))
    }

    func testKeepsTheBiggestSites() {
        let entries = (0 ..< 700).map { #"{"inbound":"tun-in","type":"vless","outbound":"s\#($0 % 2)","site":"site\#($0).test","down":\#($0 + 1)}"# }
        let carried = SiteCarry(started: 1).adding(core: "[" + entries.joined(separator: ",") + "]", carry: TrafficCarry(started: 1, generation: 1))
        XCTAssertEqual(carried.sites.keys.filter { !$0.site.isEmpty }.count, SiteCarry.limit)
        XCTAssertEqual(carried.sites[SiteRoute(site: "site699.test", route: "s1")], 700)
        XCTAssertNil(carried.sites[SiteRoute(site: "site0.test", route: "s0")])
        XCTAssertEqual(carried.sites.values.reduce(0, +), 700 * 701 / 2)
        XCTAssertEqual(carried.routes.values.reduce(0, +), 700 * 701 / 2)
    }

    func testStored() throws {
        let carried = SiteCarry(started: 100).adding(core: first, carry: TrafficCarry(started: 100, generation: 4))
        let data = try XCTUnwrap(carried.encoded)
        XCTAssertEqual(SiteCarry(encoded: data), carried)
        XCTAssertEqual(SiteCarry(encoded: try XCTUnwrap(SiteCarry(started: 5).encoded)), SiteCarry(started: 5))
        XCTAssertNil(SiteCarry(encoded: Data()))
        XCTAssertNil(SiteCarry(encoded: Data(#"{"started":1,"generation":1,"routes":["a"],"bytes":[1],"sites":["x"],"siteRoutes":[3],"siteBytes":[1]}"#.utf8)))
    }
}
