import Foundation

struct CalendarVoiceQueryService: Sendable {
    private let rawSnapshot: CalendarSnapshot
    private let calendar: Calendar
    private let now: Date

    init(
        snapshot: CalendarSnapshot,
        calendar: Calendar = .dingLi(firstWeekday: 2),
        now: Date = Date()
    ) {
        self.rawSnapshot = snapshot
        self.calendar = calendar
        self.now = now
    }

    func todayShiftAnswer() -> String {
        shiftAnswer(for: now, forcedLabel: "今天")
    }

    func tomorrowShiftAnswer() -> String {
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: now) ?? now
        return shiftAnswer(for: tomorrow, forcedLabel: "明天")
    }

    func shiftAnswer(for date: Date) -> String {
        shiftAnswer(for: date, forcedLabel: nil)
    }

    func todayEventsAnswer() -> String {
        eventsAnswer(for: now, forcedLabel: "今天")
    }

    func eventsAnswer(for date: Date) -> String {
        eventsAnswer(for: date, forcedLabel: nil)
    }

    func nextRestDayAnswer() -> String {
        guard rawSnapshot.generatedAt != .distantPast,
              !realShifts.isEmpty else {
            return "还没有同步真实排班数据，请先打开钉历完成排班同步。"
        }
        let tools = AgentCalendarTools(
            snapshot: sanitizedSnapshot,
            calendar: calendar,
            today: now
        )
        let result = tools.queryNextRestDay(afterDate: now)
        guard result.found, let day = result.day else {
            return "未来 60 天内没有找到休息日记录。"
        }
        let date = parseDateKey(day.date)
        let dateText = date.map {
            "\(DingLiDateFormatter.monthDay($0, calendar: calendar)) \(DingLiDateFormatter.weekday($0, calendar: calendar))"
        } ?? day.date
        let shiftName = day.shift?.isRestDay == true ? day.shift?.name : "休息日"
        return "下一个休息日是\(dateText)，\(shiftName ?? "休息日")。"
    }

    func thisWeekShiftsAnswer() -> String {
        guard rawSnapshot.generatedAt != .distantPast,
              !realShifts.isEmpty else {
            return "还没有同步真实排班数据，请先打开钉历完成排班同步。"
        }
        let tools = AgentCalendarTools(
            snapshot: sanitizedSnapshot,
            calendar: calendar,
            today: now
        )
        let start = calendar.startOfWeek(for: now)
        let result = tools.queryUpcomingWeek(startDate: start)
        let lines = result.days.compactMap { day -> String? in
            guard let shift = day.shift else {
                return nil
            }
            if shift.isRestDay {
                return "\(day.weekday)\(shift.name)"
            }
            return "\(day.weekday)\(shift.name)，\(voiceTimeSummary(shift.timeSummary))"
        }
        guard !lines.isEmpty else {
            return "本周没有已同步的排班记录。"
        }
        return "本周排班：\(lines.joined(separator: "；"))。"
    }

    private func shiftAnswer(
        for date: Date,
        forcedLabel: String?
    ) -> String {
        guard rawSnapshot.generatedAt != .distantPast,
              !realShifts.isEmpty else {
            return "还没有同步真实排班数据，请先打开钉历完成排班同步。"
        }
        let tools = AgentCalendarTools(
            snapshot: sanitizedSnapshot,
            calendar: calendar,
            today: now
        )
        let result = tools.queryDateShift(date)
        let label = forcedLabel ?? dateLabel(date)
        guard result.found, let shift = result.shift else {
            return "\(label)没有排班记录。"
        }
        if shift.isRestDay {
            return "\(label)是\(shift.name)，休息。"
        }
        if shift.timeSummary == "时段待同步" {
            return "\(label)是\(shift.name)，具体时段尚未同步。"
        }
        return "\(label)是\(shift.name)，\(voiceTimeSummary(shift.timeSummary))。"
    }

    private func eventsAnswer(
        for date: Date,
        forcedLabel: String?
    ) -> String {
        guard rawSnapshot.generatedAt != .distantPast,
              rawSnapshot.source != .demo else {
            return "还没有同步真实日历数据，请先打开钉历连接日历。"
        }
        let tools = AgentCalendarTools(
            snapshot: sanitizedSnapshot,
            calendar: calendar,
            today: now
        )
        let result = tools.queryDateEvents(date)
        let label = forcedLabel ?? dateLabel(date)
        guard !result.events.isEmpty else {
            return "\(label)没有日程。"
        }
        let descriptions = result.events.prefix(4).map(eventDescription)
        let suffix = result.events.count > 4 ? "等\(result.events.count)项" : ""
        return "\(label)有\(result.events.count)项日程：\(descriptions.joined(separator: "；"))\(suffix)。"
    }

    private var sanitizedSnapshot: CalendarSnapshot {
        var snapshot = rawSnapshot
        if snapshot.source == .demo {
            snapshot.events = []
        }
        snapshot.attendanceShifts = snapshot.attendanceShifts.filter {
            $0.sourceLabel != "示例排班"
        }
        return snapshot
    }

    private var realShifts: [AttendanceShift] {
        sanitizedSnapshot.attendanceShifts
    }

    private func eventDescription(_ event: AgentEventDTO) -> String {
        if event.isAllDay {
            return "全天 \(event.title)"
        }
        let start = event.startTime ?? ""
        let end = event.endTime.map { "到\($0)" } ?? ""
        let time = start.isEmpty ? "" : "\(start)\(end) "
        return "\(time)\(event.title)"
    }

    private func voiceTimeSummary(_ value: String) -> String {
        value
            .replacingOccurrences(of: "–", with: "到")
            .replacingOccurrences(of: " · ", with: "；")
    }

    private func dateLabel(_ date: Date) -> String {
        if calendar.isSameDay(date, now) {
            return "今天"
        }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now),
           calendar.isSameDay(date, tomorrow) {
            return "明天"
        }
        return "\(DingLiDateFormatter.monthDay(date, calendar: calendar)) \(DingLiDateFormatter.weekday(date, calendar: calendar))"
    }

    private func parseDateKey(_ value: String) -> Date? {
        let parts = value.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else {
            return nil
        }
        return calendar.date(
            from: DateComponents(
                year: parts[0],
                month: parts[1],
                day: parts[2]
            )
        )
    }
}
