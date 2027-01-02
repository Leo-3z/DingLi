import Foundation
import XCTest
#if canImport(DingLiCore)
@testable import DingLiCore
#endif

final class FeatureUpgradeTests: XCTestCase {
    private let shanghai = TimeZone(identifier: "Asia/Shanghai")!

    func testLocalEventCreateEditDeleteAndAllDayNormalization() throws {
        let calendar = Calendar.dingLi(firstWeekday: 2, timeZone: shanghai)
        let event = makeEvent(title: "牙医预约", start: date(2027, 1, 3, 10, 0))
        let normalized = try LocalEventStore.normalize(event, calendar: calendar).get()
        let snapshot = LocalEventStore.upsert(normalized, in: .empty)
        try expectEqual(snapshot.events.count, 1)
        try expectEqual(snapshot.events[0].source, .local)

        var edited = normalized
        edited.title = "牙医复诊"
        edited.reminderMinutesBefore = 15
        let updated = LocalEventStore.upsert(edited, in: snapshot)
        try expectEqual(updated.events.count, 1)
        try expectEqual(updated.events[0].title, "牙医复诊")
        try expectEqual(updated.events[0].reminderMinutesBefore, 15)

        let deleted = LocalEventStore.delete(eventID: edited.id, from: updated)
        try expectTrue(deleted.events.isEmpty)

        var allDay = makeEvent(
            title: "纪念日",
            start: date(2027, 1, 3, 14, 0),
            end: date(2027, 1, 3, 15, 0)
        )
        allDay.isAllDay = true
        let normalizedAllDay = try LocalEventStore.normalize(allDay, calendar: calendar).get()
        try expectEqual(normalizedAllDay.start, calendar.startOfDay(for: allDay.start))
        try expectTrue(normalizedAllDay.end > normalizedAllDay.start)
    }

    func testManualOverrideWinsAcrossDingTalkSyncChangesAndCanBeRestored() throws {
        let calendar = Calendar.dingLi(firstWeekday: 2, timeZone: shanghai)
        let day = date(2027, 1, 4, 0, 0)
        let rawEarly = makeShift(day: day, name: "早班", start: 7, end: 15)
        let override = LocalShiftOverrideFactory.make(
            date: day,
            preset: .rest,
            rawShifts: [rawEarly],
            calendar: calendar
        )
        try expectTrue(override.shift.isRestDay)
        try expectEqual(override.shift.name, "休息")

        let rawChanged = makeShift(day: day, name: "中班", start: 15, end: 23)
        let finalAfterSync = ShiftOverrideResolver.resolve(
            rawShifts: [rawChanged],
            overrides: [override],
            calendar: calendar
        )
        try expectEqual(finalAfterSync.count, 1)
        try expectEqual(finalAfterSync[0].name, "休息")
        try expectTrue(finalAfterSync[0].isRestDay)

        let restored = ShiftOverrideResolver.resolve(
            rawShifts: [rawChanged],
            overrides: [],
            calendar: calendar
        )
        try expectEqual(restored[0].name, "中班")
        try expectEqual(restored[0].timeSummary, "15:00–23:00")
    }

    func testDefaultLatePresetPreservesCrossMidnightRangeAndSharedStoreFinalSnapshot() throws {
        let calendar = Calendar.dingLi(firstWeekday: 2, timeZone: shanghai)
        let day = date(2027, 1, 4, 0, 0)
        let override = LocalShiftOverrideFactory.make(
            date: day,
            preset: .late,
            rawShifts: [],
            calendar: calendar
        )
        try expectEqual(override.shift.timeSummary, "23:00–次日 07:00")
        try expectEqual(override.shift.segments.first?.end?.dayOffset, 1)

        let suite = "DingLiTests.FinalSnapshot.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = SharedStore(defaults: defaults)
        store.saveSnapshot(makeSnapshot(shifts: [makeShift(day: day, name: "早班", start: 7, end: 15)]))
        store.saveShiftOverrides([override])
        let final = store.loadFinalSnapshot(calendar: calendar)
        try expectEqual(final.attendanceShifts.first?.name, "晚班")

        let tools = AgentCalendarTools(snapshot: final, calendar: calendar, today: day)
        try expectEqual(tools.queryDateShift(day).shift?.name, "晚班")
    }

    func testNotificationPlanContainsFinalTodayAndTomorrowAndCrossMidnight() throws {
        let calendar = Calendar.dingLi(firstWeekday: 2, timeZone: shanghai)
        let today = date(2027, 1, 4, 0, 0)
        let raw = [
            makeShift(day: today, name: "早班", start: 9, end: 18),
            makeShift(day: date(2027, 1, 5, 0, 0), name: "晚班", start: 23, end: 7, crossMidnight: true)
        ]
        let override = LocalShiftOverrideFactory.make(
            date: today,
            preset: .rest,
            rawShifts: raw,
            calendar: calendar
        )
        let final = ShiftOverrideResolver.resolve(rawShifts: raw, overrides: [override], calendar: calendar)
        let body = ShiftNotificationPlanner.body(
            for: today,
            snapshot: makeSnapshot(shifts: final),
            calendar: calendar
        )
        try expectEqual(body, "今天：休息\n明天：晚班 23:00-次日 07:00")

        let settings = DailyShiftNotificationSettings(isEnabled: true, hour: 20, minute: 30)
        let requests = ShiftNotificationPlanner.requests(
            settings: settings,
            snapshot: makeSnapshot(shifts: final),
            calendar: calendar,
            now: date(2027, 1, 4, 19, 0),
            days: 2
        )
        try expectEqual(requests.count, 2)
        try expectEqual(requests[0].hour, 20)
        try expectEqual(requests[0].minute, 30)
        try expectEqual(requests[0].identifier, requests[1].identifier.replacingOccurrences(of: "2027-01-05", with: "2027-01-04"))
        try expectTrue(Set(requests.map(\.identifier)).count == requests.count)
    }

    func testNotificationCoordinatorEnableDisableCustomTimeAndDeepLink() async throws {
        let center = FakeNotificationCenter()
        let preferences = InMemoryNotificationPreferences()
        let coordinator = ShiftNotificationCoordinator(center: center, preferences: preferences)
        let calendar = Calendar.dingLi(firstWeekday: 2, timeZone: shanghai)
        let snapshot = makeSnapshot(shifts: [
            makeShift(day: date(2027, 1, 5, 0, 0), name: "中班", start: 15, end: 23)
        ])
        let now = date(2027, 1, 4, 19, 0)

        let enabled = await coordinator.setEnabled(true, snapshot: snapshot, calendar: calendar, now: now)
        try expectEqual(enabled, .success)
        try expectTrue(preferences.load().isEnabled)
        try expectEqual(center.lastRequests.first?.body, "今天：暂无排班数据\n明天：中班 15:00-23:00")

        let updated = await coordinator.updateTime(hour: 21, minute: 15, snapshot: snapshot, calendar: calendar, now: now)
        try expectEqual(updated, .success)
        try expectEqual(preferences.load().hour, 21)
        try expectEqual(center.lastRequests.first?.minute, 15)

        let disabled = await coordinator.setEnabled(false, snapshot: snapshot, calendar: calendar, now: now)
        try expectEqual(disabled, .success)
        try expectFalse(preferences.load().isEnabled)
        try expectTrue(center.lastRequests.isEmpty)

        let userInfo = center.requestsBeforeDisable.first?.userInfo ?? [:]
        let routed = ShiftNotificationDeepLink.date(from: userInfo, calendar: calendar)
        try expectTrue(routed.map { calendar.isSameDay($0, now) } == true)
    }

    @MainActor
    func testAgentProposalRequiresConfirmationBeforeApplyingOverride() async throws {
        let preferences = InMemoryUpgradeAgentPreferences()
        let sender = UpgradeAgentSender(responses: [
            .success(
                AgentTurnResponse(
                    responseId: "resp_1",
                    toolCalls: [
                        AgentToolCall(
                            callId: "call_proposal",
                            name: AgentToolName.proposeShiftChange.rawValue,
                            arguments: #"{"date":"2026-12-31","shift":"rest"}"#
                        )
                    ]
                )
            ),
            .success(AgentTurnResponse(responseId: "resp_2", message: "请在钉历中确认，尚未修改。"))
        ])
        var applied: [(Date, ShiftPreset)] = []
        let calendar = Calendar.dingLi(firstWeekday: 2, timeZone: shanghai)
        let viewModel = AgentViewModel(
            preferences: preferences,
            clientFactory: { _ in sender },
            snapshotProvider: {
                self.makeSnapshot(shifts: [
                    self.makeShift(
                        day: self.date(2026, 12, 31, 0, 0),
                        name: "早班",
                        start: 7,
                        end: 15
                    )
                ])
            },
            calendarProvider: { calendar },
            todayProvider: { self.date(2026, 12, 30, 8, 0) },
            applyShiftOverride: { date, preset in
                applied.append((date, preset))
                return nil
            }
        )
        await viewModel.send("帮我把明天改成休息。")
        try expectTrue(applied.isEmpty)
        let proposal = try XCTUnwrap(viewModel.pendingShiftProposal)
        try expectEqual(proposal.action, .override(.rest))

        viewModel.confirmPendingShiftProposal()
        try expectEqual(applied.count, 1)
        try expectEqual(applied.first?.1, .rest)
    }

    private func makeEvent(
        title: String,
        start: Date,
        end: Date? = nil
    ) -> CalendarEvent {
        CalendarEvent(
            id: "local-test",
            uid: "local-test",
            title: title,
            start: start,
            end: end ?? start.addingTimeInterval(3_600),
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
            isRecurring: false,
            reminderMinutesBefore: nil
        )
    }

    private func makeShift(
        day: Date,
        name: String,
        start: Int,
        end: Int,
        crossMidnight: Bool = false
    ) -> AttendanceShift {
        AttendanceShift(
            id: "raw-\(day.timeIntervalSince1970)-\(name)",
            date: day,
            name: name,
            shiftID: name,
            segments: [
                AttendanceShiftSegment(
                    id: "segment-\(name)",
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

    private func makeSnapshot(shifts: [AttendanceShift]) -> CalendarSnapshot {
        CalendarSnapshot(
            generatedAt: date(2027, 1, 4, 8, 0),
            events: [],
            attendanceShifts: shifts,
            source: .dingTalkCalDAV,
            sourceLabel: "钉钉",
            connectedCalendarCount: 1,
            lastError: nil
        )
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = shanghai
        return calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute)) ?? Date()
    }
}

private final class FakeNotificationCenter: ShiftNotificationScheduling {
    var status: ShiftNotificationAuthorization = .notDetermined
    var lastRequests: [ShiftNotificationRequestSpec] = []
    var requestsBeforeDisable: [ShiftNotificationRequestSpec] = []
    func authorizationStatus() async -> ShiftNotificationAuthorization { status }
    func requestAuthorization() async throws -> Bool { status = .authorized; return true }
    func replaceDailyShiftRequests(_ requests: [ShiftNotificationRequestSpec]) async throws {
        if !requests.isEmpty { requestsBeforeDisable = requests }
        lastRequests = requests
    }
}

private final class InMemoryNotificationPreferences: DailyShiftNotificationSettingsStoring {
    var value = DailyShiftNotificationSettings.default
    func load() -> DailyShiftNotificationSettings { value }
    func save(_ settings: DailyShiftNotificationSettings) { value = settings }
}

private final class InMemoryUpgradeAgentPreferences: AgentPreferencesStoring {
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

private final class UpgradeAgentSender: AgentTurnSending {
    var responses: [Result<AgentTurnResponse, Error>]
    init(responses: [Result<AgentTurnResponse, Error>]) { self.responses = responses }
    func sendTurn(_ request: AgentTurnRequest) async throws -> AgentTurnResponse {
        try responses.removeFirst().get()
    }
}
