import XCTest
#if canImport(DingLiCore)
@testable import DingLiCore
#endif

final class CalendarVoiceQueryServiceTests: XCTestCase {
    private let shanghai = TimeZone(identifier: "Asia/Shanghai")!

    func testTodayTomorrowAndSpecificDateShiftAnswers() throws {
        let service = makeService()

        try expectEqual(
            service.todayShiftAnswer(),
            "今天是早班，07:00到15:00。"
        )
        try expectEqual(
            service.tomorrowShiftAnswer(),
            "明天是中班，15:00到23:00。"
        )
        try expectEqual(
            service.shiftAnswer(for: date(2027, 1, 1, 8, 0)),
            "1月1日 星期五是排休，休息。"
        )
        try expectEqual(
            service.shiftAnswer(for: date(2027, 1, 5, 8, 0)),
            "1月5日 星期二没有排班记录。"
        )
    }

    func testTodayAndSpecificDateEventAnswers() throws {
        let service = makeService()

        let today = service.todayEventsAnswer()
        try expectTrue(today.contains("今天有2项日程"))
        try expectTrue(today.contains("09:00到10:00 产品周会"))
        try expectTrue(today.contains("14:00到15:00 方案评审"))

        let tomorrow = service.eventsAnswer(for: date(2026, 12, 31, 8, 0))
        try expectTrue(tomorrow.contains("明天有1项日程"))
        try expectTrue(tomorrow.contains("全天 版本发布"))

        try expectEqual(
            service.eventsAnswer(for: date(2027, 1, 5, 8, 0)),
            "1月5日 星期二没有日程。"
        )
    }

    func testNextRestDayAndWeekShiftAnswers() throws {
        let service = makeService()

        try expectEqual(
            service.nextRestDayAnswer(),
            "下一个休息日是1月1日 星期五，排休。"
        )
        let week = service.thisWeekShiftsAnswer()
        try expectTrue(week.contains("本周排班："))
        try expectTrue(week.contains("周三早班，07:00到15:00"))
        try expectTrue(week.contains("周四中班，15:00到23:00"))
        try expectTrue(week.contains("周五排休"))
    }

    func testDemoAndUnsyncedSnapshotsNeverMasqueradeAsRealData() throws {
        let demo = DemoData.snapshot(now: date(2026, 12, 30, 8, 0))
        let demoService = makeService(snapshot: demo)
        try expectTrue(demoService.todayEventsAnswer().contains("还没有同步真实日历"))
        try expectTrue(demoService.todayShiftAnswer().contains("还没有同步真实排班"))
        try expectTrue(demoService.nextRestDayAnswer().contains("还没有同步真实排班"))

        let emptyService = makeService(snapshot: .empty)
        try expectTrue(emptyService.eventsAnswer(for: date(2026, 12, 30, 8, 0)).contains("还没有同步真实日历"))
        try expectTrue(emptyService.shiftAnswer(for: date(2026, 12, 30, 8, 0)).contains("还没有同步真实排班"))
    }

    func testSharedStoreSnapshotIsReadableWithoutAppModel() throws {
        let suiteName = "DingLiTests.Voice.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let store = SharedStore(defaults: defaults)
        store.saveSnapshot(makeRealSnapshot())

        let service = CalendarVoiceQueryService(
            snapshot: store.loadSnapshot(),
            calendar: calendar,
            now: date(2026, 12, 30, 8, 0)
        )
        try expectEqual(service.todayShiftAnswer(), "今天是早班，07:00到15:00。")
        try expectTrue(service.todayEventsAnswer().contains("产品周会"))
    }

    private var calendar: Calendar {
        Calendar.dingLi(firstWeekday: 2, timeZone: shanghai)
    }

    private func makeService(
        snapshot: CalendarSnapshot? = nil
    ) -> CalendarVoiceQueryService {
        CalendarVoiceQueryService(
            snapshot: snapshot ?? makeRealSnapshot(),
            calendar: calendar,
            now: date(2026, 12, 30, 8, 0)
        )
    }

    private func makeRealSnapshot() -> CalendarSnapshot {
        let events = [
            event(
                id: "event-1",
                title: "产品周会",
                start: date(2026, 12, 30, 9, 0),
                end: date(2026, 12, 30, 10, 0)
            ),
            event(
                id: "event-2",
                title: "方案评审",
                start: date(2026, 12, 30, 14, 0),
                end: date(2026, 12, 30, 15, 0)
            ),
            event(
                id: "event-3",
                title: "版本发布",
                start: date(2026, 12, 31, 0, 0),
                end: date(2027, 1, 1, 0, 0),
                isAllDay: true
            )
        ]
        let shifts = [
            shift("shift-1", day: date(2026, 12, 30, 0, 0), name: "早班", start: 7, end: 15),
            shift("shift-2", day: date(2026, 12, 31, 0, 0), name: "中班", start: 15, end: 23),
            AttendanceShift(
                id: "shift-3",
                date: date(2027, 1, 1, 0, 0),
                name: "排休",
                shiftID: "rest",
                segments: [],
                rests: [],
                workMinutes: nil,
                isRestDay: true,
                sourceLabel: "钉钉考勤",
                syncedAt: date(2026, 12, 29, 20, 0)
            ),
            AttendanceShift(
                id: "shift-4",
                date: date(2027, 1, 2, 0, 0),
                name: "晚班",
                shiftID: "late",
                segments: [
                    AttendanceShiftSegment(
                        id: "segment-4",
                        start: ShiftTime(hour: 23, minute: 0),
                        end: ShiftTime(hour: 7, minute: 0, dayOffset: 1)
                    )
                ],
                rests: [],
                workMinutes: 480,
                isRestDay: false,
                sourceLabel: "钉钉考勤",
                syncedAt: date(2026, 12, 29, 20, 0)
            )
        ]
        return CalendarSnapshot(
            generatedAt: date(2026, 12, 29, 20, 0),
            events: events,
            attendanceShifts: shifts,
            source: .dingTalkCalDAV,
            sourceLabel: "钉钉日历",
            connectedCalendarCount: 1,
            lastError: nil
        )
    }

    private func shift(
        _ id: String,
        day: Date,
        name: String,
        start: Int,
        end: Int
    ) -> AttendanceShift {
        AttendanceShift(
            id: id,
            date: day,
            name: name,
            shiftID: id,
            segments: [
                AttendanceShiftSegment(
                    id: "\(id)-segment",
                    start: ShiftTime(hour: start, minute: 0),
                    end: ShiftTime(hour: end, minute: 0)
                )
            ],
            rests: [],
            workMinutes: (end - start) * 60,
            isRestDay: false,
            sourceLabel: "钉钉考勤",
            syncedAt: date(2026, 12, 29, 20, 0)
        )
    }

    private func event(
        id: String,
        title: String,
        start: Date,
        end: Date,
        isAllDay: Bool = false
    ) -> CalendarEvent {
        CalendarEvent(
            id: id,
            uid: id,
            title: title,
            start: start,
            end: end,
            isAllDay: isAllDay,
            location: nil,
            notes: nil,
            meetingURL: nil,
            attendees: [],
            organizer: nil,
            source: .dingTalkCalDAV,
            calendarName: "工作",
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
