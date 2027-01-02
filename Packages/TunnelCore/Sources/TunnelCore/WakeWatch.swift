import Foundation
#if canImport(Darwin)
import Darwin
#endif

/// 5.0 beta 11 (the owner: the phone woke forty times an hour at night, and the log did not say what for): what came first
/// after each wake, how long the sleeps before them were, and the battery, for the extension's hourly `[wake]` line.
///
/// The system counts the packets of every connection by itself; the extension looks at the counts just before the phone is
/// asleep and just after it woke. No packet is read and no name or address is kept, nothing goes into the network, and the
/// timer behind the looks neither wakes the phone nor keeps it awake: overdue after a sleep, it goes off once the phone is up.

/// One look at the counts.
public struct WakeLook: Equatable, Sendable {
    /// A TCP connection of the tunnel with the outside. An empty packet (the server asks whether the phone is still there) is
    /// one of `packets` and adds no `bytes`. The number of a closed connection goes to the next one: `port` tells them apart.
    public struct Connection: Equatable, Sendable {
        public enum State: Equatable, Sendable {
            case open
            /// The other end closed it, and nobody here has yet; the other way round.
            case endedOutside, endedHere
        }

        public var number: Int32
        public var port: UInt16
        public var packets: UInt64
        public var bytes: UInt64
        public var state: State

        public init(number: Int32, port: UInt16, packets: UInt64, bytes: UInt64, state: State = .open) {
            self.number = number; self.port = port; self.packets = packets; self.bytes = bytes; self.state = state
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
        /// A connection ended, and who ended it is not to be seen; the outside and the phone, both before the look.
        case ended, both
    }

    /// The phone's system acknowledges what the tunnel hands it with packets of 52 bytes, 56 with the interface's header.
    /// An opening one has 64 (68), a question to DNS as a rule more.
    private static let receipt: UInt64 = 56

    /// What came between this look, the last before the phone slept, and `next`; nil: nothing.
    func first(before next: WakeLook) -> First? {
        var data = false, empty = false, closed = false, ended = false
        var index = 0
        for old in connections where old.state == .open {
            while index < next.connections.count, next.connections[index].number < old.number { index += 1 }
            guard index < next.connections.count, next.connections[index].number == old.number, next.connections[index].port == old.port else {
                ended = true
                continue
            }
            let new = next.connections[index]
            switch new.state {
            case .endedOutside: closed = true
            case .endedHere: ended = true
            case .open:
                if new.bytes != old.bytes { data = true } else if new.packets != old.packets { empty = true }
            }
        }
        let sent = next.sent.since(sent), received = next.received.since(received)
        // More than receipts for what the tunnel handed it.
        let asked = sent.packets > 0 && (received.packets == 0 || sent.bytes > WakeLook.receipt * sent.packets)
        if data || empty || closed || ended {
            return asked ? .both : data ? .data : empty ? .empty : closed ? .closed : .ended
        }
        // No TCP connection brought it: UDP did, if there is any. The tunnel's own part of opening a connection has 64.
        if asked { return next.datagrams && received.bytes > 64 * received.packets + 300 ? .both : .phone }
        if next.datagrams, received.bytes > WakeLook.receipt * received.packets { return .data }
        return sent.packets > 0 ? .phone : nil
    }
}

#if canImport(Darwin)
extension WakeLook {
    /// A look now; `interface`: the number of the tunnel's. A few hundred short questions to the system, none to the network.
    public static func now(interface: UInt32) -> WakeLook {
        var look = WakeLook(slept: ProcessUse.phoneSlept(), awake: Double(clock_gettime_nsec_np(CLOCK_UPTIME_RAW)) / 1_000_000_000)
        // A new descriptor gets the lowest free number, so the open ones stand close together.
        var number: Int32 = 0, free = 0
        while free < 256, number < 16_384 {
            defer { number += 1 }
            var info = tcp_connection_info()
            var size = socklen_t(MemoryLayout<tcp_connection_info>.size)
            if getsockopt(number, IPPROTO_TCP, TCP_CONNECTION_INFO, &info, &size) == 0 {
                free = 0
                let state: Connection.State
                // The states of TCP: 4 open, 5 and 8 the other end has closed, 6, 7, 9 and 10 this one has.
                switch info.tcpi_state {
                case 4: state = .open
                case 5, 8: state = .endedOutside
                case 6, 7, 9, 10: state = .endedHere
                default: continue
                }
                guard let port = outsidePort(number) else { continue }
                look.connections.append(Connection(number: number, port: port, packets: info.tcpi_rxpackets, bytes: info.tcpi_rxbytes, state: state))
                continue
            }
            let error = errno
            if error == EBADF { free += 1; continue }
            free = 0
            guard error != ENOTSOCK, !look.datagrams else { continue }
            var kind: Int32 = 0
            size = socklen_t(MemoryLayout<Int32>.size)
            if getsockopt(number, SOL_SOCKET, SO_TYPE, &kind, &size) == 0, kind == SOCK_DGRAM, let port = outsidePort(number), port != 0 {
                look.datagrams = true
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
        // Length, family, port (2); then the address: from 4 of IPv4, from 8 of IPv6.
        return withUnsafeBytes(of: address) { bytes -> UInt16? in
            let port = UInt16(bytes[2]) << 8 | UInt16(bytes[3])
            switch Int32(bytes[1]) {
            case AF_INET: return ours(bytes[4], bytes[5], bytes[6]) ? nil : port
            case AF_INET6:
                // ::1, an IPv4 one inside it, the tunnel's own.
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
#else
extension WakeLook {
    public static func now(interface _: UInt32) -> WakeLook { WakeLook(slept: 0, awake: 0) }
    public static func interface(ofTunnel _: Int32) -> UInt32 { 0 }
}
#endif

/// What the looks around each sleep came to since the last line.
public struct WakeWatch: Equatable, Sendable {
    /// Seconds to the next look before the sleep; for half a second after the wake, while who was first is being decided.
    static let step = 0.25, quick = 0.05
    /// Looks before the phone is asleep: iOS may take its time over it, or think better of it. Ten seconds of them, then
    /// one a second up to half a minute, and no more.
    static let often = 40, limit = 60
    /// What comes later than this after a wake did not cause it.
    static let second = 1.0
    /// More time awake than this between the last look before the sleep and the first after it: what came first is lost.
    static let late = 1.5

    private enum State: Equatable, Sendable {
        case idle
        /// Told to sleep and not asleep yet: the last look, and how many there have been.
        case awake(WakeLook, looks: Int)
        /// Woken: the last look before the sleep, the last one after it, when the first of them was, how long the sleep was.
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
    private(set) var ended = 0
    private(set) var both = 0
    private(set) var tooLate = 0
    /// Sleeps of up to 15 s, a minute, five minutes, and longer.
    private(set) var sleeps = [0, 0, 0, 0]

    public init() {}

    /// iOS is about to put the phone to sleep; the answer: seconds to the next look.
    public mutating func begin(_ look: WakeLook) -> Double {
        // Asleep again before the second after the last wake was over.
        if self.look(look) != nil, case let .woken(base, _, _, asleep, _) = state { settle(nil, base, asleep, false) }
        state = .awake(look, looks: 1)
        return WakeWatch.step
    }

    /// One more look; the answer: seconds to the next, nil when there is nothing to look for until the phone is told to sleep.
    public mutating func look(_ new: WakeLook) -> Double? {
        let last: WakeLook
        switch state {
        case .idle: return nil
        case let .awake(before, looks):
            last = before
            if new.slept - before.slept < 0.5 {
                state = .awake(new, looks: looks + 1)
                return looks < WakeWatch.often ? WakeWatch.step : looks < WakeWatch.limit ? 1 : nil
            }
        case let .woken(base, before, at, asleep, late):
            last = before
            if new.slept - before.slept < 0.5 {
                state = .woken(base: base, last: new, at: at, asleep: asleep, late: late)
                return finish(new)
            }
            settle(nil, base, asleep, late)
        }
        // It slept between the two looks.
        state = .woken(base: last, last: new, at: new.awake, asleep: new.slept - last.slept, late: new.awake - last.awake > WakeWatch.late)
        return finish(new)
    }

    private mutating func finish(_ new: WakeLook) -> Double? {
        guard case let .woken(base, _, at, asleep, late) = state else { return nil }
        // A hundredth over, or a clock a little short would cost another look.
        let first = base.first(before: new), passed = new.awake - at + 0.01
        guard first != nil || passed >= WakeWatch.second else { return passed < 0.5 ? WakeWatch.quick : WakeWatch.step }
        settle(first, base, asleep, late)
        state = .idle
        return nil
    }

    private mutating func settle(_ first: WakeLook.First?, _ base: WakeLook, _ asleep: Double, _ late: Bool) {
        sleeps[asleep < 15 ? 0 : asleep < 60 ? 1 : asleep < 300 ? 2 : 3] += 1
        guard let first else {
            nothing += 1
            if base.datagrams { nothingButDatagrams += 1 }
            return
        }
        guard !late else { return tooLate += 1 }
        switch first {
        case .data: data += 1
        case .empty: empty += 1
        case .closed: closed += 1
        case .phone: phone += 1
        case .ended: ended += 1
        case .both: both += 1
        }
    }

    /// The line for the time since the last one; the next begins at nothing. `battery`: from `BatteryNote`.
    public mutating func take(minutes: Double, battery: [String]) -> String {
        let outside = data + empty + closed, unclear = ended + both + tooLate
        let counts = [outside + phone + nothing + unclear, outside, data, empty, closed, phone, nothing, nothingButDatagrams, unclear, ended, both, tooLate]
        let values = [String(format: "%.0f", minutes)] + (counts + sleeps).map(String.init) + battery
        let going = state
        self = WakeWatch()
        state = going
        // The same text as in `TunnelText.formats`.
        return CoreText.fill(CoreText.t("[wake] за %@ мин: пробуждений %@, первым пришло: снаружи %@ (данные %@, пустой пакет %@, закрытие %@), с телефона %@, ничего за секунду %@ (при открытом UDP %@), не разобрать %@ (соединение закрыто %@, то и другое сразу %@, поздно %@); сон до 15 с %@, до минуты %@, до 5 минут %@, дольше %@; батарея %@, держится %@ мин, на зарядке %@ мин"), values)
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
