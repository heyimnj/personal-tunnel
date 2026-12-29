import TunnelCore
import UIKit

/// 5.0 beta 6: notes how long the app is on screen, by the hour, for the copied log (`ScreenTime`): iOS puts the lit
/// screen down to the app in front, in the same figure as the VPN's work. Written once, as the app leaves the screen.
final class ScreenWatch {
    private static let key = "pt.diagnostic.screen"
    /// Nil: not on screen.
    private var began: Date?
    /// The process's use at the last note; from zero, so its launch counts too.
    private var noted = ProcessUse()

    init() {
        let center = NotificationCenter.default
        center.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            // Active again without having left the screen (Control Center, a call's banner): it goes on.
            guard let self, self.began == nil else { return }
            self.began = Date()
        }
        center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
            guard let self, self.began != nil else { return }
            let use = ProcessUse.now()
            Prefs.defaults.set(self.time(upTo: use).encoded(), forKey: ScreenWatch.key)
            self.began = nil
            self.noted = use
        }
    }

    /// What is stored, with the stay that goes on now.
    private func time(upTo use: ProcessUse) -> ScreenTime {
        var time = ScreenTime.decode(Prefs.defaults.data(forKey: ScreenWatch.key)) ?? ScreenTime()
        if let began { time.add(from: began, to: Date(), use: use.since(noted)) }
        return time
    }

    var lines: [String] { time(upTo: .now()).lines }

    /// «Удалить все данные».
    func erase() {
        Prefs.defaults.removeObject(forKey: ScreenWatch.key)
        noted = .now()
        if began != nil { began = Date() }
    }
}
