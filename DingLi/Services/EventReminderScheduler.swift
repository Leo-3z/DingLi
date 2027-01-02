import Foundation
import UserNotifications

enum EventReminderScheduler {
    private static let identifierPrefix = "dingli.event.reminder."

    static func requestAuthorizationIfNeeded() async -> Bool {
        let center = UNUserNotificationCenter.current()
        let status = await center.notificationSettings().authorizationStatus
        switch status {
        case .authorized, .provisional, .ephemeral:
            return true
        case .denied:
            return false
        case .notDetermined:
            return (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
        @unknown default:
            return false
        }
    }

    static func schedule(for event: CalendarEvent, calendar: Calendar) async throws {
        await cancel(eventID: event.id)
        guard event.source == .local,
              let minutesBefore = event.reminderMinutesBefore,
              minutesBefore >= 0 else {
            return
        }
        let triggerDate = event.start.addingTimeInterval(-TimeInterval(minutesBefore * 60))
        guard triggerDate > Date() else {
            return
        }
        let components = calendar.dateComponents(
            [.year, .month, .day, .hour, .minute],
            from: triggerDate
        )
        let content = UNMutableNotificationContent()
        content.title = event.title
        content.body = reminderBody(minutesBefore: minutesBefore)
        content.sound = .default
        content.userInfo = [
            ShiftNotificationDeepLink.dateKey: LocalShiftOverrideFactory.dateKey(
                event.start,
                calendar: calendar
            ),
            ShiftNotificationDeepLink.destination: ShiftNotificationDeepLink.todayDestination
        ]
        let trigger = UNCalendarNotificationTrigger(
            dateMatching: components,
            repeats: false
        )
        let request = UNNotificationRequest(
            identifier: identifierPrefix + event.id,
            content: content,
            trigger: trigger
        )
        try await UNUserNotificationCenter.current().add(request)
    }

    static func cancel(eventID: String) async {
        UNUserNotificationCenter.current()
            .removePendingNotificationRequests(
                withIdentifiers: [identifierPrefix + eventID]
            )
    }

    private static func reminderBody(minutesBefore: Int) -> String {
        switch minutesBefore {
        case 0: return "日程现在开始"
        case 5: return "日程将在 5 分钟后开始"
        case 15: return "日程将在 15 分钟后开始"
        case 30: return "日程将在 30 分钟后开始"
        case 60: return "日程将在 1 小时后开始"
        case 1_440: return "日程将在明天开始"
        default:
            if minutesBefore % 60 == 0 {
                return "日程将在 \(minutesBefore / 60) 小时后开始"
            }
            return "日程将在 \(minutesBefore) 分钟后开始"
        }
    }
}
