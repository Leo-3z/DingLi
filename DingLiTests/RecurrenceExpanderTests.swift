import XCTest
#if canImport(DingLiCore)
@testable import DingLiCore
#endif

final class RecurrenceExpanderTests: XCTestCase {
    private let shanghai = TimeZone(identifier: "Asia/Shanghai")!

    func testWeeklyRuleWithCountAndMultipleWeekdays() throws {
        let ics = """
        BEGIN:VCALENDAR
        VERSION:2.0
        BEGIN:VEVENT
        UID:weekly-1
        DTSTART;TZID=Asia/Shanghai:20261228T100000
        DTEND;TZID=Asia/Shanghai:20261228T110000
        RRULE:FREQ=WEEKLY;INTERVAL=1;BYDAY=MO,WE;COUNT=3
        SUMMARY:固定例会
        END:VEVENT
        END:VCALENDAR
        """
        let rangeEnd = date(2027, 1, 10, 0, 0)
        let events = try ICSParser.events(
            from: ics,
            source: .dingTalkCalDAV,
            calendarName: "团队日历",
            colorHex: "#247A64",
            rangeStart: date(2026, 12, 27, 0, 0),
            rangeEnd: rangeEnd
        )

        try expectEqual(events.count, 3)
        try assertDate(events[0].start, 2026, 12, 28, 10, 0)
        try assertDate(events[1].start, 2026, 12, 30, 10, 0)
        try assertDate(events[2].start, 2027, 1, 4, 10, 0)
        try expectTrue(events.allSatisfy(\.isRecurring))
    }

    func testMonthlyLastFridayRule() throws {
        let ics = """
        BEGIN:VCALENDAR
        BEGIN:VEVENT
        UID:monthly-last-friday
        DTSTART;TZID=Asia/Shanghai:20260130T150000
        DTEND;TZID=Asia/Shanghai:20260130T160000
        RRULE:FREQ=MONTHLY;BYDAY=-1FR;COUNT=2
        SUMMARY:月末复盘
        END:VEVENT
        END:VCALENDAR
        """
        let events = try ICSParser.events(
            from: ics,
            source: .dingTalkCalDAV,
            calendarName: nil,
            colorHex: "#386FA4",
            rangeStart: date(2026, 1, 1, 0, 0),
            rangeEnd: date(2026, 4, 1, 0, 0)
        )

        try expectEqual(events.count, 2)
        try assertDate(events[0].start, 2026, 1, 30, 15, 0)
        try assertDate(events[1].start, 2026, 2, 27, 15, 0)
    }

    func testRecurrenceOverrideAndExcludedDate() throws {
        let ics = """
        BEGIN:VCALENDAR
        BEGIN:VEVENT
        UID:daily-1
        DTSTART;TZID=Asia/Shanghai:20261228T090000
        DTEND;TZID=Asia/Shanghai:20261228T093000
        RRULE:FREQ=DAILY;COUNT=4
        EXDATE;TZID=Asia/Shanghai:20261230T090000
        SUMMARY:晨会
        END:VEVENT
        BEGIN:VEVENT
        UID:daily-1
        RECURRENCE-ID;TZID=Asia/Shanghai:20261229T090000
        DTSTART;TZID=Asia/Shanghai:20261229T093000
        DTEND;TZID=Asia/Shanghai:20261229T100000
        SUMMARY:晨会（改期）
        LOCATION:线上
        END:VEVENT
        END:VCALENDAR
        """
        let events = try ICSParser.events(
            from: ics,
            source: .dingTalkCalDAV,
            calendarName: nil,
            colorHex: "#247A64",
            rangeStart: date(2026, 12, 27, 0, 0),
            rangeEnd: date(2027, 1, 3, 0, 0)
        )

        try expectEqual(events.count, 3)
        try assertDate(events[0].start, 2026, 12, 28, 9, 0)
        try expectEqual(events[0].title, "晨会")
        try assertDate(events[1].start, 2026, 12, 29, 9, 30)
        try expectEqual(events[1].title, "晨会（改期）")
        try expectEqual(events[1].location, "线上")
        try assertDate(events[2].start, 2026, 12, 31, 9, 0)
    }

    func testUntilDateStopsSeries() throws {
        let ics = """
        BEGIN:VCALENDAR
        BEGIN:VEVENT
        UID:daily-until
        DTSTART;TZID=Asia/Shanghai:20261228T080000
        DTEND;TZID=Asia/Shanghai:20261228T083000
        RRULE:FREQ=DAILY;UNTIL=20261230T235959Z
        SUMMARY:早间计划
        END:VEVENT
        END:VCALENDAR
        """
        let events = try ICSParser.events(
            from: ics,
            source: .systemCalendar,
            calendarName: nil,
            colorHex: "#D2643F",
            rangeStart: date(2026, 12, 27, 0, 0),
            rangeEnd: date(2027, 1, 5, 0, 0)
        )

        try expectEqual(events.count, 3)
        try assertDate(events.last!.start, 2026, 12, 30, 8, 0)
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = shanghai
        return calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    private func assertDate(
        _ date: Date,
        _ year: Int,
        _ month: Int,
        _ day: Int,
        _ hour: Int,
        _ minute: Int,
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
