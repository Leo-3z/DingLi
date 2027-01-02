import Foundation
import UserNotifications

final class UNProactiveNotificationScheduler: ProactiveNotificationScheduling {
    static let categoryIdentifier = "DINGLI_PROACTIVE_INSIGHT"
    static let helpfulAction = "DINGLI_FEEDBACK_HELPFUL"
    static let notHelpfulAction = "DINGLI_FEEDBACK_NOT_HELPFUL"
    static let categoryKey = "dingli.proactive.category"
    static let insightKey = "dingli.proactive.insight"
    private let center: UNUserNotificationCenter

    init(center: UNUserNotificationCenter = .current()) {
        self.center = center
        registerCategories()
    }

    func authorizationStatus() async -> ShiftNotificationAuthorization {
        let status = await center.notificationSettings().authorizationStatus
        switch status {
        case .authorized, .provisional, .ephemeral: return .authorized
        case .denied: return .denied
        case .notDetermined: return .notDetermined
        @unknown default: return .denied
        }
    }

    func requestAuthorization() async throws -> Bool {
        try await center.requestAuthorization(options: [.alert, .sound, .badge])
    }

    func replaceProactiveRequests(_ requests: [ProactiveNotificationRequest]) async throws {
        let pending = await center.pendingNotificationRequests()
        let ids = pending.map(\.identifier).filter {
            $0.hasPrefix(ProactiveNotificationPlanner.identifierPrefix) ||
                $0.hasPrefix(ShiftNotificationPlanner.identifierPrefix)
        }
        if !ids.isEmpty {
            center.removePendingNotificationRequests(withIdentifiers: ids)
        }
        for request in requests {
            let content = UNMutableNotificationContent()
            content.title = request.title
            content.body = request.body
            content.sound = .default
            content.categoryIdentifier = Self.categoryIdentifier
            var userInfo: [String: String] = [
                ShiftNotificationDeepLink.dateKey: request.dateKey,
                Self.categoryKey: request.category.rawValue
            ]
            if let key = request.insightKey {
                userInfo[Self.insightKey] = key
            }
            content.userInfo = userInfo

            let trigger: UNNotificationTrigger
            if request.triggerDate.timeIntervalSinceNow < 60 {
                trigger = UNTimeIntervalNotificationTrigger(
                    timeInterval: max(1, request.triggerDate.timeIntervalSinceNow),
                    repeats: false
                )
            } else {
                let components = Calendar.current.dateComponents(
                    [.year, .month, .day, .hour, .minute],
                    from: request.triggerDate
                )
                trigger = UNCalendarNotificationTrigger(
                    dateMatching: components,
                    repeats: false
                )
            }
            try await center.add(
                UNNotificationRequest(
                    identifier: request.identifier,
                    content: content,
                    trigger: trigger
                )
            )
        }
    }

    private func registerCategories() {
        let helpful = UNNotificationAction(
            identifier: Self.helpfulAction,
            title: "有帮助"
        )
        let notHelpful = UNNotificationAction(
            identifier: Self.notHelpfulAction,
            title: "不需要"
        )
        let category = UNNotificationCategory(
            identifier: Self.categoryIdentifier,
            actions: [helpful, notHelpful],
            intentIdentifiers: [],
            options: []
        )
        center.setNotificationCategories([category])
    }
}
