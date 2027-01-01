import Darwin
import UIKit

/// PTLab 3.38 (the owner: the interface lags as subscriptions open and close, and a little after the outline's
/// animation, the connect button most of all): what the main thread is busy with, part by part of a set course
/// of taps, and the app's own functions behind it by name. For the build machine's simulator only (`LabFilm`,
/// `lab.yml` with «film: profile»); no phone is ever measured like this.
final class LabProfile {
    private static let depth = 128, most = 60_000

    /// Written while the main thread stands still: there is room for all of it before.
    private struct Room {
        let on = UnsafeMutablePointer<Bool>.allocate(capacity: 1)
        let busy = UnsafeMutablePointer<Bool>.allocate(capacity: 1)
        let part = UnsafeMutablePointer<Int>.allocate(capacity: 1)
        /// Which go of the main thread it is.
        let turn = UnsafeMutablePointer<Int>.allocate(capacity: 1)
        let turns = UnsafeMutablePointer<Int>.allocate(capacity: LabProfile.most)
        let taken = UnsafeMutablePointer<Int>.allocate(capacity: 1)
        let counts = UnsafeMutablePointer<Int>.allocate(capacity: LabProfile.most)
        let parts = UnsafeMutablePointer<Int>.allocate(capacity: LabProfile.most)
        let times = UnsafeMutablePointer<Double>.allocate(capacity: LabProfile.most)
        let places = UnsafeMutablePointer<UInt>.allocate(capacity: LabProfile.most * LabProfile.depth)
        let main = LabThread()

        init() {
            on.pointee = true
            busy.pointee = true
            part.pointee = 0
            turn.pointee = 0
            taken.pointee = 0
        }
    }

    private let room = Room()
    private var names: [String] = [], seconds: [Double] = [], turns: [[(turn: Int, at: Double, time: Double)]] = []
    /// Of these parts every go longer than this is said, one by one.
    private var listed: [Int: Double] = [:]
    private var began: CFTimeInterval?, partBegan: CFTimeInterval = 0
    private var observer: CFRunLoopObserver?

    /// On the main thread.
    init() {
        let moments = CFRunLoopActivity.afterWaiting.rawValue | CFRunLoopActivity.beforeWaiting.rawValue
        let observer = CFRunLoopObserverCreateWithHandler(nil, moments, true, 2_000_001) { [weak self] _, moment in
            guard let self else { return }
            let now = CACurrentMediaTime()
            if moment == .afterWaiting {
                self.began = now
                self.room.turn.pointee += 1
            } else if let began = self.began, !self.turns.isEmpty {
                self.turns[self.turns.count - 1].append((self.room.turn.pointee, began - self.partBegan, now - began))
                self.began = nil
            }
            self.room.busy.pointee = moment == .afterWaiting
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
        self.observer = observer
        let room = room
        let thread = Thread {
            var last = CACurrentMediaTime()
            while room.on.pointee {
                usleep(900)
                let now = CACurrentMediaTime(), index = room.taken.pointee
                defer { last = now }
                guard room.busy.pointee, index < Self.most else { continue }
                let count = room.main.stack(into: room.places + index * Self.depth, most: Self.depth) { room.busy.pointee }
                guard count > 0 else { continue }
                room.counts[index] = count
                room.parts[index] = room.part.pointee
                room.turns[index] = room.turn.pointee
                room.times[index] = min(now - last, 0.005)
                room.taken.pointee = index + 1
            }
        }
        thread.qualityOfService = .userInteractive
        thread.start()
    }

    /// What follows is counted under this name. `listing`: every go of it that is longer (s) is said by itself.
    func part(_ name: String, listing: Double? = nil) {
        let now = CACurrentMediaTime()
        if !names.isEmpty { seconds.append(now - partBegan) }
        partBegan = now
        names.append(name)
        turns.append([])
        room.part.pointee = names.count - 1
        listed[names.count - 1] = listing
    }

    /// The longest go of each part of this name, and all of its goes together, in milliseconds.
    func longest(_ name: String) -> [(longest: Double, all: Double)] {
        zip(names, turns).filter { $0.0 == name }.map { (($0.1.map(\.time).max() ?? 0) * 1000, $0.1.reduce(0) { $0 + $1.time } * 1000) }
    }

    /// Where most of the time went, from the run loop inwards, and what it comes apart into there.
    private static func way(_ stacks: [(names: [String], time: Double)]) -> [String] {
        let all = stacks.reduce(0) { $0 + $1.time }
        var left = stacks, way: [String] = []
        while true {
            var next: [String: Double] = [:]
            for stack in left where way.count < stack.names.count { next[stack.names[way.count], default: 0] += stack.time }
            guard let most = next.max(by: { $0.value < $1.value }) else { return way }
            guard most.value > all * 0.5 else {
                let parts = next.sorted { $0.value > $1.value }.prefix(6).map { String(format: "%.0f ms %@", $0.value * 1000, $0.key) }
                return way + ["{" + parts.joined(separator: "; ") + "}"]
            }
            left.removeAll { way.count >= $0.names.count || $0.names[way.count] != most.key }
            way.append(most.key)
        }
    }

    /// PTLab 3.39: where the time of one go went, branch by branch, down to a fiftieth of it. A call with a single one in
    /// it stands on one line with that one.
    private static func tree(_ stacks: [(names: [String], time: Double)]) -> [String] {
        let least = max(0.002, stacks.reduce(0) { $0 + $1.time } * 0.02)
        var lines: [String] = []
        func branch(_ stacks: [(names: [String], time: Double)], _ depth: Int, _ indent: Int) {
            var parts: [String: [(names: [String], time: Double)]] = [:]
            for stack in stacks where depth < stack.names.count { parts[stack.names[depth], default: []].append(stack) }
            for (name, inner) in parts.map({ ($0.key, $0.value) }).sorted(by: { Self.sum($0.1) > Self.sum($1.1) }) {
                let time = Self.sum(inner)
                guard time >= least, lines.count < 220 else { continue }
                // Down the way it goes alone.
                var way = [name], depth = depth + 1
                while way.count < 400 {
                    var next: [String: Double] = [:]
                    for stack in inner where depth < stack.names.count { next[stack.names[depth], default: 0] += stack.time }
                    guard let only = next.max(by: { $0.value < $1.value }), only.value > time * 0.93 else { break }
                    way.append(only.key)
                    depth += 1
                }
                var short: [String] = []
                for call in way where short.last != call { short.append(call) }
                let said = short.count > 7 ? short.prefix(2) + ["…"] + short.suffix(4) : short[...]
                lines.append(String(repeating: "  ", count: indent) + String(format: "%.0f ms ", time * 1000) + said.joined(separator: " > "))
                branch(inner, depth, indent + 1)
            }
        }
        branch(stacks, 0, 0)
        return lines
    }

    private static func sum(_ stacks: [(names: [String], time: Double)]) -> Double { stacks.reduce(0) { $0 + $1.time } }

    /// Everything counted, as lines.
    func report() -> [String] {
        seconds.append(CACurrentMediaTime() - partBegan)
        room.on.pointee = false
        if let observer { CFRunLoopRemoveObserver(CFRunLoopGetMain(), observer, .commonModes) }
        usleep(5000)
        struct Place { var own: String?, name: String }
        var known: [UInt: Place] = [:], ownNames = Set<String>()
        func place(_ address: UInt) -> Place {
            if let place = known[address] { return place }
            var info = Dl_info(), place = Place(own: nil, name: "?")
            if dladdr(UnsafeRawPointer(bitPattern: address), &info) != 0 {
                let image = info.dli_fname.map { String(cString: $0).split(separator: "/").last.map(String.init) ?? "?" } ?? "?"
                let symbol = info.dli_sname.map { String(cString: $0) } ?? "?"
                place = image.hasPrefix("PTLab") ? Place(own: LabStackSampler.short(symbol), name: symbol) : Place(own: nil, name: String(symbol.prefix(80)))
            }
            known[address] = place
            if let own = place.own, own != "main", own != "" { ownNames.insert(own) }
            return place
        }
        var lines: [String] = []
        for (index, name) in names.enumerated() {
            var all = 0.0, waits = 0.0, behind: [String: Double] = [:], calls: [String: Double] = [:], system: [String: Double] = [:], ends: [String: Double] = [:]
            let longest = turns[index].max { $0.time < $1.time }
            for sample in 0 ..< room.taken.pointee where room.parts[sample] == index {
                let time = room.times[sample] * 1000
                let stack = (0 ..< room.counts[sample]).map { step -> Place in
                    let address = room.places[sample * Self.depth + step]
                    return place(step == 0 ? address : address - 1)
                }
                if stack.contains(where: { $0.name.contains("wait_for_synchronize") || $0.name.contains("send_message") }) { waits += time; continue }
                all += time
                if let end = stack.first { ends[end.own ?? end.name, default: 0] += time }
                var seen = Set<String>(), inner = ""
                for (step, place) in stack.enumerated() {
                    guard let own = place.own, own != "main", own != "" else { continue }
                    if inner.isEmpty {
                        inner = own
                        calls[own + " › " + (step > 0 ? stack[step - 1].name : "itself"), default: 0] += time
                    }
                    if seen.insert(own).inserted { behind[own, default: 0] += time }
                }
                if inner.isEmpty {
                    var once = Set<String>()
                    for place in stack where place.own == nil && once.insert(place.name).inserted { system[place.name, default: 0] += time }
                }
            }
            let took = turns[index].map { $0.time * 1000 }
            lines.append(String(format: "== %@: %.1f s, busy %.0f ms (and %.0f waiting for the screen); turns over 8 ms: %d, over 16: %d, the longest %.1f", name, seconds[index],
                                all, waits, took.filter { $0 > 8.3 }.count, took.filter { $0 > 16.6 }.count, took.max() ?? 0))
            func top(_ title: String, _ counts: [String: Double], _ count: Int, below: Double = .infinity) {
                for (what, time) in counts.filter({ $0.value >= max(1.5, all * 0.015) && $0.value < below }).sorted(by: { $0.value > $1.value }).prefix(count) {
                    lines.append(String(format: "   %@ %6.0f ms  %@", title, time, what))
                }
            }
            top("own ", behind, 26)
            top("call", calls, 16)
            top("sys ", system, 14, below: all * 0.9)
            top("end ", ends, 14)
            /// All that was seen of one go, from the run loop inwards.
            func seen(_ turn: Int) -> [(names: [String], time: Double)] {
                (0 ..< room.taken.pointee).filter { room.turns[$0] == turn }.map { sample in
                    ((0 ..< room.counts[sample]).reversed().map { step -> String in
                        let address = room.places[sample * Self.depth + step], here = place(step == 0 ? address : address - 1)
                        return here.own ?? here.name
                    }, room.times[sample])
                }
            }
            if let least = listed[index] {
                for turn in turns[index] where turn.time >= least {
                    let stacks = seen(turn.turn)
                    var own: [String: Double] = [:]
                    for stack in stacks { for name in Set(stack.names) where ownNames.contains(name) { own[name, default: 0] += stack.time } }
                    let said = own.sorted { $0.value > $1.value }.prefix(7).map { String(format: "%@ %.0f", $0.key, $0.value * 1000) }
                    lines.append(String(format: "   at %.2f s: %.1f ms; ", turn.at, turn.time * 1000) + said.joined(separator: ", ") + " | " + Self.way(stacks).suffix(7).joined(separator: " > "))
                    if turn.time > 0.012 { lines += Self.tree(stacks).map { "      | " + $0 } }
                }
            }
            guard let longest, longest.time > 0.016 else { continue }
            let stacks = seen(longest.turn)
            lines.append("   the longest: " + Self.way(stacks).suffix(22).joined(separator: " > "))
            if longest.time > 0.04, listed[index] == nil { lines += Self.tree(stacks).map { "      | " + $0 } }
        }
        return lines
    }
}
