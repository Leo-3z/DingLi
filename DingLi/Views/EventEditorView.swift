import SwiftUI

private enum EventReminderPreset: String, CaseIterable, Identifiable {
    case none
    case atStart
    case fiveMinutes
    case fifteenMinutes
    case thirtyMinutes
    case oneHour
    case oneDay
    case custom

    var id: String { rawValue }

    var title: String {
        switch self {
        case .none: return "不提醒"
        case .atStart: return "开始时提醒"
        case .fiveMinutes: return "提前 5 分钟"
        case .fifteenMinutes: return "提前 15 分钟"
        case .thirtyMinutes: return "提前 30 分钟"
        case .oneHour: return "提前 1 小时"
        case .oneDay: return "提前 1 天"
        case .custom: return "自定义时间"
        }
    }

    var minutes: Int? {
        switch self {
        case .none: return nil
        case .atStart: return 0
        case .fiveMinutes: return 5
        case .fifteenMinutes: return 15
        case .thirtyMinutes: return 30
        case .oneHour: return 60
        case .oneDay: return 1_440
        case .custom: return nil
        }
    }

    static func preset(for minutes: Int?) -> EventReminderPreset {
        guard let minutes else {
            return .none
        }
        switch minutes {
        case 0: return .atStart
        case 5: return .fiveMinutes
        case 15: return .fifteenMinutes
        case 30: return .thirtyMinutes
        case 60: return .oneHour
        case 1_440: return .oneDay
        default: return .custom
        }
    }
}

private enum ReminderUnit: String, CaseIterable, Identifiable {
    case minutes
    case hours
    case days

    var id: String { rawValue }
    var title: String {
        switch self {
        case .minutes: return "分钟"
        case .hours: return "小时"
        case .days: return "天"
        }
    }
    var multiplier: Int {
        switch self {
        case .minutes: return 1
        case .hours: return 60
        case .days: return 1_440
        }
    }
}

struct EventEditorView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let existingEvent: CalendarEvent?
    let defaultDate: Date

    @State private var title: String
    @State private var isAllDay: Bool
    @State private var startDate: Date
    @State private var endDate: Date
    @State private var location: String
    @State private var notes: String
    @State private var reminderPreset: EventReminderPreset
    @State private var customReminderValue: Int
    @State private var customReminderUnit: ReminderUnit
    @State private var errorMessage: String?
    @State private var isSaving = false
    @State private var isConfirmingDelete = false

    init(existingEvent: CalendarEvent?, defaultDate: Date) {
        self.existingEvent = existingEvent
        self.defaultDate = defaultDate
        let calendar = Calendar.current
        let start = existingEvent?.start ?? defaultDate
        let defaultEnd = calendar.date(byAdding: .hour, value: 1, to: start) ?? start
        let end = existingEvent?.end ?? defaultEnd
        _title = State(initialValue: existingEvent?.title ?? "")
        _isAllDay = State(initialValue: existingEvent?.isAllDay ?? false)
        _startDate = State(initialValue: start)
        _endDate = State(
            initialValue: existingEvent?.isAllDay == true
                ? calendar.date(byAdding: .day, value: -1, to: end) ?? start
                : end
        )
        _location = State(initialValue: existingEvent?.location ?? "")
        _notes = State(initialValue: existingEvent?.notes ?? "")
        let reminder = EventReminderPreset.preset(
            for: existingEvent?.reminderMinutesBefore
        )
        _reminderPreset = State(initialValue: reminder)
        let rawMinutes = existingEvent?.reminderMinutesBefore ?? 15
        if reminder == .custom {
            if rawMinutes % 1_440 == 0 {
                _customReminderValue = State(initialValue: max(1, rawMinutes / 1_440))
                _customReminderUnit = State(initialValue: .days)
            } else if rawMinutes % 60 == 0 {
                _customReminderValue = State(initialValue: max(1, rawMinutes / 60))
                _customReminderUnit = State(initialValue: .hours)
            } else {
                _customReminderValue = State(initialValue: max(1, rawMinutes))
                _customReminderUnit = State(initialValue: .minutes)
            }
        } else {
            _customReminderValue = State(initialValue: 30)
            _customReminderUnit = State(initialValue: .minutes)
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("日程") {
                    TextField("日程标题", text: $title)
                    Toggle("全天事件", isOn: $isAllDay)
                        .onChange(of: isAllDay) { _, allDay in
                            let calendar = model.calendar
                            if allDay {
                                startDate = calendar.startOfDay(for: startDate)
                                endDate = startDate
                            } else {
                                let hourDate = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: startDate) ?? startDate
                                startDate = hourDate
                                endDate = calendar.date(byAdding: .hour, value: 1, to: hourDate) ?? hourDate
                            }
                        }

                    if isAllDay {
                        DatePicker(
                            "开始日期",
                            selection: $startDate,
                            displayedComponents: .date
                        )
                        DatePicker(
                            "结束日期",
                            selection: $endDate,
                            in: startDate...,
                            displayedComponents: .date
                        )
                    } else {
                        DatePicker(
                            "开始时间",
                            selection: $startDate,
                            displayedComponents: [.date, .hourAndMinute]
                        )
                        DatePicker(
                            "结束时间",
                            selection: $endDate,
                            displayedComponents: [.date, .hourAndMinute]
                        )
                    }
                }

                Section("详情") {
                    TextField("地点", text: $location)
                    TextField("备注", text: $notes, axis: .vertical)
                        .lineLimit(3...6)
                }

                Section("提醒") {
                    Picker("提醒时间", selection: $reminderPreset) {
                        ForEach(EventReminderPreset.allCases) { preset in
                            Text(preset.title).tag(preset)
                        }
                    }

                    if reminderPreset == .custom {
                        Stepper(
                            "提前 \(customReminderValue) \(customReminderUnit.title)",
                            value: $customReminderValue,
                            in: 1...9_999
                        )
                        Picker("单位", selection: $customReminderUnit) {
                            ForEach(ReminderUnit.allCases) { unit in
                                Text(unit.title).tag(unit)
                            }
                        }
                        .pickerStyle(.segmented)
                    }
                }

                if let errorMessage {
                    Section {
                        ErrorBanner(message: errorMessage)
                            .listRowInsets(EdgeInsets())
                            .listRowBackground(Color.clear)
                    }
                }

                Section {
                    Button {
                        save()
                    } label: {
                        HStack {
                            Spacer()
                            if isSaving {
                                ProgressView().tint(.white)
                            } else {
                                Image(systemName: "checkmark.circle.fill")
                            }
                            Text(existingEvent == nil ? "添加日程" : "保存修改")
                                .fontWeight(.semibold)
                            Spacer()
                        }
                        .foregroundStyle(.white)
                    }
                    .listRowBackground(AppTheme.primary)
                    .disabled(isSaving)

                    if existingEvent != nil {
                        Button(role: .destructive) {
                            isConfirmingDelete = true
                        } label: {
                            Label("删除日程", systemImage: "trash")
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(AppTheme.background)
            .navigationTitle(existingEvent == nil ? "添加日程" : "编辑日程")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") {
                        dismiss()
                    }
                    .disabled(isSaving)
                }
            }
            .confirmationDialog(
                "删除这个日程？",
                isPresented: $isConfirmingDelete,
                titleVisibility: .visible
            ) {
                Button("删除", role: .destructive) {
                    if let existingEvent {
                        model.deleteLocalEvent(existingEvent)
                    }
                    dismiss()
                }
                Button("取消", role: .cancel) {}
            }
        }
    }

    private func save() {
        let calendar = model.calendar
        let finalStart = isAllDay ? calendar.startOfDay(for: startDate) : startDate
        let finalEnd: Date
        if isAllDay {
            let inclusiveEnd = calendar.startOfDay(for: max(startDate, endDate))
            finalEnd = calendar.date(byAdding: .day, value: 1, to: inclusiveEnd) ?? inclusiveEnd
        } else {
            finalEnd = endDate
        }
        guard finalEnd > finalStart else {
            errorMessage = "结束时间必须晚于开始时间"
            return
        }

        let reminderMinutes: Int?
        if reminderPreset == .custom {
            reminderMinutes = customReminderValue * customReminderUnit.multiplier
        } else {
            reminderMinutes = reminderPreset.minutes
        }

        let id = existingEvent?.id ?? "local-\(UUID().uuidString.lowercased())"
        let event = CalendarEvent(
            id: id,
            uid: existingEvent?.uid ?? id,
            title: title,
            start: finalStart,
            end: finalEnd,
            isAllDay: isAllDay,
            location: location.nilIfBlank,
            notes: notes.nilIfBlank,
            meetingURL: existingEvent?.meetingURL,
            attendees: existingEvent?.attendees ?? [],
            organizer: existingEvent?.organizer,
            source: .local,
            calendarName: existingEvent?.calendarName ?? "钉历日程",
            colorHex: existingEvent?.colorHex ?? model.settings.theme.primaryHex,
            status: .confirmed,
            isRecurring: false,
            reminderMinutesBefore: reminderMinutes
        )

        isSaving = true
        errorMessage = nil
        Task {
            let error = await model.saveLocalEvent(event)
            await MainActor.run {
                isSaving = false
                if let error {
                    errorMessage = error
                } else {
                    dismiss()
                }
            }
        }
    }
}

private extension String {
    var nilIfBlank: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
