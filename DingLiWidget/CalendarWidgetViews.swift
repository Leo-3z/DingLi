import SwiftUI
import WidgetKit

private extension Color {
    init(hex: String) {
        var value = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.hasPrefix("#") {
            value.removeFirst()
        }
        if value.count == 8 {
            value = String(value.suffix(6))
        }
        guard value.count == 6, let number = Int(value, radix: 16) else {
            self = Color(red: 0.14, green: 0.48, blue: 0.39)
            return
        }
        self = Color(
            .sRGB,
            red: Double((number >> 16) & 0xFF) / 255,
            green: Double((number >> 8) & 0xFF) / 255,
            blue: Double(number & 0xFF) / 255,
            opacity: 1
        )
    }
}

private enum WidgetTheme {
    static var activeTheme: AppThemeKind {
        SharedStore.shared.loadSettings().theme
    }
    static var primary: Color {
        Color(hex: activeTheme.primaryHex)
    }
    static var accent: Color {
        Color(hex: activeTheme.contactAccentHex)
    }
    static let background = Color(uiColor: .secondarySystemGroupedBackground)
    static let raised = Color(uiColor: .tertiarySystemGroupedBackground)
    static let textPrimary = Color(uiColor: .label)
    static let textSecondary = Color(uiColor: .secondaryLabel)
    static let separator = Color(uiColor: .separator)
}

struct CalendarWidgetEntryView: View {
    @Environment(\.widgetFamily) private var family
    let entry: CalendarWidgetEntry

    var body: some View {
        Group {
            switch family {
            case .systemSmall:
                SmallCalendarWidgetView(entry: entry)
            case .systemMedium:
                MediumCalendarWidgetView(entry: entry)
            case .systemLarge:
                LargeCalendarWidgetView(entry: entry)
            case .accessoryInline:
                InlineCalendarWidgetView(entry: entry)
            case .accessoryRectangular:
                RectangularCalendarWidgetView(entry: entry)
            case .accessoryCircular:
                CircularCalendarWidgetView(entry: entry)
            default:
                SmallCalendarWidgetView(entry: entry)
            }
        }
        .containerBackground(for: .widget) {
            if isAccessory {
                Color.clear
            } else {
                WidgetSurfaceBackground()
            }
        }
        .widgetURL(widgetURL)
    }

    private var isAccessory: Bool {
        family == .accessoryInline || family == .accessoryRectangular || family == .accessoryCircular
    }

    private var widgetURL: URL? {
        if let event = entry.focusEvent {
            return eventDeepLink(event.id)
        }
        return URL(string: "dingli://today")
    }
}

private struct WidgetSurfaceBackground: View {
    var body: some View {
        ZStack(alignment: .top) {
            WidgetTheme.background
            Rectangle()
                .fill(WidgetTheme.primary)
                .frame(height: 3)
        }
    }
}

private struct WidgetShiftBadge: View {
    let shift: AttendanceShift
    var height: CGFloat = 17

    var body: some View {
        Text(shift.shortLabel)
            .font(.system(size: max(8, height - 7), weight: .bold, design: .rounded))
            .foregroundStyle(Color(hex: shift.badgeColorHex))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, 4)
            .frame(minWidth: height + 3, maxWidth: 30, minHeight: height, maxHeight: height)
            .background(Color(hex: shift.badgeColorHex).opacity(0.13))
            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
    }
}

private struct SmallCalendarWidgetView: View {
    let entry: CalendarWidgetEntry

    private var upcomingShifts: [AttendanceShift] {
        entry.upcomingShifts(limit: 2)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: upcomingShifts.isEmpty ? 8 : 6) {
            header

            if !entry.hasSyncedSnapshot {
                setupPrompt
            } else if !upcomingShifts.isEmpty {
                shiftScheduleContent
            } else if let event = entry.focusEvent {
                focusContent(event)
            } else {
                emptyContent
            }

            Spacer(minLength: 0)

            footer
        }
        .padding(13)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(DingLiDateFormatter.shortWeekday(entry.date, calendar: entry.calendar))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(WidgetTheme.textSecondary)
                Text(DingLiDateFormatter.monthDay(entry.date, calendar: entry.calendar))
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(WidgetTheme.textPrimary)
            }
            Spacer(minLength: 4)
            Text("\(entry.calendar.component(.day, from: entry.date))")
                .font(.system(size: 25, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .monospacedDigit()
                .frame(width: 42, height: 42)
                .background(WidgetTheme.primary)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
    }

    private var setupPrompt: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("打开钉历完成同步")
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(WidgetTheme.textPrimary)
                .lineLimit(2)
            Text("连接钉钉日历后，日程会自动出现在这里。")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(WidgetTheme.textSecondary)
                .lineLimit(2)
        }
    }

    private func focusContent(_ event: CalendarEvent) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(focusLabel(for: event))
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(focusTint(for: event))
                .lineLimit(1)
            Text(event.title)
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(WidgetTheme.textPrimary)
                .lineLimit(2)
                .minimumScaleFactor(0.82)
            Text(eventTime(event))
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundStyle(WidgetTheme.textSecondary)
                .lineLimit(1)
                .monospacedDigit()
        }
    }

    private var shiftScheduleContent: some View {
        VStack(spacing: 5) {
            ForEach(upcomingShifts) { shift in
                shiftRow(shift)
            }
        }
    }

    private func shiftRow(_ shift: AttendanceShift) -> some View {
        let tint = Color(hex: shift.badgeColorHex)
        return HStack(spacing: 7) {
            VStack(spacing: 2) {
                Text(shiftDayLabel(shift))
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(tint)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                WidgetShiftBadge(shift: shift, height: 20)
            }
            .frame(width: 28)

            VStack(alignment: .leading, spacing: 1) {
                Text(shift.name)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(WidgetTheme.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text(shift.timeSummary)
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(WidgetTheme.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.62)
            }

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, minHeight: 31, maxHeight: 31, alignment: .leading)
    }

    private func shiftDayLabel(_ shift: AttendanceShift) -> String {
        let calendar = entry.calendar
        let from = calendar.startOfDay(for: entry.date)
        let to = calendar.startOfDay(for: shift.date)
        let days = calendar.dateComponents([.day], from: from, to: to).day ?? 0
        switch days {
        case 0:
            return "今天"
        case 1:
            return "明天"
        case 2:
            return "后天"
        default:
            return DingLiDateFormatter.shortWeekday(shift.date, calendar: calendar)
        }
    }

    private var emptyContent: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("今天没有日程")
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(WidgetTheme.textPrimary)
            if let next = entry.nextEventAfterToday {
                Text("下一项 · \(DingLiDateFormatter.monthDay(next.start, calendar: entry.calendar)) \(next.isAllDay ? "全天" : DingLiDateFormatter.time(next.start, calendar: entry.calendar))")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(WidgetTheme.primary)
                    .lineLimit(1)
                Text(next.title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(WidgetTheme.textSecondary)
                    .lineLimit(1)
            } else {
                Text("接下来几天也很清闲")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(WidgetTheme.textSecondary)
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(footerTint)
                .frame(width: 5, height: 5)
            Text(footerText)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(WidgetTheme.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
    }

    private var footerTint: Color {
        if entry.snapshot.lastError != nil {
            return WidgetTheme.accent
        }
        if let shift = upcomingShifts.first ?? entry.todayShift {
            return Color(hex: shift.badgeColorHex)
        }
        return WidgetTheme.primary
    }

    private var footerText: String {
        if !entry.hasSyncedSnapshot {
            return "尚未同步"
        }
        if entry.snapshot.lastError != nil {
            return "同步失败 · 保留上次结果"
        }
        if !upcomingShifts.isEmpty {
            if let event = entry.focusEvent {
                let time = event.isAllDay
                    ? "全天"
                    : DingLiDateFormatter.time(event.start, calendar: entry.calendar)
                return "下一项 \(time) · \(event.title)"
            }
            return "钉钉考勤 · 最近 \(upcomingShifts.count) 天班次"
        }
        let count = entry.todayEvents.count
        return count == 0 ? entry.snapshot.sourceLabel : "今天 \(count) 项 · \(entry.snapshot.sourceLabel)"
    }
}

private struct MediumCalendarWidgetView: View {
    let entry: CalendarWidgetEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("\(DingLiDateFormatter.monthDay(entry.date, calendar: entry.calendar)) · \(DingLiDateFormatter.shortWeekday(entry.date, calendar: entry.calendar))")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(WidgetTheme.textPrimary)
                Spacer()
                Text(statusText)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(headerStatusColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }

            if !entry.hasSyncedSnapshot {
                mediumPrompt
            } else if entry.todayEvents.isEmpty {
                mediumEmpty
            } else {
                HStack(alignment: .top, spacing: 12) {
                    focusColumn
                        .frame(maxWidth: .infinity, alignment: .leading)

                    Rectangle()
                        .fill(WidgetTheme.separator.opacity(0.45))
                        .frame(width: 0.5)

                    agendaColumn
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: .infinity, alignment: .top)
            }
        }
        .padding(15)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var focusColumn: some View {
        Group {
            if let event = entry.focusEvent {
                VStack(alignment: .leading, spacing: 5) {
                    Text(focusLabel(for: event))
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(focusTint(for: event))
                    Text(event.title)
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(WidgetTheme.textPrimary)
                        .lineLimit(2)
                        .minimumScaleFactor(0.82)
                    Text(eventTime(event))
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(WidgetTheme.textSecondary)
                        .monospacedDigit()
                    if let location = event.location, !location.isEmpty {
                        Label(location, systemImage: event.meetingURL == nil ? "mappin.and.ellipse" : "video")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(WidgetTheme.textSecondary)
                            .lineLimit(1)
                    }
                }
            }
        }
    }

    private var agendaColumn: some View {
        let others = Array(entry.todayEvents.filter { $0.id != entry.focusEvent?.id }.prefix(3))
        return VStack(alignment: .leading, spacing: 7) {
            Text(others.isEmpty ? "今日安排" : "之后")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(WidgetTheme.textSecondary)
            if others.isEmpty {
                Text("今天没有其他安排")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(WidgetTheme.textSecondary)
                    .lineLimit(2)
            } else {
                ForEach(others) { event in
                    Link(destination: eventDeepLink(event.id) ?? URL(string: "dingli://today")!) {
                        HStack(alignment: .top, spacing: 6) {
                            Circle()
                                .fill(Color(hex: event.colorHex))
                                .frame(width: 6, height: 6)
                                .padding(.top, 4)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(event.isAllDay ? "全天" : DingLiDateFormatter.time(event.start, calendar: entry.calendar))
                                    .font(.system(size: 9, weight: .semibold, design: .rounded))
                                    .foregroundStyle(WidgetTheme.textSecondary)
                                    .monospacedDigit()
                                Text(event.title)
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(WidgetTheme.textPrimary)
                                    .lineLimit(1)
                            }
                        }
                    }
                }
            }
        }
    }

    private var mediumPrompt: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("打开钉历完成首次同步")
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(WidgetTheme.textPrimary)
            Text("在 App 中选择钉钉日历或系统日历，小组件会自动读取共享快照。")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(WidgetTheme.textSecondary)
                .lineLimit(2)
        }
        .frame(maxHeight: .infinity, alignment: .center)
    }

    private var mediumEmpty: some View {
        HStack(spacing: 14) {
            Image(systemName: "calendar.badge.checkmark")
                .font(.system(size: 25, weight: .medium))
                .foregroundStyle(WidgetTheme.primary)
            VStack(alignment: .leading, spacing: 4) {
                Text("今天没有日程")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(WidgetTheme.textPrimary)
                if let next = entry.nextEventAfterToday {
                    Text("下一项：\(DingLiDateFormatter.monthDay(next.start, calendar: entry.calendar)) · \(next.title)")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(WidgetTheme.textSecondary)
                        .lineLimit(2)
                } else {
                    Text("接下来几天没有待办日程")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(WidgetTheme.textSecondary)
                }
            }
        }
        .frame(maxHeight: .infinity, alignment: .center)
    }

    private var statusText: String {
        if !entry.hasSyncedSnapshot {
            return "尚未同步"
        }
        if entry.snapshot.lastError != nil {
            return "同步失败 · 显示上次结果"
        }
        if let shift = entry.todayShift {
            return "\(shift.name) · \(shift.timeSummary)"
        }
        let count = entry.todayEvents.count
        return count == 0 ? entry.snapshot.sourceLabel : "今天 \(count) 项 · \(entry.snapshot.sourceLabel)"
    }

    private var headerStatusColor: Color {
        if entry.snapshot.lastError != nil {
            return WidgetTheme.accent
        }
        if let shift = entry.todayShift {
            return Color(hex: shift.badgeColorHex)
        }
        return WidgetTheme.primary
    }
}

private struct LargeCalendarWidgetView: View {
    let entry: CalendarWidgetEntry

    private var weekDays: [Date] {
        entry.calendar.weekDays(containing: entry.date)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            largeHeader

            if !entry.hasSyncedSnapshot {
                largePrompt
            } else {
                weekStrip
                if let focus = entry.focusEvent {
                    focusBand(focus)
                } else {
                    largeEmpty
                }
                largeAgenda
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var largeHeader: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 1) {
                Text("\(entry.calendar.component(.year, from: entry.date)) · \(DingLiDateFormatter.shortWeekday(entry.date, calendar: entry.calendar))")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(WidgetTheme.textSecondary)
                Text(DingLiDateFormatter.monthDay(entry.date, calendar: entry.calendar))
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .foregroundStyle(WidgetTheme.textPrimary)
            }
            Spacer()
            HStack(spacing: 5) {
                if let shift = entry.todayShift, entry.snapshot.lastError == nil {
                    WidgetShiftBadge(shift: shift, height: 17)
                    Text("\(shift.name) \(shift.timeSummary)")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Color(hex: shift.badgeColorHex))
                        .lineLimit(1)
                        .minimumScaleFactor(0.72)
                } else {
                    Circle()
                        .fill(entry.snapshot.lastError == nil ? WidgetTheme.primary : WidgetTheme.accent)
                        .frame(width: 6, height: 6)
                    Text(entry.snapshot.lastError == nil ? entry.snapshot.sourceLabel : "同步失败")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(WidgetTheme.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
            }
            .frame(maxWidth: 176, alignment: .trailing)
        }
    }

    private var weekStrip: some View {
        HStack(spacing: 3) {
            ForEach(weekDays, id: \.self) { day in
                let selected = entry.calendar.isSameDay(day, entry.date)
                let isToday = entry.calendar.isSameDay(day, Date())
                let dots = Array(entry.events(on: day).map(\.colorHex).uniqued().prefix(3))
                let shift = entry.shift(on: day)
                VStack(spacing: 4) {
                    Text(DingLiDateFormatter.shortWeekday(day, calendar: entry.calendar))
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(selected ? Color.white.opacity(0.82) : WidgetTheme.textSecondary)
                    Text("\(entry.calendar.component(.day, from: day))")
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                        .foregroundStyle(selected ? Color.white : WidgetTheme.textPrimary)
                        .monospacedDigit()
                        .frame(width: 27, height: 27)
                        .background {
                            if selected {
                                Circle().fill(WidgetTheme.primary)
                            } else if isToday {
                                Circle().stroke(WidgetTheme.primary.opacity(0.5), lineWidth: 1)
                            }
                        }
                    Group {
                        if let shift {
                            WidgetShiftBadge(shift: shift, height: 16)
                        } else {
                            HStack(spacing: 2) {
                                ForEach(Array(dots.enumerated()), id: \.offset) { _, hex in
                                    Circle()
                                        .fill(selected ? Color.white.opacity(0.9) : Color(hex: hex))
                                        .frame(width: 3, height: 3)
                                }
                                if dots.isEmpty {
                                    Color.clear.frame(width: 3, height: 3)
                                }
                            }
                        }
                    }
                    .frame(height: 16)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 54)
                .background(selected ? WidgetTheme.primary.opacity(0.12) : Color.clear)
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                .overlay {
                    if selected {
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .stroke(WidgetTheme.primary.opacity(0.22), lineWidth: 0.5)
                    }
                }
            }
        }
    }

    private func focusBand(_ event: CalendarEvent) -> some View {
        Link(destination: eventDeepLink(event.id) ?? URL(string: "dingli://today")!) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(focusLabel(for: event))
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.76))
                    Text(event.title)
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text(eventTime(event))
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(Color.white.opacity(0.78))
                        .monospacedDigit()
                }
                Spacer(minLength: 8)
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 30, height: 30)
                    .background(Color.white.opacity(0.14))
                    .clipShape(Circle())
            }
            .padding(.horizontal, 13)
            .frame(maxWidth: .infinity, minHeight: 64, maxHeight: 64)
            .background(WidgetTheme.primary)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
    }

    private var largeAgenda: some View {
        let others = Array(entry.todayEvents.filter { $0.id != entry.focusEvent?.id }.prefix(3))
        return VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(others.isEmpty ? "今日安排" : "之后")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(WidgetTheme.textPrimary)
                Spacer()
                if others.isEmpty, let next = entry.nextEventAfterToday {
                    Text("下一项 \(DingLiDateFormatter.monthDay(next.start, calendar: entry.calendar))")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(WidgetTheme.textSecondary)
                }
            }

            if others.isEmpty {
                if let next = entry.nextEventAfterToday {
                    Link(destination: eventDeepLink(next.id) ?? URL(string: "dingli://today")!) {
                        agendaRow(next)
                    }
                } else {
                    Text("今天没有其他安排")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(WidgetTheme.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 5)
                }
            } else {
                ForEach(others) { event in
                    Link(destination: eventDeepLink(event.id) ?? URL(string: "dingli://today")!) {
                        agendaRow(event)
                    }
                }
            }
        }
    }

    private func agendaRow(_ event: CalendarEvent) -> some View {
        HStack(spacing: 8) {
            Text(event.isAllDay ? "全天" : DingLiDateFormatter.time(event.start, calendar: entry.calendar))
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundStyle(WidgetTheme.textSecondary)
                .monospacedDigit()
                .frame(width: 38, alignment: .leading)
            RoundedRectangle(cornerRadius: 2)
                .fill(Color(hex: event.colorHex))
                .frame(width: 4, height: 22)
            Text(event.title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(WidgetTheme.textPrimary)
                .lineLimit(1)
            Spacer(minLength: 4)
            if !event.attendees.isEmpty {
                Label("\(event.attendees.count)", systemImage: "person.2")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(WidgetTheme.textSecondary)
                    .labelStyle(.titleAndIcon)
            }
        }
        .frame(height: 31)
    }

    private var largePrompt: some View {
        VStack(alignment: .leading, spacing: 10) {
            Spacer(minLength: 12)
            Image(systemName: "calendar.badge.plus")
                .font(.system(size: 28, weight: .medium))
                .foregroundStyle(WidgetTheme.primary)
            Text("打开钉历完成首次同步")
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(WidgetTheme.textPrimary)
            Text("连接钉钉日历或系统日历后，这里会显示今天的时间线、下一项日程和本周节奏。")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(WidgetTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
        }
    }

    private var largeEmpty: some View {
        HStack(spacing: 10) {
            Image(systemName: "calendar.badge.checkmark")
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(WidgetTheme.primary)
            VStack(alignment: .leading, spacing: 2) {
                Text("今天没有日程")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(WidgetTheme.textPrimary)
                Text("下拉同步后会自动刷新")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(WidgetTheme.textSecondary)
            }
        }
        .padding(.horizontal, 13)
        .frame(maxWidth: .infinity, minHeight: 64, maxHeight: 64, alignment: .leading)
        .background(WidgetTheme.raised)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

private struct InlineCalendarWidgetView: View {
    let entry: CalendarWidgetEntry

    var body: some View {
        if let event = entry.focusEvent {
            Text(inlineEventText(event))
        } else if let shift = entry.todayShift {
            Text("今日 \(shift.name) \(shift.timeSummary)")
        } else if entry.hasSyncedSnapshot {
            Text("今天没有日程")
        } else {
            Text("打开钉历完成同步")
        }
    }

    private func inlineEventText(_ event: CalendarEvent) -> String {
        if let shift = entry.todayShift {
            return "\(shift.shortLabel)班 · \(focusLabelShort(for: event)) \(event.title)"
        }
        return "\(focusLabelShort(for: event)) \(event.title)"
    }
}

private struct RectangularCalendarWidgetView: View {
    let entry: CalendarWidgetEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let event = entry.focusEvent {
                Text(focusLabel(for: event))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Text(event.title)
                    .font(.system(size: 16, weight: .bold))
                    .lineLimit(1)
                Text("\(eventTime(event))\(shiftAndLocationSuffix(for: event))")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            } else if let shift = entry.todayShift {
                Text("今日班次")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                Text(shift.name)
                    .font(.system(size: 16, weight: .bold))
                    .lineLimit(1)
                Text(shift.timeSummary)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            } else {
                Text(entry.hasSyncedSnapshot ? "今天没有日程" : "打开钉历完成同步")
                    .font(.system(size: 15, weight: .bold))
                Text(entry.hasSyncedSnapshot ? "下拉同步最新日历" : "连接钉钉日历后即可显示")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private func shiftAndLocationSuffix(for event: CalendarEvent) -> String {
        var value = ""
        if let shift = entry.todayShift {
            value += " · \(shift.name)"
        }
        value += locationSuffix(for: event)
        return value
    }
}

private struct CircularCalendarWidgetView: View {
    let entry: CalendarWidgetEntry

    var body: some View {
        ZStack {
            AccessoryWidgetBackground()
            VStack(spacing: 0) {
                Text(DingLiDateFormatter.shortWeekday(entry.date, calendar: entry.calendar))
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.secondary)
                Text("\(entry.calendar.component(.day, from: entry.date))")
                    .font(.system(size: 21, weight: .bold, design: .rounded))
                    .minimumScaleFactor(0.8)
                if let shift = entry.todayShift {
                    Text(shift.shortLabel)
                        .font(.system(size: 8, weight: .bold, design: .rounded))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                } else if entry.focusEvent != nil {
                    Circle()
                        .fill(WidgetTheme.primary)
                        .frame(width: 4, height: 4)
                }
            }
        }
    }
}

private func focusLabel(for event: CalendarEvent) -> String {
    let now = Date()
    if event.isAllDay {
        return "今天 · 全天"
    }
    if event.start <= now && event.end > now {
        return "进行中 · 还剩 \(DingLiDateFormatter.duration(max(0, event.end.timeIntervalSince(now))))"
    }
    if Calendar.current.isDateInToday(event.start) {
        return "下一项 · \(DingLiDateFormatter.time(event.start))"
    }
    return "\(DingLiDateFormatter.monthDay(event.start)) · \(DingLiDateFormatter.time(event.start))"
}

private func focusLabelShort(for event: CalendarEvent) -> String {
    if event.isAllDay {
        return "全天"
    }
    if event.start <= Date() && event.end > Date() {
        return "进行中"
    }
    return DingLiDateFormatter.time(event.start)
}

private func focusTint(for event: CalendarEvent) -> Color {
    let now = Date()
    if !event.isAllDay && event.start <= now && event.end > now {
        return WidgetTheme.accent
    }
    return WidgetTheme.primary
}

private func eventTime(_ event: CalendarEvent) -> String {
    if event.isAllDay {
        return "全天"
    }
    let start = DingLiDateFormatter.time(event.start)
    let end = DingLiDateFormatter.time(event.end)
    return "\(start) - \(end)"
}

private func locationSuffix(for event: CalendarEvent) -> String {
    guard let location = event.location, !location.isEmpty else {
        return ""
    }
    return " · \(location)"
}

private func eventDeepLink(_ eventID: String) -> URL? {
    var components = URLComponents()
    components.scheme = SharedConfig.deepLinkScheme
    components.host = "event"
    components.queryItems = [URLQueryItem(name: "id", value: eventID)]
    return components.url
}

private extension Array where Element: Hashable {
    func uniqued() -> [Element] {
        var seen = Set<Element>()
        return filter { seen.insert($0).inserted }
    }
}
