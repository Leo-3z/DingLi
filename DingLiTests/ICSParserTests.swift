import XCTest
#if canImport(DingLiCore)
@testable import DingLiCore
#endif

final class ICSParserTests: XCTestCase {
    private let shanghai = TimeZone(identifier: "Asia/Shanghai")!

    func testParsesTimedEventAndMetadata() throws {
        let ics = """
        BEGIN:VCALENDAR
        VERSION:2.0
        BEGIN:VEVENT
        UID:meeting-1
        DTSTART;TZID=Asia/Shanghai:20261228T093000
        DTEND;TZID=Asia/Shanghai:20261228T101500
        SUMMARY:产品周会
        LOCATION:6F 星河会议室
        DESCRIPTION:第一行\\n第二行
        URL:https://meeting.dingtalk.com/
        STATUS:CONFIRMED
        ORGANIZER;CN=林晓:mailto:lin@example.com
        ATTENDEE;CN=周屿;PARTSTAT=ACCEPTED:mailto:zhou@example.com
        ATTENDEE;CN=陈默;PARTSTAT=TENTATIVE:mailto:chen@example.com
        END:VEVENT
        END:VCALENDAR
        """
        let range = dayRange(year: 2026, month: 12, day: 28)
        let events = try ICSParser.events(
            from: ics,
            source: .dingTalkCalDAV,
            calendarName: "工作日历",
            colorHex: "#247A64",
            rangeStart: range.start,
            rangeEnd: range.end
        )

        try expectEqual(events.count, 1)
        let event = try XCTUnwrap(events.first)
        try expectEqual(event.title, "产品周会")
        try expectEqual(event.location, "6F 星河会议室")
        try expectEqual(event.notes, "第一行\n第二行")
        try expectEqual(event.meetingURL?.host, "meeting.dingtalk.com")
        try expectEqual(event.organizer, "林晓")
        try expectEqual(event.attendees.count, 2)
        try expectEqual(event.attendees.first?.name, "周屿")
        try expectEqual(event.attendees.first?.status, "accepted")
        try expectEqual(event.duration, 2_700, accuracy: 0.5)
        try assertShanghaiComponents(event.start, year: 2026, month: 12, day: 28, hour: 9, minute: 30)
    }

    func testParsesAllDayEventWithExclusiveEnd() throws {
        let ics = """
        BEGIN:VCALENDAR
        VERSION:2.0
        BEGIN:VEVENT
        UID:holiday-1
        DTSTART;VALUE=DATE:20261228
        DTEND;VALUE=DATE:20261230
        SUMMARY:年末假期
        END:VEVENT
        END:VCALENDAR
        """
        let range = dayRange(year: 2026, month: 12, day: 29)
        let events = try ICSParser.events(
            from: ics,
            source: .dingTalkCalDAV,
            calendarName: "节假日",
            colorHex: "#AA7620",
            rangeStart: range.start,
            rangeEnd: range.end
        )

        let event = try XCTUnwrap(events.first)
        try expectTrue(event.isAllDay)
        try expectEqual(event.duration, 2 * 86_400, accuracy: 0.5)
        let calendar = Calendar.dingLi(firstWeekday: 2, timeZone: shanghai)
        try expectTrue(event.occurs(on: date(2026, 12, 28, 12, 0), calendar: calendar))
        try expectFalse(event.occurs(on: date(2026, 12, 30, 12, 0), calendar: calendar))
    }

    func testSkipsCancelledEventAndUnfoldsSummary() throws {
        let ics = """
        BEGIN:VCALENDAR
        VERSION:2.0
        BEGIN:VEVENT
        UID:cancelled-1
        DTSTART;TZID=Asia/Shanghai:20261228T090000
        DTEND;TZID=Asia/Shanghai:20261228T100000
        SUMMARY:已取消
        STATUS:CANCELLED
        END:VEVENT
        BEGIN:VEVENT
        UID:folded-1
        DTSTART;TZID=Asia/Shanghai:20261228T110000
        DTEND;TZID=Asia/Shanghai:20261228T120000
        SUMMARY:第一段很长
         的标题
        END:VEVENT
        END:VCALENDAR
        """
        let range = dayRange(year: 2026, month: 12, day: 28)
        let events = try ICSParser.events(
            from: ics,
            source: .dingTalkCalDAV,
            calendarName: nil,
            colorHex: "#386FA4",
            rangeStart: range.start,
            rangeEnd: range.end
        )

        try expectEqual(events.count, 1)
        try expectEqual(events.first?.title, "第一段很长的标题")
    }

    func testRejectsNonCalendarPayload() throws {
        try expectThrowsError(
            try ICSParser.events(
                from: "<html>not calendar</html>",
                source: .dingTalkCalDAV,
                calendarName: nil,
                colorHex: "#247A64",
                rangeStart: Date(),
                rangeEnd: Date().addingTimeInterval(3_600)
            )
        )
    }

    private func dayRange(year: Int, month: Int, day: Int) -> (start: Date, end: Date) {
        let calendar = Calendar.dingLi(firstWeekday: 2, timeZone: shanghai)
        let start = calendar.date(from: DateComponents(year: year, month: month, day: day))!
        return (start, calendar.date(byAdding: .day, value: 1, to: start)!)
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = shanghai
        return calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    private func assertShanghaiComponents(
        _ date: Date,
        year: Int,
        month: Int,
        day: Int,
        hour: Int,
        minute: Int,
        file: StaticString = #filePath,
        line: UInt = #line
    ) throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = shanghai
        let components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        try expectEqual(components.year, year, file: file, line: line)
        try expectEqual(components.month, month, file: file, line: line)
        try expectEqual(components.day, day, file: file, line: line)
        try expectEqual(components.hour, hour, file: file, line: line)
        try expectEqual(components.minute, minute, file: file, line: line)
    }
}
