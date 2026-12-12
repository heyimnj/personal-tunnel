import UIKit

// PTLab 2.0: the app itself (../App) is the Lab; the screen of variants opens from the
// flask button (LabOverlay). 2.81 (the owner): only the trial options not yet decided.

/// What the lab remembers between launches.
enum LabSettings {
    private static let defaults = UserDefaults.standard

    /// 3.6.21: the connection starts as a session of 19 hours (a busy day, a quiet
    /// night, a busy morning), so analytics shows what a long one looks like.
    static var longSession: Bool {
        // 2.19: off by default — the new «Трафик по времени» is about a fresh session.
        get { defaults.bool(forKey: "lab.longSession2") }
        set { defaults.set(newValue, forKey: "lab.longSession2") }
    }
}
