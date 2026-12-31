import SwiftUI

struct TodayView: View {
    @EnvironmentObject private var model: AppModel
    let onOpenSources: () -> Void

    private var calendar: Calendar {
        model.calendar
    }

    private var selectedEvents: [CalendarEvent] {
        model.events(on: model.selectedDate)
    }

    private var isSelectedToday: Bool {
        calendar.isSameDay(model.selectedDate, model.today)
    }

    private var weekDays: [Date] {
        calendar.weekDays(containing: model.selectedDate)
    }

    private var highlightEvent: CalendarEvent? {
        guard isSelectedToday else {
            return nil
        }
        let now = model.today
        let timedEvents = selectedEvents.filter { !$0.isAllDay }
        if let active = timedEvents.first(where: { $0.start <= now && $0.end > now }) {
            return active
        }
        if let next = timedEvents.first(where: { $0.start > now }) {
            return next
        }
        return selectedEvents.first(where: \.isAllDay)
    }

    private var timedDuration: TimeInterval {
        selectedEvents.filter { !$0.isAllDay }.reduce(0) { $0 + $1.duration }
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 20) {
                header

                WeekStripView(
                    days: weekDays,
                    selectedDate: model.selectedDate,
                    today: model.today,
                    calendar: calendar,
                    dots: model.dots,
                    onSelect: { day in
                        model.selectedDate = day
                    }
                )

                daySummary

                if let shift = model.shift(on: model.selectedDate) {
                    ShiftSummaryBand(shift: shift) {
                        model.selectedShift = shift
                    }
                }

                if let error = model.lastError, !error.isEmpty {
                    ErrorBanner(message: error)
                }

                if let highlightEvent {
                    NextEventBanner(
                        event: highlightEvent,
                        calendar: calendar,
                        now: model.today,
                        onTap: {
                            model.selectedEvent = highlightEvent
                        }
                    )
                }

                VStack(alignment: .leading, spacing: 12) {
                    SectionTitle(
                        title: isSelectedToday ? "今日日程" : "当日日程",
                        detail: selectedEvents.isEmpty ? nil : "\(selectedEvents.count) 项"
                    )

                    if selectedEvents.isEmpty {
                        EmptyDayView(date: model.selectedDate, calendar: calendar)
                    } else {
                        ForEach(selectedEvents) { event in
                            EventRow(event: event, calendar: calendar) {
                                model.selectedEvent = event
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 10)
            .padding(.bottom, 32)
        }
        .scrollIndicators(.hidden)
        .background(AppTheme.background.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .refreshable {
            await model.sync(force: true)
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text(DingLiDateFormatter.monthDay(model.selectedDate, calendar: calendar))
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .foregroundStyle(AppTheme.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text("\(calendar.component(.year, from: model.selectedDate)) · \(DingLiDateFormatter.weekday(model.selectedDate, calendar: calendar))")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(AppTheme.textSecondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            Button {
                Task { await model.sync(force: true) }
            } label: {
                if model.isSyncing {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Image(systemName: "arrow.triangle.2.circlepath")
                }
            }
            .buttonStyle(IconActionButtonStyle())
            .disabled(model.isSyncing)
            .accessibilityLabel("立即同步")

            Button(action: onOpenSources) {
                Image(systemName: "slider.horizontal.3")
            }
            .buttonStyle(IconActionButtonStyle())
            .accessibilityLabel("同步与设置")
        }
    }

    private var daySummary: some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                Text(isSelectedToday ? "今天" : DingLiDateFormatter.weekday(model.selectedDate, calendar: calendar))
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(AppTheme.textPrimary)
                HStack(spacing: 6) {
                    Circle()
                        .fill(model.lastError == nil ? AppTheme.primary : AppTheme.coral)
                        .frame(width: 6, height: 6)
                    Text(syncSubtitle)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(AppTheme.textSecondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            if !selectedEvents.isEmpty {
                VStack(alignment: .trailing, spacing: 3) {
                    Text("\(selectedEvents.count) 项日程")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(AppTheme.textPrimary)
                    if timedDuration > 0 {
                        Text("共 \(DingLiDateFormatter.duration(timedDuration))")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(AppTheme.textSecondary)
                    }
                }
            }
            if !isSelectedToday {
                Button("回到今天") {
                    withAnimation(.snappy(duration: 0.25)) {
                        model.openToday()
                    }
                }
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(AppTheme.primary)
                .padding(.horizontal, 10)
                .frame(height: 32)
                .background(AppTheme.primary.opacity(0.09))
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
        }
    }

    private var syncSubtitle: String {
        if model.isSyncing {
            return "正在同步 \(model.settings.source.title)"
        }
        if let error = model.lastError, !error.isEmpty {
            return "上次同步失败"
        }
        let source = model.settings.source == .demo ? "示例日历" : model.snapshot.sourceLabel
        return source
    }
}
