import UIKit

/// PTLab 3.35: how evenly the servers panel moved, for the service log. A recording of the screen
/// shows that a frame came late, not why; this tells the app's own lateness from the
/// screen's. Counted: the frames the app was called for, those of them that came later than
/// a 120 Hz screen's next one, and the longest the app was at work in one go, with all that it sends to the
/// screen. PTLab 3.36: whatever it was at work on, and what that was: a frame came late around connecting,
/// and the log did not say why. PTLab 3.37 (the owner: is it 120 Hz?): the rate the screen went at; the accent on
/// its way round a subscription (`AccentFlow`) has a line of its own; and what has no name here is looked for
/// (`LabStackSampler`).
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
    private var observer: CFRunLoopObserver?
    /// The servers' rows filled in this go.
    var filled = 0
    /// What else happened in it.
    private var events: [String] = []
    /// What the longest one was busy with.
    private var cause = ""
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
        cause = ""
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
        } else {
            let most = began.map { now - $0 > longest } ?? false
            sampler.waits(keep: most)
            if most, let began {
                longest = now - began
                cause = (events + (filled > 0 ? ["rows \(filled)"] : [])).joined(separator: ", ")
            }
        }
        began = on ? now : nil
        filled = 0
        events = []
    }

    func frame(_ link: CADisplayLink) {
        if frames > 0, link.timestamp - last > 0.0125 { late += 1 }
        frames += 1
        given += link.targetTimestamp - link.timestamp
        last = link.timestamp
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
        let cause = longest > 1.0 / 120 ? cause : "", stacks = longest > 0.009 ? sampler.stacks : []
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 0.5) {
            let causes = [cause, LabStackSampler.names(stacks)].filter { !$0.isEmpty }.joined(separator: "; ")
            DispatchQueue.main.async { App.shared.core.note(line + (causes.isEmpty ? "" : " (\(causes))"), level: 4) }
        }
    }
}
