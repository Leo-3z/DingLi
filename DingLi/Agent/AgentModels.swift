import Foundation

enum AgentChatRole: String, Equatable, Sendable {
    case user
    case assistant
}

struct AgentChatImage: Identifiable, Equatable, Sendable {
    let id: UUID
    let mediaType: String
    let data: Data

    init(
        id: UUID = UUID(),
        mediaType: String = "image/jpeg",
        data: Data
    ) {
        self.id = id
        self.mediaType = mediaType
        self.data = data
    }
}

enum AgentToolExecutionStatus: String, Equatable, Sendable {
    case running
    case completed
    case failed
}

enum AgentToolCard: Equatable, Sendable {
    case shift(AgentDateShiftResult)
    case events(AgentDateEventsResult)
    case week(AgentUpcomingWeekResult)
    case rest(AgentNextRestDayResult)
    case summary(AgentWeeklySummaryResult)
}

struct AgentToolActivity: Equatable, Sendable {
    let callId: String
    let tool: AgentToolName?
    let title: String
    let status: AgentToolExecutionStatus
    let card: AgentToolCard?

    init(
        callId: String,
        toolName: String,
        status: AgentToolExecutionStatus,
        card: AgentToolCard? = nil
    ) {
        self.callId = callId
        let tool = AgentToolName(rawValue: toolName)
        self.tool = tool
        self.title = Self.title(for: tool)
        self.status = status
        self.card = card
    }

    private static func title(for tool: AgentToolName?) -> String {
        switch tool {
        case .queryDateEvents:
            return "查询日程"
        case .queryDateShift:
            return "查询排班"
        case .queryUpcomingWeek:
            return "查询未来一周"
        case .queryNextRestDay:
            return "查找休息日"
        case .generateWeeklySummary:
            return "生成周摘要"
        case .proposeShiftChange:
            return "建议修改班次"
        case .proposeShiftRestore:
            return "建议恢复排班"
        case .queryProactiveSettings:
            return "查看主动服务设置"
        case .proposeProactiveSettings:
            return "建议调整主动服务"
        case nil:
            return "调用工具"
        }
    }
}

enum AgentShiftProposalAction: Equatable, Sendable {
    case override(ShiftPreset)
    case restore
}

struct AgentShiftProposal: Identifiable, Equatable, Sendable {
    let id: UUID
    let date: Date
    let dateText: String
    let action: AgentShiftProposalAction
    let currentShiftText: String
    let originalShiftText: String

    init(
        id: UUID = UUID(),
        date: Date,
        dateText: String,
        action: AgentShiftProposalAction,
        currentShiftText: String,
        originalShiftText: String
    ) {
        self.id = id
        self.date = date
        self.dateText = dateText
        self.action = action
        self.currentShiftText = currentShiftText
        self.originalShiftText = originalShiftText
    }

    var title: String {
        switch action {
        case .override: return "确认修改班次"
        case .restore: return "确认恢复原始排班"
        }
    }

    var detail: String {
        switch action {
        case let .override(preset):
            return "\(dateText)：\(currentShiftText) → \(preset.title)"
        case .restore:
            return "\(dateText)：\(currentShiftText) → \(originalShiftText)"
        }
    }
}

struct AgentProactiveSettingsProposal: Identifiable, Equatable, Sendable {
    let id: UUID
    let changes: [ProactiveNaturalLanguageSettings.Change]
    let summaries: [String]

    init(
        id: UUID = UUID(),
        changes: [ProactiveNaturalLanguageSettings.Change]
    ) {
        self.id = id
        self.changes = changes
        var preview = ProactiveSettings.default
        self.summaries = ProactiveNaturalLanguageSettings.apply(
            changes,
            to: &preview
        )
    }
}

struct AgentChatMessage: Identifiable, Equatable, Sendable {
    let id: UUID
    let role: AgentChatRole
    let text: String
    let images: [AgentChatImage]
    let toolActivity: AgentToolActivity?
    let isError: Bool
    let createdAt: Date

    init(
        id: UUID = UUID(),
        role: AgentChatRole,
        text: String,
        images: [AgentChatImage] = [],
        toolActivity: AgentToolActivity? = nil,
        isError: Bool = false,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.role = role
        self.text = text
        self.images = images
        self.toolActivity = toolActivity
        self.isError = isError
        self.createdAt = createdAt
    }
}

struct AgentImagePayload: Codable, Equatable, Sendable {
    let mediaType: String
    let dataBase64: String

    init(mediaType: String = "image/jpeg", data: Data) {
        self.mediaType = mediaType
        self.dataBase64 = data.base64EncodedString()
    }

    init(mediaType: String, dataBase64: String) {
        self.mediaType = mediaType
        self.dataBase64 = dataBase64
    }
}

enum AgentProviderKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case openAI = "openai"
    case anthropic = "anthropic"
    case qwen = "qwen"
    case deepSeek = "deepseek"
    case openAICompatible = "openai_compatible"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .openAI:
            return "OpenAI"
        case .anthropic:
            return "Anthropic"
        case .qwen:
            return "通义千问"
        case .deepSeek:
            return "DeepSeek"
        case .openAICompatible:
            return "OpenAI 兼容接口"
        }
    }

    var defaultModel: String {
        switch self {
        case .openAI:
            return "gpt-4.1-mini"
        case .anthropic:
            return "claude-sonnet-4-20250514"
        case .qwen:
            return "qwen-vl-max"
        case .deepSeek:
            return "deepseek-chat"
        case .openAICompatible:
            return "gpt-4o-mini"
        }
    }

    var defaultBaseURL: String? {
        switch self {
        case .openAI:
            return "https://api.openai.com/v1"
        case .anthropic:
            return "https://api.anthropic.com/v1"
        case .qwen:
            return "https://dashscope.aliyuncs.com/compatible-mode/v1"
        case .deepSeek:
            return "https://api.deepseek.com/v1"
        case .openAICompatible:
            return nil
        }
    }

    var requiresBaseURL: Bool {
        self == .openAICompatible
    }

    var supportsImages: Bool {
        switch self {
        case .deepSeek:
            return false
        case .openAI, .anthropic, .qwen, .openAICompatible:
            return true
        }
    }

    var supportsDirectConnection: Bool {
        switch self {
        case .openAI, .qwen, .deepSeek, .openAICompatible:
            return true
        case .anthropic:
            return false
        }
    }

    static var directProviders: [AgentProviderKind] {
        allCases.filter(\.supportsDirectConnection)
    }
}

enum AgentConnectionMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case direct
    case proxy

    var id: String { rawValue }

    var title: String {
        switch self {
        case .direct:
            return "API Key 直连"
        case .proxy:
            return "自建服务器代理"
        }
    }
}

struct AgentToolCall: Codable, Equatable, Sendable {
    let callId: String
    let name: String
    let arguments: String
}

struct AgentToolResultPayload: Codable, Equatable, Sendable {
    let callId: String
    let output: String
}

struct AgentTurnRequest: Codable, Equatable, Sendable {
    let previousResponseId: String?
    let currentDate: String
    let provider: AgentProviderKind
    let model: String
    let baseURL: String?
    let message: String?
    let images: [AgentImagePayload]?
    let toolResults: [AgentToolResultPayload]?

    init(
        previousResponseId: String?,
        currentDate: String,
        provider: AgentProviderKind = .openAI,
        model: String = AgentProviderKind.openAI.defaultModel,
        baseURL: String? = nil,
        message: String?,
        images: [AgentImagePayload]? = nil,
        toolResults: [AgentToolResultPayload]? = nil
    ) {
        self.previousResponseId = previousResponseId
        self.currentDate = currentDate
        self.provider = provider
        self.model = model
        self.baseURL = baseURL
        self.message = message
        self.images = images
        self.toolResults = toolResults
    }
}

struct AgentTurnResponse: Decodable, Equatable, Sendable {
    let responseId: String
    let message: String?
    let toolCalls: [AgentToolCall]

    init(
        responseId: String,
        message: String? = nil,
        toolCalls: [AgentToolCall] = []
    ) {
        self.responseId = responseId
        self.message = message
        self.toolCalls = toolCalls
    }

    private enum CodingKeys: String, CodingKey {
        case responseId
        case message
        case toolCalls
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        responseId = try container.decode(String.self, forKey: .responseId)
        message = try container.decodeIfPresent(String.self, forKey: .message)
        toolCalls = try container.decodeIfPresent([AgentToolCall].self, forKey: .toolCalls) ?? []
    }
}

enum AgentConfigurationError: LocalizedError, Equatable {
    case missingProxyToken
    case invalidProxyURL
    case insecureProxyURL
    case missingModel
    case invalidModel
    case invalidProviderURL
    case invalidProviderAPIKey
    case missingProviderAPIKey
    case providerNotSupportedDirectly

    var errorDescription: String? {
        switch self {
        case .missingProxyToken:
            return "请填写 Agent 代理令牌"
        case .invalidProxyURL:
            return "代理地址格式无效"
        case .insecureProxyURL:
            return "代理地址必须使用 HTTPS；仅 localhost 与 127.0.0.1 可使用 HTTP"
        case .missingModel:
            return "请填写模型名称"
        case .invalidModel:
            return "模型名称格式无效"
        case .invalidProviderURL:
            return "OpenAI 兼容接口地址必须是有效的 HTTPS 地址"
        case .invalidProviderAPIKey:
            return "API Key 长度或格式无效"
        case .missingProviderAPIKey:
            return "请填写当前服务商的 API Key"
        case .providerNotSupportedDirectly:
            return "当前服务商不支持 API Key 直连，请切换到自建服务器代理"
        }
    }
}

struct AgentProxyConfiguration: Sendable {
    let baseURL: URL
    let proxyToken: String
    let provider: AgentProviderKind
    let model: String
    let providerBaseURL: String?
    let providerAPIKey: String?

    init(
        baseURLString: String,
        proxyToken: String,
        provider: AgentProviderKind = .openAI,
        model: String = AgentProviderKind.openAI.defaultModel,
        providerBaseURL: String? = nil,
        providerAPIKey: String? = nil
    ) throws {
        let trimmedToken = proxyToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedToken.isEmpty else {
            throw AgentConfigurationError.missingProxyToken
        }
        baseURL = try Self.validatedBaseURL(baseURLString)
        self.proxyToken = trimmedToken
        self.provider = provider

        self.model = try Self.normalizedModel(model)

        if provider.requiresBaseURL {
            self.providerBaseURL = try Self.validatedProviderBaseURL(providerBaseURL ?? "")
        } else {
            self.providerBaseURL = nil
        }

        let trimmedKey = providerAPIKey?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if trimmedKey.isEmpty {
            self.providerAPIKey = nil
        } else {
            guard trimmedKey.count <= 512,
                  !trimmedKey.unicodeScalars.contains(where: {
                      $0.value < 0x20 || $0.value == 0x7F
                  }) else {
                throw AgentConfigurationError.invalidProviderAPIKey
            }
            self.providerAPIKey = trimmedKey
        }
    }

    var turnEndpoint: URL {
        let path = baseURL.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if path.hasSuffix("v1/agent/turn") {
            return baseURL
        }
        return baseURL
            .appendingPathComponent("v1", isDirectory: true)
            .appendingPathComponent("agent", isDirectory: true)
            .appendingPathComponent("turn", isDirectory: false)
    }

    static func validatedBaseURL(_ rawValue: String) throws -> URL {
        let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let components = URLComponents(string: trimmed),
              let scheme = components.scheme?.lowercased(),
              let host = components.host?.lowercased(),
              !host.isEmpty,
              components.user == nil,
              components.password == nil,
              components.query == nil,
              components.fragment == nil else {
            throw AgentConfigurationError.invalidProxyURL
        }

        let loopbackHosts = ["localhost", "127.0.0.1", "::1"]
        let isSecure = scheme == "https"
        let isLocalHTTP = scheme == "http" && loopbackHosts.contains(host)
        guard isSecure || isLocalHTTP else {
            throw AgentConfigurationError.insecureProxyURL
        }

        var normalized = components
        normalized.scheme = scheme
        normalized.host = host
        var path = normalized.path
        while path.count > 1 && path.hasSuffix("/") {
            path.removeLast()
        }
        normalized.path = path == "/" ? "" : path
        guard let url = normalized.url, url.host != nil else {
            throw AgentConfigurationError.invalidProxyURL
        }
        return url
    }

    private static func validatedProviderBaseURL(_ rawValue: String) throws -> String {
        let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let components = URLComponents(string: trimmed),
              components.scheme?.lowercased() == "https",
              let host = components.host,
              !host.isEmpty,
              components.user == nil,
              components.password == nil,
              components.query == nil,
              components.fragment == nil else {
            throw AgentConfigurationError.invalidProviderURL
        }
        var normalized = components
        var path = normalized.path
        while path.count > 1 && path.hasSuffix("/") {
            path.removeLast()
        }
        normalized.path = path == "/" ? "" : path
        guard let url = normalized.url else {
            throw AgentConfigurationError.invalidProviderURL
        }
        return url.absoluteString
    }

    static func normalizedModel(_ model: String) throws -> String {
        let trimmedModel = model.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedModel.isEmpty else {
            throw AgentConfigurationError.missingModel
        }
        guard isValidModel(trimmedModel) else {
            throw AgentConfigurationError.invalidModel
        }
        return trimmedModel
    }

    private static func isValidModel(_ value: String) -> Bool {
        let scalars = value.unicodeScalars
        guard let first = scalars.first,
              first.properties.isAlphabetic || first.properties.numericType != nil else {
            return false
        }
        return value.count <= 120 && scalars.allSatisfy { scalar in
            scalar.properties.isAlphabetic ||
                scalar.properties.numericType != nil ||
                "._:/-".unicodeScalars.contains(scalar)
        }
    }
}

struct AgentDirectConfiguration: Sendable {
    let provider: AgentProviderKind
    let model: String
    let baseURL: URL
    let apiKey: String

    init(
        provider: AgentProviderKind,
        model: String,
        baseURLString: String,
        apiKey: String
    ) throws {
        guard provider.supportsDirectConnection else {
            throw AgentConfigurationError.providerNotSupportedDirectly
        }
        self.provider = provider
        self.model = try AgentProxyConfiguration.normalizedModel(model)

        let trimmedBaseURL = baseURLString
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedBaseURL: String
        if trimmedBaseURL.isEmpty {
            guard let defaultBaseURL = provider.defaultBaseURL else {
                throw AgentConfigurationError.invalidProviderURL
            }
            resolvedBaseURL = defaultBaseURL
        } else {
            resolvedBaseURL = trimmedBaseURL
        }
        self.baseURL = try Self.validatedHTTPSBaseURL(resolvedBaseURL)

        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty else {
            throw AgentConfigurationError.missingProviderAPIKey
        }
        guard trimmedKey.count <= 512,
              !trimmedKey.unicodeScalars.contains(where: {
                  $0.value < 0x20 || $0.value == 0x7F
              }) else {
            throw AgentConfigurationError.invalidProviderAPIKey
        }
        self.apiKey = trimmedKey
    }

    var chatCompletionsEndpoint: URL {
        let normalizedPath = baseURL.path
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if normalizedPath.hasSuffix("chat/completions") {
            return baseURL
        }
        return baseURL.appendingPathComponent("chat/completions", isDirectory: false)
    }

    private static func validatedHTTPSBaseURL(_ rawValue: String) throws -> URL {
        guard let components = URLComponents(string: rawValue),
              components.scheme?.lowercased() == "https",
              let host = components.host,
              !host.isEmpty,
              components.user == nil,
              components.password == nil,
              components.query == nil,
              components.fragment == nil else {
            throw AgentConfigurationError.invalidProviderURL
        }
        var normalized = components
        var path = normalized.path
        while path.count > 1 && path.hasSuffix("/") {
            path.removeLast()
        }
        normalized.path = path == "/" ? "" : path
        guard let url = normalized.url else {
            throw AgentConfigurationError.invalidProviderURL
        }
        return url
    }
}

enum AgentExecutionConfiguration: Sendable {
    case direct(AgentDirectConfiguration)
    case proxy(AgentProxyConfiguration)

    var provider: AgentProviderKind {
        switch self {
        case let .direct(configuration):
            return configuration.provider
        case let .proxy(configuration):
            return configuration.provider
        }
    }

    var model: String {
        switch self {
        case let .direct(configuration):
            return configuration.model
        case let .proxy(configuration):
            return configuration.model
        }
    }

    var providerBaseURL: String? {
        switch self {
        case let .direct(configuration):
            return configuration.baseURL.absoluteString
        case let .proxy(configuration):
            return configuration.providerBaseURL
        }
    }
}

enum AgentClientError: LocalizedError, Equatable {
    case unauthorized
    case invalidRequest(String?)
    case conversationExpired
    case providerUnauthorized
    case providerRequestRejected
    case providerUnavailable
    case requestFailed(status: Int, message: String?)
    case invalidResponse
    case emptyResponse
    case tooManyToolRounds
    case transport(String)

    var errorDescription: String? {
        switch self {
        case .unauthorized:
            return "代理认证失败，请检查代理令牌"
        case let .invalidRequest(message):
            return message?.nilIfBlank ?? "Agent 请求无效"
        case .conversationExpired:
            return "对话上下文已失效，请开始新对话"
        case .providerUnauthorized:
            return "模型服务认证失败，请检查 API Key"
        case .providerRequestRejected:
            return "模型服务拒绝了请求，请检查 Base URL、模型和图片能力"
        case .providerUnavailable:
            return "模型服务暂时不可用，请稍后重试"
        case let .requestFailed(status, message):
            return message?.nilIfBlank ?? "Agent 请求失败（\(status)）"
        case .invalidResponse:
            return "Agent 代理返回了无法识别的数据"
        case .emptyResponse:
            return "Agent 没有返回可用内容"
        case .tooManyToolRounds:
            return "查询步骤过多，已停止本次请求"
        case let .transport(message):
            return message
        }
    }
}

private extension String {
    var nilIfBlank: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
