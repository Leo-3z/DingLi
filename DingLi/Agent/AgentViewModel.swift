import Combine
import Foundation

@MainActor
final class AgentViewModel: ObservableObject {
    @Published private(set) var messages: [AgentChatMessage] = []
    @Published private(set) var isSending = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var proxyBaseURL: String
    @Published private(set) var hasProxyToken: Bool
    @Published private(set) var isCloudConsentGranted: Bool
    @Published private(set) var connectionMode: AgentConnectionMode
    @Published private(set) var provider: AgentProviderKind
    @Published private(set) var model: String
    @Published private(set) var providerBaseURL: String
    @Published private(set) var hasProviderAPIKey: Bool
    @Published private(set) var pendingShiftProposal: AgentShiftProposal?
    @Published private(set) var pendingProactiveProposal: AgentProactiveSettingsProposal?

    private(set) var conversationResponseID: String?

    private let preferences: AgentPreferencesStoring
    private let clientFactory: (AgentExecutionConfiguration) -> AgentTurnSending
    private let snapshotProvider: () -> CalendarSnapshot
    private let calendarProvider: () -> Calendar
    private let todayProvider: () -> Date
    private let applyShiftOverride: (Date, ShiftPreset) -> String?
    private let restoreShiftOverride: (Date) -> String?
    private let hasShiftOverride: (Date) -> Bool
    private let rawShiftProvider: (Date) -> AttendanceShift?
    private let proactiveSettingsSummary: () -> String
    private let applyProactiveChanges: ([ProactiveNaturalLanguageSettings.Change]) async -> (summary: [String], error: String?)
    private let maxToolRounds: Int
    private let maxTotalToolCalls: Int
    private let maxCallsPerResponse: Int
    private var lastSnapshotGeneratedAt: Date
    private var activeSender: AgentTurnSending?

    init(
        preferences: AgentPreferencesStoring = UserDefaultsAgentPreferencesStore(),
        clientFactory: @escaping (AgentExecutionConfiguration) -> AgentTurnSending = {
            switch $0 {
            case let .direct(configuration):
                return AgentDirectClient(configuration: configuration)
            case let .proxy(configuration):
                return AgentProxyClient(configuration: configuration)
            }
        },
        snapshotProvider: @escaping () -> CalendarSnapshot,
        calendarProvider: @escaping () -> Calendar,
        todayProvider: @escaping () -> Date = Date.init,
        applyShiftOverride: @escaping (Date, ShiftPreset) -> String? = { _, _ in
            "当前环境不支持修改排班"
        },
        restoreShiftOverride: @escaping (Date) -> String? = { _ in
            "当前环境不支持恢复排班"
        },
        hasShiftOverride: @escaping (Date) -> Bool = { _ in false },
        rawShiftProvider: @escaping (Date) -> AttendanceShift? = { _ in nil },
        proactiveSettingsSummary: @escaping () -> String = { "主动服务未配置" },
        applyProactiveChanges: @escaping ([ProactiveNaturalLanguageSettings.Change]) async -> (summary: [String], error: String?) = { _ in
            ([], "当前环境不支持修改主动服务")
        },
        maxToolRounds: Int = 5,
        maxTotalToolCalls: Int = 10,
        maxCallsPerResponse: Int = 5
    ) {
        self.preferences = preferences
        self.clientFactory = clientFactory
        self.snapshotProvider = snapshotProvider
        self.calendarProvider = calendarProvider
        self.todayProvider = todayProvider
        self.applyShiftOverride = applyShiftOverride
        self.restoreShiftOverride = restoreShiftOverride
        self.hasShiftOverride = hasShiftOverride
        self.rawShiftProvider = rawShiftProvider
        self.proactiveSettingsSummary = proactiveSettingsSummary
        self.applyProactiveChanges = applyProactiveChanges
        self.maxToolRounds = max(1, maxToolRounds)
        self.maxTotalToolCalls = max(1, maxTotalToolCalls)
        self.maxCallsPerResponse = max(1, maxCallsPerResponse)
        let initialConnectionMode = preferences.connectionMode
        let storedProvider = preferences.provider
        let initialProvider =
            initialConnectionMode == .direct && !storedProvider.supportsDirectConnection
                ? AgentProviderKind.openAI
                : storedProvider
        let storedModel = preferences.model.trimmingCharacters(in: .whitespacesAndNewlines)
        proxyBaseURL = preferences.proxyBaseURL
        hasProxyToken = preferences.loadProxyToken()?.isEmpty == false
        isCloudConsentGranted = preferences.isCloudConsentGranted
        connectionMode = initialConnectionMode
        provider = initialProvider
        model = storedModel.isEmpty || initialProvider != storedProvider
            ? initialProvider.defaultModel
            : storedModel
        let storedBaseURL = preferences.providerBaseURL
        providerBaseURL =
            initialProvider != storedProvider && initialConnectionMode == .direct
                ? (initialProvider.defaultBaseURL ?? "")
                : storedBaseURL
        hasProviderAPIKey = preferences.loadProviderAPIKey(for: initialProvider)?.isEmpty == false
        lastSnapshotGeneratedAt = snapshotProvider().generatedAt
    }

    var isConfigured: Bool {
        (try? makeExecutionConfiguration()) != nil
    }

    var isProxyConfigured: Bool {
        isConfigured
    }

    var canSend: Bool {
        isCloudConsentGranted && isConfigured && !isSending
    }

    func setCloudConsent(_ granted: Bool) {
        guard !isSending else {
            return
        }
        preferences.isCloudConsentGranted = granted
        isCloudConsentGranted = granted
        errorMessage = nil
        if !granted {
            clearConversation()
        }
    }

    func hasProviderAPIKey(for provider: AgentProviderKind) -> Bool {
        preferences.loadProviderAPIKey(for: provider)?.isEmpty == false
    }

    @discardableResult
    func saveProxyConfiguration(baseURL: String, newToken: String) -> String? {
        saveConfiguration(
            baseURL: baseURL,
            newProxyToken: newToken,
            provider: provider,
            model: model,
            providerBaseURL: providerBaseURL,
            newProviderAPIKey: "",
            connectionMode: .proxy
        )
    }

    @discardableResult
    func saveConfiguration(
        baseURL: String,
        newProxyToken: String,
        provider selectedProvider: AgentProviderKind,
        model selectedModel: String,
        providerBaseURL selectedProviderBaseURL: String,
        newProviderAPIKey: String,
        connectionMode selectedConnectionMode: AgentConnectionMode? = nil
    ) -> String? {
        guard !isSending else {
            return "请求进行中，请稍后修改配置"
        }
        let mode = selectedConnectionMode ?? connectionMode

        do {
            switch mode {
            case .direct:
                let trimmedProviderKey = newProviderAPIKey
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                let effectiveProviderKey = trimmedProviderKey.isEmpty
                    ? (preferences.loadProviderAPIKey(for: selectedProvider) ?? "")
                    : trimmedProviderKey
                let configuration = try AgentDirectConfiguration(
                    provider: selectedProvider,
                    model: selectedModel,
                    baseURLString: selectedProviderBaseURL,
                    apiKey: effectiveProviderKey
                )
                if !trimmedProviderKey.isEmpty {
                    try preferences.saveProviderAPIKey(
                        trimmedProviderKey,
                        for: selectedProvider
                    )
                }
                preferences.connectionMode = .direct
                preferences.provider = configuration.provider
                preferences.model = configuration.model
                preferences.providerBaseURL = configuration.baseURL.absoluteString
                connectionMode = .direct
                provider = configuration.provider
                model = configuration.model
                providerBaseURL = configuration.baseURL.absoluteString
                hasProviderAPIKey = preferences
                    .loadProviderAPIKey(for: provider)?.isEmpty == false

            case .proxy:
                let trimmedProxyURL = baseURL
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                let trimmedProxyToken = newProxyToken
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                let effectiveProxyToken = trimmedProxyToken.isEmpty
                    ? (preferences.loadProxyToken() ?? "")
                    : trimmedProxyToken
                let configuration = try AgentProxyConfiguration(
                    baseURLString: trimmedProxyURL,
                    proxyToken: effectiveProxyToken,
                    provider: selectedProvider,
                    model: selectedModel,
                    providerBaseURL: selectedProvider.requiresBaseURL
                        ? selectedProviderBaseURL
                        : nil,
                    providerAPIKey: nil
                )
                if !trimmedProxyToken.isEmpty {
                    try preferences.saveProxyToken(trimmedProxyToken)
                }
                preferences.connectionMode = .proxy
                preferences.proxyBaseURL = configuration.baseURL.absoluteString
                preferences.provider = configuration.provider
                preferences.model = configuration.model
                preferences.providerBaseURL = configuration.providerBaseURL ?? ""
                connectionMode = .proxy
                proxyBaseURL = configuration.baseURL.absoluteString
                hasProxyToken = true
                provider = configuration.provider
                model = configuration.model
                providerBaseURL = configuration.providerBaseURL ?? ""
                hasProviderAPIKey = preferences
                    .loadProviderAPIKey(for: provider)?.isEmpty == false
            }
            clearConversation()
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    func removeProviderAPIKey(for provider: AgentProviderKind) {
        guard !isSending else {
            return
        }
        preferences.deleteProviderAPIKey(for: provider)
        if self.provider == provider {
            hasProviderAPIKey = false
            clearConversation()
        }
    }

    func removeProxyConfiguration() {
        guard !isSending else {
            return
        }
        preferences.deleteProxyToken()
        preferences.proxyBaseURL = ""
        proxyBaseURL = ""
        hasProxyToken = false
        if connectionMode == .proxy {
            clearConversation()
        }
    }

    func clearConversation() {
        guard !isSending else {
            return
        }
        messages.removeAll()
        conversationResponseID = nil
        activeSender = nil
        pendingShiftProposal = nil
        pendingProactiveProposal = nil
        errorMessage = nil
    }

    func dismissError() {
        errorMessage = nil
    }

    func confirmPendingShiftProposal() {
        guard let proposal = pendingShiftProposal else {
            return
        }
        let error: String?
        switch proposal.action {
        case let .override(preset):
            error = applyShiftOverride(proposal.date, preset)
        case .restore:
            error = restoreShiftOverride(proposal.date)
        }
        pendingShiftProposal = nil
        conversationResponseID = nil
        activeSender = nil
        if let error {
            errorMessage = error
            messages.append(
                AgentChatMessage(role: .assistant, text: error, isError: true)
            )
        } else {
            messages.append(
                AgentChatMessage(
                    role: .assistant,
                    text: "已确认并保存：\(proposal.detail)。"
                )
            )
        }
    }

    func confirmPendingProactiveProposal() async {
        guard let proposal = pendingProactiveProposal else {
            return
        }
        let result = await applyProactiveChanges(proposal.changes)
        pendingProactiveProposal = nil
        conversationResponseID = nil
        activeSender = nil
        if let error = result.error {
            errorMessage = error
            messages.append(AgentChatMessage(role: .assistant, text: error, isError: true))
        } else {
            messages.append(
                AgentChatMessage(
                    role: .assistant,
                    text: "已确认并保存：\(result.summary.joined(separator: "；"))。"
                )
            )
        }
    }

    func cancelPendingShiftProposal() {
        guard pendingShiftProposal != nil else {
            return
        }
        pendingShiftProposal = nil
        messages.append(
            AgentChatMessage(role: .assistant, text: "已取消，本次没有修改排班。")
        )
    }

    func cancelPendingProactiveProposal() {
        guard pendingProactiveProposal != nil else { return }
        pendingProactiveProposal = nil
        messages.append(
            AgentChatMessage(role: .assistant, text: "已取消，本次没有修改主动服务设置。")
        )
    }

    func send(_ rawText: String, images: [AgentImagePayload] = []) async {
        guard !isSending else {
            return
        }
        let text = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty || !images.isEmpty else {
            return
        }
        guard isCloudConsentGranted else {
            errorMessage = "请先开启云端查询授权"
            return
        }
        guard let configuration = try? makeExecutionConfiguration() else {
            errorMessage = connectionMode == .direct
                ? "请先配置 API Key、服务和模型"
                : "请先配置 Agent 代理地址和令牌"
            return
        }
        pendingShiftProposal = nil
        pendingProactiveProposal = nil
        if !images.isEmpty && !configuration.provider.supportsImages {
            errorMessage = "\(configuration.provider.title) 当前服务不支持图片输入"
            return
        }

        let snapshot = snapshotProvider()
        if snapshot.generatedAt != lastSnapshotGeneratedAt {
            conversationResponseID = nil
            activeSender = nil
            lastSnapshotGeneratedAt = snapshot.generatedAt
        }

        let chatImages = images.map { payload in
            AgentChatImage(
                mediaType: payload.mediaType,
                data: Data(base64Encoded: payload.dataBase64) ?? Data()
            )
        }
        messages.append(
            AgentChatMessage(role: .user, text: text, images: chatImages)
        )
        errorMessage = nil
        isSending = true
        defer { isSending = false }

        let sender: AgentTurnSending
        if let activeSender {
            sender = activeSender
        } else {
            let createdSender = clientFactory(configuration)
            activeSender = createdSender
            sender = createdSender
        }
        let currentDate = dateString(todayProvider(), calendar: calendarProvider())
        var request = AgentTurnRequest(
            previousResponseId: conversationResponseID,
            currentDate: currentDate,
            provider: configuration.provider,
            model: configuration.model,
            baseURL: configuration.providerBaseURL,
            message: text,
            images: images.isEmpty ? nil : images,
            toolResults: nil
        )
        var executedRounds = 0
        var executedToolCalls = 0

        do {
            while true {
                let response = try await sender.sendTurn(request)
                let responseID = response.responseId
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                guard !responseID.isEmpty else {
                    throw AgentClientError.invalidResponse
                }
                conversationResponseID = responseID

                let messageText = response.message?
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if let messageText, !messageText.isEmpty {
                    messages.append(
                        AgentChatMessage(role: .assistant, text: messageText)
                    )
                }

                if response.toolCalls.isEmpty {
                    guard let messageText, !messageText.isEmpty else {
                        throw AgentClientError.emptyResponse
                    }
                    return
                }

                guard response.toolCalls.count <= maxCallsPerResponse,
                      executedRounds < maxToolRounds,
                      executedToolCalls + response.toolCalls.count <= maxTotalToolCalls else {
                    throw AgentClientError.tooManyToolRounds
                }

                let tools = AgentCalendarTools(
                    snapshot: snapshotProvider(),
                    calendar: calendarProvider(),
                    today: todayProvider()
                )
                var toolResults: [AgentToolResultPayload] = []
                toolResults.reserveCapacity(response.toolCalls.count)
                for call in response.toolCalls {
                    executedToolCalls += 1
                    let activityMessageID = UUID()
                    messages.append(
                        AgentChatMessage(
                            id: activityMessageID,
                            role: .assistant,
                            text: "",
                            toolActivity: AgentToolActivity(
                                callId: call.callId,
                                toolName: call.name,
                                status: .running
                            )
                        )
                    )
                    let execution: (output: String, failed: Bool)
                    if let proactiveExecution = executeProactiveTool(call) {
                        execution = proactiveExecution
                    } else if let proposalExecution = executeProposal(call, using: tools) {
                        execution = proposalExecution
                    } else {
                        execution = execute(call, using: tools)
                    }
                    let card = execution.failed
                        ? nil
                        : makeToolCard(call: call, output: execution.output)
                    if let index = messages.firstIndex(where: {
                        $0.id == activityMessageID
                    }) {
                        messages[index] = AgentChatMessage(
                            id: activityMessageID,
                            role: .assistant,
                            text: "",
                            toolActivity: AgentToolActivity(
                                callId: call.callId,
                                toolName: call.name,
                                status: execution.failed ? .failed : .completed,
                                card: card
                            )
                        )
                    }
                    toolResults.append(
                        AgentToolResultPayload(
                            callId: call.callId,
                            output: execution.output
                        )
                    )
                }
                executedRounds += 1
                request = AgentTurnRequest(
                    previousResponseId: responseID,
                    currentDate: currentDate,
                    provider: configuration.provider,
                    model: configuration.model,
                    baseURL: configuration.providerBaseURL,
                    message: nil,
                    toolResults: toolResults
                )
            }
        } catch is CancellationError {
            conversationResponseID = nil
            activeSender = nil
            errorMessage = "Agent 请求已取消"
        } catch {
            conversationResponseID = nil
            activeSender = nil
            let message = error.localizedDescription
            errorMessage = message
            messages.append(
                AgentChatMessage(
                    role: .assistant,
                    text: "查询失败：\(message)",
                    isError: true
                )
            )
        }
    }

    private func execute(
        _ call: AgentToolCall,
        using tools: AgentCalendarTools
    ) -> (output: String, failed: Bool) {
        do {
            return (
                try tools.execute(
                    toolName: call.name,
                    argumentsJSON: call.arguments
                ),
                false
            )
        } catch {
            let payload = ["error": error.localizedDescription]
            guard let data = try? JSONSerialization.data(
                withJSONObject: payload,
                options: [.sortedKeys]
            ), let output = String(data: data, encoding: .utf8) else {
                return (#"{"error":"工具执行失败"}"#, true)
            }
            return (output, true)
        }
    }

    private func executeProposal(
        _ call: AgentToolCall,
        using tools: AgentCalendarTools
    ) -> (output: String, failed: Bool)? {
        guard let tool = AgentToolName(rawValue: call.name),
              tool == .proposeShiftChange || tool == .proposeShiftRestore else {
            return nil
        }
        guard let data = call.arguments.data(using: .utf8),
              let arguments = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rawDate = arguments["date"] as? String,
              let date = parseAgentDate(rawDate) else {
            return (errorOutput("参数无效"), true)
        }
        let calendar = calendarProvider()
        let currentShift = tools.queryDateShift(date).shift
        let currentText = currentShift.map {
            "\($0.name) \($0.timeSummary)"
        } ?? "暂无排班"
        let originalText = shiftText(rawShiftProvider(date))
        let dateText = "\(DingLiDateFormatter.monthDay(date, calendar: calendar)) \(DingLiDateFormatter.weekday(date, calendar: calendar))"

        if tool == .proposeShiftRestore {
            guard hasShiftOverride(date) else {
                return (
                    proposalOutput([
                        "status": "no_override",
                        "date": rawDate,
                        "message": "这一天没有手动修改，已经是钉钉原始排班。"
                    ]),
                    false
                )
            }
            pendingShiftProposal = AgentShiftProposal(
                date: date,
                dateText: dateText,
                action: .restore,
                currentShiftText: currentText,
                originalShiftText: originalText
            )
            return (
                proposalOutput([
                    "status": "confirmation_required",
                    "date": rawDate,
                    "action": "restore",
                    "message": "请在钉历中确认是否恢复钉钉原始排班，尚未执行。"
                ]),
                false
            )
        }

        guard let rawPreset = arguments["shift"] as? String,
              let preset = ShiftPreset(rawValue: rawPreset) else {
            return (errorOutput("班次参数无效"), true)
        }
        pendingShiftProposal = AgentShiftProposal(
            date: date,
            dateText: dateText,
            action: .override(preset),
            currentShiftText: currentText,
            originalShiftText: originalText
        )
        return (
            proposalOutput([
                "status": "confirmation_required",
                "date": rawDate,
                "shift": rawPreset,
                "currentShift": currentText,
                "message": "请在钉历中确认该本地覆盖，尚未修改排班。"
            ]),
            false
        )
    }

    private func executeProactiveTool(
        _ call: AgentToolCall
    ) -> (output: String, failed: Bool)? {
        guard let tool = AgentToolName(rawValue: call.name) else {
            return nil
        }
        if tool == .queryProactiveSettings {
            return (
                proposalOutput([
                    "summary": proactiveSettingsSummary(),
                    "message": "以上是当前主动服务设置。"
                ]),
                false
            )
        }
        guard tool == .proposeProactiveSettings else {
            return nil
        }
        guard let data = call.arguments.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rawChanges = object["changes"] as? [[String: Any]] else {
            return (errorOutput("主动服务参数无效"), true)
        }
        let changes = rawChanges.compactMap { item -> ProactiveNaturalLanguageSettings.Change? in
            guard let key = item["key"] as? String,
                  let value = item["value"] as? String else {
                return nil
            }
            return .init(key: key, value: value)
        }
        guard !changes.isEmpty else {
            return (errorOutput("没有可执行的设置变更"), true)
        }
        let proposal = AgentProactiveSettingsProposal(changes: changes)
        pendingProactiveProposal = proposal
        return (
            proposalOutput([
                "status": "confirmation_required",
                "message": "请在钉历中确认主动服务设置变更，尚未保存。",
                "changes": proposal.summaries
            ]),
            false
        )
    }

    private func parseAgentDate(_ value: String) -> Date? {
        let calendar = calendarProvider()
        let parts = value.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(
            from: DateComponents(year: parts[0], month: parts[1], day: parts[2])
        ).map { calendar.startOfDay(for: $0) }
    }

    private func shiftText(_ shift: AttendanceShift?) -> String {
        guard let shift else { return "暂无排班" }
        return "\(shift.name) \(shift.timeSummary)"
    }

    private func proposalOutput(_ object: [String: Any]) -> String {
        guard let data = try? JSONSerialization.data(
            withJSONObject: object,
            options: [.sortedKeys]
        ), let output = String(data: data, encoding: .utf8) else {
            return #"{"error":"工具执行失败"}"#
        }
        return output
    }

    private func errorOutput(_ message: String) -> String {
        proposalOutput(["error": message])
    }

    private func makeToolCard(
        call: AgentToolCall,
        output: String
    ) -> AgentToolCard? {
        guard let tool = AgentToolName(rawValue: call.name) else {
            return nil
        }
        let data = Data(output.utf8)
        let decoder = JSONDecoder()
        switch tool {
        case .queryDateEvents:
            return (try? decoder.decode(AgentDateEventsResult.self, from: data))
                .map(AgentToolCard.events)
        case .queryDateShift:
            return (try? decoder.decode(AgentDateShiftResult.self, from: data))
                .map(AgentToolCard.shift)
        case .queryUpcomingWeek:
            return (try? decoder.decode(AgentUpcomingWeekResult.self, from: data))
                .map(AgentToolCard.week)
        case .queryNextRestDay:
            return (try? decoder.decode(AgentNextRestDayResult.self, from: data))
                .map(AgentToolCard.rest)
        case .generateWeeklySummary:
            return (try? decoder.decode(AgentWeeklySummaryResult.self, from: data))
                .map(AgentToolCard.summary)
        case .proposeShiftChange, .proposeShiftRestore,
             .queryProactiveSettings, .proposeProactiveSettings:
            return nil
        }
    }

    private func dateString(_ date: Date, calendar: Calendar) -> String {
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        return String(
            format: "%04d-%02d-%02d",
            components.year ?? 0,
            components.month ?? 0,
            components.day ?? 0
        )
    }

    private func makeExecutionConfiguration() throws -> AgentExecutionConfiguration {
        switch connectionMode {
        case .direct:
            return .direct(
                try AgentDirectConfiguration(
                    provider: provider,
                    model: model,
                    baseURLString: providerBaseURL,
                    apiKey: preferences.loadProviderAPIKey(for: provider) ?? ""
                )
            )
        case .proxy:
            return .proxy(
                try AgentProxyConfiguration(
                    baseURLString: proxyBaseURL,
                    proxyToken: preferences.loadProxyToken() ?? "",
                    provider: provider,
                    model: model,
                    providerBaseURL: provider.requiresBaseURL ? providerBaseURL : nil,
                    providerAPIKey: nil
                )
            )
        }
    }
}
