@testable import TunnelCore
import XCTest
#if os(macOS)
import Darwin
#endif

/// 5.0 beta 11: what came first after the phone woke, in the extension's hourly `[wake]` line.
final class WakeWatchTests: XCTestCase {
    private typealias Connection = WakeLook.Connection

    private func look(_ awake: Double, slept: Double = 0, _ connections: [WakeLook.Connection] = [], asked: UInt64 = 0, answered: UInt64 = 0,
                      datagrams: Bool = false) -> WakeLook {
        WakeLook(slept: slept, awake: awake, connections: connections, asked: asked, answered: answered, datagrams: datagrams)
    }

    private let open = [WakeLook.Connection(number: 9, port: 50_001, packets: 40, bytes: 30_000, sent: 7_000),
                        WakeLook.Connection(number: 12, port: 50_002, packets: 7, bytes: 5_100, sent: 900)]

    func testWhatCameFirst() {
        let before = look(10, open, asked: 100, answered: 90)
        func first(_ change: (inout WakeLook) -> Void) -> WakeLook.First? {
            var next = before
            change(&next)
            return before.first(before: next)
        }
        let another = WakeLook.Connection(number: 10, port: 50_004, packets: 0, bytes: 0, state: .opening)
        XCTAssertNil(first { _ in })
        XCTAssertEqual(first { $0.connections[1].packets += 1; $0.connections[1].bytes += 517 }, .data)
        // The server asks whether the phone is still there.
        XCTAssertEqual(first { $0.connections[0].packets += 1 }, .empty)
        // It has closed the connection; the app has; who has is not to be seen, its number is gone or another's.
        XCTAssertEqual(first { $0.connections[1].packets += 1; $0.connections[1].state = .endedOutside }, .closed)
        XCTAssertEqual(first { $0.connections[1].state = .endedHere }, .ended)
        XCTAssertEqual(first { $0.connections.removeLast() }, .ended)
        XCTAssertEqual(first { $0.connections.removeFirst() }, .ended)
        XCTAssertEqual(first { $0.connections = [] }, .ended)
        XCTAssertEqual(first { $0.connections[1].port = 50_003 }, .ended)
        XCTAssertEqual(first { $0.connections[0].port = 50_003 }, .ended)
        XCTAssertEqual(first { $0.connections.removeLast(); $0.asked += 2; $0.answered += 2 }, .ended)
        // Data tells more than an empty packet, that more than an end.
        XCTAssertEqual(first { $0.connections.removeFirst(); $0.connections[0].packets += 2; $0.connections[0].bytes += 60 }, .data)
        XCTAssertEqual(first { $0.connections[0].packets += 1; $0.connections[1].state = .endedOutside }, .empty)
        // The data went on to an app, and the phone's system sent receipts for it: they do not leave the phone.
        XCTAssertEqual(first { $0.connections[0].packets += 1; $0.connections[0].bytes += 300; $0.asked += 1; $0.answered += 1 }, .data)
        // An app asks: the tunnel has not answered yet, has by itself, has sent it on, has opened a connection for it.
        XCTAssertEqual(first { $0.asked += 1 }, .phone)
        XCTAssertEqual(first { $0.asked += 1; $0.answered += 1 }, .phone)
        XCTAssertEqual(first { $0.asked += 1; $0.answered += 1; $0.connections[0].sent += 570 }, .phone)
        XCTAssertEqual(first { $0.asked += 1; $0.connections.insert(another, at: 1) }, .phone)
        // Came and went, both by the time of the look.
        XCTAssertEqual(first { $0.connections[0].packets += 1; $0.connections[0].bytes += 300; $0.connections[1].sent += 400; $0.asked += 2 }, .both)
        XCTAssertEqual(first { $0.connections[0].packets += 1; $0.connections[0].sent += 40 }, .both)
        XCTAssertEqual(first { $0.connections[0].packets += 1; $0.connections.insert(another, at: 1) }, .both)
        XCTAssertEqual(first { $0.connections[0].packets += 1; $0.connections.append(.init(number: 13, port: 50_005, packets: 3, bytes: 900)) }, .both)
        XCTAssertEqual(first { $0.connections[0].state = .endedOutside; $0.connections[1].port = 50_003 }, .both)
        // The tunnel's own doings: nobody has asked for them, and nothing has come.
        XCTAssertNil(first { $0.connections[0].sent += 40 })
        XCTAssertNil(first { $0.connections.insert(another, at: 1) })
        XCTAssertNil(first { $0.answered += 1 })
        // Counts that began again (another interface after a reload).
        XCTAssertNil(first { $0.asked = 0; $0.answered = 0 })
        // One that had ended before the sleep is no news; one that was being opened has been.
        for state in [WakeLook.Connection.State.endedOutside, .endedHere, .opening] {
            var old = before
            old.connections[0].state = state
            var next = old
            next.connections.removeFirst()
            XCTAssertNil(old.first(before: next))
        }
        var opening = before
        opening.connections[1] = .init(number: 12, port: 50_002, packets: 0, bytes: 0, state: .opening)
        XCTAssertNil(opening.first(before: before.withoutSent()))
    }

    /// Hysteria 2 and TUIC: the system does not count their packets, only what the tunnel hands on.
    func testWhatCameFirstOverUDP() {
        let before = look(10, open, asked: 100, answered: 90, datagrams: true)
        func first(asked: UInt64 = 0, answered: UInt64 = 0, sent: UInt64 = 0) -> WakeLook.First? {
            var next = look(10.1, open, asked: 100 + asked, answered: 90 + answered, datagrams: true)
            next.connections[0].sent += sent
            return before.first(before: next)
        }
        XCTAssertNil(first())
        XCTAssertEqual(first(answered: 1), .data)
        XCTAssertEqual(first(asked: 1), .phone)
        // Data and the receipt for it, or a question and the answer to it.
        XCTAssertEqual(first(asked: 2, answered: 2), .both)
        // The question went out over TCP.
        XCTAssertEqual(first(asked: 2, answered: 2, sent: 570), .phone)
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
        XCTAssertNil(watch.look(look(at + 0.25, slept: 9, [], asked: 5)))
        XCTAssertEqual([watch.nothing, watch.nothingButDatagrams, watch.phone, watch.ended], [1, 1, 0, 0])
        XCTAssertEqual(watch.sleeps, [1, 0, 0, 0])
    }

    func testAsleepAgainBeforeTheSecondIsOver() {
        var watch = WakeWatch()
        _ = watch.begin(look(100, open))
        XCTAssertNotNil(watch.look(look(100.25, slept: 30, open)))
        // iOS says so: the first wake came to nothing, the second to a request.
        _ = watch.begin(look(100.5, slept: 30, open))
        XCTAssertNil(watch.look(look(100.75, slept: 400, open, asked: 1)))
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
        _ = watch.begin(look(100.2, slept: 20, open, asked: 1))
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
            case 1: next.asked = 2
            case 2: next.connections[0].bytes += 1
            case 3:
                XCTAssertNotNil(watch.look(next))
                next.awake += 1
            case 4: next.connections[1].state = .endedOutside
            case 5: next.connections = []
            default: next.connections[0].bytes += 1; next.connections[1].sent += 300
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
        XCTAssertNil(watch.look(look(100.2, slept: 40, open, asked: 1)))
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

private extension WakeLook {
    /// Nothing sent: a look whose connections differ from another's in what came alone.
    func withoutSent() -> WakeLook {
        var look = self
        for index in look.connections.indices where look.connections[index].number == 12 { look.connections[index].sent = 0 }
        return look
    }
}

#if os(macOS)
/// A server at the far end of an interface like the tunnel's, packet by packet, as one on Linux sends them.
private final class FarServer {
    static let fin: UInt8 = 1, syn: UInt8 = 2, reset: UInt8 = 4, push: UInt8 = 8, ack: UInt8 = 16
    private let tunnel: Int32
    private let phone: [UInt8]
    private let server: [UInt8]
    private var port: [UInt8] = [0, 0]
    private var next: UInt32 = 5_000
    private var seen: UInt32 = 0
    private var stamp: UInt32 = 1_000
    private var echo: UInt32 = 0

    init(tunnel: Int32, phone: [UInt8], server: [UInt8]) {
        self.tunnel = tunnel; self.phone = phone; self.server = server
    }

    private func bytes(_ value: UInt32) -> [UInt8] {
        [UInt8(truncatingIfNeeded: value >> 24), UInt8(truncatingIfNeeded: value >> 16), UInt8(truncatingIfNeeded: value >> 8), UInt8(truncatingIfNeeded: value)]
    }

    private func number(_ bytes: [UInt8], _ at: Int) -> UInt32 {
        bytes[at ..< at + 4].reduce(0) { $0 << 8 | UInt32($1) }
    }

    /// The internet's checksum, into `packet` at `at`; `over`: what it is taken of.
    private func sign(_ packet: inout [UInt8], at: Int, over: [UInt8]) {
        var sum: UInt32 = 0
        for index in over.indices { sum += index % 2 == 0 ? UInt32(over[index]) << 8 : UInt32(over[index]) }
        while sum > 0xFFFF { sum = (sum & 0xFFFF) + (sum >> 16) }
        let value = ~UInt16(sum)
        packet[at] = UInt8(value >> 8)
        packet[at + 1] = UInt8(value & 0xFF)
    }

    /// Everything that waits is read. An interface lets one packet at a time through to its reader: the next ones are neither
    /// handed over nor counted before that.
    func hearAll() {
        while hear(within: 0) != nil {}
    }

    /// The phone's next TCP packet to this server: what it is and how long; nil: none came in time (milliseconds).
    func hear(within wait: Int32 = 1_000) -> (flags: UInt8, length: Int)? {
        var buffer = [UInt8](repeating: 0, count: 2_048)
        for _ in 0 ..< 100 {
            var waiting = pollfd(fd: tunnel, events: Int16(POLLIN), revents: 0)
            guard poll(&waiting, 1, wait) == 1 else { return nil }
            let got = Darwin.read(tunnel, &buffer, buffer.count)
            // The family, 4 bytes; then the packet: IPv4 with TCP in it.
            guard got >= 44, buffer[4] >> 4 == 4, buffer[13] == 6, Array(buffer[20 ..< 24]) == server else { continue }
            let tcp = Array(buffer[(4 + Int(buffer[4] & 15) * 4) ..< got])
            let header = Int(tcp[12] >> 4) * 4, flags = tcp[13], length = tcp.count - header
            port = Array(tcp[0 ..< 2])
            seen = number(tcp, 4) &+ UInt32(length) &+ (flags & 3 != 0 ? 1 : 0)
            var option = 20
            while option < header, tcp[option] != 0 {
                if tcp[option] == 1 { option += 1; continue }
                if tcp[option] == 8 { echo = number(tcp, option + 2) }
                option += max(Int(tcp[option + 1]), 2)
            }
            return (flags, length)
        }
        return nil
    }

    /// One packet to the phone; `back`: its number is so much behind, as in «still there?».
    func send(_ flags: UInt8, _ data: [UInt8] = [], back: UInt32 = 0) {
        stamp += 10
        let opening = flags & FarServer.syn != 0
        var options: [UInt8] = opening ? [2, 4, 5, 180, 4, 2] : [1, 1]
        options += [8, 10]
        options += bytes(stamp)
        options += bytes(echo)
        if opening { options += [1, 3, 3, 7] }
        var tcp: [UInt8] = [1, 187]
        tcp += port
        tcp += bytes(next &- back)
        tcp += bytes(seen)
        tcp += [UInt8((20 + options.count) / 4) << 4, flags, 1, 245, 0, 0, 0, 0]
        tcp += options
        tcp += data
        var over = server
        over += phone
        over += [0, 6, UInt8(tcp.count >> 8), UInt8(tcp.count & 0xFF)]
        over += tcp
        sign(&tcp, at: 16, over: over)
        let length = 20 + tcp.count
        var packet: [UInt8] = [0x45, 0, UInt8(length >> 8), UInt8(length & 0xFF), 0, 0, 0x40, 0, 64, 6, 0, 0]
        packet += server
        packet += phone
        sign(&packet, at: 10, over: packet)
        packet = [0, 0, 0, 2] + packet
        packet += tcp
        XCTAssertEqual(Darwin.write(tunnel, packet, packet.count), packet.count)
        if back == 0 { next &+= UInt32(data.count) &+ (flags & 3 != 0 ? 1 : 0) }
    }
}

/// The counts of the system itself: Apple's kernel is the same on a Mac.
final class WakeLookOnAMacTests: XCTestCase {
    private func name(_ address: in_addr, port: UInt16 = 0) -> sockaddr_in {
        var name = sockaddr_in()
        name.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        name.sin_family = sa_family_t(AF_INET)
        name.sin_port = port.bigEndian
        name.sin_addr = address
        return name
    }

    private func address(_ text: String) -> in_addr {
        var address = in_addr()
        address.s_addr = inet_addr(text)
        return address
    }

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
        var there = name(address)
        var size = socklen_t(MemoryLayout<sockaddr_in>.size)
        let phone = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        withUnsafeMutablePointer(to: &there) {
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

    func testAnOrdinaryConnection() throws {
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
        let asked = look(phone)
        XCTAssertEqual(asked.connections.first?.sent, (start.connections.first?.sent ?? 0) + 5)
        XCTAssertEqual(asked.connections.first?.packets, start.connections.first?.packets)
        XCTAssertNil(start.first(before: asked))

        XCTAssertEqual(Darwin.send(server, "hello", 5, 0), 5)
        usleep(50_000)
        let data = look(phone)
        XCTAssertEqual(data.connections.first?.bytes, (start.connections.first?.bytes ?? 0) + 5)
        XCTAssertEqual(asked.first(before: data), .data)
        XCTAssertEqual(start.first(before: data), .both)

        // What the phone sent is read, or the end would be a reset.
        var read = [UInt8](repeating: 0, count: 16)
        XCTAssertEqual(Darwin.recv(server, &read, read.count, 0), 5)
        Darwin.close(server)
        usleep(50_000)
        XCTAssertEqual(look(phone).connections.first?.state, .endedOutside)
        XCTAssertEqual(data.first(before: look(phone)), .closed)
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
    }

    func testConnectionsOfThePhoneItselfAreLeftOut() {
        let (phone, server) = pair(address("127.0.0.1"))
        defer { Darwin.close(phone); Darwin.close(server) }
        XCTAssertEqual(look(phone).connections, [])
        XCTAssertEqual(look(server).connections, [])
    }

    func testUDPToTheOutside() throws {
        XCTAssertFalse(WakeLook.now(interface: 0).datagrams)
        let number = Darwin.socket(AF_INET, SOCK_DGRAM, 0)
        defer { Darwin.close(number) }
        XCTAssertFalse(WakeLook.now(interface: 0).datagrams)
        var there = name(try ownAddress(), port: 9)
        let connected = withUnsafePointer(to: &there) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.connect(number, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        XCTAssertEqual(connected, 0)
        XCTAssertTrue(WakeLook.now(interface: 0).datagrams)
    }

    /// An interface like the tunnel's, with an address here and there; `netif`: in the mode iOS has for a VPN.
    private func openTunnel(_ here: String, _ there: String, netif: Bool) throws -> Int32? {
        let tunnel = Darwin.socket(PF_SYSTEM, SOCK_DGRAM, 2)
        var info = ctl_info()
        withUnsafeMutableBytes(of: &info.ctl_name) { $0.copyBytes(from: Array("com.apple.net.utun_control".utf8)) }
        XCTAssertEqual(ioctl(tunnel, 0xC064_4E03, &info), 0)
        var control = sockaddr_ctl()
        control.sc_len = UInt8(MemoryLayout<sockaddr_ctl>.size)
        control.sc_family = UInt8(AF_SYSTEM)
        control.ss_sysaddr = UInt16(AF_SYS_CONTROL)
        control.sc_id = info.ctl_id
        let size = socklen_t(MemoryLayout<sockaddr_ctl>.size)
        let opened = withUnsafeMutablePointer(to: &control) { control in
            control.withMemoryRebound(to: sockaddr.self, capacity: 1) { address -> Bool in
                var on: Int32 = 1
                if netif, Darwin.bind(tunnel, address, size) != 0 || Darwin.setsockopt(tunnel, 2, 20, &on, 4) != 0 { return false }
                return Darwin.connect(tunnel, address, size) == 0
            }
        }
        guard opened else {
            print("WAKE: no such interface here, error", errno)
            Darwin.close(tunnel)
            return nil
        }
        var name = [CChar](repeating: 0, count: Int(IF_NAMESIZE))
        if_indextoname(WakeLook.interface(ofTunnel: tunnel), &name)
        let setUp = Process()
        setUp.executableURL = URL(fileURLWithPath: "/sbin/ifconfig")
        setUp.arguments = [String(cString: name), here, there, "up"]
        try setUp.run()
        setUp.waitUntilExit()
        usleep(500_000)
        return tunnel
    }

    /// What the system counts of a Linux server's packets, one by one, and of the packets through an interface like the
    /// tunnel's, in both modes of it. As root.
    func testWhatALinuxServerSends() throws {
        guard geteuid() == 0 else { throw XCTSkip("needs root") }
        for netif in [false, true] {
            let net = netif ? 78 : 77, mode = netif ? "netif" : "plain"
            guard let tunnel = try openTunnel("172.31.\(net).1", "172.31.\(net).2", netif: netif) else { continue }
            defer { Darwin.close(tunnel) }
            let interface = WakeLook.interface(ofTunnel: tunnel)
            XCTAssertNotEqual(interface, 0)

            /// What one step changes, and what it is taken for when it is all there is after a wake. `asked`: does the phone's
            /// system send a packet by then; nil: it may put it off.
            func step(_ what: String, _ server: FarServer, _ number: Int32, _ expected: WakeLook.First?, asked: Bool?, answered: Bool,
                      _ act: () -> Void) {
                server.hearAll()
                let before = look(number), counts = WakeLook.counts(interface)
                act()
                usleep(60_000)
                let after = look(number), later = WakeLook.counts(interface)
                let first = before.first(before: after)
                var line = "WAKE: \(mode), \(what): \(first.map { "\($0)" } ?? "nothing")"
                if let old = before.connections.first, let new = after.connections.first {
                    line += "; packets +\(new.packets - old.packets), bytes +\(new.bytes - old.bytes), sent +\(new.sent - old.sent), \(new.state)"
                }
                print(line + "; interface: out +\(later.asked - counts.asked), in +\(later.answered - counts.answered)")
                XCTAssertEqual(first, expected, "\(mode), \(what)")
                if let asked { XCTAssertEqual(later.asked > counts.asked, asked, "\(mode), \(what), out") }
                XCTAssertEqual(later.answered > counts.answered, answered, "\(mode), \(what), in")
            }

            func connect(_ server: FarServer) -> Int32 {
                let phone = Darwin.socket(AF_INET, SOCK_STREAM, 0)
                XCTAssertEqual(fcntl(phone, F_SETFL, O_NONBLOCK), 0)
                step("a connection opens", server, phone, nil, asked: true, answered: false) {
                    var there = name(address("172.31.\(net).2"), port: 443)
                    _ = withUnsafePointer(to: &there) {
                        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.connect(phone, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
                    }
                }
                XCTAssertEqual(look(phone).connections.first?.state, .opening)
                while let heard = server.hear() { if heard.flags & FarServer.syn != 0 { break } }
                step("it is open", server, phone, nil, asked: true, answered: true) { server.send(FarServer.syn | FarServer.ack) }
                XCTAssertEqual(look(phone).connections.first?.state, .open)
                return phone
            }

            let server = FarServer(tunnel: tunnel, phone: [172, 31, UInt8(net), 1], server: [172, 31, UInt8(net), 2])
            let phone = connect(server)
            step("data", server, phone, .data, asked: nil, answered: true) { server.send(FarServer.push | FarServer.ack, Array("hello".utf8)) }
            step("still there?", server, phone, .empty, asked: true, answered: true) { server.send(FarServer.ack, back: 1) }
            step("the phone asks", server, phone, nil, asked: true, answered: false) { XCTAssertEqual(Darwin.send(phone, "hi", 2, 0), 2) }
            step("a receipt", server, phone, nil, asked: false, answered: true) { server.send(FarServer.ack) }
            step("the end", server, phone, .closed, asked: nil, answered: true) { server.send(FarServer.fin | FarServer.ack) }
            Darwin.close(phone)
            let rude = FarServer(tunnel: tunnel, phone: [172, 31, UInt8(net), 1], server: [172, 31, UInt8(net), 2])
            let other = connect(rude)
            step("a reset", rude, other, .ended, asked: false, answered: true) { rude.send(FarServer.reset | FarServer.ack) }
            Darwin.close(other)
        }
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
        usleep(1_000_000)
        let asking = Process(), pipe = Pipe()
        asking.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        asking.arguments = ["-g", "assertions"]
        asking.standardOutput = pipe
        try asking.run()
        let text = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        asking.waitUntilExit()
        let count = queue.sync { looks }
        print("WAKE: looks in a second and a bit:", count, "; assertions of this process:", text.components(separatedBy: "pid \(getpid())(").count - 1)
        // Fewer than asked for is as good: the system gathers timers together.
        XCTAssertGreaterThan(count, 2)
        XCTAssertTrue(text.contains("PreventUserIdleSystemSleep"), text)
        XCTAssertFalse(text.contains("pid \(getpid())("), text)
    }
}
#endif
