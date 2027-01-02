import Foundation

enum ProactiveRuleKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case dailyBriefing
    case nextDayShift
    case beforeShift
    case upcomingEvent
    case shiftChange
    case calendarConflict
    case dailySummary
    case weeklySummary

    var id: String { rawValue }

    var title: String {
        switch self {
        case .dailyBriefing: return "每日排班摘要"
        case .nextDayShift: return "次日排班提醒"
        case .beforeShift: return "上班前提醒"
        case .upcomingEvent: return "日程即将开始"
        case .shiftChange: return "排班变化检测"
        case .calendarConflict: return "日程与排班冲突"
        case .dailySummary: return "每日信息摘要"
        case .weeklySummary: return "每周安排总结"
        }
    }

    var symbol: String {
        switch self {
        case .dailyBriefing: return "clock.badge.checkmark"
        case .nextDayShift: return "calendar.badge.clock"
        case .beforeShift: return "alarm"
        case .upcomingEvent: return "calendar.badge.exclamationmark"
        case .shiftChange: return "arrow.triangle.2.circlepath"
        case .calendarConflict: return "exclamationmark.triangle"
        case .dailySummary: return "list.bullet.clipboard"
        case .weeklySummary: return "calendar"
        }
    }
}

struct ProactiveSettings: Codable, Equatable, Sendable {
    var isEnabled: Bool = false
    var dailyBriefingEnabled: Bool = true
    var dailyBriefingHour: Int = 20
    var dailyBriefingMinute: Int = 30
    var nextDayShiftEnabled: Bool = true
    var beforeShiftEnabled: Bool = true
    var beforeShiftMinutes: Int = 60
    var upcomingEventEnabled: Bool = true
    var upcomingEventMinutes: Int = 15
    var shiftChangeEnabled: Bool = true
    var conflictEnabled: Bool = true
    var dailySummaryEnabled: Bool = true
    var weeklySummaryEnabled: Bool = true
    var weeklySummaryWeekday: Int = 1
    var weeklySummaryHour: Int = 20
    var weeklySummaryMinute: Int = 0
    var muteRestDayReminders: Bool = false
    var feedbackScores: [String: Int] = [:]
    var deletedRules: [ProactiveRuleKind] = []

    static let `default` = ProactiveSettings()

    func isRuleAvailable(_ kind: ProactiveRuleKind) -> Bool {
        !deletedRules.contains(kind) && isRuleEnabled(kind)
    }

    func isRuleEnabled(_ kind: ProactiveRuleKind) -> Bool {
        switch kind {
        case .dailyBriefing: return dailyBriefingEnabled
        case .nextDayShift: return nextDayShiftEnabled
        case .beforeShift: return beforeShiftEnabled
        case .upcomingEvent: return upcomingEventEnabled
        case .shiftChange: return shiftChangeEnabled
        case .calendarConflict: return conflictEnabled
        case .dailySummary: return dailySummaryEnabled
        case .weeklySummary: return weeklySummaryEnabled
        }
    }

    mutating func setRule(_ kind: ProactiveRuleKind, enabled: Bool) {
        switch kind {
        case .dailyBriefing: dailyBriefingEnabled = enabled
        case .nextDayShift: nextDayShiftEnabled = enabled
        case .beforeShift: beforeShiftEnabled = enabled
        case .upcomingEvent: upcomingEventEnabled = enabled
        case .shiftChange: shiftChangeEnabled = enabled
        case .calendarConflict: conflictEnabled = enabled
        case .dailySummary: dailySummaryEnabled = enabled
        case .weeklySummary: weeklySummaryEnabled = enabled
        }
        if enabled {
            deletedRules.removeAll { $0 == kind }
        }
    }

    mutating func deleteRule(_ kind: ProactiveRuleKind) {
        setRule(kind, enabled: false)
        if !deletedRules.contains(kind) {
            deletedRules.append(kind)
        }
    }
}

protocol ProactiveSettingsStoring: AnyObject {
    func load() -> ProactiveSettings
    func save(_ settings: ProactiveSettings)
}

final class UserDefaultsProactiveSettingsStore: ProactiveSettingsStoring {
    private let key = "dingli.proactive.settings.v1"
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func load() -> ProactiveSettings {
        guard let data = defaults.data(forKey: key),
              let settings = try? JSONDecoder().decode(ProactiveSettings.self, from: data) else {
            return .default
        }
        return settings
    }

    func save(_ settings: ProactiveSettings) {
        guard let data = try? JSONEncoder().encode(settings) else { return }
        defaults.set(data, forKey: key)
    }
}

struct ProactiveTask: Identifiable, Equatable, Sendable {
    let id: ProactiveRuleKind
    let title: String
    let symbol: String
    let isEnabled: Bool
    let scheduleText: String
}

enum ProactiveTaskManager {
    static func tasks(from settings: ProactiveSettings) -> [ProactiveTask] {
        ProactiveRuleKind.allCases.map { kind in
            ProactiveTask(
                id: kind,
                title: kind.title,
                symbol: kind.symbol,
                isEnabled: settings.isRuleAvailable(kind),
                scheduleText: scheduleText(kind, settings: settings)
            )
        }
    }

    private static func scheduleText(
        _ kind: ProactiveRuleKind,
        settings: ProactiveSettings
    ) -> String {
        switch kind {
        case .dailyBriefing:
            return String(format: "每天 %02d:%02d", settings.dailyBriefingHour, settings.dailyBriefingMinute)
        case .nextDayShift:
            return "每日摘要时附带次日班次"
        case .beforeShift:
            return "上班前 \(settings.beforeShiftMinutes) 分钟"
        case .upcomingEvent:
            return "优先使用日程提醒，否则提前 \(settings.upcomingEventMinutes) 分钟"
        case .shiftChange:
            return "检测到钉钉排班变化后去重提醒"
        case .calendarConflict:
            return "日程与最终排班重叠时提醒"
        case .dailySummary:
            return "汇总当日注意事项与准备事项"
        case .weeklySummary:
            let weekday = ["周日", "周一", "周二", "周三", "周四", "周五", "周六"][
                min(6, max(0, settings.weeklySummaryWeekday - 1))
            ]
            return String(
                format: "%@ %02d:%02d 预览下周安排",
                weekday,
                settings.weeklySummaryHour,
                settings.weeklySummaryMinute
            )
        }
    }
}

enum ProactivePriority: Int, Codable, Comparable, Sendable {
    case low = 0
    case normal = 1
    case high = 2
    case urgent = 3

    static func < (lhs: ProactivePriority, rhs: ProactivePriority) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

struct ProactiveInsight: Identifiable, Equatable, Sendable {
    let id: String
    let category: ProactiveRuleKind
    let priority: ProactivePriority
    let title: String
    let body: String
    let dateKey: String
    let dedupeKey: String
    let triggerDate: Date

    init(
        category: ProactiveRuleKind,
        priority: ProactivePriority,
        title: String,
        body: String,
        dateKey: String,
        dedupeKey: String,
        triggerDate: Date
    ) {
        self.id = dedupeKey
        self.category = category
        self.priority = priority
        self.title = title
        self.body = body
        self.dateKey = dateKey
        self.dedupeKey = dedupeKey
        self.triggerDate = triggerDate
    }
}

enum ScheduleChangeKind: String, Sendable {
    case added
    case removed
    case shiftChanged
    case timeChanged
    case workToRest
    case restToWork
}

struct ScheduleChange: Equatable, Sendable {
    let date: Date
    let dateKey: String
    let kind: ScheduleChangeKind
    let previous: AttendanceShift?
    let current: AttendanceShift?
    let isShadowedByManualOverride: Bool
    let dedupeKey: String
}

enum ScheduleMonitor {
    static func compare(
        previous: [AttendanceShift],
        current: [AttendanceShift],
        overrides: [LocalShiftOverride],
        calendar: Calendar
    ) -> [ScheduleChange] {
        let previousByDay: [Date: AttendanceShift] = Dictionary(grouping: previous) {
            calendar.startOfDay(for: $0.date)
        }.compactMapValues(\.first)
        let currentByDay: [Date: AttendanceShift] = Dictionary(grouping: current) {
            calendar.startOfDay(for: $0.date)
        }.compactMapValues(\.first)
        let days = Set(previousByDay.keys).union(currentByDay.keys).sorted()
        var changes: [ScheduleChange] = []

        for day in days {
            let before = previousByDay[day]
            let after = currentByDay[day]
            if before == nil && after == nil {
                continue
            }
            let dateKey = LocalShiftOverrideFactory.dateKey(day, calendar: calendar)
            let shadowed = overrides.contains {
                calendar.isSameDay($0.date, day)
            }
            let kind: ScheduleChangeKind?
            if before == nil {
                kind = .added
            } else if after == nil {
                kind = .removed
            } else if let before, let after {
                if before.isRestDay != after.isRestDay {
                    kind = before.isRestDay ? .restToWork : .workToRest
                } else if before.name != after.name {
                    kind = .shiftChanged
                } else if signature(before) != signature(after) {
                    kind = .timeChanged
                } else {
                    kind = nil
                }
            } else {
                kind = nil
            }
            guard let kind else { continue }
            changes.append(
                ScheduleChange(
                    date: day,
                    dateKey: dateKey,
                    kind: kind,
                    previous: before,
                    current: after,
                    isShadowedByManualOverride: shadowed,
                    dedupeKey: "\(dateKey)|\(kind.rawValue)|\(signature(before))|\(signature(after))"
                )
            )
        }
        return changes
    }

    private static func signature(_ shift: AttendanceShift?) -> String {
        guard let shift else { return "none" }
        let segments = shift.segments.map {
            "\($0.start?.minutesFromDayStart ?? -1)-\($0.end?.minutesFromDayStart ?? -1)"
        }.joined(separator: ",")
        return "\(shift.name)|\(shift.isRestDay)|\(segments)|\(shift.workMinutes ?? -1)"
    }
}

struct ScheduleConflict: Equatable, Sendable {
    let event: CalendarEvent
    let shift: AttendanceShift
    let dedupeKey: String
}

enum CalendarMonitor {
    static func conflicts(
        events: [CalendarEvent],
        shifts: [AttendanceShift],
        calendar: Calendar
    ) -> [ScheduleConflict] {
        let timedEvents = events.filter {
            !$0.isAllDay && $0.status != .cancelled
        }
        var result: [ScheduleConflict] = []
        for shift in shifts where !shift.isRestDay {
            for segment in shift.segments {
                guard let start = segment.start?.date(on: shift.date, calendar: calendar),
                      let end = segment.end?.date(on: shift.date, calendar: calendar),
                      end > start else {
                    continue
                }
                for event in timedEvents where event.start < end && event.end > start {
                    let dateKey = LocalShiftOverrideFactory.dateKey(shift.date, calendar: calendar)
                    result.append(
                        ScheduleConflict(
                            event: event,
                            shift: shift,
                            dedupeKey: "conflict|\(dateKey)|\(event.id)|\(Int(event.start.timeIntervalSince1970))|\(shift.name)"
                        )
                    )
                }
            }
        }
        return result
    }
}

enum ProactiveInsightEngine {
    static func dailyBriefing(
        for day: Date,
        snapshot: CalendarSnapshot,
        calendar: Calendar,
        includeToday: Bool = true,
        includeTomorrow: Bool = true
    ) -> (title: String, body: String, dateKey: String)? {
        let shiftToday = finalShift(on: day, snapshot: snapshot, calendar: calendar)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: day) ?? day
        let shiftTomorrow = finalShift(on: tomorrow, snapshot: snapshot, calendar: calendar)
        guard (includeToday && shiftToday != nil) ||
                (includeTomorrow && shiftTomorrow != nil) else {
            return nil
        }
        let dateKey = LocalShiftOverrideFactory.dateKey(day, calendar: calendar)
        var lines: [String] = []
        if includeToday {
            lines.append("今天：\(ShiftNotificationPlanner.description(for: shiftToday))")
        }
        if includeTomorrow {
            lines.append("明天：\(ShiftNotificationPlanner.description(for: shiftTomorrow))")
        }
        if includeToday, includeTomorrow,
           let todayStart = shiftStart(shiftToday, calendar: calendar),
           let tomorrowStart = shiftStart(shiftTomorrow, calendar: calendar) {
            let delta = tomorrowStart - todayStart
            if delta >= 60 {
                lines.append("明天上班比今天晚 \(delta / 60) 小时。")
            } else if delta <= -60 {
                lines.append("明天上班比今天早 \((-delta) / 60) 小时。")
            }
        } else if let tomorrow = shiftTomorrow, tomorrow.isRestDay {
            lines.append("明天休息。")
        }
        return (
            includeToday ? "每日排班提醒" : "次日排班提醒",
            lines.joined(separator: "\n"),
            dateKey
        )
    }

    static func warnings(
        snapshot: CalendarSnapshot,
        changes: [ScheduleChange],
        calendar: Calendar,
        now: Date,
        settings: ProactiveSettings
    ) -> [ProactiveInsight] {
        guard settings.isEnabled else { return [] }
        var insights: [ProactiveInsight] = []
        let today = calendar.startOfDay(for: now)

        if settings.isRuleAvailable(.shiftChange) {
            for change in changes {
                if settings.muteRestDayReminders &&
                    (change.kind == .workToRest || change.previous?.isRestDay == true || change.current?.isRestDay == true) {
                    continue
                }
                let title = "排班发生变化"
                var text = "\(shortDate(change.date, calendar: calendar))：\(shiftDescription(change.previous)) → \(shiftDescription(change.current))"
                if change.isShadowedByManualOverride {
                    text += "\n你设置了手动班次，当前仍以手动调整结果为准。"
                }
                insights.append(
                    ProactiveInsight(
                        category: .shiftChange,
                        priority: change.isShadowedByManualOverride ? .normal : .high,
                        title: title,
                        body: text,
                        dateKey: change.dateKey,
                        dedupeKey: change.dedupeKey,
                        triggerDate: now.addingTimeInterval(2)
                    )
                )
            }
        }

        if settings.isRuleAvailable(.calendarConflict) {
            for conflict in CalendarMonitor.conflicts(
                events: snapshot.events,
                shifts: snapshot.attendanceShifts,
                calendar: calendar
            ) {
                let relevantEnd = now.addingTimeInterval(7 * 86_400)
                guard conflict.event.end > now, conflict.event.start < relevantEnd else {
                    continue
                }
                insights.append(
                    ProactiveInsight(
                        category: .calendarConflict,
                        priority: .high,
                        title: "日程与排班冲突",
                        body: "\(DingLiDateFormatter.time(conflict.event.start, calendar: calendar)) 的「\(conflict.event.title)」与 \(conflict.shift.name) 重叠，请提前安排。",
                        dateKey: LocalShiftOverrideFactory.dateKey(conflict.event.start, calendar: calendar),
                        dedupeKey: conflict.dedupeKey,
                        triggerDate: now.addingTimeInterval(3)
                    )
                )
            }
        }

        if settings.isRuleAvailable(.upcomingEvent) {
            for event in snapshot.events where !event.isAllDay && event.start > now && event.start < now.addingTimeInterval(6 * 3_600) {
                let minutesBefore = event.reminderMinutesBefore ?? settings.upcomingEventMinutes
                guard event.source != .local || event.reminderMinutesBefore == nil else {
                    continue
                }
                let trigger = event.start.addingTimeInterval(-TimeInterval(minutesBefore * 60))
                guard trigger > now else { continue }
                insights.append(
                    ProactiveInsight(
                        category: .upcomingEvent,
                        priority: .normal,
                        title: "日程即将开始",
                        body: "\(DingLiDateFormatter.monthDay(event.start, calendar: calendar)) \(DingLiDateFormatter.time(event.start, calendar: calendar))「\(event.title)」即将开始。",
                        dateKey: LocalShiftOverrideFactory.dateKey(event.start, calendar: calendar),
                        dedupeKey: "event|\(event.id)|\(Int(event.start.timeIntervalSince1970))",
                        triggerDate: trigger
                    )
                )
            }
        }

        if settings.isRuleAvailable(.dailySummary) {
            let workDays = consecutiveWorkDays(snapshot: snapshot, endingAt: today, calendar: calendar)
            if workDays >= 5 {
                insights.append(
                    ProactiveInsight(
                        category: .dailySummary,
                        priority: .normal,
                        title: "连续工作提醒",
                        body: "你已经连续工作 \(workDays) 天，请在合适时间安排休息。",
                        dateKey: LocalShiftOverrideFactory.dateKey(today, calendar: calendar),
                        dedupeKey: "consecutive|\(LocalShiftOverrideFactory.dateKey(today, calendar: calendar))|\(workDays)",
                        triggerDate: now.addingTimeInterval(4)
                    )
                )
            }
            let todayEvents = snapshot.events.filter {
                !$0.isAllDay && $0.occurs(on: today, calendar: calendar)
            }
            if todayEvents.count >= 5 {
                insights.append(
                    ProactiveInsight(
                        category: .dailySummary,
                        priority: .normal,
                        title: "今日日程较多",
                        body: "今天共有 \(todayEvents.count) 项定时日程，建议预留缓冲时间。",
                        dateKey: LocalShiftOverrideFactory.dateKey(today, calendar: calendar),
                        dedupeKey: "busyday|\(LocalShiftOverrideFactory.dateKey(today, calendar: calendar))|\(todayEvents.count)",
                        triggerDate: now.addingTimeInterval(5)
                    )
                )
            }
        }

        return insights.filter { shouldSurface($0, settings: settings) }
    }

    static func weeklyPreview(
        nextWeekStart: Date,
        snapshot: CalendarSnapshot,
        calendar: Calendar
    ) -> (title: String, body: String, dateKey: String)? {
        let days = (0..<7).compactMap {
            calendar.date(byAdding: .day, value: $0, to: nextWeekStart)
        }
        let shifts = days.compactMap { finalShift(on: $0, snapshot: snapshot, calendar: calendar) }
        guard !shifts.isEmpty else { return nil }
        let workCount = shifts.filter { !$0.isRestDay }.count
        let restCount = shifts.filter(\.isRestDay).count
        let eventCount = snapshot.events.filter { event in
            guard let last = days.last, let end = calendar.date(byAdding: .day, value: 1, to: last) else { return false }
            return event.start < end && event.end > nextWeekStart
        }.count
        let dateKey = LocalShiftOverrideFactory.dateKey(nextWeekStart, calendar: calendar)
        return (
            "下周安排预览",
            "下周共 \(workCount) 个工作日、\(restCount) 个休息日，另有 \(eventCount) 项日程。建议提前查看班次变化和重要日程。",
            dateKey
        )
    }

    static func shouldSurface(
        _ insight: ProactiveInsight,
        settings: ProactiveSettings
    ) -> Bool {
        if insight.priority >= .high {
            return true
        }
        return (settings.feedbackScores[insight.category.rawValue] ?? 0) > -2
    }

    private static func finalShift(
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

    private static func shiftStart(
        _ shift: AttendanceShift?,
        calendar: Calendar
    ) -> Int? {
        guard let shift, !shift.isRestDay,
              let start = shift.segments.compactMap(\.start).first else {
            return nil
        }
        return start.hour * 60 + start.minute
    }

    private static func consecutiveWorkDays(
        snapshot: CalendarSnapshot,
        endingAt day: Date,
        calendar: Calendar
    ) -> Int {
        var count = 0
        for offset in 0..<14 {
            guard let date = calendar.date(byAdding: .day, value: -offset, to: day),
                  let shift = finalShift(on: date, snapshot: snapshot, calendar: calendar) else {
                break
            }
            if shift.isRestDay {
                break
            }
            count += 1
        }
        return count
    }

    private static func shiftDescription(_ shift: AttendanceShift?) -> String {
        guard let shift else { return "无排班" }
        return "\(shift.name) \(shift.timeSummary)"
    }

    private static func shortDate(_ date: Date, calendar: Calendar) -> String {
        "\(DingLiDateFormatter.monthDay(date, calendar: calendar)) \(DingLiDateFormatter.shortWeekday(date, calendar: calendar))"
    }
}

struct ProactiveNotificationRequest: Equatable, Sendable {
    let identifier: String
    let title: String
    let body: String
    let triggerDate: Date
    let dateKey: String
    let category: ProactiveRuleKind
    let insightKey: String?
}

protocol ProactiveNotificationScheduling: AnyObject {
    func authorizationStatus() async -> ShiftNotificationAuthorization
    func requestAuthorization() async throws -> Bool
    func replaceProactiveRequests(_ requests: [ProactiveNotificationRequest]) async throws
}

protocol ProactiveStateStoring: AnyObject {
    func loadNotifiedKeys() -> [String: Date]
    func saveNotifiedKeys(_ keys: [String: Date])
}

final class UserDefaultsProactiveStateStore: ProactiveStateStoring {
    private let key = "dingli.proactive.notified.v1"
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    func loadNotifiedKeys() -> [String: Date] {
        guard let data = defaults.data(forKey: key),
              let values = try? JSONDecoder().decode([String: Date].self, from: data) else {
            return [:]
        }
        return values
    }

    func saveNotifiedKeys(_ keys: [String: Date]) {
        guard let data = try? JSONEncoder().encode(keys) else { return }
        defaults.set(data, forKey: key)
    }
}

enum ProactiveNotificationPlanner {
    static let identifierPrefix = "dingli.proactive."

    static func scheduledRequests(
        settings: ProactiveSettings,
        snapshot: CalendarSnapshot,
        changes: [ScheduleChange],
        calendar: Calendar,
        now: Date,
        days: Int = 30
    ) -> [ProactiveNotificationRequest] {
        guard settings.isEnabled else { return [] }
        var requests: [ProactiveNotificationRequest] = []
        let today = calendar.startOfDay(for: now)

        let includeToday = settings.isRuleAvailable(.dailyBriefing) ||
            settings.isRuleAvailable(.dailySummary)
        let includeTomorrow = settings.isRuleAvailable(.nextDayShift)
        if includeToday || includeTomorrow {
            for offset in 0..<days {
                guard let day = calendar.date(byAdding: .day, value: offset, to: today),
                      let briefing = ProactiveInsightEngine.dailyBriefing(
                        for: day,
                        snapshot: snapshot,
                        calendar: calendar,
                        includeToday: includeToday,
                        includeTomorrow: includeTomorrow
                      ),
                      let trigger = date(
                        day,
                        hour: settings.dailyBriefingHour,
                        minute: settings.dailyBriefingMinute,
                        calendar: calendar
                      ),
                      trigger > now else {
                    continue
                }
                requests.append(
                    ProactiveNotificationRequest(
                        identifier: "\(identifierPrefix)daily.\(briefing.dateKey)",
                        title: briefing.title,
                        body: briefing.body,
                        triggerDate: trigger,
                        dateKey: briefing.dateKey,
                        category: .dailyBriefing,
                        insightKey: nil
                    )
                )
            }
        }

        if settings.isRuleAvailable(.upcomingEvent) {
            for event in snapshot.events where !event.isAllDay && event.status != .cancelled {
                if event.source == .local, event.reminderMinutesBefore != nil {
                    continue
                }
                let minutesBefore = event.reminderMinutesBefore ?? settings.upcomingEventMinutes
                let trigger = event.start.addingTimeInterval(-TimeInterval(minutesBefore * 60))
                guard trigger > now.addingTimeInterval(6 * 3_600),
                      trigger < now.addingTimeInterval(TimeInterval(days * 86_400)) else {
                    continue
                }
                let dateKey = LocalShiftOverrideFactory.dateKey(event.start, calendar: calendar)
                requests.append(
                    ProactiveNotificationRequest(
                        identifier: "\(identifierPrefix)event.\(event.id).\(Int(event.start.timeIntervalSince1970))",
                        title: "日程即将开始",
                        body: "「\(event.title)」将在 \(minutesBefore) 分钟后开始\(event.location.map { "，地点：\($0)" } ?? "")。",
                        triggerDate: trigger,
                        dateKey: dateKey,
                        category: .upcomingEvent,
                        insightKey: nil
                    )
                )
            }
        }

        if settings.isRuleAvailable(.beforeShift) {
            for shift in snapshot.attendanceShifts where !shift.isRestDay {
                guard shift.sourceLabel != "示例排班",
                      let start = shift.segments.compactMap(\.start).first?.date(on: shift.date, calendar: calendar) else {
                    continue
                }
                let trigger = start.addingTimeInterval(-TimeInterval(settings.beforeShiftMinutes * 60))
                guard trigger > now,
                      trigger < now.addingTimeInterval(TimeInterval(days * 86_400)) else {
                    continue
                }
                let dateKey = LocalShiftOverrideFactory.dateKey(shift.date, calendar: calendar)
                requests.append(
                    ProactiveNotificationRequest(
                        identifier: "\(identifierPrefix)before.\(dateKey)",
                        title: "上班前提醒",
                        body: "\(DingLiDateFormatter.monthDay(shift.date, calendar: calendar)) \(shift.name) \(shift.timeSummary)，还有 \(settings.beforeShiftMinutes) 分钟上班。",
                        triggerDate: trigger,
                        dateKey: dateKey,
                        category: .beforeShift,
                        insightKey: nil
                    )
                )
            }
        }

        if settings.isRuleAvailable(.weeklySummary) {
            let currentWeekStart = calendar.startOfWeek(for: now)
            for offset in 1...6 {
                guard let weekStart = calendar.date(byAdding: .weekOfYear, value: offset, to: currentWeekStart),
                      let trigger = weekdayDate(
                        weekStart: weekStart,
                        weekday: settings.weeklySummaryWeekday,
                        hour: settings.weeklySummaryHour,
                        minute: settings.weeklySummaryMinute,
                        calendar: calendar
                      ),
                      trigger > now,
                      let preview = ProactiveInsightEngine.weeklyPreview(
                        nextWeekStart: calendar.date(byAdding: .day, value: 7, to: calendar.startOfWeek(for: trigger)) ?? trigger,
                        snapshot: snapshot,
                        calendar: calendar
                      ) else {
                    continue
                }
                requests.append(
                    ProactiveNotificationRequest(
                        identifier: "\(identifierPrefix)weekly.\(preview.dateKey)",
                        title: preview.title,
                        body: preview.body,
                        triggerDate: trigger,
                        dateKey: preview.dateKey,
                        category: .weeklySummary,
                        insightKey: nil
                    )
                )
            }
        }

        let insights = ProactiveInsightEngine.warnings(
            snapshot: snapshot,
            changes: changes,
            calendar: calendar,
            now: now,
            settings: settings
        )
        for insight in insights {
            requests.append(
                ProactiveNotificationRequest(
                    identifier: "\(identifierPrefix)insight.\(stableID(insight.dedupeKey))",
                    title: insight.title,
                    body: insight.body,
                    triggerDate: insight.triggerDate,
                    dateKey: insight.dateKey,
                    category: insight.category,
                    insightKey: insight.dedupeKey
                )
            )
        }
        return requests
    }

    private static func stableID(_ value: String) -> String {
        value.unicodeScalars.reduce(UInt64(14_695_981_039_346_656_037)) { hash, scalar in
            (hash ^ UInt64(scalar.value)) &* 1_099_511_628_211
        }.description
    }

    private static func date(_ day: Date, hour: Int, minute: Int, calendar: Calendar) -> Date? {
        calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day)
    }

    private static func weekdayDate(
        weekStart: Date,
        weekday: Int,
        hour: Int,
        minute: Int,
        calendar: Calendar
    ) -> Date? {
        let offset = (weekday - calendar.firstWeekday + 7) % 7
        guard let day = calendar.date(byAdding: .day, value: offset, to: weekStart) else {
            return nil
        }
        return date(day, hour: hour, minute: minute, calendar: calendar)
    }
}

final class ProactiveAgentCoordinator {
    private let center: ProactiveNotificationScheduling
    private let stateStore: ProactiveStateStoring

    init(
        center: ProactiveNotificationScheduling,
        stateStore: ProactiveStateStoring = UserDefaultsProactiveStateStore()
    ) {
        self.center = center
        self.stateStore = stateStore
    }

    func requestEnable() async -> Bool {
        let status = await center.authorizationStatus()
        if status == .authorized { return true }
        if status == .denied { return false }
        return (try? await center.requestAuthorization()) ?? false
    }

    func refresh(
        settings: ProactiveSettings,
        snapshot: CalendarSnapshot,
        changes: [ScheduleChange],
        calendar: Calendar,
        now: Date = Date()
    ) async {
        guard settings.isEnabled else {
            _ = try? await center.replaceProactiveRequests([])
            return
        }
        var requests = ProactiveNotificationPlanner.scheduledRequests(
            settings: settings,
            snapshot: snapshot,
            changes: changes,
            calendar: calendar,
            now: now
        )
        var notified = stateStore.loadNotifiedKeys()
        let cutoff = now.addingTimeInterval(-30 * 86_400)
        notified = notified.filter { $0.value > cutoff }
        requests = requests.filter { request in
            guard let key = request.insightKey else { return true }
            return notified[key] == nil
        }
        _ = try? await center.replaceProactiveRequests(requests)
        for request in requests {
            if let key = request.insightKey,
               request.triggerDate <= now.addingTimeInterval(60) {
                notified[key] = now
            }
        }
        stateStore.saveNotifiedKeys(notified)
    }
}

enum ProactiveNaturalLanguageSettings {
    struct Change: Equatable, Sendable {
        let key: String
        let value: String
    }

    static func apply(
        _ changes: [Change],
        to settings: inout ProactiveSettings
    ) -> [String] {
        var summaries: [String] = []
        for change in changes {
            switch change.key {
            case "proactiveEnabled":
                settings.isEnabled = change.value == "true"
                summaries.append(settings.isEnabled ? "开启主动服务" : "关闭主动服务")
            case "dailyBriefingEnabled":
                settings.setRule(.dailyBriefing, enabled: change.value == "true")
                summaries.append("每日排班摘要\(settings.dailyBriefingEnabled ? "开启" : "关闭")")
            case "dailyBriefingTime":
                if let time = parseTime(change.value) {
                    settings.dailyBriefingHour = time.hour
                    settings.dailyBriefingMinute = time.minute
                    summaries.append(String(format: "每日摘要时间改为 %02d:%02d", time.hour, time.minute))
                }
            case "beforeShiftEnabled":
                settings.setRule(.beforeShift, enabled: change.value == "true")
                summaries.append("上班前提醒\(settings.beforeShiftEnabled ? "开启" : "关闭")")
            case "beforeShiftMinutes":
                if let minutes = Int(change.value), (5...720).contains(minutes) {
                    settings.beforeShiftMinutes = minutes
                    summaries.append("上班前提醒改为提前 \(minutes) 分钟")
                }
            case "shiftChangeEnabled":
                settings.setRule(.shiftChange, enabled: change.value == "true")
                summaries.append("排班变化提醒\(settings.shiftChangeEnabled ? "开启" : "关闭")")
            case "conflictEnabled":
                settings.setRule(.calendarConflict, enabled: change.value == "true")
                summaries.append("日程冲突提醒\(settings.conflictEnabled ? "开启" : "关闭")")
            case "weeklySummaryEnabled":
                settings.setRule(.weeklySummary, enabled: change.value == "true")
                summaries.append("每周总结\(settings.weeklySummaryEnabled ? "开启" : "关闭")")
            case "weeklySummaryTime":
                if let time = parseTime(change.value) {
                    settings.weeklySummaryHour = time.hour
                    settings.weeklySummaryMinute = time.minute
                    summaries.append(String(format: "周总结时间改为 %02d:%02d", time.hour, time.minute))
                }
            case "weeklySummaryWeekday":
                if let weekday = Int(change.value), (1...7).contains(weekday) {
                    settings.weeklySummaryWeekday = weekday
                    summaries.append("周总结星期改为 \(weekdayName(weekday))")
                }
            case "muteRestDayReminders":
                settings.muteRestDayReminders = change.value == "true"
                summaries.append(settings.muteRestDayReminders ? "不再主动提醒休息日" : "恢复休息日提醒")
            default:
                continue
            }
        }
        return summaries
    }

    static func summary(of settings: ProactiveSettings) -> String {
        let state = settings.isEnabled ? "已开启" : "已关闭"
        return "主动服务：\(state)；每日摘要 \(String(format: "%02d:%02d", settings.dailyBriefingHour, settings.dailyBriefingMinute))；上班前 \(settings.beforeShiftMinutes) 分钟；排班变化\(settings.shiftChangeEnabled ? "开启" : "关闭")；冲突提醒\(settings.conflictEnabled ? "开启" : "关闭")；周总结\(settings.weeklySummaryEnabled ? "开启，\(weekdayName(settings.weeklySummaryWeekday)) \(String(format: "%02d:%02d", settings.weeklySummaryHour, settings.weeklySummaryMinute))" : "关闭")。"
    }

    private static func parseTime(_ value: String) -> (hour: Int, minute: Int)? {
        let parts = value.split(separator: ":").compactMap { Int($0) }
        guard parts.count == 2, (0...23).contains(parts[0]), (0...59).contains(parts[1]) else {
            return nil
        }
        return (parts[0], parts[1])
    }

    private static func weekdayName(_ value: Int) -> String {
        ["周日", "周一", "周二", "周三", "周四", "周五", "周六"][
            min(6, max(0, value - 1))
        ]
    }
}
