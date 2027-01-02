import SwiftUI

struct CalendarMonthView: View {
    @EnvironmentObject private var model: AppModel
    @State private var isAddingEvent = false

    private var calendar: Calendar {
        model.calendar
    }

    private var dates: [Date] {
        calendar.monthGrid(containing: model.displayedMonth)
    }

    private var selectedEvents: [CalendarEvent] {
        model.events(on: model.selectedDate)
    }

    private var weekdaySymbols: [String] {
        let base = ["日", "一", "二", "三", "四", "五", "六"]
        let startIndex = max(0, min(6, calendar.firstWeekday - 1))
        return Array(base[startIndex...]) + Array(base[..<startIndex])
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 18) {
                header

                VStack(spacing: 10) {
                    weekdayHeader
                    monthGrid
                }
                .padding(12)
                .background(AppTheme.surface)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                selectedDaySection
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
        .sheet(isPresented: $isAddingEvent) {
            EventEditorView(
                existingEvent: nil,
                defaultDate: model.selectedDate
            )
            .environmentObject(model)
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(calendar.component(.year, from: model.displayedMonth))")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(AppTheme.textSecondary)
                Text("\(calendar.component(.month, from: model.displayedMonth))月")
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .foregroundStyle(AppTheme.textPrimary)
            }
            Spacer()
            Button {
                isAddingEvent = true
            } label: {
                Image(systemName: "plus")
            }
            .buttonStyle(IconActionButtonStyle())
            .accessibilityLabel("添加日程")

            Button("今天") {
                withAnimation(.snappy(duration: 0.25)) {
                    model.openToday()
                }
            }
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(AppTheme.primary)
            .padding(.horizontal, 12)
            .frame(height: 36)
            .background(AppTheme.primary.opacity(0.09))
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

            Button {
                withAnimation(.snappy(duration: 0.25)) {
                    model.showPreviousMonth()
                }
            } label: {
                Image(systemName: "chevron.left")
            }
            .buttonStyle(IconActionButtonStyle())
            .accessibilityLabel("上个月")

            Button {
                withAnimation(.snappy(duration: 0.25)) {
                    model.showNextMonth()
                }
            } label: {
                Image(systemName: "chevron.right")
            }
            .buttonStyle(IconActionButtonStyle())
            .accessibilityLabel("下个月")
        }
    }

    private var weekdayHeader: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 0) {
            ForEach(Array(weekdaySymbols.enumerated()), id: \.offset) { _, symbol in
                Text(symbol)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(AppTheme.textSecondary)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    private var monthGrid: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 6) {
            ForEach(dates, id: \.self) { day in
                MonthDayCell(
                    day: day,
                    currentMonth: calendar.component(.month, from: model.displayedMonth),
                    selectedDate: model.selectedDate,
                    today: model.today,
                    calendar: calendar,
                    dots: model.dots(on: day),
                    shift: model.shift(on: day),
                    isOverridden: model.hasShiftOverride(on: day),
                    onSetPreset: { preset in
                        model.applyShiftOverride(on: day, preset: preset)
                    },
                    onRestore: {
                        model.restoreShiftOverride(on: day)
                    }
                ) {
                    model.selectedDate = day
                }
            }
        }
    }

    private var selectedDaySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(
                title: "\(DingLiDateFormatter.monthDay(model.selectedDate, calendar: calendar)) · \(DingLiDateFormatter.weekday(model.selectedDate, calendar: calendar))",
                detail: selectedEvents.isEmpty ? nil : "\(selectedEvents.count) 项"
            )
            if let shift = model.shift(on: model.selectedDate) {
                ShiftSummaryBand(shift: shift) {
                    model.selectedShift = shift
                }
            }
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
}

private struct MonthDayCell: View {
    let day: Date
    let currentMonth: Int
    let selectedDate: Date
    let today: Date
    let calendar: Calendar
    let dots: [String]
    let shift: AttendanceShift?
    let isOverridden: Bool
    let onSetPreset: (ShiftPreset) -> Void
    let onRestore: () -> Void
    let onTap: () -> Void

    private var isSelected: Bool {
        calendar.isSameDay(day, selectedDate)
    }

    private var isToday: Bool {
        calendar.isSameDay(day, today)
    }

    private var isCurrentMonth: Bool {
        calendar.component(.month, from: day) == currentMonth
    }

    var body: some View {
        Button(action: onTap) {
            VStack(spacing: 4) {
                Text("\(calendar.component(.day, from: day))")
                    .font(.system(size: 15, weight: isSelected || isToday ? .bold : .medium, design: .rounded))
                    .foregroundStyle(isSelected ? Color.white : AppTheme.textPrimary)
                    .monospacedDigit()
                    .frame(width: 32, height: 32)
                    .background {
                        if isSelected {
                            Circle().fill(AppTheme.primary)
                        } else if isToday {
                            Circle().stroke(AppTheme.primary.opacity(0.65), lineWidth: 1)
                        }
                    }
                    .overlay(alignment: .topTrailing) {
                        if isOverridden {
                            Image(systemName: "pencil.circle.fill")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(AppTheme.gold)
                                .background(Circle().fill(AppTheme.background))
                                .offset(x: 5, y: -3)
                                .accessibilityHidden(true)
                        }
                    }

                Group {
                    if let shift {
                        ShiftBadgeView(shift: shift, height: 15)
                    } else {
                        HStack(spacing: 2) {
                            ForEach(Array(dots.prefix(3).enumerated()), id: \.offset) { _, hex in
                                Circle()
                                    .fill(Color(hex: hex))
                                    .frame(width: 3.5, height: 3.5)
                            }
                            if dots.isEmpty {
                                Color.clear.frame(width: 3.5, height: 3.5)
                            }
                        }
                    }
                }
                .frame(height: 15)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 49)
            .opacity(isCurrentMonth ? 1 : 0.32)
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button {
                onSetPreset(.early)
            } label: {
                Label("改为早班", systemImage: "sunrise")
            }
            Button {
                onSetPreset(.middle)
            } label: {
                Label("改为中班", systemImage: "sun.max")
            }
            Button {
                onSetPreset(.late)
            } label: {
                Label("改为晚班", systemImage: "moon.stars")
            }
            Button {
                onSetPreset(.rest)
            } label: {
                Label("改为休息", systemImage: "bed.double")
            }
            if isOverridden {
                Divider()
                Button(role: .destructive, action: onRestore) {
                    Label("恢复原始排班", systemImage: "arrow.uturn.backward")
                }
            }
        }
        .accessibilityLabel(accessibilityText)
    }

    private var accessibilityText: String {
        let dateText = DingLiDateFormatter.monthDay(day, calendar: calendar)
        let shiftText = shift.map { "\($0.name)，\($0.timeSummary)" } ?? "无排班"
        let eventText = dots.isEmpty ? "无日程" : "\(dots.count) 组日程"
        return "\(dateText)，\(shiftText)，\(eventText)"
    }
}
