import Foundation

enum AgentToolName: String, Codable, CaseIterable, Sendable {
    case queryDateEvents = "query_date_events"
    case queryDateShift = "query_date_shift"
    case queryUpcomingWeek = "query_upcoming_week"
    case queryNextRestDay = "query_next_rest_day"
    case generateWeeklySummary = "generate_weekly_summary"
    case proposeShiftChange = "propose_shift_change"
    case proposeShiftRestore = "propose_shift_restore"
    case queryProactiveSettings = "query_proactive_settings"
    case proposeProactiveSettings = "propose_proactive_settings"
}

enum AgentCalendarToolError: LocalizedError {
    case unsupportedTool(String)
    case invalidArguments
    case invalidDate(String)
    case proposalRequiresConfirmation

    var errorDescription: String? {
        switch self {
        case let .unsupportedTool(name):
            return "不支持的只读工具：\(name)"
        case .invalidArguments:
            return "工具参数不是有效的 JSON"
        case let .invalidDate(value):
            return "日期格式无效：\(value)，请使用 YYYY-MM-DD"
        case .proposalRequiresConfirmation:
            return "班次建议必须由 App 展示并由用户确认后才能执行"
        }
    }
}

struct AgentEventDTO: Codable, Equatable, Sendable {
    let date: String
    let title: String
    let startTime: String?
    let endTime: String?
    let isAllDay: Bool
    let location: String?
}

struct AgentShiftDTO: Codable, Equatable, Sendable {
    let date: String
    let name: String
    let timeSummary: String
    let isRestDay: Bool
    let workMinutes: Int?
    let rests: [String]
}

struct AgentDayDTO: Codable, Equatable, Sendable {
    let date: String
    let weekday: String
    let events: [AgentEventDTO]
    let shift: AgentShiftDTO?
}

struct AgentDateEventsResult: Codable, Equatable, Sendable {
    let date: String
    let events: [AgentEventDTO]
    let message: String?
}

struct AgentDateShiftResult: Codable, Equatable, Sendable {
    let date: String
    let found: Bool
    let shift: AgentShiftDTO?
    let message: String?
}

struct AgentUpcomingWeekResult: Codable, Equatable, Sendable {
    let startDate: String
    let endDate: String
    let days: [AgentDayDTO]
    let message: String?
}

struct AgentRestDayDTO: Codable, Equatable, Sendable {
    let date: String
    let weekday: String
    let shift: AgentShiftDTO?
}

struct AgentNextRestDayResult: Codable, Equatable, Sendable {
    let afterDate: String
    let searchEndDate: String
    let found: Bool
    let day: AgentRestDayDTO?
    let message: String?
}

struct AgentWeeklySummaryResult: Codable, Equatable, Sendable {
    let startDate: String
    let endDate: String
    let totalEvents: Int
    let workDayCount: Int
    let restDayCount: Int
    let unassignedDayCount: Int
    let days: [AgentDayDTO]
    let summary: String
    let message: String?
}

struct AgentCalendarTools: Sendable {
    private let snapshot: CalendarSnapshot
    private let calendar: Calendar
    private let today: Date

    init(
        snapshot: CalendarSnapshot,
        calendar: Calendar = .dingLi(firstWeekday: 2),
        today: Date = Date()
    ) {
        self.snapshot = snapshot
        self.calendar = calendar
        self.today = today
    }

    func execute(toolName: String, argumentsJSON: String) throws -> String {
        guard let tool = AgentToolName(rawValue: toolName) else {
            throw AgentCalendarToolError.unsupportedTool(toolName)
        }
        let arguments = try decodeArguments(argumentsJSON)

        switch tool {
        case .queryDateEvents:
            let date = try parseDate(arguments["date"] ?? dateString(today))
            return try encode(queryDateEvents(date))

        case .queryDateShift:
            let date = try parseDate(arguments["date"] ?? dateString(today))
            return try encode(queryDateShift(date))

        case .queryUpcomingWeek:
            let start = try parseDate(arguments["start_date"] ?? dateString(today))
            return try encode(queryUpcomingWeek(startDate: start))

        case .queryNextRestDay:
            let after = try parseDate(arguments["after_date"] ?? dateString(today))
            return try encode(queryNextRestDay(afterDate: after))

        case .generateWeeklySummary:
            let start = try parseDate(arguments["start_date"] ?? dateString(today))
            return try encode(generateWeeklySummary(startDate: start))
        case .proposeShiftChange, .proposeShiftRestore,
             .queryProactiveSettings, .proposeProactiveSettings:
            throw AgentCalendarToolError.proposalRequiresConfirmation
        }
    }

    func queryDateEvents(_ date: Date) -> AgentDateEventsResult {
        let dayStart = calendar.startOfDay(for: date)
        let key = dateString(dayStart)
        let events = snapshot.sortedEvents
            .filter {
                $0.status != .cancelled &&
                    $0.occurs(on: dayStart, calendar: calendar)
            }
            .prefix(50)
            .map { makeEventDTO($0, displayDate: key) }
        return AgentDateEventsResult(
            date: key,
            events: Array(events),
            message: events.isEmpty ? "\(key) 没有日程" : nil
        )
    }

    func queryDateShift(_ date: Date) -> AgentDateShiftResult {
        let dayStart = calendar.startOfDay(for: date)
        let key = dateString(dayStart)
        let shift = snapshot.attendanceShifts.first {
            calendar.isSameDay($0.date, dayStart)
        }
        return AgentDateShiftResult(
            date: key,
            found: shift != nil,
            shift: shift.map(makeShiftDTO),
            message: shift == nil ? "\(key) 没有排班记录" : nil
        )
    }

    func queryUpcomingWeek(startDate: Date) -> AgentUpcomingWeekResult {
        let start = calendar.startOfDay(for: startDate)
        let days = makeWeekDays(startDate: start)
        let end = calendar.date(byAdding: .day, value: 6, to: start) ?? start
        let hasContent = days.contains { !$0.events.isEmpty || $0.shift != nil }
        return AgentUpcomingWeekResult(
            startDate: dateString(start),
            endDate: dateString(end),
            days: days,
            message: hasContent ? nil : "未来 7 天没有日程或排班"
        )
    }

    func queryNextRestDay(afterDate: Date) -> AgentNextRestDayResult {
        let start = calendar.startOfDay(for: afterDate)
        let searchEnd = calendar.date(byAdding: .day, value: 60, to: start) ?? start
        let candidates = snapshot.attendanceShifts
            .filter { shift in
                let day = calendar.startOfDay(for: shift.date)
                return day >= start && day <= searchEnd && shift.isRestDay
            }
            .sorted { $0.date < $1.date }

        guard let first = candidates.first else {
            return AgentNextRestDayResult(
                afterDate: dateString(start),
                searchEndDate: dateString(searchEnd),
                found: false,
                day: nil,
                message: "当前缓存快照中没有找到 \(dateString(start)) 至 \(dateString(searchEnd)) 的休息日"
            )
        }

        let dayStart = calendar.startOfDay(for: first.date)
        let day = AgentRestDayDTO(
            date: dateString(dayStart),
            weekday: DingLiDateFormatter.shortWeekday(dayStart, calendar: calendar),
            shift: makeShiftDTO(first)
        )
        return AgentNextRestDayResult(
            afterDate: dateString(start),
            searchEndDate: dateString(searchEnd),
            found: true,
            day: day,
            message: nil
        )
    }

    func generateWeeklySummary(startDate: Date) -> AgentWeeklySummaryResult {
        let start = calendar.startOfDay(for: startDate)
        let days = makeWeekDays(startDate: start)
        let end = calendar.date(byAdding: .day, value: 6, to: start) ?? start
        let totalEvents = days.reduce(0) { $0 + $1.events.count }
        let workDayCount = days.filter { day in
            guard let shift = day.shift else {
                return false
            }
            return !shift.isRestDay
        }.count
        let restDayCount = days.filter { $0.shift?.isRestDay == true }.count
        let unassignedDayCount = days.filter { $0.shift == nil }.count

        let summaryLines = days.map { day in
            let eventText = day.events.isEmpty
                ? "无日程"
                : "\(day.events.count) 项日程：\(day.events.prefix(3).map(\.title).joined(separator: "、"))"
            let shiftText: String
            if let shift = day.shift {
                shiftText = shift.isRestDay
                    ? "\(shift.name)"
                    : "\(shift.name) \(shift.timeSummary)"
            } else {
                shiftText = "无排班"
            }
            return "\(day.date) \(day.weekday) · \(shiftText) · \(eventText)"
        }
        let summary = summaryLines.joined(separator: "\n")
        return AgentWeeklySummaryResult(
            startDate: dateString(start),
            endDate: dateString(end),
            totalEvents: totalEvents,
            workDayCount: workDayCount,
            restDayCount: restDayCount,
            unassignedDayCount: unassignedDayCount,
            days: days,
            summary: summary,
            message: totalEvents == 0 && workDayCount == 0 && restDayCount == 0
                ? "这一周没有可汇总的日程或排班"
                : nil
        )
    }

    private func makeWeekDays(startDate: Date) -> [AgentDayDTO] {
        (0..<7).compactMap { offset in
            guard let date = calendar.date(byAdding: .day, value: offset, to: startDate) else {
                return nil
            }
            return makeDayDTO(date)
        }
    }

    private func makeDayDTO(_ date: Date) -> AgentDayDTO {
        let dayStart = calendar.startOfDay(for: date)
        let key = dateString(dayStart)
        let events = snapshot.sortedEvents
            .filter {
                $0.status != .cancelled &&
                    $0.occurs(on: dayStart, calendar: calendar)
            }
            .prefix(50)
            .map { makeEventDTO($0, displayDate: key) }
        let shift = snapshot.attendanceShifts.first {
            calendar.isSameDay($0.date, dayStart)
        }
        return AgentDayDTO(
            date: key,
            weekday: DingLiDateFormatter.shortWeekday(dayStart, calendar: calendar),
            events: Array(events),
            shift: shift.map(makeShiftDTO)
        )
    }

    private func makeEventDTO(
        _ event: CalendarEvent,
        displayDate: String
    ) -> AgentEventDTO {
        AgentEventDTO(
            date: displayDate,
            title: event.title,
            startTime: event.isAllDay ? nil : DingLiDateFormatter.time(event.start, calendar: calendar),
            endTime: event.isAllDay ? nil : DingLiDateFormatter.time(event.end, calendar: calendar),
            isAllDay: event.isAllDay,
            location: event.location?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        )
    }

    private func makeShiftDTO(_ shift: AttendanceShift) -> AgentShiftDTO {
        AgentShiftDTO(
            date: dateString(shift.date),
            name: shift.name,
            timeSummary: shift.timeSummary,
            isRestDay: shift.isRestDay,
            workMinutes: shift.workMinutes,
            rests: shift.rests.compactMap(\.rangeText)
        )
    }

    private func decodeArguments(_ json: String) throws -> [String: String] {
        guard let data = json.data(using: .utf8), !data.isEmpty else {
            throw AgentCalendarToolError.invalidArguments
        }
        do {
            let object = try JSONSerialization.jsonObject(with: data)
            guard let dictionary = object as? [String: Any] else {
                throw AgentCalendarToolError.invalidArguments
            }
            var result: [String: String] = [:]
            for (key, value) in dictionary {
                if let string = value as? String {
                    result[key] = string
                }
            }
            return result
        } catch let error as AgentCalendarToolError {
            throw error
        } catch {
            throw AgentCalendarToolError.invalidArguments
        }
    }

    private func parseDate(_ value: String) throws -> Date {
        let parts = value.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else {
            throw AgentCalendarToolError.invalidDate(value)
        }
        var components = DateComponents()
        components.calendar = calendar
        components.timeZone = calendar.timeZone
        components.year = parts[0]
        components.month = parts[1]
        components.day = parts[2]
        guard let date = calendar.date(from: components),
              dateString(date) == value else {
            throw AgentCalendarToolError.invalidDate(value)
        }
        return calendar.startOfDay(for: date)
    }

    private func dateString(_ date: Date) -> String {
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        return String(
            format: "%04d-%02d-%02d",
            components.year ?? 0,
            components.month ?? 0,
            components.day ?? 0
        )
    }

    private func encode<T: Encodable>(_ value: T) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(value)
        return String(data: data, encoding: .utf8) ?? "{}"
    }
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}
