import Foundation
import TunnelCore
import UIKit

/// 5.0 beta 8: what the extension tells while the app runs (`TunnelNotice`), a name and nothing else. One posted while the app
/// was suspended is heard once it goes on.
enum TunnelNotices {
    static func listen() {
        for name in [TunnelNotice.autoMoved, TunnelNotice.networkMoved] {
            CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), nil, { _, _, _, _, _ in
                DispatchQueue.main.async { App.shared.auto.catchUp() }
            }, name as CFString, nil, .deliverImmediately)
        }
        // 5.0: what went wrong there (`TunnelAlert`), now or once the app is opened.
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), nil, { _, _, _, _, _ in TunnelNotices.tellSoon() },
                                        TunnelNotice.alert as CFString, nil, .deliverImmediately)
        NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in tellSoon() }
    }

    /// A moment later: by then the tunnel's state has been read.
    private static func tellSoon() { DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { tell() } }

    private static func tell() {
        let defaults = AppGroup.defaults
        guard UIApplication.shared.applicationState == .active, let alert = defaults.string(forKey: SharedKey.alert).flatMap(TunnelAlert.init(rawValue:)) else { return }
        defaults.removeObject(forKey: SharedKey.alert)
        let isOff = App.shared.tunnel.state.value == .disconnected
        switch alert {
        case .coreDown:
            guard !isOff else { return }
            App.shared.notice.value = L("Ядро не запустилось заново, интернета через VPN нет. Выключите и снова включите VPN.")
        case .networkFailed:
            // The error itself still there: nobody has said it (`TunnelController.sync` does when it sees the VPN go).
            guard isOff, defaults.string(forKey: SharedKey.lastTunnelError) != nil else { return }
            defaults.removeObject(forKey: SharedKey.lastTunnelError)
            App.shared.notice.value = L("VPN выключился: после смены сети не загрузился ни один сервер. Подключитесь снова.")
        }
    }
}
