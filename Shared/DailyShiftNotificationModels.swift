import Foundation

struct DailyShiftNotificationSettings: Codable, Equatable, Sendable {
    var isEnabled: Bool
    var hour: Int
    var minute: Int

    static let `default` = DailyShiftNotificationSettings(
        isEnabled: false,
        hour: 20,
        minute: 30
    )
}

protocol DailyShiftNotificationSettingsStoring: AnyObject {
    func load() -> DailyShiftNotificationSettings
    func save(_ settings: DailyShiftNotificationSettings)
}

final class UserDefaultsDailyShiftNotificationSettingsStore: DailyShiftNotificationSettingsStoring {
    private let key = "dingli.shift.daily-notification.v1"
    private let defaults: UserDefaults
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func load() -> DailyShiftNotificationSettings {
        guard let data = defaults.data(forKey: key),
              let value = try? decoder.decode(DailyShiftNotificationSettings.self, from: data) else {
            return .default
        }
        return value
    }

    func save(_ settings: DailyShiftNotificationSettings) {
        guard let data = try? encoder.encode(settings) else {
            return
        }
        defaults.set(data, forKey: key)
    }
}

enum ShiftNotificationAuthorization: Equatable, Sendable {
    case notDetermined
    case denied
    case authorized
}

struct ShiftNotificationRequestSpec: Equatable, Sendable {
    let identifier: String
    let title: String
    let body: String
    let hour: Int
    let minute: Int
    let year: Int
    let month: Int
    let day: Int
    let userInfo: [String: String]
}

protocol ShiftNotificationScheduling: AnyObject {
    func authorizationStatus() async -> ShiftNotificationAuthorization
    func requestAuthorization() async throws -> Bool
    func replaceDailyShiftRequests(_ requests: [ShiftNotificationRequestSpec]) async throws
}

enum ShiftNotificationUpdateResult: Equatable, Sendable {
    case success
    case permissionDenied
    case failed
}

enum ShiftNotificationDeepLink {
    static let dateKey = "dingli.notification.date"
    static let destination = "dingli.notification.destination"
    static let todayDestination = "today"

    static func date(
        from userInfo: [AnyHashable: Any],
        calendar: Calendar
    ) -> Date? {
        guard let raw = userInfo[dateKey] as? String else {
            return nil
        }
        let parts = raw.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else {
            return nil
        }
        return calendar.date(
            from: DateComponents(year: parts[0], month: parts[1], day: parts[2])
        )
    }
}

extension Notification.Name {
    static let dingLiOpenDateFromNotification = Notification.Name(
        "dingli.open-date-from-notification"
    )
}

enum ShiftNotificationPlanner {
    static let identifierPrefix = "dingli.shift.daily."
    static let title = "每日排班提醒"

    static func requests(
        settings: DailyShiftNotificationSettings,
        snapshot: CalendarSnapshot,
        calendar: Calendar,
        now: Date = Date(),
        days: Int = 30
    ) -> [ShiftNotificationRequestSpec] {
        guard settings.isEnabled else {
            return []
        }
        let today = calendar.startOfDay(for: now)
        return (0..<max(1, days)).compactMap { offset in
            guard let targetDay = calendar.date(byAdding: .day, value: offset, to: today) else {
                return nil
            }
            var components = calendar.dateComponents([.year, .month, .day], from: targetDay)
            components.hour = settings.hour
            components.minute = settings.minute
            guard let triggerDate = calendar.date(from: components),
                  triggerDate > now,
                  let year = components.year,
                  let month = components.month,
                  let day = components.day else {
                return nil
            }
            let dateKey = LocalShiftOverrideFactory.dateKey(targetDay, calendar: calendar)
            return ShiftNotificationRequestSpec(
                identifier: identifierPrefix + dateKey,
                title: title,
                body: body(for: targetDay, snapshot: snapshot, calendar: calendar),
                hour: settings.hour,
                minute: settings.minute,
                year: year,
                month: month,
                day: day,
                userInfo: [
                    ShiftNotificationDeepLink.dateKey: dateKey,
                    ShiftNotificationDeepLink.destination: ShiftNotificationDeepLink.todayDestination
                ]
            )
        }
    }

    static func body(
        for targetDay: Date,
        snapshot: CalendarSnapshot,
        calendar: Calendar
    ) -> String {
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: targetDay) ?? targetDay
        let todayShift = effectiveShift(on: targetDay, snapshot: snapshot, calendar: calendar)
        let tomorrowShift = effectiveShift(on: tomorrow, snapshot: snapshot, calendar: calendar)
        return "今天：\(description(for: todayShift))\n明天：\(description(for: tomorrowShift))"
    }

    static func description(for shift: AttendanceShift?) -> String {
        guard let shift else {
            return "暂无排班数据"
        }
        if shift.isRestDay || shift.name.contains("休") || shift.name.contains("假") {
            return "休息"
        }
        if shift.timeSummary == "时段待同步" {
            return shift.name
        }
        let normalized = shift.timeSummary
            .replacingOccurrences(of: "–", with: "-")
            .replacingOccurrences(of: " · ", with: " / ")
        return "\(shift.name) \(normalized)"
    }

    private static func effectiveShift(
        on date: Date,
        snapshot: CalendarSnapshot,
        calendar: Calendar
    ) -> AttendanceShift? {
        snapshot.attendanceShifts.first {
            calendar.isSameDay($0.date, date) &&
                $0.sourceLabel != "示例排班" &&
                $0.sourceLabel != "示例"
        }
    }
}

final class ShiftNotificationCoordinator {
    private let center: ShiftNotificationScheduling
    private let preferences: DailyShiftNotificationSettingsStoring

    init(
        center: ShiftNotificationScheduling,
        preferences: DailyShiftNotificationSettingsStoring = UserDefaultsDailyShiftNotificationSettingsStore()
    ) {
        self.center = center
        self.preferences = preferences
    }

    func settings() -> DailyShiftNotificationSettings {
        preferences.load()
    }

    func setEnabled(
        _ enabled: Bool,
        snapshot: CalendarSnapshot,
        calendar: Calendar,
        now: Date = Date()
    ) async -> ShiftNotificationUpdateResult {
        var settings = preferences.load()
        if !enabled {
            settings.isEnabled = false
            preferences.save(settings)
            do {
                try await center.replaceDailyShiftRequests([])
                return .success
            } catch {
                return .failed
            }
        }

        var authorization = await center.authorizationStatus()
        if authorization == .notDetermined {
            do {
                let granted = try await center.requestAuthorization()
                authorization = granted ? .authorized : .denied
            } catch {
                return .failed
            }
        }
        guard authorization == .authorized else {
            return .permissionDenied
        }

        settings.isEnabled = true
        preferences.save(settings)
        let requests = ShiftNotificationPlanner.requests(
            settings: settings,
            snapshot: snapshot,
            calendar: calendar,
            now: now
        )
        do {
            try await center.replaceDailyShiftRequests(requests)
            return .success
        } catch {
            settings.isEnabled = false
            preferences.save(settings)
            return .failed
        }
    }

    func updateTime(
        hour: Int,
        minute: Int,
        snapshot: CalendarSnapshot,
        calendar: Calendar,
        now: Date = Date()
    ) async -> ShiftNotificationUpdateResult {
        let safeHour = min(23, max(0, hour))
        let safeMinute = min(59, max(0, minute))
        var settings = preferences.load()
        settings.hour = safeHour
        settings.minute = safeMinute
        preferences.save(settings)
        return await refresh(
            snapshot: snapshot,
            calendar: calendar,
            now: now
        )
    }

    @discardableResult
    func refresh(
        snapshot: CalendarSnapshot,
        calendar: Calendar,
        now: Date = Date()
    ) async -> ShiftNotificationUpdateResult {
        let settings = preferences.load()
        let requests = settings.isEnabled
            ? ShiftNotificationPlanner.requests(
                settings: settings,
                snapshot: snapshot,
                calendar: calendar,
                now: now
            )
            : []
        do {
            try await center.replaceDailyShiftRequests(requests)
            return .success
        } catch {
            return .failed
        }
    }
}
