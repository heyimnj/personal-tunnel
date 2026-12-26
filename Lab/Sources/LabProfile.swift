import Darwin
import UIKit

/// PTLab 3.38 (the owner: the interface lags as subscriptions open and close, and a little after the outline's
/// animation, the connect button most of all): what the main thread is busy with, part by part of a set course
/// of taps, and the app's own functions behind it by name. For the build machine's simulator only (`LabFilm`,
/// `lab.yml` with «film: profile»); no phone is ever measured like this.
final class LabProfile {
    private static let depth = 64, most = 60_000

    /// Written while the main thread stands still: there is room for all of it before.
    private struct Room {
        let on = UnsafeMutablePointer<Bool>.allocate(capacity: 1)
        let busy = UnsafeMutablePointer<Bool>.allocate(capacity: 1)
        let part = UnsafeMutablePointer<Int>.allocate(capacity: 1)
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
            taken.pointee = 0
        }
    }

    private let room = Room()
    private var names: [String] = [], seconds: [Double] = [], turns: [[Double]] = []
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
            } else if let began = self.began, !self.turns.isEmpty {
                self.turns[self.turns.count - 1].append(now - began)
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
                room.times[index] = min(now - last, 0.005)
                room.taken.pointee = index + 1
            }
        }
        thread.qualityOfService = .userInteractive
        thread.start()
    }

    /// What follows is counted under this name.
    func part(_ name: String) {
        let now = CACurrentMediaTime()
        if !names.isEmpty { seconds.append(now - partBegan) }
        partBegan = now
        names.append(name)
        turns.append([])
        room.part.pointee = names.count - 1
    }

    /// Everything counted, as lines.
    func report() -> [String] {
        seconds.append(CACurrentMediaTime() - partBegan)
        room.on.pointee = false
        if let observer { CFRunLoopRemoveObserver(CFRunLoopGetMain(), observer, .commonModes) }
        usleep(5000)
        struct Place { var own: String?, name: String }
        var known: [UInt: Place] = [:]
        func place(_ address: UInt) -> Place {
            if let place = known[address] { return place }
            var info = Dl_info(), place = Place(own: nil, name: "?")
            if dladdr(UnsafeRawPointer(bitPattern: address), &info) != 0 {
                let image = info.dli_fname.map { String(cString: $0).split(separator: "/").last.map(String.init) ?? "?" } ?? "?"
                let symbol = info.dli_sname.map { String(cString: $0) } ?? "?"
                place = image.hasPrefix("PTLab") ? Place(own: LabStackSampler.short(symbol), name: symbol) : Place(own: nil, name: String(symbol.prefix(80)))
            }
            known[address] = place
            return place
        }
        var lines: [String] = []
        for (index, name) in names.enumerated() {
            var all = 0.0, waits = 0.0, behind: [String: Double] = [:], calls: [String: Double] = [:], system: [String: Double] = [:]
            for sample in 0 ..< room.taken.pointee where room.parts[sample] == index {
                let time = room.times[sample] * 1000
                let stack = (0 ..< room.counts[sample]).map { step -> Place in
                    let address = room.places[sample * Self.depth + step]
                    return place(step == 0 ? address : address - 1)
                }
                if stack.contains(where: { $0.name.contains("wait_for_synchronize") || $0.name.contains("send_message") }) { waits += time; continue }
                all += time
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
            let took = turns[index].map { $0 * 1000 }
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
        }
        return lines
    }
}
