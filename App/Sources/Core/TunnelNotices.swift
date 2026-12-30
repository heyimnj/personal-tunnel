import Foundation
import TunnelCore

/// 5.0 beta 8: what the extension tells while the app runs (`TunnelNotice`), a name and nothing else. One posted while the app
/// was suspended is heard once it goes on.
enum TunnelNotices {
    static func listen() {
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), nil, { _, _, _, _, _ in
            DispatchQueue.main.async { App.shared.auto.catchUp() }
        }, TunnelNotice.autoMoved as CFString, nil, .deliverImmediately)
    }
}
