import SwiftUI

struct ShiftDetailView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let shift: AttendanceShift
    @State private var isEditingTime = false

    private var calendar: Calendar {
        model.calendar
    }

    private var override: LocalShiftOverride? {
        model.shiftOverride(on: shift.date)
    }

    private var originalShift: AttendanceShift? {
        model.rawShift(on: shift.date)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    header
                    timeCard

                    if override != nil {
                        overrideSection
                    }

                    if !shift.rests.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            SectionTitle(title: "休息时段")
                            VStack(spacing: 0) {
                                ForEach(shift.rests) { rest in
                                    detailRow(
                                        symbol: "cup.and.saucer",
                                        title: "休息",
                                        value: rest.rangeText ?? "已配置"
                                    )
                                }
                            }
                            .padding(.horizontal, 14)
                            .background(AppTheme.surface)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                    }

                    HStack(spacing: 10) {
                        Image(systemName: "info.circle")
                            .foregroundStyle(AppTheme.blue)
                        Text(
                            override == nil
                                ? "这里显示钉钉计划班次，不包含实际打卡、迟到或缺卡结果。"
                                : "当前显示手动调整后的最终排班。钉钉原始数据仍单独保留，不会被覆盖。"
                        )
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(AppTheme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(12)
                    .background(AppTheme.blue.opacity(0.08))
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                    HStack {
                        Label(shift.sourceLabel, systemImage: "building.2")
                        Spacer()
                        Text("\(DingLiDateFormatter.monthDay(shift.syncedAt)) \(DingLiDateFormatter.time(shift.syncedAt)) 同步")
                    }
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(AppTheme.textSecondary)
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)
                .padding(.bottom, 32)
            }
            .scrollIndicators(.hidden)
            .background(AppTheme.background.ignoresSafeArea())
            .navigationTitle("班次详情")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") {
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
            .sheet(isPresented: $isEditingTime) {
                ShiftOverrideSegmentsEditor(shift: shift)
                    .environmentObject(model)
            }
        }
    }

    private var overrideSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: "手动调整")
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    Image(systemName: "pencil.circle.fill")
                        .foregroundStyle(AppTheme.gold)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("当前实际班次")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(AppTheme.textSecondary)
                        Text("\(shift.name) · \(shift.timeSummary)")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(AppTheme.textPrimary)
                    }
                    Spacer()
                }

                Divider()

                HStack(spacing: 10) {
                    Image(systemName: "building.2")
                        .foregroundStyle(AppTheme.blue)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("钉钉原始班次")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(AppTheme.textSecondary)
                        Text(
                            originalShift.map { "\($0.name) · \($0.timeSummary)" }
                                ?? "原始数据暂无排班"
                        )
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(AppTheme.textPrimary)
                    }
                    Spacer()
                }

                if !shift.isRestDay {
                    Button {
                        isEditingTime = true
                    } label: {
                        Label("调整具体上下班时间", systemImage: "clock.arrow.circlepath")
                    }
                    .buttonStyle(SecondaryActionButtonStyle())
                }

                Button(role: .destructive) {
                    model.restoreShiftOverride(on: shift.date)
                    dismiss()
                } label: {
                    Label("恢复钉钉原始排班", systemImage: "arrow.uturn.backward")
                        .font(.system(size: 14, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .frame(height: 40)
                        .background(AppTheme.coral.opacity(0.08))
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
            }
            .padding(14)
            .background(AppTheme.gold.opacity(0.08))
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
    }

    private var header: some View {
        HStack(spacing: 14) {
            Text(shift.shortLabel)
                .font(.system(size: 25, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .frame(width: 64, height: 64)
                .background(Color(hex: shift.badgeColorHex))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

            VStack(alignment: .leading, spacing: 5) {
                Text(DingLiDateFormatter.longDate(shift.date, calendar: calendar))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(AppTheme.textSecondary)
                Text(shift.name)
                    .font(.system(size: 25, weight: .bold))
                    .foregroundStyle(AppTheme.textPrimary)
                Text(shift.timeSummary)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color(hex: shift.badgeColorHex))
            }
        }
    }

    private var timeCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: "班次时段")
            VStack(spacing: 0) {
                if shift.segments.isEmpty {
                    detailRow(
                        symbol: shift.isRestDay ? "moon.zzz" : "clock",
                        title: shift.isRestDay ? "排休" : "时段",
                        value: shift.timeSummary
                    )
                } else {
                    ForEach(Array(shift.segments.enumerated()), id: \.element.id) { index, segment in
                        detailRow(
                            symbol: "clock",
                            title: shift.segments.count > 1 ? "卡段 \(index + 1)" : "上下班",
                            value: segment.rangeText ?? "已配置"
                        )
                        if index < shift.segments.count - 1 {
                            Divider().padding(.leading, 46)
                        }
                    }
                }
                if let workMinutes = shift.workMinutes, workMinutes > 0 {
                    Divider().padding(.leading, 46)
                    detailRow(
                        symbol: "hourglass",
                        title: "计划工时",
                        value: DingLiDateFormatter.duration(TimeInterval(workMinutes * 60))
                    )
                }
            }
            .padding(.horizontal, 14)
            .background(AppTheme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
    }

    private func detailRow(symbol: String, title: String, value: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color(hex: shift.badgeColorHex))
                .frame(width: 26, height: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(AppTheme.textSecondary)
                Text(value)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(AppTheme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 12)
    }
}

private struct ShiftOverrideSegmentsEditor: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let shift: AttendanceShift
    @State private var ranges: [EditableOverrideRange]
    @State private var errorMessage: String?

    init(shift: AttendanceShift) {
        self.shift = shift
        if shift.segments.isEmpty {
            _ranges = State(initialValue: [EditableOverrideRange(startHour: 9, endHour: 18)])
        } else {
            _ranges = State(
                initialValue: shift.segments.map {
                    EditableOverrideRange(
                        startHour: $0.start?.hour ?? 9,
                        startMinute: $0.start?.minute ?? 0,
                        endHour: $0.end?.hour ?? 18,
                        endMinute: $0.end?.minute ?? 0
                    )
                }
            )
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach($ranges) { $range in
                        VStack(alignment: .leading, spacing: 8) {
                            DatePicker(
                                "上班",
                                selection: $range.start,
                                displayedComponents: .hourAndMinute
                            )
                            DatePicker(
                                "下班",
                                selection: $range.end,
                                displayedComponents: .hourAndMinute
                            )
                        }
                        .padding(.vertical, 4)
                    }
                    .onDelete { offsets in
                        ranges.remove(atOffsets: offsets)
                    }
                    Button {
                        ranges.append(EditableOverrideRange(startHour: 9, endHour: 18))
                    } label: {
                        Label("增加卡段", systemImage: "plus.circle")
                    }
                } header: {
                    Text("上下班时间")
                } footer: {
                    Text("下班时间不晚于上班时间时，将按跨天班次处理。")
                }

                if let errorMessage {
                    Section {
                        ErrorBanner(message: errorMessage)
                    }
                }

                Section {
                    Button {
                        save()
                    } label: {
                        Label("保存班次时间", systemImage: "checkmark.circle.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(PrimaryActionButtonStyle())
                }
            }
            .scrollContentBackground(.hidden)
            .background(AppTheme.background)
            .navigationTitle("调整班次")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
        }
    }

    private func save() {
        guard !ranges.isEmpty else {
            errorMessage = "至少保留一个上下班时段"
            return
        }
        let segments = ranges.enumerated().map { index, range in
            let calendar = model.calendar
            let startParts = calendar.dateComponents([.hour, .minute], from: range.start)
            let endParts = calendar.dateComponents([.hour, .minute], from: range.end)
            let start = ShiftTime(
                hour: startParts.hour ?? 9,
                minute: startParts.minute ?? 0
            )
            var end = ShiftTime(
                hour: endParts.hour ?? 18,
                minute: endParts.minute ?? 0
            )
            if end.minutesFromDayStart <= start.minutesFromDayStart {
                end = ShiftTime(
                    hour: end.hour,
                    minute: end.minute,
                    dayOffset: 1
                )
            }
            return AttendanceShiftSegment(
                id: "override-\(LocalShiftOverrideFactory.dateKey(shift.date, calendar: calendar))-segment-\(index)",
                start: start,
                end: end
            )
        }
        if let error = model.updateShiftOverrideSegments(on: shift.date, segments: segments) {
            errorMessage = error
        } else {
            dismiss()
        }
    }
}

private struct EditableOverrideRange: Identifiable {
    let id = UUID()
    var start: Date
    var end: Date

    init(
        startHour: Int,
        startMinute: Int = 0,
        endHour: Int,
        endMinute: Int = 0
    ) {
        start = Self.time(hour: startHour, minute: startMinute)
        end = Self.time(hour: endHour, minute: endMinute)
    }

    private static func time(hour: Int, minute: Int) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        return calendar.date(
            from: DateComponents(year: 2001, month: 1, day: 1, hour: hour, minute: minute)
        ) ?? Date()
    }
}
