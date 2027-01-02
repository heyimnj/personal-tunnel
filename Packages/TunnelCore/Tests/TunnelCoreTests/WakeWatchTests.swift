@testable import TunnelCore
import XCTest
#if os(macOS)
import Darwin
#endif

/// 5.0 beta 11: what came first after the phone woke, in the extension's hourly `[wake]` line.
final class WakeWatchTests: XCTestCase {
    private typealias Connection = WakeLook.Connection

    private func look(_ awake: Double, slept: Double = 0, _ connections: [WakeLook.Connection] = [], sent: (UInt64, UInt64) = (0, 0),
                      received: (UInt64, UInt64) = (0, 0), datagrams: Bool = false) -> WakeLook {
        WakeLook(slept: slept, awake: awake, connections: connections, sent: .init(packets: sent.0, bytes: sent.1),
                 received: .init(packets: received.0, bytes: received.1), datagrams: datagrams)
    }

    private let open = [WakeLook.Connection(number: 9, port: 50_001, packets: 40, bytes: 30_000),
                        WakeLook.Connection(number: 12, port: 50_002, packets: 7, bytes: 5_100)]

    func testWhatCameFirst() {
        let before = look(10, open, sent: (100, 9_000), received: (90, 80_000))
        func first(_ change: (inout WakeLook) -> Void) -> WakeLook.First? {
            var next = before
            change(&next)
            return before.first(before: next)
        }
        /// Packets of these sizes from the phone into the tunnel, and back.
        func went(_ look: inout WakeLook, out: [UInt64] = [], back: [UInt64] = []) {
            look.sent.packets += UInt64(out.count); look.sent.bytes += out.reduce(0, +)
            look.received.packets += UInt64(back.count); look.received.bytes += back.reduce(0, +)
        }
        XCTAssertNil(first { _ in })
        XCTAssertEqual(first { $0.connections[1].packets += 1; $0.connections[1].bytes += 517 }, .data)
        // The server asks whether the phone is still there.
        XCTAssertEqual(first { $0.connections[0].packets += 1 }, .empty)
        // It has closed the connection; the app has; who has is not to be seen, its number is gone or another's.
        XCTAssertEqual(first { $0.connections[1].packets += 1; $0.connections[1].state = .endedOutside }, .closed)
        XCTAssertEqual(first { $0.connections[1].state = .endedHere }, .ended)
        XCTAssertEqual(first { $0.connections.removeLast() }, .ended)
        XCTAssertEqual(first { $0.connections = [] }, .ended)
        XCTAssertEqual(first { $0.connections[1].port = 50_003 }, .ended)
        // A new one says nothing about who began.
        XCTAssertNil(first { $0.connections.insert(.init(number: 10, port: 50_004, packets: 3, bytes: 900), at: 1) })
        // Data tells more than an empty packet, that more than an end.
        XCTAssertEqual(first { $0.connections.removeFirst(); $0.connections[0].packets += 2; $0.connections[0].bytes += 60 }, .data)
        XCTAssertEqual(first { $0.connections[0].packets += 1; $0.connections[1].state = .endedOutside }, .empty)
        // The data went on to an app, and the phone's system sent a receipt for it.
        XCTAssertEqual(first { $0.connections[0].packets += 1; $0.connections[0].bytes += 300; went(&$0, out: [56], back: [340]) }, .data)
        // An app opens a connection, asks DNS, sends on an open one, asks whether its server is still there.
        XCTAssertEqual(first { went(&$0, out: [68]) }, .phone)
        XCTAssertEqual(first { went(&$0, out: [68], back: [64]) }, .phone)
        XCTAssertEqual(first { went(&$0, out: [80], back: [150]) }, .phone)
        XCTAssertEqual(first { went(&$0, out: [68, 56, 570], back: [64, 56]) }, .phone)
        XCTAssertEqual(first { went(&$0, out: [56], back: [56]) }, .phone)
        // Both by the time of the look.
        XCTAssertEqual(first { $0.connections[0].packets += 1; went(&$0, out: [400]) }, .both)
        XCTAssertEqual(first { $0.connections[0].state = .endedOutside; went(&$0, out: [400], back: [56]) }, .both)
        // What the tunnel hands the phone by itself: nothing from outside brought it.
        XCTAssertNil(first { went(&$0, back: [56]) })
        XCTAssertNil(first { went(&$0, back: [400]) })
        // Counts that began again (another interface after a reload).
        XCTAssertNil(first { $0.sent = .init(); $0.received = .init() })
        // One that had ended before the sleep is no news.
        var ended = before
        ended.connections[0].state = .endedOutside
        var next = ended
        next.connections.removeFirst()
        XCTAssertNil(ended.first(before: next))
    }

    /// Hysteria 2 and TUIC: the system does not count their packets, only what the tunnel hands on.
    func testWhatCameFirstOverUDP() {
        let before = look(10, sent: (100, 9_000), received: (90, 80_000), datagrams: true)
        func first(out: (UInt64, UInt64) = (0, 0), back: (UInt64, UInt64) = (0, 0)) -> WakeLook.First? {
            before.first(before: look(10.1, sent: (100 + out.0, 9_000 + out.1), received: (90 + back.0, 80_000 + back.1), datagrams: true))
        }
        XCTAssertNil(first())
        XCTAssertEqual(first(back: (1, 120)), .data)
        XCTAssertEqual(first(out: (2, 112), back: (2, 1_900)), .data)
        XCTAssertEqual(first(out: (1, 68)), .phone)
        XCTAssertEqual(first(out: (1, 68), back: (1, 64)), .phone)
        XCTAssertEqual(first(out: (1, 80), back: (1, 150)), .phone)
        XCTAssertEqual(first(out: (3, 700), back: (3, 2_400)), .both)
        XCTAssertNil(first(back: (1, 56)))
    }

    func testAWakeIsCountedOnce() {
        var watch = WakeWatch()
        XCTAssertNil(watch.look(look(1)))
        XCTAssertEqual(watch.begin(look(100, open)), 0.25)
        XCTAssertEqual(watch.look(look(100.25, open)), 0.25)
        // What came before the phone was asleep does not count.
        var later = open
        later[0].packets += 1
        XCTAssertEqual(watch.look(look(100.5, later)), 0.25)
        // 74 s of sleep; the first look after it finds nothing yet, the next, soon after, a packet.
        XCTAssertEqual(watch.look(look(100.75, slept: 74, later)), 0.05)
        var after = later
        after[1].packets += 1
        XCTAssertNil(watch.look(look(100.8, slept: 74, after)))
        XCTAssertNil(watch.look(look(101.25, slept: 74, open)))
        XCTAssertEqual([watch.empty, watch.data, watch.closed, watch.phone, watch.nothing, watch.ended, watch.both, watch.tooLate], [1, 0, 0, 0, 0, 0, 0, 0])
        XCTAssertEqual(watch.sleeps, [0, 0, 1, 0])
    }

    /// A dozen looks after a wake that brings nothing, and no more.
    func testNothingWithinASecond() {
        var watch = WakeWatch()
        _ = watch.begin(look(100, open, datagrams: true))
        var at = 100.25, looks = 1
        while let next = watch.look(look(at, slept: 9, open, datagrams: true)) { at += next; looks += 1 }
        XCTAssertEqual(looks, 13)
        XCTAssertEqual(at, 101.25, accuracy: 0.001)
        // Later than that it is something else.
        XCTAssertNil(watch.look(look(at + 0.25, slept: 9, [], sent: (5, 900))))
        XCTAssertEqual([watch.nothing, watch.nothingButDatagrams, watch.phone, watch.ended], [1, 1, 0, 0])
        XCTAssertEqual(watch.sleeps, [1, 0, 0, 0])
    }

    func testAsleepAgainBeforeTheSecondIsOver() {
        var watch = WakeWatch()
        _ = watch.begin(look(100, open))
        XCTAssertNotNil(watch.look(look(100.25, slept: 30, open)))
        // iOS says so: the first wake came to nothing, the second to a request.
        _ = watch.begin(look(100.5, slept: 30, open))
        XCTAssertNil(watch.look(look(100.75, slept: 400, open, sent: (1, 68))))
        XCTAssertEqual([watch.nothing, watch.phone], [1, 1])
        XCTAssertEqual(watch.sleeps, [0, 1, 0, 1])
        // And without a word from iOS.
        watch = WakeWatch()
        _ = watch.begin(look(100, open))
        XCTAssertNotNil(watch.look(look(100.25, slept: 30, open)))
        XCTAssertNil(watch.look(look(100.5, slept: 50, [])))
        XCTAssertEqual([watch.nothing, watch.ended], [1, 1])
        XCTAssertEqual(watch.sleeps, [0, 2, 0, 0])
        // The word about the next sleep comes before any look after the last one.
        watch = WakeWatch()
        _ = watch.begin(look(100, open))
        _ = watch.begin(look(100.2, slept: 20, open, sent: (1, 68)))
        XCTAssertEqual([watch.nothing, watch.phone], [0, 1])
        XCTAssertNil(watch.look(look(100.4, slept: 40, [])))
        XCTAssertEqual([watch.ended, watch.phone], [1, 1])
    }

    /// The looks end by themselves when the phone stays awake; what a later one finds has no order.
    func testLooksEndWhenThePhoneStaysAwake() {
        var watch = WakeWatch()
        var at = watch.begin(look(0, open)), looks = 1
        while let next = watch.look(look(at, open)) { at += next; looks += 1 }
        XCTAssertEqual(looks, 60)
        XCTAssertEqual(at, 30, accuracy: 0.001)
        XCTAssertNil(watch.look(look(35, open)))
        // It slept after all, a long time after the last look.
        XCTAssertNil(watch.look(look(45, slept: 120, [])))
        XCTAssertEqual([watch.tooLate, watch.ended], [1, 0])
        // Nothing at all since then is nothing.
        at = 50 + watch.begin(look(50, slept: 120, open))
        while let next = watch.look(look(at, slept: 120, open)) { at += next }
        XCTAssertNotNil(watch.look(look(90, slept: 300, open)))
        XCTAssertNil(watch.look(look(91, slept: 300, open)))
        XCTAssertEqual([watch.tooLate, watch.nothing], [1, 1])
        XCTAssertEqual(watch.sleeps, [0, 0, 2, 0])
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
        for (index, sleep) in [5.0, 74, 80, 30, 900, 20, 20].enumerated() {
            let at = Double(index) * 10
            _ = watch.begin(look(at, slept: slept, open, datagrams: index == 3))
            slept += sleep
            var next = look(at + 0.2, slept: slept, open)
            switch index {
            case 0: next.connections[0].packets += 1
            case 1: next.sent = .init(packets: 2, bytes: 300)
            case 2: next.connections[0].bytes += 1
            case 3:
                XCTAssertNotNil(watch.look(next))
                next.awake += 1
            case 4: next.connections[1].state = .endedOutside
            case 5: next.connections = []
            default: next.connections[0].bytes += 1; next.sent = .init(packets: 2, bytes: 300)
            }
            XCTAssertNil(watch.look(next), "\(index)")
        }
        let line = watch.take(minutes: 60.1, battery: battery.take(now: start.addingTimeInterval(3_600)))
        XCTAssertEqual(line, "[wake] за 60 мин: пробуждений 7, первым пришло: снаружи 3 (данные 1, пустой пакет 1, закрытие 1), с телефона 1, "
            + "ничего за секунду 1 (при открытом UDP 1), не разобрать 2 (соединение закрыто 1, то и другое сразу 1, поздно 0); "
            + "сон до 15 с 1, до минуты 3, до 5 минут 2, дольше 1; батарея 85 %, держится 40 мин, на зарядке 10 мин")
        XCTAssertTrue(TunnelEvents.isHourly("2027-01-03T01:00:00Z " + line))
        // Nothing in it looks like an address or a name.
        XCTAssertEqual(Redactor.forSharing(line, hosts: []), line)
        // The next hour begins at nothing; the battery stands as it stood.
        XCTAssertEqual(watch.take(minutes: 60, battery: battery.take(now: start.addingTimeInterval(7_200))),
                       "[wake] за 60 мин: пробуждений 0, первым пришло: снаружи 0 (данные 0, пустой пакет 0, закрытие 0), с телефона 0, "
                           + "ничего за секунду 0 (при открытом UDP 0), не разобрать 0 (соединение закрыто 0, то и другое сразу 0, поздно 0); "
                           + "сон до 15 с 0, до минуты 0, до 5 минут 0, дольше 0; батарея 85 %, держится 100 мин, на зарядке 0 мин")
        battery.note(level: -1, charging: false, now: start)
        XCTAssertEqual(battery.take(now: start), ["—", "—", "0"])
    }

    /// A sleep that is going on when the line is written goes on into the next.
    func testASleepGoesOnIntoTheNextLine() {
        var watch = WakeWatch()
        _ = watch.begin(look(100, open))
        XCTAssertTrue(watch.take(minutes: 60, battery: []).contains("пробуждений 0"))
        XCTAssertNil(watch.look(look(100.2, slept: 40, open, sent: (1, 68))))
        XCTAssertTrue(watch.take(minutes: 60, battery: []).contains("пробуждений 1"))
    }

    func testTheLineIsTranslated() {
        let saved = (CoreText.translate, CoreText.russian)
        defer { CoreText.translate = saved.0; CoreText.russian = saved.1 }
        var watch = WakeWatch()
        let line = watch.take(minutes: 60, battery: ["85 %", "140", "0"])
        CoreText.translate = { $0.hasPrefix("[wake]") ? "[wake] %@ min: woke %@, outside %@ (%@ %@ %@), phone %@, nothing %@ (%@), unclear %@ (%@ %@ %@); slept %@ %@ %@ %@; battery %@ %@ %@" : $0 }
        CoreText.russian = false
        XCTAssertEqual(TunnelText.localize("2027-01-03T01:00:00Z " + line),
                       "2027-01-03T01:00:00Z [wake] 60 min: woke 0, outside 0 (0 0 0), phone 0, nothing 0 (0), unclear 0 (0 0 0); slept 0 0 0 0; battery 85 % 140 0")
    }
}

#if os(macOS)
import Darwin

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
        let listener = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        defer { Darwin.close(listener) }
        var name = sockaddr_in()
        name.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        name.sin_family = sa_family_t(AF_INET)
        name.sin_addr = address
        var size = socklen_t(MemoryLayout<sockaddr_in>.size)
        let phone = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        withUnsafeMutablePointer(to: &name) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                XCTAssertEqual(Darwin.bind(listener, $0, size), 0)
                XCTAssertEqual(Darwin.listen(listener, 8), 0)
                XCTAssertEqual(Darwin.getsockname(listener, $0, &size), 0)
                XCTAssertEqual(Darwin.connect(phone, $0, size), 0)
            }
        }
        return (phone, Darwin.accept(listener, nil, nil))
    }

    /// A look at one connection alone.
    private func look(_ number: Int32) -> WakeLook {
        var look = WakeLook.now(interface: 0)
        look.connections.removeAll { $0.number != number }
        return look
    }

    func testWhatTheServerSends() throws {
        let (phone, server) = pair(try ownAddress())
        defer { Darwin.close(phone) }
        usleep(50_000)
        let start = look(phone)
        XCTAssertEqual(start.connections.count, 1)
        XCTAssertEqual(start.connections.first?.state, .open)
        XCTAssertNil(start.first(before: look(phone)))

        // The phone's own data and the server's receipt for it are no news from outside.
        XCTAssertEqual(Darwin.send(phone, "hello", 5, 0), 5)
        usleep(50_000)
        XCTAssertNil(start.first(before: look(phone)))

        XCTAssertEqual(Darwin.send(server, "hello", 5, 0), 5)
        usleep(50_000)
        let data = look(phone)
        XCTAssertEqual(start.first(before: data), .data)

        // «Still there?» after a second of silence, every second.
        var on: Int32 = 1
        let size = socklen_t(MemoryLayout<Int32>.size)
        XCTAssertEqual(Darwin.setsockopt(server, IPPROTO_TCP, TCP_KEEPALIVE, &on, size), 0)
        XCTAssertEqual(Darwin.setsockopt(server, IPPROTO_TCP, TCP_KEEPINTVL, &on, size), 0)
        XCTAssertEqual(Darwin.setsockopt(server, SOL_SOCKET, SO_KEEPALIVE, &on, size), 0)
        sleep(4)
        let asked = look(phone)
        print("WAKE: empty packets in 4 s:", asked.connections[0].packets - data.connections[0].packets, "bytes:", asked.connections[0].bytes - data.connections[0].bytes)
        XCTAssertEqual(data.first(before: asked), .empty)

        Darwin.close(server)
        usleep(50_000)
        let ended = look(phone)
        print("WAKE: closed by the server:", ended.connections.map { "\($0.state) \($0.packets) \($0.bytes)" })
        XCTAssertEqual(asked.first(before: ended), .closed)
    }

    func testWhoEndedAConnection() throws {
        let address = try ownAddress()
        let (phone, server) = pair(address)
        let start = look(phone)
        XCTAssertEqual(Darwin.shutdown(phone, SHUT_WR), 0)
        usleep(50_000)
        XCTAssertEqual(look(phone).connections.first?.state, .endedHere)
        XCTAssertEqual(start.first(before: look(phone)), .ended)
        Darwin.close(server)
        Darwin.close(phone)
        XCTAssertEqual(start.first(before: look(phone)), .ended)

        // Thrown off by the server.
        let (other, rude) = pair(address)
        defer { Darwin.close(other) }
        let before = look(other)
        var now = linger(l_onoff: 1, l_linger: 0)
        XCTAssertEqual(Darwin.setsockopt(rude, SOL_SOCKET, SO_LINGER, &now, socklen_t(MemoryLayout<linger>.size)), 0)
        Darwin.close(rude)
        usleep(50_000)
        print("WAKE: reset by the server:", look(other).connections.map { "\($0.state)" }, before.first(before: look(other)).map { "\($0)" } ?? "nothing")
        XCTAssertNotNil(before.first(before: look(other)))
    }

    func testConnectionsOfThePhoneItselfAreLeftOut() {
        var loopback = in_addr()
        loopback.s_addr = inet_addr("127.0.0.1")
        let (phone, server) = pair(loopback)
        defer { Darwin.close(phone); Darwin.close(server) }
        XCTAssertEqual(look(phone).connections, [])
        XCTAssertEqual(look(server).connections, [])
    }

    func testUDPToTheOutside() throws {
        XCTAssertFalse(WakeLook.now(interface: 0).datagrams)
        let number = Darwin.socket(AF_INET, SOCK_DGRAM, 0)
        defer { Darwin.close(number) }
        XCTAssertFalse(WakeLook.now(interface: 0).datagrams)
        var there = sockaddr_in()
        there.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        there.sin_family = sa_family_t(AF_INET)
        there.sin_port = UInt16(9).bigEndian
        there.sin_addr = try ownAddress()
        let connected = withUnsafePointer(to: &there) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.connect(number, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        XCTAssertEqual(connected, 0)
        XCTAssertTrue(WakeLook.now(interface: 0).datagrams)
    }

    /// The same, as root, for an interface like the tunnel's: which way each count goes, and how long its packets are.
    func testTheTunnelsInterface() throws {
        guard geteuid() == 0 else { throw XCTSkip("needs root") }
        let tunnel = Darwin.socket(PF_SYSTEM, SOCK_DGRAM, 2)
        defer { Darwin.close(tunnel) }
        var info = ctl_info()
        withUnsafeMutableBytes(of: &info.ctl_name) { $0.copyBytes(from: Array("com.apple.net.utun_control".utf8)) }
        XCTAssertEqual(ioctl(tunnel, 0xC064_4E03, &info), 0)
        var control = sockaddr_ctl()
        control.sc_len = UInt8(MemoryLayout<sockaddr_ctl>.size)
        control.sc_family = UInt8(AF_SYSTEM)
        control.ss_sysaddr = UInt16(AF_SYS_CONTROL)
        control.sc_id = info.ctl_id
        let opened = withUnsafeMutablePointer(to: &control) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.connect(tunnel, $0, socklen_t(MemoryLayout<sockaddr_ctl>.size)) }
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
        let asking = Darwin.socket(AF_INET, SOCK_DGRAM, 0)
        defer { Darwin.close(asking) }
        var there = sockaddr_in()
        there.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        there.sin_family = sa_family_t(AF_INET)
        there.sin_port = UInt16(53).bigEndian
        there.sin_addr.s_addr = inet_addr("172.31.77.2")
        let sent = withUnsafePointer(to: &there) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.sendto(asking, [UInt8](repeating: 1, count: 20), 20, 0, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        XCTAssertEqual(sent, 20)
        usleep(50_000)
        let after = WakeLook.counts(interface)
        print("WAKE: 48 bytes sent:", after.sent.packets - start.sent.packets, "packets,", after.sent.bytes - start.sent.bytes, "bytes; received:", after.received.packets - start.received.packets)
        XCTAssertGreaterThanOrEqual(after.sent.packets, start.sent.packets + 1)
        XCTAssertEqual(after.received, start.received)

        // An opening packet of a connection, as an app's.
        let app = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        defer { Darwin.close(app) }
        XCTAssertEqual(fcntl(app, F_SETFL, O_NONBLOCK), 0)
        there.sin_port = UInt16(443).bigEndian
        _ = withUnsafePointer(to: &there) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.connect(app, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        usleep(50_000)
        let opening = WakeLook.counts(interface)
        print("WAKE: a connection opens:", opening.sent.packets - after.sent.packets, "packets,", opening.sent.bytes - after.sent.bytes, "bytes")
        XCTAssertEqual(WakeLook(slept: 0, awake: 0, sent: after.sent, received: after.received)
            .first(before: WakeLook(slept: 0, awake: 0, sent: opening.sent, received: opening.received)), .phone)

        // From the tunnel to the phone: the family before the packet, 4 bytes.
        var packet: [UInt8] = [0, 0, 0, 2, 0x45, 0, 0, 28, 0, 0, 0, 0, 64, 17, 0, 0, 172, 31, 77, 2, 172, 31, 77, 1, 0, 53, 200, 0, 0, 8, 0, 0]
        var sum: UInt32 = 0
        for index in stride(from: 4, to: 24, by: 2) { sum += UInt32(packet[index]) << 8 | UInt32(packet[index + 1]) }
        while sum > 0xFFFF { sum = (sum & 0xFFFF) + (sum >> 16) }
        packet[14] = UInt8(~sum >> 8 & 0xFF)
        packet[15] = UInt8(~sum & 0xFF)
        let before = WakeLook.counts(interface)
        XCTAssertEqual(write(tunnel, packet, packet.count), packet.count)
        usleep(50_000)
        let handed = WakeLook.counts(interface)
        print("WAKE: 28 bytes received:", handed.received.packets - before.received.packets, "packets,", handed.received.bytes - before.received.bytes, "bytes")
        XCTAssertEqual(handed.received.packets, before.received.packets + 1)
    }

    /// What a look takes: nothing open, sixty connections, as many as the tunnel has on a busy evening, and two hundred.
    func testALookCostsLittle() throws {
        let address = try ownAddress()
        let interface = if_nametoindex("en0")
        var pairs: [(phone: Int32, server: Int32)] = []
        defer { for pair in pairs { Darwin.close(pair.phone); Darwin.close(pair.server) } }
        for count in [0, 60, 200] {
            while pairs.count * 2 < count { pairs.append(pair(address)) }
            XCTAssertEqual(WakeLook.now(interface: interface).connections.count, count)
            let before = ProcessUse.now()
            for _ in 0 ..< 2_000 { _ = WakeLook.now(interface: interface) }
            let spent = ProcessUse.now().since(before)
            print("WAKE: a look with \(count) connections:", String(format: "%.1f µs of the processor, %.1f µJ", spent.cpu * 1_000_000 / 2_000, spent.energy * 1_000_000 / 2_000))
            XCTAssertLessThan(spent.cpu / 2_000, 0.002)
        }
    }

    /// While the looks go on, by the same timer as in the extension, the system holds nothing awake for this process.
    func testLooksHoldNothingAwake() throws {
        let queue = DispatchQueue(label: "looks")
        let timer = DispatchSource.makeTimerSource(queue: queue)
        var looks = 0
        func again() { timer.schedule(wallDeadline: .now() + WakeWatch.quick, leeway: .milliseconds(10)) }
        timer.setEventHandler {
            looks += 1
            _ = WakeLook.now(interface: 1)
            again()
        }
        again()
        timer.resume()
        defer { timer.cancel() }
        usleep(500_000)
        let asking = Process(), pipe = Pipe()
        asking.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        asking.arguments = ["-g", "assertions"]
        asking.standardOutput = pipe
        try asking.run()
        let text = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        asking.waitUntilExit()
        let count = queue.sync { looks }
        XCTAssertGreaterThan(count, 5)
        XCTAssertTrue(text.contains("PreventUserIdleSystemSleep"), text)
        XCTAssertFalse(text.contains("pid \(getpid())("), text)
        print("WAKE: assertions of this process:", text.components(separatedBy: "\n").filter { $0.contains("pid \(getpid())(") }.count)
    }
}
#endif
