import Darwin
import UIKit

/// PTLab 3.37: what the app was at when it was at work too long. The log said «40 ms» around connecting and not
/// why (the owner's logs of 3.35 and 3.36): nothing of what `LabMotionLog` knows by name had happened. While a
/// motion is counted, a thread of its own looks a few times at where the main one is, but only once that has been
/// at work for longer than a frame takes: a frame that is in time is never touched. PTLab only.
final class LabStackSampler {
    private static var depth: Int { 60 }
    private static var most: Int { 8 }
    /// Longer than this (s) and it looks; a 120 Hz screen gives a frame 8.3 ms.
    private static var limit: Double { 0.009 }

    /// Everything is written while the main thread stands still, so there is room for it before: asking for
    /// memory then could wait for ever.
    private struct Room {
        /// When the main thread went to work; 0: it waits.
        let began = UnsafeMutablePointer<Double>.allocate(capacity: 1)
        /// Which thread is to look; 0: none.
        let turn = UnsafeMutablePointer<Int>.allocate(capacity: 1)
        let taken = UnsafeMutablePointer<Int>.allocate(capacity: 1)
        let counts = UnsafeMutablePointer<Int>.allocate(capacity: LabStackSampler.most)
        let frames = UnsafeMutablePointer<UInt>.allocate(capacity: LabStackSampler.most * LabStackSampler.depth)
        let main = LabThread()

        /// On the main thread.
        init() {
            began.pointee = 0
            turn.pointee = 0
            taken.pointee = 0
        }
    }

    /// Never given back: the thread may still be looking.
    private static let room = Room()
    /// The motions counted at the moment: the list's and the outline's go on side by side.
    private static var motions = 0
    private static var turns = 0

    /// The stacks of the longest go so far.
    private var kept: [[UInt]] = []

    func start() {
        let room = Self.room
        kept = []
        Self.motions += 1
        guard Self.motions == 1 else { return }
        Self.turns += 1
        let turn = Self.turns
        room.turn.pointee = turn
        let thread = Thread { Self.look(room, turn) }
        thread.qualityOfService = .userInteractive
        thread.name = "lab.sampler"
        thread.start()
    }

    func stop() {
        Self.motions -= 1
        if Self.motions == 0 { Self.room.turn.pointee = 0 }
    }

    func working(since time: CFTimeInterval) {
        Self.room.taken.pointee = 0
        Self.room.began.pointee = time
    }

    /// `keep`: this go was the longest one.
    func waits(keep: Bool) {
        let room = Self.room
        room.began.pointee = 0
        guard keep else { return }
        kept = (0 ..< room.taken.pointee).map { index in (0 ..< room.counts[index]).map { room.frames[index * Self.depth + $0] } }
    }

    /// PTLab 3.39: all along a long go, not only as it begins (the panel's opening was seen for thirty of its
    /// hundred milliseconds): out of room, every second look is dropped, and from then on it looks half as often.
    private static func look(_ room: Room, _ turn: Int) {
        var last = 0.0, step = 1, left = 0
        while room.turn.pointee == turn {
            usleep(2500)
            let began = room.began.pointee
            if began != last {
                last = began
                step = 1
                left = 0
            }
            guard began > 0, CACurrentMediaTime() - began > limit else { continue }
            left -= 1
            guard left <= 0 else { continue }
            if room.taken.pointee == most { step *= 2 }
            left = step
            take(room, began)
        }
    }

    private static func take(_ room: Room, _ began: Double) {
        let full = room.taken.pointee == most
        let index = full ? most / 2 : room.taken.pointee
        let found = room.main.stack(into: room.frames + index * depth, most: depth) {
            guard room.began.pointee == began else { return false }
            if full { thin(room) }
            return true
        }
        guard found > 0 else { return }
        room.counts[index] = found
        room.taken.pointee = index + 1
    }

    /// The main thread stands still: no memory is asked for here either.
    private static func thin(_ room: Room) {
        for index in 0 ..< most / 2 {
            let from = index * 2 + 1
            room.counts[index] = room.counts[from]
            for place in 0 ..< room.counts[from] { room.frames[index * depth + place] = room.frames[from * depth + place] }
        }
        room.taken.pointee = most / 2
    }

    // MARK: Names

    /// The stacks of the longest go.
    var stacks: [[UInt]] { kept }

    /// «ServerListView.tick › QuartzCore CA::…, 3 of 4»: whose doing it was, the app's own part first. It takes a few
    /// milliseconds: not on the main thread.
    static func names(_ stacks: [[UInt]]) -> String {
        var said: [String: Int] = [:]
        var order: [String] = []
        for stack in stacks {
            let name = name(stack)
            if said[name] == nil { order.append(name) }
            said[name, default: 0] += 1
        }
        return order.sorted { said[$0] ?? 0 > said[$1] ?? 0 }.prefix(3).map { "\($0) ×\(said[$0] ?? 0)" }.joined(separator: "; ")
    }

    private static func name(_ stack: [UInt]) -> String {
        var system: String?
        for (index, place) in stack.enumerated() {
            var info = Dl_info()
            // A return address is that of the next instruction.
            let here = index == 0 ? place : place - 1
            guard dladdr(UnsafeRawPointer(bitPattern: here), &info) != 0, let path = info.dli_fname, let base = info.dli_fbase else { continue }
            let image = String(cString: path).split(separator: "/").last.map(String.init) ?? "?"
            let symbol = info.dli_sname.map { String(cString: $0) }
            if image.hasPrefix("PTLab") {
                let own = symbol.map(short) ?? "?"
                let offset = String(here - UInt(bitPattern: base), radix: 16)
                return "\(own)+\(offset)" + (system.map { " › \($0)" } ?? "")
            }
            // The innermost one that has a name; the kernel's and the memory's own say nothing.
            if system == nil, let symbol, symbol != "<redacted>", !image.hasPrefix("libsystem"), !image.hasPrefix("libobjc") {
                system = "\(image) \(symbol.prefix(60))"
            }
        }
        return system ?? "?"
    }

    /// «$s5PTLab14ServerListViewC4tickyy…» → «ServerListView.tick».
    static func short(_ symbol: String) -> String {
        guard symbol.hasPrefix("$s") || symbol.hasPrefix("_$s") else { return String(symbol.prefix(60)) }
        var words: [String] = [], rest = Substring(symbol.drop { $0 != "s" }.dropFirst())
        while words.count < 4, let first = rest.firstIndex(where: \.isNumber) {
            rest = rest[first...]
            let digits = rest.prefix(while: \.isNumber)
            rest = rest.dropFirst(digits.count)
            guard let length = Int(digits), length > 0, length <= rest.count else { break }
            words.append(String(rest.prefix(length)))
            rest = rest.dropFirst(length)
        }
        return words.dropFirst().prefix(2).joined(separator: ".")
    }
}

/// The thread it is made on, for another one to look where it is.
struct LabThread {
    private let thread: thread_act_t
    private let low: UInt, high: UInt

    init() {
        thread = mach_thread_self()
        high = UInt(bitPattern: pthread_get_stackaddr_np(pthread_self()))
        low = high - UInt(pthread_get_stacksize_np(pthread_self()))
    }

    /// Its return addresses, the innermost first; how many. 0: `still` it was not.
    ///
    /// Nothing in here may wait for that thread or ask for memory: it stands still, perhaps in the middle of that.
    func stack(into out: UnsafeMutablePointer<UInt>, most: Int, still: () -> Bool) -> Int {
        guard thread_suspend(thread) == KERN_SUCCESS else { return 0 }
        defer { thread_resume(thread) }
        guard still() else { return 0 }
        #if arch(arm64)
        var state = arm_thread_state64_t()
        let flavour = thread_state_flavor_t(ARM_THREAD_STATE64)
        #else
        var state = x86_thread_state64_t()
        let flavour = thread_state_flavor_t(x86_THREAD_STATE64)
        #endif
        let size = MemoryLayout.size(ofValue: state) / MemoryLayout<natural_t>.size
        var count = mach_msg_type_number_t(size)
        let answer = withUnsafeMutablePointer(to: &state) {
            $0.withMemoryRebound(to: natural_t.self, capacity: size) { thread_get_state(thread, flavour, $0, &count) }
        }
        guard answer == KERN_SUCCESS else { return 0 }
        #if arch(arm64)
        var frame = UInt(state.__fp)
        out[0] = UInt(state.__pc) & Self.address
        #else
        var frame = UInt(state.__rbp)
        out[0] = UInt(state.__rip)
        #endif
        var found = 1
        while found < most, frame >= low, frame < high - 16, frame & 7 == 0, let pair = UnsafePointer<UInt>(bitPattern: frame) {
            // A system framework's return addresses are signed in the bits above.
            let back = pair[1] & Self.address
            guard back != 0 else { break }
            out[found] = back
            found += 1
            guard pair[0] > frame else { break }
            frame = pair[0]
        }
        return found
    }

    private static var address: UInt {
        #if targetEnvironment(simulator)
        0x7FFF_FFFF_FFFF
        #else
        0x7F_FFFF_FFFF
        #endif
    }
}
