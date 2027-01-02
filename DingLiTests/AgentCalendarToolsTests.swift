import XCTest
#if canImport(DingLiCore)
@testable import DingLiCore
#endif

final class AgentCalendarToolsTests: XCTestCase {
    private let shanghai = TimeZone(identifier: "Asia/Shanghai")!

    func testDateEventsAreReadOnlyAndExcludeSensitiveFields() throws {
        let tools = makeTools()
        let output = try tools.execute(
            toolName: AgentToolName.queryDateEvents.rawValue,
            argumentsJSON: #"{"date":"2026-12-30"}"#
        )
        let result = try JSONDecoder().decode(
            AgentDateEventsResult.self,
            from: Data(output.utf8)
        )

        try expectEqual(result.date, "2026-12-30")
        try expectEqual(result.events.count, 2)
        try expectEqual(result.events[0].title, "产品周会")
        try expectEqual(result.events[0].startTime, "09:00")
        try expectEqual(result.events[0].location, "6F 会议室")
        try expectFalse(output.contains("private-note"))
        try expectFalse(output.contains("lin@example.com"))
        try expectFalse(output.contains("meeting.dingtalk.com"))
        try expectFalse(output.contains("林晓"))
        try expectFalse(output.contains("colorHex"))
        try expectFalse(output.contains("calendarName"))
    }

    func testDateShiftAndMissingShiftAreExplicit() throws {
        let tools = makeTools()
        let foundOutput = try tools.execute(
            toolName: AgentToolName.queryDateShift.rawValue,
            argumentsJSON: #"{"date":"2026-12-30"}"#
        )
        let found = try JSONDecoder().decode(
            AgentDateShiftResult.self,
            from: Data(foundOutput.utf8)
        )
        try expectTrue(found.found)
        try expectEqual(found.shift?.name, "早班")
        try expectEqual(found.shift?.timeSummary, "07:00–15:00")

        let missingOutput = try tools.execute(
            toolName: AgentToolName.queryDateShift.rawValue,
            argumentsJSON: #"{"date":"2027-01-05"}"#
        )
        let missing = try JSONDecoder().decode(
            AgentDateShiftResult.self,
            from: Data(missingOutput.utf8)
        )
        try expectFalse(missing.found)
        try expectTrue(missing.message?.contains("没有排班") == true)
    }

    func testUpcomingWeekAlwaysReturnsSevenOrderedDays() throws {
        let tools = makeTools()
        let output = try tools.execute(
            toolName: AgentToolName.queryUpcomingWeek.rawValue,
            argumentsJSON: #"{"start_date":"2026-12-30"}"#
        )
        let result = try JSONDecoder().decode(
            AgentUpcomingWeekResult.self,
            from: Data(output.utf8)
        )

        try expectEqual(result.startDate, "2026-12-30")
        try expectEqual(result.endDate, "2027-01-05")
        try expectEqual(result.days.count, 7)
        try expectEqual(result.days.first?.date, "2026-12-30")
        try expectEqual(result.days.last?.date, "2027-01-05")
        try expectEqual(result.days[0].events.count, 2)
        try expectEqual(result.days[0].shift?.name, "早班")
    }

    func testNextRestDayFindsFirstRestAndReportsNoResult() throws {
        let tools = makeTools()
        let foundOutput = try tools.execute(
            toolName: AgentToolName.queryNextRestDay.rawValue,
            argumentsJSON: #"{"after_date":"2026-12-30"}"#
        )
        let found = try JSONDecoder().decode(
            AgentNextRestDayResult.self,
            from: Data(foundOutput.utf8)
        )
        try expectTrue(found.found)
        try expectEqual(found.day?.date, "2027-01-01")
        try expectEqual(found.day?.shift?.isRestDay, true)
        try expectFalse(foundOutput.contains("元旦"))

        let noneOutput = try tools.execute(
            toolName: AgentToolName.queryNextRestDay.rawValue,
            argumentsJSON: #"{"after_date":"2027-01-02"}"#
        )
        let none = try JSONDecoder().decode(
            AgentNextRestDayResult.self,
            from: Data(noneOutput.utf8)
        )
        try expectFalse(none.found)
        try expectTrue(none.message?.contains("没有找到") == true)
    }

    func testWeeklySummaryIsDeterministicAndComplete() throws {
        let tools = makeTools()
        let output = try tools.execute(
            toolName: AgentToolName.generateWeeklySummary.rawValue,
            argumentsJSON: #"{"start_date":"2026-12-30"}"#
        )
        let result = try JSONDecoder().decode(
            AgentWeeklySummaryResult.self,
            from: Data(output.utf8)
        )

        try expectEqual(result.days.count, 7)
        try expectEqual(result.totalEvents, 4)
        try expectEqual(result.workDayCount, 2)
        try expectEqual(result.restDayCount, 1)
        try expectEqual(result.unassignedDayCount, 4)
        try expectTrue(result.summary.contains("2026-12-30"))
        try expectTrue(result.summary.contains("早班 07:00–15:00"))
        try expectTrue(result.summary.contains("无排班"))
    }

    func testUnsupportedToolAndInvalidDateAreRejected() throws {
        let tools = makeTools()
        try expectThrowsError(
            try tools.execute(toolName: "delete_calendar_event", argumentsJSON: "{}")
        )
        try expectThrowsError(
            try tools.execute(
                toolName: AgentToolName.queryDateEvents.rawValue,
                argumentsJSON: #"{"date":"2026-02-31"}"#
            )
        )
    }

    private func makeTools() -> AgentCalendarTools {
        let calendar = Calendar.dingLi(firstWeekday: 2, timeZone: shanghai)
        let events = [
            event(
                id: "e1",
                title: "产品周会",
                start: date(2026, 12, 30, 9, 0),
                end: date(2026, 12, 30, 10, 0),
                location: "6F 会议室"
            ),
            event(
                id: "e2",
                title: "方案评审",
                start: date(2026, 12, 30, 14, 0),
                end: date(2026, 12, 30, 15, 0),
                location: "线上"
            ),
            event(
                id: "e3",
                title: "版本发布",
                start: date(2026, 12, 31, 0, 0),
                end: date(2027, 1, 1, 0, 0),
                isAllDay: true
            ),
            event(
                id: "e4",
                title: "元旦",
                start: date(2027, 1, 1, 0, 0),
                end: date(2027, 1, 2, 0, 0),
                isAllDay: true
            )
        ]
        let shifts = [
            AttendanceShift(
                id: "s1",
                date: date(2026, 12, 30, 0, 0),
                name: "早班",
                shiftID: "early",
                segments: [
                    AttendanceShiftSegment(
                        id: "ss1",
                        start: ShiftTime(hour: 7, minute: 0),
                        end: ShiftTime(hour: 15, minute: 0)
                    )
                ],
                rests: [],
                workMinutes: 480,
                isRestDay: false,
                sourceLabel: "测试",
                syncedAt: date(2026, 12, 29, 20, 0)
            ),
            AttendanceShift(
                id: "s2",
                date: date(2026, 12, 31, 0, 0),
                name: "中班",
                shiftID: "middle",
                segments: [
                    AttendanceShiftSegment(
                        id: "ss2",
                        start: ShiftTime(hour: 15, minute: 0),
                        end: ShiftTime(hour: 23, minute: 0)
                    )
                ],
                rests: [],
                workMinutes: 480,
                isRestDay: false,
                sourceLabel: "测试",
                syncedAt: date(2026, 12, 29, 20, 0)
            ),
            AttendanceShift(
                id: "s3",
                date: date(2027, 1, 1, 0, 0),
                name: "排休",
                shiftID: "rest",
                segments: [],
                rests: [],
                workMinutes: nil,
                isRestDay: true,
                sourceLabel: "测试",
                syncedAt: date(2026, 12, 29, 20, 0)
            )
        ]
        let snapshot = CalendarSnapshot(
            generatedAt: date(2026, 12, 29, 20, 0),
            events: events,
            attendanceShifts: shifts,
            source: .demo,
            sourceLabel: "测试",
            connectedCalendarCount: 1,
            lastError: nil
        )
        return AgentCalendarTools(
            snapshot: snapshot,
            calendar: calendar,
            today: date(2026, 12, 30, 8, 0)
        )
    }

    private func event(
        id: String,
        title: String,
        start: Date,
        end: Date,
        isAllDay: Bool = false,
        location: String? = nil
    ) -> CalendarEvent {
        CalendarEvent(
            id: id,
            uid: id,
            title: title,
            start: start,
            end: end,
            isAllDay: isAllDay,
            location: location,
            notes: "private-note",
            meetingURL: URL(string: "https://meeting.dingtalk.com/secret"),
            attendees: [
                CalendarAttendee(
                    id: "a1",
                    name: "林晓",
                    email: "lin@example.com",
                    status: "accepted"
                )
            ],
            organizer: "林晓",
            source: .demo,
            calendarName: "私密日历名",
            colorHex: "#247A64",
            status: .confirmed,
            isRecurring: false
        )
    }

    private func date(
        _ year: Int,
        _ month: Int,
        _ day: Int,
        _ hour: Int,
        _ minute: Int
    ) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = shanghai
        return calendar.date(
            from: DateComponents(
                year: year,
                month: month,
                day: day,
                hour: hour,
                minute: minute
            )
        ) ?? Date()
    }
}
