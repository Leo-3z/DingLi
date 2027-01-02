import SwiftUI

struct NotificationSettingsView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    @State private var isEnabled = false
    @State private var notificationTime = Date()
    @State private var errorMessage: String?
    @State private var isWorking = false
    @State private var didLoad = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle(
                        "每日排班通知",
                        isOn: Binding(
                            get: { isEnabled },
                            set: { enabled in
                                isEnabled = enabled
                                Task { await updateEnabled(enabled) }
                            }
                        )
                    )
                    .tint(AppTheme.primary)
                    .disabled(isWorking)

                    DatePicker(
                        "通知时间",
                        selection: $notificationTime,
                        displayedComponents: .hourAndMinute
                    )
                    .disabled(!isEnabled || isWorking)
                    .onChange(of: notificationTime) { _, _ in
                        guard didLoad, isEnabled else {
                            return
                        }
                        Task { await updateTime() }
                    }
                } header: {
                    Text("主动通知")
                } footer: {
                    Text("首次开启时会申请系统通知权限。通知由 iOS 本地调度，不需要后台定时任务在精确时间唤醒 App。")
                }

                Section("通知内容预览") {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(ShiftNotificationPlanner.title)
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(AppTheme.textPrimary)
                        Text(previewBody)
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(AppTheme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.vertical, 4)
                }

                if let errorMessage {
                    Section {
                        ErrorBanner(message: errorMessage)
                            .listRowInsets(EdgeInsets())
                            .listRowBackground(Color.clear)
                    }
                }

                Section {
                    Label(
                        "通知始终读取“手动覆盖优先”的最终排班。修改班次或同步钉钉后会重新安排通知。",
                        systemImage: "bell.badge"
                    )
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(AppTheme.textSecondary)
                }
            }
            .scrollContentBackground(.hidden)
            .background(AppTheme.background)
            .navigationTitle("通知设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
            .onAppear {
                guard !didLoad else { return }
                didLoad = true
                let settings = model.notificationSettings
                isEnabled = settings.isEnabled
                notificationTime = model.calendar.date(
                    bySettingHour: settings.hour,
                    minute: settings.minute,
                    second: 0,
                    of: model.today
                ) ?? model.today
            }
        }
    }

    private var previewBody: String {
        ShiftNotificationPlanner.body(
            for: model.today,
            snapshot: model.finalScheduleSnapshot,
            calendar: model.calendar
        )
    }

    @MainActor
    private func updateEnabled(_ enabled: Bool) async {
        guard !isWorking else { return }
        isWorking = true
        errorMessage = nil
        let error = await model.setDailyShiftNotifications(enabled: enabled)
        isEnabled = model.notificationSettings.isEnabled
        errorMessage = error
        isWorking = false
    }

    @MainActor
    private func updateTime() async {
        guard !isWorking else { return }
        isWorking = true
        errorMessage = nil
        let components = model.calendar.dateComponents(
            [.hour, .minute],
            from: notificationTime
        )
        let error = await model.updateDailyShiftNotificationTime(
            hour: components.hour ?? 20,
            minute: components.minute ?? 30
        )
        errorMessage = error
        isWorking = false
    }
}
