import XCTest
@testable import TunnelCore

final class SiteRouteTests: XCTestCase {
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

    private func site(_ site: String, _ route: String = "a") -> SiteRoute { SiteRoute(site: site, route: route) }

    func testShownWithoutReset() {
        let counted = [site("x.test"): Int64(5), site("", "b"): 7, site("empty.test"): 0]
        XCTAssertEqual(SiteRoute.shown(counted, since: [:], names: [:]), [site("x.test"): 5, site("", "b"): 7])
        // An address counted before its name was seen goes under the name.
        XCTAssertEqual(SiteRoute.shown([site("10.0.0.1"): 5, site("x.test"): 1], since: [:], names: ["10.0.0.1": "x.test"]), [site("x.test"): 6])
    }

    func testShownSinceReset() {
        let base = [site("x.test"): Int64(100), site("x.test", "b"): 10, site("y.test"): 40, site(""): 20]
        // y.test was left to its route since: its 40 are among the 75 without a name.
        let counted = [site("x.test"): Int64(130), site("x.test", "b"): 10, site(""): 75, site("z.test"): 3]
        XCTAssertEqual(SiteRoute.shown(counted, since: base, names: [:]), [site("x.test"): 30, site(""): 15, site("z.test"): 3])
        XCTAssertEqual(SiteRoute.shown(base, since: base, names: [:]), [:])
        // Counted under its address at the reset, under its name now.
        XCTAssertEqual(SiteRoute.shown([site("x.test"): 9], since: [site("10.0.0.1"): 4], names: ["10.0.0.1": "x.test"]), [site("x.test"): 5])
        // What the base has and nothing counted has (another core) leaves the rest alone.
        XCTAssertEqual(SiteRoute.shown([site("x.test", "b"): 9, site("", "a"): 1], since: [site("y.test"): 4], names: [:]), [site("x.test", "b"): 9])
    }
}
