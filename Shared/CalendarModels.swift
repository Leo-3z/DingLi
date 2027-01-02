import Foundation

enum SharedConfig {
    static let appGroupID = "group.com.leo.dingli.5v6jyycx4v"
    static let snapshotDefaultsKey = "dingli.calendar.snapshot.v1"
    static let shiftOverridesDefaultsKey = "dingli.attendance.overrides.v1"
    static let settingsDefaultsKey = "dingli.app.settings.v1"
    static let widgetKind = "DingLiCalendarWidget"
    static let refreshTaskIdentifier = "com.leo.dingli.5v6jyycx4v.refresh"
    static let deepLinkScheme = "dingli"
}

enum EventSourceKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case demo
    case dingTalkCalDAV
    case systemCalendar
    case local

    var id: String { rawValue }

    var title: String {
        switch self {
        case .demo:
            return "示例数据"
        case .dingTalkCalDAV:
            return "钉钉日历"
        case .systemCalendar:
            return "系统日历"
        case .local:
            return "钉历日程"
        }
    }

    var shortTitle: String {
        switch self {
        case .demo:
            return "示例"
        case .dingTalkCalDAV:
            return "钉钉"
        case .systemCalendar:
            return "系统"
        case .local:
            return "本地"
        }
    }
}

enum CalendarEventStatus: String, Codable, Sendable {
    case confirmed
    case tentative
    case cancelled
}

struct CalendarAttendee: Codable, Hashable, Identifiable, Sendable {
    let id: String
    let name: String
    let email: String?
    let status: String?
}

struct CalendarEvent: Codable, Identifiable, Hashable, Sendable {
    let id: String
    let uid: String
    var title: String
    var start: Date
    var end: Date
    var isAllDay: Bool
    var location: String?
    var notes: String?
    var meetingURL: URL?
    var attendees: [CalendarAttendee]
    var organizer: String?
    var source: EventSourceKind
    var calendarName: String?
    var colorHex: String
    var status: CalendarEventStatus
    var isRecurring: Bool
    var reminderMinutesBefore: Int? = nil

    var duration: TimeInterval {
        max(0, end.timeIntervalSince(start))
    }

    func occurs(on day: Date, calendar: Calendar = .current) -> Bool {
        let dayStart = calendar.startOfDay(for: day)
        guard let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) else {
            return false
        }

        if isAllDay {
            let eventStartDay = calendar.startOfDay(for: start)
            let eventEndDay = calendar.startOfDay(for: end)
            return eventStartDay < dayEnd && eventEndDay > dayStart
        }

        return start < dayEnd && end > dayStart
    }

    func overlaps(from rangeStart: Date, to rangeEnd: Date) -> Bool {
        start < rangeEnd && end > rangeStart
    }
}

struct CalendarSnapshot: Codable, Sendable {
    var generatedAt: Date
    var events: [CalendarEvent]
    var attendanceShifts: [AttendanceShift]
    var source: EventSourceKind
    var sourceLabel: String
    var connectedCalendarCount: Int
    var lastError: String?

    init(
        generatedAt: Date,
        events: [CalendarEvent],
        attendanceShifts: [AttendanceShift] = [],
        source: EventSourceKind,
        sourceLabel: String,
        connectedCalendarCount: Int,
        lastError: String?
    ) {
        self.generatedAt = generatedAt
        self.events = events
        self.attendanceShifts = attendanceShifts
        self.source = source
        self.sourceLabel = sourceLabel
        self.connectedCalendarCount = connectedCalendarCount
        self.lastError = lastError
    }

    static let empty = CalendarSnapshot(
        generatedAt: .distantPast,
        events: [],
        source: .demo,
        sourceLabel: "尚未同步",
        connectedCalendarCount: 0,
        lastError: nil
    )

    private enum CodingKeys: String, CodingKey {
        case generatedAt
        case events
        case attendanceShifts
        case source
        case sourceLabel
        case connectedCalendarCount
        case lastError
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        generatedAt = try container.decode(Date.self, forKey: .generatedAt)
        events = try container.decode([CalendarEvent].self, forKey: .events)
        attendanceShifts = try container.decodeIfPresent([AttendanceShift].self, forKey: .attendanceShifts) ?? []
        source = try container.decode(EventSourceKind.self, forKey: .source)
        sourceLabel = try container.decode(String.self, forKey: .sourceLabel)
        connectedCalendarCount = try container.decode(Int.self, forKey: .connectedCalendarCount)
        lastError = try container.decodeIfPresent(String.self, forKey: .lastError)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(generatedAt, forKey: .generatedAt)
        try container.encode(events, forKey: .events)
        try container.encode(attendanceShifts, forKey: .attendanceShifts)
        try container.encode(source, forKey: .source)
        try container.encode(sourceLabel, forKey: .sourceLabel)
        try container.encode(connectedCalendarCount, forKey: .connectedCalendarCount)
        try container.encodeIfPresent(lastError, forKey: .lastError)
    }

    var sortedEvents: [CalendarEvent] {
        events.sorted {
            if $0.start == $1.start {
                return $0.title.localizedCompare($1.title) == .orderedAscending
            }
            return $0.start < $1.start
        }
    }
}

struct AppSettings: Codable, Equatable, Sendable {
    var source: EventSourceKind
    var calDAVServer: String
    var calDAVUsername: String
    var selectedSystemCalendarIDs: [String]?
    var weekStartsOnMonday: Bool
    var showsAllDayEvents: Bool
    var attendance: AttendanceSettings
    var theme: AppThemeKind

    init(
        source: EventSourceKind,
        calDAVServer: String,
        calDAVUsername: String,
        selectedSystemCalendarIDs: [String]?,
        weekStartsOnMonday: Bool,
        showsAllDayEvents: Bool,
        attendance: AttendanceSettings = .default,
        theme: AppThemeKind = .forest
    ) {
        self.source = source
        self.calDAVServer = calDAVServer
        self.calDAVUsername = calDAVUsername
        self.selectedSystemCalendarIDs = selectedSystemCalendarIDs
        self.weekStartsOnMonday = weekStartsOnMonday
        self.showsAllDayEvents = showsAllDayEvents
        self.attendance = attendance
        self.theme = theme
    }

    static let `default` = AppSettings(
        source: .demo,
        calDAVServer: "https://calendar.dingtalk.com/dav/",
        calDAVUsername: "",
        selectedSystemCalendarIDs: nil,
        weekStartsOnMonday: true,
        showsAllDayEvents: true
    )

    private enum CodingKeys: String, CodingKey {
        case source
        case calDAVServer
        case calDAVUsername
        case selectedSystemCalendarIDs
        case weekStartsOnMonday
        case showsAllDayEvents
        case attendance
        case theme
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        source = try container.decode(EventSourceKind.self, forKey: .source)
        calDAVServer = try container.decode(String.self, forKey: .calDAVServer)
        calDAVUsername = try container.decode(String.self, forKey: .calDAVUsername)
        selectedSystemCalendarIDs = try container.decodeIfPresent([String].self, forKey: .selectedSystemCalendarIDs)
        weekStartsOnMonday = try container.decode(Bool.self, forKey: .weekStartsOnMonday)
        showsAllDayEvents = try container.decode(Bool.self, forKey: .showsAllDayEvents)
        attendance = try container.decodeIfPresent(AttendanceSettings.self, forKey: .attendance) ?? .default
        theme = try container.decodeIfPresent(AppThemeKind.self, forKey: .theme) ?? .forest
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(source, forKey: .source)
        try container.encode(calDAVServer, forKey: .calDAVServer)
        try container.encode(calDAVUsername, forKey: .calDAVUsername)
        try container.encodeIfPresent(selectedSystemCalendarIDs, forKey: .selectedSystemCalendarIDs)
        try container.encode(weekStartsOnMonday, forKey: .weekStartsOnMonday)
        try container.encode(showsAllDayEvents, forKey: .showsAllDayEvents)
        try container.encode(attendance, forKey: .attendance)
        try container.encode(theme, forKey: .theme)
    }
}

enum EventColorPalette {
    static let colors = [
        "#247A64",
        "#D2643F",
        "#386FA4",
        "#AA7620",
        "#7557A4",
        "#237C8A"
    ]

    static func color(for value: String) -> String {
        guard !value.isEmpty else {
            return colors[0]
        }
        return normalizedHex(value) ?? colors[0]
    }

    static func color(forCalendar name: String) -> String {
        let scalarTotal = name.unicodeScalars.reduce(0) { $0 + Int($1.value) }
        return colors[abs(scalarTotal) % colors.count]
    }

    static func normalizedHex(_ value: String) -> String? {
        var hex = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if hex.hasPrefix("#") {
            hex.removeFirst()
        }
        guard hex.count == 6 || hex.count == 8,
              hex.allSatisfy({ $0.isHexDigit }) else {
            return nil
        }
        if hex.count == 8 {
            hex = String(hex.suffix(6))
        }
        return "#" + hex.uppercased()
    }
}
