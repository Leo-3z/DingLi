import Foundation

enum ShiftOCRParser {
    private struct ParsedRanges {
        var segments: [AttendanceShiftSegment]
        var rests: [AttendanceRestPeriod]
    }

    private struct MutableShift {
        var date: Date
        var name: String
        var segments: [AttendanceShiftSegment]
        var rests: [AttendanceRestPeriod]
        var isRestDay: Bool
    }

    static func parse(
        lines: [String],
        referenceDate: Date = Date(),
        calendar: Calendar = .dingLi(firstWeekday: 2),
        syncedAt: Date = Date()
    ) -> [AttendanceShift] {
        let cleanedLines = lines
            .map { $0.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression) }
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        var currentDate: Date?
        var pendingName: String?
        var mutableShifts: [MutableShift] = []
        var segmentSequence = 0

        for line in cleanedLines {
            let lineDates = extractDates(
                from: line,
                referenceDate: referenceDate,
                calendar: calendar
            )
            if let firstDate = lineDates.first {
                currentDate = firstDate
            }

            let parsedRanges = extractRanges(from: line, sequence: &segmentSequence)
            var detectedName = extractShiftName(from: line)
            let hasClock = !parsedRanges.segments.isEmpty || !parsedRanges.rests.isEmpty
            if detectedName == "休息", hasClock {
                detectedName = nil
            }
            let explicitRest = line.contains("排休") || line.contains("调休") ||
                (line.contains("休") && !hasClock)

            if lineDates.isEmpty,
               !hasClock,
               detectedName == nil,
               looksLikeCustomShiftName(line) {
                pendingName = line
                continue
            }

            let hasContent = hasClock || detectedName != nil || explicitRest
            guard hasContent else {
                continue
            }

            let date = lineDates.first ?? currentDate ?? calendar.startOfDay(for: referenceDate)
            let resolvedName: String
            if let detectedName {
                resolvedName = detectedName
                pendingName = nil
            } else if explicitRest {
                resolvedName = line.contains("排休") ? "排休" : "休息"
                pendingName = nil
            } else {
                resolvedName = pendingName ?? "班次"
                pendingName = nil
            }

            let targetIndex = mutableShifts.firstIndex {
                calendar.isSameDay($0.date, date)
            }
            if let targetIndex {
                if isGenericName(mutableShifts[targetIndex].name), !isGenericName(resolvedName) {
                    mutableShifts[targetIndex].name = resolvedName
                }
                mutableShifts[targetIndex].segments.append(contentsOf: parsedRanges.segments)
                mutableShifts[targetIndex].rests.append(contentsOf: parsedRanges.rests)
                if explicitRest && parsedRanges.segments.isEmpty {
                    mutableShifts[targetIndex].isRestDay = true
                } else if !parsedRanges.segments.isEmpty {
                    mutableShifts[targetIndex].isRestDay = false
                }
            } else {
                mutableShifts.append(
                    MutableShift(
                        date: calendar.startOfDay(for: date),
                        name: resolvedName,
                        segments: parsedRanges.segments,
                        rests: parsedRanges.rests,
                        isRestDay: explicitRest && parsedRanges.segments.isEmpty
                    )
                )
            }
        }

        return mutableShifts
            .sorted { $0.date < $1.date }
            .enumerated()
            .map { index, item in
                let key = dateKey(item.date, calendar: calendar)
                let name = item.isRestDay && isGenericName(item.name) ? "排休" : item.name
                return AttendanceShift(
                    id: "ocr-\(key)-\(index)-\(name)",
                    date: item.date,
                    name: name,
                    shiftID: nil,
                    segments: item.isRestDay ? [] : item.segments,
                    rests: item.isRestDay ? [] : item.rests,
                    workMinutes: item.isRestDay
                        ? nil
                        : item.segments.compactMap(\.durationMinutes).reduce(0, +).nonZero,
                    isRestDay: item.isRestDay,
                    sourceLabel: "图片识别",
                    syncedAt: syncedAt
                )
            }
    }

    private static func extractDates(
        from line: String,
        referenceDate: Date,
        calendar: Calendar
    ) -> [Date] {
        let referenceComponents = calendar.dateComponents([.year, .month], from: referenceDate)
        let referenceYear = referenceComponents.year ?? 2026
        let referenceMonth = referenceComponents.month ?? 1
        var results: [Date] = []

        let patterns: [(pattern: String, kind: Int)] = [
            (#"(\d{4})\s*[年./-]\s*(\d{1,2})\s*[月./-]\s*(\d{1,2})\s*日?"#, 0),
            (#"(\d{1,2})\s*月\s*(\d{1,2})\s*日"#, 1),
            (#"(?<!\d)(\d{1,2})\s*/\s*(\d{1,2})(?!\d)"#, 1),
            (#"(?:周[一二三四五六日天]\s*)?(\d{1,2})\s*日"#, 2)
        ]

        for item in patterns {
            guard let regex = try? NSRegularExpression(pattern: item.pattern) else {
                continue
            }
            let nsRange = NSRange(line.startIndex..., in: line)
            for match in regex.matches(in: line, range: nsRange) {
                func group(_ index: Int) -> String? {
                    guard index < match.numberOfRanges,
                          let range = Range(match.range(at: index), in: line) else {
                        return nil
                    }
                    return String(line[range])
                }

                let year: Int
                let month: Int
                let day: Int
                switch item.kind {
                case 0:
                    guard let y = group(1).flatMap(Int.init),
                          let m = group(2).flatMap(Int.init),
                          let d = group(3).flatMap(Int.init) else {
                        continue
                    }
                    year = y
                    month = m
                    day = d
                case 1:
                    guard let m = group(1).flatMap(Int.init),
                          let d = group(2).flatMap(Int.init) else {
                        continue
                    }
                    year = m <= referenceMonth - 7 ? referenceYear + 1 : referenceYear
                    month = m
                    day = d
                default:
                    guard let d = group(1).flatMap(Int.init) else {
                        continue
                    }
                    year = referenceYear
                    month = referenceMonth
                    day = d
                }

                var components = DateComponents()
                components.calendar = calendar
                components.timeZone = calendar.timeZone
                components.year = year
                components.month = month
                components.day = day
                if let date = calendar.date(from: components) {
                    let dayStart = calendar.startOfDay(for: date)
                    if !results.contains(where: { calendar.isSameDay($0, dayStart) }) {
                        results.append(dayStart)
                    }
                }
            }
            if !results.isEmpty {
                break
            }
        }
        return results
    }

    private static func extractRanges(
        from line: String,
        sequence: inout Int
    ) -> ParsedRanges {
        let restMarker = firstRestMarker(in: line)
        let segmentText: String
        let restText: String
        if let restMarker {
            segmentText = String(line[..<restMarker.lowerBound])
            restText = String(line[restMarker.lowerBound...])
        } else {
            segmentText = line
            restText = ""
        }

        var segments = rangedTimes(in: segmentText, sequence: &sequence, prefix: "ocr-seg")
        let rests: [AttendanceRestPeriod] = rangedTimes(
            in: restText,
            sequence: &sequence,
            prefix: "ocr-rest"
        ).map {
            AttendanceRestPeriod(id: $0.id, start: $0.start, end: $0.end)
        }

        if segments.isEmpty && !rests.isEmpty {
            // A standalone "午休 12:00-13:30" line belongs to the current shift.
            return ParsedRanges(segments: [], rests: rests)
        }
        if segments.isEmpty, restMarker == nil {
            segments = rangedTimes(in: line, sequence: &sequence, prefix: "ocr-seg")
        }
        return ParsedRanges(segments: segments, rests: rests)
    }

    private static func rangedTimes(
        in text: String,
        sequence: inout Int,
        prefix: String
    ) -> [AttendanceShiftSegment] {
        guard !text.isEmpty else {
            return []
        }
        var result: [AttendanceShiftSegment] = []
        let rangePattern = #"(次日\s*)?(\d{1,2})\s*[:：]\s*(\d{2})\s*(?:-|–|—|~|～|至|到)\s*(次日\s*)?(\d{1,2})\s*[:：]\s*(\d{2})"#
        if let regex = try? NSRegularExpression(pattern: rangePattern) {
            let nsRange = NSRange(text.startIndex..., in: text)
            for match in regex.matches(in: text, range: nsRange) {
                func group(_ index: Int) -> String? {
                    guard index < match.numberOfRanges,
                          let range = Range(match.range(at: index), in: text) else {
                        return nil
                    }
                    return String(text[range])
                }
                guard let startHour = group(2).flatMap(Int.init),
                      let startMinute = group(3).flatMap(Int.init),
                      let endHour = group(5).flatMap(Int.init),
                      let endMinute = group(6).flatMap(Int.init) else {
                    continue
                }
                let startOffset = group(1) == nil ? 0 : 1
                var endOffset = group(4) == nil ? 0 : 1
                let start = ShiftTime(hour: startHour, minute: startMinute, dayOffset: startOffset)
                var end = ShiftTime(hour: endHour, minute: endMinute, dayOffset: endOffset)
                if end.minutesFromDayStart <= start.minutesFromDayStart {
                    endOffset += 1
                    end = ShiftTime(hour: endHour, minute: endMinute, dayOffset: endOffset)
                }
                sequence += 1
                result.append(
                    AttendanceShiftSegment(
                        id: "\(prefix)-\(sequence)",
                        start: start,
                        end: end
                    )
                )
            }
        }
        if !result.isEmpty {
            return result
        }

        let singlePattern = #"(次日\s*)?(\d{1,2})\s*[:：]\s*(\d{2})"#
        guard let regex = try? NSRegularExpression(pattern: singlePattern) else {
            return []
        }
        let nsRange = NSRange(text.startIndex..., in: text)
        let times: [ShiftTime] = regex.matches(in: text, range: nsRange).compactMap { match in
            func group(_ index: Int) -> String? {
                guard index < match.numberOfRanges,
                      let range = Range(match.range(at: index), in: text) else {
                    return nil
                }
                return String(text[range])
            }
            guard let hour = group(2).flatMap(Int.init),
                  let minute = group(3).flatMap(Int.init) else {
                return nil
            }
            return ShiftTime(
                hour: hour,
                minute: minute,
                dayOffset: group(1) == nil ? 0 : 1
            )
        }
        guard !times.isEmpty else {
            return []
        }
        var index = 0
        while index < times.count {
            let start = times[index]
            let end: ShiftTime?
            if index + 1 < times.count {
                var candidate = times[index + 1]
                if candidate.minutesFromDayStart <= start.minutesFromDayStart {
                    candidate = ShiftTime(
                        hour: candidate.hour,
                        minute: candidate.minute,
                        dayOffset: candidate.dayOffset + 1
                    )
                }
                end = candidate
            } else {
                end = nil
            }
            sequence += 1
            result.append(
                AttendanceShiftSegment(
                    id: "\(prefix)-\(sequence)",
                    start: start,
                    end: end
                )
            )
            index += 2
        }
        return result
    }

    private static func extractShiftName(from line: String) -> String? {
        let pattern = #"(行政班|早班|晚班|夜班|中班|白班|排休|休息|调休|年假|事假|病假|婚假|产假|陪产假|丧假|出差|外勤|请假|旷工|[A-Za-z]\s*班)"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return nil
        }
        let nsRange = NSRange(line.startIndex..., in: line)
        guard let match = regex.firstMatch(in: line, range: nsRange),
              let range = Range(match.range, in: line) else {
            return nil
        }
        return String(line[range]).replacingOccurrences(of: " ", with: "")
    }

    private static func firstRestMarker(in line: String) -> Range<String.Index>? {
        let markers = ["午休", "休息", "用餐", "休憩"]
        return markers
            .compactMap { line.range(of: $0) }
            .min { $0.lowerBound < $1.lowerBound }
    }

    private static func looksLikeCustomShiftName(_ line: String) -> Bool {
        let value = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard value.count >= 2, value.count <= 8 else {
            return false
        }
        let excluded = ["日期", "班次", "时间", "排班", "考勤", "本周", "日历", "周一", "周二", "周三", "周四", "周五", "周六", "周日"]
        if excluded.contains(where: { value.contains($0) }) {
            return false
        }
        return value.range(of: #"[\p{Han}A-Za-z]"#, options: .regularExpression) != nil
    }

    private static func isGenericName(_ name: String) -> Bool {
        name == "班次" || name == "排班" || name.isEmpty
    }

    private static func dateKey(_ date: Date, calendar: Calendar) -> String {
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        return String(
            format: "%04d%02d%02d",
            components.year ?? 0,
            components.month ?? 0,
            components.day ?? 0
        )
    }
}

private extension Int {
    var nonZero: Int? {
        self > 0 ? self : nil
    }
}
