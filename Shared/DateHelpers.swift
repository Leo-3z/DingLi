import Foundation

extension Calendar {
    static func dingLi(firstWeekday: Int, timeZone: TimeZone = .current) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "zh_CN")
        calendar.timeZone = timeZone
        calendar.firstWeekday = firstWeekday
        calendar.minimumDaysInFirstWeek = 1
        return calendar
    }

    func startOfWeek(for date: Date) -> Date {
        let day = startOfDay(for: date)
        let weekday = component(.weekday, from: day)
        let offset = (weekday - firstWeekday + 7) % 7
        return self.date(byAdding: .day, value: -offset, to: day) ?? day
    }

    func weekDays(containing date: Date) -> [Date] {
        let start = startOfWeek(for: date)
        return (0..<7).compactMap { self.date(byAdding: .day, value: $0, to: start) }
    }

    func monthGrid(containing date: Date) -> [Date] {
        let monthStart = startOfMonth(for: date)
        let gridStart = startOfWeek(for: monthStart)
        return (0..<42).compactMap { self.date(byAdding: .day, value: $0, to: gridStart) }
    }

    func startOfMonth(for date: Date) -> Date {
        let components = dateComponents([.year, .month], from: date)
        return self.date(from: components) ?? startOfDay(for: date)
    }

    func addingMonths(_ value: Int, to date: Date) -> Date {
        self.date(byAdding: .month, value: value, to: startOfMonth(for: date)) ?? date
    }

    func isSameDay(_ lhs: Date, _ rhs: Date) -> Bool {
        isDate(lhs, inSameDayAs: rhs)
    }
}

extension Date {
    func roundedToMinute(calendar: Calendar = .current) -> Date {
        let components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: self)
        return calendar.date(from: components) ?? self
    }
}

enum DingLiDateFormatter {
    private static let locale = Locale(identifier: "zh_CN")

    static func time(_ date: Date, calendar: Calendar = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }

    static func monthDay(_ date: Date, calendar: Calendar = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "M月d日"
        return formatter.string(from: date)
    }

    static func weekday(_ date: Date, calendar: Calendar = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "EEEE"
        return formatter.string(from: date)
    }

    static func shortWeekday(_ date: Date, calendar: Calendar = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "EEE"
        return formatter.string(from: date)
    }

    static func longDate(_ date: Date, calendar: Calendar = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyy · M月d日 EEEE"
        return formatter.string(from: date)
    }

    static func eventRange(start: Date, end: Date, isAllDay: Bool, calendar: Calendar = .current) -> String {
        if isAllDay {
            let startText = monthDay(start, calendar: calendar)
            let inclusiveEnd = calendar.date(byAdding: .day, value: -1, to: end) ?? end
            if calendar.isSameDay(start, inclusiveEnd) {
                return "\(startText) · 全天"
            }
            return "\(startText) - \(monthDay(inclusiveEnd, calendar: calendar)) · 全天"
        }

        let startTime = time(start, calendar: calendar)
        let endTime = time(end, calendar: calendar)
        if calendar.isSameDay(start, end) {
            return "\(monthDay(start, calendar: calendar)) \(startTime) - \(endTime)"
        }
        return "\(monthDay(start, calendar: calendar)) \(startTime) - \(monthDay(end, calendar: calendar)) \(endTime)"
    }

    static func duration(_ interval: TimeInterval) -> String {
        let minutes = max(0, Int(interval / 60))
        if minutes < 60 {
            return "\(minutes) 分钟"
        }
        let hours = minutes / 60
        let remainder = minutes % 60
        return remainder == 0 ? "\(hours) 小时" : "\(hours) 小时 \(remainder) 分钟"
    }
}
