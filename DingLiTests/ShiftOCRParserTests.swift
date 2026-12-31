import XCTest
#if canImport(DingLiCore)
@testable import DingLiCore
#endif

final class ShiftOCRParserTests: XCTestCase {
    private let shanghai = TimeZone(identifier: "Asia/Shanghai")!

    func testParsesDateShiftTimeRestAndOvernightFromMultipleLines() throws {
        let calendar = Calendar.dingLi(firstWeekday: 2, timeZone: shanghai)
        let reference = date(2026, 12, 29, 8, 0, calendar: calendar)
        let lines = [
            "12月29日 周一",
            "早班",
            "09:00-18:30",
            "午休 12:00-13:30",
            "12月30日 周二",
            "夜班 22:00-次日 06:00",
            "12月31日 周三",
            "排休"
        ]

        let shifts = ShiftOCRParser.parse(
            lines: lines,
            referenceDate: reference,
            calendar: calendar
        )

        try expectEqual(shifts.count, 3)
        try expectEqual(shifts[0].name, "早班")
        try expectEqual(shifts[0].timeSummary, "09:00–18:30")
        try expectEqual(shifts[0].rests.first?.rangeText, "12:00–13:30")
        try assertDate(shifts[0].date, 2026, 12, 29, calendar: calendar)

        try expectEqual(shifts[1].name, "夜班")
        try expectEqual(shifts[1].timeSummary, "22:00–次日 06:00")
        try expectEqual(shifts[1].segments.first?.durationMinutes, 480)
        try assertDate(shifts[1].date, 2026, 12, 30, calendar: calendar)

        try expectTrue(shifts[2].isRestDay)
        try expectEqual(shifts[2].shortLabel, "休")
        try expectEqual(shifts[2].timeSummary, "排休")
        try assertDate(shifts[2].date, 2026, 12, 31, calendar: calendar)
    }

    func testParsesCombinedSingleLineRowsAndSlashDates() throws {
        let calendar = Calendar.dingLi(firstWeekday: 2, timeZone: shanghai)
        let lines = [
            "2027-01-02 行政班 08:30~17:30 午休 12:00~13:00",
            "1/3 晚班 13:00-22:00"
        ]
        let shifts = ShiftOCRParser.parse(
            lines: lines,
            referenceDate: date(2026, 12, 29, 8, 0, calendar: calendar),
            calendar: calendar
        )

        try expectEqual(shifts.count, 2)
        try expectEqual(shifts[0].name, "行政班")
        try expectEqual(shifts[0].timeSummary, "08:30–17:30")
        try expectEqual(shifts[0].rests.first?.rangeText, "12:00–13:00")
        try expectEqual(shifts[0].workMinutes, 540)
        try expectEqual(shifts[1].name, "晚班")
        try expectEqual(shifts[1].timeSummary, "13:00–22:00")
        try assertDate(shifts[1].date, 2027, 1, 3, calendar: calendar)
    }

    func testCarriesCustomNameAcrossSplitLines() throws {
        let calendar = Calendar.dingLi(firstWeekday: 2, timeZone: shanghai)
        let lines = [
            "1月5日",
            "客服一组",
            "09:00-18:00",
            "1月6日",
            "排休"
        ]
        let shifts = ShiftOCRParser.parse(
            lines: lines,
            referenceDate: date(2026, 12, 29, 8, 0, calendar: calendar),
            calendar: calendar
        )

        try expectEqual(shifts.count, 2)
        try expectEqual(shifts[0].name, "客服一组")
        try expectEqual(shifts[0].timeSummary, "09:00–18:00")
        try expectEqual(shifts[1].name, "排休")
        try expectTrue(shifts[1].isRestDay)
    }

    private func date(
        _ year: Int,
        _ month: Int,
        _ day: Int,
        _ hour: Int,
        _ minute: Int,
        calendar: Calendar
    ) -> Date {
        calendar.date(
            from: DateComponents(
                year: year,
                month: month,
                day: day,
                hour: hour,
                minute: minute
            )
        ) ?? Date()
    }

    private func assertDate(
        _ date: Date,
        _ year: Int,
        _ month: Int,
        _ day: Int,
        calendar: Calendar,
        file: StaticString = #filePath,
        line: UInt = #line
    ) throws {
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        try expectEqual(components.year, year, file: file, line: line)
        try expectEqual(components.month, month, file: file, line: line)
        try expectEqual(components.day, day, file: file, line: line)
    }
}
