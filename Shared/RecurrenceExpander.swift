import Foundation

enum RecurrenceExpander {
    private enum Frequency: String {
        case daily = "DAILY"
        case weekly = "WEEKLY"
        case monthly = "MONTHLY"
        case yearly = "YEARLY"
    }

    private struct Rule {
        let frequency: Frequency
        let interval: Int
        let count: Int?
        let until: Date?
        let byDay: [WeekdayRule]
        let byMonthDay: [Int]
        let byMonth: [Int]
        let bySetPosition: [Int]
        let weekStart: Int
    }

    private struct WeekdayRule {
        let ordinal: Int?
        let weekday: Int
    }

    static func occurrences(
        for record: ICSEventRecord,
        through rangeEnd: Date,
        maximumOccurrences: Int = 2_000
    ) -> [Date] {
        guard let ruleString = record.recurrenceRule,
              let rule = parseRule(ruleString, timeZone: record.timeZone) else {
            return [record.start]
        }

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = record.timeZone
        calendar.firstWeekday = rule.weekStart
        calendar.minimumDaysInFirstWeek = 1

        let effectiveEnd = min(rule.until ?? .distantFuture, rangeEnd)
        guard effectiveEnd >= record.start else {
            return []
        }

        var results: [Date] = []
        var seen = Set<Int64>()
        var period = 0
        let maximumPeriods = 20_000

        func register(_ date: Date) -> Bool {
            guard date >= record.start, date <= effectiveEnd else {
                return false
            }
            let key = Int64(date.timeIntervalSince1970.rounded())
            if seen.insert(key).inserted {
                results.append(date)
                if let count = rule.count, results.count >= count {
                    return true
                }
                if results.count >= maximumOccurrences {
                    return true
                }
            }
            return false
        }

        while period < maximumPeriods {
            var candidates: [Date] = []

            switch rule.frequency {
            case .daily:
                guard let base = calendar.date(
                    byAdding: .day,
                    value: period * rule.interval,
                    to: record.start
                ) else {
                    period += 1
                    continue
                }
                if !rule.byMonth.isEmpty,
                   !rule.byMonth.contains(calendar.component(.month, from: base)) {
                    period += 1
                    continue
                }
                if !rule.byDay.isEmpty,
                   !rule.byDay.contains(where: { $0.weekday == calendar.component(.weekday, from: base) }) {
                    period += 1
                    continue
                }
                candidates = [base]

            case .weekly:
                let firstWeekStart = calendar.startOfWeek(for: record.start)
                guard let weekStart = calendar.date(
                    byAdding: .day,
                    value: period * rule.interval * 7,
                    to: firstWeekStart
                ) else {
                    period += 1
                    continue
                }
                let days = rule.byDay.isEmpty
                    ? [WeekdayRule(ordinal: nil, weekday: calendar.component(.weekday, from: record.start))]
                    : rule.byDay
                let uniqueWeekdays = Set(days.map(\.weekday))
                for weekday in uniqueWeekdays {
                    let offset = (weekday - calendar.firstWeekday + 7) % 7
                    if let day = calendar.date(byAdding: .day, value: offset, to: weekStart),
                       let candidate = dateByApplyingTime(of: record.start, to: day, calendar: calendar) {
                        candidates.append(candidate)
                    }
                }
                candidates.sort()

            case .monthly:
                guard let monthStart = calendar.date(
                    byAdding: .month,
                    value: period * rule.interval,
                    to: calendar.startOfMonth(for: record.start)
                ) else {
                    period += 1
                    continue
                }
                if !rule.byMonth.isEmpty,
                   !rule.byMonth.contains(calendar.component(.month, from: monthStart)) {
                    period += 1
                    continue
                }
                candidates = monthCandidates(
                    monthStart: monthStart,
                    record: record,
                    rule: rule,
                    calendar: calendar
                )

            case .yearly:
                guard let yearStart = calendar.date(
                    byAdding: .year,
                    value: period * rule.interval,
                    to: calendar.startOfMonth(for: record.start)
                ) else {
                    period += 1
                    continue
                }
                let months = rule.byMonth.isEmpty
                    ? [calendar.component(.month, from: record.start)]
                    : rule.byMonth
                for month in months {
                    var components = calendar.dateComponents([.year], from: yearStart)
                    components.month = month
                    components.day = 1
                    if let monthStart = calendar.date(from: components) {
                        candidates.append(
                            contentsOf: monthCandidates(
                                monthStart: monthStart,
                                record: record,
                                rule: rule,
                                calendar: calendar
                            )
                        )
                    }
                }
                candidates.sort()
            }

            if !rule.bySetPosition.isEmpty, !candidates.isEmpty {
                candidates = candidates.enumerated().compactMap { index, date in
                    let oneBased = index + 1
                    let fromEnd = candidates.count - index
                    let selected = rule.bySetPosition.contains { position in
                        position > 0 ? position == oneBased : abs(position) == fromEnd
                    }
                    return selected ? date : nil
                }
            }

            for candidate in candidates.sorted() {
                if candidate > effectiveEnd {
                    return results.sorted()
                }
                if register(candidate) {
                    return results.sorted()
                }
            }

            if let first = candidates.first, first > effectiveEnd {
                break
            }
            period += 1
        }

        return results.sorted()
    }

    private static func monthCandidates(
        monthStart: Date,
        record: ICSEventRecord,
        rule: Rule,
        calendar: Calendar
    ) -> [Date] {
        let dayRange = calendar.range(of: .day, in: .month, for: monthStart) ?? 1..<32
        let daysInMonth = dayRange.count
        var byDaySet: Set<Int>?
        var byMonthDaySet: Set<Int>?

        if !rule.byDay.isEmpty {
            var matches = Set<Int>()
            for item in rule.byDay {
                let allMatches = (1...daysInMonth).filter { day in
                    guard let date = calendar.date(byAdding: .day, value: day - 1, to: monthStart) else {
                        return false
                    }
                    return calendar.component(.weekday, from: date) == item.weekday
                }
                if let ordinal = item.ordinal {
                    if ordinal > 0, ordinal <= allMatches.count {
                        matches.insert(allMatches[ordinal - 1])
                    } else if ordinal < 0, abs(ordinal) <= allMatches.count {
                        matches.insert(allMatches[allMatches.count + ordinal])
                    }
                } else {
                    matches.formUnion(allMatches)
                }
            }
            byDaySet = matches
        }

        if !rule.byMonthDay.isEmpty {
            var matches = Set<Int>()
            for value in rule.byMonthDay {
                let resolved = value > 0 ? value : daysInMonth + value + 1
                if (1...daysInMonth).contains(resolved) {
                    matches.insert(resolved)
                }
            }
            byMonthDaySet = matches
        }

        let days: Set<Int>
        switch (byDaySet, byMonthDaySet) {
        case let (byDay?, byMonthDay?):
            days = byDay.intersection(byMonthDay)
        case let (byDay?, nil):
            days = byDay
        case let (nil, byMonthDay?):
            days = byMonthDay
        case (nil, nil):
            let startDay = calendar.component(.day, from: record.start)
            days = startDay <= daysInMonth ? [startDay] : []
        }

        return days.sorted().compactMap { day in
            guard let dayStart = calendar.date(byAdding: .day, value: day - 1, to: monthStart) else {
                return nil
            }
            return dateByApplyingTime(of: record.start, to: dayStart, calendar: calendar)
        }
    }

    private static func dateByApplyingTime(
        of source: Date,
        to day: Date,
        calendar: Calendar
    ) -> Date? {
        let time = calendar.dateComponents([.hour, .minute, .second], from: source)
        var dayComponents = calendar.dateComponents([.year, .month, .day], from: day)
        dayComponents.hour = time.hour
        dayComponents.minute = time.minute
        dayComponents.second = time.second
        return calendar.date(from: dayComponents)
    }

    private static func parseRule(_ source: String, timeZone: TimeZone) -> Rule? {
        var values: [String: String] = [:]
        for segment in source.split(separator: ";") {
            let pieces = segment.split(separator: "=", maxSplits: 1).map(String.init)
            guard pieces.count == 2 else {
                continue
            }
            values[pieces[0].uppercased()] = pieces[1].uppercased()
        }
        guard let rawFrequency = values["FREQ"],
              let frequency = Frequency(rawValue: rawFrequency) else {
            return nil
        }

        let interval = max(1, Int(values["INTERVAL"] ?? "1") ?? 1)
        let count = values["COUNT"].flatMap(Int.init)
        let until = values["UNTIL"].flatMap {
            ICSParser.parseDateValue($0, fallbackTimeZone: timeZone)
        }
        let byDay = (values["BYDAY"] ?? "")
            .split(separator: ",")
            .compactMap(parseWeekday)
        let byMonthDay = (values["BYMONTHDAY"] ?? "")
            .split(separator: ",")
            .compactMap { Int($0) }
        let byMonth = (values["BYMONTH"] ?? "")
            .split(separator: ",")
            .compactMap { Int($0) }
            .filter { (1...12).contains($0) }
        let bySetPosition = (values["BYSETPOS"] ?? "")
            .split(separator: ",")
            .compactMap { Int($0) }
            .filter { $0 != 0 }
        let weekStart = calendarWeekday(values["WKST"] ?? "MO")

        return Rule(
            frequency: frequency,
            interval: interval,
            count: count,
            until: until,
            byDay: byDay,
            byMonthDay: byMonthDay,
            byMonth: byMonth,
            bySetPosition: bySetPosition,
            weekStart: weekStart
        )
    }

    private static func parseWeekday(_ source: Substring) -> WeekdayRule? {
        let value = String(source).uppercased()
        guard value.count >= 2 else {
            return nil
        }
        let suffix = String(value.suffix(2))
        let weekday = calendarWeekday(suffix)
        guard weekday != 0 else {
            return nil
        }
        let prefix = String(value.dropLast(2))
        return WeekdayRule(ordinal: prefix.isEmpty ? nil : Int(prefix), weekday: weekday)
    }

    private static func calendarWeekday(_ code: String) -> Int {
        switch code.uppercased() {
        case "SU":
            return 1
        case "MO":
            return 2
        case "TU":
            return 3
        case "WE":
            return 4
        case "TH":
            return 5
        case "FR":
            return 6
        case "SA":
            return 7
        default:
            return 0
        }
    }
}
