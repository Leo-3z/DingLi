import BackgroundTasks
import EventKit
import Foundation
import SwiftUI
import WidgetKit

@MainActor
final class AppModel: ObservableObject {
    @Published var settings: AppSettings
    @Published var snapshot: CalendarSnapshot
    @Published var today: Date
    @Published var selectedDate: Date
    @Published var displayedMonth: Date
    @Published var isSyncing = false
    @Published var lastError: String?
    @Published var actionMessage: String?
    @Published var systemCalendars: [SystemCalendarInfo] = []
    @Published var systemAuthorizationStatus: EKAuthorizationStatus
    @Published var isShowingDingTalkSetup = false
    @Published var isShowingShiftSetup = false
    @Published var isShowingShiftOCRImport = false
    @Published var selectedEvent: CalendarEvent?
    @Published var selectedShift: AttendanceShift?
    @Published private(set) var shiftOverrides: [LocalShiftOverride]
    @Published private(set) var notificationSettings: DailyShiftNotificationSettings
    @Published private(set) var proactiveSettings: ProactiveSettings

    private let sharedStore: SharedStore
    private let eventKitService: EventKitService
    private let calDAVService: CalDAVService
    private let shiftService: DingTalkShiftService
    private let notificationCoordinator: ShiftNotificationCoordinator
    private let proactiveSettingsStore: ProactiveSettingsStoring
    private let proactiveCoordinator: ProactiveAgentCoordinator
    private var pendingScheduleChanges: [ScheduleChange] = []

    init(
        sharedStore: SharedStore = .shared,
        eventKitService: EventKitService? = nil,
        calDAVService: CalDAVService = CalDAVService(),
        shiftService: DingTalkShiftService = DingTalkShiftService(),
        notificationCoordinator: ShiftNotificationCoordinator = ShiftNotificationCoordinator(
            center: UNShiftNotificationScheduler()
        ),
        proactiveSettingsStore: ProactiveSettingsStoring = UserDefaultsProactiveSettingsStore(),
        proactiveCoordinator: ProactiveAgentCoordinator = ProactiveAgentCoordinator(
            center: UNProactiveNotificationScheduler()
        )
    ) {
        self.sharedStore = sharedStore
        let resolvedEventKitService = eventKitService ?? EventKitService()
        self.eventKitService = resolvedEventKitService
        self.calDAVService = calDAVService
        self.shiftService = shiftService
        self.notificationCoordinator = notificationCoordinator
        self.proactiveSettingsStore = proactiveSettingsStore
        self.proactiveCoordinator = proactiveCoordinator
        shiftOverrides = sharedStore.loadShiftOverrides()
        notificationSettings = notificationCoordinator.settings()
        proactiveSettings = proactiveSettingsStore.load()

        let savedSettings = sharedStore.loadSettings()
        settings = savedSettings
        AppTheme.use(savedSettings.theme)
        let savedSnapshot = sharedStore.loadSnapshot()
        if savedSnapshot.generatedAt == .distantPast {
            let demo = DemoData.snapshot()
            snapshot = demo
            sharedStore.saveSnapshot(demo)
        } else {
            snapshot = savedSnapshot
        }
        let now = Date()
        today = now
        selectedDate = now
        displayedMonth = now
        systemAuthorizationStatus = resolvedEventKitService.authorizationStatus
        systemCalendars = resolvedEventKitService.calendars()
        lastError = savedSnapshot.lastError
    }

    var calendar: Calendar {
        Calendar.dingLi(firstWeekday: settings.weekStartsOnMonday ? 2 : 1)
    }

    var sortedEvents: [CalendarEvent] {
        snapshot.sortedEvents
    }

    var selectedDateEvents: [CalendarEvent] {
        events(on: selectedDate)
    }

    var activeSourceLabel: String {
        switch settings.source {
        case .demo:
            return "示例日历"
        case .dingTalkCalDAV:
            return settings.calDAVUsername.nilIfBlank ?? "钉钉日历"
        case .systemCalendar:
            let count = selectedCalendarIDs?.count ?? systemCalendars.count
            return count == 1 ? "系统日历 · 1 个日历" : "系统日历 · \(count) 个日历"
        case .local:
            return "钉历本地日程"
        }
    }

    var selectedCalendarIDs: [String]? {
        if let selected = settings.selectedSystemCalendarIDs {
            return selected
        }
        return nil
    }

    func bootstrap() async {
        let didChangeDay = refreshToday()
        systemAuthorizationStatus = eventKitService.authorizationStatus
        systemCalendars = eventKitService.calendars()

        if didChangeDay {
            await sync(force: true)
            return
        }

        if snapshot.source == settings.source,
           Date().timeIntervalSince(snapshot.generatedAt) < 300 {
            await refreshShiftNotifications()
            return
        }

        switch settings.source {
        case .demo:
            await sync(force: true)
        case .systemCalendar:
            if eventKitService.hasReadAccess {
                await sync(force: true)
            }
        case .dingTalkCalDAV:
            if KeychainStore.loadPassword(account: KeychainStore.calDAVPasswordAccount) != nil {
                await sync(force: true)
            }
        case .local:
            await sync(force: true)
        }
        await refreshShiftNotifications()
    }

    func sync(force: Bool = false) async {
        guard !isSyncing else {
            return
        }
        if !force,
           snapshot.source == settings.source,
           Date().timeIntervalSince(snapshot.generatedAt) < 300 {
            return
        }

        isSyncing = true
        defer { isSyncing = false }
        await performSync()
    }

    func selectSource(_ source: EventSourceKind) async {
        guard source != settings.source || snapshot.source != source else {
            return
        }

        switch source {
        case .demo:
            settings.source = .demo
            sharedStore.saveSettings(settings)
            lastError = nil
            await sync(force: true)

        case .local:
            return

        case .systemCalendar:
            if !eventKitService.hasReadAccess {
                let granted = await requestSystemCalendarAccess()
                guard granted else {
                    return
                }
            }
            systemCalendars = eventKitService.calendars()
            settings.source = .systemCalendar
            sharedStore.saveSettings(settings)
            lastError = nil
            await sync(force: true)

        case .dingTalkCalDAV:
            guard KeychainStore.loadPassword(account: KeychainStore.calDAVPasswordAccount) != nil else {
                isShowingDingTalkSetup = true
                return
            }
            settings.source = .dingTalkCalDAV
            sharedStore.saveSettings(settings)
            lastError = nil
            await sync(force: true)
        }
    }

    @discardableResult
    func requestSystemCalendarAccess() async -> Bool {
        do {
            let granted = try await eventKitService.requestFullAccess()
            systemAuthorizationStatus = eventKitService.authorizationStatus
            guard granted else {
                lastError = EventKitServiceError.accessDenied.localizedDescription
                return false
            }
            systemCalendars = eventKitService.calendars()
            if settings.selectedSystemCalendarIDs == nil {
                settings.selectedSystemCalendarIDs = nil
            }
            sharedStore.saveSettings(settings)
            await sync(force: true)
            return true
        } catch {
            systemAuthorizationStatus = eventKitService.authorizationStatus
            lastError = error.localizedDescription
            return false
        }
    }

    func refreshSystemCalendars() {
        systemAuthorizationStatus = eventKitService.authorizationStatus
        systemCalendars = eventKitService.calendars()
    }

    func isSystemCalendarSelected(_ identifier: String) -> Bool {
        guard let selected = settings.selectedSystemCalendarIDs else {
            return true
        }
        return selected.contains(identifier)
    }

    func toggleSystemCalendar(_ identifier: String) async {
        var selected = settings.selectedSystemCalendarIDs ?? systemCalendars.map(\.id)
        if let index = selected.firstIndex(of: identifier) {
            selected.remove(at: index)
        } else {
            selected.append(identifier)
        }
        settings.selectedSystemCalendarIDs = selected == systemCalendars.map(\.id) ? nil : selected
        sharedStore.saveSettings(settings)
        await sync(force: true)
    }

    func savedDingTalkPassword() -> String {
        KeychainStore.loadPassword(account: KeychainStore.calDAVPasswordAccount) ?? ""
    }

    func connectDingTalk(server: String, username: String, password: String) async -> String? {
        let trimmedServer = server.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedUsername = username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedUsername.isEmpty, !password.isEmpty else {
            return CalDAVError.missingCredentials.localizedDescription
        }

        let configuration = CalDAVConfiguration(
            server: trimmedServer,
            username: trimmedUsername,
            password: password
        )
        do {
            _ = try await calDAVService.testConnection(configuration)
            try KeychainStore.save(
                password: password,
                account: KeychainStore.calDAVPasswordAccount
            )
            settings.calDAVServer = trimmedServer
            settings.calDAVUsername = trimmedUsername
            settings.source = .dingTalkCalDAV
            sharedStore.saveSettings(settings)
            lastError = nil
            await sync(force: true)
            return lastError
        } catch {
            return error.localizedDescription
        }
    }

    func disconnectDingTalk() {
        KeychainStore.deletePassword(account: KeychainStore.calDAVPasswordAccount)
        settings.calDAVUsername = ""
        sharedStore.saveSettings(settings)
        if settings.source == .dingTalkCalDAV {
            settings.source = .demo
            sharedStore.saveSettings(settings)
            Task { await sync(force: true) }
        }
    }

    func updatePreferences(weekStartsOnMonday: Bool? = nil, showsAllDayEvents: Bool? = nil) {
        if let weekStartsOnMonday {
            settings.weekStartsOnMonday = weekStartsOnMonday
        }
        if let showsAllDayEvents {
            settings.showsAllDayEvents = showsAllDayEvents
        }
        sharedStore.saveSettings(settings)
    }

    func updateTheme(_ theme: AppThemeKind) {
        settings.theme = theme
        AppTheme.use(theme)
        sharedStore.saveSettings(settings)
        WidgetCenter.shared.reloadAllTimelines()
    }

    @discardableResult
    func refreshToday(forceSelection: Bool = false) -> Bool {
        let now = Date()
        let previousToday = today
        let dayChanged = !calendar.isSameDay(previousToday, now)
        let wasViewingToday = calendar.isSameDay(selectedDate, previousToday)
        today = now

        if forceSelection || (dayChanged && wasViewingToday) {
            selectedDate = now
            displayedMonth = now
        } else if dayChanged && calendar.isSameDay(displayedMonth, previousToday) {
            displayedMonth = now
        }
        return dayChanged
    }

    func events(on date: Date) -> [CalendarEvent] {
        let targetCalendar = calendar
        return sortedEvents.filter { event in
            if !settings.showsAllDayEvents && event.isAllDay {
                return false
            }
            return event.occurs(on: date, calendar: targetCalendar)
        }
    }

    func dots(on date: Date) -> [String] {
        let targetCalendar = calendar
        var colors: [String] = []
        for event in sortedEvents where event.occurs(on: date, calendar: targetCalendar) {
            if !colors.contains(event.colorHex) {
                colors.append(event.colorHex)
            }
            if colors.count == 3 {
                break
            }
        }
        return colors
    }

    func event(withID id: String) -> CalendarEvent? {
        sortedEvents.first { $0.id == id }
    }

    var isAttendanceConfigured: Bool {
        guard settings.attendance.hasIdentity else {
            return false
        }
        switch settings.attendance.mode {
        case .direct:
            return KeychainStore.loadPassword(
                account: KeychainStore.attendanceAccessTokenAccount
            )?.isEmpty == false
        case .gateway:
            return !settings.attendance.gatewayEndpoint
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .isEmpty
        case .imageImport:
            return !snapshot.attendanceShifts.isEmpty
        }
    }

    var finalScheduleSnapshot: CalendarSnapshot {
        var resolved = snapshot
        resolved.attendanceShifts = ShiftOverrideResolver.resolve(
            rawShifts: snapshot.attendanceShifts,
            overrides: shiftOverrides,
            calendar: calendar
        )
        return resolved
    }

    func rawShift(on date: Date) -> AttendanceShift? {
        let targetCalendar = calendar
        return snapshot.attendanceShifts.first {
            targetCalendar.isSameDay($0.date, date)
        }
    }

    func shift(on date: Date) -> AttendanceShift? {
        if let override = shiftOverride(on: date) {
            return override.shift
        }
        return rawShift(on: date)
    }

    func shiftOverride(on date: Date) -> LocalShiftOverride? {
        ShiftOverrideResolver.override(
            on: date,
            overrides: shiftOverrides,
            calendar: calendar
        )
    }

    func hasShiftOverride(on date: Date) -> Bool {
        shiftOverride(on: date) != nil
    }

    @discardableResult
    func applyShiftOverride(on date: Date, preset: ShiftPreset) -> String? {
        let key = LocalShiftOverrideFactory.dateKey(date, calendar: calendar)
        let override = LocalShiftOverrideFactory.make(
            date: date,
            preset: preset,
            rawShifts: snapshot.attendanceShifts,
            calendar: calendar
        )
        var updated = shiftOverrides.filter {
            LocalShiftOverrideFactory.dateKey($0.date, calendar: calendar) != key
        }
        updated.append(override)
        updated.sort { $0.date < $1.date }
        shiftOverrides = updated
        sharedStore.saveShiftOverrides(updated)
        WidgetCenter.shared.reloadAllTimelines()
        Task { await refreshShiftNotifications() }
        return nil
    }

    @discardableResult
    func restoreShiftOverride(on date: Date) -> String? {
        guard shiftOverride(on: date) != nil else {
            return "这一天没有手动修改"
        }
        let key = LocalShiftOverrideFactory.dateKey(date, calendar: calendar)
        shiftOverrides.removeAll {
            LocalShiftOverrideFactory.dateKey($0.date, calendar: calendar) == key
        }
        sharedStore.saveShiftOverrides(shiftOverrides)
        WidgetCenter.shared.reloadAllTimelines()
        Task { await refreshShiftNotifications() }
        return nil
    }

    @discardableResult
    func updateShiftOverrideSegments(
        on date: Date,
        segments: [AttendanceShiftSegment]
    ) -> String? {
        guard var override = shiftOverride(on: date),
              !override.shift.isRestDay else {
            return "休息日没有可调整的班次时段"
        }
        let shift = override.shift
        let totalMinutes = segments.compactMap(\.durationMinutes).reduce(0, +)
        let updatedShift = AttendanceShift(
            id: shift.id,
            date: shift.date,
            name: shift.name,
            shiftID: shift.shiftID,
            segments: segments,
            rests: shift.rests,
            workMinutes: totalMinutes > 0 ? totalMinutes : shift.workMinutes,
            isRestDay: false,
            sourceLabel: "手动调整",
            syncedAt: Date()
        )
        override = LocalShiftOverride(
            id: override.id,
            date: override.date,
            shift: updatedShift,
            createdAt: override.createdAt
        )
        let key = LocalShiftOverrideFactory.dateKey(date, calendar: calendar)
        shiftOverrides = shiftOverrides.map {
            LocalShiftOverrideFactory.dateKey($0.date, calendar: calendar) == key
                ? override
                : $0
        }
        sharedStore.saveShiftOverrides(shiftOverrides)
        WidgetCenter.shared.reloadAllTimelines()
        Task { await refreshShiftNotifications() }
        return nil
    }

    func refreshShiftNotifications() async {
        await proactiveCoordinator.refresh(
            settings: proactiveSettings,
            snapshot: finalScheduleSnapshot,
            changes: pendingScheduleChanges,
            calendar: calendar
        )
        pendingScheduleChanges = []
    }

    @discardableResult
    func setProactiveEnabled(_ enabled: Bool) async -> String? {
        if enabled, !proactiveSettings.isEnabled {
            let granted = await proactiveCoordinator.requestEnable()
            guard granted else {
                return "通知权限未开启，请前往系统设置允许钉历发送通知"
            }
        }
        proactiveSettings.isEnabled = enabled
        proactiveSettingsStore.save(proactiveSettings)
        await refreshShiftNotifications()
        return nil
    }

    @discardableResult
    func updateProactiveSettings(
        _ update: (inout ProactiveSettings) -> Void
    ) async -> String? {
        var next = proactiveSettings
        let wasEnabled = next.isEnabled
        update(&next)
        if next.isEnabled && !wasEnabled {
            let granted = await proactiveCoordinator.requestEnable()
            guard granted else {
                return "通知权限未开启，请前往系统设置允许钉历发送通知"
            }
        }
        proactiveSettings = next
        proactiveSettingsStore.save(next)
        await refreshShiftNotifications()
        return nil
    }

    func applyProactiveChanges(
        _ changes: [ProactiveNaturalLanguageSettings.Change]
    ) async -> (summary: [String], error: String?) {
        var next = proactiveSettings
        let summaries = ProactiveNaturalLanguageSettings.apply(changes, to: &next)
        guard !summaries.isEmpty else {
            return ([], "没有识别到可执行的主动服务设置")
        }
        if next.isEnabled && !proactiveSettings.isEnabled {
            let granted = await proactiveCoordinator.requestEnable()
            guard granted else {
                return ([], "通知权限未开启，请前往系统设置允许钉历发送通知")
            }
        }
        proactiveSettings = next
        proactiveSettingsStore.save(next)
        await refreshShiftNotifications()
        return (summaries, nil)
    }

    func recordProactiveFeedback(category: String, helpful: Bool) {
        guard let kind = ProactiveRuleKind(rawValue: category) else {
            return
        }
        let current = proactiveSettings.feedbackScores[kind.rawValue] ?? 0
        proactiveSettings.feedbackScores[kind.rawValue] = min(
            5,
            max(-5, current + (helpful ? 1 : -1))
        )
        proactiveSettingsStore.save(proactiveSettings)
        Task { await refreshShiftNotifications() }
    }

    func proactiveSettingsSummary() -> String {
        ProactiveNaturalLanguageSettings.summary(of: proactiveSettings)
    }

    @discardableResult
    func setDailyShiftNotifications(enabled: Bool) async -> String? {
        let result = await notificationCoordinator.setEnabled(
            enabled,
            snapshot: finalScheduleSnapshot,
            calendar: calendar
        )
        notificationSettings = notificationCoordinator.settings()
        switch result {
        case .success:
            return nil
        case .permissionDenied:
            return "通知权限未开启，请前往系统设置允许钉历发送通知"
        case .failed:
            return "无法更新本地通知，请稍后重试"
        }
    }

    @discardableResult
    func updateDailyShiftNotificationTime(hour: Int, minute: Int) async -> String? {
        let result = await notificationCoordinator.updateTime(
            hour: hour,
            minute: minute,
            snapshot: finalScheduleSnapshot,
            calendar: calendar
        )
        notificationSettings = notificationCoordinator.settings()
        return result == .success ? nil : "无法更新通知时间"
    }

    func openDate(_ date: Date) {
        let day = calendar.startOfDay(for: date)
        selectedDate = day
        displayedMonth = day
        refreshToday()
    }

    func savedAttendanceAccessToken() -> String {
        KeychainStore.loadPassword(
            account: KeychainStore.attendanceAccessTokenAccount
        ) ?? ""
    }

    func savedAttendanceGatewayToken() -> String {
        KeychainStore.loadPassword(
            account: KeychainStore.attendanceGatewayTokenAccount
        ) ?? ""
    }

    func setAttendanceEnabled(_ enabled: Bool) {
        guard settings.attendance.mode != .imageImport else {
            return
        }
        guard !enabled || isAttendanceConfigured else {
            isShowingShiftSetup = true
            return
        }
        settings.attendance.isEnabled = enabled
        sharedStore.saveSettings(settings)
        if enabled {
            Task { await sync(force: true) }
        } else if settings.source != .demo {
            snapshot.attendanceShifts = []
            snapshot.lastError = nil
            lastError = nil
            sharedStore.saveSnapshot(snapshot)
            WidgetCenter.shared.reloadAllTimelines()
        } else {
            snapshot.lastError = nil
            lastError = nil
            sharedStore.saveSnapshot(snapshot)
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

    func connectAttendance(
        mode: AttendanceSyncMode,
        userID: String,
        operatorUserID: String,
        gatewayEndpoint: String,
        accessToken: String,
        gatewayToken: String
    ) async -> String? {
        let trimmedUserID = userID.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedOperator = operatorUserID.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedEndpoint = gatewayEndpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedAccessToken = accessToken.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedGatewayToken = gatewayToken.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !trimmedUserID.isEmpty, !trimmedOperator.isEmpty else {
            return DingTalkShiftError.missingConfiguration.localizedDescription
        }
        guard mode != .imageImport else {
            return "图片识别班次请在识别页面保存"
        }
        if mode == .direct, trimmedAccessToken.isEmpty {
            return "请填写企业应用的 access_token"
        }
        if mode == .gateway, trimmedEndpoint.isEmpty {
            return DingTalkShiftError.invalidEndpoint.localizedDescription
        }

        let candidate = AttendanceSettings(
            isEnabled: true,
            mode: mode,
            userID: trimmedUserID,
            operatorUserID: trimmedOperator,
            gatewayEndpoint: trimmedEndpoint
        )
        let configuration = AttendanceSyncConfiguration(
            settings: candidate,
            accessToken: trimmedAccessToken,
            gatewayToken: trimmedGatewayToken.isEmpty ? nil : trimmedGatewayToken
        )

        do {
            _ = try await shiftService.testConnection(
                configuration: configuration,
                calendar: calendar
            )
            switch mode {
            case .direct:
                try KeychainStore.save(
                    password: trimmedAccessToken,
                    account: KeychainStore.attendanceAccessTokenAccount
                )
                KeychainStore.deletePassword(
                    account: KeychainStore.attendanceGatewayTokenAccount
                )
            case .gateway:
                if trimmedGatewayToken.isEmpty {
                    KeychainStore.deletePassword(
                        account: KeychainStore.attendanceGatewayTokenAccount
                    )
                } else {
                    try KeychainStore.save(
                        password: trimmedGatewayToken,
                        account: KeychainStore.attendanceGatewayTokenAccount
                    )
                }
                KeychainStore.deletePassword(
                    account: KeychainStore.attendanceAccessTokenAccount
                )
            case .imageImport:
                return "图片识别班次请在识别页面保存"
            }
            settings.attendance = candidate
            sharedStore.saveSettings(settings)
            lastError = nil
            await sync(force: true)
            return lastError
        } catch {
            return error.localizedDescription
        }
    }

    func disconnectAttendance() {
        KeychainStore.deletePassword(
            account: KeychainStore.attendanceAccessTokenAccount
        )
        KeychainStore.deletePassword(
            account: KeychainStore.attendanceGatewayTokenAccount
        )
        settings.attendance = .default
        sharedStore.saveSettings(settings)
        snapshot.attendanceShifts = settings.source == .demo
            ? DemoData.makeAttendanceShifts()
            : []
        snapshot.lastError = nil
        lastError = nil
        sharedStore.saveSnapshot(snapshot)
        WidgetCenter.shared.reloadAllTimelines()
    }

    func importAttendanceShifts(
        _ shifts: [AttendanceShift],
        replacingExistingImageImport: Bool = false
    ) {
        guard !shifts.isEmpty else {
            actionMessage = "没有可保存的班次"
            return
        }
        let importedDays = Set(shifts.map { calendar.startOfDay(for: $0.date).timeIntervalSince1970 })
        var merged = snapshot.attendanceShifts.filter { shift in
            if replacingExistingImageImport && shift.sourceLabel == "图片识别" {
                return false
            }
            return !importedDays.contains(calendar.startOfDay(for: shift.date).timeIntervalSince1970)
        }
        merged.append(contentsOf: shifts)
        merged.sort { $0.date < $1.date }
        snapshot.attendanceShifts = merged
        snapshot.lastError = nil
        settings.attendance.mode = .imageImport
        settings.attendance.isEnabled = true
        lastError = nil
        sharedStore.saveSettings(settings)
        sharedStore.saveSnapshot(snapshot)
        WidgetCenter.shared.reloadAllTimelines()
        actionMessage = "已保存 \(shifts.count) 天班次，并更新日历与小组件"
    }

    @discardableResult
    func saveLocalEvent(_ event: CalendarEvent) async -> String? {
        let normalized: CalendarEvent
        switch LocalEventStore.normalize(event, calendar: calendar) {
        case let .success(value):
            normalized = value
        case .failure(.missingTitle):
            return "请填写日程标题"
        case .failure(.invalidRange):
            return "结束时间必须晚于开始时间"
        }
        if let reminder = normalized.reminderMinutesBefore, reminder >= 0 {
            guard await EventReminderScheduler.requestAuthorizationIfNeeded() else {
                return "通知权限未开启，无法为这个日程设置提醒"
            }
        }

        snapshot = LocalEventStore.upsert(normalized, in: snapshot)
        sharedStore.saveSnapshot(snapshot)
        WidgetCenter.shared.reloadAllTimelines()

        var reminderError: String?
        do {
            try await EventReminderScheduler.schedule(for: normalized, calendar: calendar)
        } catch {
            reminderError = "日程已保存，但提醒安排失败"
        }
        await refreshShiftNotifications()
        return reminderError
    }

    func deleteLocalEvent(_ event: CalendarEvent) {
        guard event.source == .local else {
            return
        }
        snapshot = LocalEventStore.delete(eventID: event.id, from: snapshot)
        sharedStore.saveSnapshot(snapshot)
        WidgetCenter.shared.reloadAllTimelines()
        Task {
            await EventReminderScheduler.cancel(eventID: event.id)
            await refreshShiftNotifications()
        }
    }

    func addToSystemCalendar(_ event: CalendarEvent) async {
        do {
            _ = try await eventKitService.addToSystemCalendar(event)
            actionMessage = "已添加到系统日历，并设置提前 15 分钟提醒"
            systemAuthorizationStatus = eventKitService.authorizationStatus
            systemCalendars = eventKitService.calendars()
        } catch {
            actionMessage = error.localizedDescription
        }
    }

    func openToday() {
        if refreshToday(forceSelection: true) {
            Task { await sync(force: true) }
        }
    }

    func showPreviousMonth() {
        displayedMonth = calendar.addingMonths(-1, to: displayedMonth)
        selectedDate = displayedMonth
    }

    func showNextMonth() {
        displayedMonth = calendar.addingMonths(1, to: displayedMonth)
        selectedDate = displayedMonth
    }

    private func performSync() async {
        refreshToday()
        let now = Date()
        let previousRawShifts = snapshot.attendanceShifts
        let rangeStart = calendar.date(byAdding: .day, value: -14, to: calendar.startOfDay(for: now)) ?? now
        let rangeEnd = calendar.date(byAdding: .day, value: 120, to: calendar.startOfDay(for: now)) ?? now

        do {
            var nextSnapshot: CalendarSnapshot
            switch settings.source {
            case .demo:
                nextSnapshot = DemoData.snapshot(now: now)

            case .systemCalendar:
                guard eventKitService.hasReadAccess else {
                    throw EventKitServiceError.accessDenied
                }
                let events = try eventKitService.fetchEvents(
                    calendarIDs: settings.selectedSystemCalendarIDs,
                    rangeStart: rangeStart,
                    rangeEnd: rangeEnd
                )
                nextSnapshot = CalendarSnapshot(
                    generatedAt: now,
                    events: events,
                    source: .systemCalendar,
                    sourceLabel: "系统日历",
                    connectedCalendarCount: settings.selectedSystemCalendarIDs?.count ?? systemCalendars.count,
                    lastError: nil
                )

            case .dingTalkCalDAV:
                let username = settings.calDAVUsername.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !username.isEmpty,
                      let password = KeychainStore.loadPassword(
                        account: KeychainStore.calDAVPasswordAccount
                      ),
                      !password.isEmpty else {
                    throw CalDAVError.missingCredentials
                }
                let configuration = CalDAVConfiguration(
                    server: settings.calDAVServer,
                    username: username,
                    password: password
                )
                let result = try await calDAVService.sync(
                    configuration: configuration,
                    rangeStart: rangeStart,
                    rangeEnd: rangeEnd
                )
                nextSnapshot = CalendarSnapshot(
                    generatedAt: now,
                    events: result.events,
                    source: .dingTalkCalDAV,
                    sourceLabel: result.calendarNames.joined(separator: "、").nilIfBlank ?? "钉钉主日历",
                    connectedCalendarCount: result.calendarCount,
                    lastError: nil
                )
            case .local:
                nextSnapshot = DemoData.snapshot(now: now)
            }

            var attendanceError: String?
            if settings.attendance.isEnabled {
                if settings.attendance.mode == .imageImport {
                    nextSnapshot.attendanceShifts = snapshot.attendanceShifts
                } else if let configuration = attendanceConfiguration() {
                    do {
                        let shiftStart = calendar.date(
                            byAdding: .day,
                            value: -14,
                            to: calendar.startOfDay(for: now)
                        ) ?? rangeStart
                        let shiftEnd = calendar.date(
                            byAdding: .day,
                            value: 60,
                            to: calendar.startOfDay(for: now)
                        ) ?? rangeEnd
                        let result = try await shiftService.sync(
                            configuration: configuration,
                            rangeStart: shiftStart,
                            rangeEnd: shiftEnd,
                            calendar: calendar
                        )
                        nextSnapshot.attendanceShifts = result.shifts
                    } catch {
                        attendanceError = "排班同步失败：\(error.localizedDescription)"
                        nextSnapshot.attendanceShifts = snapshot.attendanceShifts
                    }
                } else {
                    attendanceError = "排班同步配置不完整，请重新配置考勤班次"
                    nextSnapshot.attendanceShifts = snapshot.attendanceShifts
                }
            } else if settings.source != .demo {
                nextSnapshot.attendanceShifts = []
            }
            let localEvents = snapshot.events.filter { $0.source == .local }
            if !localEvents.isEmpty {
                nextSnapshot.events.append(contentsOf: localEvents)
                nextSnapshot.events.sort { $0.start < $1.start }
            }
            if nextSnapshot.source != .demo {
                pendingScheduleChanges = ScheduleMonitor.compare(
                    previous: previousRawShifts,
                    current: nextSnapshot.attendanceShifts,
                    overrides: shiftOverrides,
                    calendar: calendar
                )
            } else {
                pendingScheduleChanges = []
            }
            nextSnapshot.lastError = attendanceError
            snapshot = nextSnapshot
            lastError = attendanceError
            sharedStore.saveSnapshot(nextSnapshot)
            WidgetCenter.shared.reloadAllTimelines()
            await refreshShiftNotifications()
            if settings.source != .demo || settings.attendance.isEnabled {
                BackgroundRefreshScheduler.schedule()
            }
        } catch {
            lastError = error.localizedDescription
            var failedSnapshot = snapshot
            failedSnapshot.source = settings.source
            failedSnapshot.sourceLabel = settings.source.title
            failedSnapshot.lastError = error.localizedDescription
            snapshot = failedSnapshot
            sharedStore.saveSnapshot(failedSnapshot)
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

    private func attendanceConfiguration() -> AttendanceSyncConfiguration? {
        let attendance = settings.attendance
        guard attendance.hasIdentity else {
            return nil
        }
        switch attendance.mode {
        case .direct:
            guard let token = KeychainStore.loadPassword(
                account: KeychainStore.attendanceAccessTokenAccount
            ), !token.isEmpty else {
                return nil
            }
            return AttendanceSyncConfiguration(
                settings: attendance,
                accessToken: token,
                gatewayToken: nil
            )
        case .gateway:
            guard !attendance.gatewayEndpoint
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .isEmpty else {
                return nil
            }
            return AttendanceSyncConfiguration(
                settings: attendance,
                accessToken: "",
                gatewayToken: KeychainStore.loadPassword(
                    account: KeychainStore.attendanceGatewayTokenAccount
                )
            )
        case .imageImport:
            return nil
        }
    }
}

enum BackgroundRefreshScheduler {
    static func schedule() {
        let request = BGAppRefreshTaskRequest(identifier: SharedConfig.refreshTaskIdentifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 30 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }
}

private extension String {
    var nilIfBlank: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
