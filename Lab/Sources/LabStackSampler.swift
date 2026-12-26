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
        /// The main thread and where its stack is.
        let thread: thread_act_t
        let low: UInt, high: UInt

        /// On the main thread.
        init() {
            began.pointee = 0
            turn.pointee = 0
            taken.pointee = 0
            thread = mach_thread_self()
            high = UInt(bitPattern: pthread_get_stackaddr_np(pthread_self()))
            low = high - UInt(pthread_get_stacksize_np(pthread_self()))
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

    private static func look(_ room: Room, _ turn: Int) {
        while room.turn.pointee == turn {
            usleep(2500)
            let began = room.began.pointee
            guard began > 0, CACurrentMediaTime() - began > limit, room.taken.pointee < most else { continue }
            take(room, began)
        }
    }

    /// Nothing in here may wait for the main thread or ask for memory: it stands still, perhaps in the middle of that.
    private static func take(_ room: Room, _ began: Double) {
        guard thread_suspend(room.thread) == KERN_SUCCESS else { return }
        defer { thread_resume(room.thread) }
        guard room.began.pointee == began else { return }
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
            $0.withMemoryRebound(to: natural_t.self, capacity: size) { thread_get_state(room.thread, flavour, $0, &count) }
        }
        guard answer == KERN_SUCCESS else { return }
        #if arch(arm64)
        var frame = UInt(state.__fp)
        let place = UInt(state.__pc)
        #else
        var frame = UInt(state.__rbp)
        let place = UInt(state.__rip)
        #endif
        let out = room.frames + room.taken.pointee * depth
        out[0] = place
        var found = 1
        while found < depth, frame >= room.low, frame < room.high - 16, frame & 7 == 0, let pair = UnsafePointer<UInt>(bitPattern: frame) {
            // A system framework's return addresses are signed in the bits above.
            let back = pair[1] & address
            guard back != 0 else { break }
            out[found] = back
            found += 1
            guard pair[0] > frame else { break }
            frame = pair[0]
        }
        room.counts[room.taken.pointee] = found
        room.taken.pointee += 1
    }

    private static var address: UInt {
        #if targetEnvironment(simulator)
        0x7FFF_FFFF_FFFF
        #else
        0x7F_FFFF_FFFF
        #endif
    }

    // MARK: Names

    /// «ServerListView.tick › QuartzCore CA::…, 3 of 4»: whose doing it was, the app's own part first.
    var names: String {
        var said: [String: Int] = [:]
        var order: [String] = []
        for stack in kept {
            let name = Self.name(stack)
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
    private static func short(_ symbol: String) -> String {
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
