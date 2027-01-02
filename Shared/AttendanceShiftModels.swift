import Foundation

enum AttendanceSyncMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case direct
    case gateway
    case imageImport

    var id: String { rawValue }

    var title: String {
        switch self {
        case .direct:
            return "官方接口直连"
        case .gateway:
            return "HTTPS 网关"
        case .imageImport:
            return "图片识别"
        }
    }

    static let remoteModes: [AttendanceSyncMode] = [.direct, .gateway]
}

struct AttendanceSettings: Codable, Equatable, Sendable {
    static let officialScheduleEndpoint =
        "https://oapi.dingtalk.com/topapi/attendance/schedule/shift/listbydays"

    var isEnabled: Bool
    var mode: AttendanceSyncMode
    var userID: String
    var operatorUserID: String
    var gatewayEndpoint: String

    static let `default` = AttendanceSettings(
        isEnabled: false,
        mode: .direct,
        userID: "",
        operatorUserID: "",
        gatewayEndpoint: ""
    )

    var hasIdentity: Bool {
        !userID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            !operatorUserID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

struct ShiftTime: Codable, Hashable, Sendable {
    let hour: Int
    let minute: Int
    let dayOffset: Int

    var minutesFromDayStart: Int {
        dayOffset * 1_440 + hour * 60 + minute
    }

    var clockText: String {
        String(format: "%02d:%02d", hour, minute)
    }

    var displayText: String {
        dayOffset <= 0 ? clockText : "次日 \(clockText)"
    }

    init(hour: Int, minute: Int, dayOffset: Int = 0) {
        let normalizedMinutes = hour * 60 + minute
        self.hour = max(0, normalizedMinutes) / 60 % 24
        self.minute = max(0, normalizedMinutes) % 60
        self.dayOffset = dayOffset + max(0, normalizedMinutes) / 1_440
    }

    init?(text: String, defaultDayOffset: Int = 0) {
        let clock = text.split(separator: " ").last.map(String.init) ?? text
        let parts = clock.split(separator: ":").map(String.init)
        guard parts.count >= 2,
              let rawHour = Int(parts[0]),
              let minute = Int(parts[1]),
              rawHour >= 0,
              (0...59).contains(minute) else {
            return nil
        }
        self.init(
            hour: rawHour,
            minute: minute,
            dayOffset: defaultDayOffset + rawHour / 24
        )
    }

    func date(on day: Date, calendar: Calendar) -> Date? {
        let start = calendar.startOfDay(for: day)
        return calendar.date(
            byAdding: .minute,
            value: dayOffset * 1_440 + hour * 60 + minute,
            to: start
        )
    }
}

struct AttendanceShiftSegment: Codable, Hashable, Identifiable, Sendable {
    let id: String
    let start: ShiftTime?
    let end: ShiftTime?

    var durationMinutes: Int? {
        guard let start, let end else {
            return nil
        }
        let minutes = end.minutesFromDayStart - start.minutesFromDayStart
        return minutes > 0 ? minutes : nil
    }

    var rangeText: String? {
        switch (start, end) {
        case let (start?, end?):
            return "\(start.displayText)–\(end.displayText)"
        case let (start?, nil):
            return "\(start.displayText) 上班"
        case let (nil, end?):
            return "\(end.displayText) 下班"
        default:
            return nil
        }
    }
}

struct AttendanceRestPeriod: Codable, Hashable, Identifiable, Sendable {
    let id: String
    let start: ShiftTime?
    let end: ShiftTime?

    var rangeText: String? {
        switch (start, end) {
        case let (start?, end?):
            return "\(start.displayText)–\(end.displayText)"
        case let (start?, nil):
            return "\(start.displayText) 开始"
        case let (nil, end?):
            return "\(end.displayText) 结束"
        default:
            return nil
        }
    }
}

struct AttendanceShift: Codable, Hashable, Identifiable, Sendable {
    let id: String
    let date: Date
    let name: String
    let shiftID: String?
    let segments: [AttendanceShiftSegment]
    let rests: [AttendanceRestPeriod]
    let workMinutes: Int?
    let isRestDay: Bool
    let sourceLabel: String
    let syncedAt: Date

    var shortLabel: String {
        if isRestDay {
            return "休"
        }
        let stripped = name
            .replacingOccurrences(of: "班", with: "")
            .replacingOccurrences(of: " ", with: "")
        let value = stripped.isEmpty ? name : stripped
        return String(value.prefix(2))
    }

    var timeSummary: String {
        let ranges = segments.compactMap(\.rangeText)
        if !ranges.isEmpty {
            return ranges.joined(separator: " · ")
        }
        if isRestDay || name.contains("休") || name.contains("假") {
            return name.contains("休") ? name : "休息"
        }
        return "时段待同步"
    }

    var badgeColorHex: String {
        if isRestDay || name.contains("休") || name.contains("假") {
            return "#7C8798"
        }
        if name.contains("早") || name.contains("白") || name.contains("行政") {
            return "#247A64"
        }
        if name.contains("中") {
            return "#D17A19"
        }
        if name.contains("晚") || name.contains("夜") {
            return "#6D5BD0"
        }
        if let first = name.uppercased().first, first == "A" || first == "B" || first == "C" {
            return "#386FA4"
        }
        return "#386FA4"
    }

    func occurs(on day: Date, calendar: Calendar) -> Bool {
        calendar.isSameDay(date, day)
    }
}

struct DingTalkBatchShiftResponse: Decodable, Sendable {
    let errcode: Int?
    let errmsg: String?
    let success: Bool?
    let result: [DingTalkScheduledShiftDTO]?
}

struct DingTalkScheduledShiftDTO: Codable, Sendable {
    let workDate: String?
    let shiftNames: [String]?
    let shiftIDs: [Int64]?
    let shiftVersions: [Int64]?
    let userID: String?
    let groupID: Int64?

    enum CodingKeys: String, CodingKey {
        case workDate = "work_date"
        case shiftNames = "shift_names"
        case shiftIDs = "shift_ids"
        case shiftVersions = "shift_versions"
        case userID = "userid"
        case groupID = "group_id"
    }
}

struct DingTalkShiftDetailResponse: Decodable, Sendable {
    let errcode: Int?
    let errmsg: String?
    let success: Bool?
    let result: DingTalkShiftDetailDTO?
}

struct DingTalkShiftDetailDTO: Codable, Sendable {
    let id: Int64?
    let name: String?
    let sections: [DingTalkShiftSectionDTO]?
    let shiftSetting: DingTalkShiftSettingDTO?

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case sections
        case shiftSetting = "shift_setting"
    }
}

struct DingTalkShiftSectionDTO: Codable, Sendable {
    let id: Int64?
    let punches: [DingTalkShiftPunchDTO]?
    let rests: [DingTalkShiftRestDTO]?
}

struct DingTalkShiftPunchDTO: Codable, Sendable {
    let checkType: String?
    let checkTime: String?
    let across: Int?

    enum CodingKeys: String, CodingKey {
        case checkType = "check_type"
        case checkTime = "check_time"
        case across
    }
}

struct DingTalkShiftRestDTO: Codable, Sendable {
    let checkType: String?
    let checkTime: String?
    let across: Int?

    enum CodingKeys: String, CodingKey {
        case checkType = "check_type"
        case checkTime = "check_time"
        case across
    }
}

struct DingTalkShiftSettingDTO: Codable, Sendable {
    let workTimeMinutes: Int?

    enum CodingKeys: String, CodingKey {
        case workTimeMinutes = "work_time_minutes"
    }
}

struct DingTalkShiftGatewayResponse: Decodable, Sendable {
    let shifts: [DingTalkGatewayShiftDTO]
}

struct DingTalkGatewayShiftDTO: Decodable, Sendable {
    let id: String?
    let date: String
    let name: String
    let isRest: Bool?
    let workMinutes: Int?
    let segments: [DingTalkGatewaySegmentDTO]?
    let rests: [DingTalkGatewaySegmentDTO]?
}

struct DingTalkGatewaySegmentDTO: Decodable, Sendable {
    let start: String?
    let end: String?
    let startDayOffset: Int?
    let endDayOffset: Int?
}

enum DingTalkShiftCodecError: LocalizedError {
    case invalidWorkDate(String)
    case emptySchedule

    var errorDescription: String? {
        switch self {
        case let .invalidWorkDate(value):
            return "钉钉返回了无法识别的排班日期：\(value)"
        case .emptySchedule:
            return "钉钉没有返回可显示的排班"
        }
    }
}

enum DingTalkShiftCodec {
    static func normalizeDingTalk(
        schedules: [DingTalkScheduledShiftDTO],
        detailsByShiftID: [Int64: DingTalkShiftDetailDTO],
        calendar: Calendar,
        sourceLabel: String = "钉钉考勤",
        syncedAt: Date = Date()
    ) throws -> [AttendanceShift] {
        var shifts: [AttendanceShift] = []

        for schedule in schedules {
            guard let rawDate = schedule.workDate,
                  let dateKey = dateKey(from: rawDate),
                  let localDate = localDate(from: dateKey, calendar: calendar) else {
                if let rawDate = schedule.workDate, !rawDate.isEmpty {
                    throw DingTalkShiftCodecError.invalidWorkDate(rawDate)
                }
                continue
            }
            let shiftIDs = schedule.shiftIDs ?? []
            let names = (schedule.shiftNames ?? []).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            let details = shiftIDs.compactMap { detailsByShiftID[$0] }
            let resolvedNames: [String]
            if !names.isEmpty {
                resolvedNames = names
            } else {
                resolvedNames = details.compactMap(\.name).filter { !$0.isEmpty }
            }
            guard !resolvedNames.isEmpty || !details.isEmpty else {
                continue
            }

            var segments: [AttendanceShiftSegment] = []
            var rests: [AttendanceRestPeriod] = []
            var workMinutes = 0
            var hasWorkMinutes = false

            for (detailIndex, detail) in details.enumerated() {
                if let settingMinutes = detail.shiftSetting?.workTimeMinutes, settingMinutes >= 0 {
                    workMinutes += settingMinutes
                    hasWorkMinutes = true
                } else {
                    let computed = detailSegments(detail, detailIndex: detailIndex, idPrefix: "ding")
                        .compactMap(\.durationMinutes)
                        .reduce(0, +)
                    if computed > 0 {
                        workMinutes += computed
                        hasWorkMinutes = true
                    }
                }
                segments.append(contentsOf: detailSegments(detail, detailIndex: detailIndex, idPrefix: "ding"))
                rests.append(contentsOf: detailRests(detail, detailIndex: detailIndex))
            }

            let name = resolvedNames.isEmpty
                ? details.compactMap(\.name).joined(separator: " + ")
                : resolvedNames.joined(separator: " + ")
            let isRestDay = segments.isEmpty &&
                (name.contains("休") || details.contains { ($0.sections ?? []).isEmpty })
            let idSuffix = shiftIDs.map(String.init).joined(separator: "-")
            let shiftID = shiftIDs.first.map(String.init) ?? details.first?.id.map(String.init)
            let stableID = [
                schedule.userID ?? "user",
                dateKey,
                idSuffix.isEmpty ? name : idSuffix
            ].joined(separator: "-")

            shifts.append(
                AttendanceShift(
                    id: stableID,
                    date: localDate,
                    name: name.isEmpty ? "排班" : name,
                    shiftID: shiftID,
                    segments: segments,
                    rests: rests,
                    workMinutes: hasWorkMinutes ? workMinutes : nil,
                    isRestDay: isRestDay,
                    sourceLabel: sourceLabel,
                    syncedAt: syncedAt
                )
            )
        }

        var byID: [String: AttendanceShift] = [:]
        for shift in shifts {
            byID[shift.id] = shift
        }
        let normalized = byID.values.sorted { $0.date < $1.date }
        guard !normalized.isEmpty || schedules.isEmpty else {
            throw DingTalkShiftCodecError.emptySchedule
        }
        return normalized
    }

    static func normalizeGateway(
        _ response: DingTalkShiftGatewayResponse,
        calendar: Calendar,
        sourceLabel: String = "钉钉排班网关",
        syncedAt: Date = Date()
    ) throws -> [AttendanceShift] {
        var shifts: [AttendanceShift] = []
        for item in response.shifts {
            guard let key = dateKey(from: item.date),
                  let localDate = localDate(from: key, calendar: calendar) else {
                throw DingTalkShiftCodecError.invalidWorkDate(item.date)
            }
            let segments = (item.segments ?? []).enumerated().compactMap { index, value -> AttendanceShiftSegment? in
                let start = value.start.flatMap {
                    ShiftTime(text: $0, defaultDayOffset: value.startDayOffset ?? 0)
                }
                var end = value.end.flatMap {
                    ShiftTime(text: $0, defaultDayOffset: value.endDayOffset ?? 0)
                }
                if let startTime = start, let endTime = end,
                   endTime.minutesFromDayStart <= startTime.minutesFromDayStart,
                   (value.endDayOffset ?? 0) == 0 {
                    end = ShiftTime(
                        hour: endTime.hour,
                        minute: endTime.minute,
                        dayOffset: endTime.dayOffset + 1
                    )
                }
                guard start != nil || end != nil else {
                    return nil
                }
                return AttendanceShiftSegment(
                    id: "\(item.id ?? key)-segment-\(index)",
                    start: start,
                    end: end
                )
            }
            let rests = (item.rests ?? []).enumerated().compactMap { index, value -> AttendanceRestPeriod? in
                let start = value.start.flatMap {
                    ShiftTime(text: $0, defaultDayOffset: value.startDayOffset ?? 0)
                }
                let end = value.end.flatMap {
                    ShiftTime(text: $0, defaultDayOffset: value.endDayOffset ?? 0)
                }
                guard start != nil || end != nil else {
                    return nil
                }
                return AttendanceRestPeriod(
                    id: "\(item.id ?? key)-rest-\(index)",
                    start: start,
                    end: end
                )
            }
            let computedMinutes = segments.compactMap(\.durationMinutes).reduce(0, +)
            shifts.append(
                AttendanceShift(
                    id: item.id ?? "gateway-\(key)-\(item.name)",
                    date: localDate,
                    name: item.name,
                    shiftID: item.id,
                    segments: segments,
                    rests: rests,
                    workMinutes: item.workMinutes ?? (computedMinutes > 0 ? computedMinutes : nil),
                    isRestDay: item.isRest ?? (segments.isEmpty && item.name.contains("休")),
                    sourceLabel: sourceLabel,
                    syncedAt: syncedAt
                )
            )
        }
        return shifts.sorted { $0.date < $1.date }
    }

    private static func detailSegments(
        _ detail: DingTalkShiftDetailDTO,
        detailIndex: Int,
        idPrefix: String
    ) -> [AttendanceShiftSegment] {
        (detail.sections ?? []).enumerated().compactMap { sectionIndex, section in
            let punches = section.punches ?? []
            let onDuty = punches.first { $0.checkType?.caseInsensitiveCompare("OnDuty") == .orderedSame }
            let offDuty = punches.last { $0.checkType?.caseInsensitiveCompare("OffDuty") == .orderedSame }
            let start = onDuty?.checkTime.flatMap {
                ShiftTime(text: $0, defaultDayOffset: onDuty?.across ?? 0)
            }
            let end = offDuty?.checkTime.flatMap {
                ShiftTime(text: $0, defaultDayOffset: offDuty?.across ?? 0)
            }
            guard start != nil || end != nil else {
                return nil
            }
            return AttendanceShiftSegment(
                id: "\(idPrefix)-\(detail.id ?? Int64(detailIndex))-\(section.id ?? Int64(sectionIndex))",
                start: start,
                end: end
            )
        }
    }

    private static func detailRests(
        _ detail: DingTalkShiftDetailDTO,
        detailIndex: Int
    ) -> [AttendanceRestPeriod] {
        (detail.sections ?? []).enumerated().flatMap { sectionIndex, section in
            let rests = section.rests ?? []
            let start = rests.first {
                $0.checkType?.caseInsensitiveCompare("OnDuty") == .orderedSame
            }
            let end = rests.last {
                $0.checkType?.caseInsensitiveCompare("OffDuty") == .orderedSame
            }
            guard start != nil || end != nil else {
                return [AttendanceRestPeriod]()
            }
            return [
                AttendanceRestPeriod(
                    id: "ding-\(detail.id ?? Int64(detailIndex))-\(section.id ?? Int64(sectionIndex))-rest",
                    start: start?.checkTime.flatMap {
                        ShiftTime(text: $0, defaultDayOffset: start?.across ?? 0)
                    },
                    end: end?.checkTime.flatMap {
                        ShiftTime(text: $0, defaultDayOffset: end?.across ?? 0)
                    }
                )
            ]
        }
    }

    private static func dateKey(from value: String) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 10 else {
            return nil
        }
        let key = String(trimmed.prefix(10))
        let parts = key.split(separator: "-")
        guard parts.count == 3,
              parts[0].count == 4,
              parts[1].count == 2,
              parts[2].count == 2,
              Int(parts[0]) != nil,
              Int(parts[1]) != nil,
              Int(parts[2]) != nil else {
            return nil
        }
        return key
    }

    private static func localDate(from key: String, calendar: Calendar) -> Date? {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else {
            return nil
        }
        var components = DateComponents()
        components.calendar = calendar
        components.timeZone = calendar.timeZone
        components.year = parts[0]
        components.month = parts[1]
        components.day = parts[2]
        guard let date = calendar.date(from: components) else {
            return nil
        }
        return calendar.startOfDay(for: date)
    }
}
