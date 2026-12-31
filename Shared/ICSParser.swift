import Foundation

enum ICSParserError: LocalizedError {
    case unreadableData
    case noCalendarData

    var errorDescription: String? {
        switch self {
        case .unreadableData:
            return "无法读取日历内容"
        case .noCalendarData:
            return "返回内容不是有效的 iCalendar 数据"
        }
    }
}

struct ICSProperty: Sendable {
    let name: String
    let parameters: [String: String]
    let value: String
}

struct ICSEventRecord: Sendable {
    let uid: String
    let summary: String
    let description: String?
    let location: String?
    let url: URL?
    let status: CalendarEventStatus
    let start: Date
    let end: Date
    let isAllDay: Bool
    let recurrenceRule: String?
    let recurrenceID: Date?
    let excludedDates: [Date]
    let recurrenceDates: [Date]
    let attendees: [CalendarAttendee]
    let organizer: String?
    let timeZone: TimeZone
    let sequence: Int
}

enum ICSDateParser {
    static func parse(
        _ rawValue: String,
        parameters: [String: String] = [:],
        fallbackTimeZone: TimeZone = .current
    ) -> Date? {
        let value = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let isDateOnly = parameters["VALUE"]?.uppercased() == "DATE" || value.count == 8
        let isUTC = value.hasSuffix("Z")
        let core = isUTC ? String(value.dropLast()) : value

        guard core.count == 8 || core.count == 15 else {
            return nil
        }

        guard let year = int(core, start: 0, length: 4),
              let month = int(core, start: 4, length: 2),
              let day = int(core, start: 6, length: 2) else {
            return nil
        }

        var hour = 0
        var minute = 0
        var second = 0
        if !isDateOnly && core.count == 15 {
            guard core[core.index(core.startIndex, offsetBy: 8)] == "T",
                  let parsedHour = int(core, start: 9, length: 2),
                  let parsedMinute = int(core, start: 11, length: 2),
                  let parsedSecond = int(core, start: 13, length: 2) else {
                return nil
            }
            hour = parsedHour
            minute = parsedMinute
            second = parsedSecond
        }

        let timeZone: TimeZone
        if isUTC {
            timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        } else if let tzid = parameters["TZID"], !tzid.isEmpty {
            timeZone = resolveTimeZone(tzid, fallback: fallbackTimeZone)
        } else {
            timeZone = fallbackTimeZone
        }

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        var components = DateComponents()
        components.calendar = calendar
        components.timeZone = timeZone
        components.year = year
        components.month = month
        components.day = day
        components.hour = hour
        components.minute = minute
        components.second = second
        return calendar.date(from: components)
    }

    static func resolveTimeZone(_ identifier: String, fallback: TimeZone) -> TimeZone {
        let trimmed = identifier.trimmingCharacters(in: CharacterSet(charactersIn: "\""))
        if let timeZone = TimeZone(identifier: trimmed) {
            return timeZone
        }

        let windowsNames: [String: String] = [
            "china standard time": "Asia/Shanghai",
            "china daylight time": "Asia/Shanghai",
            "taipei standard time": "Asia/Taipei",
            "tokyo standard time": "Asia/Tokyo",
            "korea standard time": "Asia/Seoul",
            "singapore standard time": "Asia/Singapore",
            "india standard time": "Asia/Kolkata",
            "gmt standard time": "Europe/London",
            "w. europe standard time": "Europe/Berlin",
            "central europe standard time": "Europe/Budapest",
            "eastern standard time": "America/New_York",
            "central standard time": "America/Chicago",
            "mountain standard time": "America/Denver",
            "pacific standard time": "America/Los_Angeles",
            "utc": "UTC"
        ]
        if let mapped = windowsNames[trimmed.lowercased()],
           let timeZone = TimeZone(identifier: mapped) {
            return timeZone
        }
        return fallback
    }

    private static func int(_ value: String, start: Int, length: Int) -> Int? {
        let lower = value.index(value.startIndex, offsetBy: start)
        let upper = value.index(lower, offsetBy: length)
        return Int(value[lower..<upper])
    }
}

enum ICSParser {
    static func events(
        from data: Data,
        source: EventSourceKind,
        calendarName: String?,
        colorHex: String,
        rangeStart: Date,
        rangeEnd: Date,
        now: Date = Date()
    ) throws -> [CalendarEvent] {
        guard let text = String(data: data, encoding: .utf8) ??
                String(data: data, encoding: .isoLatin1) else {
            throw ICSParserError.unreadableData
        }
        return try events(
            from: text,
            source: source,
            calendarName: calendarName,
            colorHex: colorHex,
            rangeStart: rangeStart,
            rangeEnd: rangeEnd,
            now: now
        )
    }

    static func events(
        from text: String,
        source: EventSourceKind,
        calendarName: String?,
        colorHex: String,
        rangeStart: Date,
        rangeEnd: Date,
        now: Date = Date()
    ) throws -> [CalendarEvent] {
        let lines = unfold(text)
        guard lines.contains(where: { $0.uppercased() == "BEGIN:VCALENDAR" }) else {
            throw ICSParserError.noCalendarData
        }

        let calendarTimeZone = detectCalendarTimeZone(in: lines) ?? .current
        let records = parseEventRecords(lines: lines, fallbackTimeZone: calendarTimeZone)
        guard !records.isEmpty else {
            return []
        }

        var result: [CalendarEvent] = []
        let grouped = Dictionary(grouping: records, by: \.uid)

        for uidRecords in grouped.values {
            let overrides = uidRecords.filter { $0.recurrenceID != nil }
            let masters = uidRecords.filter { $0.recurrenceID == nil && $0.recurrenceRule != nil }
            let singleEvents = uidRecords.filter { $0.recurrenceID == nil && $0.recurrenceRule == nil }
            var overridesByStart: [Int64: ICSEventRecord] = [:]
            for override in overrides {
                if let recurrenceID = override.recurrenceID {
                    overridesByStart[timestampKey(recurrenceID)] = override
                }
            }
            var consumedOverrideKeys = Set<Int64>()

            for master in masters {
                var starts = RecurrenceExpander.occurrences(
                    for: master,
                    through: rangeEnd,
                    maximumOccurrences: 2_000
                )
                for extra in master.recurrenceDates where extra >= master.start && extra <= rangeEnd {
                    if !starts.contains(where: { abs($0.timeIntervalSince(extra)) < 1 }) {
                        starts.append(extra)
                    }
                }
                starts = starts
                    .filter { !containsDate(master.excludedDates, matching: $0) }
                    .sorted()

                for occurrenceStart in starts {
                    let key = timestampKey(occurrenceStart)
                    let selected = overridesByStart[key] ?? master
                    if selected.recurrenceID != nil {
                        consumedOverrideKeys.insert(key)
                    }
                    if selected.status == .cancelled {
                        continue
                    }

                    let occurrenceEnd: Date
                    let actualStart: Date
                    if let override = overridesByStart[key] {
                        actualStart = override.start
                        occurrenceEnd = override.end
                    } else {
                        actualStart = occurrenceStart
                        occurrenceEnd = occurrenceStart.addingTimeInterval(master.end.timeIntervalSince(master.start))
                    }
                    guard actualStart < rangeEnd, occurrenceEnd > rangeStart else {
                        continue
                    }
                    result.append(
                        makeEvent(
                            record: selected,
                            occurrenceStart: actualStart,
                            occurrenceEnd: occurrenceEnd,
                            source: source,
                            calendarName: calendarName,
                            colorHex: colorHex,
                            isRecurring: true,
                            now: now
                        )
                    )
                }
            }

            for single in singleEvents {
                var starts = [single.start] + single.recurrenceDates
                starts = starts
                    .filter { !containsDate(single.excludedDates, matching: $0) }
                    .sorted()
                for occurrenceStart in starts {
                    let key = timestampKey(occurrenceStart)
                    if let override = overridesByStart[key], override.status == .cancelled {
                        consumedOverrideKeys.insert(key)
                        continue
                    }
                    if single.status == .cancelled {
                        continue
                    }
                    let occurrenceEnd = occurrenceStart.addingTimeInterval(single.end.timeIntervalSince(single.start))
                    guard occurrenceStart < rangeEnd, occurrenceEnd > rangeStart else {
                        continue
                    }
                    result.append(
                        makeEvent(
                            record: single,
                            occurrenceStart: occurrenceStart,
                            occurrenceEnd: occurrenceEnd,
                            source: source,
                            calendarName: calendarName,
                            colorHex: colorHex,
                            isRecurring: single.recurrenceDates.count > 1,
                            now: now
                        )
                    )
                }
            }

            // Some servers return detached overrides only. Keep any override whose master was not returned.
            for override in overrides {
                guard let recurrenceID = override.recurrenceID else {
                    continue
                }
                let key = timestampKey(recurrenceID)
                if consumedOverrideKeys.contains(key) || overridesByStart[key] == nil {
                    continue
                }
                guard override.status != .cancelled,
                      override.start < rangeEnd,
                      override.end > rangeStart else {
                    continue
                }
                result.append(
                    makeEvent(
                        record: override,
                        occurrenceStart: override.start,
                        occurrenceEnd: override.end,
                        source: source,
                        calendarName: calendarName,
                        colorHex: colorHex,
                        isRecurring: true,
                        now: now
                    )
                )
            }
        }

        var deduplicated: [String: CalendarEvent] = [:]
        for event in result {
            if let existing = deduplicated[event.id] {
                if event.status == .confirmed && existing.status != .confirmed {
                    deduplicated[event.id] = event
                }
            } else {
                deduplicated[event.id] = event
            }
        }
        return deduplicated.values.sorted {
            if $0.start == $1.start {
                return $0.title.localizedCompare($1.title) == .orderedAscending
            }
            return $0.start < $1.start
        }
    }

    static func parseDateValue(_ value: String, fallbackTimeZone: TimeZone) -> Date? {
        var parameters: [String: String] = [:]
        if !value.hasSuffix("Z") && value.count == 15 {
            parameters["TZID"] = fallbackTimeZone.identifier
        }
        return ICSDateParser.parse(value, parameters: parameters, fallbackTimeZone: fallbackTimeZone)
    }

    private static func makeEvent(
        record: ICSEventRecord,
        occurrenceStart: Date,
        occurrenceEnd: Date,
        source: EventSourceKind,
        calendarName: String?,
        colorHex: String,
        isRecurring: Bool,
        now: Date
    ) -> CalendarEvent {
        let key = Int64(occurrenceStart.timeIntervalSince1970.rounded())
        let preferredColor = EventColorPalette.normalizedHex(colorHex) ??
            EventColorPalette.color(forCalendar: calendarName ?? record.summary)
        return CalendarEvent(
            id: "\(record.uid)@\(key)",
            uid: record.uid,
            title: record.summary,
            start: occurrenceStart,
            end: max(occurrenceEnd, occurrenceStart.addingTimeInterval(record.isAllDay ? 86_400 : 60)),
            isAllDay: record.isAllDay,
            location: record.location?.nilIfBlank,
            notes: record.description?.nilIfBlank,
            meetingURL: record.url,
            attendees: record.attendees,
            organizer: record.organizer?.nilIfBlank,
            source: source,
            calendarName: calendarName?.nilIfBlank,
            colorHex: EventColorPalette.color(for: preferredColor),
            status: record.status,
            isRecurring: isRecurring
        )
    }

    private static func unfold(_ text: String) -> [String] {
        let normalized = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let rawLines = normalized.components(separatedBy: "\n")
        var lines: [String] = []
        for line in rawLines {
            if let first = line.first, first == " " || first == "\t", !lines.isEmpty {
                lines[lines.count - 1] += String(line.dropFirst())
            } else if !line.isEmpty {
                lines.append(line)
            }
        }
        return lines
    }

    private static func detectCalendarTimeZone(in lines: [String]) -> TimeZone? {
        for line in lines {
            guard let property = parseProperty(line),
                  property.name == "X-WR-TIMEZONE",
                  !property.value.isEmpty else {
                continue
            }
            let resolved = ICSDateParser.resolveTimeZone(property.value, fallback: .current)
            if resolved.identifier != TimeZone.current.identifier || property.value == "UTC" {
                return resolved
            }
        }
        return nil
    }

    private static func parseEventRecords(lines: [String], fallbackTimeZone: TimeZone) -> [ICSEventRecord] {
        var records: [ICSEventRecord] = []
        var inEvent = false
        var properties: [ICSProperty] = []

        for line in lines {
            let upper = line.uppercased()
            if upper == "BEGIN:VEVENT" {
                inEvent = true
                properties = []
                continue
            }
            if upper == "END:VEVENT" {
                if inEvent, let record = makeRecord(properties: properties, fallbackTimeZone: fallbackTimeZone) {
                    records.append(record)
                }
                inEvent = false
                properties = []
                continue
            }
            if inEvent, let property = parseProperty(line) {
                properties.append(property)
            }
        }
        return records
    }

    private static func makeRecord(
        properties: [ICSProperty],
        fallbackTimeZone: TimeZone
    ) -> ICSEventRecord? {
        let startProperty = properties.first { $0.name == "DTSTART" }
        guard let startProperty,
              let start = ICSDateParser.parse(
                startProperty.value,
                parameters: startProperty.parameters,
                fallbackTimeZone: fallbackTimeZone
              ) else {
            return nil
        }

        let timeZone: TimeZone
        if let tzid = startProperty.parameters["TZID"], !tzid.isEmpty {
            timeZone = ICSDateParser.resolveTimeZone(tzid, fallback: fallbackTimeZone)
        } else if startProperty.value.hasSuffix("Z") {
            timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        } else {
            timeZone = fallbackTimeZone
        }
        let isAllDay = startProperty.parameters["VALUE"]?.uppercased() == "DATE" ||
            startProperty.value.count == 8

        let endProperty = properties.first { $0.name == "DTEND" }
        var end = endProperty.flatMap {
            ICSDateParser.parse($0.value, parameters: $0.parameters, fallbackTimeZone: timeZone)
        }
        if end == nil, let durationProperty = properties.first(where: { $0.name == "DURATION" }) {
            end = start.addingTimeInterval(parseDuration(durationProperty.value) ?? 0)
        }
        if end == nil || end == start {
            end = start.addingTimeInterval(isAllDay ? 86_400 : 3_600)
        }

        let summary = (decodedText(properties.first(where: { $0.name == "SUMMARY" })?.value) ?? "")
            .nilIfBlank ?? "未命名日程"
        let description = decodedText(properties.first(where: { $0.name == "DESCRIPTION" })?.value)
            .map(stripHTML)
        let location = decodedText(properties.first(where: { $0.name == "LOCATION" })?.value)
        let rawURL = properties.first(where: { $0.name == "URL" })?.value
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let url = rawURL.flatMap { URL(string: $0) }
        let rawStatus = properties.first(where: { $0.name == "STATUS" })?.value.uppercased() ?? "CONFIRMED"
        let status: CalendarEventStatus
        switch rawStatus {
        case "CANCELLED":
            status = .cancelled
        case "TENTATIVE":
            status = .tentative
        default:
            status = .confirmed
        }

        let recurrenceID = properties.first(where: { $0.name == "RECURRENCE-ID" }).flatMap {
            ICSDateParser.parse($0.value, parameters: $0.parameters, fallbackTimeZone: timeZone)
        }
        let excludedDates = properties
            .filter { $0.name == "EXDATE" }
            .flatMap { property -> [Date] in
                property.value.split(separator: ",").compactMap { value in
                    ICSDateParser.parse(
                        String(value),
                        parameters: property.parameters,
                        fallbackTimeZone: timeZone
                    )
                }
            }
        let recurrenceDates = properties
            .filter { $0.name == "RDATE" }
            .flatMap { property -> [Date] in
                property.value.split(separator: ",").compactMap { value in
                    ICSDateParser.parse(
                        String(value),
                        parameters: property.parameters,
                        fallbackTimeZone: timeZone
                    )
                }
            }

        let attendees = properties
            .filter { $0.name == "ATTENDEE" }
            .enumerated()
            .map { index, property -> CalendarAttendee in
                let decodedName = decodedText(property.parameters["CN"])?.nilIfBlank
                let email = property.value
                    .replacingOccurrences(of: "mailto:", with: "", options: [.caseInsensitive])
                    .nilIfBlank
                let name = decodedName ?? email ?? "参与人 \(index + 1)"
                let status = property.parameters["PARTSTAT"]?.lowercased()
                return CalendarAttendee(
                    id: "\(email ?? name)-\(index)",
                    name: name,
                    email: email,
                    status: status
                )
            }

        let organizerProperty = properties.first(where: { $0.name == "ORGANIZER" })
        let organizer = decodedText(organizerProperty?.parameters["CN"]) ??
            organizerProperty?.value
                .replacingOccurrences(of: "mailto:", with: "", options: [.caseInsensitive])

        let rawUID = properties.first(where: { $0.name == "UID" })?.value.nilIfBlank
        let uid = rawUID ?? fallbackUID(summary: summary, start: start)
        let rule = properties.first(where: { $0.name == "RRULE" })?.value.nilIfBlank
        let sequence = Int(properties.first(where: { $0.name == "SEQUENCE" })?.value ?? "") ?? 0

        return ICSEventRecord(
            uid: uid,
            summary: summary,
            description: description,
            location: location,
            url: url,
            status: status,
            start: start,
            end: end ?? start,
            isAllDay: isAllDay,
            recurrenceRule: rule,
            recurrenceID: recurrenceID,
            excludedDates: excludedDates,
            recurrenceDates: recurrenceDates,
            attendees: attendees,
            organizer: organizer,
            timeZone: timeZone,
            sequence: sequence
        )
    }

    static func parseProperty(_ line: String) -> ICSProperty? {
        var inQuotes = false
        var colonIndex: String.Index?
        var index = line.startIndex
        while index < line.endIndex {
            let character = line[index]
            if character == "\"" {
                inQuotes.toggle()
            } else if character == ":", !inQuotes {
                colonIndex = index
                break
            }
            index = line.index(after: index)
        }
        guard let colonIndex else {
            return nil
        }

        let left = String(line[..<colonIndex])
        let value = String(line[line.index(after: colonIndex)...])
        let segments = splitOutsideQuotes(left, separator: ";")
        guard let name = segments.first?.uppercased(), !name.isEmpty else {
            return nil
        }
        var parameters: [String: String] = [:]
        for segment in segments.dropFirst() {
            guard let equals = segment.firstIndex(of: "=") else {
                continue
            }
            let key = String(segment[..<equals]).uppercased()
            let parameterValue = String(segment[segment.index(after: equals)...])
                .trimmingCharacters(in: CharacterSet(charactersIn: "\""))
            parameters[key] = parameterValue
        }
        return ICSProperty(name: name, parameters: parameters, value: value)
    }

    private static func splitOutsideQuotes(_ value: String, separator: Character) -> [String] {
        var result: [String] = []
        var current = ""
        var inQuotes = false
        for character in value {
            if character == "\"" {
                inQuotes.toggle()
                current.append(character)
            } else if character == separator, !inQuotes {
                result.append(current)
                current = ""
            } else {
                current.append(character)
            }
        }
        result.append(current)
        return result
    }

    private static func decodedText(_ value: String?) -> String? {
        guard let value else {
            return nil
        }
        return value
            .replacingOccurrences(of: "\\N", with: "\n")
            .replacingOccurrences(of: "\\n", with: "\n")
            .replacingOccurrences(of: "\\,", with: ",")
            .replacingOccurrences(of: "\\;", with: ";")
            .replacingOccurrences(of: "\\\\", with: "\\")
    }

    private static func stripHTML(_ value: String) -> String {
        guard value.contains("<") else {
            return value.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let withoutTags = value.replacingOccurrences(
            of: "<[^>]+>",
            with: " ",
            options: .regularExpression
        )
        return withoutTags
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func parseDuration(_ value: String) -> TimeInterval? {
        let upper = value.uppercased()
        guard upper.hasPrefix("P") else {
            return nil
        }
        let isDatePart = upper.contains("T") ? String(upper[..<upper.firstIndex(of: "T")!]) :
            upper
        let timePart: String
        if let tIndex = upper.firstIndex(of: "T") {
            timePart = String(upper[upper.index(after: tIndex)...])
        } else {
            timePart = ""
        }

        var total: TimeInterval = 0
        if let weeks = number(in: isDatePart, before: "W") {
            total += weeks * 7 * 86_400
        }
        if let days = number(in: isDatePart, before: "D") {
            total += days * 86_400
        }
        if let hours = number(in: timePart, before: "H") {
            total += hours * 3_600
        }
        if let minutes = number(in: timePart, before: "M") {
            total += minutes * 60
        }
        if let seconds = number(in: timePart, before: "S") {
            total += seconds
        }
        return total > 0 ? total : nil
    }

    private static func number(in value: String, before suffix: Character) -> Double? {
        guard let suffixIndex = value.firstIndex(of: suffix) else {
            return nil
        }
        let prefix = value[..<suffixIndex]
        var digits = ""
        for character in prefix.reversed() {
            if character.isNumber || character == "." {
                digits.insert(character, at: digits.startIndex)
            } else {
                break
            }
        }
        return Double(digits)
    }

    private static func fallbackUID(summary: String, start: Date) -> String {
        let scalarTotal = summary.unicodeScalars.reduce(UInt64(0)) {
            ($0 &* 31) &+ UInt64($1.value)
        }
        return String(
            format: "ics-%lld-%llu",
            Int64(start.timeIntervalSince1970.rounded()),
            scalarTotal
        )
    }

    private static func timestampKey(_ date: Date) -> Int64 {
        Int64(date.timeIntervalSince1970.rounded())
    }

    private static func containsDate(_ dates: [Date], matching date: Date) -> Bool {
        let key = timestampKey(date)
        return dates.contains { timestampKey($0) == key }
    }
}

private extension String {
    var nilIfBlank: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
