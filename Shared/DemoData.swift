import Foundation

enum DemoData {
    static func snapshot(now: Date = Date()) -> CalendarSnapshot {
        let calendar = Calendar.dingLi(firstWeekday: 2)
        let events = makeEvents(now: now, calendar: calendar)
        let shifts = makeAttendanceShifts(now: now, calendar: calendar)
        return CalendarSnapshot(
            generatedAt: now,
            events: events,
            attendanceShifts: shifts,
            source: .demo,
            sourceLabel: "示例日历",
            connectedCalendarCount: 1,
            lastError: nil
        )
    }

    static func makeEvents(now: Date = Date(), calendar: Calendar = .dingLi(firstWeekday: 2)) -> [CalendarEvent] {
        let today = calendar.startOfDay(for: now)
        var events: [CalendarEvent] = []

        func date(dayOffset: Int, hour: Int, minute: Int = 0) -> Date {
            let day = calendar.date(byAdding: .day, value: dayOffset, to: today) ?? today
            return calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day) ?? day
        }

        func add(
            dayOffset: Int,
            hour: Int,
            minute: Int = 0,
            durationMinutes: Int,
            title: String,
            location: String? = nil,
            notes: String? = nil,
            meetingURL: String? = nil,
            attendees: [String] = [],
            color: String,
            calendarName: String = "工作日历",
            isAllDay: Bool = false
        ) {
            let start = date(dayOffset: dayOffset, hour: hour, minute: minute)
            let end = isAllDay
                ? calendar.date(byAdding: .day, value: 1, to: start) ?? start
                : calendar.date(byAdding: .minute, value: durationMinutes, to: start) ?? start
            let dayKey = dayKey(for: start, calendar: calendar)
            let attendeeModels = attendees.enumerated().map { index, name in
                CalendarAttendee(
                    id: "demo-\(dayKey)-\(index)-\(name)",
                    name: name,
                    email: nil,
                    status: "accepted"
                )
            }
            events.append(
                CalendarEvent(
                    id: "demo-\(dayKey)-\(events.count)",
                    uid: "demo-\(dayKey)-\(events.count)",
                    title: title,
                    start: start,
                    end: end,
                    isAllDay: isAllDay,
                    location: location,
                    notes: notes,
                    meetingURL: meetingURL.flatMap(URL.init(string:)),
                    attendees: attendeeModels,
                    organizer: "我",
                    source: .demo,
                    calendarName: calendarName,
                    colorHex: color,
                    status: .confirmed,
                    isRecurring: false
                )
            )
        }

        add(
            dayOffset: 0,
            hour: 0,
            durationMinutes: 0,
            title: "12 月版本发布窗口",
            color: EventColorPalette.colors[3],
            calendarName: "项目日历",
            isAllDay: true
        )
        add(
            dayOffset: 0,
            hour: 9,
            minute: 30,
            durationMinutes: 45,
            title: "产品与研发周会",
            location: "钉钉视频会议",
            notes: "同步本周目标、风险和需要决策的事项。",
            meetingURL: "https://meeting.dingtalk.com/",
            attendees: ["林晓", "周屿", "陈默", "许安", "沈宁"],
            color: EventColorPalette.colors[0]
        )
        add(
            dayOffset: 0,
            hour: 11,
            minute: 0,
            durationMinutes: 60,
            title: "小组件信息层级评审",
            location: "6F · 星河会议室",
            notes: "确认小、中、大三种尺寸的首屏信息优先级。",
            attendees: ["周屿", "许安", "唐可"],
            color: EventColorPalette.colors[2],
            calendarName: "设计评审"
        )
        add(
            dayOffset: 0,
            hour: 14,
            minute: 30,
            durationMinutes: 45,
            title: "客户需求同步",
            location: "钉钉视频会议",
            notes: "确认春节前的交付范围与验收时间。",
            meetingURL: "https://meeting.dingtalk.com/",
            attendees: ["陈默", "沈宁", "顾言"],
            color: EventColorPalette.colors[1]
        )
        add(
            dayOffset: 0,
            hour: 16,
            minute: 30,
            durationMinutes: 30,
            title: "1:1 沟通",
            location: "3F · 电话间",
            notes: "本周进展与下阶段成长计划。",
            attendees: ["林晓"],
            color: EventColorPalette.colors[4]
        )

        add(
            dayOffset: 1,
            hour: 10,
            durationMinutes: 60,
            title: "迭代复盘",
            location: "6F · 远山会议室",
            attendees: ["林晓", "周屿", "唐可"],
            color: EventColorPalette.colors[2]
        )
        add(
            dayOffset: 1,
            hour: 15,
            durationMinutes: 45,
            title: "供应商方案沟通",
            location: "钉钉视频会议",
            meetingURL: "https://meeting.dingtalk.com/",
            attendees: ["沈宁", "顾言"],
            color: EventColorPalette.colors[1]
        )
        add(
            dayOffset: 2,
            hour: 13,
            minute: 30,
            durationMinutes: 90,
            title: "季度规划工作坊",
            location: "6F · 星河会议室",
            attendees: ["产品组", "设计组", "客户端组"],
            color: EventColorPalette.colors[0],
            calendarName: "团队日历"
        )
        add(
            dayOffset: 3,
            hour: 9,
            minute: 45,
            durationMinutes: 30,
            title: "发布前检查",
            notes: "确认签名、隐私清单与商店截图。",
            attendees: ["陈默", "许安"],
            color: EventColorPalette.colors[3]
        )
        add(
            dayOffset: 5,
            hour: 0,
            durationMinutes: 0,
            title: "元旦假期",
            color: EventColorPalette.colors[5],
            calendarName: "节假日",
            isAllDay: true
        )
        add(
            dayOffset: 8,
            hour: 14,
            durationMinutes: 45,
            title: "版本验收会",
            location: "钉钉视频会议",
            meetingURL: "https://meeting.dingtalk.com/",
            attendees: ["林晓", "陈默", "顾言"],
            color: EventColorPalette.colors[1]
        )
        add(
            dayOffset: 12,
            hour: 10,
            minute: 30,
            durationMinutes: 60,
            title: "客户培训",
            location: "线上直播",
            meetingURL: "https://meeting.dingtalk.com/",
            attendees: ["沈宁", "客户成功组"],
            color: EventColorPalette.colors[2],
            calendarName: "客户日历"
        )

        return events.sorted { $0.start < $1.start }
    }

    static func makeAttendanceShifts(
        now: Date = Date(),
        calendar: Calendar = .dingLi(firstWeekday: 2)
    ) -> [AttendanceShift] {
        let today = calendar.startOfDay(for: now)
        return (-7...21).compactMap { offset in
            let date = calendar.date(byAdding: .day, value: offset, to: today) ?? today
            let weekday = calendar.component(.weekday, from: date)
            let dayKey = dayKey(for: date, calendar: calendar)
            let isRest = weekday == 1 || weekday == 7

            if isRest {
                return AttendanceShift(
                    id: "demo-shift-\(dayKey)",
                    date: date,
                    name: "排休",
                    shiftID: "rest",
                    segments: [],
                    rests: [],
                    workMinutes: nil,
                    isRestDay: true,
                    sourceLabel: "示例排班",
                    syncedAt: now
                )
            }

            let shiftIndex = ((offset % 3) + 3) % 3
            let name: String
            let shiftID: String
            let start: ShiftTime
            let end: ShiftTime
            let restStart: ShiftTime
            let restEnd: ShiftTime
            switch shiftIndex {
            case 0:
                name = "早班"
                shiftID = "early"
                start = ShiftTime(hour: 7, minute: 0)
                end = ShiftTime(hour: 15, minute: 0)
                restStart = ShiftTime(hour: 11, minute: 0)
                restEnd = ShiftTime(hour: 11, minute: 30)
            case 1:
                name = "中班"
                shiftID = "middle"
                start = ShiftTime(hour: 15, minute: 0)
                end = ShiftTime(hour: 23, minute: 0)
                restStart = ShiftTime(hour: 18, minute: 30)
                restEnd = ShiftTime(hour: 19, minute: 0)
            default:
                name = "晚班"
                shiftID = "late"
                start = ShiftTime(hour: 23, minute: 0)
                end = ShiftTime(hour: 7, minute: 0, dayOffset: 1)
                restStart = ShiftTime(hour: 3, minute: 0, dayOffset: 1)
                restEnd = ShiftTime(hour: 3, minute: 30, dayOffset: 1)
            }
            return AttendanceShift(
                id: "demo-shift-\(dayKey)",
                date: date,
                name: name,
                shiftID: shiftID,
                segments: [
                    AttendanceShiftSegment(
                        id: "demo-shift-\(dayKey)-1",
                        start: start,
                        end: end
                    )
                ],
                rests: [
                    AttendanceRestPeriod(
                        id: "demo-shift-\(dayKey)-rest",
                        start: restStart,
                        end: restEnd
                    )
                ],
                workMinutes: 450,
                isRestDay: false,
                sourceLabel: "示例排班",
                syncedAt: now
            )
        }
    }

    private static func dayKey(for date: Date, calendar: Calendar) -> String {
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        return String(
            format: "%04d%02d%02d",
            components.year ?? 0,
            components.month ?? 0,
            components.day ?? 0
        )
    }
}
