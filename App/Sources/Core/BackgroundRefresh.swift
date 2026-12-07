import BackgroundTasks
import TunnelCore
import UIKit

/// 3.13.1 (the owner: «the scheduled update at 2:00 happened at 6:30, only when I opened
/// the app»): subscriptions were updated only while the app was open. Now iOS is asked
/// to wake the app in the background at «Время обновления» (`BGAppRefreshTask`). iOS
/// chooses the moment itself — not before the time asked, often a little after it, and
/// not at all after the app was swiped away from the app switcher.
enum BackgroundRefresh {
    static var identifier: String { (Bundle.main.bundleIdentifier ?? "com.personaltunnelapp") + ".refresh" }

    /// At launch, before it ends (iOS's rule).
    static func register() {
        #if !LAB
        BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: .main) { task in
            handle(task)
        }
        #endif
    }

    /// Asks for the next wake-up: when the first subscription is next due.
    static func schedule() {
        #if !LAB
        let scheduler = BGTaskScheduler.shared
        let remote = App.shared.library.subscriptions.filter(\.isRemote)
        guard Prefs.autoUpdateSubscriptions, !remote.isEmpty else {
            scheduler.cancel(taskRequestWithIdentifier: identifier)
            return
        }
        let hour = Prefs.subscriptionUpdateHour
        let now = Date()
        let next = remote.map { SubscriptionSchedule.nextDue(updatedAt: $0.updatedAt, now: now, hour: hour) }.min() ?? now
        let request = BGAppRefreshTaskRequest(identifier: identifier)
        request.earliestBeginDate = max(next, now.addingTimeInterval(60))
        scheduler.cancel(taskRequestWithIdentifier: identifier)
        do {
            try scheduler.submit(request)
        } catch {
            App.shared.core.note(Lf("Фоновое обновление подписок не запланировано: %@", error.localizedDescription), level: 4)
        }
        #endif
    }

    private static func handle(_ task: BGTask) {
        var finished = false
        let finish = { (success: Bool) in
            guard !finished else { return }
            finished = true
            schedule()
            task.setTaskCompleted(success: success)
        }
        task.expirationHandler = { DispatchQueue.main.async { finish(false) } }
        App.shared.refreshInBackground { success in finish(success) }
    }
}
