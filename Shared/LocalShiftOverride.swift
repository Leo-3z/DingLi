import Foundation

enum ShiftPreset: String, Codable, CaseIterable, Identifiable, Sendable {
    case early
    case middle
    case late
    case rest

    var id: String { rawValue }

    var title: String {
        switch self {
        case .early: return "早班"
        case .middle: return "中班"
        case .late: return "晚班"
        case .rest: return "休息"
        }
    }

    func matches(_ shift: AttendanceShift) -> Bool {
        switch self {
        case .early:
            return !shift.isRestDay && (shift.name.contains("早") || shift.name.contains("白"))
        case .middle:
            return !shift.isRestDay && shift.name.contains("中")
        case .late:
            return !shift.isRestDay && (shift.name.contains("晚") || shift.name.contains("夜"))
        case .rest:
            return shift.isRestDay || shift.name.contains("休") || shift.name.contains("假")
        }
    }
}

struct LocalShiftOverride: Codable, Equatable, Identifiable, Sendable {
    let id: String
    let date: Date
    let shift: AttendanceShift
    let createdAt: Date
}

enum LocalShiftOverrideFactory {
    static func make(
        date: Date,
        preset: ShiftPreset,
        rawShifts: [AttendanceShift],
        calendar: Calendar,
        now: Date = Date()
    ) -> LocalShiftOverride {
        let day = calendar.startOfDay(for: date)
        let templates = rawShifts.filter { !$0.sourceLabel.contains("示例") }
        let sameDay = templates.first {
            calendar.isSameDay($0.date, day) && preset.matches($0)
        }
        let template = sameDay ?? templates.first(where: preset.matches)
        let shift: AttendanceShift

        if let template {
            let normalizedName: String
            if preset == .rest {
                normalizedName = "休息"
            } else {
                normalizedName = template.name
            }
            shift = AttendanceShift(
                id: "override-\(dateKey(day, calendar: calendar))",
                date: day,
                name: normalizedName,
                shiftID: template.shiftID,
                segments: preset == .rest ? [] : template.segments,
                rests: preset == .rest ? [] : template.rests,
                workMinutes: preset == .rest ? nil : template.workMinutes,
                isRestDay: preset == .rest,
                sourceLabel: "手动调整",
                syncedAt: now
            )
        } else {
            shift = defaultShift(date: day, preset: preset, now: now, calendar: calendar)
        }

        let key = dateKey(day, calendar: calendar)
        return LocalShiftOverride(
            id: key,
            date: day,
            shift: shift,
            createdAt: now
        )
    }

    static func dateKey(_ date: Date, calendar: Calendar) -> String {
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        return String(
            format: "%04d-%02d-%02d",
            components.year ?? 0,
            components.month ?? 0,
            components.day ?? 0
        )
    }

    private static func defaultShift(
        date: Date,
        preset: ShiftPreset,
        now: Date,
        calendar: Calendar
    ) -> AttendanceShift {
        let key = dateKey(date, calendar: calendar)
        switch preset {
        case .early:
            return AttendanceShift(
                id: "override-\(key)",
                date: date,
                name: "早班",
                shiftID: "early",
                segments: [
                    AttendanceShiftSegment(
                        id: "override-\(key)-segment",
                        start: ShiftTime(hour: 7, minute: 0),
                        end: ShiftTime(hour: 15, minute: 0)
                    )
                ],
                rests: [],
                workMinutes: 480,
                isRestDay: false,
                sourceLabel: "手动调整",
                syncedAt: now
            )
        case .middle:
            return AttendanceShift(
                id: "override-\(key)",
                date: date,
                name: "中班",
                shiftID: "middle",
                segments: [
                    AttendanceShiftSegment(
                        id: "override-\(key)-segment",
                        start: ShiftTime(hour: 15, minute: 0),
                        end: ShiftTime(hour: 23, minute: 0)
                    )
                ],
                rests: [],
                workMinutes: 480,
                isRestDay: false,
                sourceLabel: "手动调整",
                syncedAt: now
            )
        case .late:
            return AttendanceShift(
                id: "override-\(key)",
                date: date,
                name: "晚班",
                shiftID: "late",
                segments: [
                    AttendanceShiftSegment(
                        id: "override-\(key)-segment",
                        start: ShiftTime(hour: 23, minute: 0),
                        end: ShiftTime(hour: 7, minute: 0, dayOffset: 1)
                    )
                ],
                rests: [],
                workMinutes: 480,
                isRestDay: false,
                sourceLabel: "手动调整",
                syncedAt: now
            )
        case .rest:
            return AttendanceShift(
                id: "override-\(key)",
                date: date,
                name: "休息",
                shiftID: "rest",
                segments: [],
                rests: [],
                workMinutes: nil,
                isRestDay: true,
                sourceLabel: "手动调整",
                syncedAt: now
            )
        }
    }
}

enum ShiftOverrideResolver {
    static func resolve(
        rawShifts: [AttendanceShift],
        overrides: [LocalShiftOverride],
        calendar: Calendar
    ) -> [AttendanceShift] {
        let overrideDays = Set(
            overrides.map { calendar.startOfDay(for: $0.date).timeIntervalSince1970 }
        )
        var result = rawShifts.filter {
            !overrideDays.contains(calendar.startOfDay(for: $0.date).timeIntervalSince1970)
        }
        result.append(contentsOf: overrides.map(\.shift))
        return result.sorted { $0.date < $1.date }
    }

    static func override(
        on date: Date,
        overrides: [LocalShiftOverride],
        calendar: Calendar
    ) -> LocalShiftOverride? {
        overrides.first { calendar.isSameDay($0.date, date) }
    }
}
