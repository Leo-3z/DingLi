import Foundation
import XCTest
#if canImport(DingLiCore)
@testable import DingLiCore
#endif

final class ProactiveAgentTests: XCTestCase {
    private let shanghai = TimeZone(identifier: "Asia/Shanghai")!

    func testNaturalLanguageUpdatesProactiveSettings() throws {
        var settings = ProactiveSettings.default
        let summaries = ProactiveNaturalLanguageSettings.apply(
            [
                .init(key: "proactiveEnabled", value: "true"),
                .init(key: "dailyBriefingTime", value: "21:00"),
                .init(key: "beforeShiftMinutes", value: "60"),
                .init(key: "weeklySummaryWeekday", value: "1"),
                .init(key: "weeklySummaryTime", value: "20:00"),
                .init(key: "muteRestDayReminders", value: "true")
            ],
            to: &settings
        )
        try expectTrue(settings.isEnabled)
        try expectEqual(settings.dailyBriefingHour, 21)
        try expectEqual(settings.beforeShiftMinutes, 60)
        try expectEqual(settings.weeklySummaryWeekday, 1)
        try expectTrue(settings.muteRestDayReminders)
        try expectTrue(summaries.contains { $0.contains("21:00") })

        let tasks = ProactiveTaskManager.tasks(from: settings)
        try expectEqual(tasks.count, ProactiveRuleKind.allCases.count)
        try expectTrue(tasks.first { $0.id == .shiftChange }?.isEnabled == true)
        settings.deleteRule(.shiftChange)
        settings.setRule(.shiftChange, enabled: true)
        try expectTrue(settings.isRuleAvailable(.shiftChange))
    }

    func testScheduleMonitorDetectsChangesAndRespectsManualOverrideShadowing() throws {
        let calendar = calendar
        let day = date(2027, 1, 5, 0, 0)
        let early = shift(day: day, name: "早班", start: 9, end: 18)
        let late = shift(day: day, name: "晚班", start: 14, end: 22)
        let rest = AttendanceShift(
            id: "rest",
            date: day,
            name: "休息",
            shiftID: "rest",
            segments: [],
            rests: [],
            workMinutes: nil,
            isRestDay: true,
            sourceLabel: "钉钉考勤",
            syncedAt: day
        )
        let override = LocalShiftOverrideFactory.make(
            date: day,
            preset: .rest,
            rawShifts: [early],
            calendar: calendar
        )

        let changes = ScheduleMonitor.compare(
            previous: [early],
            current: [late],
            overrides: [override],
            calendar: calendar
        )
        try expectEqual(changes.count, 1)
        try expectEqual(changes[0].kind, .shiftChanged)
        try expectTrue(changes[0].isShadowedByManualOverride)

        let restChange = ScheduleMonitor.compare(
            previous: [early],
            current: [rest],
            overrides: [],
            calendar: calendar
        )
        try expectEqual(restChange.first?.kind, .workToRest)
    }

    func testCalendarMonitorDetectsShiftConflictAndCrossMidnight() throws {
        let day = date(2027, 1, 5, 0, 0)
        let late = shift(day: day, name: "晚班", start: 23, end: 7, crossMidnight: true)
        let event = CalendarEvent(
            id: "event",
            uid: "event",
            title: "凌晨发布",
            start: date(2027, 1, 6, 1, 0),
            end: date(2027, 1, 6, 2, 0),
            isAllDay: false,
            location: nil,
            notes: nil,
            meetingURL: nil,
            attendees: [],
            organizer: nil,
            source: .local,
            calendarName: "钉历日程",
            colorHex: "#247A64",
            status: .confirmed,
            isRecurring: false
        )
        let conflicts = CalendarMonitor.conflicts(
            events: [event],
            shifts: [late],
            calendar: calendar
        )
        try expectEqual(conflicts.count, 1)
        try expectEqual(conflicts.first?.event.title, "凌晨发布")
    }

    func testDailyBriefingComputesTimeDifferenceRestAndSilenceWithoutData() throws {
        let today = date(2027, 1, 5, 0, 0)
        let tomorrow = date(2027, 1, 6, 0, 0)
        let snapshot = makeSnapshot(shifts: [
            shift(day: today, name: "早班", start: 9, end: 18),
            shift(day: tomorrow, name: "中班", start: 12, end: 21)
        ])
        let briefing = try XCTUnwrap(
            ProactiveInsightEngine.dailyBriefing(
                for: today,
                snapshot: snapshot,
                calendar: calendar
            )
        )
        try expectTrue(briefing.body.contains("今天：早班 09:00-18:00"))
        try expectTrue(briefing.body.contains("明天：中班 12:00-21:00"))
        try expectTrue(briefing.body.contains("晚 3 小时"))

        let restSnapshot = makeSnapshot(shifts: [
            shift(day: today, name: "早班", start: 9, end: 18),
            AttendanceShift(
                id: "rest",
                date: tomorrow,
                name: "休息",
                shiftID: "rest",
                segments: [],
                rests: [],
                workMinutes: nil,
                isRestDay: true,
                sourceLabel: "钉钉考勤",
                syncedAt: today
            )
        ])
        let restBriefing = try XCTUnwrap(
            ProactiveInsightEngine.dailyBriefing(
                for: today,
                snapshot: restSnapshot,
                calendar: calendar
            )
        )
        try expectTrue(restBriefing.body.contains("明天休息"))
        try expectTrue(
            ProactiveInsightEngine.dailyBriefing(
                for: today,
                snapshot: .empty,
                calendar: calendar
            ) == nil
        )
    }

    func testProactivePlannerUsesCustomTimeAndStopsWhenDisabled() throws {
        var settings = ProactiveSettings.default
        settings.isEnabled = true
        settings.dailyBriefingHour = 21
        settings.dailyBriefingMinute = 15
        settings.weeklySummaryEnabled = false
        let now = date(2027, 1, 5, 19, 0)
        let snapshot = makeSnapshot(shifts: [
            shift(day: date(2027, 1, 5, 0, 0), name: "早班", start: 9, end: 18),
            shift(day: date(2027, 1, 6, 0, 0), name: "中班", start: 12, end: 21)
        ])
        let requests = ProactiveNotificationPlanner.scheduledRequests(
            settings: settings,
            snapshot: snapshot,
            changes: [],
            calendar: calendar,
            now: now,
            days: 2
        )
        let daily = try XCTUnwrap(requests.first { $0.category == .dailyBriefing })
        try expectEqual(calendar.component(.hour, from: daily.triggerDate), 21)
        try expectEqual(calendar.component(.minute, from: daily.triggerDate), 15)

        settings.isEnabled = false
        let disabled = ProactiveNotificationPlanner.scheduledRequests(
            settings: settings,
            snapshot: snapshot,
            changes: [],
            calendar: calendar,
            now: now
        )
        try expectTrue(disabled.isEmpty)
    }

    func testCoordinatorDeduplicatesChangesAndDisableClearsNotifications() async throws {
        let center = ProactiveFakeCenter()
        let state = ProactiveFakeState()
        let coordinator = ProactiveAgentCoordinator(center: center, stateStore: state)
        var settings = ProactiveSettings.default
        settings.isEnabled = true
        settings.dailyBriefingEnabled = false
        settings.beforeShiftEnabled = false
        settings.weeklySummaryEnabled = false
        settings.upcomingEventEnabled = false
        settings.conflictEnabled = false
        settings.dailySummaryEnabled = false
        let day = date(2027, 1, 5, 0, 0)
        let change = ScheduleChange(
            date: day,
            dateKey: "2027-01-05",
            kind: .shiftChanged,
            previous: shift(day: day, name: "早班", start: 9, end: 18),
            current: shift(day: day, name: "中班", start: 12, end: 21),
            isShadowedByManualOverride: false,
            dedupeKey: "change-unique"
        )
        let snapshot = makeSnapshot(shifts: [change.current!])
        await coordinator.refresh(
            settings: settings,
            snapshot: snapshot,
            changes: [change],
            calendar: calendar,
            now: date(2027, 1, 5, 10, 0)
        )
        try expectTrue(center.requests.contains { $0.insightKey == "change-unique" })
        await coordinator.refresh(
            settings: settings,
            snapshot: snapshot,
            changes: [change],
            calendar: calendar,
            now: date(2027, 1, 5, 10, 1)
        )
        try expectFalse(center.requests.contains { $0.insightKey == "change-unique" })

        settings.isEnabled = false
        await coordinator.refresh(
            settings: settings,
            snapshot: snapshot,
            changes: [],
            calendar: calendar,
            now: date(2027, 1, 5, 10, 2)
        )
        try expectTrue(center.requests.isEmpty)
    }

    func testFeedbackSuppressesLowValueButNotHighPriority() throws {
        var settings = ProactiveSettings.default
        settings.isEnabled = true
        settings.feedbackScores[ProactiveRuleKind.dailySummary.rawValue] = -3
        let low = ProactiveInsight(
            category: .dailySummary,
            priority: .normal,
            title: "提醒",
            body: "内容",
            dateKey: "2027-01-05",
            dedupeKey: "low",
            triggerDate: Date()
        )
        let high = ProactiveInsight(
            category: .dailySummary,
            priority: .high,
            title: "重要",
            body: "内容",
            dateKey: "2027-01-05",
            dedupeKey: "high",
            triggerDate: Date()
        )
        try expectFalse(ProactiveInsightEngine.shouldSurface(low, settings: settings))
        try expectTrue(ProactiveInsightEngine.shouldSurface(high, settings: settings))
    }

    @MainActor
    func testAgentProactiveSettingsRequireConfirmation() async throws {
        let preferences = ProactiveFakeAgentPreferences()
        let sender = ProactiveFakeAgentSender(responses: [
            .success(
                AgentTurnResponse(
                    responseId: "resp_1",
                    toolCalls: [
                        AgentToolCall(
                            callId: "call_proactive",
                            name: AgentToolName.proposeProactiveSettings.rawValue,
                            arguments: #"{"changes":[{"key":"dailyBriefingTime","value":"21:00"}]}"#
                        )
                    ]
                )
            ),
            .success(AgentTurnResponse(responseId: "resp_2", message: "请确认，尚未保存。"))
        ])
        var applied: [[ProactiveNaturalLanguageSettings.Change]] = []
        let viewModel = AgentViewModel(
            preferences: preferences,
            clientFactory: { _ in sender },
            snapshotProvider: { self.makeSnapshot(shifts: []) },
            calendarProvider: { self.calendar },
            todayProvider: { self.date(2027, 1, 5, 8, 0) },
            proactiveSettingsSummary: { "主动服务已关闭" },
            applyProactiveChanges: { changes in
                applied.append(changes)
                return (["每日摘要时间改为 21:00"], nil)
            }
        )
        await viewModel.send("以后每天晚上9点告诉我明天的安排。")
        try expectTrue(applied.isEmpty)
        try expectEqual(viewModel.pendingProactiveProposal?.changes.first?.value, "21:00")
        await viewModel.confirmPendingProactiveProposal()
        try expectEqual(applied.count, 1)
        try expectTrue(viewModel.messages.last?.text.contains("已确认并保存") == true)
    }

    private var calendar: Calendar {
        Calendar.dingLi(firstWeekday: 2, timeZone: shanghai)
    }

    private func makeSnapshot(shifts: [AttendanceShift]) -> CalendarSnapshot {
        CalendarSnapshot(
            generatedAt: date(2027, 1, 5, 8, 0),
            events: [],
            attendanceShifts: shifts,
            source: .dingTalkCalDAV,
            sourceLabel: "钉钉",
            connectedCalendarCount: 1,
            lastError: nil
        )
    }

    private func shift(
        day: Date,
        name: String,
        start: Int,
        end: Int,
        crossMidnight: Bool = false
    ) -> AttendanceShift {
        AttendanceShift(
            id: "shift-\(name)-\(day.timeIntervalSince1970)",
            date: day,
            name: name,
            shiftID: name,
            segments: [
                AttendanceShiftSegment(
                    id: "segment",
                    start: ShiftTime(hour: start, minute: 0),
                    end: ShiftTime(hour: end, minute: 0, dayOffset: crossMidnight ? 1 : 0)
                )
            ],
            rests: [],
            workMinutes: 480,
            isRestDay: false,
            sourceLabel: "钉钉考勤",
            syncedAt: day
        )
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = shanghai
        return calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute)) ?? Date()
    }
}

private final class ProactiveFakeCenter: ProactiveNotificationScheduling {
    var requests: [ProactiveNotificationRequest] = []
    func authorizationStatus() async -> ShiftNotificationAuthorization { .authorized }
    func requestAuthorization() async throws -> Bool { true }
    func replaceProactiveRequests(_ requests: [ProactiveNotificationRequest]) async throws {
        self.requests = requests
    }
}

private final class ProactiveFakeState: ProactiveStateStoring {
    var values: [String: Date] = [:]
    func loadNotifiedKeys() -> [String: Date] { values }
    func saveNotifiedKeys(_ keys: [String: Date]) { values = keys }
}

private final class ProactiveFakeAgentPreferences: AgentPreferencesStoring {
    var isCloudConsentGranted = true
    var connectionMode: AgentConnectionMode = .proxy
    var proxyBaseURL = "https://agent.example.test"
    var provider: AgentProviderKind = .openAI
    var model = "gpt-test"
    var providerBaseURL = ""
    func loadProxyToken() -> String? { "proxy-token" }
    func saveProxyToken(_ token: String) throws {}
    func deleteProxyToken() {}
    func loadProviderAPIKey(for provider: AgentProviderKind) -> String? { nil }
    func saveProviderAPIKey(_ key: String, for provider: AgentProviderKind) throws {}
    func deleteProviderAPIKey(for provider: AgentProviderKind) {}
}

private final class ProactiveFakeAgentSender: AgentTurnSending {
    var responses: [Result<AgentTurnResponse, Error>]
    init(responses: [Result<AgentTurnResponse, Error>]) { self.responses = responses }
    func sendTurn(_ request: AgentTurnRequest) async throws -> AgentTurnResponse {
        try responses.removeFirst().get()
    }
}
