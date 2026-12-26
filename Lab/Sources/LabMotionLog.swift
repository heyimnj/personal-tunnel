import UIKit

/// PTLab 3.35: how evenly the servers panel moved, for the service log. A recording of the screen
/// shows that a frame came late, not why; this tells the app's own lateness from the
/// screen's. Counted: the frames the app was called for, those of them that came later than
/// a 120 Hz screen's next one, and the longest the app was at work in one go, with all that it sends to the
/// screen. PTLab 3.36: whatever it was at work on, and what that was: a frame came late around connecting,
/// and the log did not say why. PTLab 3.37 (the owner: is it 120 Hz?): the rate the screen went at; the accent on
/// its way round a subscription (`AccentFlow`) has a line of its own; and what has no name here is looked for
/// (`LabStackSampler`). PTLab 3.40 (the owner's log: some ten frames late each time the panel opened, and one reason for
/// all of them): every go that took longer than a frame, with its moment, and how many frames came late while the app
/// had nothing to do. The connect button's mark is Core Animation's now (`TunnelGlyph`): its line tells of the app alone.
final class LabMotionLog {
    private let name: String
    private var frames = 0
    /// How long the screen gave each frame, all of them together.
    private var given: CFTimeInterval = 0
    private var late = 0
    private var last: CFTimeInterval = 0
    /// When the app went to work; nil: it waits.
    private var began: CFTimeInterval?
    private var longest: CFTimeInterval = 0
    /// Frames that came late while the app had next to nothing to do.
    private var idle = 0
    /// It has been at work for so long since it was last called for a frame, and that was then.
    private var busy: CFTimeInterval = 0, called: CFTimeInterval = 0
    private var start: CFTimeInterval = 0
    private var observer: CFRunLoopObserver?
    /// The servers' rows filled in this go.
    var filled = 0
    /// What else happened in it.
    private var events: [String] = []
    /// A go that took longer than a frame.
    private struct Go {
        /// So long after the motion began.
        let at: CFTimeInterval, long: CFTimeInterval
        /// What it was busy with.
        let cause: String, stacks: [[UInt]]
    }
    /// The longest of them.
    private var goes: [Go] = []
    private let sampler = LabStackSampler()

    init(_ name: String) {
        self.name = name
        let app = App.shared
        app.tunnel.state.observe(self, fireNow: false) { [weak self] state in self?.happened("VPN \(state)") }
        app.orderChanged.observe(self) { [weak self] in self?.happened("order") }
        app.store.library.observe(self, fireNow: false) { [weak self] _ in self?.happened("library") }
        app.latency.changed.observe(self, fireNow: false) { [weak self] _ in self?.happened("ping") }
    }

    private func happened(_ event: String) {
        if observer != nil { events.append(event) }
    }

    func begin() {
        frames = 0
        given = 0
        late = 0
        longest = 0
        idle = 0
        busy = 0
        goes = []
        start = CACurrentMediaTime()
        called = start
        sampler.start()
        work(true)
        // After Core Animation's own (2 000 000): what the frame changed has been sent by then.
        let moments = CFRunLoopActivity.afterWaiting.rawValue | CFRunLoopActivity.beforeWaiting.rawValue
        let observer = CFRunLoopObserverCreateWithHandler(nil, moments, true, 2_000_001) { [weak self] _, moment in
            self?.work(moment == .afterWaiting)
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
        self.observer = observer
    }

    private func work(_ on: Bool) {
        let now = CACurrentMediaTime()
        if on {
            sampler.working(since: now)
        } else if let began {
            let long = now - began, stacks = sampler.waits(keep: long > 0.009)
            busy += now - max(began, called)
            longest = max(longest, long)
            if long > 0.009 {
                goes.append(Go(at: began - start, long: long, cause: (events + (filled > 0 ? ["rows \(filled)"] : [])).joined(separator: ", "), stacks: stacks))
                if goes.count > 10, let least = goes.indices.min(by: { goes[$0].long < goes[$1].long }) { goes.remove(at: least) }
            }
        }
        began = on ? now : nil
        filled = 0
        events = []
    }

    func frame(_ link: CADisplayLink) {
        let now = CACurrentMediaTime(), worked = busy + now - max(began ?? now, called)
        if frames > 0, link.timestamp - last > 0.0125 {
            late += 1
            if worked < 0.006 { idle += 1 }
        }
        busy = 0
        called = now
        frames += 1
        given += link.targetTimestamp - link.timestamp
        last = link.timestamp
    }

    // MARK: What goes by itself

    /// The frames of what Core Animation plays, counted by a link of its own.
    private var link: CADisplayLink?
    private var until: CFTimeInterval = 0

    /// It plays until then.
    func watch(until end: CFTimeInterval) {
        until = end
        guard link == nil else { return }
        begin()
        let link = CADisplayLink(target: LabTicker(self), selector: #selector(LabTicker.tick(_:)))
        link.preferredFrameRateRange = .full
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    fileprivate func tick(_ link: CADisplayLink) {
        frame(link)
        guard link.timestamp >= until else { return }
        link.invalidate()
        self.link = nil
        end()
    }

    deinit { stop() }

    private func stop() {
        guard let observer else { return }
        CFRunLoopRemoveObserver(CFRunLoopGetMain(), observer, .commonModes)
        self.observer = nil
        sampler.stop()
    }

    /// PTLab 3.38: the names are looked up aside, and the line comes a moment later. That took the main thread a few
    /// milliseconds right as a motion ended, and another, the connect button's, say, may have been on its way.
    func end() {
        work(false)
        stop()
        guard frames > 10 else { return }
        let line = Lf("[lab] %@: %@ кадров, экран %@ Гц, опоздало %@, самый долгий занял %@ мс", name,
                      "\(frames)", String(format: "%.0f", Double(frames) / max(0.001, given)), "\(late)", String(format: "%.1f", longest * 1000))
        let goes = goes, longest = longest, idle = idle
        self.goes = []
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 0.5) {
            var said = goes.map { go in
                let why = [go.cause, LabStackSampler.names(go.stacks, most: go.long == longest ? 4 : 2)].filter { !$0.isEmpty }.joined(separator: "; ")
                return String(format: "%.2f s: %.1f ms", go.at, go.long * 1000) + (why.isEmpty ? "" : " " + why)
            }
            if idle > 0 { said.append("late while idle: \(idle)") }
            DispatchQueue.main.async { App.shared.core.note(line + (said.isEmpty ? "" : " (\(said.joined(separator: " | ")))"), level: 4) }
        }
    }
}

/// Holds the log weakly for its display link (which retains its target).
private final class LabTicker: NSObject {
    private weak var owner: LabMotionLog?
    init(_ owner: LabMotionLog) { self.owner = owner }

    @objc func tick(_ link: CADisplayLink) {
        guard let owner else { return link.invalidate() }
        owner.tick(link)
    }
}
