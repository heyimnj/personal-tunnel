@testable import TunnelCore
import XCTest
#if os(macOS)
import Darwin
#endif

/// 5.0 beta 11: what came first after the phone woke, in the extension's hourly `[wake]` line.
final class WakeWatchTests: XCTestCase {
    private typealias Connection = WakeLook.Connection

    private func look(_ awake: Double, slept: Double = 0, _ connections: [Connection] = [], sent: (UInt64, UInt64) = (0, 0),
                      received: (UInt64, UInt64) = (0, 0), datagrams: Bool = false) -> WakeLook {
        WakeLook(slept: slept, awake: awake, connections: connections, sent: .init(packets: sent.0, bytes: sent.1),
                 received: .init(packets: received.0, bytes: received.1), datagrams: datagrams)
    }

    private let open = [WakeLook.Connection(number: 9, port: 50_001, packets: 40, bytes: 30_000),
                        WakeLook.Connection(number: 12, port: 50_002, packets: 7, bytes: 5_100)]

    func testWhatCameFirst() {
        let before = look(10, open, sent: (100, 9_000), received: (90, 80_000), datagrams: true)
        func first(_ change: (inout WakeLook) -> Void) -> WakeLook.First? {
            var next = before
            change(&next)
            return before.first(before: next)
        }
        XCTAssertNil(first { _ in })
        XCTAssertEqual(first { $0.connections[1].packets += 1; $0.connections[1].bytes += 517 }, .data)
        // The server asks whether the phone is still there.
        XCTAssertEqual(first { $0.connections[0].packets += 1 }, .empty)
        XCTAssertEqual(first { $0.connections.removeLast() }, .closed)
        XCTAssertEqual(first { $0.connections = [] }, .closed)
        // The number has gone to another connection.
        XCTAssertEqual(first { $0.connections[1].port = 50_003 }, .closed)
        // A new one says nothing about who began.
        XCTAssertNil(first { $0.connections.insert(.init(number: 10, port: 50_004, packets: 3, bytes: 900), at: 1) })
        // Data tells more than an end or an empty packet.
        XCTAssertEqual(first { $0.connections.removeFirst(); $0.connections[0].packets += 2; $0.connections[0].bytes += 60 }, .data)
        // The data went on to an app, and the phone's system answered for it.
        XCTAssertEqual(first { $0.connections[0].packets += 1; $0.connections[0].bytes += 300; $0.received.packets += 1; $0.received.bytes += 340
                $0.sent.packets += 1; $0.sent.bytes += 52 }, .data)
        // An app opens a connection, asks DNS, sends on an open one.
        XCTAssertEqual(first { $0.sent.packets += 1; $0.sent.bytes += 64 }, .phone)
        XCTAssertEqual(first { $0.sent.packets += 1; $0.sent.bytes += 64; $0.received.packets += 1; $0.received.bytes += 60 }, .phone)
        XCTAssertEqual(first { $0.sent.packets += 3; $0.sent.bytes += 700; $0.received.packets += 2; $0.received.bytes += 104 }, .phone)
        // Both by the time of the look.
        XCTAssertEqual(first { $0.sent.packets += 1; $0.sent.bytes += 400; $0.connections[0].packets += 1 }, .unclear)
        // No TCP connection brought it: UDP.
        XCTAssertEqual(first { $0.received.packets += 1; $0.received.bytes += 120 }, .data)
        XCTAssertEqual(first { $0.received.packets += 2; $0.received.bytes += 240; $0.sent.packets += 1; $0.sent.bytes += 56 }, .data)
        // Counts that began again (another interface after a reload).
        XCTAssertNil(first { $0.sent = .init(); $0.received = .init() })
    }

    func testAPacketOfTheTunnelItselfIsNotFromOutside() {
        let before = look(10, open, received: (90, 80_000))
        var next = before
        next.received = .init(packets: 91, bytes: 80_052)
        XCTAssertNil(before.first(before: next))
    }

    func testAWakeIsCountedOnce() {
        var watch = WakeWatch()
        XCTAssertFalse(watch.look(look(1)))
        watch.begin(look(100, open))
        XCTAssertTrue(watch.look(look(100.25, open)))
        // What came before the phone was asleep does not count.
        var later = open
        later[0].packets += 1
        XCTAssertTrue(watch.look(look(100.5, later)))
        // 74 s of sleep; the first look after it finds nothing yet, the second a packet.
        XCTAssertTrue(watch.look(look(100.75, slept: 74, later)))
        var after = later
        after[1].packets += 1
        XCTAssertFalse(watch.look(look(101, slept: 74, after)))
        XCTAssertFalse(watch.look(look(101.25, slept: 74, open)))
        XCTAssertEqual([watch.empty, watch.data, watch.closed, watch.phone, watch.nothing, watch.unclear], [1, 0, 0, 0, 0, 0])
        XCTAssertEqual(watch.sleeps, [0, 0, 1, 0])
    }

    func testNothingWithinASecond() {
        var watch = WakeWatch()
        watch.begin(look(100, open, datagrams: true))
        for step in 0 ..< 4 { XCTAssertTrue(watch.look(look(100.25 + Double(step) * 0.25, slept: 9, open, datagrams: true)), "\(step)") }
        XCTAssertFalse(watch.look(look(101.25, slept: 9, open, datagrams: true)))
        // Later than that it is something else.
        XCTAssertFalse(watch.look(look(101.5, slept: 9, [], sent: (5, 900))))
        XCTAssertEqual([watch.nothing, watch.nothingButDatagrams, watch.phone, watch.closed], [1, 1, 0, 0])
        XCTAssertEqual(watch.sleeps, [1, 0, 0, 0])
    }

    func testAsleepAgainBeforeTheSecondIsOver() {
        var watch = WakeWatch()
        watch.begin(look(100, open))
        XCTAssertTrue(watch.look(look(100.25, slept: 30, open)))
        // iOS says so: the first wake came to nothing, the second to a request.
        watch.begin(look(100.5, slept: 30, open))
        XCTAssertFalse(watch.look(look(100.75, slept: 400, open, sent: (1, 64))))
        XCTAssertEqual([watch.nothing, watch.phone], [1, 1])
        XCTAssertEqual(watch.sleeps, [0, 1, 0, 1])
        // And without a word from iOS.
        watch = WakeWatch()
        watch.begin(look(100, open))
        XCTAssertTrue(watch.look(look(100.25, slept: 30, open)))
        XCTAssertFalse(watch.look(look(100.5, slept: 50, [])))
        XCTAssertEqual([watch.nothing, watch.closed], [1, 1])
        XCTAssertEqual(watch.sleeps, [0, 2, 0, 0])
    }

    /// The looks end by themselves when the phone stays awake; what the next one finds has no order.
    func testLooksEndWhenThePhoneStaysAwake() {
        var watch = WakeWatch()
        watch.begin(look(0, open))
        var looks = 1
        while watch.look(look(Double(looks) * WakeWatch.step, open)) { looks += 1 }
        XCTAssertEqual(looks, WakeWatch.limit)
        XCTAssertFalse(watch.look(look(20, open)))
        XCTAssertEqual(watch, { var same = WakeWatch(); same.begin(look(20, open)); _ = same.take(minutes: 1, battery: []); return watch }())
        XCTAssertFalse(watch.look(look(45, slept: 120, [])))
        XCTAssertEqual([watch.unclear, watch.closed], [1, 0])
        // Nothing at all by then is nothing.
        watch.begin(look(50, slept: 120, open))
        while watch.look(look(50 + Double(looks) * WakeWatch.step, slept: 120, open)) { looks += 1 }
        XCTAssertTrue(watch.look(look(90, slept: 300, open)))
        XCTAssertFalse(watch.look(look(91, slept: 300, open)))
        XCTAssertEqual([watch.unclear, watch.nothing], [1, 1])
    }

    func testTheLine() {
        var watch = WakeWatch()
        var battery = BatteryNote()
        let start = Date(timeIntervalSince1970: 1_798_000_000)
        battery.note(level: 0.9, charging: true, now: start)
        battery.note(level: 0.9, charging: false, now: start.addingTimeInterval(600))
        battery.note(level: 0.8500001, charging: false, now: start.addingTimeInterval(1_200))
        battery.note(level: 0.85, charging: false, now: start.addingTimeInterval(3_000))
        var slept = 0.0
        for (index, sleep) in [5.0, 74, 80, 30, 900].enumerated() {
            watch.begin(look(Double(index) * 10, slept: slept, open, datagrams: index == 3))
            slept += sleep
            var next = look(Double(index) * 10 + 0.2, slept: slept, open)
            switch index {
            case 0: next.connections[0].packets += 1
            case 1: next.sent = .init(packets: 2, bytes: 300)
            case 2: next.connections[0].bytes += 1
            case 3: next.awake += 0; _ = watch.look(next); next.awake += 1
            default: next.connections = []
            }
            XCTAssertFalse(watch.look(next), "\(index)")
        }
        let line = watch.take(minutes: 60.1, battery: battery.take(now: start.addingTimeInterval(3_600)))
        XCTAssertEqual(line, "[wake] за 60 мин: пробуждений 5, первым пришло: снаружи 3 (данные 1, пустой пакет 1, закрытие 1), с телефона 1, "
            + "ничего за секунду 1 (при открытом UDP 1), не разобрать 0; сон до 15 с 1, до минуты 1, до 5 минут 2, дольше 1; "
            + "батарея 85 %, держится 40 мин, на зарядке 10 мин")
        XCTAssertTrue(TunnelEvents.isHourly("2027-01-03T01:00:00Z " + line))
        // Nothing in it looks like an address or a name.
        XCTAssertEqual(Redactor.forSharing(line, hosts: []), line)
        // The next hour begins at nothing; the battery stands as it stood.
        XCTAssertEqual(watch.take(minutes: 60, battery: battery.take(now: start.addingTimeInterval(7_200))),
                       "[wake] за 60 мин: пробуждений 0, первым пришло: снаружи 0 (данные 0, пустой пакет 0, закрытие 0), с телефона 0, "
                           + "ничего за секунду 0 (при открытом UDP 0), не разобрать 0; сон до 15 с 0, до минуты 0, до 5 минут 0, дольше 0; "
                           + "батарея 85 %, держится 100 мин, на зарядке 0 мин")
        battery.note(level: -1, charging: false, now: start)
        XCTAssertEqual(battery.take(now: start), ["—", "—", "0"])
    }

    func testTheLineIsTranslated() {
        let saved = (CoreText.translate, CoreText.russian)
        defer { CoreText.translate = saved.0; CoreText.russian = saved.1 }
        var watch = WakeWatch()
        let line = watch.take(minutes: 60, battery: ["85 %", "140", "0"])
        CoreText.translate = { $0.hasPrefix("[wake]") ? "[wake] %@ min: woke %@ times, outside %@ %@ %@ %@, phone %@, nothing %@ %@, unclear %@; slept %@ %@ %@ %@; battery %@ %@ %@" : $0 }
        CoreText.russian = false
        XCTAssertEqual(TunnelText.localize("2027-01-03T01:00:00Z " + line),
                       "2027-01-03T01:00:00Z [wake] 60 min: woke 0 times, outside 0 0 0 0, phone 0, nothing 0 0, unclear 0; slept 0 0 0 0; battery 85 % 140 0")
    }
}

#if os(macOS)
/// The counts of the system itself: Apple's kernel is the same on a Mac.
final class WakeLookOnAMacTests: XCTestCase {
    /// An address of this Mac that is not 127.0.0.1: connections to it are as those to a server.
    private func ownAddress() throws -> in_addr {
        var list: UnsafeMutablePointer<ifaddrs>?
        XCTAssertEqual(getifaddrs(&list), 0)
        defer { freeifaddrs(list) }
        var next = list
        while let entry = next {
            next = entry.pointee.ifa_next
            guard let address = entry.pointee.ifa_addr, address.pointee.sa_family == UInt8(AF_INET), entry.pointee.ifa_flags & UInt32(IFF_LOOPBACK) == 0 else { continue }
            return address.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee.sin_addr }
        }
        throw XCTSkip("no address")
    }

    private func pair(_ address: in_addr) -> (phone: Int32, server: Int32) {
        let listener = socket(AF_INET, SOCK_STREAM, 0)
        defer { close(listener) }
        var name = sockaddr_in()
        name.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        name.sin_family = sa_family_t(AF_INET)
        name.sin_addr = address
        var size = socklen_t(MemoryLayout<sockaddr_in>.size)
        let phone = socket(AF_INET, SOCK_STREAM, 0)
        withUnsafeMutablePointer(to: &name) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                XCTAssertEqual(bind(listener, $0, size), 0)
                XCTAssertEqual(listen(listener, 8), 0)
                XCTAssertEqual(getsockname(listener, $0, &size), 0)
                XCTAssertEqual(connect(phone, $0, size), 0)
            }
        }
        return (phone, accept(listener, nil, nil))
    }

    private func look(_ number: Int32) -> WakeLook {
        var look = WakeLook.now(interface: 0)
        look.connections.removeAll { $0.number != number }
        return look
    }

    func testWhatTheServerSends() throws {
        let (phone, server) = pair(try ownAddress())
        defer { close(phone) }
        usleep(50_000)
        let start = look(phone)
        XCTAssertEqual(start.connections.count, 1)
        XCTAssertNil(start.first(before: look(phone)))

        // The phone's own data and the server's receipt for it are no news from outside.
        XCTAssertEqual(send(phone, "hello", 5, 0), 5)
        usleep(50_000)
        XCTAssertNil(start.first(before: look(phone)))

        XCTAssertEqual(send(server, "hello", 5, 0), 5)
        usleep(50_000)
        let data = look(phone)
        XCTAssertEqual(start.first(before: data), .data)

        // «Still there?» after a second of silence, every second.
        var on: Int32 = 1
        let size = socklen_t(MemoryLayout<Int32>.size)
        XCTAssertEqual(setsockopt(server, IPPROTO_TCP, TCP_KEEPALIVE, &on, size), 0)
        XCTAssertEqual(setsockopt(server, IPPROTO_TCP, TCP_KEEPINTVL, &on, size), 0)
        XCTAssertEqual(setsockopt(server, SOL_SOCKET, SO_KEEPALIVE, &on, size), 0)
        sleep(4)
        let asked = look(phone)
        print("empty packets in 4 s:", asked.connections[0].packets - data.connections[0].packets, "bytes:", asked.connections[0].bytes - data.connections[0].bytes)
        XCTAssertEqual(data.first(before: asked), .empty)

        close(server)
        usleep(50_000)
        XCTAssertEqual(asked.first(before: look(phone)), .closed)
    }

    func testConnectionsOfThePhoneItselfAreLeftOut() {
        var loopback = in_addr()
        loopback.s_addr = inet_addr("127.0.0.1")
        let (phone, server) = pair(loopback)
        defer { close(phone); close(server) }
        XCTAssertEqual(look(phone).connections, [])
        XCTAssertEqual(look(server).connections, [])
    }

    /// The same, as root, for an interface like the tunnel's: which way each count goes, and how long its packets are.
    func testTheTunnelsInterface() throws {
        guard geteuid() == 0 else { throw XCTSkip("needs root") }
        let tunnel = socket(PF_SYSTEM, SOCK_DGRAM, 2)
        defer { close(tunnel) }
        var info = ctl_info()
        withUnsafeMutableBytes(of: &info.ctl_name) { $0.copyBytes(from: Array("com.apple.net.utun_control".utf8)) }
        XCTAssertEqual(ioctl(tunnel, 0xC064_4E03, &info), 0)
        var control = sockaddr_ctl()
        control.sc_len = UInt8(MemoryLayout<sockaddr_ctl>.size)
        control.sc_family = UInt8(AF_SYSTEM)
        control.ss_sysaddr = UInt16(AF_SYS_CONTROL)
        control.sc_id = info.ctl_id
        let opened = withUnsafeMutablePointer(to: &control) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(tunnel, $0, socklen_t(MemoryLayout<sockaddr_ctl>.size)) }
        }
        XCTAssertEqual(opened, 0)
        let interface = WakeLook.interface(ofTunnel: tunnel)
        XCTAssertNotEqual(interface, 0)
        var name = [CChar](repeating: 0, count: Int(IF_NAMESIZE))
        if_indextoname(interface, &name)
        let setUp = Process()
        setUp.executableURL = URL(fileURLWithPath: "/sbin/ifconfig")
        setUp.arguments = [String(cString: name), "172.31.77.1", "172.31.77.2", "up"]
        try setUp.run()
        setUp.waitUntilExit()
        usleep(500_000)
        let start = WakeLook.counts(interface)

        // From the phone into the tunnel: 20 bytes of question, 28 of headers.
        let asking = socket(AF_INET, SOCK_DGRAM, 0)
        defer { close(asking) }
        var there = sockaddr_in()
        there.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        there.sin_family = sa_family_t(AF_INET)
        there.sin_port = UInt16(53).bigEndian
        there.sin_addr.s_addr = inet_addr("172.31.77.2")
        let sent = withUnsafePointer(to: &there) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { sendto(asking, [UInt8](repeating: 1, count: 20), 20, 0, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        XCTAssertEqual(sent, 20)
        usleep(50_000)
        let after = WakeLook.counts(interface)
        print("sent:", after.sent.packets - start.sent.packets, "packets,", after.sent.bytes - start.sent.bytes, "bytes; received:", after.received.packets - start.received.packets)
        XCTAssertGreaterThanOrEqual(after.sent.packets, start.sent.packets + 1)
        XCTAssertEqual(after.received, start.received)

        // From the tunnel to the phone: the family before the packet, 4 bytes.
        var packet: [UInt8] = [0, 0, 0, 2, 0x45, 0, 0, 28, 0, 0, 0, 0, 64, 17, 0, 0, 172, 31, 77, 2, 172, 31, 77, 1, 0, 53, 200, 0, 0, 8, 0, 0]
        var sum: UInt32 = 0
        for index in stride(from: 4, to: 24, by: 2) { sum += UInt32(packet[index]) << 8 | UInt32(packet[index + 1]) }
        while sum > 0xFFFF { sum = (sum & 0xFFFF) + (sum >> 16) }
        packet[14] = UInt8(~sum >> 8 & 0xFF)
        packet[15] = UInt8(~sum & 0xFF)
        XCTAssertEqual(write(tunnel, packet, packet.count), packet.count)
        usleep(50_000)
        let handed = WakeLook.counts(interface)
        print("received:", handed.received.packets - after.received.packets, "packets,", handed.received.bytes - after.received.bytes, "bytes")
        XCTAssertEqual(handed.received.packets, after.received.packets + 1)
    }

    /// What one look takes with sixty connections open, as many as the tunnel has on a busy evening.
    func testALookCostsLittle() throws {
        let address = try ownAddress()
        let pairs = (0 ..< 30).map { _ in pair(address) }
        defer { for pair in pairs { close(pair.phone); close(pair.server) } }
        let interface = if_nametoindex("en0")
        XCTAssertEqual(WakeLook.now(interface: interface).connections.count, 60)
        let before = ProcessUse.now()
        for _ in 0 ..< 2_000 { _ = WakeLook.now(interface: interface) }
        let spent = ProcessUse.now().since(before)
        print("a look with 60 connections:", String(format: "%.1f", spent.cpu * 1_000_000 / 2_000), "µs of the processor")
        XCTAssertLessThan(spent.cpu / 2_000, 0.001)
    }
}
#endif
