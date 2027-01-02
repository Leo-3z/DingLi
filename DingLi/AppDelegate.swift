import BackgroundTasks
import UIKit
import UserNotifications

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    weak var model: AppModel?

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        BGTaskScheduler.shared.register(
            forTaskWithIdentifier: SharedConfig.refreshTaskIdentifier,
            using: nil
        ) { [weak self] task in
            guard let refreshTask = task as? BGAppRefreshTask else {
                task.setTaskCompleted(success: false)
                return
            }
            self?.handle(refreshTask)
        }
        BackgroundRefreshScheduler.schedule()
        return true
    }

    func applicationDidEnterBackground(_ application: UIApplication) {
        BackgroundRefreshScheduler.schedule()
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let userInfo = response.notification.request.content.userInfo
        if response.actionIdentifier == UNProactiveNotificationScheduler.helpfulAction ||
            response.actionIdentifier == UNProactiveNotificationScheduler.notHelpfulAction,
           let category = userInfo[UNProactiveNotificationScheduler.categoryKey] as? String {
            let helpful = response.actionIdentifier == UNProactiveNotificationScheduler.helpfulAction
            await MainActor.run {
                self.model?.recordProactiveFeedback(
                    category: category,
                    helpful: helpful
                )
            }
            return
        }
        guard userInfo[ShiftNotificationDeepLink.dateKey] != nil else {
            return
        }
        await MainActor.run {
            NotificationCenter.default.post(
                name: .dingLiOpenDateFromNotification,
                object: nil,
                userInfo: userInfo
            )
        }
    }

    private func handle(_ task: BGAppRefreshTask) {
        BackgroundRefreshScheduler.schedule()
        let operation = Task { @MainActor [weak self] in
            guard let self, let model = self.model else {
                task.setTaskCompleted(success: false)
                return
            }
            await model.sync(force: true)
            task.setTaskCompleted(success: model.lastError == nil)
        }
        task.expirationHandler = {
            operation.cancel()
        }
    }
}
