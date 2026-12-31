import SwiftUI

struct WeekStripView: View {
    let days: [Date]
    let selectedDate: Date
    let today: Date
    let calendar: Calendar
    let dots: (Date) -> [String]
    let onSelect: (Date) -> Void

    var body: some View {
        HStack(spacing: 4) {
            ForEach(days, id: \.self) { day in
                let isSelected = calendar.isSameDay(day, selectedDate)
                let isToday = calendar.isSameDay(day, today)
                Button {
                    onSelect(day)
                } label: {
                    VStack(spacing: 5) {
                        Text(DingLiDateFormatter.shortWeekday(day, calendar: calendar))
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(isSelected ? Color.white.opacity(0.88) : AppTheme.textSecondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)

                        Text("\(calendar.component(.day, from: day))")
                            .font(.system(size: 18, weight: isSelected || isToday ? .bold : .medium, design: .rounded))
                            .foregroundStyle(isSelected ? Color.white : AppTheme.textPrimary)
                            .monospacedDigit()

                        HStack(spacing: 3) {
                            ForEach(Array(dots(day).prefix(3).enumerated()), id: \.offset) { _, hex in
                                Circle()
                                    .fill(isSelected ? Color.white.opacity(0.9) : Color(hex: hex))
                                    .frame(width: 4, height: 4)
                            }
                            if dots(day).isEmpty {
                                Color.clear.frame(width: 4, height: 4)
                            }
                        }
                        .frame(height: 4)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 70)
                    .background {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(isSelected ? AppTheme.primary : Color.clear)
                    }
                    .overlay {
                        if isToday && !isSelected {
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(AppTheme.primary.opacity(0.45), lineWidth: 1)
                        }
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(DingLiDateFormatter.monthDay(day, calendar: calendar))，\(DingLiDateFormatter.weekday(day, calendar: calendar))")
            }
        }
    }
}

struct EventRow: View {
    let event: CalendarEvent
    let calendar: Calendar
    let onTap: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .trailing, spacing: 2) {
                Text(event.isAllDay ? "全天" : DingLiDateFormatter.time(event.start, calendar: calendar))
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(AppTheme.textPrimary)
                    .monospacedDigit()
                if !event.isAllDay {
                    Text(DingLiDateFormatter.time(event.end, calendar: calendar))
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(AppTheme.textSecondary)
                        .monospacedDigit()
                }
            }
            .frame(width: 42, alignment: .trailing)
            .padding(.top, 12)

            Button(action: onTap) {
                VStack(alignment: .leading, spacing: 7) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(event.title)
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(AppTheme.textPrimary)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        Spacer(minLength: 4)
                        if event.isRecurring {
                            Image(systemName: "repeat")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(AppTheme.textTertiary)
                                .accessibilityLabel("重复日程")
                        }
                    }

                    if event.isAllDay {
                        Text(DingLiDateFormatter.eventRange(
                            start: event.start,
                            end: event.end,
                            isAllDay: true,
                            calendar: calendar
                        ))
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(AppTheme.textSecondary)
                        .lineLimit(1)
                    }

                    if event.location?.isEmpty == false || event.meetingURL != nil || !event.attendees.isEmpty {
                        HStack(spacing: 10) {
                            if let location = event.location, !location.isEmpty {
                                Label {
                                    Text(location)
                                        .lineLimit(1)
                                } icon: {
                                    Image(systemName: event.meetingURL == nil ? "mappin.and.ellipse" : "video")
                                }
                            }
                            if !event.attendees.isEmpty {
                                Label("\(event.attendees.count)", systemImage: "person.2")
                                    .monospacedDigit()
                            }
                        }
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(AppTheme.textSecondary)
                        .labelStyle(.titleAndIcon)
                    }
                }
                .padding(.leading, 15)
                .padding(.trailing, 12)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, minHeight: 66, alignment: .leading)
                .background(AppTheme.surface)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .fill(Color(hex: event.colorHex))
                        .frame(width: 4)
                        .padding(.vertical, 9)
                        .offset(x: 3)
                }
            }
            .buttonStyle(.plain)
        }
        .accessibilityElement(children: .combine)
    }
}

struct NextEventBanner: View {
    let event: CalendarEvent
    let calendar: Calendar
    let now: Date
    let onTap: () -> Void

    private var isActive: Bool {
        event.start <= now && event.end > now
    }

    private var statusText: String {
        if event.isAllDay {
            return "今天 · 全天"
        }
        if isActive {
            let remaining = max(0, event.end.timeIntervalSince(now))
            return "进行中 · 还剩 \(DingLiDateFormatter.duration(remaining))"
        }
        return "接下来 · \(DingLiDateFormatter.time(event.start, calendar: calendar))"
    }

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(statusText)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.78))
                        .lineLimit(1)
                    Text(event.title)
                        .font(.system(size: 19, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    if let location = event.location, !location.isEmpty {
                        Label(location, systemImage: event.meetingURL == nil ? "mappin.and.ellipse" : "video")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Color.white.opacity(0.78))
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 34)
                    .background(Color.white.opacity(0.14))
                    .clipShape(Circle())
            }
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: 112, alignment: .leading)
            .background(AppTheme.primary)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

struct SectionTitle: View {
    let title: String
    var detail: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(AppTheme.textPrimary)
            Spacer()
            if let detail {
                Text(detail)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(AppTheme.textSecondary)
            }
        }
    }
}

struct ErrorBanner: View {
    let message: String

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(AppTheme.coral)
                .padding(.top, 1)
            Text(message)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(AppTheme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(AppTheme.coral.opacity(0.1))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

struct EmptyDayView: View {
    let date: Date
    let calendar: Calendar

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "calendar.badge.checkmark")
                .font(.system(size: 28, weight: .medium))
                .foregroundStyle(AppTheme.primary)
            Text("\(DingLiDateFormatter.monthDay(date, calendar: calendar))没有日程")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(AppTheme.textPrimary)
            Text("下拉即可同步最新日历")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(AppTheme.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 36)
    }
}

struct ShiftBadgeView: View {
    let shift: AttendanceShift
    var height: CGFloat = 16

    var body: some View {
        Text(shift.shortLabel)
            .font(.system(size: max(8, height - 7), weight: .bold, design: .rounded))
            .foregroundStyle(Color(hex: shift.badgeColorHex))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, 5)
            .frame(minWidth: height + 4, maxWidth: 34, minHeight: height, maxHeight: height)
            .background(Color(hex: shift.badgeColorHex).opacity(0.12))
            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            .accessibilityLabel("班次 \(shift.name)")
    }
}

struct ShiftSummaryBand: View {
    let shift: AttendanceShift
    let onTap: () -> Void

    private var tint: Color {
        Color(hex: shift.badgeColorHex)
    }

    private var detailText: String {
        var values: [String] = []
        if let workMinutes = shift.workMinutes, workMinutes > 0 {
            values.append("工时 \(DingLiDateFormatter.duration(TimeInterval(workMinutes * 60)))")
        }
        if let rest = shift.rests.compactMap(\.rangeText).first {
            values.append("休息 \(rest)")
        }
        return values.joined(separator: " · ")
    }

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 12) {
                Text(shift.shortLabel)
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(width: 42, height: 42)
                    .background(tint)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text("考勤班次")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(tint)
                        Text("·")
                            .foregroundStyle(AppTheme.textTertiary)
                        Text(shift.sourceLabel)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(AppTheme.textSecondary)
                            .lineLimit(1)
                    }
                    Text("\(shift.name) · \(shift.timeSummary)")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(AppTheme.textPrimary)
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                    if !detailText.isEmpty {
                        Text(detailText)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(AppTheme.textSecondary)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 6)

                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(AppTheme.textTertiary)
            }
            .padding(13)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(tint.opacity(0.08))
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(tint.opacity(0.18), lineWidth: 0.5)
            }
        }
        .buttonStyle(.plain)
    }
}
