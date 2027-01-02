import SwiftUI

struct ProactiveSettingsView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var errorMessage: String?
    @State private var isWorking = false

    private let weekdayNames = ["周日", "周一", "周二", "周三", "周四", "周五", "周六"]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle(
                        "开启主动服务",
                        isOn: Binding(
                            get: { model.proactiveSettings.isEnabled },
                            set: { enabled in
                                Task { await setEnabled(enabled) }
                            }
                        )
                    )
                    .tint(AppTheme.primary)
                    .disabled(isWorking)
                } header: {
                    Text("主动 Agent")
                } footer: {
                    Text("固定时间和本地规则完全在 iPhone 上执行；只有自然语言交互才使用已配置的 AI 服务。")
                }

                Section("时间与频率") {
                    DatePicker(
                        "每日摘要时间",
                        selection: timeBinding(
                            hour: \.dailyBriefingHour,
                            minute: \.dailyBriefingMinute,
                            update: { settings, hour, minute in
                                settings.dailyBriefingHour = hour
                                settings.dailyBriefingMinute = minute
                            }
                        ),
                        displayedComponents: .hourAndMinute
                    )
                    Picker(
                        "上班前提醒",
                        selection: Binding(
                            get: { model.proactiveSettings.beforeShiftMinutes },
                            set: { value in
                                Task {
                                    await update {
                                        $0.beforeShiftMinutes = value
                                    }
                                }
                            }
                        )
                    ) {
                        ForEach([15, 30, 60, 90, 120], id: \.self) { minutes in
                            Text("提前 \(minutes) 分钟").tag(minutes)
                        }
                    }
                    Picker(
                        "每周总结日",
                        selection: Binding(
                            get: { model.proactiveSettings.weeklySummaryWeekday },
                            set: { value in
                                Task {
                                    await update {
                                        $0.weeklySummaryWeekday = value
                                    }
                                }
                            }
                        )
                    ) {
                        ForEach(1...7, id: \.self) { weekday in
                            Text(weekdayNames[weekday - 1]).tag(weekday)
                        }
                    }
                    DatePicker(
                        "每周总结时间",
                        selection: timeBinding(
                            hour: \.weeklySummaryHour,
                            minute: \.weeklySummaryMinute,
                            update: { settings, hour, minute in
                                settings.weeklySummaryHour = hour
                                settings.weeklySummaryMinute = minute
                            }
                        ),
                        displayedComponents: .hourAndMinute
                    )
                }

                Section {
                    ForEach(ProactiveTaskManager.tasks(from: model.proactiveSettings)) { task in
                        Toggle(
                            isOn: Binding(
                                get: { task.isEnabled },
                                set: { enabled in
                                    Task {
                                        await update {
                                            $0.setRule(task.id, enabled: enabled)
                                        }
                                    }
                                }
                            )
                        ) {
                            HStack(spacing: 10) {
                                Image(systemName: task.symbol)
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(AppTheme.primary)
                                    .frame(width: 22)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(task.title)
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundStyle(AppTheme.textPrimary)
                                    Text(task.scheduleText)
                                        .font(.system(size: 11, weight: .medium))
                                        .foregroundStyle(AppTheme.textSecondary)
                                }
                            }
                        }
                        .tint(AppTheme.primary)
                    }
                    .onDelete { offsets in
                        let tasks = ProactiveTaskManager.tasks(from: model.proactiveSettings)
                        let deleted = offsets.map { tasks[$0].id }
                        Task {
                            await update { settings in
                                deleted.forEach { settings.deleteRule($0) }
                            }
                        }
                    }

                    Toggle(
                        "休息日不主动提醒",
                        isOn: Binding(
                            get: { model.proactiveSettings.muteRestDayReminders },
                            set: { value in
                                Task {
                                    await update {
                                        $0.muteRestDayReminders = value
                                    }
                                }
                            }
                        )
                    )
                    .tint(AppTheme.primary)
                } header: {
                    Text("主动任务")
                } footer: {
                    Text("左滑任务可删除，关闭开关可暂停，重新开启即可恢复。")
                }

                Section {
                    HStack {
                        Label("有帮助", systemImage: "hand.thumbsup")
                        Spacer()
                        Text("\(positiveFeedbackCount)")
                            .foregroundStyle(AppTheme.primary)
                    }
                    HStack {
                        Label("不需要", systemImage: "hand.thumbsdown")
                        Spacer()
                        Text("\(negativeFeedbackCount)")
                            .foregroundStyle(AppTheme.coral)
                    }
                    Button("恢复默认主动设置") {
                        Task {
                            await update { $0 = .default }
                        }
                    }
                } header: {
                    Text("通知反馈")
                } footer: {
                    Text("通知上的“有帮助 / 不需要”反馈会降低低价值提醒频率，高优先级冲突和排班变化仍会保留。")
                }

                if let errorMessage {
                    Section {
                        ErrorBanner(message: errorMessage)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(AppTheme.background)
            .navigationTitle("主动服务")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }

    private var positiveFeedbackCount: Int {
        model.proactiveSettings.feedbackScores.values.filter { $0 > 0 }.reduce(0, +)
    }

    private var negativeFeedbackCount: Int {
        model.proactiveSettings.feedbackScores.values.filter { $0 < 0 }.reduce(0) { $0 + abs($1) }
    }

    private func timeBinding(
        hour: WritableKeyPath<ProactiveSettings, Int>,
        minute: WritableKeyPath<ProactiveSettings, Int>,
        update apply: @escaping (inout ProactiveSettings, Int, Int) -> Void
    ) -> Binding<Date> {
        Binding(
            get: {
                model.calendar.date(
                    bySettingHour: model.proactiveSettings[keyPath: hour],
                    minute: model.proactiveSettings[keyPath: minute],
                    second: 0,
                    of: model.today
                ) ?? model.today
            },
            set: { date in
                let components = model.calendar.dateComponents([.hour, .minute], from: date)
                let selectedHour = components.hour ?? 20
                let selectedMinute = components.minute ?? 30
                Task {
                    await update { settings in
                        apply(&settings, selectedHour, selectedMinute)
                    }
                }
            }
        )
    }

    @MainActor
    private func setEnabled(_ enabled: Bool) async {
        isWorking = true
        errorMessage = await model.setProactiveEnabled(enabled)
        isWorking = false
    }

    @MainActor
    private func update(_ change: (inout ProactiveSettings) -> Void) async {
        guard !isWorking else { return }
        isWorking = true
        errorMessage = await model.updateProactiveSettings(change)
        isWorking = false
    }
}
