import Foundation
import TunnelCore
import UIKit
import UserNotifications

/// 5.0 beta 8: what the extension tells while the app runs (`TunnelNotice`), a name and nothing else. One posted while the app
/// was suspended is heard once it goes on.
enum TunnelNotices {
    static func listen() {
        for name in [TunnelNotice.autoMoved, TunnelNotice.networkMoved] {
            CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), nil, { _, _, _, _, _ in
                DispatchQueue.main.async { App.shared.auto.catchUp() }
            }, name as CFString, nil, .deliverImmediately)
        }
        // 5.0: the extension's own word to the owner (`TunnelAlert`). Quiet, in the Notification Centre: nothing is asked for it.
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .provisional]) { _, _ in }
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), nil, { _, _, _, _, _ in
            DispatchQueue.main.async { TunnelNotices.tellCoreDown() }
        }, TunnelNotice.coreDown as CFString, nil, .deliverImmediately)
        NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            DispatchQueue.main.async { tellCoreDown() }
        }
        NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { _ in leaveLanguage() }
        leaveLanguage()
    }

    /// For the extension's notifications.
    private static func leaveLanguage() { AppGroup.defaults.set(CoreText.russian, forKey: SharedKey.russian) }

    /// 5.0: the VPN is on and carries nothing: said in the app too, once.
    private static func tellCoreDown() {
        guard UIApplication.shared.applicationState == .active, AppGroup.defaults.bool(forKey: SharedKey.coreDown) else { return }
        AppGroup.defaults.removeObject(forKey: SharedKey.coreDown)
        guard App.shared.tunnel.state.value != .disconnected else { return }
        App.shared.notice.value = L("Ядро не запустилось заново, интернета через VPN нет. Выключите и снова включите VPN.")
    }
}
