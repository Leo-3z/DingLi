import BackgroundTasks
import UIKit

final class AppDelegate: NSObject, UIApplicationDelegate {
    weak var model: AppModel?

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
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
