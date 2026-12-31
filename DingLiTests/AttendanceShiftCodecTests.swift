import XCTest
#if canImport(DingLiCore)
@testable import DingLiCore
#endif

final class AttendanceShiftCodecTests: XCTestCase {
    private let shanghai = TimeZone(identifier: "Asia/Shanghai")!

    func testOfficialScheduleAndDetailNormalizeCrossMidnightShift() throws {
        let calendar = Calendar.dingLi(firstWeekday: 2, timeZone: shanghai)
        let schedule = DingTalkScheduledShiftDTO(
            workDate: "2026-12-29 00:00:00",
            shiftNames: ["夜班"],
            shiftIDs: [677_995_086],
            shiftVersions: [603_766_106],
            userID: "user123",
            groupID: 685_935_028
        )
        let detail = DingTalkShiftDetailDTO(
            id: 677_995_086,
            name: "夜班",
            sections: [
                DingTalkShiftSectionDTO(
                    id: 31_694_016,
                    punches: [
                        DingTalkShiftPunchDTO(
                            checkType: "OnDuty",
                            checkTime: "1970-01-01 19:00:00",
                            across: 0
                        ),
                        DingTalkShiftPunchDTO(
                            checkType: "OffDuty",
                            checkTime: "1970-01-01 05:00:00",
                            across: 1
                        )
                    ],
                    rests: [
                        DingTalkShiftRestDTO(
                            checkType: "OnDuty",
                            checkTime: "1970-01-01 23:00:00",
                            across: 0
                        ),
                        DingTalkShiftRestDTO(
                            checkType: "OffDuty",
                            checkTime: "1970-01-01 23:30:00",
                            across: 0
                        )
                    ]
                )
            ],
            shiftSetting: DingTalkShiftSettingDTO(workTimeMinutes: 540)
        )

        let shifts = try DingTalkShiftCodec.normalizeDingTalk(
            schedules: [schedule],
            detailsByShiftID: [677_995_086: detail],
            calendar: calendar
        )

        try expectEqual(shifts.count, 1)
        let shift = try XCTUnwrap(shifts.first)
        let components = calendar.dateComponents([.year, .month, .day], from: shift.date)
        try expectEqual(components.year, 2026)
        try expectEqual(components.month, 12)
        try expectEqual(components.day, 29)
        try expectEqual(shift.name, "夜班")
        try expectEqual(shift.segments.count, 1)
        try expectEqual(shift.segments.first?.start?.clockText, "19:00")
        try expectEqual(shift.segments.first?.start?.dayOffset, 0)
        try expectEqual(shift.segments.first?.end?.clockText, "05:00")
        try expectEqual(shift.segments.first?.end?.dayOffset, 1)
        try expectEqual(shift.timeSummary, "19:00–次日 05:00")
        try expectEqual(shift.workMinutes, 540)
        try expectEqual(shift.rests.first?.rangeText, "23:00–23:30")
        try expectFalse(shift.isRestDay)
    }

    func testDetailWithoutSectionsBecomesRestDay() throws {
        let calendar = Calendar.dingLi(firstWeekday: 2, timeZone: shanghai)
        let schedule = DingTalkScheduledShiftDTO(
            workDate: "2026-12-30 00:00:00",
            shiftNames: ["排休"],
            shiftIDs: [100],
            shiftVersions: nil,
            userID: "user123",
            groupID: nil
        )
        let detail = DingTalkShiftDetailDTO(
            id: 100,
            name: "排休",
            sections: [],
            shiftSetting: nil
        )
        let shifts = try DingTalkShiftCodec.normalizeDingTalk(
            schedules: [schedule],
            detailsByShiftID: [100: detail],
            calendar: calendar
        )

        let shift = try XCTUnwrap(shifts.first)
        try expectTrue(shift.isRestDay)
        try expectEqual(shift.shortLabel, "休")
        try expectEqual(shift.timeSummary, "排休")
    }

    func testGatewayNormalizesHHMMAndMovesOvernightEndToNextDay() throws {
        let calendar = Calendar.dingLi(firstWeekday: 2, timeZone: shanghai)
        let response = DingTalkShiftGatewayResponse(
            shifts: [
                DingTalkGatewayShiftDTO(
                    id: "night-1",
                    date: "2026-12-31",
                    name: "晚班",
                    isRest: false,
                    workMinutes: nil,
                    segments: [
                        DingTalkGatewaySegmentDTO(
                            start: "22:00",
                            end: "06:00",
                            startDayOffset: 0,
                            endDayOffset: 0
                        )
                    ],
                    rests: []
                )
            ]
        )
        let shifts = try DingTalkShiftCodec.normalizeGateway(
            response,
            calendar: calendar
        )

        let shift = try XCTUnwrap(shifts.first)
        try expectEqual(shift.timeSummary, "22:00–次日 06:00")
        try expectEqual(shift.workMinutes, 480)
        try expectEqual(shift.shortLabel, "晚")
    }

    func testDemoScheduleIncludesEarlyMiddleLateAndRest() throws {
        let calendar = Calendar.dingLi(firstWeekday: 2, timeZone: shanghai)
        let now = calendar.date(
            from: DateComponents(year: 2026, month: 12, day: 29, hour: 8)
        ) ?? Date()
        let shifts = DemoData.makeAttendanceShifts(now: now, calendar: calendar)
        let names = Set(shifts.map(\.name))

        try expectTrue(names.contains("早班"))
        try expectTrue(names.contains("中班"))
        try expectTrue(names.contains("晚班"))
        try expectTrue(names.contains("排休"))

        let early = try XCTUnwrap(shifts.first { $0.name == "早班" })
        let middle = try XCTUnwrap(shifts.first { $0.name == "中班" })
        let late = try XCTUnwrap(shifts.first { $0.name == "晚班" })
        try expectEqual(early.timeSummary, "07:00–15:00")
        try expectEqual(middle.timeSummary, "15:00–23:00")
        try expectEqual(late.timeSummary, "23:00–次日 07:00")
        try expectEqual(early.badgeColorHex, "#247A64")
        try expectEqual(middle.badgeColorHex, "#D17A19")
        try expectEqual(late.badgeColorHex, "#6D5BD0")
        try expectEqual(
            Set(AppThemeKind.allCases.map(\.primaryHex)).count,
            AppThemeKind.allCases.count
        )
    }
}
