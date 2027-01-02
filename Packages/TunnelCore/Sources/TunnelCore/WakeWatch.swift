import Foundation
#if canImport(Darwin)
import Darwin
#endif

/// 5.0 beta 11 (the owner: the phone woke forty times an hour at night, and the log did not say what for): what came first
/// after each wake, how long the sleeps before them were, and the battery, for the extension's hourly `[wake]` line.
///
/// The system counts the packets of every connection by itself; the extension looks at the counts just before the phone is
/// asleep and just after it woke. No packet is read and no name or address is kept, nothing goes into the network, and a
/// look needs the phone awake: the timer behind it stands still in sleep and does not keep the phone from it.

/// One look at the counts.
public struct WakeLook: Equatable, Sendable {
    /// A TCP connection of the tunnel with the outside. An empty packet (the server asks whether the phone is still there) is
    /// one of `packets` and adds no `bytes`. The number of a closed connection goes to the next one: `port` tells them apart.
    public struct Connection: Equatable, Sendable {
        public var number: Int32
        public var port: UInt16
        public var packets: UInt64
        public var bytes: UInt64

        public init(number: Int32, port: UInt16, packets: UInt64, bytes: UInt64) {
            self.number = number; self.port = port; self.packets = packets; self.bytes = bytes
        }
    }

    public struct Count: Equatable, Sendable {
        public var packets: UInt64
        public var bytes: UInt64

        public init(packets: UInt64 = 0, bytes: UInt64 = 0) { self.packets = packets; self.bytes = bytes }

        fileprivate func since(_ earlier: Count) -> Count {
            Count(packets: packets > earlier.packets ? packets - earlier.packets : 0, bytes: bytes > earlier.bytes ? bytes - earlier.bytes : 0)
        }
    }

    /// Seconds the phone has slept and has been awake since it was turned on.
    public var slept: Double
    public var awake: Double
    /// By number.
    public var connections: [Connection]
    /// What the phone has sent into the tunnel's interface, and what the tunnel has handed to the phone.
    public var sent: Count
    public var received: Count
    /// UDP is open to the outside (Hysteria 2, TUIC, a direct call): the system tells nothing about its packets.
    public var datagrams: Bool

    public init(slept: Double, awake: Double, connections: [Connection] = [], sent: Count = Count(), received: Count = Count(), datagrams: Bool = false) {
        self.slept = slept; self.awake = awake; self.connections = connections
        self.sent = sent; self.received = received; self.datagrams = datagrams
    }

    enum First: Equatable {
        /// From outside, the VPN's server or a site that goes directly: data, an empty packet, the end of a connection.
        case data, empty, closed
        /// The phone asked for something: an app or iOS itself.
        case phone
        /// Both by the time of the look.
        case unclear
    }

    /// The phone's own system answers what the tunnel hands it: packets of 52 bytes, 56 with the interface's header. An
    /// opening one has 64, a question to DNS as a rule more.
    private static let answer: UInt64 = 56

    /// What came between this look, the last before the phone slept, and `next`; nil: nothing.
    func first(before next: WakeLook) -> First? {
        var data = false, empty = false, closed = false
        var index = 0
        for old in connections {
            while index < next.connections.count, next.connections[index].number < old.number { index += 1 }
            guard index < next.connections.count, next.connections[index].number == old.number, next.connections[index].port == old.port else {
                closed = true
                continue
            }
            let new = next.connections[index]
            if new.bytes != old.bytes { data = true } else if new.packets != old.packets { empty = true }
        }
        let sent = next.sent.since(sent), received = next.received.since(received)
        let asked = sent.packets > 0 && (received.packets == 0 || sent.bytes > WakeLook.answer * sent.packets)
        if data || closed || empty { return asked ? .unclear : data ? .data : closed ? .closed : .empty }
        if asked { return .phone }
        // The tunnel handed the phone something it had not asked for, and no TCP connection brought it.
        return received.packets > 0 && datagrams ? .data : nil
    }
}

#if canImport(Darwin)
extension WakeLook {
    /// A look now; `interface`: the number of the tunnel's. About a hundred questions to the system, none to the network.
    public static func now(interface: UInt32) -> WakeLook {
        var look = WakeLook(slept: ProcessUse.phoneSlept(), awake: Double(clock_gettime_nsec_np(CLOCK_UPTIME_RAW)) / 1_000_000_000)
        // The system gives the lowest free number, so the open ones stand close together.
        var number: Int32 = 0, free = 0
        while free < 64, number < 8_192 {
            defer { number += 1 }
            var info = tcp_connection_info()
            var size = socklen_t(MemoryLayout<tcp_connection_info>.size)
            if getsockopt(number, IPPROTO_TCP, TCP_CONNECTION_INFO, &info, &size) == 0 {
                free = 0
                // 4: open in both directions.
                guard info.tcpi_state == 4, let port = outsidePort(number) else { continue }
                look.connections.append(Connection(number: number, port: port, packets: info.tcpi_rxpackets, bytes: info.tcpi_rxbytes))
            } else if errno == EBADF {
                free += 1
            } else {
                let socket = errno != ENOTSOCK
                free = 0
                guard socket, !look.datagrams else { continue }
                var kind: Int32 = 0
                size = socklen_t(MemoryLayout<Int32>.size)
                if getsockopt(number, SOL_SOCKET, SO_TYPE, &kind, &size) == 0, kind == SOCK_DGRAM, let port = outsidePort(number), port != 0 {
                    look.datagrams = true
                }
            }
        }
        (look.sent, look.received) = counts(interface)
        return look
    }

    /// The socket's port on the phone; nil: not of the internet, or of the phone itself or the tunnel (an app's end of it).
    static func outsidePort(_ number: Int32) -> UInt16? {
        var address = sockaddr_storage()
        var size = socklen_t(MemoryLayout<sockaddr_storage>.size)
        let got = withUnsafeMutablePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(number, $0, &size) }
        }
        guard got == 0 else { return nil }
        return withUnsafeBytes(of: &address) { bytes -> UInt16? in
            let port = UInt16(bytes[2]) << 8 | UInt16(bytes[3])
            switch Int32(address.ss_family) {
            case AF_INET: return ours(bytes[4], bytes[5], bytes[6]) ? nil : port
            case AF_INET6:
                // 8…23 the address: ::1, an IPv4 one inside it, the tunnel's own.
                if bytes[8 ..< 23].allSatisfy({ $0 == 0 }), bytes[23] == 1 { return nil }
                if bytes[8 ..< 18].allSatisfy({ $0 == 0 }), bytes[18] == 0xFF, bytes[19] == 0xFF { return ours(bytes[20], bytes[21], bytes[22]) ? nil : port }
                return bytes[8 ..< 14].elementsEqual([0xFD, 0xFE, 0xDC, 0xBA, 0x98, 0x76]) ? nil : port
            default: return nil
            }
        }
    }

    /// 127.0.0.0/8 and the tunnel's 172.19.0.0/24 (`ConfigBuilder`).
    private static func ours(_ first: UInt8, _ second: UInt8, _ third: UInt8) -> Bool {
        first == 127 || (first == 172 && second == 19 && third == 0)
    }

    /// The number of the interface behind the tunnel's descriptor; zero: it is not one.
    public static func interface(ofTunnel descriptor: Int32) -> UInt32 {
        var name = [CChar](repeating: 0, count: Int(IF_NAMESIZE))
        var size = socklen_t(name.count)
        // SYSPROTO_CONTROL, UTUN_OPT_IFNAME: their header is not in the iOS SDK.
        guard getsockopt(descriptor, 2, 2, &name, &size) == 0 else { return 0 }
        return if_nametoindex(name)
    }

    /// What one interface has counted: out of the phone into it, and back.
    static func counts(_ interface: UInt32) -> (sent: Count, received: Count) {
        var request: [Int32] = [CTL_NET, PF_ROUTE, 0, AF_LINK, NET_RT_IFLIST2, Int32(bitPattern: interface)]
        return withUnsafeTemporaryAllocation(byteCount: 4_096, alignment: 8) { buffer in
            var size = buffer.count
            guard interface != 0, sysctl(&request, UInt32(request.count), buffer.baseAddress, &size, nil, 0) == 0,
                  size >= MemoryLayout<if_msghdr2>.size else { return (Count(), Count()) }
            let data = buffer.loadUnaligned(as: if_msghdr2.self).ifm_data
            return (Count(packets: data.ifi_opackets, bytes: data.ifi_obytes), Count(packets: data.ifi_ipackets, bytes: data.ifi_ibytes))
        }
    }
}
#endif

/// What the looks around each sleep came to since the last line.
public struct WakeWatch: Equatable, Sendable {
    /// Between two looks, seconds the phone is awake: after the wake, no later than this the next one is taken.
    public static let step = 0.25
    /// Looks before the phone is asleep: iOS may take its time over it, or think better of it. Ten seconds, and no more.
    static let limit = 40
    /// What comes later than this after a wake did not cause it.
    static let second = 1.0

    private enum State: Equatable, Sendable {
        case idle
        /// Told to sleep and not asleep yet: the last look, and how many more there may be.
        case awake(WakeLook, left: Int)
        /// Woken: the last look before the sleep, the last one after it, when the first of them was, how long the sleep
        /// was, and whether too much time went by around it to say what came first.
        case woken(base: WakeLook, last: WakeLook, at: Double, asleep: Double, late: Bool)
    }

    private var state = State.idle
    private(set) var data = 0
    private(set) var empty = 0
    private(set) var closed = 0
    private(set) var phone = 0
    private(set) var nothing = 0
    /// Of them, with UDP open: its packets are not to be seen.
    private(set) var nothingButDatagrams = 0
    private(set) var unclear = 0
    /// Sleeps of up to 15 s, a minute, five minutes, and longer.
    private(set) var sleeps = [0, 0, 0, 0]

    public init() {}

    /// iOS is about to put the phone to sleep.
    public mutating func begin(_ look: WakeLook) {
        // Asleep again before the second after the last wake was over.
        if self.look(look), case let .woken(base, _, _, asleep, _) = state { settle(nil, base, asleep) }
        state = .awake(look, left: WakeWatch.limit)
    }

    /// One more look; false: nothing more to look for until the phone is told to sleep again.
    public mutating func look(_ new: WakeLook) -> Bool {
        let last: WakeLook
        switch state {
        case .idle: return false
        case let .awake(before, left):
            last = before
            if new.slept - before.slept < 0.5 {
                state = .awake(new, left: max(left - 1, 0))
                return left > 1
            }
        case let .woken(base, before, at, asleep, late):
            last = before
            if new.slept - before.slept < 0.5 {
                state = .woken(base: base, last: new, at: at, asleep: asleep, late: late)
                return finish(new)
            }
            settle(nil, base, asleep)
        }
        // It slept between the two looks.
        state = .woken(base: last, last: new, at: new.awake, asleep: new.slept - last.slept, late: new.awake - last.awake > 2 * WakeWatch.step)
        return finish(new)
    }

    private mutating func finish(_ new: WakeLook) -> Bool {
        guard case let .woken(base, _, at, asleep, late) = state else { return false }
        let first = base.first(before: new)
        guard first != nil || new.awake - at >= WakeWatch.second else { return true }
        settle(first.map { late ? .unclear : $0 }, base, asleep)
        state = .idle
        return false
    }

    private mutating func settle(_ first: WakeLook.First?, _ base: WakeLook, _ asleep: Double) {
        switch first {
        case .data?: data += 1
        case .empty?: empty += 1
        case .closed?: closed += 1
        case .phone?: phone += 1
        case .unclear?: unclear += 1
        case nil:
            nothing += 1
            if base.datagrams { nothingButDatagrams += 1 }
        }
        sleeps[asleep < 15 ? 0 : asleep < 60 ? 1 : asleep < 300 ? 2 : 3] += 1
    }

    /// The line for the time since the last one; the next begins at nothing.
    public mutating func take(minutes: Double, battery: [String]) -> String {
        let outside = data + empty + closed
        let values = [String(format: "%.0f", minutes)] + [outside + phone + nothing + unclear, outside, data, empty, closed, phone, nothing,
                                                          nothingButDatagrams, unclear].map(String.init) + sleeps.map(String.init) + battery
        let going = state
        self = WakeWatch()
        state = going
        // The same text as in `TunnelText.formats`.
        return CoreText.fill(CoreText.t("[wake] за %@ мин: пробуждений %@, первым пришло: снаружи %@ (данные %@, пустой пакет %@, закрытие %@), с телефона %@, ничего за секунду %@ (при открытом UDP %@), не разобрать %@; сон до 15 с %@, до минуты %@, до 5 минут %@, дольше %@; батарея %@, держится %@ мин, на зарядке %@ мин"), values)
    }
}

/// The battery as iOS tells it to apps: since iOS 17 in steps of five percent, so the line says how long the step has stood.
public struct BatteryNote: Equatable, Sendable {
    private var level: Int?
    private var since: Date?
    private var charging = false
    private var noted: Date?
    private var charged = 0.0

    public init() {}

    /// `level`: from 0 to 1, negative when iOS does not say.
    public mutating func note(level: Double, charging: Bool, now: Date) {
        if let noted, self.charging { charged += max(now.timeIntervalSince(noted), 0) }
        noted = now
        self.charging = charging
        let percent = level >= 0 ? Int((level * 100).rounded()) : nil
        if percent != self.level { since = now }
        self.level = percent
    }

    /// The level, the minutes it has stood, the minutes on the charger since the last time this was asked.
    public mutating func take(now: Date) -> [String] {
        func minutes(_ seconds: Double) -> String { String(format: "%.0f", max(seconds, 0) / 60) }
        defer { charged = 0 }
        guard let level, let since else { return ["—", "—", minutes(charged)] }
        return ["\(level) %", minutes(now.timeIntervalSince(since)), minutes(charged)]
    }
}
