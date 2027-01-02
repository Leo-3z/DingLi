import EventKit
import SwiftUI
import UIKit

struct SourcesView: View {
    @EnvironmentObject private var model: AppModel
    @State private var isShowingNotifications = false

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 22) {
                header
                syncStatus
                sourceSection

                switch model.settings.source {
                case .dingTalkCalDAV:
                    dingTalkSection
                case .systemCalendar:
                    systemCalendarSection
                case .demo:
                    EmptyView()
                case .local:
                    EmptyView()
                }

                attendanceSection
                themeSection
                preferenceSection
                notificationSection
                widgetSection
                privacyFooter
            }
            .padding(.horizontal, 20)
            .padding(.top, 10)
            .padding(.bottom, 36)
        }
        .scrollIndicators(.hidden)
        .background(AppTheme.background.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .onAppear {
            model.refreshSystemCalendars()
        }
        .sheet(isPresented: $isShowingNotifications) {
            ProactiveSettingsView()
                .environmentObject(model)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("设置")
                .font(.system(size: 30, weight: .bold, design: .rounded))
                .foregroundStyle(AppTheme.textPrimary)
            Text("同步、连接与桌面小组件")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(AppTheme.textSecondary)
        }
    }

    private var syncStatus: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(AppTheme.primary.opacity(0.12))
                    Image(systemName: sourceSymbol(model.settings.source))
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(AppTheme.primary)
                }
                .frame(width: 42, height: 42)

                VStack(alignment: .leading, spacing: 3) {
                    Text("当前数据源")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(AppTheme.textSecondary)
                    Text(model.activeSourceLabel)
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(AppTheme.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                Spacer(minLength: 8)
                if model.isSyncing {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(model.lastError == nil ? AppTheme.primary : AppTheme.coral)
                            .frame(width: 6, height: 6)
                        Text(model.lastError == nil ? "已连接" : "需处理")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(model.lastError == nil ? AppTheme.primary : AppTheme.coral)
                    }
                }
            }

            HStack {
                Text(lastSyncText)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(AppTheme.textSecondary)
                Spacer()
                if model.settings.source != .demo {
                    Text("\(model.snapshot.connectedCalendarCount) 个日历")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(AppTheme.textPrimary)
                }
            }

            Button {
                Task { await model.sync(force: true) }
            } label: {
                HStack(spacing: 8) {
                    if model.isSyncing {
                        ProgressView()
                            .tint(.white)
                            .controlSize(.small)
                    } else {
                        Image(systemName: "arrow.triangle.2.circlepath")
                    }
                    Text(model.isSyncing ? "正在同步" : "立即同步")
                }
            }
            .buttonStyle(PrimaryActionButtonStyle())
            .disabled(model.isSyncing)

            if let error = model.lastError, !error.isEmpty {
                ErrorBanner(message: error)
            }
        }
        .padding(16)
        .background(AppTheme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private var sourceSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: "数据源")
            VStack(spacing: 0) {
                sourceRow(
                    source: .dingTalkCalDAV,
                    symbol: "message.fill",
                    tint: AppTheme.blue,
                    title: "钉钉日历",
                    subtitle: dingTalkSubtitle
                )
                Divider().padding(.leading, 66)
                sourceRow(
                    source: .systemCalendar,
                    symbol: "calendar",
                    tint: AppTheme.coral,
                    title: "系统日历",
                    subtitle: systemSubtitle
                )
                Divider().padding(.leading, 66)
                sourceRow(
                    source: .demo,
                    symbol: "sparkles",
                    tint: AppTheme.gold,
                    title: "示例数据",
                    subtitle: "无需授权，直接预览全部功能"
                )
            }
            .background(AppTheme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
    }

    private func sourceRow(
        source: EventSourceKind,
        symbol: String,
        tint: Color,
        title: String,
        subtitle: String
    ) -> some View {
        Button {
            Task { await model.selectSource(source) }
        } label: {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(tint.opacity(0.12))
                    Image(systemName: symbol)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(tint)
                }
                .frame(width: 40, height: 40)

                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(AppTheme.textPrimary)
                    Text(subtitle)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(AppTheme.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                Spacer(minLength: 8)
                Image(systemName: model.settings.source == source ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(model.settings.source == source ? AppTheme.primary : AppTheme.textTertiary)
            }
            .padding(.horizontal, 13)
            .frame(minHeight: 64)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var dingTalkSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: "钉钉连接")
            VStack(alignment: .leading, spacing: 14) {
                if model.settings.calDAVUsername.isEmpty {
                    setupSteps
                    Button("配置钉钉 CalDAV") {
                        model.isShowingDingTalkSetup = true
                    }
                    .buttonStyle(PrimaryActionButtonStyle())
                } else {
                    HStack(spacing: 11) {
                        Image(systemName: "person.crop.circle.badge.checkmark")
                            .font(.system(size: 22, weight: .medium))
                            .foregroundStyle(AppTheme.primary)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(model.settings.calDAVUsername)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(AppTheme.textPrimary)
                                .lineLimit(1)
                            Text(calDAVHost)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(AppTheme.textSecondary)
                                .lineLimit(1)
                        }
                        Spacer()
                    }

                    HStack(spacing: 10) {
                        Button("重新配置") {
                            model.isShowingDingTalkSetup = true
                        }
                        .buttonStyle(SecondaryActionButtonStyle())

                        Button("断开连接") {
                            model.disconnectDingTalk()
                        }
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(AppTheme.coral)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(AppTheme.coral.opacity(0.08))
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                }
            }
            .padding(16)
            .background(AppTheme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
    }

    private var setupSteps: some View {
        VStack(alignment: .leading, spacing: 9) {
            setupStep(1, "打开钉钉的「日历 → 设置 → CalDAV 同步」")
            setupStep(2, "选择 Android 设备并生成专用用户名与密码")
            setupStep(3, "将服务器、用户名和密码填入钉历")
        }
    }

    private func setupStep(_ index: Int, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 9) {
            Text("\(index)")
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .frame(width: 20, height: 20)
                .background(AppTheme.primary)
                .clipShape(Circle())
            Text(text)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(AppTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var systemCalendarSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(
                title: "系统日历",
                detail: systemCalendarsDetail
            )
            VStack(alignment: .leading, spacing: 12) {
                switch model.systemAuthorizationStatus {
                case .fullAccess, .authorized:
                    if model.systemCalendars.isEmpty {
                        Text("没有读取到系统日历。请先在系统「日历」App 中添加日历账户。")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(AppTheme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        Text("关闭开关可排除不想显示在小组件中的日历。")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(AppTheme.textSecondary)
                        VStack(spacing: 0) {
                            ForEach(model.systemCalendars) { calendar in
                                Toggle(
                                    isOn: Binding(
                                        get: { model.isSystemCalendarSelected(calendar.id) },
                                        set: { _ in
                                            Task { await model.toggleSystemCalendar(calendar.id) }
                                        }
                                    )
                                ) {
                                    HStack(spacing: 10) {
                                        Circle()
                                            .fill(Color(hex: calendar.colorHex))
                                            .frame(width: 9, height: 9)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(calendar.title)
                                                .font(.system(size: 14, weight: .semibold))
                                                .foregroundStyle(AppTheme.textPrimary)
                                                .lineLimit(1)
                                            Text(calendar.sourceTitle)
                                                .font(.system(size: 11, weight: .medium))
                                                .foregroundStyle(AppTheme.textSecondary)
                                                .lineLimit(1)
                                        }
                                    }
                                }
                                .tint(AppTheme.primary)
                                .padding(.vertical, 9)
                                if calendar.id != model.systemCalendars.last?.id {
                                    Divider()
                                }
                            }
                        }
                    }

                case .notDetermined:
                    permissionPrompt(
                        title: "允许读取系统日历",
                        body: "授权后可读取已接入系统日历的钉钉、iCloud 与其他日程。",
                        buttonTitle: "授权并连接"
                    ) {
                        Task { _ = await model.requestSystemCalendarAccess() }
                    }

                case .denied, .restricted, .writeOnly:
                    permissionPrompt(
                        title: "需要完整日历权限",
                        body: "当前权限无法读取日程。请前往系统设置，将「日历」权限改为「完全访问」。",
                        buttonTitle: "前往系统设置"
                    ) {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    }

                @unknown default:
                    permissionPrompt(
                        title: "无法确认日历权限",
                        body: "请重新打开 App，或在系统设置中检查日历权限。",
                        buttonTitle: "前往系统设置"
                    ) {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    }
                }
            }
            .padding(16)
            .background(AppTheme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
    }

    private func permissionPrompt(
        title: String,
        body: String,
        buttonTitle: String,
        action: @escaping () -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(AppTheme.textPrimary)
            Text(body)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(AppTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Button(buttonTitle, action: action)
                .buttonStyle(SecondaryActionButtonStyle())
        }
    }

    private var attendanceSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: "考勤班次", detail: attendanceStatusText)
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(AppTheme.blue.opacity(0.12))
                        Image(systemName: "calendar.badge.clock")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(AppTheme.blue)
                    }
                    .frame(width: 40, height: 40)

                    VStack(alignment: .leading, spacing: 3) {
                        Text("钉钉每日排班")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(AppTheme.textPrimary)
                        Text(attendanceStatusText)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(AppTheme.textSecondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    Toggle(
                        "",
                        isOn: Binding(
                            get: { model.settings.attendance.isEnabled },
                            set: { enabled in
                                if enabled && !model.isAttendanceConfigured {
                                    model.isShowingShiftSetup = true
                                } else {
                                    model.setAttendanceEnabled(enabled)
                                }
                            }
                        )
                    )
                    .labelsHidden()
                    .tint(AppTheme.primary)
                    .disabled(model.settings.attendance.mode == .imageImport)
                }

                if let todayShift = model.shift(on: model.today),
                   model.settings.attendance.isEnabled || model.settings.source == .demo {
                    HStack(spacing: 10) {
                        ShiftBadgeView(shift: todayShift, height: 22)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("今日 · \(todayShift.name)")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(AppTheme.textPrimary)
                            Text(todayShift.timeSummary)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(AppTheme.textSecondary)
                                .lineLimit(1)
                        }
                        Spacer()
                    }
                    .padding(10)
                    .background(Color(hex: todayShift.badgeColorHex).opacity(0.07))
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }

                if model.isAttendanceConfigured {
                    HStack(spacing: 10) {
                        Button("重新配置") {
                            model.isShowingShiftSetup = true
                        }
                        .buttonStyle(SecondaryActionButtonStyle())

                        Button("断开排班") {
                            model.disconnectAttendance()
                        }
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(AppTheme.coral)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(AppTheme.coral.opacity(0.08))
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                } else {
                    Text(
                        model.settings.source == .demo
                            ? "示例数据已展示班次效果。连接钉钉考勤后会用真实排班替换示例。"
                            : "连接企业内部应用或 HTTPS 排班网关后，每天的班次会叠加到日历与桌面小组件。"
                    )
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(AppTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)

                    Button("配置钉钉排班") {
                        model.isShowingShiftSetup = true
                    }
                    .buttonStyle(SecondaryActionButtonStyle())
                }

                Button {
                    model.isShowingShiftOCRImport = true
                } label: {
                    Label(
                        model.settings.attendance.mode == .imageImport
                            ? "继续识别或编辑已导入班次"
                            : "识别图片 / 手动编辑班次",
                        systemImage: "text.viewfinder"
                    )
                }
                .buttonStyle(SecondaryActionButtonStyle())
            }
            .padding(16)
            .background(AppTheme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
    }

    private var attendanceStatusText: String {
        if model.isAttendanceConfigured {
            let mode = model.settings.attendance.mode.title
            return model.settings.attendance.isEnabled ? "已启用 · \(mode)" : "已配置 · 未启用"
        }
        return model.settings.source == .demo ? "示例预览" : "未配置"
    }

    private var themeSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: "主题配色", detail: model.settings.theme.title)
            ScrollView(.horizontal) {
                HStack(spacing: 10) {
                    ForEach(AppThemeKind.allCases) { theme in
                        let selected = model.settings.theme == theme
                        Button {
                            model.updateTheme(theme)
                        } label: {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack(spacing: 4) {
                                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                                        .fill(Color(hex: theme.primaryHex))
                                        .frame(width: 28, height: 10)
                                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                                        .fill(Color(hex: theme.secondaryHex))
                                        .frame(width: 16, height: 10)
                                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                                        .fill(Color(hex: theme.contactAccentHex))
                                        .frame(width: 10, height: 10)
                                }

                                HStack(spacing: 5) {
                                    Text(theme.title)
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(AppTheme.textPrimary)
                                    if selected {
                                        Image(systemName: "checkmark.circle.fill")
                                            .font(.system(size: 12, weight: .semibold))
                                            .foregroundStyle(Color(hex: theme.primaryHex))
                                    }
                                }

                                Text(theme.primaryHex)
                                    .font(.system(size: 9, weight: .medium, design: .monospaced))
                                    .foregroundStyle(AppTheme.textSecondary)
                            }
                            .padding(10)
                            .frame(width: 96, height: 70, alignment: .leading)
                            .background(
                                selected
                                    ? Color(hex: theme.primaryHex).opacity(0.10)
                                    : AppTheme.surface
                            )
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .stroke(
                                        selected
                                            ? Color(hex: theme.primaryHex).opacity(0.55)
                                            : AppTheme.separator.opacity(0.25),
                                        lineWidth: selected ? 1 : 0.5
                                    )
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 1)
            }
            .scrollIndicators(.hidden)
        }
    }

    private var preferenceSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: "显示偏好")
            VStack(spacing: 0) {
                Toggle(
                    isOn: Binding(
                        get: { model.settings.weekStartsOnMonday },
                        set: { model.updatePreferences(weekStartsOnMonday: $0) }
                    )
                ) {
                    preferenceLabel(
                        symbol: "calendar.badge.clock",
                        title: "一周从周一开始",
                        subtitle: "同时影响主应用和桌面小组件"
                    )
                }
                .tint(AppTheme.primary)
                .padding(.vertical, 12)

                Divider()

                Toggle(
                    isOn: Binding(
                        get: { model.settings.showsAllDayEvents },
                        set: { model.updatePreferences(showsAllDayEvents: $0) }
                    )
                ) {
                    preferenceLabel(
                        symbol: "sun.max",
                        title: "显示全天日程",
                        subtitle: "假期、发版窗口等全天事项"
                    )
                }
                .tint(AppTheme.primary)
                .padding(.vertical, 12)
            }
            .padding(.horizontal, 14)
            .background(AppTheme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
    }

    private func preferenceLabel(symbol: String, title: String, subtitle: String) -> some View {
        HStack(spacing: 11) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(AppTheme.primary)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(AppTheme.textPrimary)
                Text(subtitle)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(AppTheme.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
    }

    private var notificationSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(
                title: "主动服务",
                detail: model.proactiveSettings.isEnabled
                    ? "已开启 · \(formattedNotificationTime)"
                    : "未开启"
            )
            Button {
                isShowingNotifications = true
            } label: {
                HStack(spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(AppTheme.gold.opacity(0.12))
                        Image(systemName: "bell.badge")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(AppTheme.gold)
                    }
                    .frame(width: 40, height: 40)

                    VStack(alignment: .leading, spacing: 3) {
                        Text("主动 Agent 与提醒")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(AppTheme.textPrimary)
                        Text("每日摘要、上班前提醒、变化检测与周总结")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(AppTheme.textSecondary)
                    }
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(AppTheme.textTertiary)
                }
                .padding(13)
                .background(AppTheme.surface)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(.plain)
        }
    }

    private var formattedNotificationTime: String {
        String(
            format: "%02d:%02d",
            model.proactiveSettings.dailyBriefingHour,
            model.proactiveSettings.dailyBriefingMinute
        )
    }

    private var widgetSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: "桌面小组件")
            HStack(alignment: .center, spacing: 14) {
                VStack(spacing: 2) {
                    Text(DingLiDateFormatter.shortWeekday(model.today, calendar: model.calendar))
                        .font(.system(size: 9, weight: .semibold))
                    Text("\(model.calendar.component(.day, from: model.today))")
                        .font(.system(size: 23, weight: .bold, design: .rounded))
                    HStack(spacing: 3) {
                        Circle().fill(AppTheme.coral).frame(width: 4, height: 4)
                        Circle().fill(AppTheme.primary).frame(width: 4, height: 4)
                    }
                }
                .foregroundStyle(.white)
                .frame(width: 66, height: 66)
                .background(AppTheme.primary)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

                VStack(alignment: .leading, spacing: 5) {
                    Text(model.events(on: model.today).first?.title ?? "今天没有日程")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(AppTheme.textPrimary)
                        .lineLimit(1)
                    Text("长按主屏幕 → 添加小组件 → 搜索「钉历」")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(AppTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(AppTheme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
    }

    private var privacyFooter: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "lock.shield")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(AppTheme.primary)
            Text("钉钉专用密码仅保存在本机 Keychain。小组件读取 App Group 中的只读日程快照，不会直接访问账号凭据。")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(AppTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 2)
    }

    private var dingTalkSubtitle: String {
        model.settings.calDAVUsername.isEmpty ? "使用 CalDAV 专用凭据直连" : "已配置 · \(model.settings.calDAVUsername)"
    }

    private var systemSubtitle: String {
        switch model.systemAuthorizationStatus {
        case .fullAccess, .authorized:
            return "已授权 · \(model.systemCalendars.count) 个日历"
        case .notDetermined:
            return "读取已接入系统日历的钉钉日程"
        default:
            return "需要完整日历权限"
        }
    }

    private var systemCalendarsDetail: String? {
        switch model.systemAuthorizationStatus {
        case .fullAccess, .authorized:
            return "\(model.systemCalendars.count) 个可用"
        default:
            return nil
        }
    }

    private var calDAVHost: String {
        URL(string: model.settings.calDAVServer)?.host ?? model.settings.calDAVServer
    }

    private var lastSyncText: String {
        guard model.snapshot.generatedAt != .distantPast else {
            return "尚未完成同步"
        }
        let interval = max(0, Date().timeIntervalSince(model.snapshot.generatedAt))
        if interval < 60 {
            return "刚刚更新 · \(model.snapshot.events.count) 项日程"
        }
        if interval < 3_600 {
            return "\(Int(interval / 60)) 分钟前更新 · \(model.snapshot.events.count) 项日程"
        }
        return "\(DingLiDateFormatter.monthDay(model.snapshot.generatedAt)) \(DingLiDateFormatter.time(model.snapshot.generatedAt)) 更新"
    }

    private func sourceSymbol(_ source: EventSourceKind) -> String {
        switch source {
        case .demo:
            return "sparkles"
        case .dingTalkCalDAV:
            return "message.fill"
        case .systemCalendar:
            return "calendar"
        case .local:
            return "calendar.badge.plus"
        }
    }
}
