import Foundation
import UserNotifications

final class UNShiftNotificationScheduler: ShiftNotificationScheduling {
    private let center: UNUserNotificationCenter

    init(center: UNUserNotificationCenter = .current()) {
        self.center = center
    }

    func authorizationStatus() async -> ShiftNotificationAuthorization {
        let status = await center.notificationSettings().authorizationStatus
        switch status {
        case .authorized, .provisional, .ephemeral:
            return .authorized
        case .denied:
            return .denied
        case .notDetermined:
            return .notDetermined
        @unknown default:
            return .denied
        }
    }

    func requestAuthorization() async throws -> Bool {
        try await center.requestAuthorization(options: [.alert, .sound, .badge])
    }

    func replaceDailyShiftRequests(
        _ requests: [ShiftNotificationRequestSpec]
    ) async throws {
        let pending = await center.pendingNotificationRequests()
        let existingIdentifiers = pending
            .map(\.identifier)
            .filter { $0.hasPrefix(ShiftNotificationPlanner.identifierPrefix) }
        if !existingIdentifiers.isEmpty {
            center.removePendingNotificationRequests(withIdentifiers: existingIdentifiers)
        }

        for spec in requests {
            let content = UNMutableNotificationContent()
            content.title = spec.title
            content.body = spec.body
            content.sound = .default
            content.userInfo = spec.userInfo

            var components = DateComponents()
            components.year = spec.year
            components.month = spec.month
            components.day = spec.day
            components.hour = spec.hour
            components.minute = spec.minute
            let trigger = UNCalendarNotificationTrigger(
                dateMatching: components,
                repeats: false
            )
            let request = UNNotificationRequest(
                identifier: spec.identifier,
                content: content,
                trigger: trigger
            )
            try await center.add(request)
        }
    }
}
