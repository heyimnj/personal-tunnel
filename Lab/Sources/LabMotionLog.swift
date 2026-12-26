import UIKit

/// PTLab 3.35: how evenly the servers panel moved, for the service log. A recording of the screen
/// shows that a frame came late, not why; this tells the app's own lateness from the
/// screen's. Counted: the frames the app was called for, those of them that came later than
/// a 120 Hz screen's next one, and the longest it took for one, with all that it sends to the screen.
final class LabMotionLog {
    private var frames = 0
    private var late = 0
    private var last: CFTimeInterval = 0
    /// When the work on this frame began; nil: it is done.
    private var began: CFTimeInterval?
    private var longest: CFTimeInterval = 0
    private var observer: CFRunLoopObserver?

    func begin() {
        frames = 0
        late = 0
        longest = 0
        began = nil
        // After Core Animation's own (2 000 000): what the frame changed has been sent by then.
        let observer = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.beforeWaiting.rawValue, true, 2_000_001) { [weak self] _, _ in
            guard let self, let began = self.began else { return }
            self.began = nil
            self.longest = max(self.longest, CACurrentMediaTime() - began)
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
        self.observer = observer
    }

    func frame(_ link: CADisplayLink) {
        began = CACurrentMediaTime()
        if frames > 0, link.timestamp - last > 0.0125 { late += 1 }
        frames += 1
        last = link.timestamp
    }

    deinit { stop() }

    private func stop() {
        if let observer { CFRunLoopRemoveObserver(CFRunLoopGetMain(), observer, .commonModes) }
        observer = nil
    }

    func end() {
        stop()
        guard frames > 10 else { return }
        App.shared.core.note(Lf("[lab] Список серверов: %@ кадров, опоздало %@, самый долгий занял %@ мс",
                                "\(frames)", "\(late)", String(format: "%.1f", longest * 1000)), level: 4)
    }
}
